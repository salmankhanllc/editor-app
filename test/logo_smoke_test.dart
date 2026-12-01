// logo_smoke_test.dart — END-TO-END logo test with the real
// ffmpeg (the engine smoke tests' road): a solid-blue clip and
// a solid-red logo PNG go through FfmpegCommandBuilder with a
// logo overlay, and the exported frame is probed pixel by
// pixel — the logo's corner carries the logo's red, the frame's
// centre stays the clip's blue.
//
// Requires ffmpeg + ffprobe on the machine (present on this VM
// at /usr/bin). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/logo_settings.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'export with a logo paints the logo colour in its corner only',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }

      // A scratch folder for the clip, the logo and the export.
      final dir = await Directory.systemTemp.createTemp('editor_logo_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final clipPath = '${dir.path}/clip.mp4';
      final logoPath = '${dir.path}/logo.png';
      final outputPath = '${dir.path}/export.mp4';

      // 1. The clip: 2 seconds of solid blue, 640x360, with a
      //    silent audio track (the export's graph wants audio).
      final genClip = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'color=c=blue:size=640x360:duration=2:rate=30',
        '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-shortest',
        clipPath,
      ]);
      expect(genClip.exitCode, 0,
          reason: 'clip generation failed: ${genClip.stderr}');

      // 2. The logo: a 200x100 solid red PNG.
      final genLogo = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'color=c=red:size=200x100:duration=0.04:rate=25',
        '-frames:v', '1',
        logoPath,
      ]);
      expect(genLogo.exitCode, 0,
          reason: 'logo generation failed: ${genLogo.stderr}');

      // 3. The project: the clip on the 1280x720 landscape
      //    canvas, exported through the real builder WITH the
      //    logo at the bottom right, 25% wide (320 px), solid.
      final project = Project(
        canvas: CanvasPreset.landscape169,
        quality: ExportQuality.p720,
        clips: [
          Clip(
            id: 'a',
            sourcePath: clipPath,
            fileName: 'clip.mp4',
            sourceDuration: const Duration(seconds: 2),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 2),
            sourceWidth: 640,
            sourceHeight: 360,
          ),
        ],
      );
      final args = FfmpegCommandBuilder().build(
        project: project,
        outputPath: outputPath,
        logo: LogoOverlay(
          filePath: logoPath,
          position: LogoPosition.bottomRight,
          sizePercent: 25,
          opacity: 100,
        ),
      );
      final run = await Process.run(ffmpeg, args);
      expect(run.exitCode, 0, reason: 'export failed: ${run.stderr}');
      expect(File(outputPath).existsSync(), isTrue);

      // 4. Probe two spots of a frame at t=1: the middle of
      //    where the logo lands, and the frame's centre. Each
      //    probe crops a 16x16 patch, shrinks it to one pixel
      //    and reads its raw RGB.
      Future<(int, int, int)> pixelAt(int x, int y) async {
        final probe = await Process.run(ffmpeg, [
          '-y',
          '-ss', '1',
          '-i', outputPath,
          '-vf', 'crop=16:16:$x:$y,scale=1:1',
          '-frames:v', '1',
          '-f', 'rawvideo',
          '-pix_fmt', 'rgb24',
          '${dir.path}/px_${x}_$y.bin',
        ]);
        expect(probe.exitCode, 0,
            reason: 'pixel probe failed: ${probe.stderr}');
        final bytes =
            await File('${dir.path}/px_${x}_$y.bin').readAsBytes();
        return (bytes[0], bytes[1], bytes[2]);
      }

      // The logo spans x 921..1242, y 538..698 (320x160 drawn at
      // the 3% margin): its middle is about (1080, 618).
      final logoPixel = await pixelAt(1072, 610);
      // The frame's centre: untouched clip blue.
      final centrePixel = await pixelAt(632, 352);

      // Red where the logo sits (the encode's colour conversion
      // shifts pure colours a little — the margins are wide).
      expect(logoPixel.$1, greaterThan(180), reason: 'logo pixel: $logoPixel');
      expect(logoPixel.$3, lessThan(110), reason: 'logo pixel: $logoPixel');
      // Blue in the centre: the logo reached nowhere else.
      expect(centrePixel.$3, greaterThan(180),
          reason: 'centre pixel: $centrePixel');
      expect(centrePixel.$1, lessThan(110),
          reason: 'centre pixel: $centrePixel');
    },
  );
}
