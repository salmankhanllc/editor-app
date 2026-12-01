// overlay_smoke_test.dart — END-TO-END picture-in-picture
// test with the real ffmpeg (the engine smoke tests' road): a
// 4-second red clip and a 2-second blue overlay (a video, then
// a photo) go through FfmpegCommandBuilder, and the exported
// frames are probed pixel by pixel — the overlay's corner is
// blue INSIDE its window (t=2), untouched outside it (t=0.5
// and t=3.5), the rest of the frame stays red, and the video
// runs its FULL 4 seconds (the proof that the overlay's end
// does not cut the video short). A third test (wave 30) runs
// the chroma key end to end: a green-screen overlay over a
// red main — keyed, the screen area shows red and the blue
// subject stays; unkeyed (the control), the green stays.
// Two more (wave 52) run a MOVE end to end: a left-to-right
// track puts the patch at the left early in its window and
// at the right near its end, and a Grow In widens the patch
// around its centre — the proofs that the placement and
// scale expressions animate on the real binary.
//
// Requires ffmpeg + ffprobe on the machine (present on this VM
// at /usr/bin). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/motion_track.dart';
import 'package:editor/models/overlay_settings.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The two overlay kinds share one proof: same project, same
  // window, same probes — only the file and its kind differ.
  for (final kind in ['video', 'image']) {
    test(
      'export with a $kind overlay paints it in its window only',
      () async {
        const ffmpeg = '/usr/bin/ffmpeg';
        const ffprobe = '/usr/bin/ffprobe';
        if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
          // Nothing to test with on this machine — say so and pass.
          // ignore: avoid_print
          print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
          return;
        }

        // A scratch folder for the media and the export.
        final dir = await Directory.systemTemp.createTemp('editor_ovl_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final clipPath = '${dir.path}/main.mp4';
        final overlayPath =
            '${dir.path}/overlay.${kind == 'image' ? 'png' : 'mp4'}';
        final outputPath = '${dir.path}/export_$kind.mp4';

        // 1. The main clip: 4 seconds of solid red, 320x240,
        //    with a silent audio track (the export's graph
        //    wants audio).
        final genClip = await Process.run(ffmpeg, [
          '-y',
          '-f', 'lavfi', '-i',
          'color=c=red:size=320x240:duration=4:rate=30',
          '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
          '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
          '-c:a', 'aac', '-shortest',
          clipPath,
        ]);
        expect(genClip.exitCode, 0,
            reason: 'clip generation failed: ${genClip.stderr}');

        // 2. The overlay media: solid blue, 160x120 — a
        //    2-second video, or a single-frame photo.
        final genOverlay = kind == 'image'
            ? await Process.run(ffmpeg, [
                '-y',
                '-f', 'lavfi', '-i',
                'color=c=blue:size=160x120:duration=0.04:rate=25',
                '-frames:v', '1',
                overlayPath,
              ])
            : await Process.run(ffmpeg, [
                '-y',
                '-f', 'lavfi', '-i',
                'color=c=blue:size=160x120:duration=2:rate=30',
                '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
                overlayPath,
              ]);
        expect(genOverlay.exitCode, 0,
            reason: 'overlay generation failed: ${genOverlay.stderr}');

        // 3. The project: the clip on the 1280x720 landscape
        //    canvas (the 4:3 clip letterboxes into the middle,
        //    red spanning x 160..1120), exported through the
        //    real builder WITH the overlay at the bottom right,
        //    50% wide (drawn 640x480, spanning roughly
        //    x 602..1242, y 218..698), over seconds 1–3.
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
          overlay: MediaOverlay(
            filePath: overlayPath,
            isImage: kind == 'image',
            position: OverlayPosition.bottomRight,
            sizePercent: 50,
            opacity: 100,
            startSeconds: 1,
            durationSeconds: 2,
          ),
        );
        final run = await Process.run(ffmpeg, args);
        expect(run.exitCode, 0, reason: 'export failed: ${run.stderr}');
        expect(File(outputPath).existsSync(), isTrue);

        // 4. The video runs its full length: the overlay's end
        //    at t=3 must NOT have cut it (the :shortest=1 trap
        //    the builder's note describes).
        final probe = await Process.run(ffprobe, [
          '-v', 'error',
          '-show_entries', 'format=duration',
          '-of', 'csv=p=0',
          outputPath,
        ]);
        expect(probe.exitCode, 0,
            reason: 'duration probe failed: ${probe.stderr}');
        final duration = double.parse(probe.stdout.toString().trim());
        expect(duration, greaterThan(3.9),
            reason: 'export duration: $duration');
        expect(duration, lessThan(4.2),
            reason: 'export duration: $duration');

        // 5. Probe pixels: crop a 16x16 patch at (x, y) of the
        //    frame at time t, shrink it to one pixel and read
        //    its raw RGB (the logo smoke test's probe).
        Future<(int, int, int)> pixelAt(double t, int x, int y) async {
          final probeFile = '${dir.path}/px_${t}_${x}_$y.bin';
          final grab = await Process.run(ffmpeg, [
            '-y',
            '-ss', '$t',
            '-i', outputPath,
            '-vf', 'crop=16:16:$x:$y,scale=1:1',
            '-frames:v', '1',
            '-f', 'rawvideo',
            '-pix_fmt', 'rgb24',
            probeFile,
          ]);
          expect(grab.exitCode, 0,
              reason: 'pixel probe failed: ${grab.stderr}');
          final bytes = await File(probeFile).readAsBytes();
          expect(bytes.length, greaterThanOrEqualTo(3),
              reason: 'no frame at t=$t');
          return (bytes[0], bytes[1], bytes[2]);
        }

        // A spot inside the overlay's rectangle but OUTSIDE the
        // letterboxed red picture (the black pad): blue can
        // only arrive there via the overlay.
        const spotX = 1200;
        const spotY = 650;

        // Before the window (t=0.5): the spot is plain black
        // pad — no blue, no red.
        final before = await pixelAt(0.5, spotX, spotY);
        expect(before.$3, lessThan(110), reason: 'before: $before');
        expect(before.$1, lessThan(110), reason: 'before: $before');

        // Inside the window (t=2): the spot is the overlay's
        // blue.
        final during = await pixelAt(2, spotX, spotY);
        expect(during.$3, greaterThan(180), reason: 'during: $during');
        expect(during.$1, lessThan(110), reason: 'during: $during');

        // After the window (t=3.5): the overlay is gone again.
        final after = await pixelAt(3.5, spotX, spotY);
        expect(after.$3, lessThan(110), reason: 'after: $after');
        expect(after.$1, lessThan(110), reason: 'after: $after');

        // The main picture away from the overlay (left of it,
        // mid-height) stays red even inside the window.
        final main = await pixelAt(2, 300, 360);
        expect(main.$1, greaterThan(180), reason: 'main: $main');
        expect(main.$3, lessThan(110), reason: 'main: $main');
      },
    );
  }

  // The FREE place (wave 43), end to end with the real
  // ffmpeg: the overlay's centre pinned to the model's
  // corner (0.05 across, 0.05 down) — a big overlay whose
  // centre hugs the top-left: most of it hangs off the
  // frame's top and left, and the part that lands paints
  // blue inside its window only, while the frame's far
  // corner stays the red main. The export must succeed with
  // the centre that close to the edge (the pinned range is
  // the promise that it always renders).
  test('a free place at the pinned corner renders inside '
      'the frame', () async {
    const ffmpeg = '/usr/bin/ffmpeg';
    const ffprobe = '/usr/bin/ffprobe';
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // A scratch folder for the media and the export.
    final dir = await Directory.systemTemp.createTemp('editor_free_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final clipPath = '${dir.path}/main.mp4';
    final overlayPath = '${dir.path}/overlay.mp4';
    final outputPath = '${dir.path}/export.mp4';

    // 1. The main clip: 4 seconds of solid red at 320x180 —
    //    the canvas's own 16:9 shape, so red fills the whole
    //    exported frame with no letterbox anywhere.
    final genClip = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=red:size=320x180:duration=4:rate=30',
      '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      clipPath,
    ]);
    expect(genClip.exitCode, 0,
        reason: 'clip generation failed: ${genClip.stderr}');

    // 2. The overlay: 2 seconds of solid blue, 160x120.
    final genOverlay = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=blue:size=160x120:duration=2:rate=30',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      overlayPath,
    ]);
    expect(genOverlay.exitCode, 0,
        reason: 'overlay generation failed: ${genOverlay.stderr}');

    // 3. The project: the red clip on the 1280x720 landscape
    //    canvas. The overlay is 50% wide — drawn 640x480 —
    //    with its CENTRE at the pinned corner (0.05, 0.05) =
    //    frame (64, 36): it spans x -256..384, y -204..276,
    //    so its bottom-right part paints the frame's top-left
    //    over seconds 1–3.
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
          sourceHeight: 180,
        ),
      ],
    );
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: outputPath,
      overlay: MediaOverlay(
        filePath: overlayPath,
        isImage: false,
        position: OverlayPosition.bottomRight,
        freeX: OverlaySettings.freeMin,
        freeY: OverlaySettings.freeMin,
        sizePercent: 50,
        opacity: 100,
        startSeconds: 1,
        durationSeconds: 2,
      ),
    );
    final run = await Process.run(ffmpeg, args);
    expect(run.exitCode, 0, reason: 'export failed: ${run.stderr}');
    expect(File(outputPath).existsSync(), isTrue);

    // Probes one pixel of the export's frame at time t (the
    // crop-and-shrink probe the tests above use).
    Future<(int, int, int)> pixelAt(double t, int x, int y) async {
      final probeFile = '${dir.path}/px_${t}_${x}_$y.bin';
      final grab = await Process.run(ffmpeg, [
        '-y',
        '-ss', '$t',
        '-i', outputPath,
        '-vf', 'crop=16:16:$x:$y,scale=1:1',
        '-frames:v', '1',
        '-f', 'rawvideo',
        '-pix_fmt', 'rgb24',
        probeFile,
      ]);
      expect(grab.exitCode, 0,
          reason: 'pixel probe failed: ${grab.stderr}');
      final bytes = await File(probeFile).readAsBytes();
      expect(bytes.length, greaterThanOrEqualTo(3),
          reason: 'no frame at t=$t');
      return (bytes[0], bytes[1], bytes[2]);
    }

    // Inside the window (t=2), the frame's top-left — well
    // inside the overlay's landed part — is the overlay's
    // blue, NOT the bottom-right spot the settings also name.
    final during = await pixelAt(2, 100, 100);
    expect(during.$3, greaterThan(180), reason: 'during: $during');
    expect(during.$1, lessThan(110), reason: 'during: $during');

    // The frame's far corner stays the red main even inside
    // the window.
    final far = await pixelAt(2, 1200, 650);
    expect(far.$1, greaterThan(180), reason: 'far: $far');
    expect(far.$3, lessThan(110), reason: 'far: $far');

    // Before the window (t=0.5) the top-left is red again.
    final before = await pixelAt(0.5, 100, 100);
    expect(before.$1, greaterThan(180), reason: 'before: $before');
    expect(before.$3, lessThan(110), reason: 'before: $before');
  });

  // The blend mixes (wave 49), end to end with the real
  // ffmpeg: a mid-grey main (128,128,128) and a solid
  // colour overlay (200,100,50). Multiply must land on the
  // channel-wise product (100,50,25) and Screen on the
  // screen formula (228,178,153) — within encoder tolerance
  // — INSIDE the overlay's rectangle and window only: the
  // rest of the frame, and the moments outside the window,
  // stay plain grey, and the video runs its full length.
  for (final (blend, want) in [
    (OverlayBlend.multiply, (100, 50, 25)),
    (OverlayBlend.screen, (228, 178, 153)),
  ]) {
    test('blend ${blend.name}: the overlay mixes with the '
        'picture inside its rectangle only', () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }

      // A scratch folder for the media and the export.
      final dir = await Directory.systemTemp.createTemp('editor_mix_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final clipPath = '${dir.path}/main.mp4';
      final overlayPath = '${dir.path}/overlay.mp4';
      final outputPath = '${dir.path}/export_${blend.name}.mp4';

      // 1. The main clip: 4 seconds of solid mid-grey at
      //    320x180 — the canvas's own 16:9 shape, so grey
      //    fills the whole exported frame.
      final genClip = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=0x808080:size=320x180:duration=4:rate=30',
        '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-shortest',
        clipPath,
      ]);
      expect(genClip.exitCode, 0,
          reason: 'clip generation failed: ${genClip.stderr}');

      // 2. The overlay: 2 seconds of the solid colour
      //    (200,100,50) at 160x120.
      final genOverlay = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=0xC86432:size=160x120:duration=2:rate=30',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        overlayPath,
      ]);
      expect(genOverlay.exitCode, 0,
          reason: 'overlay generation failed: ${genOverlay.stderr}');

      // 3. The project: the grey clip on the 1280x720
      //    landscape canvas. The overlay is 50% wide — drawn
      //    640x480 (its own 4:3 shape) at the bottom right,
      //    spanning roughly x 602..1242, y 218..698 — over
      //    seconds 1–3, mixed with the chosen blend.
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
            sourceHeight: 180,
          ),
        ],
      );
      final args = FfmpegCommandBuilder().build(
        project: project,
        outputPath: outputPath,
        overlay: MediaOverlay(
          filePath: overlayPath,
          isImage: false,
          position: OverlayPosition.bottomRight,
          sizePercent: 50,
          opacity: 100,
          startSeconds: 1,
          durationSeconds: 2,
          blend: blend,
        ),
      );
      final run = await Process.run(ffmpeg, args);
      expect(run.exitCode, 0, reason: 'export failed: ${run.stderr}');
      expect(File(outputPath).existsSync(), isTrue);

      // 4. The video runs its full length (the blend span
      //    must not shorten it either).
      final probe = await Process.run(ffprobe, [
        '-v', 'error',
        '-show_entries', 'format=duration',
        '-of', 'csv=p=0',
        outputPath,
      ]);
      expect(probe.exitCode, 0,
          reason: 'duration probe failed: ${probe.stderr}');
      final duration = double.parse(probe.stdout.toString().trim());
      expect(duration, greaterThan(3.9),
          reason: 'export duration: $duration');
      expect(duration, lessThan(4.2),
          reason: 'export duration: $duration');

      // 5. Probe pixels (the crop-and-shrink probe the
      //    tests above use).
      Future<(int, int, int)> pixelAt(double t, int x, int y) async {
        final probeFile = '${dir.path}/px_${t}_${x}_$y.bin';
        final grab = await Process.run(ffmpeg, [
          '-y',
          '-ss', '$t',
          '-i', outputPath,
          '-vf', 'crop=16:16:$x:$y,scale=1:1',
          '-frames:v', '1',
          '-f', 'rawvideo',
          '-pix_fmt', 'rgb24',
          probeFile,
        ]);
        expect(grab.exitCode, 0,
            reason: 'pixel probe failed: ${grab.stderr}');
        final bytes = await File(probeFile).readAsBytes();
        expect(bytes.length, greaterThanOrEqualTo(3),
            reason: 'no frame at t=$t');
        return (bytes[0], bytes[1], bytes[2]);
      }

      // Asserts a pixel is the grey main (128 per channel),
      // give or take the encoder's few steps.
      void expectGrey((int, int, int) px, String where) {
        for (final channel in [px.$1, px.$2, px.$3]) {
          expect(channel, inInclusiveRange(112, 144),
              reason: '$where should be grey: $px');
        }
      }

      // Inside the rectangle, inside the window (t=2): the
      // blend formula's answer, channel by channel.
      final during = await pixelAt(2, 900, 460);
      expect(during.$1, inInclusiveRange(want.$1 - 16, want.$1 + 16),
          reason: 'during R (${blend.name}): $during, want $want');
      expect(during.$2, inInclusiveRange(want.$2 - 16, want.$2 + 16),
          reason: 'during G (${blend.name}): $during, want $want');
      expect(during.$3, inInclusiveRange(want.$3 - 16, want.$3 + 16),
          reason: 'during B (${blend.name}): $during, want $want');

      // Outside the rectangle, same moment: untouched grey.
      expectGrey(await pixelAt(2, 100, 100), 'outside rect');

      // Inside the rectangle but outside the window: the
      // overlay never lands, before or after.
      expectGrey(await pixelAt(0.5, 900, 460), 'before window');
      expectGrey(await pixelAt(3.5, 900, 460), 'after window');
    });
  }

  // The chroma key (wave 30), end to end with the real
  // ffmpeg: a green-screen overlay (green everywhere but a
  // blue square in its middle) laid over a red main video.
  // With the key ON, the frame's green area shows the RED
  // main through the removed background while the middle
  // stays BLUE (the subject survived); with the key OFF (the
  // control), the green area stays GREEN.
  test('chroma key removes the green screen and keeps the '
      'subject', () async {
    const ffmpeg = '/usr/bin/ffmpeg';
    const ffprobe = '/usr/bin/ffprobe';
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // A scratch folder for the media and the exports.
    final dir = await Directory.systemTemp.createTemp('editor_chroma_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final clipPath = '${dir.path}/main.mp4';
    final overlayPath = '${dir.path}/screen.mp4';

    // 1. The main clip: 3 seconds of solid red at 320x180 —
    //    the canvas's own 16:9 shape, so red fills the whole
    //    exported frame with no letterbox anywhere.
    final genClip = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=red:size=320x180:duration=3:rate=30',
      '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      clipPath,
    ]);
    expect(genClip.exitCode, 0,
        reason: 'clip generation failed: ${genClip.stderr}');

    // 2. The overlay: 3 seconds of pure green with a blue
    //    square in the middle (the "subject" standing in
    //    front of the screen).
    final genOverlay = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=0x00FF00:size=320x180:duration=3:rate=30,'
          'drawbox=x=110:y=40:w=100:h=100:color=0x0000FF:t=fill',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      overlayPath,
    ]);
    expect(genOverlay.exitCode, 0,
        reason: 'overlay generation failed: ${genOverlay.stderr}');

    // 3. The project: the red clip on the 1280x720 landscape
    //    canvas. The overlay sits CENTRED at 80% of the frame
    //    width — drawn 1024x576 at (128, 72) — so its blue
    //    square lands at frame (480..800, 200..520) and its
    //    green fills the rest of that rectangle.
    final project = Project(
      canvas: CanvasPreset.landscape169,
      quality: ExportQuality.p720,
      clips: [
        Clip(
          id: 'a',
          sourcePath: clipPath,
          fileName: 'main.mp4',
          sourceDuration: const Duration(seconds: 3),
          trimStart: Duration.zero,
          trimEnd: const Duration(seconds: 3),
          sourceWidth: 320,
          sourceHeight: 180,
        ),
      ],
    );

    // Exports the project with the overlay, keyed or not, and
    // returns the output path.
    Future<String> exportWith({required bool keyed}) async {
      final outputPath = '${dir.path}/export_${keyed ? 'on' : 'off'}.mp4';
      final args = FfmpegCommandBuilder().build(
        project: project,
        outputPath: outputPath,
        overlay: MediaOverlay(
          filePath: overlayPath,
          isImage: false,
          position: OverlayPosition.center,
          sizePercent: 80,
          opacity: 100,
          startSeconds: 0,
          durationSeconds: null,
          chromaEnabled: keyed,
          chromaColor: ChromaColor.green,
          chromaStrength: 40,
        ),
      );
      final run = await Process.run(ffmpeg, args);
      expect(run.exitCode, 0,
          reason: 'export (keyed=$keyed) failed: ${run.stderr}');
      expect(File(outputPath).existsSync(), isTrue);
      return outputPath;
    }

    // Probes one pixel of [file]'s frame at time t (the wave
    // above's crop-and-shrink probe).
    Future<(int, int, int)> pixelAt(
      String file,
      double t,
      int x,
      int y,
    ) async {
      final probeFile = '${dir.path}/px_${file.split('/').last}_${t}_${x}_$y.bin';
      final grab = await Process.run(ffmpeg, [
        '-y',
        '-ss', '$t',
        '-i', file,
        '-vf', 'crop=16:16:$x:$y,scale=1:1',
        '-frames:v', '1',
        '-f', 'rawvideo',
        '-pix_fmt', 'rgb24',
        probeFile,
      ]);
      expect(grab.exitCode, 0,
          reason: 'pixel probe failed: ${grab.stderr}');
      final bytes = await File(probeFile).readAsBytes();
      expect(bytes.length, greaterThanOrEqualTo(3),
          reason: 'no frame at t=$t');
      return (bytes[0], bytes[1], bytes[2]);
    }

    // A spot inside the overlay's rectangle but in its GREEN
    // area (overlay-relative (72, 68) — the square starts far
    // to the right and lower), and the frame's centre, which
    // the blue square covers.
    const greenX = 200;
    const greenY = 140;
    const midX = 640;
    const midY = 360;

    // KEY ON: the green is gone — the red main shows where
    // the screen was — and the blue subject survived whole.
    final keyedPath = await exportWith(keyed: true);
    final keyedScreen = await pixelAt(keyedPath, 1.5, greenX, greenY);
    expect(keyedScreen.$1, greaterThan(180),
        reason: 'keyed screen spot should be the red main: '
            '$keyedScreen');
    expect(keyedScreen.$2, lessThan(110),
        reason: 'keyed screen spot should be the red main: '
            '$keyedScreen');
    final keyedMid = await pixelAt(keyedPath, 1.5, midX, midY);
    expect(keyedMid.$3, greaterThan(180),
        reason: 'keyed centre should stay blue: $keyedMid');
    expect(keyedMid.$1, lessThan(110),
        reason: 'keyed centre should stay blue: $keyedMid');

    // KEY OFF (the control): the same spots show the overlay
    // exactly as filmed — green screen, blue subject.
    final plainPath = await exportWith(keyed: false);
    final plainScreen = await pixelAt(plainPath, 1.5, greenX, greenY);
    expect(plainScreen.$2, greaterThan(180),
        reason: 'unkeyed screen spot should stay green: '
            '$plainScreen');
    expect(plainScreen.$1, lessThan(110),
        reason: 'unkeyed screen spot should stay green: '
            '$plainScreen');
    final plainMid = await pixelAt(plainPath, 1.5, midX, midY);
    expect(plainMid.$3, greaterThan(180),
        reason: 'unkeyed centre should stay blue: $plainMid');
  });

  // The MOVE (wave 52), end to end with the real ffmpeg: a
  // blue overlay carrying a hand-built left-to-right track
  // over its window (1–3) — the patch sits at the LEFT early
  // in the window and at the RIGHT near its end, and is
  // nowhere before the window opens. This is the proof the
  // placement EXPRESSIONS move the real picture (the builder
  // tests pin the strings; only a render can prove ffmpeg
  // walks them per frame). The no-move control is the first
  // test above: without a track the patch never moves.
  test('a moved overlay travels from left to right across '
      'its window', () async {
    const ffmpeg = '/usr/bin/ffmpeg';
    const ffprobe = '/usr/bin/ffprobe';
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // A scratch folder for the media and the export.
    final dir = await Directory.systemTemp.createTemp('editor_move_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final clipPath = '${dir.path}/main.mp4';
    final overlayPath = '${dir.path}/overlay.mp4';
    final outputPath = '${dir.path}/export.mp4';

    // 1. The main clip: 4 seconds of solid red at 320x180 —
    //    the canvas's own 16:9 shape, so red fills the whole
    //    exported frame.
    final genClip = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=red:size=320x180:duration=4:rate=30',
      '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      clipPath,
    ]);
    expect(genClip.exitCode, 0,
        reason: 'clip generation failed: ${genClip.stderr}');

    // 2. The overlay: 2 seconds of solid blue, 160x120.
    final genOverlay = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=blue:size=160x120:duration=2:rate=30',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      overlayPath,
    ]);
    expect(genOverlay.exitCode, 0,
        reason: 'overlay generation failed: ${genOverlay.stderr}');

    // 3. The project: the red clip on the 1280x720 landscape
    //    canvas. The overlay is 50% wide — drawn 640x480 —
    //    over seconds 1–3, carrying a linear track from the
    //    centre (0.12, 0.5) to (0.88, 0.5): its centre rides
    //    x 154 → 1126 while its height stays mid-frame (the
    //    patch spans y 120..600 throughout).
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
          sourceHeight: 180,
        ),
      ],
    );
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: outputPath,
      overlay: MediaOverlay(
        filePath: overlayPath,
        isImage: false,
        position: OverlayPosition.bottomRight,
        sizePercent: 50,
        opacity: 100,
        startSeconds: 1,
        durationSeconds: 2,
        motion: const MotionTrack(keys: [
          MotionKey(t: 0, x: 0.12, y: 0.5, scale: 1),
          MotionKey(t: 2, x: 0.88, y: 0.5, scale: 1),
        ]),
      ),
    );
    final run = await Process.run(ffmpeg, args);
    expect(run.exitCode, 0, reason: 'export failed: ${run.stderr}');
    expect(File(outputPath).existsSync(), isTrue);

    // The video runs its full length (the move changes
    // nothing about the windowing).
    final probe = await Process.run(ffprobe, [
      '-v', 'error',
      '-show_entries', 'format=duration',
      '-of', 'csv=p=0',
      outputPath,
    ]);
    final duration = double.parse(probe.stdout.toString().trim());
    expect(duration, greaterThan(3.9),
        reason: 'export duration: $duration');

    // Probe pixels (the same crop-to-one-pixel reader as
    // above).
    Future<(int, int, int)> pixelAt(double t, int x, int y) async {
      final probeFile = '${dir.path}/px_${t}_${x}_$y.bin';
      final grab = await Process.run(ffmpeg, [
        '-y',
        '-ss', '$t',
        '-i', outputPath,
        '-vf', 'crop=16:16:$x:$y,scale=1:1',
        '-frames:v', '1',
        '-f', 'rawvideo',
        '-pix_fmt', 'rgb24',
        probeFile,
      ]);
      expect(grab.exitCode, 0,
          reason: 'pixel probe failed: ${grab.stderr}');
      final bytes = await File(probeFile).readAsBytes();
      expect(bytes.length, greaterThanOrEqualTo(3),
          reason: 'no frame at t=$t');
      return (bytes[0], bytes[1], bytes[2]);
    }

    // Two probe spots on the path's height: LEFT (450, 360)
    // and RIGHT (1100, 360).
    // Before the window (t=0.5): both are the red main.
    final beforeLeft = await pixelAt(0.5, 450, 360);
    expect(beforeLeft.$1, greaterThan(180),
        reason: 'before, left should be red: $beforeLeft');
    expect(beforeLeft.$3, lessThan(110),
        reason: 'before, left should be red: $beforeLeft');
    // Early in the window (t=1.2, a tenth into the journey:
    // centre x ≈ 251, the patch spans −69..571): LEFT is
    // blue, RIGHT is still red.
    final earlyLeft = await pixelAt(1.2, 450, 360);
    expect(earlyLeft.$3, greaterThan(180),
        reason: 'early, left should be blue: $earlyLeft');
    expect(earlyLeft.$1, lessThan(110),
        reason: 'early, left should be blue: $earlyLeft');
    final earlyRight = await pixelAt(1.2, 1100, 360);
    expect(earlyRight.$1, greaterThan(180),
        reason: 'early, right should be red: $earlyRight');
    expect(earlyRight.$3, lessThan(110),
        reason: 'early, right should be red: $earlyRight');
    // Late in the window (t=2.8, nine tenths in: centre
    // x ≈ 1029, the patch spans 709..1349): the picture has
    // swapped — LEFT is red again, RIGHT is blue.
    final lateLeft = await pixelAt(2.8, 450, 360);
    expect(lateLeft.$1, greaterThan(180),
        reason: 'late, left should be red: $lateLeft');
    expect(lateLeft.$3, lessThan(110),
        reason: 'late, left should be red: $lateLeft');
    final lateRight = await pixelAt(2.8, 1100, 360);
    expect(lateRight.$3, greaterThan(180),
        reason: 'late, right should be blue: $lateRight');
    expect(lateRight.$1, lessThan(110),
        reason: 'late, right should be blue: $lateRight');
  });

  // The GROW (wave 52), end to end: a Grow In track at the
  // frame's centre — early in its half-second the patch is
  // still small (a spot near the centre is blue, a spot
  // further out is not yet covered), and once grown the
  // same outer spot IS covered. The proof that the animated
  // scale in the preparation really animates — the failure
  // it guards against (a format filter after the scale)
  // freezes the size at its first frame, which would leave
  // the outer spot red at the end too.
  test('a growing overlay widens around its centre', () async {
    const ffmpeg = '/usr/bin/ffmpeg';
    if (!File(ffmpeg).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg not found at /usr/bin.');
      return;
    }

    // A scratch folder for the media and the export.
    final dir = await Directory.systemTemp.createTemp('editor_grow_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final clipPath = '${dir.path}/main.mp4';
    final overlayPath = '${dir.path}/overlay.mp4';
    final outputPath = '${dir.path}/export.mp4';

    // The same red main and blue overlay as the move test.
    final genClip = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=red:size=320x180:duration=4:rate=30',
      '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      clipPath,
    ]);
    expect(genClip.exitCode, 0,
        reason: 'clip generation failed: ${genClip.stderr}');
    final genOverlay = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=blue:size=160x120:duration=2:rate=30',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      overlayPath,
    ]);
    expect(genOverlay.exitCode, 0,
        reason: 'overlay generation failed: ${genOverlay.stderr}');

    // The overlay over seconds 1–3 at 50% (full size
    // 640x480, centred on the frame's centre), carrying the
    // named Grow In authored at that centre: scale 0.3 →
    // 1 over the window's first half-second.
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
          sourceHeight: 180,
        ),
      ],
    );
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: outputPath,
      overlay: MediaOverlay(
        filePath: overlayPath,
        isImage: false,
        position: OverlayPosition.center,
        sizePercent: 50,
        opacity: 100,
        startSeconds: 1,
        durationSeconds: 2,
        motion: overlayMoveTrack(
          OverlayMove.growIn,
          centreX: 0.5,
          centreY: 0.5,
          windowSeconds: 2,
        ),
      ),
    );
    final run = await Process.run(ffmpeg, args);
    expect(run.exitCode, 0, reason: 'export failed: ${run.stderr}');

    // Probe pixels (the same reader as above).
    Future<(int, int, int)> pixelAt(double t, int x, int y) async {
      final probeFile = '${dir.path}/px_${t}_${x}_$y.bin';
      final grab = await Process.run(ffmpeg, [
        '-y',
        '-ss', '$t',
        '-i', outputPath,
        '-vf', 'crop=16:16:$x:$y,scale=1:1',
        '-frames:v', '1',
        '-f', 'rawvideo',
        '-pix_fmt', 'rgb24',
        probeFile,
      ]);
      expect(grab.exitCode, 0,
          reason: 'pixel probe failed: ${grab.stderr}');
      final bytes = await File(probeFile).readAsBytes();
      expect(bytes.length, greaterThanOrEqualTo(3),
          reason: 'no frame at t=$t');
      return (bytes[0], bytes[1], bytes[2]);
    }

    // Early (t=1.05 — the probe reads the frame at 1.0667,
    // the first at or after the seek: the grow is a fifteenth
    // done, the patch about 424 wide, spanning x 428..851):
    // the near spot (500, 360) is already blue, the far spot
    // (380, 360) is still red.
    final earlyNear = await pixelAt(1.05, 500, 360);
    expect(earlyNear.$3, greaterThan(180),
        reason: 'early, near should be blue: $earlyNear');
    final earlyFar = await pixelAt(1.05, 380, 360);
    expect(earlyFar.$1, greaterThan(180),
        reason: 'early, far should still be red: $earlyFar');
    expect(earlyFar.$3, lessThan(110),
        reason: 'early, far should still be red: $earlyFar');
    // Grown (t=2.9, full 640 wide, spanning 320..960): the
    // far spot is covered now.
    final grownFar = await pixelAt(2.9, 380, 360);
    expect(grownFar.$3, greaterThan(180),
        reason: 'grown, far should be blue: $grownFar');
    expect(grownFar.$1, lessThan(110),
        reason: 'grown, far should be blue: $grownFar');
  });
}
