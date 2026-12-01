// envelope_curves_smoke_test.dart — WAVE 25 engine proof with
// the real ffmpeg: envelope segment CURVES, measured.
//
// A constant-level music tone rides a 0-to-1 envelope over a
// 4-second export (the clip's own sound muted, so the export's
// audio is the music alone). Each curve's export is measured in
// four 1-second windows (the segment's quarters) with
// volumedetect, and the ORDERINGS the shapes promise are asserted
// with dB tolerances, not exact values:
//
//   first quarter:  fast > linear > smooth > slow
//     (fast rushes up early, slow hangs low, smooth eases in
//     between them but below the straight line);
//   middle slope:   smooth's Q2->Q3 rise is steeper than
//     linear's (the smoothstep is steepest in the middle);
//   hold:           silent through the segment, then full from
//     the point where the level jumps.
//
// Hand-measured on this ffmpeg before the test was written (the
// same expressions over the raw tone): Q1 fast -33.3, linear
// -38.5, smooth -44.8, slow -53.1 dB; middle slopes 6.5 dB
// (smooth) against 4.4 dB (linear). The bars below keep at least
// 2 dB of slack under those gaps for the AAC round-trip.
//
// Requires ffmpeg + ffprobe at /usr/bin (present on this VM).
// Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The mean volume (dB) of the window of [path] starting at
  // [start] for [length] seconds (the wave-5 harness's measure).
  Future<double> windowMeanDb(
    String ffmpeg,
    String path,
    double start,
    double length,
  ) async {
    final run = await Process.run(ffmpeg, [
      '-ss', '$start',
      '-t', '$length',
      '-i', path,
      '-af', 'volumedetect',
      '-f', 'null', '-',
    ]);
    final stderr = run.stderr as String;
    final match =
        RegExp(r'mean_volume:\s*(-inf|[-\d.]+)').firstMatch(stderr);
    expect(match, isNotNull,
        reason: 'no mean_volume for $path at $start: $stderr');
    final text = match!.group(1)!;
    return text == '-inf' ? double.negativeInfinity : double.parse(text);
  }

  // Exports [project] through the app's builder + runner and
  // expects success (the engine smoke test's exportOk shape).
  Future<void> exportOk(
    String ffmpeg,
    Project project,
    String outputPath,
  ) async {
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: outputPath,
    );
    final result = await ProcessFfmpegRunner(ffmpegPath: ffmpeg).run(
      args,
      outputPath: outputPath,
      totalDuration: project.totalDuration,
    );
    expect(result.success, isTrue,
        reason: 'export failed: ${result.errorMessage}');
  }

  test(
    'wave 25: envelope curves order the quarters as promised',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_w25_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      // The clip: 4 seconds of test pattern with a tone of its
      // own (muted in every export below, so only the music is
      // heard and measured).
      final clipPath = '${dir.path}/clip.mp4';
      final genClip = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'testsrc2=duration=4:size=320x240:rate=30',
        '-f', 'lavfi', '-i', 'sine=frequency=440:duration=4',
        '-map', '0:v', '-map', '1:a',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-shortest',
        clipPath,
      ]);
      expect(genClip.exitCode, 0,
          reason: 'clip generation failed: ${genClip.stderr}');

      // The music: a constant-level 1000 Hz tone, 4 seconds.
      final musicPath = '${dir.path}/music.wav';
      final genMusic = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'sine=frequency=1000:duration=4',
        '-c:a', 'pcm_s16le',
        musicPath,
      ]);
      expect(genMusic.exitCode, 0,
          reason: 'music generation failed: ${genMusic.stderr}');

      // One clip over the whole 4 seconds.
      Clip clip() => Clip(
            id: 'clip',
            sourcePath: clipPath,
            fileName: 'clip.mp4',
            sourceDuration: const Duration(seconds: 4),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 4),
            sourceWidth: 320,
            sourceHeight: 240,
          );

      // The project whose music climbs 0 -> 1 over the whole
      // video, the single segment travelling by [curve].
      Project climb(EnvelopeCurve curve) => Project(
            canvas: CanvasPreset.original,
            quality: ExportQuality.p720,
            audio: AudioSettings(
              musicPath: musicPath,
              musicName: 'music.wav',
              originalMuted: true,
              envelope: [
                EnvelopePoint(
                  at: Duration.zero,
                  level: 0,
                  curve: curve,
                ),
                const EnvelopePoint(
                  at: Duration(seconds: 4),
                  level: 1,
                ),
              ],
            ),
            clips: [clip()],
          );

      // The four quarters' mean levels of one export.
      Future<List<double>> quarters(String path) async => [
            for (var q = 0; q < 4; q++)
              await windowMeanDb(ffmpeg, path, q.toDouble(), 1),
          ];

      // Export and measure each travelling curve.
      final measured = <EnvelopeCurve, List<double>>{};
      for (final curve in [
        EnvelopeCurve.linear,
        EnvelopeCurve.smooth,
        EnvelopeCurve.fast,
        EnvelopeCurve.slow,
      ]) {
        final outPath = '${dir.path}/out_${curve.name}.mp4';
        await exportOk(ffmpeg, climb(curve), outPath);
        measured[curve] = await quarters(outPath);
      }
      final linear = measured[EnvelopeCurve.linear]!;
      final smooth = measured[EnvelopeCurve.smooth]!;
      final fast = measured[EnvelopeCurve.fast]!;
      final slow = measured[EnvelopeCurve.slow]!;

      // First quarter: fast rushed up, slow hung low, smooth
      // eased in between them but below the straight line.
      expect(fast[0], greaterThan(linear[0] + 3),
          reason: 'fast Q1 ${fast[0]} vs linear Q1 ${linear[0]}');
      expect(slow[0], lessThan(linear[0] - 6),
          reason: 'slow Q1 ${slow[0]} vs linear Q1 ${linear[0]}');
      expect(smooth[0], lessThan(linear[0] - 3),
          reason: 'smooth Q1 ${smooth[0]} vs linear Q1 ${linear[0]}');
      expect(smooth[0], greaterThan(slow[0] + 3),
          reason: 'smooth Q1 ${smooth[0]} vs slow Q1 ${slow[0]}');

      // Middle slope: smooth's rise across the middle quarters is
      // steeper than the straight line's steady climb.
      expect(
        smooth[2] - smooth[1],
        greaterThan((linear[2] - linear[1]) + 1),
        reason: 'smooth slope ${smooth[2] - smooth[1]} vs '
            'linear slope ${linear[2] - linear[1]}',
      );

      // Hold: the segment (0s -> 3s) stays at the start level —
      // silence — and the level jumps to full AT the 3s point, so
      // the last quarter is full while the first two are silent.
      final holdProject = Project(
        canvas: CanvasPreset.original,
        quality: ExportQuality.p720,
        audio: AudioSettings(
          musicPath: musicPath,
          musicName: 'music.wav',
          originalMuted: true,
          envelope: const [
            EnvelopePoint(
              at: Duration.zero,
              level: 0,
              curve: EnvelopeCurve.hold,
            ),
            EnvelopePoint(at: Duration(seconds: 3), level: 1),
            EnvelopePoint(at: Duration(seconds: 4), level: 1),
          ],
        ),
        clips: [clip()],
      );
      final holdPath = '${dir.path}/out_hold.mp4';
      await exportOk(ffmpeg, holdProject, holdPath);
      final hold = await quarters(holdPath);
      expect(hold[0], lessThan(-60),
          reason: 'hold Q1 should be silent, was ${hold[0]}');
      expect(hold[1], lessThan(-60),
          reason: 'hold Q2 should be silent, was ${hold[1]}');
      // Full in the last quarter: above even linear's third
      // quarter (a 0.625 average there), and far above its own
      // silent start.
      expect(hold[3], greaterThan(linear[2]),
          reason: 'hold Q4 ${hold[3]} vs linear Q3 ${linear[2]}');
      expect(hold[3], greaterThan(hold[0] + 30),
          reason: 'hold Q4 ${hold[3]} vs hold Q1 ${hold[0]}');
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
