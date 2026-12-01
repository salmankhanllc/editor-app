// clipper_title_test.dart — WAVE 67: the Clipper title
// style — the GTA6 hook heading as a built-in Title Style.
// The word-colour rule is pure and pinned word by word; the
// preset is pinned in the recipe table; and the renderer is
// proven on real pixels: the bordered black box is drawn,
// and a word typed in ALL CAPS comes out in the accent
// yellow while a lowercase word stays white.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/title_png.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/title_style_preset.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the word-colour rule', () {
    test('the heading is always all capitals', () {
      expect(clipperHeadingText('crazy Win today'), 'CRAZY WIN TODAY');
      expect(clipperHeadingText('ALREADY CAPS'), 'ALREADY CAPS');
      expect(clipperHeadingText(''), '');
    });

    test('a word earns the yellow by being typed in capitals', () {
      // Two or more letters, every one a capital.
      expect(clipperWordIsAccent('CRAZY'), isTrue);
      expect(clipperWordIsAccent('WIN'), isTrue);
      expect(clipperWordIsAccent('GO!'), isTrue); // letters G, O
      expect(clipperWordIsAccent('EPIC2'), isTrue); // digits ride along
      expect(clipperWordIsAccent('2FAST'), isTrue);
      // Anything lowercase in it keeps it white.
      expect(clipperWordIsAccent('win'), isFalse);
      expect(clipperWordIsAccent('Win'), isFalse);
      expect(clipperWordIsAccent('crazy'), isFalse);
      // Fewer than two letters never earns it.
      expect(clipperWordIsAccent('I'), isFalse);
      expect(clipperWordIsAccent('A'), isFalse);
      expect(clipperWordIsAccent('123'), isFalse);
      expect(clipperWordIsAccent(''), isFalse);
    });
  });

  group('the Clipper preset', () {
    test('it stands in the built-in recipes with its values', () {
      // The recipe, by name.
      final clipper =
          titleStylePresets.singleWhere((p) => p.name == 'Clipper');
      expect(clipper.id, 'clipper');
      expect(clipper.style, TitleStyle.clipper);
      expect(clipper.color, TitleColor.white);
      expect(clipper.size, TitleSize.large);
      expect(clipper.letterSpacing, 0);
      expect(clipper.allCaps, isTrue);
      expect(clipper.animation, TitleAnimation.none);
    });

    test('applying it dresses a title in the Clipper style '
        'and nothing else', () {
      // A title with its own words, place and timing.
      const before = TitleSettings(
        text: 'my CRAZY day',
        position: TitlePosition.bottom,
        timing: TitleTiming.first3s,
      );
      final clipper =
          titleStylePresets.singleWhere((p) => p.name == 'Clipper');
      final after = clipper.applyTo(before);
      // The style landed; the words, place and timing rode
      // through (the preset contract, as for every recipe).
      expect(after.style, TitleStyle.clipper);
      expect(after.text, 'my CRAZY day');
      expect(after.position, TitlePosition.bottom);
      expect(after.timing, TitleTiming.first3s);
    });
  });

  group('the renderer', () {
    // The renderer, shared by the renders below.
    final renderer = TitlePngRenderer();

    // Loads the bundled Anton into the test engine, so the
    // renders draw the real face (the feature shots' habit).
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final anton = FontLoader('Anton');
      anton.addFont(rootBundle.load('assets/fonts/Anton-Regular.ttf'));
      await anton.load();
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
    // antialiasing's slack).
    bool isAccent((int, int, int, int) p) =>
        p.$1 > 200 && p.$2 > 150 && p.$3 < 110 && p.$4 > 200;

    // True when a pixel reads as white letter ink.
    bool isWhite((int, int, int, int) p) =>
        p.$1 > 200 && p.$2 > 200 && p.$3 > 200 && p.$4 > 200;

    testWidgets('draws the bordered black box, the yellow '
        'word and the white word', (tester) async {
      // The render does REAL async work, so it runs inside
      // runAsync (the title_png_test habit).
      final outcome = await tester.runAsync(() async {
        final dir =
            await Directory.systemTemp.createTemp('editor_clipper_');
        final path = '${dir.path}/title.png';
        await renderer.render(
          settings: const TitleSettings(
            text: 'BIG win',
            style: TitleStyle.clipper,
            size: TitleSize.large,
          ),
          exportWidth: 1080,
          outputPath: path,
        );
        final decoded = await decode(File(path));
        await dir.delete(recursive: true);
        return decoded;
      });
      final (rgba, width, height) = outcome!;
      // The canvas is the full export width, and the box
      // gives it a heading's height.
      expect(width, 1080);
      expect(height, greaterThan(100));

      // The box's left edge on the middle row: the first
      // opaque pixel scanning in from the left.
      final midY = height ~/ 2;
      var boxX = -1;
      for (var x = 0; x < width; x++) {
        if (pixel(rgba, width, x, midY).$4 > 200) {
          boxX = x;
          break;
        }
      }
      expect(boxX, greaterThan(0), reason: 'the box is drawn');
      // Inside the box's padding (past its left border, short
      // of the letters): the solid near-black box colour.
      final inside = pixel(rgba, width, boxX + 20, midY);
      expect(inside.$1, lessThan(40));
      expect(inside.$2, lessThan(40));
      expect(inside.$3, lessThan(40));
      expect(inside.$4, greaterThan(200));

      // The border: accent-yellow pixels stand in the box's
      // top rows (the border's top edge).
      var borderFound = false;
      for (var y = 0; y < 10 && !borderFound; y++) {
        for (var x = boxX; x < width - boxX; x++) {
          if (isAccent(pixel(rgba, width, x, y))) {
            borderFound = true;
            break;
          }
        }
      }
      expect(borderFound, isTrue, reason: 'the yellow border is drawn');

      // The words: in the text band — the box's interior at
      // the letters' middle height, clear of all four borders
      // and of the corner arcs (whose radius reaches further
      // in than the border's width) — BOTH colours stand: the
      // yellow of the typed-caps "BIG" and the white of the
      // lowercase "win".
      var accentFound = false;
      var whiteFound = false;
      for (var y = (height * 0.35).floor(); y < height * 0.65; y++) {
        for (var x = boxX + 12; x < width - boxX - 12; x++) {
          final p = pixel(rgba, width, x, y);
          if (isAccent(p)) accentFound = true;
          if (isWhite(p)) whiteFound = true;
        }
      }
      expect(accentFound, isTrue, reason: 'BIG is drawn yellow');
      expect(whiteFound, isTrue, reason: 'win is drawn white');
    });

    testWidgets('a heading with no typed capitals draws no '
        'yellow words', (tester) async {
      final outcome = await tester.runAsync(() async {
        final dir =
            await Directory.systemTemp.createTemp('editor_clipper_');
        final path = '${dir.path}/title.png';
        await renderer.render(
          settings: const TitleSettings(
            text: 'big win',
            style: TitleStyle.clipper,
            size: TitleSize.large,
          ),
          exportWidth: 1080,
          outputPath: path,
        );
        final decoded = await decode(File(path));
        await dir.delete(recursive: true);
        return decoded;
      });
      final (rgba, width, height) = outcome!;
      // The box's left edge on the middle row (as in the test
      // above): the text band is the box's INTERIOR — between
      // its side borders — so the border's own yellow never
      // enters the scan.
      final midY = height ~/ 2;
      var boxX = -1;
      for (var x = 0; x < width; x++) {
        if (pixel(rgba, width, x, midY).$4 > 200) {
          boxX = x;
          break;
        }
      }
      expect(boxX, greaterThan(0), reason: 'the box is drawn');
      // In the text band (the letters' middle height, clear
      // of the borders and corner arcs, as in the test
      // above): white letters stand, and no accent yellow
      // appears at all — the border is the only yellow in
      // the picture, and it stands outside this band.
      var accentFound = false;
      var whiteFound = false;
      for (var y = (height * 0.35).floor(); y < height * 0.65; y++) {
        for (var x = boxX + 12; x < width - boxX - 12; x++) {
          final p = pixel(rgba, width, x, y);
          if (isAccent(p)) accentFound = true;
          if (isWhite(p)) whiteFound = true;
        }
      }
      expect(whiteFound, isTrue);
      expect(accentFound, isFalse);
    });
  });
}
