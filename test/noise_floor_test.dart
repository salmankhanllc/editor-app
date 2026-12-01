// noise_floor_test.dart — unit tests for the Noise Fix's
// step 1 (engine/noise_floor.dart): the two log parsers, the
// quietest-floor reading, the two argument lists, and — against
// the REAL ffmpeg — the measurement itself on synthetic
// fixtures whose true levels are known by construction.
//
// The fixture recipe: a 48 kHz mono WAV written sample by
// sample here in the test — a -20 dB tone with a 1-second
// -50 dB noise gap inside it. The measurer must find the gap:
// its answer has to land within ±3 dB of -50. (While the
// feature was built, the same recipe measured -50.05/-50.00 on
// the real binary; the margin covers codec-free WAV reading
// only — there is no codec in this path at all.)
//
// Requires ffmpeg on the machine for the live group (present
// on this VM at /usr/bin). Skips itself where it is absent.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:editor/engine/noise_floor.dart';
import 'package:flutter_test/flutter_test.dart';

// Writes a 48 kHz mono 16-bit WAV of [samples] (each -1…1) to
// [path] — the minimal honest WAV: a 44-byte header and the
// little-endian samples.
void writeWav(String path, List<double> samples) {
  // The byte builder the file is assembled in.
  final bytes = BytesBuilder();
  // A little-endian view helper for the header fields.
  void u32(int v) {
    final d = ByteData(4)..setUint32(0, v, Endian.little);
    bytes.add(d.buffer.asUint8List());
  }

  void u16(int v) {
    final d = ByteData(2)..setUint16(0, v, Endian.little);
    bytes.add(d.buffer.asUint8List());
  }

  // The RIFF header: PCM, mono, 48 kHz, 16-bit.
  bytes.add('RIFF'.codeUnits);
  u32(36 + samples.length * 2);
  bytes.add('WAVE'.codeUnits);
  bytes.add('fmt '.codeUnits);
  u32(16);
  u16(1);
  u16(1);
  u32(48000);
  u32(96000);
  u16(2);
  u16(16);
  bytes.add('data'.codeUnits);
  u32(samples.length * 2);
  // The samples themselves, clamped into int16.
  final data = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(
      i * 2,
      (samples[i] * 32767).round().clamp(-32768, 32767),
      Endian.little,
    );
  }
  bytes.add(data.buffer.asUint8List());
  File(path).writeAsBytesSync(bytes.toBytes());
}

// A sine stretch: [seconds] of a [freq] Hz tone at [rmsDb] RMS.
List<double> sineStretch(double freq, double seconds, double rmsDb) {
  // The peak amplitude an RMS of rmsDb implies for a sine.
  final amp = math.pow(10, rmsDb / 20) * math.sqrt(2);
  return [
    for (var i = 0; i < (seconds * 48000).round(); i++)
      amp * math.sin(2 * math.pi * freq * i / 48000),
  ];
}

// A noise stretch: [seconds] of deterministic uniform noise at
// [rmsDb] RMS (an LCG, so the fixture is the same on every run;
// uniform noise's RMS is its amplitude over sqrt(3)).
List<double> noiseStretch(double seconds, double rmsDb) {
  // The amplitude an RMS of rmsDb implies for uniform noise.
  final amp = math.pow(10, rmsDb / 20) * math.sqrt(3);
  // The generator's state (the classic glibc constants).
  var seed = 42;
  return [
    for (var i = 0; i < (seconds * 48000).round(); i++)
      amp *
          (((seed = (seed * 1103515245 + 12345) & 0x7fffffff) /
                  0x7fffffff) *
              2 -
          1),
  ];
}

void main() {
  group('parseWindowRmsLevels', () {
    test('reads every printed frame level in order, -inf kept '
        'as negative infinity', () {
      // The real log shape (verified on ffmpeg 8.1.2): banner
      // noise around one metadata line per half-second frame.
      const log = '''
[Parsed_ametadata_3 @ 0x7b446c013b40] lavfi.astats.Overall.RMS_level=-20.001244
[Parsed_ametadata_3 @ 0x7b446c013b40] lavfi.astats.Overall.RMS_level=-50.052877
[Parsed_ametadata_3 @ 0x7b446c013b40] lavfi.astats.Overall.RMS_level=-inf
''';
      expect(
        parseWindowRmsLevels(log),
        [-20.001244, -50.052877, double.negativeInfinity],
      );
    });

    test('no metadata lines means no levels', () {
      expect(parseWindowRmsLevels('ffmpeg version 8.1.2\n'), isEmpty);
      expect(parseWindowRmsLevels(''), isEmpty);
    });
  });

  group('parseOverallRmsDb', () {
    test('reads the LAST RMS level line (the Overall section '
        'prints after the channels)', () {
      // The real astats shape: per-channel sections first, the
      // Overall section last.
      const log = '''
[Parsed_astats_0 @ 0x1] RMS level dB: -50.025342
[Parsed_astats_0 @ 0x1] RMS level dB: -50.025342
''';
      expect(parseOverallRmsDb(log), -50.025342);
    });

    test('-inf parses as negative infinity; a bare log is null',
        () {
      expect(
        parseOverallRmsDb('RMS level dB: -inf\n'),
        double.negativeInfinity,
      );
      expect(parseOverallRmsDb('nothing here'), isNull);
    });
  });

  group('quietestFloorDb', () {
    test('answers the quietest level', () {
      expect(quietestFloorDb([-20, -50.05, -35]), -50.05);
    });

    test('digital silence takes its stored form, -100', () {
      expect(
        quietestFloorDb([-20, double.negativeInfinity]),
        NoiseFloorMeasurer.silenceDb,
      );
      expect(NoiseFloorMeasurer.silenceDb, -100);
    });

    test('the answer is clamped into -100…0', () {
      expect(quietestFloorDb([3]), 0);
      expect(quietestFloorDb([-140]), -100);
    });
  });

  group('the measurement commands', () {
    test('the window pass windows the input and carries the '
        'half-second frame chain', () {
      final args = noiseFloorWindowArgs(
        '/videos/a.mp4',
        start: const Duration(seconds: 2),
        duration: const Duration(seconds: 6),
      );
      // The window is read the builder's way: -ss/-t before -i.
      expect(
        args.sublist(0, 6),
        ['-ss', '2.000', '-t', '6.000', '-i', '/videos/a.mp4'],
      );
      expect(args, contains('-vn'));
      // 24000 samples at 48 kHz is exactly one half-second.
      expect(
        args,
        contains(
          'aresample=48000,asetnsamples=n=24000:p=0'
          ',astats=metadata=1:reset=1'
          ',ametadata=mode=print:key=lavfi.astats.Overall.RMS_level',
        ),
      );
      expect(args.sublist(args.length - 3), ['-f', 'null', '-']);
    });

    test('the whole pass is a plain astats over the window', () {
      final args = noiseFloorWholeArgs(
        '/videos/a.mp4',
        start: Duration.zero,
        duration: const Duration(milliseconds: 300),
      );
      expect(args, contains('astats'));
      expect(args.sublist(args.length - 3), ['-f', 'null', '-']);
    });

    test('the whole-window choice turns at exactly one '
        'half-second', () {
      expect(
        noiseFloorWholeWindow(const Duration(milliseconds: 499)),
        isTrue,
      );
      expect(
        noiseFloorWholeWindow(const Duration(milliseconds: 500)),
        isFalse,
      );
      expect(
        NoiseFloorMeasurer.windowLength,
        const Duration(milliseconds: 500),
      );
      // The frame maths is one fact: rate × window = samples.
      expect(
        NoiseFloorMeasurer.sampleRate *
            NoiseFloorMeasurer.windowLength.inMilliseconds ~/
            1000,
        NoiseFloorMeasurer.samplesPerWindow,
      );
    });
  });

  group('against the real ffmpeg', () {
    const ffmpeg = '/usr/bin/ffmpeg';

    // True when the real binary exists on this machine.
    bool toolsPresent() => File(ffmpeg).existsSync();

    test('measures the -50 dB gap inside a -20 dB tone within '
        '±3 dB', () async {
      if (!toolsPresent()) {
        // Nothing to measure with on this machine.
        // ignore: avoid_print
        print('SKIP: ffmpeg not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_nf_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      // The fixture: tone 0–2s, noise gap 2–3s, tone 3–6s.
      final path = '${dir.path}/floor.wav';
      writeWav(path, [
        ...sineStretch(440, 2, -20),
        ...noiseStretch(1, -50),
        ...sineStretch(440, 3, -20),
      ]);
      const measurer = FfmpegNoiseFloorMeasurer(ffmpegPath: ffmpeg);

      // The whole window: the quietest half-second is a gap
      // half-second, at -50 by construction.
      final floor = await measurer.measure(
        path,
        start: Duration.zero,
        duration: const Duration(seconds: 6),
      );
      expect(floor, closeTo(-50, 3));

      // A window that starts inside the tone still finds the
      // gap (the trim offsets are honoured).
      final shifted = await measurer.measure(
        path,
        start: const Duration(seconds: 1),
        duration: const Duration(seconds: 4),
      );
      expect(shifted, closeTo(-50, 3));

      // A window of pure tone measures the tone, not a floor
      // below it: the answer is the tone's own level.
      final toneOnly = await measurer.measure(
        path,
        start: Duration.zero,
        duration: const Duration(seconds: 2),
      );
      expect(toneOnly, closeTo(-20, 3));
    });

    test('a sub-half-second window is measured whole', () async {
      if (!toolsPresent()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_nf2_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      // 0.3 seconds of -30 dB noise: no half-second exists, so
      // the whole window's RMS is the floor.
      final path = '${dir.path}/short.wav';
      writeWav(path, noiseStretch(0.3, -30));
      const measurer = FfmpegNoiseFloorMeasurer(ffmpegPath: ffmpeg);
      final floor = await measurer.measure(
        path,
        start: Duration.zero,
        duration: const Duration(milliseconds: 300),
      );
      expect(floor, closeTo(-30, 3));
    });

    test('digital silence measures as the -100 stored form',
        () async {
      if (!toolsPresent()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_nf3_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      // Two seconds of exact zeros.
      final path = '${dir.path}/silence.wav';
      writeWav(path, List.filled(96000, 0.0));
      const measurer = FfmpegNoiseFloorMeasurer(ffmpegPath: ffmpeg);
      final floor = await measurer.measure(
        path,
        start: Duration.zero,
        duration: const Duration(seconds: 2),
      );
      expect(floor, NoiseFloorMeasurer.silenceDb);
    });
  });
}
