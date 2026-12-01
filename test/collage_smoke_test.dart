// collage_smoke_test.dart — END-TO-END collage engine test
// with the real ffmpeg: real solid-colour photos run through
// CollageCommandBuilder + ProcessFfmpegRunner (the exact code
// the collage Save uses) and through the collage preview
// service, and the outputs are ffprobed and pixel-checked:
// dimensions must equal the canvas maths, each cell's centre
// must carry its own photo's colour, and the gap pixels must
// carry the chosen background colour exactly.
//
// Requires ffmpeg + ffprobe on the machine (present on this VM
// at /usr/bin). Skips itself on machines without them.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/collage_command_builder.dart';
import 'package:editor/engine/collage_preview_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/models/collage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // True when this machine has the tools the test needs.
  bool toolsPresent() =>
      File(ffmpeg).existsSync() && File(ffprobe).existsSync();

  // Generates a real solid-colour PNG photo of [size] in [dir]
  // and returns its path. Hex colours, so "the photo's colour"
  // is unambiguous (ffmpeg's named greens are not pure).
  Future<String> makePhoto(
    Directory dir,
    String name,
    String hex,
    String size,
  ) async {
    // The photo's path.
    final path = '${dir.path}/$name.png';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i', 'color=c=$hex:s=$size:duration=1:rate=1',
      '-frames:v', '1',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'photo generation failed: ${gen.stderr}');
    return path;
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

  // Decodes [path] to raw RGB bytes (row-major, 3 bytes per
  // pixel) at its own size.
  Future<List<int>> rawRgb(String path, int width, int height) async {
    // A temp file for the decoded bytes.
    final rawPath = '$path.raw';
    final run = await Process.run(ffmpeg, [
      '-y', '-v', 'error',
      '-i', path,
      '-f', 'rawvideo', '-pix_fmt', 'rgb24',
      rawPath,
    ]);
    expect(run.exitCode, 0);
    final bytes = await File(rawPath).readAsBytes();
    expect(bytes.length, width * height * 3);
    return bytes;
  }

  // The (r, g, b) pixel at (x, y) of a raw RGB picture.
  (int, int, int) pixel(List<int> raw, int width, int x, int y) {
    // The pixel's offset in the byte stream.
    final i = (y * width + x) * 3;
    return (raw[i], raw[i + 1], raw[i + 2]);
  }

  // Expects a pixel to be within [tolerance] of (r, g, b) on
  // every channel (JPEG's colour wobble is a few points at
  // q:v 2; 14 is generous but far below any colour confusion).
  void expectPixel(
    (int, int, int) actual,
    int r,
    int g,
    int b, {
    required String reason,
  }) {
    const tolerance = 14;
    expect((actual.$1 - r).abs(), lessThanOrEqualTo(tolerance),
        reason: '$reason (red: ${actual.$1} vs $r)');
    expect((actual.$2 - g).abs(), lessThanOrEqualTo(tolerance),
        reason: '$reason (green: ${actual.$2} vs $g)');
    expect((actual.$3 - b).abs(), lessThanOrEqualTo(tolerance),
        reason: '$reason (blue: ${actual.$3} vs $b)');
  }

  // A scratch folder for one test, removed when it ends.
  Directory scratch(String label) {
    final dir =
        Directory.systemTemp.createTempSync('editor_colsmoke_${label}_');
    addTearDown(() => dir.deleteSync(recursive: true));
    return dir;
  }

  test('row collage: dimensions, cell colours, gap colour', () async {
    if (!toolsPresent()) return;
    // Three photos of DIFFERENT sizes and colours.
    final dir = scratch('row');
    final red = await makePhoto(dir, 'red', '0xFF0000', '800x600');
    final green = await makePhoto(dir, 'green', '0x00FF00', '500x900');
    final blue = await makePhoto(dir, 'blue', '0x0000FF', '1200x400');
    // The collage: a row, 20px white gaps.
    const settings = CollageSettings(
      layout: CollageLayout.sideBySide,
      gap: 20,
      background: CollageBackground.white,
    );
    final withPhotos = settings.copyWith(photoPaths: [red, green, blue]);
    // Render it with the real runner.
    final out = '${dir.path}/collage.jpg';
    final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg).run(
      const CollageCommandBuilder().build(settings: withPhotos, outputPath: out),
      outputPath: out,
    );
    expect(result.success, isTrue, reason: result.errorMessage);
    // The canvas is exactly 1920×1080.
    expect(await probeSize(out), (1920, 1080));
    // Cells: share (1920 − 40) ~/ 3 = 626, last 628, at x 0,
    // 646, 1292. Centres: 313, 959, 1606 — each its own colour.
    final raw = await rawRgb(out, 1920, 1080);
    expectPixel(pixel(raw, 1920, 313, 540), 255, 0, 0,
        reason: 'cell 0 centre is the red photo');
    expectPixel(pixel(raw, 1920, 959, 540), 0, 255, 0,
        reason: 'cell 1 centre is the green photo');
    expectPixel(pixel(raw, 1920, 1606, 540), 0, 0, 255,
        reason: 'cell 2 centre is the blue photo');
    // The middle of the first gap (x 626..645) is the white
    // background, exactly.
    expectPixel(pixel(raw, 1920, 636, 540), 255, 255, 255,
        reason: 'the gap carries the background colour');
  });

  test('stacked collage: dimensions and cell colours', () async {
    if (!toolsPresent()) return;
    // Two photos, stacked with no gap.
    final dir = scratch('stack');
    final red = await makePhoto(dir, 'red', '0xFF0000', '600x800');
    final blue = await makePhoto(dir, 'blue', '0x0000FF', '900x500');
    final settings = CollageSettings(
      photoPaths: [red, blue],
      layout: CollageLayout.stacked,
      gap: 0,
      background: CollageBackground.black,
    );
    // Render it with the real runner.
    final out = '${dir.path}/collage.jpg';
    final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg).run(
      const CollageCommandBuilder().build(settings: settings, outputPath: out),
      outputPath: out,
    );
    expect(result.success, isTrue, reason: result.errorMessage);
    // The canvas is exactly 1080×1920; each cell is 960 tall.
    expect(await probeSize(out), (1080, 1920));
    final raw = await rawRgb(out, 1080, 1920);
    expectPixel(pixel(raw, 1080, 540, 480), 255, 0, 0,
        reason: 'the top cell is the red photo');
    expectPixel(pixel(raw, 1080, 540, 1440), 0, 0, 255,
        reason: 'the bottom cell is the blue photo');
  });

  test('grid collage: row-major cells and black gaps', () async {
    if (!toolsPresent()) return;
    // Four photos, a 2×2 grid, 20px black gaps.
    final dir = scratch('grid');
    final red = await makePhoto(dir, 'red', '0xFF0000', '800x600');
    final green = await makePhoto(dir, 'green', '0x00FF00', '500x900');
    final blue = await makePhoto(dir, 'blue', '0x0000FF', '1200x400');
    final yellow = await makePhoto(dir, 'yellow', '0xFFFF00', '700x700');
    final settings = CollageSettings(
      photoPaths: [red, green, blue, yellow],
      layout: CollageLayout.grid,
      gap: 20,
      background: CollageBackground.black,
    );
    // Render it with the real runner.
    final out = '${dir.path}/collage.jpg';
    final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg).run(
      const CollageCommandBuilder().build(settings: settings, outputPath: out),
      outputPath: out,
    );
    expect(result.success, isTrue, reason: result.errorMessage);
    // The canvas is exactly 1600×1600; cells are 790×790 at
    // (0,0), (810,0), (0,810), (810,810) — centres at 395 and
    // 1205 on each axis, in row-major photo order.
    expect(await probeSize(out), (1600, 1600));
    final raw = await rawRgb(out, 1600, 1600);
    expectPixel(pixel(raw, 1600, 395, 395), 255, 0, 0,
        reason: 'top-left is the red photo');
    expectPixel(pixel(raw, 1600, 1205, 395), 0, 255, 0,
        reason: 'top-right is the green photo');
    expectPixel(pixel(raw, 1600, 395, 1205), 0, 0, 255,
        reason: 'bottom-left is the blue photo');
    expectPixel(pixel(raw, 1600, 1205, 1205), 255, 255, 0,
        reason: 'bottom-right is the yellow photo');
    // The vertical gap's middle (x 790..809) is black.
    expectPixel(pixel(raw, 1600, 800, 400), 0, 0, 0,
        reason: 'the gap carries the background colour');
  });

  test('the preview service renders the same collage, downscaled',
      () async {
    if (!toolsPresent()) return;
    // Two photos side by side.
    final dir = scratch('preview');
    final red = await makePhoto(dir, 'red', '0xFF0000', '800x600');
    final blue = await makePhoto(dir, 'blue', '0x0000FF', '800x600');
    // The real preview service over a temp cache folder.
    final service = FfmpegCollagePreviewService(
      runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
      cacheDirOverride: dir,
    );
    final preview = await service.previewFor(CollageSettings(
      photoPaths: [red, blue],
      layout: CollageLayout.sideBySide,
      gap: 16,
    ));
    // A preview landed, downscaled to 720 wide (the height
    // follows the 1920×1080 canvas: 405, rounded to the even
    // 406 by the scale's h=-2).
    expect(preview, isNotNull);
    expect(await probeSize(preview!.path), (720, 406));
    // A second ask is the same cached file.
    final again = await service.previewFor(CollageSettings(
      photoPaths: [red, blue],
      layout: CollageLayout.sideBySide,
      gap: 16,
    ));
    expect(again?.path, preview.path);
  });
}
