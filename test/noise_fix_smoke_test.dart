// noise_fix_smoke_test.dart — wave 23 against the REAL ffmpeg:
// the two-step Noise Fix end to end. A noisy fixture (tone
// bursts over constant hiss, both levels known by construction)
// is measured by the real measurer, exported through the real
// command builder with the fix the measurement produced, and
// the exported regions are read back: the hiss-only region must
// fall by at least 6 dB while a tone region falls by no more
// than 3 dB. The removed-noise preview is rendered by the real
// service and read back too: it must carry the hiss and (almost)
// none of the tone.
//
// The numbers behind the margins, measured on this binary while
// the feature was built (WAV in, WAV out, dose 60 with the
// measured floor): hiss -35.0 -> -46.6 dB (an 11.5 dB fall),
// tone -15.9 -> -16.0 (a 0.05 dB fall); the same dose WITHOUT
// the measured floor moved the hiss by only 0.3 dB — the
// two-step shape is the feature, and this test is its proof.
// The export path adds an AAC encode, so the assertions keep
// generous margins around those figures.
//
// Requires ffmpeg + ffprobe on the machine (present on this VM
// at /usr/bin). Skips itself on machines without them.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/noise_floor.dart';
import 'package:editor/engine/noise_residual.dart';
import 'package:editor/models/audio_fix.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

// Writes a 48 kHz mono 16-bit WAV of [samples] (each -1…1) to
// [path] (the noise floor test's recipe, kept in step with it).
void writeWav(String path, List<double> samples) {
  // The byte builder the file is assembled in.
  final bytes = BytesBuilder();
  // Little-endian header field helpers.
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

// The noisy fixture's samples: 6 seconds of a 300 Hz tone in
// 0.6-second bursts (every 1.8 seconds) at -16 dB RMS, over a
// constant -35 dB RMS hiss — a voice-like signal (loud bursts,
// quiet gaps) whose noise lives in the gaps, exactly the shape
// the two-step fix exists for. The gaps are 1.2 s long, so the
// quietest half-second sits fully inside one.
List<double> noisySamples() {
  // The tone's peak amplitude (-16 dB RMS for a sine).
  final toneAmp = math.pow(10, -16 / 20) * math.sqrt(2);
  // The hiss's amplitude (-35 dB RMS for uniform noise).
  final hissAmp = math.pow(10, -35 / 20) * math.sqrt(3);
  // The noise generator's state (the classic glibc constants).
  var seed = 1234;
  return [
    for (var i = 0; i < 6 * 48000; i++)
      // The burst gate: on for the first 0.6 s of each 1.8 s.
      (((i / 48000) % 1.8) < 0.6
              ? toneAmp * math.sin(2 * math.pi * 300 * i / 48000)
              : 0.0) +
          // The constant hiss, everywhere.
          hissAmp *
              (((seed = (seed * 1103515245 + 12345) & 0x7fffffff) /
                      0x7fffffff) *
                  2 -
              1),
  ];
}

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // True when the real tools exist on this machine.
  bool toolsPresent() =>
      File(ffmpeg).existsSync() && File(ffprobe).existsSync();

  // Reads one region's RMS level in dB from a media file, with
  // a plain astats pass (the engine's own parser reads it).
  Future<double> regionRms(String path, double start, double length) async {
    final result = await Process.run(ffmpeg, [
      '-ss', '$start', '-t', '$length',
      '-i', path, '-vn', '-af', 'astats', '-f', 'null', '-',
    ]);
    expect(result.exitCode, 0, reason: 'astats failed: ${result.stderr}');
    final rms = parseOverallRmsDb(result.stderr as String);
    expect(rms, isNotNull);
    return rms!;
  }

  group('the preview render plan (pure)', () {
    test('the preview length is the trim, capped at five '
        'seconds', () {
      expect(
        noiseResidualDuration(const Duration(seconds: 10)),
        noiseResidualMaxLength,
      );
      expect(
        noiseResidualDuration(const Duration(seconds: 3)),
        const Duration(seconds: 3),
      );
      expect(noiseResidualMaxLength, const Duration(seconds: 5));
    });

    test('the render windows from the trim start and carries '
        'the removed-noise chain', () {
      final args = noiseResidualArgs(
        sourcePath: '/videos/a.mp4',
        start: const Duration(seconds: 2),
        duration: const Duration(seconds: 5),
        removedChain: 'afftdn=nr=14.4:nf=-48:om=noise',
        outputPath: '/cache/noise_removed_x.wav',
      );
      expect(args.first, '-y');
      expect(
        args.sublist(1, 7),
        ['-ss', '2.000', '-t', '5.000', '-i', '/videos/a.mp4'],
      );
      expect(args, contains('-vn'));
      expect(
        args,
        contains(
          'aresample=48000'
          ',aformat=sample_fmts=fltp:channel_layouts=stereo'
          ',afftdn=nr=14.4:nf=-48:om=noise',
        ),
      );
      expect(args.last, '/cache/noise_removed_x.wav');
    });
  });

  test('measure → export → the hiss falls, the tone stands; '
      'the preview is the removed hiss', () async {
    if (!toolsPresent()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_nfix_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    // The fixture MP4: testsrc2 video + the noisy WAV as AAC.
    final wavPath = '${dir.path}/noisy.wav';
    writeWav(wavPath, noisySamples());
    final sourcePath = '${dir.path}/noisy.mp4';
    final mux = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i', 'testsrc2=duration=6:size=640x360:rate=30',
      '-i', wavPath,
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      sourcePath,
    ]);
    expect(mux.exitCode, 0, reason: 'mux failed: ${mux.stderr}');

    // The clip over the fixture, the whole 6 seconds.
    Clip fixtureClip(AudioFix fix) => Clip(
          id: 'a',
          sourcePath: sourcePath,
          fileName: 'noisy.mp4',
          sourceDuration: const Duration(seconds: 6),
          trimStart: Duration.zero,
          trimEnd: const Duration(seconds: 6),
          sourceWidth: 640,
          sourceHeight: 360,
          audioFix: fix,
        );

    // STEP 1 — the real measurer finds the hiss floor in the
    // gaps: -35 by construction (the AAC encode moves it a
    // little; ±3 covers it).
    const measurer = FfmpegNoiseFloorMeasurer(ffmpegPath: ffmpeg);
    final floor = await measurer.measure(
      sourcePath,
      start: Duration.zero,
      duration: const Duration(seconds: 6),
    );
    expect(floor, closeTo(-35, 3));

    // The two exports: unfixed, and fixed at dose 60 with the
    // measured floor stored on the clip (the panel's exact
    // end state after the two steps).
    final builder = FfmpegCommandBuilder();
    final runner = ProcessFfmpegRunner(ffmpegPath: ffmpeg);
    Future<String> export(AudioFix fix, String name) async {
      final out = '${dir.path}/$name';
      final result = await runner.run(
        builder.build(
          project: Project(clips: [fixtureClip(fix)]),
          outputPath: out,
        ),
        outputPath: out,
      );
      expect(result.success, isTrue, reason: result.errorMessage);
      return out;
    }

    final plain = await export(const AudioFix(), 'plain.mp4');
    final fixed = await export(
      AudioFix(noiseAmount: 60, noiseFloorDb: floor),
      'fixed.mp4',
    );

    // The regions, in output time (= source time at 1x): a
    // hiss-only stretch inside a gap, a tone stretch inside a
    // burst.
    const hissStart = 0.9, hissLength = 0.6;
    const toneStart = 0.05, toneLength = 0.5;
    final plainHiss = await regionRms(plain, hissStart, hissLength);
    final fixedHiss = await regionRms(fixed, hissStart, hissLength);
    final plainTone = await regionRms(plain, toneStart, toneLength);
    final fixedTone = await regionRms(fixed, toneStart, toneLength);

    // The hiss fell by at least 6 dB (11.5 measured pre-codec).
    expect(
      plainHiss - fixedHiss,
      greaterThanOrEqualTo(6),
      reason: 'hiss $plainHiss -> $fixedHiss',
    );
    // The tone fell by no more than 3 dB (0.05 measured).
    expect(
      plainTone - fixedTone,
      lessThanOrEqualTo(3),
      reason: 'tone $plainTone -> $fixedTone',
    );

    // THE PREVIEW — the real service renders the removed noise
    // (into the test's folder, standing in for the cache).
    final service = AppNoiseResidualService(
      runner: runner,
      cacheDirPath: () async => dir.path,
    );
    final preview = await service.renderRemovedNoise(
      fixtureClip(AudioFix(noiseAmount: 60, noiseFloorDb: floor)),
    );
    expect(await File(preview).exists(), isTrue);

    // Its length: the 6-second trim capped at five seconds.
    final probe = await Process.run(ffprobe, [
      '-v', 'error',
      '-show_entries', 'format=duration',
      '-of', 'csv=p=0',
      preview,
    ]);
    expect(
      double.parse((probe.stdout as String).trim()),
      closeTo(5, 0.3),
    );

    // Its content: the hiss is THERE (within 8 dB of the plain
    // export's hiss region — the residual holds most of the
    // hiss energy), and the tone is (almost) NOT (at least
    // 10 dB below the plain export's tone region).
    final residualHiss = await regionRms(preview, hissStart, hissLength);
    final residualTone = await regionRms(preview, toneStart, toneLength);
    expect(
      residualHiss,
      greaterThan(plainHiss - 8),
      reason: 'residual hiss $residualHiss vs plain $plainHiss',
    );
    expect(
      residualTone,
      lessThan(plainTone - 10),
      reason: 'residual tone $residualTone vs plain $plainTone',
    );
  });
}
