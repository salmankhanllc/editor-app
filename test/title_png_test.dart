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

  group('letter spacing and ALL CAPS (model)', () {
    test('displayText capitalises for drawing; the stored text stays',
        () {
      const typed = TitleSettings(text: 'Hello World');
      expect(typed.displayText, 'Hello World');
      const capped = TitleSettings(text: 'Hello World', allCaps: true);
      expect(capped.displayText, 'HELLO WORLD');
      // The stored words are never rewritten by the choice.
      expect(capped.text, 'Hello World');
    });

    test('JSON round trip; a legacy save loads with the defaults', () {
      const title = TitleSettings(
        text: 'Hi',
        letterSpacing: 6,
        allCaps: true,
      );
      final restored = TitleSettings.fromJson(title.toJson());
      expect(restored.letterSpacing, 6);
      expect(restored.allCaps, isTrue);
      // A save from before the two keys existed.
      final legacy = TitleSettings.fromJson(const {'text': 'Hi'});
      expect(legacy.letterSpacing, 0);
      expect(legacy.allCaps, isFalse);
    });
  });

  testWidgets('spacing 0 renders byte-identical to the default title',
      (tester) async {
    final result = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_sp0_');
      final plainPath = '${dir.path}/plain.png';
      final zeroPath = '${dir.path}/zero.png';
      await renderer.render(
        settings: const TitleSettings(text: 'Hello'),
        exportWidth: 720,
        outputPath: plainPath,
      );
      await renderer.render(
        settings: const TitleSettings(
          text: 'Hello',
          letterSpacing: 0,
          allCaps: false,
        ),
        exportWidth: 720,
        outputPath: zeroPath,
      );
      return (
        dir.path,
        await File(plainPath).readAsBytes(),
        await File(zeroPath).readAsBytes(),
      );
    });
    final (dirPath, plain, zero) = result!;
    addTearDown(() {
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    // The defaults add NOTHING to the drawing: same PNG, byte for
    // byte — the legacy rendering is untouched.
    expect(zero, plain);
  });

  testWidgets('letter spacing widens the drawn words', (tester) async {
    // The ink bounding box (alpha above a whisper) of 'Hello' at
    // spacing 0 vs spacing 20, same everything else.
    final result = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_spw_');
      Future<int> inkWidth(double spacing) async {
        final path = '${dir.path}/s$spacing.png';
        await renderer.render(
          settings: TitleSettings(text: 'Hello', letterSpacing: spacing),
          exportWidth: 720,
          outputPath: path,
        );
        final (rgba, w, h) = await decodeRgba(path);
        var minX = w, maxX = -1;
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            if (rgba[(y * w + x) * 4 + 3] > 30) {
              if (x < minX) minX = x;
              if (x > maxX) maxX = x;
            }
          }
        }
        return maxX - minX + 1;
      }

      return (dir.path, await inkWidth(0), await inkWidth(20));
    });
    final (dirPath, tight, wide) = result!;
    addTearDown(() {
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    // Four gaps × 20 reference px × (720/1080) ≈ 53 px wider;
    // assert a clear widening, not an exact count (glyph shapes
    // decide the last pixels).
    expect(wide, greaterThan(tight + 25));
  });

  testWidgets('ALL CAPS renders exactly the capitalised title',
      (tester) async {
    // The honest limit of a pixel proof in this environment: the
    // test font draws every glyph as the same box, so 'Hello' and
    // 'HELLO' are pixel-identical HERE (on a phone's real fonts
    // they are not). What CAN be proven: the caps render is
    // produced from the capitalised words — byte-identical to
    // rendering the capitalised text typed out — for more than
    // one input. The capitalisation itself is proven at the
    // model (displayText, in the group above), and the renderer
    // draws displayText in every painter.
    final result = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_cap_');
      Future<List<int>> renderBytes(TitleSettings settings, String name) async {
        final path = '${dir.path}/$name.png';
        await renderer.render(
          settings: settings,
          exportWidth: 720,
          outputPath: path,
        );
        return File(path).readAsBytes();
      }

      return (
        dir.path,
        await renderBytes(
            const TitleSettings(text: 'Hello', allCaps: true), 'caps1'),
        await renderBytes(const TitleSettings(text: 'HELLO'), 'upper1'),
        await renderBytes(
            const TitleSettings(text: 'My Holiday', allCaps: true),
            'caps2'),
        await renderBytes(
            const TitleSettings(text: 'MY HOLIDAY'), 'upper2'),
      );
    });
    final (dirPath, caps1, upper1, caps2, upper2) = result!;
    addTearDown(() {
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    // The caps render IS the capitalised render, for both inputs.
    expect(caps1, upper1);
    expect(caps2, upper2);
  });

  group('bend (renderer)', () {
    // The topmost inked row (alpha above a whisper) within the
    // column range [x0, x1) of a decoded image, or -1 when the
    // range carries no ink at all.
    int topInk(List<int> rgba, int w, int h, int x0, int x1) {
      for (var y = 0; y < h; y++) {
        for (var x = x0; x < x1; x++) {
          if (rgba[(y * w + x) * 4 + 3] > 30) return y;
        }
      }
      return -1;
    }

    // True when any ink touches the image's outermost row or
    // column — the clipping the bend renderer's safety padding
    // exists to prevent.
    bool edgeInk(List<int> rgba, int w, int h) {
      for (var x = 0; x < w; x++) {
        if (rgba[x * 4 + 3] > 30) return true;
        if (rgba[((h - 1) * w + x) * 4 + 3] > 30) return true;
      }
      for (var y = 0; y < h; y++) {
        if (rgba[(y * w) * 4 + 3] > 30) return true;
        if (rgba[(y * w + w - 1) * 4 + 3] > 30) return true;
      }
      return false;
    }

    testWidgets('bend 0 renders byte-identical to the default title',
        (tester) async {
      final result = await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('editor_b0_');
        final plainPath = '${dir.path}/plain.png';
        final zeroPath = '${dir.path}/zero.png';
        await renderer.render(
          settings: const TitleSettings(text: 'Hello'),
          exportWidth: 720,
          outputPath: plainPath,
        );
        await renderer.render(
          settings: const TitleSettings(text: 'Hello', bend: 0),
          exportWidth: 720,
          outputPath: zeroPath,
        );
        return (
          dir.path,
          await File(plainPath).readAsBytes(),
          await File(zeroPath).readAsBytes(),
        );
      });
      final (dirPath, plain, zero) = result!;
      addTearDown(() {
        final dir = Directory(dirPath);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      // Bend 0 never reaches the arc: same PNG, byte for byte.
      expect(zero, plain);
    });

    // Renders the flat title and both full bends of one long
    // title and decodes all three. Shared by the two arc proofs.
    Future<(String, (List<int>, int, int), (List<int>, int, int),
        (List<int>, int, int))> renderArcs(
      WidgetTester tester,
    ) async {
      final result = await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('editor_arc_');
        // One render at [bend], decoded to raw pixels.
        Future<(List<int>, int, int)> renderBend(int bend) async {
          final path = '${dir.path}/bend$bend.png';
          await renderer.render(
            settings: TitleSettings(
              text: 'HELLO WORLD',
              size: TitleSize.large,
              bend: bend,
            ),
            exportWidth: 720,
            outputPath: path,
          );
          return decodeRgba(path);
        }

        return (
          dir.path,
          await renderBend(0),
          await renderBend(100),
          await renderBend(-100),
        );
      });
      return result!;
    }

    testWidgets('bend up: taller, the middle rides highest, no '
        'clipped ink', (tester) async {
      final (dirPath, flat, up, _) = await renderArcs(tester);
      addTearDown(() {
        final dir = Directory(dirPath);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final (upRgba, upW, upH) = up;
      final (_, _, flatH) = flat;
      // The arc needs more height than the straight line.
      expect(upH, greaterThan(flatH));
      // The middle third's ink starts HIGHER (a smaller row)
      // than either end's — the rainbow's crown is in the middle.
      final leftTop = topInk(upRgba, upW, upH, 0, 240);
      final midTop = topInk(upRgba, upW, upH, 240, 480);
      final rightTop = topInk(upRgba, upW, upH, 480, 720);
      expect(midTop, greaterThanOrEqualTo(0),
          reason: 'the middle carries ink');
      expect(midTop, lessThan(leftTop - 8),
          reason: 'middle top $midTop vs left top $leftTop');
      expect(midTop, lessThan(rightTop - 8),
          reason: 'middle top $midTop vs right top $rightTop');
      // No rotated corner is clipped by the canvas edge.
      expect(edgeInk(upRgba, upW, upH), isFalse);
    });

    testWidgets('bend down: taller, the middle rides lowest, no '
        'clipped ink', (tester) async {
      final (dirPath, flat, _, down) = await renderArcs(tester);
      addTearDown(() {
        final dir = Directory(dirPath);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final (downRgba, downW, downH) = down;
      final (_, _, flatH) = flat;
      // The arc needs more height than the straight line.
      expect(downH, greaterThan(flatH));
      // The middle third's ink starts LOWER (a bigger row) than
      // either end's — the smile's dip is in the middle.
      final leftTop = topInk(downRgba, downW, downH, 0, 240);
      final midTop = topInk(downRgba, downW, downH, 240, 480);
      final rightTop = topInk(downRgba, downW, downH, 480, 720);
      expect(midTop, greaterThanOrEqualTo(0),
          reason: 'the middle carries ink');
      expect(midTop, greaterThan(leftTop + 8),
          reason: 'middle top $midTop vs left top $leftTop');
      expect(midTop, greaterThan(rightTop + 8),
          reason: 'middle top $midTop vs right top $rightTop');
      // No rotated corner is clipped by the canvas edge.
      expect(edgeInk(downRgba, downW, downH), isFalse);
    });
  });

  group('title effect (model)', () {
    test('the default is no effect', () {
      expect(const TitleSettings(text: 'Hi').effect, TitleEffect.none);
    });

    test('every effect round-trips through JSON', () {
      for (final effect in TitleEffect.values) {
        final restored = TitleSettings.fromJson(
          TitleSettings(text: 'Hi', effect: effect).toJson(),
        );
        expect(restored.effect, effect, reason: effect.name);
      }
    });

    test('a legacy save loads with no effect; an unknown name too',
        () {
      // A save from before the Effects shelf existed has no
      // 'effect' key at all.
      final legacy = TitleSettings.fromJson(const {'text': 'Hi'});
      expect(legacy.effect, TitleEffect.none);
      // A hand-mangled name falls back to none, like every other
      // enum the loader reads.
      final mangled = TitleSettings.fromJson(
        const {'text': 'Hi', 'effect': 'sparkle'},
      );
      expect(mangled.effect, TitleEffect.none);
    });

    test('copyWith sets the effect and keeps it', () {
      const plain = TitleSettings(text: 'Hi');
      final glowing = plain.copyWith(effect: TitleEffect.glow);
      expect(glowing.effect, TitleEffect.glow);
      // An unrelated copyWith leaves it on.
      expect(glowing.copyWith(text: 'Yo').effect, TitleEffect.glow);
    });
  });

  testWidgets('effect none renders byte-identical to the default '
      'title', (tester) async {
    final result = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_fx0_');
      final plainPath = '${dir.path}/plain.png';
      final nonePath = '${dir.path}/none.png';
      await renderer.render(
        settings: const TitleSettings(text: 'Hello'),
        exportWidth: 720,
        outputPath: plainPath,
      );
      await renderer.render(
        settings: const TitleSettings(
          text: 'Hello',
          effect: TitleEffect.none,
        ),
        exportWidth: 720,
        outputPath: nonePath,
      );
      return (
        dir.path,
        await File(plainPath).readAsBytes(),
        await File(nonePath).readAsBytes(),
      );
    });
    final (dirPath, plain, none) = result!;
    addTearDown(() {
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    // No effect adds NOTHING to the drawing: same PNG, byte for
    // byte — the legacy rendering is untouched.
    expect(none, plain);
  });

  group('title effects (renderer)', () {
    // The ink bounding box (alpha above a whisper) of a decoded
    // image: (minX, minY, maxX, maxY).
    (int, int, int, int) inkBox(List<int> rgba, int w, int h) {
      var minX = w, minY = h, maxX = -1, maxY = -1;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (rgba[(y * w + x) * 4 + 3] > 30) {
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      return (minX, minY, maxX, maxY);
    }

    // The (r, g, b, a) pixel at (x, y) of a decoded image.
    (int, int, int, int) pixelAt(List<int> rgba, int w, int x, int y) {
      final at = (y * w + x) * 4;
      return (rgba[at], rgba[at + 1], rgba[at + 2], rgba[at + 3]);
    }

    // Counts the pixels of the title's yellow (0xFFFFEB3B, the
    // colour the proofs below draw in), tolerating antialiasing.
    int yellowCount(List<int> rgba) {
      var count = 0;
      for (var i = 0; i < rgba.length; i += 4) {
        final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
        final a = rgba[i + 3];
        if (a > 40 && r > 200 && g > 180 && b < 130) count++;
      }
      return count;
    }

    testWidgets('hollow draws the outline only — the middle of a '
        'letter is empty', (tester) async {
      final result = await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('editor_hol_');
        // One letter, so its ink box IS one glyph: its centre is
        // inside the letter whatever font drew it.
        const plain = TitleSettings(text: 'H', color: TitleColor.yellow);
        final plainPath = '${dir.path}/plain.png';
        final hollowPath = '${dir.path}/hollow.png';
        await renderer.render(
          settings: plain,
          exportWidth: 720,
          outputPath: plainPath,
        );
        await renderer.render(
          settings: plain.copyWith(effect: TitleEffect.hollow),
          exportWidth: 720,
          outputPath: hollowPath,
        );
        return (
          dir.path,
          await decodeRgba(plainPath),
          await decodeRgba(hollowPath),
        );
      });
      final (dirPath, plainImg, hollowImg) = result!;
      addTearDown(() {
        final dir = Directory(dirPath);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final (pRgba, pW, pH) = plainImg;
      final (hRgba, hW, hH) = hollowImg;
      // The glyph's centre in the plain render is solid yellow.
      final box = inkBox(pRgba, pW, pH);
      final cx = (box.$1 + box.$3) ~/ 2;
      final cyPlain = (box.$2 + box.$4) ~/ 2;
      final centrePlain = pixelAt(pRgba, pW, cx, cyPlain);
      expect(centrePlain.$4, greaterThan(200),
          reason: 'plain centre: $centrePlain');
      expect(centrePlain.$1, greaterThan(200),
          reason: 'plain centre: $centrePlain');
      // The same centre in the hollow render — shifted down by
      // half the canvas growth (the stroke's room splits around
      // the letters) — is EMPTY: nothing fills the letter.
      final cyHollow = cyPlain + (hH - pH) ~/ 2;
      final centreHollow = pixelAt(hRgba, hW, cx, cyHollow);
      expect(centreHollow.$4, lessThan(40),
          reason: 'hollow centre: $centreHollow');
      // But the outline itself is really drawn, in the colour…
      expect(yellowCount(hRgba), greaterThan(50),
          reason: 'the yellow stroke must really be drawn');
      // …and it is ONLY an outline: far less colour than the
      // filled letter carries.
      expect(
        yellowCount(hRgba),
        lessThan(yellowCount(pRgba) ~/ 2),
        reason: 'hollow ${yellowCount(hRgba)} vs filled '
            '${yellowCount(pRgba)}',
      );
    });

    testWidgets('glow lays a tinted halo where the plain title '
        'is transparent', (tester) async {
      final result = await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('editor_glo_');
        const plain = TitleSettings(
          text: 'Hello',
          color: TitleColor.yellow,
        );
        final plainPath = '${dir.path}/plain.png';
        final glowPath = '${dir.path}/glow.png';
        await renderer.render(
          settings: plain,
          exportWidth: 720,
          outputPath: plainPath,
        );
        await renderer.render(
          settings: plain.copyWith(effect: TitleEffect.glow),
          exportWidth: 720,
          outputPath: glowPath,
        );
        return (
          dir.path,
          await decodeRgba(plainPath),
          await decodeRgba(glowPath),
        );
      });
      final (dirPath, plainImg, glowImg) = result!;
      addTearDown(() {
        final dir = Directory(dirPath);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final (pRgba, pW, pH) = plainImg;
      final (gRgba, gW, gH) = glowImg;
      // The glow canvas grew around the drawing, both ways.
      expect(gW, greaterThan(pW));
      expect(gH, greaterThan(pH));
      // The drawing sits padded by half the growth on each side.
      final padX = (gW - pW) ~/ 2;
      final padY = (gH - pH) ~/ 2;
      final box = inkBox(pRgba, pW, pH);
      final midY = (box.$2 + box.$4) ~/ 2;
      // Four pixels LEFT of the letters: empty in the plain
      // render…
      final plainSpot = pixelAt(pRgba, pW, box.$1 - 4, midY);
      expect(plainSpot.$4, lessThan(10), reason: 'plain: $plainSpot');
      // …and tinted with real alpha in the glow render.
      final haloSpot = pixelAt(gRgba, gW, box.$1 + padX - 4, midY + padY);
      expect(haloSpot.$4, greaterThan(30), reason: 'halo: $haloSpot');
      expect(haloSpot.$1, greaterThan(40), reason: 'halo: $haloSpot');
      expect(haloSpot.$2, greaterThan(35), reason: 'halo: $haloSpot');
      // The halo is the title's YELLOW, not white light: the red
      // channel clearly beats the blue (255/235/59, blurred).
      expect(haloSpot.$1, greaterThan(haloSpot.$3 + 20),
          reason: 'halo: $haloSpot');
      // And the letters themselves stay solid in the middle.
      final midX = (box.$1 + box.$3) ~/ 2;
      final centre = pixelAt(gRgba, gW, midX + padX, midY + padY);
      expect(centre.$4, greaterThan(200), reason: 'centre: $centre');
    });

    testWidgets('echo trails fading copies down-right of the '
        'real title', (tester) async {
      final result = await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('editor_ech_');
        const plain = TitleSettings(
          text: 'Hello',
          color: TitleColor.yellow,
        );
        final plainPath = '${dir.path}/plain.png';
        final echoPath = '${dir.path}/echo.png';
        await renderer.render(
          settings: plain,
          exportWidth: 720,
          outputPath: plainPath,
        );
        await renderer.render(
          settings: plain.copyWith(effect: TitleEffect.echo),
          exportWidth: 720,
          outputPath: echoPath,
        );
        return (
          dir.path,
          await decodeRgba(plainPath),
          await decodeRgba(echoPath),
        );
      });
      final (dirPath, plainImg, echoImg) = result!;
      addTearDown(() {
        final dir = Directory(dirPath);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final (pRgba, pW, pH) = plainImg;
      final (eRgba, eW, eH) = echoImg;
      final box = inkBox(pRgba, pW, pH);
      final eBox = inkBox(eRgba, eW, eH);
      // The main copy sits one offset in from the left (the
      // canvas grew by two offsets: one of room, one of trail).
      final offX = (eW - pW) ~/ 2;
      // Ink reaches beyond the main copy's right and bottom
      // edges — the trail — by a clear margin.
      expect(
        eBox.$3,
        greaterThan(box.$3 + offX + 3),
        reason: 'echo right ${eBox.$3} vs main right ${box.$3 + offX}',
      );
      expect(
        eBox.$4,
        greaterThan(box.$4 + 3),
        reason: 'echo bottom ${eBox.$4} vs main bottom ${box.$4}',
      );
      // The trail is FADED: past the main copy's right edge the
      // pixels carry intermediate alpha (the two copies), never
      // the full-strength letter.
      var fadedTrail = 0;
      for (var y = 0; y < eH; y++) {
        for (var x = box.$3 + offX + 1; x < eW; x++) {
          final a = eRgba[(y * eW + x) * 4 + 3];
          if (a > 40 && a < 200) fadedTrail++;
        }
      }
      expect(fadedTrail, greaterThan(50),
          reason: 'the faded copies must really trail');
      // The main copy itself is full strength at its centre.
      final midX = (box.$1 + box.$3) ~/ 2 + offX;
      final midY = (box.$2 + box.$4) ~/ 2;
      expect(pixelAt(eRgba, eW, midX, midY).$4, greaterThan(200));
    });

    testWidgets('splice shifts only the middle band sideways',
        (tester) async {
      final result = await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('editor_spl_');
        // A wide title, so every band carries ink across the
        // whole line and each band's centroid is meaningful.
        const plain = TitleSettings(
          text: 'HELLO WORLD',
          size: TitleSize.large,
        );
        final plainPath = '${dir.path}/plain.png';
        final splicePath = '${dir.path}/splice.png';
        await renderer.render(
          settings: plain,
          exportWidth: 720,
          outputPath: plainPath,
        );
        await renderer.render(
          settings: plain.copyWith(effect: TitleEffect.splice),
          exportWidth: 720,
          outputPath: splicePath,
        );
        return (
          dir.path,
          await decodeRgba(plainPath),
          await decodeRgba(splicePath),
        );
      });
      final (dirPath, plainImg, spliceImg) = result!;
      addTearDown(() {
        final dir = Directory(dirPath);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final (pRgba, pW, pH) = plainImg;
      final (sRgba, sW, sH) = spliceImg;
      // The splice canvas widened by the shift room; the height
      // is the drawing's own.
      expect(sW, greaterThan(pW));
      expect(sH, pH);
      // The ink centroid of rows [y0, y1), with [xOff] removed
      // so a padded image compares directly with the plain one.
      double centroid(List<int> rgba, int w, int y0, int y1, int xOff) {
        var sum = 0.0;
        var n = 0;
        for (var y = y0; y < y1; y++) {
          for (var x = 0; x < w; x++) {
            if (rgba[(y * w + x) * 4 + 3] > 30) {
              sum += x - xOff;
              n++;
            }
          }
        }
        return n == 0 ? -1 : sum / n;
      }

      // The padding the splice added at the left.
      final pad = (sW - pW) ~/ 2;
      // The promised shift: 4% of the drawing's width.
      final shift = pW * 0.04;
      for (var band = 0; band < 3; band++) {
        // This band's rows (the renderer's exact thirds).
        final y0 = (pH * band) ~/ 3;
        final y1 = (pH * (band + 1)) ~/ 3;
        final plainC = centroid(pRgba, pW, y0, y1, 0);
        final spliceC = centroid(sRgba, sW, y0, y1, pad);
        if (band == 1) {
          // The middle band moved right by about the shift.
          expect(
            spliceC - plainC,
            greaterThan(shift / 2),
            reason: 'middle band moved ${spliceC - plainC}, '
                'shift is $shift',
          );
        } else {
          // The top and bottom bands stayed where they were.
          expect(
            (spliceC - plainC).abs(),
            lessThan(6),
            reason: 'band $band moved ${spliceC - plainC}',
          );
        }
      }
    });
  });
}
