// brand_colour_render_test.dart — a title wearing a My Brand
// colour really is DRAWN in that colour: the title PNG renderer
// paints with TitleSettings' custom ARGB when one is set (the
// pixel proof), and with the built-in colour exactly as before
// when none is.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/title_png.dart';
import 'package:editor/models/title_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The renderer the panels and the export share.
  final renderer = TitlePngRenderer();

  testWidgets('a brand colour title paints in the brand colour',
      (tester) async {
    // The renders do REAL async work, so they run inside
    // runAsync (the title PNG tests' standing pattern). Returns
    // (temp dir, the brand render's modal ink, the plain
    // render's modal ink).
    final result = await tester.runAsync(() async {
      // A scratch folder for the two renders.
      final dir = await Directory.systemTemp.createTemp('editor_brand_');
      // Renders one title and answers the colour most of its
      // fully-solid pixels wear — the ink colour, ignoring the
      // antialiased edges.
      Future<(int, int, int)> modalInk(TitleSettings settings, String name) async {
        // The render itself, at a phone export width.
        final path = '${dir.path}/$name.png';
        await renderer.render(
          settings: settings,
          exportWidth: 720,
          outputPath: path,
        );
        // Decode the PNG to raw RGBA bytes.
        final bytes = await File(path).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final image = frame.image;
        final data =
            await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final rgba = data!.buffer.asUint8List();
        // Count the solid pixels per colour.
        final counts = <(int, int, int), int>{};
        for (var at = 0; at + 3 < rgba.length; at += 4) {
          // Only fully solid pixels are ink (edges blend out).
          if (rgba[at + 3] != 255) continue;
          final key = (rgba[at], rgba[at + 1], rgba[at + 2]);
          counts[key] = (counts[key] ?? 0) + 1;
        }
        image.dispose();
        codec.dispose();
        // The most-worn solid colour.
        return counts.entries
            .reduce((a, b) => a.value >= b.value ? a : b)
            .key;
      }

      // The same words twice: once in a brand colour (a deep
      // green no built-in title colour equals), once plain white.
      final brandInk = await modalInk(
        const TitleSettings(
          text: 'Hello',
          size: TitleSize.large,
          customArgb: 0xFF33691E,
        ),
        'brand',
      );
      final plainInk = await modalInk(
        const TitleSettings(text: 'Hello', size: TitleSize.large),
        'plain',
      );
      return (dir.path, brandInk, plainInk);
    });
    // runAsync types its result as nullable; the callback always
    // returns, so the values are there.
    final (dirPath, brandInk, plainInk) = result!;
    addTearDown(() {
      // Synchronous delete: teardown must not await real futures.
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    // The brand render's ink IS the brand colour.
    expect(brandInk, (0x33, 0x69, 0x1E));
    // The plain render's ink is the built-in white, untouched.
    expect(plainInk, (0xFF, 0xFF, 0xFF));
  });
}
