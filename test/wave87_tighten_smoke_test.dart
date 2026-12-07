// wave87_tighten_smoke_test.dart — WAVE 87's Cut the
// Pauses END-TO-END with the REAL ffmpeg, the REAL
// silencedetect listener and the REAL render pipeline
// (the recogniser and the face reader stay behind
// their fakes — this machine has no speech engine or
// ML Kit; the heard words are handed to the render
// directly, with known timings, which is exactly what
// the proof needs).
//
// THE FIXTURE. A 10-second source whose sound is three
// one-second tone bursts with TRUE digital silence
// between them — at 1–2 s, 5–6 s and 9–10 s — and
// whose "words" are known to the render at those same
// seconds: alpha, bravo, charlie. The pauses inside
// the moment are therefore known exactly: the leading
// second 0–1, then 2–5 and 6–9. Tightened, the clip
// must be ~3 s long (the three kept seconds), and its
// caption strip — built from the REMAPPED timings —
// must light alpha at 0.5 s, bravo at 1.5 s and
// charlie at 2.5 s, seconds where the UNTIGHTENED
// control render (the same moment, the toggle off)
// shows no caption at all at 2.5 and lights bravo only
// at its original 5.5. The probes read the finished
// files' own pixels, so the sync is measured, not
// believed.
//
// Requires ffmpeg + ffprobe on the machine (present
// on this VM at /usr/bin). Skips itself on machines
// without them.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const ffmpeg = '/usr/bin/ffmpeg';
const ffprobe = '/usr/bin/ffprobe';

// The synthetic source: 10 seconds, 640x360, black
// with a centred white box; its sound is the three
// tone bursts over digital silence (see the header).
Future<String> makeSource(Directory dir) async {
  final sourcePath = '${dir.path}/source.mp4';
  // The bursts: 440 Hz at 1–2, 660 Hz at 5–6, 880 Hz
  // at 9–10, amplitude 0.5; silence (exact zeros)
  // everywhere else. (Commas escaped for the lavfi
  // parser, the wave 86 source's own habit.)
  final tone = 'if(between(t\\,1\\,2)\\,0.5*sin(2*PI*440*t)\\,'
      'if(between(t\\,5\\,6)\\,0.5*sin(2*PI*660*t)\\,'
      'if(between(t\\,9\\,10)\\,0.5*sin(2*PI*880*t)\\,0)))';
  final gen = await Process.run(ffmpeg, [
    '-y',
    '-f', 'lavfi', '-i',
    'color=c=black:size=640x360:duration=10:rate=24',
    '-f', 'lavfi', '-i', 'aevalsrc=$tone:s=44100:d=10',
    '-vf', 'drawbox=x=(iw-160)/2:y=(ih-160)/2:w=160:h=160'
        ':color=white:t=fill',
    '-map', '0:v', '-map', '1:a',
    '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
    '-c:a', 'aac',
    sourcePath,
  ]);
  expect(gen.exitCode, 0, reason: 'source failed: ${gen.stderr}');
  return sourcePath;
}

// The moment both renders use: the whole 10 seconds,
// its peak in the first burst, and the three words at
// their known seconds.
ClipMoment fixtureMoment() {
  // One word, its own segment, at [atSecond, +1].
  RecognizedSegment word(String text, int atSecond) {
    return RecognizedSegment(
      text: text,
      start: Duration(seconds: atSecond),
      end: Duration(seconds: atSecond + 1),
      words: [
        RecognizedWord(
          word: text,
          start: Duration(seconds: atSecond),
          end: Duration(seconds: atSecond + 1),
        ),
      ],
    );
  }

  return ClipMoment(
    start: Duration.zero,
    end: const Duration(seconds: 10),
    peakAt: const Duration(milliseconds: 1500),
    peakDb: -6,
    louderDb: 30,
    score: 95,
    segments: [word('alpha', 1), word('bravo', 5), word('charlie', 9)],
    title: 'alpha bravo charlie',
  );
}

// One frame of [video] at [seconds], decoded to raw
// RGBA bytes (with the frame's size).
Future<(ui.Image, ByteData)> frameAt(
  String video,
  double seconds,
  Directory dir,
  String name,
) async {
  final out = '${dir.path}/$name.png';
  final grab = await Process.run(ffmpeg, [
    '-y',
    '-ss', '$seconds',
    '-i', video,
    '-frames:v', '1',
    out,
  ]);
  expect(grab.exitCode, 0, reason: 'grab failed: ${grab.stderr}');
  final bytes = await File(out).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final raw = await frame.image.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  );
  expect(raw, isNotNull);
  return (frame.image, raw!);
}

// How many accent-yellow pixels stand in the caption
// band. The strip stands at 0.17 of the height; on
// this fixture the lit word's letters measure out at
// y 320–445, while the title box's own yellow bottom
// border sits lower, at y 460–500 — the probe reads
// only the caption rows, so the title can never
// masquerade as a lit word (measured on the real
// renders before these numbers were written down).
// The lit word is the only yellow thing this band of
// the fixture's frames can hold.
int yellowInBand(ByteData raw, int width) {
  var count = 0;
  for (var y = 320; y < 445; y++) {
    for (var x = 100; x < 980; x++) {
      final at = (y * width + x) * 4;
      final r = raw.getUint8(at);
      final g = raw.getUint8(at + 1);
      final b = raw.getUint8(at + 2);
      // The standing accent (0xFFFFD21F), with room for
      // the encode's rounding.
      if (r > 200 && g > 160 && b < 110) count++;
    }
  }
  return count;
}

void main() {
  testWidgets('Cut the Pauses keeps the captions in sync, for real',
      (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to render with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // The renders do REAL async work: they run inside
    // runAsync (the smoke tests' pattern). The numbers
    // the assertions read come back out.
    final results = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave87_smoke_');
      final sourcePath = await makeSource(dir);
      final moment = fixtureMoment();

      // The service over the REAL seams (the listener
      // is the platform process listener at the real
      // binary; the recogniser and face reader are
      // faked — neither is asked on this path anyway:
      // tightening frames full-frame, and the words are
      // the moment's own).
      final service = AppDirectClipService(
        runner: createDefaultRunner(),
        probe: createDefaultProbe(),
        momentFinder: createDefaultMomentFinder(),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        silenceFinder: const FfmpegSilenceFinder(ffmpegPath: ffmpeg),
        filesDirPath: () async => dir.path,
      );

      // ---- the tightened render --------------------
      final tightened = await service.render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 10),
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.classic,
        tightenPauses: true,
      );

      // ---- the control render (the toggle off) -----
      final control = await service.render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 10),
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.classic,
      );

      // The caption-band yellow at the probe seconds,
      // in both files.
      Future<int> yellowAt(String video, double seconds, String name) async {
        final (_, raw) = await frameAt(video, seconds, dir, name);
        return yellowInBand(raw, 1080);
      }

      return (
        tightenedSeconds: tightened.duration.inMilliseconds / 1000,
        controlSeconds: control.duration.inMilliseconds / 1000,
        // Tightened: the words light at their REMAPPED
        // seconds — alpha at 0.5, bravo at 1.5, charlie
        // at 2.5 (the leading pause is cut too, so the
        // whole train shifts a second earlier than the
        // pauses alone would put it).
        tightAlpha: await yellowAt(tightened.filePath, 0.5, 't_alpha'),
        tightBravo: await yellowAt(tightened.filePath, 1.5, 't_bravo'),
        tightCharlie: await yellowAt(tightened.filePath, 2.5, 't_charlie'),
        // Control: nothing stands at 2.5 (the first
        // pause — no cue covers it), bravo at its
        // ORIGINAL second (5.5).
        controlPause: await yellowAt(control.filePath, 2.5, 'c_pause'),
        controlBravo: await yellowAt(control.filePath, 5.5, 'c_bravo'),
      );
    }))!;

    // The tightened length matches the cut map: kept
    // [1,2] + [5,6] + [9,10] = 3 s (the detector's own
    // edges move it by a tenth or so, never more).
    expect(
      results.tightenedSeconds,
      inInclusiveRange(2.6, 3.4),
      reason: 'tightened duration ${results.tightenedSeconds}s '
          'should match the cut map\u2019s 3 s',
    );
    // The control keeps the moment's whole length.
    expect(results.controlSeconds, inInclusiveRange(9.6, 10.4));

    // The sync proof: in the tightened file the words
    // light at their REMAPPED seconds…
    expect(results.tightAlpha, greaterThan(200),
        reason: 'alpha should be lit at its remapped 0.5 s');
    expect(results.tightBravo, greaterThan(200),
        reason: 'bravo should be lit at its remapped 1.5 s');
    expect(results.tightCharlie, greaterThan(200),
        reason: 'charlie should be lit at its remapped 2.5 s');
    // …where the control file has NO caption standing
    // at 2.5 (it is mid-pause there) and lights bravo
    // only at the original 5.5.
    expect(results.controlPause, lessThan(50),
        reason: 'the control should show no lit word at 2.5 s');
    expect(results.controlBravo, greaterThan(200),
        reason: 'the control should light bravo at its original 5.5 s');
  });
}
