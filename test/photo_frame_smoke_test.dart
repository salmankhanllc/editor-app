// photo_frame_smoke_test.dart — END-TO-END frame proofs with
// the real ffmpeg (wave 62): a solid-colour photo runs through
// PhotoCommandBuilder + ProcessFfmpegRunner (the exact code
// the photo Save uses) with a Medium white frame, at TWO photo
// sizes, and the outputs are ffprobed and pixel-checked:
//
//   * the dimensions grow by exactly the fraction of the
//     smaller side on every side (5% of 300 = 15 px a side at
//     400x300 → 430x330; 5% of 800 = 40 px a side at 1000x800
//     → 1080x880) — the fraction reads the same at both sizes;
//   * the border's pixels ARE the frame colour (sampled at the
//     corner and midway through the border's depth);
//   * the picture inside the border is the photo's own colour,
//     untouched.
//
// The pixel checks run on a PNG save of a PNG source
// (lossless both ways — a JPEG's chroma ringing at the
// border's edge would blur the exact numbers; the PNG road
// is the same builder with the edit's PNG format). A JPG
// save is probed for its dimensions too.
//
// One colour note: the interior is asserted against the
// SOURCE's own decoded pixel, never a nominal value — the
// builder's chain passes through YUV on its way to the
// encoder (as every save through it does), which can step a
// colour by one. The frame's promise is that the pad adds
// the border and touches nothing inside it.
//
// Requires ffmpeg + ffprobe on the machine (present on this
// VM at /usr/bin). Skips itself on machines without them.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/photo_command_builder.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/photo_frame.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // True when this machine has the tools the test needs.
  bool toolsPresent() =>
      File(ffmpeg).existsSync() && File(ffprobe).existsSync();

  // Generates a solid-colour photo of [width]x[height] in
  // [dir] and returns its path. The source is a PNG, not a
  // JPEG: lossless, so the source's own pixels are stable to
  // compare the framed interior against, exactly.
  Future<String> makePhoto(Directory dir, int width, int height) async {
    final photoPath = '${dir.path}/photo_${width}x$height.png';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-v', 'error',
      '-f', 'lavfi',
      '-i', 'color=c=0xC86432:size=${width}x$height',
      '-frames:v', '1',
      '-q:v', '2',
      photoPath,
    ]);
    expect(gen.exitCode, 0,
        reason: 'photo generation failed: ${gen.stderr}');
    return photoPath;
  }

  // ffprobes [path] for (width, height).
  Future<(int, int)> probeSize(String path) async {
    final run = await Process.run(ffprobe, [
      '-v', 'error',
      '-select_streams', 'v:0',
      '-show_entries', 'stream=width,height',
      '-of', 'json',
      path,
    ]);
    expect(run.exitCode, 0);
    final json = jsonDecode(run.stdout as String) as Map<String, dynamic>;
    final stream = (json['streams'] as List).first as Map<String, dynamic>;
    return (stream['width'] as int, stream['height'] as int);
  }

  // The (r, g, b) pixel at (x, y) of the picture at [path],
  // decoded to raw RGB (the picture's width is [width]).
  Future<(int, int, int)> pixelAt(
    String path,
    int width,
    int x,
    int y,
  ) async {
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
    final bytes = run.stdout as List<int>;
    final i = (y * width + x) * 3;
    return (bytes[i], bytes[i + 1], bytes[i + 2]);
  }

  // Runs one framed save of the photo at [photoPath] (known
  // size [width]x[height]) and checks the whole promise:
  // grown dimensions and border/interior pixels. The save is
  // a PNG (lossless pixels — see the header).
  Future<void> checkFramed(
    Directory dir,
    String photoPath,
    int width,
    int height,
    int border,
  ) async {
    // The source's own centre pixel: what the framed interior
    // must match, exactly (see the header note — the chain's
    // colour conversion is not the frame's doing, and the pad
    // must not add a conversion of its own).
    final sourceColour =
        await pixelAt(photoPath, width, width ~/ 2, height ~/ 2);
    // The edit: the photo, a Medium white frame, a PNG save.
    final edit = PhotoEdit(
      sourcePath: photoPath,
      sourceWidth: width,
      sourceHeight: height,
      frame: const PhotoFrameSettings(
        thickness: PhotoFrameThickness.medium,
        colour: PhotoFrameColour.white,
      ),
      saveFormat: PhotoSaveFormat.png,
    );
    final outPath = '${dir.path}/framed_${width}x$height.png';
    final args = const PhotoCommandBuilder().build(
      edit: edit,
      outputPath: outPath,
    );
    final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
        .run(args, outputPath: outPath);
    expect(result.success, isTrue,
        reason: 'framed save failed: ${result.errorMessage}');

    // The dimensions grew by the border on EVERY side.
    final outW = width + 2 * border;
    final outH = height + 2 * border;
    expect(await probeSize(outPath), (outW, outH));

    // The border is the frame colour: the corner, and a point
    // midway through the border's depth along the top edge.
    expect(await pixelAt(outPath, outW, 2, 2), (255, 255, 255));
    expect(
      await pixelAt(outPath, outW, outW ~/ 2, border ~/ 2),
      (255, 255, 255),
    );
    // The picture inside is the photo's own colour, untouched:
    // just inside the border, and at the centre — both exactly
    // the source's own pixel.
    expect(
      await pixelAt(outPath, outW, border + 2, border + 2),
      sourceColour,
    );
    expect(
      await pixelAt(outPath, outW, outW ~/ 2, outH ~/ 2),
      sourceColour,
    );
  }

  test('frame: Medium white at 400x300 grows 15 px a side',
      () async {
    if (!toolsPresent()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('frame_smoke_');
    addTearDown(() => dir.delete(recursive: true));
    // 5% of the smaller side (300) = 15 px.
    final photo = await makePhoto(dir, 400, 300);
    await checkFramed(dir, photo, 400, 300, 15);
  });

  test('frame: Medium white at 1000x800 grows 40 px a side',
      () async {
    if (!toolsPresent()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('frame_smoke_');
    addTearDown(() => dir.delete(recursive: true));
    // 5% of the smaller side (800) = 40 px: the same fraction,
    // the same reading, at a very different size.
    final photo = await makePhoto(dir, 1000, 800);
    await checkFramed(dir, photo, 1000, 800, 40);
  });

  test('frame: a JPG save grows by the same border', () async {
    if (!toolsPresent()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('frame_smoke_');
    addTearDown(() => dir.delete(recursive: true));
    final photo = await makePhoto(dir, 400, 300);
    // A Thick black frame as a JPG: 10% of 300 = 30 px a side.
    final framed = PhotoEdit(
      sourcePath: photo,
      sourceWidth: 400,
      sourceHeight: 300,
      frame: const PhotoFrameSettings(
        thickness: PhotoFrameThickness.thick,
        colour: PhotoFrameColour.black,
      ),
    );
    final outPath = '${dir.path}/framed.jpg';
    final args = const PhotoCommandBuilder().build(
      edit: framed,
      outputPath: outPath,
    );
    final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
        .run(args, outputPath: outPath);
    expect(result.success, isTrue,
        reason: 'framed JPG save failed: ${result.errorMessage}');
    expect(await probeSize(outPath), (460, 360));
    // The corner is black (a small tolerance — this IS a JPEG,
    // so its chroma can ring a step off the pure value).
    final corner = await pixelAt(outPath, 460, 2, 2);
    expect(corner.$1, lessThan(16));
    expect(corner.$2, lessThan(16));
    expect(corner.$3, lessThan(16));
  });
}
