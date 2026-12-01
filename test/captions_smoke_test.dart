// captions_smoke_test.dart — END-TO-END manual captions test
// with the real ffmpeg (wave 32): a 4-second black clip and one
// caption line "HELLO CAPTIONS" over seconds 1–3 — its PNG
// drawn by the REAL title renderer in the caption style (the
// exact settings shape _renderCaptions builds in the app) — go
// through FfmpegCommandBuilder, and the exported frames are
// probed: inside the window (t=2) the bottom-centre band holds
// BRIGHT pixels (the white caption letters on their bar),
// outside it (t=0.5 and t=3.5) the band is plain black, and
// the video runs its full 4 seconds.
//
// Requires ffmpeg + ffprobe on the machine (present on this VM
// at /usr/bin). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/title_png.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('export draws the caption inside its window only',
      (tester) async {
    const ffmpeg = '/usr/bin/ffmpeg';
    const ffprobe = '/usr/bin/ffprobe';
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // The whole flow does REAL async work (the renderer's
    // rasterising, the ffmpeg runs), which can never complete
    // inside a widget test's fake-async zone — so it runs
    // inside runAsync, where real futures finish (the title
    // PNG test's road). It returns the probe numbers the
    // assertions below read: (duration, bright pixels in the
    // bottom-centre band at t=0.5 / t=2 / t=3.5).
    final results = await tester.runAsync(() async {
      // A scratch folder for the media and the export.
      final dir = await Directory.systemTemp.createTemp('editor_cap_');
      final clipPath = '${dir.path}/main.mp4';
      final captionPath = '${dir.path}/caption.png';
      final outputPath = '${dir.path}/export.mp4';

      // 1. The main clip: 4 seconds of solid black, 320x240,
      //    with a silent audio track (the export's graph wants
      //    audio).
      final genClip = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=black:size=320x240:duration=4:rate=30',
        '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-shortest',
        clipPath,
      ]);
      expect(genClip.exitCode, 0,
          reason: 'clip generation failed: ${genClip.stderr}');

      // 2. The caption PNG: the line's words drawn by the real
      //    title renderer at the export's width, in the caption
      //    style's title shape — bottom position, the medium
      //    size's title size, white on the bar (the model's
      //    mappings, exactly as the app's _renderCaptions
      //    builds them).
      const style = CaptionStyle();
      await TitlePngRenderer().render(
        settings: TitleSettings(
          text: 'HELLO CAPTIONS',
          position: TitlePosition.bottom,
          size: style.size.titleSize,
          color: style.color,
          style: style.background.titleStyle,
        ),
        exportWidth: 1280,
        outputPath: captionPath,
      );
      expect(File(captionPath).existsSync(), isTrue);

      // 3. The project: the clip on the 1280x720 landscape
      //    canvas, exported through the real builder WITH the
      //    caption over seconds 1–3.
      final project = Project(
        canvas: CanvasPreset.landscape169,
        quality: ExportQuality.p720,
        clips: [
          Clip(
            id: 'a',
            sourcePath: clipPath,
            fileName: 'main.mp4',
            sourceDuration: const Duration(seconds: 4),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 4),
            sourceWidth: 320,
            sourceHeight: 240,
          ),
        ],
      );
      final args = FfmpegCommandBuilder().build(
        project: project,
        outputPath: outputPath,
        captions: [
          CaptionOverlay(
            pngPath: captionPath,
            startSeconds: 1,
            endSeconds: 3,
          ),
        ],
      );
      // The caption's input and window are in the command.
      expect(args, contains(captionPath));
      final run = await Process.run(ffmpeg, args);
      expect(run.exitCode, 0, reason: 'export failed: ${run.stderr}');
      expect(File(outputPath).existsSync(), isTrue);

      // 4. The video runs its full length: the caption's end
      //    at t=3 must NOT have cut it.
      final probe = await Process.run(ffprobe, [
        '-v', 'error',
        '-show_entries', 'format=duration',
        '-of', 'csv=p=0',
        outputPath,
      ]);
      expect(probe.exitCode, 0,
          reason: 'duration probe failed: ${probe.stderr}');
      final duration = double.parse(probe.stdout.toString().trim());

      // 5. Probe the bottom-centre band: crop a wide patch
      //    across the caption's zone (the caption PNG spans
      //    the frame's width; its bar and letters sit in the
      //    bottom band, centred) and count the patch's BRIGHT
      //    pixels (any channel over 150) in the raw RGB.
      Future<int> brightPixelsAt(double t) async {
        final probeFile = '${dir.path}/band_$t.bin';
        final grab = await Process.run(ffmpeg, [
          '-y',
          '-ss', '$t',
          '-i', outputPath,
          '-vf', 'crop=600:170:340:520',
          '-frames:v', '1',
          '-f', 'rawvideo',
          '-pix_fmt', 'rgb24',
          probeFile,
        ]);
        expect(grab.exitCode, 0,
            reason: 'band probe failed: ${grab.stderr}');
        final bytes = await File(probeFile).readAsBytes();
        expect(bytes.length, 600 * 170 * 3,
            reason: 'no full frame at t=$t');
        var bright = 0;
        for (var i = 0; i + 2 < bytes.length; i += 3) {
          if (bytes[i] > 150 || bytes[i + 1] > 150 || bytes[i + 2] > 150) {
            bright++;
          }
        }
        return bright;
      }

      final before = await brightPixelsAt(0.5);
      final during = await brightPixelsAt(2);
      final after = await brightPixelsAt(3.5);

      // Clean the scratch folder up (inside runAsync, where
      // real IO futures finish).
      await dir.delete(recursive: true);
      return (duration, before, during, after);
    });

    // runAsync types its result as nullable; the callback
    // always returns, so the values are there.
    final (duration, before, during, after) = results!;

    // The full 4 seconds survived the caption.
    expect(duration, greaterThan(3.9), reason: 'duration: $duration');
    expect(duration, lessThan(4.2), reason: 'duration: $duration');

    // Before the window: the band is plain black — no bright
    // pixels but codec dust.
    expect(before, lessThan(10), reason: 'bright before: $before');
    // Inside the window: the white letters are there — hundreds
    // of bright pixels in the band.
    expect(during, greaterThan(100), reason: 'bright during: $during');
    // After the window: gone again.
    expect(after, lessThan(10), reason: 'bright after: $after');
  });
}
