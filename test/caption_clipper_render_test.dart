// caption_clipper_render_test.dart — WAVE 68: the Clipper
// caption look's renderer (TitlePngRenderer.renderCaption),
// proven on real pixels like wave 67's heading: Montserrat
// Black capitals, white with a black outline, and the word
// being spoken filled in the accent yellow — in its own
// stretch of the line and nowhere else.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/title_png.dart';
import 'package:editor/models/title_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the Clipper caption renderer', () {
    // The renderer, shared by the renders below.
    final renderer = TitlePngRenderer();

    // Loads the bundled Montserrat Black into the test
    // engine, so the renders draw the real face (the
    // feature shots' habit).
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final montserrat = FontLoader('Montserrat');
      montserrat.addFont(
        rootBundle.load('assets/fonts/Montserrat-Black.ttf'),
      );
      await montserrat.load();
    });

    // Decodes a rendered PNG to its raw RGBA bytes and size.
    Future<(Uint8List, int, int)> decode(File file) async {
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      return (data!.buffer.asUint8List(), frame.image.width,
          frame.image.height);
    }

    // One pixel of a decoded image, as (r, g, b, a).
    (int, int, int, int) pixel(Uint8List rgba, int width, int x, int y) {
      final at = (y * width + x) * 4;
      return (rgba[at], rgba[at + 1], rgba[at + 2], rgba[at + 3]);
    }

    // True when a pixel reads as the accent yellow (allowing
    // antialiasing's slack) — the wave-67 test's measure.
    bool isAccent((int, int, int, int) p) =>
        p.$1 > 200 && p.$2 > 150 && p.$3 < 110 && p.$4 > 200;

    // True when a pixel reads as white letter ink.
    bool isWhite((int, int, int, int) p) =>
        p.$1 > 200 && p.$2 > 200 && p.$3 > 200 && p.$4 > 200;

    // True when a pixel reads as the black outline: opaque
    // and near-black.
    bool isBlack((int, int, int, int) p) =>
        p.$1 < 60 && p.$2 < 60 && p.$3 < 60 && p.$4 > 200;

    // Renders one caption line and decodes it (the render
    // does REAL async work, so it runs inside runAsync —
    // the title tests' habit).
    Future<(Uint8List, int, int)> render(
      WidgetTester tester, {
      required String text,
      required int highlightWord,
    }) async {
      final outcome = await tester.runAsync(() async {
        final dir =
            await Directory.systemTemp.createTemp('editor_caption_');
        final path = '${dir.path}/caption.png';
        await renderer.renderCaption(
          text: text,
          size: TitleSize.medium,
          exportWidth: 1080,
          highlightWord: highlightWord,
          outputPath: path,
        );
        final decoded = await decode(File(path));
        await dir.delete(recursive: true);
        return decoded;
      });
      return outcome!;
    }

    // Scans the letters' band of a decoded caption (the
    // middle stretch of its height, where the glyphs' bodies
    // stand) and answers what stands where: the leftmost and
    // rightmost accent columns, and whether white ink and
    // black outline stand anywhere in the band.
    ({
      int accentMin,
      int accentMax,
      bool white,
      bool black,
      bool whiteLeftOfAccent,
      bool whiteRightOfAccent,
    }) scanBand(Uint8List rgba, int width, int height) {
      // The accent's extent (unset until a pixel is found).
      var accentMin = -1;
      var accentMax = -1;
      var white = false;
      var black = false;
      // The band's rows.
      final top = (height * 0.3).floor();
      final bottom = (height * 0.7).ceil();
      for (var y = top; y < bottom; y++) {
        for (var x = 0; x < width; x++) {
          final p = pixel(rgba, width, x, y);
          if (isAccent(p)) {
            if (accentMin < 0 || x < accentMin) accentMin = x;
            if (x > accentMax) accentMax = x;
          }
          if (isWhite(p)) white = true;
          if (isBlack(p)) black = true;
        }
      }
      // White ink on each side of the accent's extent (the
      // words that are NOT lit).
      var whiteLeft = false;
      var whiteRight = false;
      if (accentMin >= 0) {
        for (var y = top; y < bottom; y++) {
          for (var x = 0; x < width; x++) {
            if (!isWhite(pixel(rgba, width, x, y))) continue;
            if (x < accentMin) whiteLeft = true;
            if (x > accentMax) whiteRight = true;
          }
        }
      }
      return (
        accentMin: accentMin,
        accentMax: accentMax,
        white: white,
        black: black,
        whiteLeftOfAccent: whiteLeft,
        whiteRightOfAccent: whiteRight,
      );
    }

    testWidgets('the spoken word is yellow, its neighbours '
        'white, all of it outlined in black', (tester) async {
      // Three equal words; the middle one is being spoken.
      final (rgba, width, height) = await render(
        tester,
        text: 'HELLO BRAVE WORLD',
        highlightWord: 1,
      );
      // The canvas is the full export width, one line tall.
      expect(width, 1080);
      expect(height, greaterThan(50));
      expect(height, lessThan(160));

      final scan = scanBand(rgba, width, height);
      // The yellow stands — in the line's middle stretch,
      // where BRAVE sits: not in the outer fifths, where
      // HELLO and WORLD stand alone.
      expect(scan.accentMin, greaterThanOrEqualTo(0),
          reason: 'the spoken word is drawn yellow');
      expect(scan.accentMin, greaterThan(width * 0.2));
      expect(scan.accentMax, lessThan(width * 0.8));
      // The unlit words stand in white, on BOTH sides of
      // the yellow, and the black outline stands with them.
      expect(scan.white, isTrue);
      expect(scan.whiteLeftOfAccent, isTrue,
          reason: 'HELLO stands white before the yellow');
      expect(scan.whiteRightOfAccent, isTrue,
          reason: 'WORLD stands white after the yellow');
      expect(scan.black, isTrue, reason: 'the outline is drawn');
    });

    testWidgets('with no word spoken, the line is all white '
        'and no yellow stands anywhere', (tester) async {
      final (rgba, width, height) = await render(
        tester,
        text: 'HELLO BRAVE WORLD',
        highlightWord: -1,
      );
      final scan = scanBand(rgba, width, height);
      expect(scan.accentMin, -1, reason: 'no yellow without a word');
      expect(scan.white, isTrue);
      expect(scan.black, isTrue);
    });

    testWidgets('the first word lights at the line\u2019s start, '
        'not the middle', (tester) async {
      final (rgba, width, height) = await render(
        tester,
        text: 'HELLO BRAVE WORLD',
        highlightWord: 0,
      );
      final scan = scanBand(rgba, width, height);
      // The yellow hugs the line's left-hand word: it starts
      // in the left third and ends before the middle.
      expect(scan.accentMin, greaterThanOrEqualTo(0));
      expect(scan.accentMin, lessThan(width * 0.35));
      expect(scan.accentMax, lessThan(width * 0.5));
      // And white still stands to its right (the unlit rest).
      expect(scan.whiteRightOfAccent, isTrue);
    });
  });
}
