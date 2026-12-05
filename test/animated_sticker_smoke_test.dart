// animated_sticker_smoke_test.dart — WAVE 78 engine proof
// with the real ffmpeg: the whole animated-sticker path run
// by the production pieces — the real sticker service
// drawing the frames and encoding the APNG through the
// process runner, the real command builder compositing the
// placement into a real export — on a synthetic blue clip.
// The finished file is then measured, not eyeballed: a
// frame INSIDE the sticker's window must carry the
// colourway's yellow at the sticker's spot (over the blue),
// a frame AFTER the window must be plain blue again, and
// the rendered APNG itself must hold real transparency
// (its corner pixel's alpha is 0 — the alpha the WebM
// codecs silently flattened in the pre-wave measurements,
// which is why the stickers are APNG).
//
// Requires ffmpeg at /usr/bin (present on this VM). Skips
// itself on machines without it.

import 'dart:io';

import 'package:editor/engine/animated_sticker_service.dart';
import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/placed_sticker.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';

  // The test engine must be alive: the service draws its
  // frames through dart:ui.
  TestWidgetsFlutterBinding.ensureInitialized();

  // Builds the synthetic source in [dir]: 4 s of plain
  // blue, 320x180 at 30 fps, no sound.
  Future<String> makeSource(Directory dir) async {
    final path = '${dir.path}/source.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=blue:size=320x180:duration=4:rate=30',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'source generation failed: ${gen.stderr}');
    return path;
  }

  // One frame of the video at [path], [seconds] in, dumped
  // as raw RGB bytes (row-major, 3 bytes per pixel).
  Future<List<int>> frameRgb(
    String path,
    double seconds,
  ) async {
    final result = await Process.run(
      ffmpeg,
      [
        '-ss', '$seconds',
        '-i', path,
        '-frames:v', '1',
        '-f', 'rawvideo',
        '-pix_fmt', 'rgb24',
        '-',
      ],
      stdoutEncoding: null,
    );
    expect(result.exitCode, 0,
        reason: 'frame dump failed: ${result.stderr}');
    return result.stdout as List<int>;
  }

  // Whether any pixel in the box (x0..x1, y0..y1) of an
  // RGB frame [width] wide reads as the sticker's yellow
  // (the colourway's 255/210/31, with encoding slack).
  bool hasYellow(List<int> rgb, int width, int x0, int y0, int x1, int y1) {
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final at = (y * width + x) * 3;
        final r = rgb[at], g = rgb[at + 1], b = rgb[at + 2];
        if (r > 200 && g > 150 && g < 245 && b < 110) return true;
      }
    }
    return false;
  }

  test('a placed sticker renders, composites inside its window '
      'and is gone after it — measured on the real file', () async {
    // Skip on a machine without the tool.
    if (!File(ffmpeg).existsSync()) {
      markTestSkipped('ffmpeg not present');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('sticker_smoke_');
    try {
      final source = await makeSource(dir);
      // The real service over the real runner, its files
      // folder the scratch dir.
      final service = AppAnimatedStickerService(
        runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
        filesDirPath: () async => dir.path,
      );
      // The sticker: the word GO, Pop style, app yellow.
      final spec = AnimatedStickerSpec.textOf(
        'GO',
        TextStickerStyle.pop,
        StickerColourway.yellow,
      );
      final rendered = await service.ensureRendered(spec);
      expect(File(rendered).existsSync(), isTrue,
          reason: 'the APNG render must stand');
      final placedPath = await service.copyForProject(rendered);

      // The render's own transparency, measured: its first
      // frame's corner pixel must be fully see-through
      // (the words sit mid-frame; the corner is background).
      final apngFrame = await Process.run(
        ffmpeg,
        [
          '-i', rendered,
          '-frames:v', '1',
          '-f', 'rawvideo',
          '-pix_fmt', 'rgba',
          '-',
        ],
        stdoutEncoding: null,
      );
      expect(apngFrame.exitCode, 0,
          reason: 'APNG decode failed: ${apngFrame.stderr}');
      final apngBytes = apngFrame.stdout as List<int>;
      expect(apngBytes[3], 0,
          reason: 'the APNG corner must be transparent');

      // The project: the blue clip, the sticker placed at
      // 1 s for 2 s, centred, a third of the frame wide.
      final project = Project(
        canvas: CanvasPreset.landscape169,
        quality: ExportQuality.p720,
        clips: [
          Clip(
            id: 'a',
            sourcePath: source,
            fileName: 'source.mp4',
            sourceDuration: const Duration(seconds: 4),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 4),
            sourceWidth: 320,
            sourceHeight: 180,
            // The synthetic source is silent (the builder
            // generates its silence track itself).
            hasAudio: false,
          ),
        ],
        animatedStickers: [
          PlacedSticker(
            id: 'animsticker-1',
            spec: spec,
            renderPath: placedPath,
            at: const Duration(seconds: 1),
            duration: const Duration(seconds: 2),
            position: StickerPositionPreset.center,
            sizePercent: 32,
          ),
        ],
      );
      // The export, built the way the screen builds it:
      // the placement mapped to its overlay value.
      final sticker = project.animatedStickers.single;
      final outputPath = '${dir.path}/out.mp4';
      final args = FfmpegCommandBuilder().build(
        project: project,
        outputPath: outputPath,
        animatedStickers: [
          AnimatedStickerOverlay(
            filePath: sticker.renderPath,
            startSeconds: sticker.at.inMilliseconds / 1000,
            durationSeconds: sticker.duration.inMilliseconds / 1000,
            centerX: sticker.centerX,
            centerY: sticker.centerY,
            sizePercent: sticker.sizePercent,
          ),
        ],
      );
      final run = await Process.run(ffmpeg, args);
      expect(run.exitCode, 0, reason: 'export failed: ${run.stderr}');

      // The output is 1280x720. The sticker (32% wide,
      // centred) covers roughly x 435..845, y 250..470.
      const w = 1280;
      // INSIDE the window (t=2.0 — the sticker's loop is
      // mid-life there): the yellow must be present in the
      // sticker's box...
      final inside = await frameRgb(outputPath, 2.0);
      expect(
        hasYellow(inside, w, 435, 250, 845, 470),
        isTrue,
        reason: 'the sticker’s yellow must show inside its window',
      );
      // ...and the corner must still be the untouched blue.
      final cornerAt = (10 * w + 10) * 3;
      expect(inside[cornerAt], lessThan(60));
      expect(inside[cornerAt + 1], lessThan(60));
      expect(inside[cornerAt + 2], greaterThan(200));
      // AFTER the window (t=3.5): no yellow anywhere in
      // the box — the sticker left with its window.
      final after = await frameRgb(outputPath, 3.5);
      expect(
        hasYellow(after, w, 435, 250, 845, 470),
        isFalse,
        reason: 'the sticker must be gone after its window',
      );
    } finally {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
  });
}
