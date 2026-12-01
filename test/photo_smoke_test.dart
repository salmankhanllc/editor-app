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
import 'dart:math';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/photo_command_builder.dart';
import 'package:editor/engine/photo_preview_service.dart';
import 'package:editor/engine/title_png.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/double_exposure.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/photo_colour.dart';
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
    'photo export: blur + colour backgrounds fill the shape whole',
    () async {
      if (!toolsPresent()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('photo_fill_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      // A halves photo: left half pure red, right half pure blue,
      // 640x480 — the two hard colours make the fill measurable,
      // exactly like the video blur proof.
      final halvesPath = '${dir.path}/halves.jpg';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'color=c=red:size=320x480:duration=1:rate=1',
        '-f', 'lavfi', '-i', 'color=c=blue:size=320x480:duration=1:rate=1',
        '-filter_complex', '[0][1]hstack[v]',
        '-map', '[v]',
        '-frames:v', '1',
        '-q:v', '2',
        halvesPath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'halves photo failed: ${gen.stderr}');

      // The edit: the halves photo in a 9:16 shape (270x480 out).
      PhotoEdit edit(BackgroundSettings background) => PhotoEdit(
            sourcePath: halvesPath,
            sourceWidth: 640,
            sourceHeight: 480,
            canvas: PhotoCanvas.portrait916,
            background: background,
          );
      expect(
        photoOutputSize(edit(const BackgroundSettings())),
        (width: 270, height: 480),
      );

      // Runs one export of [e] to [out] through the app's builder.
      Future<void> export(PhotoEdit e, String out) async {
        final args = const PhotoCommandBuilder().build(edit: e, outputPath: out);
        final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
            .run(args, outputPath: out);
        expect(result.success, isTrue,
            reason: 'export failed: ${result.errorMessage}');
      }

      // Reads a whole 270x480 picture as raw RGB bytes.
      Future<List<int>> frameOf(String path) async {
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
        final bytes = run.stdout as List<int>;
        expect(bytes.length, 270 * 480 * 3);
        return bytes;
      }

      // One pixel of a raw frame as (red, green, blue).
      (int, int, int) pixelAt(List<int> bytes, int x, int y) {
        final at = (y * 270 + x) * 3;
        return (bytes[at], bytes[at + 1], bytes[at + 2]);
      }

      // The mean blue over the strip x in [x0, x1) at row [y]:
      // how far the blue half has spread left of the boundary
      // (which sits at x=135 in every export here).
      double stripMeanBlue(List<int> bytes, int y, int x0, int x1) {
        var total = 0;
        for (var x = x0; x < x1; x++) {
          total += bytes[(y * 270 + x) * 3 + 2];
        }
        return total / (x1 - x0);
      }

      // ── The blur fill ──
      final blurPath = '${dir.path}/blur.jpg';
      await export(
        edit(const BackgroundSettings(fill: BackgroundFill.blur)),
        blurPath,
      );
      // The output is exactly the canvas size, a real JPEG.
      final (bw, bh, bcodec) = await probeImage(blurPath);
      expect(bcodec, 'mjpeg');
      expect((bw, bh), (270, 480));
      final blurFrame = await frameOf(blurPath);
      // The fitted photo sits whole in the middle band (rows
      // ~139–341): BOTH halves present, pure.
      final (fgLR, _, fgLB) = pixelAt(blurFrame, 20, 240);
      expect(fgLR, greaterThan(180));
      expect(fgLB, lessThan(80));
      final (fgRR, _, fgRB) = pixelAt(blurFrame, 250, 240);
      expect(fgRB, greaterThan(180));
      expect(fgRR, lessThan(80));
      // The top band is the blurred surround: right at the
      // boundary it is a true blend (blue well present)...
      final (_, _, topB) = pixelAt(blurFrame, 134, 20);
      expect(topB, greaterThan(80),
          reason: 'blurred top band blue was $topB');
      // ...and across the strip left of the boundary the blue has
      // SPREAD — the blur's signature.
      final blurSpread = stripMeanBlue(blurFrame, 20, 100, 135);

      // Control: the SAME edit with the default (crop) background
      // — the top band is the sharp cropped photo: red right up
      // to the boundary, almost no blue in the same strip.
      final cropPath = '${dir.path}/crop.jpg';
      await export(edit(const BackgroundSettings()), cropPath);
      final (cw, ch, _) = await probeImage(cropPath);
      expect((cw, ch), (270, 480));
      final cropFrame = await frameOf(cropPath);
      final (cpR, _, cpB) = pixelAt(cropFrame, 120, 20);
      expect(cpR, greaterThan(150));
      expect(cpB, lessThan(60),
          reason: 'crop control blue was $cpB');
      final cropSpread = stripMeanBlue(cropFrame, 20, 100, 135);
      expect(blurSpread, greaterThan(cropSpread + 25),
          reason: 'blur spread $blurSpread vs crop spread $cropSpread');

      // ── The colour fill ──
      final colourPath = '${dir.path}/colour.jpg';
      await export(
        edit(const BackgroundSettings(
          fill: BackgroundFill.colour,
          colour: BackgroundColour.yellow,
        )),
        colourPath,
      );
      final (kw, kh, _) = await probeImage(colourPath);
      expect((kw, kh), (270, 480));
      final colourFrame = await frameOf(colourPath);
      // The top band is the flat yellow swatch...
      final (padR, padG, padB) = pixelAt(colourFrame, 135, 20);
      expect(padR, greaterThan(230), reason: 'pad red was $padR');
      expect(padG, greaterThan(200), reason: 'pad green was $padG');
      expect(padB, lessThan(110), reason: 'pad blue was $padB');
      // ...and the photo still sits whole in the middle.
      final (cfR, _, cfB) = pixelAt(colourFrame, 250, 240);
      expect(cfB, greaterThan(180));
      expect(cfR, lessThan(80));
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

  test(
    'character lifts a photo\'s black point and adds grain',
    () async {
      if (!toolsPresent()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }

      final dir = await Directory.systemTemp.createTemp('editor_pchar_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      // The test photo: 640x480, left half pure black, right half
      // flat mid-grey — the same frame the video proof uses.
      final halvesPath = '${dir.path}/halves.png';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'color=c=black:size=320x480',
        '-f', 'lavfi', '-i', 'color=c=0x808080:size=320x480',
        '-filter_complex', 'hstack=inputs=2',
        '-frames:v', '1',
        halvesPath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'halves photo failed: ${gen.stderr}');

      // Exports the photo at one Character dose (original canvas:
      // the output keeps the 640x480 size) and reads it back raw.
      Future<List<int>> exportFrame(double dose) async {
        final outPath = '${dir.path}/out_$dose.jpg';
        final edit = PhotoEdit(
          sourcePath: halvesPath,
          sourceWidth: 640,
          sourceHeight: 480,
          filter: FilterSettings(character: dose),
        );
        final args =
            const PhotoCommandBuilder().build(edit: edit, outputPath: outPath);
        final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
            .run(args, outputPath: outPath);
        expect(result.success, isTrue,
            reason: 'export at dose $dose failed: ${result.errorMessage}');
        final run = await Process.run(
          ffmpeg,
          [
            '-v', 'error', '-i', outPath,
            '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-',
          ],
          stdoutEncoding: null,
        );
        final bytes = run.stdout as List<int>;
        expect(bytes.length, 640 * 480 * 3);
        return bytes;
      }

      // Mean and spread of the red channel over a rectangle.
      (double, double) rectStats(
          List<int> bytes, int x0, int x1, int y0, int y1) {
        var total = 0, count = 0;
        for (var y = y0; y < y1; y += 3) {
          for (var x = x0; x < x1; x += 3) {
            total += bytes[(y * 640 + x) * 3];
            count++;
          }
        }
        final mean = total / count;
        var sq = 0.0;
        for (var y = y0; y < y1; y += 3) {
          for (var x = x0; x < x1; x += 3) {
            final d = bytes[(y * 640 + x) * 3] - mean;
            sq += d * d;
          }
        }
        return (mean, sqrt(sq / count));
      }

      final plain = await exportFrame(0);
      final full = await exportFrame(1);

      // The black half (x 40–280) stays black at dose 0 and lifts
      // to the faded floor at dose 1 (the design's ~31, with
      // JPEG's own wobble allowed for).
      final (blackPlain, _) = rectStats(plain, 40, 280, 60, 420);
      final (blackFull, _) = rectStats(full, 40, 280, 60, 420);
      expect(blackPlain, lessThan(4), reason: 'dose 0 black: $blackPlain');
      expect(blackFull, inInclusiveRange(20, 44),
          reason: 'dose 1 black: $blackFull');

      // The grey half (x 360–600) is flat at dose 0 and grainy
      // at dose 1.
      final (_, grainPlain) = rectStats(plain, 360, 600, 60, 420);
      final (_, grainFull) = rectStats(full, 360, 600, 60, 420);
      expect(grainPlain, lessThan(3.5),
          reason: 'dose 0 grain: $grainPlain');
      expect(grainFull, greaterThan(5),
          reason: 'dose 1 grain: $grainFull');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
  test(
    'photo fix: denoise smooths a noisy still, auto light lifts a dark one',
    () async {
      if (!toolsPresent()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('photo_fix_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      // Generates one PNG fixture (PNG, so the noise reaches the
      // export un-smeared by a source encode).
      Future<String> genPng(String name, List<String> args) async {
        final path = '${dir.path}/$name';
        final run = await Process.run(ffmpeg, ['-y', ...args, path]);
        expect(run.exitCode, 0,
            reason: '$name generation failed: ${run.stderr}');
        return path;
      }

      // A noisy still: flat grey + strength-40 noise. (Denoise
      // and auto light get SEPARATE fixtures on purpose:
      // normalising a noisy picture stretches the noise itself,
      // so one fixture cannot honestly measure both.)
      final noisyPath = await genPng('noisy.png', [
        '-f', 'lavfi', '-i', 'color=c=gray:s=320x240',
        '-vf', 'noise=alls=40:allf=t+u',
        '-frames:v', '1',
      ]);
      // A dark, flat still: the tones 30 and 70 only (mean 50).
      final darkPath = await genPng('dark.png', [
        '-f', 'lavfi', '-i', 'color=c=0x1E1E1E:s=320x240',
        '-vf', 'drawbox=x=160:w=160:h=240:color=0x464646:t=fill',
        '-frames:v', '1',
      ]);

      // Saves one edit of [source] through the app's own builder
      // + runner and returns the output path.
      Future<String> saveEdit(
          String source, PhotoEdit Function(String) make, String out) async {
        final args = const PhotoCommandBuilder().build(
          edit: make(source),
          outputPath: out,
        );
        final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
            .run(args, outputPath: out);
        expect(result.success, isTrue,
            reason: 'photo save failed: ${result.errorMessage}');
        return out;
      }

      // One edit of [source] (320x240, its own canvas) with [fix].
      PhotoEdit editOf(String source, FixSettings fix) => PhotoEdit(
            sourcePath: source,
            sourceWidth: 320,
            sourceHeight: 240,
            fix: fix,
          );

      // Decodes [path] to raw grey bytes.
      Future<List<int>> grayOf(String path) async {
        final run = await Process.run(
          ffmpeg,
          [
            '-v', 'error',
            '-i', path,
            '-f', 'rawvideo', '-pix_fmt', 'gray',
            '-',
          ],
          stdoutEncoding: null,
        );
        expect(run.exitCode, 0);
        return run.stdout as List<int>;
      }

      // The mean absolute difference between horizontally
      // neighbouring pixels: flat picture ~0, noise high.
      double neighbourDiff(List<int> bytes) {
        var total = 0;
        for (var y = 0; y < 240; y++) {
          final row = y * 320;
          for (var x = 0; x < 319; x++) {
            total += (bytes[row + x] - bytes[row + x + 1]).abs();
          }
        }
        return total / (240 * 319);
      }

      // The mean of the whole picture.
      double meanOf(List<int> bytes) {
        var total = 0;
        for (final v in bytes) {
          total += v;
        }
        return total / bytes.length;
      }

      // — Denoise at full dose must clearly smooth the noise.
      final noisyRaw = await saveEdit(
        noisyPath,
        (s) => editOf(s, const FixSettings()),
        '${dir.path}/noisy_raw.jpg',
      );
      final noisyFixed = await saveEdit(
        noisyPath,
        (s) => editOf(s, const FixSettings(denoise: 100)),
        '${dir.path}/noisy_fixed.jpg',
      );
      final rawDiff = neighbourDiff(await grayOf(noisyRaw));
      final fixedDiff = neighbourDiff(await grayOf(noisyFixed));
      expect(
        fixedDiff,
        lessThan(rawDiff * 0.88),
        reason: 'photo denoise 100 must visibly smooth the noise: '
            'raw $rawDiff vs fixed $fixedDiff',
      );

      // — Auto light must lift the dark still toward mid.
      final darkRaw = await saveEdit(
        darkPath,
        (s) => editOf(s, const FixSettings()),
        '${dir.path}/dark_raw.jpg',
      );
      final darkLit = await saveEdit(
        darkPath,
        (s) => editOf(s, const FixSettings(autoLight: true)),
        '${dir.path}/dark_lit.jpg',
      );
      final rawMean = meanOf(await grayOf(darkRaw));
      final litMean = meanOf(await grayOf(darkLit));
      expect(rawMean, lessThan(70),
          reason: 'the dark fixture starts dark (got $rawMean)');
      expect(
        litMean,
        greaterThan(95),
        reason: 'auto light must lift the dark still toward mid '
            '(got $litMean from $rawMean)',
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'photo colour shelf: mix, grading, grain, vignette and '
    'vibrance move real pixels',
    () async {
      if (!toolsPresent()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('photo_colour_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      // Generates one PNG fixture (PNG, so the colours reach the
      // export un-smeared by a source encode).
      Future<String> genPng(String name, List<String> args) async {
        final path = '${dir.path}/$name';
        final run = await Process.run(ffmpeg, ['-y', ...args, path]);
        expect(run.exitCode, 0,
            reason: '$name generation failed: ${run.stderr}');
        return path;
      }

      // A two-patch fixture: [left] and [right] colours side by
      // side, 200x200 each (400x200 in all).
      Future<String> twoPatches(
          String name, String left, String right) {
        return genPng(name, [
          '-f', 'lavfi', '-i', 'color=c=$left:s=200x200',
          '-f', 'lavfi', '-i', 'color=c=$right:s=200x200',
          '-filter_complex', 'hstack=inputs=2',
          '-frames:v', '1',
        ]);
      }

      // The fixtures, each aimed at one stage:
      // mix: a muted red against a pure blue (the blue must not
      // move when the reds are pushed).
      final mixPath = await twoPatches('mix.png', '0xB06050', '0x0000FF');
      // grading: a dark grey (level 32 — inside the shadows
      // window this ffmpeg's colorbalance actually reaches)
      // against a bright grey (224 — far outside it).
      final gradePath =
          await twoPatches('grade.png', '0x202020', '0xE0E0E0');
      // vib: a muted red against an already-strong red.
      final vibPath = await twoPatches('vib.png', '0x8C5F55', '0x961919');
      // flat: one flat mid-grey for grain and vignette.
      final flatPath = await genPng('flat.png', [
        '-f', 'lavfi', '-i', 'color=c=0x808080:s=400x400',
        '-frames:v', '1',
      ]);

      // Saves one edit of [source] (with [colour]) through the
      // app's own builder + runner and returns the output path.
      var exportCount = 0;
      Future<String> saveEdit(String source, int w, int h,
          PhotoColourSettings colour) async {
        final out = '${dir.path}/out_${exportCount++}.jpg';
        final args = const PhotoCommandBuilder().build(
          edit: PhotoEdit(
            sourcePath: source,
            sourceWidth: w,
            sourceHeight: h,
            colour: colour,
          ),
          outputPath: out,
        );
        final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
            .run(args, outputPath: out);
        expect(result.success, isTrue,
            reason: 'photo save failed: ${result.errorMessage}');
        return out;
      }

      // Decodes [path] (width [w]) to raw RGB bytes.
      Future<List<int>> rgbOf(String path) async {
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

      // The mean (r, g, b) over a rectangle of a [w]-wide frame.
      (double, double, double) meanRgb(
          List<int> bytes, int w, int x0, int x1, int y0, int y1) {
        var r = 0, g = 0, b = 0, n = 0;
        for (var y = y0; y < y1; y += 2) {
          for (var x = x0; x < x1; x += 2) {
            final i = (y * w + x) * 3;
            r += bytes[i];
            g += bytes[i + 1];
            b += bytes[i + 2];
            n++;
          }
        }
        return (r / n, g / n, b / n);
      }

      // HSV saturation of a mean colour: (max − min) / max.
      double saturation(double r, double g, double b) {
        final mx = [r, g, b].reduce((a, c) => a > c ? a : c);
        final mn = [r, g, b].reduce((a, c) => a < c ? a : c);
        return mx == 0 ? 0 : (mx - mn) / mx;
      }

      // The red channel's variance over a rectangle.
      double variance(List<int> bytes, int w, int x0, int x1,
          int y0, int y1) {
        var total = 0, n = 0;
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            total += bytes[(y * w + x) * 3];
            n++;
          }
        }
        final mean = total / n;
        var sq = 0.0;
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            final d = bytes[(y * w + x) * 3] - mean;
            sq += d * d;
          }
        }
        return sq / n;
      }

      // — Colour Mix: Reds +100 lifts the red patch's saturation
      // and leaves the blue patch alone.
      final mixPlain = await rgbOf(await saveEdit(
          mixPath, 400, 200, const PhotoColourSettings()));
      final mixReds = await rgbOf(await saveEdit(mixPath, 400, 200,
          const PhotoColourSettings(mixReds: 100)));
      final redPlain = meanRgb(mixPlain, 400, 60, 140, 60, 140);
      final redPushed = meanRgb(mixReds, 400, 60, 140, 60, 140);
      expect(
        saturation(redPushed.$1, redPushed.$2, redPushed.$3),
        greaterThan(
            saturation(redPlain.$1, redPlain.$2, redPlain.$3) + 0.05),
        reason: 'Reds +100 must raise the red patch saturation: '
            '$redPlain -> $redPushed',
      );
      final bluePlain = meanRgb(mixPlain, 400, 260, 340, 60, 140);
      final bluePushed = meanRgb(mixReds, 400, 260, 340, 60, 140);
      expect((bluePushed.$1 - bluePlain.$1).abs(), lessThan(4));
      expect((bluePushed.$2 - bluePlain.$2).abs(), lessThan(4));
      expect((bluePushed.$3 - bluePlain.$3).abs(), lessThan(4));

      // — Colour Grading: Shadows Warm +100 swings the dark
      // patch's R up and B down; the bright patch barely moves.
      final gradePlain = await rgbOf(await saveEdit(
          gradePath, 400, 200, const PhotoColourSettings()));
      final gradeWarm = await rgbOf(await saveEdit(gradePath, 400,
          200, const PhotoColourSettings(shadowsWarmth: 100)));
      final darkPlain = meanRgb(gradePlain, 400, 60, 140, 60, 140);
      final darkWarm = meanRgb(gradeWarm, 400, 60, 140, 60, 140);
      expect(
        (darkWarm.$1 - darkWarm.$3) - (darkPlain.$1 - darkPlain.$3),
        greaterThan(25),
        reason: 'Shadows Warm +100 must swing the dark patch '
            'toward red: $darkPlain -> $darkWarm',
      );
      final brightPlain = meanRgb(gradePlain, 400, 260, 340, 60, 140);
      final brightWarm = meanRgb(gradeWarm, 400, 260, 340, 60, 140);
      expect((brightWarm.$1 - brightWarm.$3).abs(), lessThan(6));
      expect((brightWarm.$1 - brightPlain.$1).abs(), lessThan(6));

      // — Grain 100 roughens the flat picture; Vignette 100
      // darkens its corners against its centre.
      final flatPlain = await rgbOf(await saveEdit(
          flatPath, 400, 400, const PhotoColourSettings()));
      final flatGrain = await rgbOf(await saveEdit(flatPath, 400,
          400, const PhotoColourSettings(grain: 100)));
      final plainVar = variance(flatPlain, 400, 150, 250, 150, 250);
      final grainVar = variance(flatGrain, 400, 150, 250, 150, 250);
      expect(
        grainVar,
        greaterThan(plainVar + 60),
        reason: 'grain 100 must roughen the flat patch: '
            'variance $plainVar -> $grainVar',
      );
      final flatVig = await rgbOf(await saveEdit(flatPath, 400, 400,
          const PhotoColourSettings(vignette: 100)));
      final centrePlain = meanRgb(flatPlain, 400, 180, 220, 180, 220);
      final cornerPlain = meanRgb(flatPlain, 400, 0, 30, 0, 30);
      final centreVig = meanRgb(flatVig, 400, 180, 220, 180, 220);
      final cornerVig = meanRgb(flatVig, 400, 0, 30, 0, 30);
      expect((cornerPlain.$1 - centrePlain.$1).abs(), lessThan(5),
          reason: 'the flat fixture starts even: $cornerPlain vs '
              '$centrePlain');
      expect(
        cornerVig.$1,
        lessThan(centreVig.$1 - 40),
        reason: 'vignette 100 must darken the corners: corner '
            '${cornerVig.$1} vs centre ${centreVig.$1}',
      );

      // — Vibrance +100: the muted patch gains MORE saturation
      // than the strong one. (Measured on this ffmpeg: the muted
      // patch rises ~+0.27 while the strong patch rises ~+0.15 —
      // ffmpeg's vibrance pushes hard colours into the 255
      // ceiling, which caps their measured gain; the muted patch
      // rising clearly is the property asserted, with the
      // muted-beats-strong comparison kept because the measured
      // gap is wide.)
      final vibPlain = await rgbOf(await saveEdit(
          vibPath, 400, 200, const PhotoColourSettings()));
      final vibPushed = await rgbOf(await saveEdit(vibPath, 400,
          200, const PhotoColourSettings(vibrance: 100)));
      final mutedPlain = meanRgb(vibPlain, 400, 60, 140, 60, 140);
      final mutedPushed = meanRgb(vibPushed, 400, 60, 140, 60, 140);
      final strongPlain = meanRgb(vibPlain, 400, 260, 340, 60, 140);
      final strongPushed = meanRgb(vibPushed, 400, 260, 340, 60, 140);
      final mutedRise =
          saturation(mutedPushed.$1, mutedPushed.$2, mutedPushed.$3) -
              saturation(mutedPlain.$1, mutedPlain.$2, mutedPlain.$3);
      final strongRise = saturation(
              strongPushed.$1, strongPushed.$2, strongPushed.$3) -
          saturation(strongPlain.$1, strongPlain.$2, strongPlain.$3);
      expect(mutedRise, greaterThan(0.12),
          reason: 'vibrance +100 must clearly lift the muted '
              'patch: rise $mutedRise');
      expect(mutedRise, greaterThan(strongRise),
          reason: 'the muted patch must gain more than the '
              'strong one: $mutedRise vs $strongRise');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // The wave-31 finishing pack, proven on real renders:
  // Straighten levels a drawn tilt, the Double Exposure blends
  // behave as their maths says, and a PNG save is a real PNG.
  test(
    'wave 31: straighten levels a tilt, exposure blends, PNG saves',
    () async {
      // Skip cleanly on machines without ffmpeg (CI runners).
      if (!toolsPresent()) return;
      // A scratch folder for this test's files.
      final dir = await Directory.systemTemp.createTemp('editor_w31_');
      addTearDown(() => dir.delete(recursive: true));
      // The real runner + the builder under test.
      const runner = ProcessFfmpegRunner(ffmpegPath: ffmpeg);
      const builder = PhotoCommandBuilder();

      // Runs one photo export through the real chain and
      // returns the finished file.
      Future<File> savePhoto(PhotoEdit edit, String name) async {
        // The output path for this render.
        final out = '${dir.path}/$name';
        // The render result.
        final result = await runner.run(
          builder.build(edit: edit, outputPath: out),
          outputPath: out,
        );
        expect(result.success, isTrue, reason: result.errorMessage);
        return File(out);
      }

      // The mean brightness (0–255) of a whole picture, read from
      // a raw RGB decode.
      Future<double> meanOf(File file) async {
        // The decode: one raw RGB frame to a scratch file.
        final raw = '${file.path}.raw';
        final decode = await Process.run(ffmpeg, [
          '-y', '-i', file.path,
          '-f', 'rawvideo', '-pix_fmt', 'rgb24', raw,
        ]);
        expect(decode.exitCode, 0, reason: '${decode.stderr}');
        // The bytes' plain average (a solid picture's brightness).
        final bytes = await File(raw).readAsBytes();
        var sum = 0;
        for (final b in bytes) {
          sum += b;
        }
        return sum / bytes.length;
      }

      // The row of the horizon edge at column [x] in a 640x480
      // picture: the first row (from the top) whose grey value
      // drops below 128 — the drawn horizon is white above the
      // line, black below it, so the edge is where the white
      // ends.
      Future<int> edgeRowAt(File file, int x) async {
        // The decode: one raw grey frame to a scratch file.
        final raw = '${file.path}.gray';
        final decode = await Process.run(ffmpeg, [
          '-y', '-i', file.path,
          '-f', 'rawvideo', '-pix_fmt', 'gray', raw,
        ]);
        expect(decode.exitCode, 0, reason: '${decode.stderr}');
        // The frame's bytes (640 per row).
        final bytes = await File(raw).readAsBytes();
        for (var y = 0; y < 480; y++) {
          if (bytes[y * 640 + x] < 128) return y;
        }
        return -1;
      }

      // — Straighten: a horizon drawn tilted by +10° (its edge
      // sits at y = 240 + (x−320)·tan(10°), so ~212 at x=160 and
      // ~269 at x=480), levelled by the opposite angle.
      final tiltedPath = '${dir.path}/tilted.jpg';
      final tilt = await Process.run(ffmpeg, [
        '-y', '-f', 'lavfi', '-i', 'nullsrc=s=640x480:d=1',
        '-vf',
        "geq=lum='if(lt(Y,240+(X-320)*0.176327),255,0)',format=gray",
        '-frames:v', '1', '-q:v', '2', tiltedPath,
      ]);
      expect(tilt.exitCode, 0, reason: '${tilt.stderr}');
      // The control: exported untouched, the horizon still tilts
      // (its two measured edges differ by well over 40 rows).
      final control = await savePhoto(
        PhotoEdit(
          sourcePath: tiltedPath,
          sourceWidth: 640,
          sourceHeight: 480,
        ),
        'control.jpg',
      );
      final controlTilt =
          (await edgeRowAt(control, 160) - await edgeRowAt(control, 480))
              .abs();
      expect(controlTilt, greaterThan(40),
          reason: 'the control horizon must still tilt: $controlTilt');
      // The straightened export: −10° against the +10° tilt
      // (positive angles turn clockwise in this chain, so the
      // level needs the negative). The edges must agree within
      // 3 rows, and the frame stays exactly 640x480 — the cover
      // crop restores the photo's own size.
      final level = await savePhoto(
        PhotoEdit(
          sourcePath: tiltedPath,
          sourceWidth: 640,
          sourceHeight: 480,
          straighten: -10,
        ),
        'level.jpg',
      );
      final levelTilt =
          (await edgeRowAt(level, 160) - await edgeRowAt(level, 480))
              .abs();
      expect(levelTilt, lessThanOrEqualTo(3),
          reason: 'the straightened horizon must be level: $levelTilt');
      final (levelW, levelH, _) = await probeImage(level.path);
      expect((levelW, levelH), (640, 480));

      // — Double Exposure: a solid mid-grey base and a solid
      // white second photo.
      Future<File> solid(String hex, String name) async {
        // The generated solid still.
        final file = File('${dir.path}/$name');
        final made = await Process.run(ffmpeg, [
          '-y', '-f', 'lavfi', '-i', 'color=c=$hex:s=320x240:d=1',
          '-frames:v', '1', '-q:v', '2', file.path,
        ]);
        expect(made.exitCode, 0, reason: '${made.stderr}');
        return file;
      }

      // The two fixture photos.
      final grey = await solid('0x808080', 'grey.jpg');
      final white = await solid('0xFFFFFF', 'white.jpg');
      // The plain base render's brightness (≈128 by construction).
      final plainMean = await meanOf(await savePhoto(
        PhotoEdit(
          sourcePath: grey.path,
          sourceWidth: 320,
          sourceHeight: 240,
        ),
        'plain.jpg',
      ));
      expect(plainMean, inInclusiveRange(120, 136),
          reason: 'the grey base must read mid-grey: $plainMean');
      // Screen at full strength with white: the result must be
      // clearly brighter than the base (screen with white is
      // white itself, modulo the JPEG round trips).
      final screenMean = await meanOf(await savePhoto(
        PhotoEdit(
          sourcePath: grey.path,
          sourceWidth: 320,
          sourceHeight: 240,
          doubleExposure: DoubleExposureSettings(
            secondPath: white.path,
            opacity: 100,
          ),
        ),
        'screen.jpg',
      ));
      expect(screenMean, greaterThan(200),
          reason: 'screen with white must brighten: $screenMean '
              'vs base $plainMean');
      // Multiply at full strength with white: white is
      // multiply's neutral colour, so the result must read as
      // the base itself.
      final multiplyMean = await meanOf(await savePhoto(
        PhotoEdit(
          sourcePath: grey.path,
          sourceWidth: 320,
          sourceHeight: 240,
          doubleExposure: DoubleExposureSettings(
            secondPath: white.path,
            blendMode: PhotoBlendMode.multiply,
            opacity: 100,
          ),
        ),
        'multiply.jpg',
      ));
      expect((multiplyMean - plainMean).abs(), lessThan(4),
          reason: 'multiply with white must keep the base: '
              '$multiplyMean vs $plainMean');

      // — Save format: a PNG save probes as a real PNG at the
      // canvas size (the same photo, the PNG format chosen).
      final photoPath = await makePhoto(dir);
      final pngOut = await savePhoto(
        PhotoEdit(
          sourcePath: photoPath,
          sourceWidth: 640,
          sourceHeight: 480,
          saveFormat: PhotoSaveFormat.png,
        ),
        'saved.png',
      );
      // The probe: PNG codec, 640x480.
      final (pngW, pngH, pngCodec) = await probeImage(pngOut.path);
      expect(pngCodec, 'png');
      expect((pngW, pngH), (640, 480));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
