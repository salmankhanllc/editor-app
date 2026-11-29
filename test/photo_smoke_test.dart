// photo_smoke_test.dart — END-TO-END photo engine test with the
// real ffmpeg: a real JPEG photo runs through PhotoCommandBuilder
// + ProcessFfmpegRunner (the exact code the photo Save uses) and
// through the photo preview service, and the outputs are ffprobed
// and pixel-checked: dimensions must equal the canvas maths, and
// the graded picture must genuinely differ from the plain one.
//
// Requires ffmpeg + ffprobe on the machine (present on this VM at
// /usr/bin). Skips itself on machines without them.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/photo_command_builder.dart';
import 'package:editor/engine/photo_preview_service.dart';
import 'package:editor/engine/title_png.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // True when this machine has the tools the test needs.
  bool toolsPresent() =>
      File(ffmpeg).existsSync() && File(ffprobe).existsSync();

  // Generates a real 640x480 JPEG photo (one testsrc2 frame) in
  // [dir] and returns its path.
  Future<String> makePhoto(Directory dir) async {
    final photoPath = '${dir.path}/photo.jpg';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i', 'testsrc2=duration=1:size=640x480:rate=1',
      '-frames:v', '1',
      '-q:v', '2',
      photoPath,
    ]);
    expect(gen.exitCode, 0,
        reason: 'photo generation failed: ${gen.stderr}');
    return photoPath;
  }

  // ffprobes [path] for (width, height, codecName).
  Future<(int, int, String)> probeImage(String path) async {
    final run = await Process.run(ffprobe, [
      '-v', 'error',
      '-select_streams', 'v:0',
      '-show_entries', 'stream=width,height,codec_name',
      '-of', 'json',
      path,
    ]);
    expect(run.exitCode, 0);
    final json = jsonDecode(run.stdout as String) as Map<String, dynamic>;
    final stream = (json['streams'] as List).first as Map<String, dynamic>;
    return (
      stream['width'] as int,
      stream['height'] as int,
      stream['codec_name'] as String,
    );
  }

  // The mean absolute per-channel difference between two pictures
  // of the same size, read as raw RGB: 0 = identical pictures.
  Future<double> meanDifference(String aPath, String bPath) async {
    // Decodes one picture to raw RGB bytes.
    Future<List<int>> rawRgb(String path) async {
      final run = await Process.run(
        ffmpeg,
        [
          '-v', 'error',
          '-i', path,
          '-f', 'rawvideo', '-pix_fmt', 'rgb24',
          '-',
        ],
        stdoutEncoding: null,
      );
      expect(run.exitCode, 0);
      return run.stdout as List<int>;
    }

    final a = await rawRgb(aPath);
    final b = await rawRgb(bPath);
    expect(a.length, b.length,
        reason: 'the two pictures must have the same size');
    // Sum the absolute differences, then average per channel.
    var total = 0;
    for (var i = 0; i < a.length; i++) {
      total += (a[i] - b[i]).abs();
    }
    return total / a.length;
  }

  test(
    'photo export: filter + title + sticker + turn + 1:1 in one run',
    () async {
      if (!toolsPresent()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      // The title/sticker drawers need the test binding for dart:ui.
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('photo_smoke_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final photoPath = await makePhoto(dir);

      // The edit: vivid grade, one turn right, square canvas, a
      // title on top and a badge sticker at the bottom. The photo
      // is 640x480; turned it stands 480x640; square crops it to
      // exactly 480x480.
      final edit = PhotoEdit(
        sourcePath: photoPath,
        sourceWidth: 640,
        sourceHeight: 480,
        filter: const FilterSettings(preset: VideoFilterPreset.vivid),
        canvas: PhotoCanvas.square11,
        quarterTurns: 1,
      );
      expect(photoOutputSize(edit), (width: 480, height: 480));

      // The overlay PNGs, drawn the way the Save flow draws them:
      // at the export's own width, through the app's renderer.
      final titlePath = await TitlePngRenderer().render(
        settings: const TitleSettings(text: 'Hello'),
        exportWidth: 480,
        outputPath: '${dir.path}/title.png',
      );
      final badgePath = await TitlePngRenderer().renderBadge(
        badge: StickerBadge.subscribe,
        size: TitleSize.medium,
        exportWidth: 480,
        outputPath: '${dir.path}/badge.png',
      );

      // Run the export through the app's own builder + runner.
      final outputPath = '${dir.path}/saved.jpg';
      final args = const PhotoCommandBuilder().build(
        edit: edit,
        outputPath: outputPath,
        title: TitleOverlay(
          pngPath: titlePath,
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
        ),
        sticker: StickerOverlay(
          pngPath: badgePath,
          position: TitlePosition.bottom,
          timing: TitleTiming.wholeVideo,
        ),
      );
      final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
          .run(args, outputPath: outputPath);
      expect(result.success, isTrue,
          reason: 'photo export failed: ${result.errorMessage}');

      // The output is a real JPEG at exactly the canvas size.
      final (w, h, codec) = await probeImage(outputPath);
      expect(codec, 'mjpeg');
      expect((w, h), (480, 480));

      // And its pixels are genuinely graded: against a neutral
      // export of the same turn + canvas, the vivid picture must
      // differ clearly (testsrc2 is all saturated colour, so a
      // saturation/contrast grade moves it a lot).
      final plainPath = '${dir.path}/plain.jpg';
      final plainArgs = const PhotoCommandBuilder().build(
        edit: PhotoEdit(
          sourcePath: photoPath,
          sourceWidth: 640,
          sourceHeight: 480,
          canvas: PhotoCanvas.square11,
          quarterTurns: 1,
        ),
        outputPath: plainPath,
      );
      final plainResult =
          await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
              .run(plainArgs, outputPath: plainPath);
      expect(plainResult.success, isTrue,
          reason: 'plain export failed: ${plainResult.errorMessage}');
      final difference = await meanDifference(outputPath, plainPath);
      expect(difference, greaterThan(2.0),
          reason: 'mean channel difference was only $difference');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'photo export: a neutral edit re-encodes at the source size',
    () async {
      if (!toolsPresent()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('photo_plain_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final photoPath = await makePhoto(dir);

      // Nothing chosen at all: the output must still be a valid
      // JPEG re-encode at the photo's own 640x480.
      final outputPath = '${dir.path}/saved.jpg';
      final args = const PhotoCommandBuilder().build(
        edit: PhotoEdit(
          sourcePath: photoPath,
          sourceWidth: 640,
          sourceHeight: 480,
        ),
        outputPath: outputPath,
      );
      final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
          .run(args, outputPath: outputPath);
      expect(result.success, isTrue,
          reason: 'photo export failed: ${result.errorMessage}');
      final (w, h, codec) = await probeImage(outputPath);
      expect(codec, 'mjpeg');
      expect((w, h), (640, 480));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'photo preview service renders, grades and caches',
    () async {
      if (!toolsPresent()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('photo_prev_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final photoPath = await makePhoto(dir);
      // The service over the real runner, with its cache in the
      // test's own folder.
      final cacheDir = Directory('${dir.path}/cache');
      final service = FfmpegPhotoPreviewService(
        runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
        cacheDirOverride: cacheDir,
      );

      // A vivid edit: the preview lands, is a real JPEG, and —
      // the photo being only 640 wide — keeps the photo's size.
      final edit = PhotoEdit(
        sourcePath: photoPath,
        sourceWidth: 640,
        sourceHeight: 480,
        filter: const FilterSettings(preset: VideoFilterPreset.vivid),
      );
      final preview = await service.previewFor(edit);
      expect(preview, isNotNull);
      final (w, h, codec) = await probeImage(preview!.path);
      expect(codec, 'mjpeg');
      expect((w, h), (640, 480));

      // The graded preview differs from the plain photo (same
      // check as the export test: vivid moves testsrc2 a lot).
      final plain = await service.previewFor(
        PhotoEdit(sourcePath: photoPath, sourceWidth: 640, sourceHeight: 480),
      );
      expect(plain, isNotNull);
      expect(
        await meanDifference(preview.path, plain!.path),
        greaterThan(2.0),
      );

      // Asking again is a cache hit: the very same file, and no
      // new file appears in the cache folder.
      final filesBefore = await cacheDir.list().length;
      final again = await service.previewFor(edit);
      expect(again!.path, preview.path);
      expect(await cacheDir.list().length, filesBefore);

      // A missing photo answers null, never throws.
      expect(
        await service.previewFor(
          const PhotoEdit(sourcePath: '/no/such/photo.jpg'),
        ),
        isNull,
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
