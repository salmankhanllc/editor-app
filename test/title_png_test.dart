// title_png_test.dart — the title drawer must produce a REAL PNG:
// right width (the export width), a height that grows with the size
// choice, and actual PNG bytes — because the export overlays this
// file and a broken one would fail the whole render on a phone.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/title_png.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The renderer, shared by both renders below.
  final renderer = TitlePngRenderer();

  // Reads the (width, height) out of a PNG file's IHDR chunk: the
  // PNG signature is 8 bytes, then the IHDR length (4) and type (4),
  // then width and height as big-endian 32-bit integers.
  (int, int) pngSize(File file) {
    final bytes = file.readAsBytesSync();
    int be32(int at) =>
        (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) | bytes[at + 3];
    return (be32(16), be32(20));
  }

  testWidgets('renders a real PNG whose height follows the size choice',
      (tester) async {
    // The renders do REAL async work (engine rasterising + file IO),
    // which can never complete inside a widget test's fake-async
    // zone — so they run inside runAsync, where real futures finish.
    // Returns (temp dir, small PNG path, large PNG path).
    final paths = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_title_');
      final smallPath = '${dir.path}/small.png';
      final largePath = '${dir.path}/large.png';
      // The same words at the same export width, small vs large.
      await renderer.render(
        settings: const TitleSettings(text: 'Hello', size: TitleSize.small),
        exportWidth: 720,
        outputPath: smallPath,
      );
      await renderer.render(
        settings: const TitleSettings(text: 'Hello', size: TitleSize.large),
        exportWidth: 720,
        outputPath: largePath,
      );
      return (dir.path, smallPath, largePath);
    });
    // runAsync types its result as nullable; the callback always
    // returns, so the value is there.
    final (dirPath, smallPath, largePath) = paths!;
    addTearDown(() {
      // Synchronous delete: teardown must not await real futures.
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    for (final path in [smallPath, largePath]) {
      final file = File(path);
      // The file exists and is not empty.
      expect(file.existsSync(), isTrue, reason: path);
      final bytes = file.readAsBytesSync();
      expect(bytes.length, greaterThan(100), reason: path);
      // It really is a PNG: the 8-byte signature every PNG starts with.
      expect(
        bytes.sublist(0, 8),
        [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
        reason: path,
      );
      // The canvas is exactly the export width.
      expect(pngSize(file).$1, 720, reason: path);
    }

    // The large title's canvas is taller than the small one's —
    // the size choice visibly changes the drawing.
    final smallHeight = pngSize(File(smallPath)).$2;
    final largeHeight = pngSize(File(largePath)).$2;
    expect(largeHeight, greaterThan(smallHeight));
  });

  testWidgets('every title style renders a real PNG, and the bar shows',
      (tester) async {
    // Renders all three styles inside runAsync (real engine + IO,
    // like the test above) and decodes the plain and bar PNGs to
    // raw pixels so the bar's presence is proven, not assumed.
    // Returns (dir, plain pixel, bar pixel, plain height, bar height)
    // where a pixel is its (r, g, b, a) at top-centre of the image:
    // inside the bar for the Bar style, empty-or-letter for Plain.
    final result = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_style_');
      // Renders one style and returns its path.
      Future<String> renderStyle(TitleStyle style, String name) {
        return renderer.render(
          settings: TitleSettings(text: 'Hello', style: style),
          exportWidth: 720,
          outputPath: '${dir.path}/$name.png',
        );
      }

      final plainPath = await renderStyle(TitleStyle.plain, 'plain');
      final barPath = await renderStyle(TitleStyle.solidBar, 'bar');
      final shadowPath = await renderStyle(TitleStyle.shadow, 'shadow');

      // Every style produced a non-empty PNG file.
      for (final path in [plainPath, barPath, shadowPath]) {
        final bytes = await File(path).readAsBytes();
        expect(bytes.length, greaterThan(100), reason: path);
        expect(
          bytes.sublist(0, 8),
          [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
          reason: path,
        );
      }

      // Decodes a PNG and returns the (r, g, b, a) pixel at
      // (360, 2) — top-centre, inside the bar's top padding for
      // the Bar style — plus the image height.
      Future<((int, int, int, int), int)> topCentrePixel(
          String path) async {
        final bytes = await File(path).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final image = frame.image;
        final data =
            await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final rgba = data!.buffer.asUint8List();
        // The pixel's offset in the RGBA byte stream.
        final at = (2 * image.width + 360) * 4;
        final pixel =
            (rgba[at], rgba[at + 1], rgba[at + 2], rgba[at + 3]);
        final height = image.height;
        image.dispose();
        codec.dispose();
        return (pixel, height);
      }

      final (plainPixel, plainHeight) = await topCentrePixel(plainPath);
      final (barPixel, barHeight) = await topCentrePixel(barPath);
      return (dir.path, plainPixel, barPixel, plainHeight, barHeight);
    });
    // runAsync types its result as nullable; the callback always
    // returns, so the value is there.
    final (dirPath, plainPixel, barPixel, plainHeight, barHeight) =
        result!;
    addTearDown(() {
      // Synchronous delete: teardown must not await real futures.
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    // The bar is really there: at top-centre the Bar style shows
    // the semi-transparent black bar (alpha well above zero, dark
    // channels), where Plain has either transparency or a white
    // letter — the two pixels can never be equal.
    expect(barPixel.$4, greaterThan(100), reason: 'bar pixel: $barPixel');
    expect(barPixel.$1, lessThan(60), reason: 'bar pixel: $barPixel');
    expect(barPixel, isNot(plainPixel),
        reason: 'plain $plainPixel vs bar $barPixel');
    // The bar's padding makes its canvas taller than Plain's.
    expect(barHeight, greaterThan(plainHeight));
  });

  testWidgets('shadow style renders without error at every size',
      (tester) async {
    // The shadow painter is a second layout + paint pass; run it at
    // all three sizes to prove none of them breaks.
    final paths = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_shadow_');
      final paths = <String>[];
      for (final size in TitleSize.values) {
        paths.add(await renderer.render(
          settings: TitleSettings(
            text: 'Hello',
            size: size,
            style: TitleStyle.shadow,
          ),
          exportWidth: 720,
          outputPath: '${dir.path}/shadow_${size.name}.png',
        ));
      }
      return (dir.path, paths);
    });
    // runAsync types its result as nullable; the value is there.
    final (dirPath, shadowPaths) = paths!;
    addTearDown(() {
      // Synchronous delete: teardown must not await real futures.
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    // All three sizes produced real, non-empty PNG files.
    expect(shadowPaths.length, TitleSize.values.length);
    for (final path in shadowPaths) {
      final bytes = File(path).readAsBytesSync();
      expect(bytes.length, greaterThan(100), reason: path);
      expect(pngSize(File(path)).$1, 720, reason: path);
    }
  });

  // Decodes a PNG to its raw RGBA bytes + dimensions, for the
  // pixel-level proofs below. Runs inside runAsync (real codec).
  Future<(List<int>, int, int)> decodeRgba(String path) async {
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final data =
        await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final rgba = data!.buffer.asUint8List().toList();
    final size = (image.width, image.height);
    image.dispose();
    codec.dispose();
    return (rgba, size.$1, size.$2);
  }

  testWidgets('outline style draws a coloured stroke and a dark fill',
      (tester) async {
    // Yellow outline title: the pixel proof looks for yellow-ish
    // pixels (the stroke, drawn by a Paint — present whatever font
    // drew the glyphs) and dark translucent pixels (the fill),
    // which plain white text would never produce.
    final result = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_outl_');
      final path = await renderer.render(
        settings: const TitleSettings(
          text: 'Hello',
          style: TitleStyle.outline,
          color: TitleColor.yellow,
        ),
        exportWidth: 720,
        outputPath: '${dir.path}/outline.png',
      );
      final (rgba, w, h) = await decodeRgba(path);
      var yellow = 0;
      var darkFill = 0;
      for (var i = 0; i < rgba.length; i += 4) {
        final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2], a = rgba[i + 3];
        if (a < 40) continue;
        // The chosen yellow (0xFFFFEB3B), tolerating antialiasing.
        if (r > 200 && g > 180 && b < 130) yellow++;
        // The dark translucent fill (black at 50% over nothing).
        if (r < 70 && g < 70 && b < 70) darkFill++;
      }
      return (dir.path, yellow, darkFill, w, h);
    });
    final (dirPath, yellow, darkFill, w, h) = result!;
    addTearDown(() {
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    expect(w, 720);
    expect(h, greaterThan(0));
    expect(yellow, greaterThan(50),
        reason: 'the yellow stroke must really be drawn');
    expect(darkFill, greaterThan(50),
        reason: 'the dark fill must really be drawn');
  });

  testWidgets('a badge renders its coloured pill and white label',
      (tester) async {
    // The SUBSCRIBE badge: a red pill (0xFFE53935) with white
    // bold text. The pill is drawn by a Paint, so its pixels are
    // provable in any environment: lots of red, some white (the
    // letters), sane strip dimensions.
    final result = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_badge_');
      final path = await renderer.renderBadge(
        badge: StickerBadge.subscribe,
        size: TitleSize.medium,
        exportWidth: 720,
        outputPath: '${dir.path}/badge.png',
      );
      final (rgba, w, h) = await decodeRgba(path);
      var red = 0;
      var white = 0;
      for (var i = 0; i < rgba.length; i += 4) {
        final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2], a = rgba[i + 3];
        if (a < 200) continue;
        if (r > 180 && g < 110 && b < 110) red++;
        if (r > 230 && g > 230 && b > 230) white++;
      }
      return (dir.path, red, white, w, h);
    });
    final (dirPath, red, white, w, h) = result!;
    addTearDown(() {
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    // A wide, short strip — a pill, not a square.
    expect(w, greaterThan(h * 2), reason: 'badge is ${w}x$h');
    expect(red, greaterThan(1000), reason: 'the red pill fill');
    expect(white, greaterThan(50), reason: 'the white label letters');
  });

  testWidgets('a sticker renders a real PNG with drawn pixels',
      (tester) async {
    // HONEST SCOPE: this environment's Flutter test engine cannot
    // rasterise colour emoji (verified: even an explicit
    // 'Noto Color Emoji' family yields the placeholder box) — on
    // the phone, Android's own emoji font draws the real glyph
    // through the same text layout. What this test proves is the
    // part this machine CAN prove: renderSticker produces a real
    // PNG, hugging the glyph, with actually-drawn (non-transparent)
    // pixels — the drawing pipeline the export overlays.
    final result = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_stkr_');
      final path = await renderer.renderSticker(
        emoji: '🔥',
        size: TitleSize.large,
        exportWidth: 720,
        outputPath: '${dir.path}/sticker.png',
      );
      final bytes = await File(path).readAsBytes();
      final (rgba, w, h) = await decodeRgba(path);
      var drawn = 0;
      for (var i = 3; i < rgba.length; i += 4) {
        if (rgba[i] > 30) drawn++;
      }
      return (dir.path, bytes.length, drawn, w, h);
    });
    final (dirPath, byteCount, drawn, w, h) = result!;
    addTearDown(() {
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    expect(byteCount, greaterThan(100));
    expect(w, greaterThan(0));
    expect(h, greaterThan(0));
    expect(drawn, greaterThan(100),
        reason: 'the sticker canvas must carry drawn pixels');
  });
}
