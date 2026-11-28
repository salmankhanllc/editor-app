// title_png.dart — draws the project's text title into a PNG file.
//
// Why a PNG: the export overlays a picture, not live text, so the
// title looks exactly the same on every platform and the ffmpeg graph
// stays simple (one overlay filter — see the command builder). The
// PNG is drawn fresh at every export from the project's TitleSettings,
// so it always matches what the Text panel says.
//
// The drawing uses dart:ui directly (TextPainter + Canvas): the text
// is laid out in the chosen colour, bold, at a font size scaled to
// the export width, centred on a transparent canvas exactly as wide
// as the exported frame. The chosen STYLE changes the drawing around
// the letters: Plain is the letters alone, Bar first paints a
// semi-transparent black rounded bar behind them, and Shadow first
// paints a dark copy of the letters shifted slightly down-right.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../models/title_settings.dart';

// Draws titles to PNG files. One instance is reusable; every call
// writes a complete new file.
class TitlePngRenderer {
  // Draws [settings]' title for a frame [exportWidth] pixels wide and
  // writes the PNG to [outputPath] (or a fixed temp file when no path
  // is given). Returns the path written. The caller only calls this
  // when the title has text (TitleSettings.hasTitle).
  Future<String> render({
    required TitleSettings settings,
    required int exportWidth,
    String? outputPath,
  }) async {
    // The font size: the size choice as a share of the export width
    // (medium at 1080 wide is about 70 px — a proper heading).
    final fontSize = exportWidth * settings.size.widthFraction;

    // The style measurements, all scaled from the font size so they
    // grow and shrink with the title itself: the bar's padding
    // (about 0.35em at the sides, 0.18em above and below the
    // letters) and the shadow's shift (about 3% of the font size).
    final barPadX = fontSize * 0.35;
    final barPadY = fontSize * 0.18;
    final shadowOffset = fontSize * 0.03;

    // The text style: bold, the chosen colour, no background — the
    // canvas stays transparent around the letters.
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.bold,
      color: Color(settings.color.argb),
    );

    // Lay the words out across the full export width so long titles
    // wrap instead of running off the frame.
    final painter = TextPainter(
      text: TextSpan(text: settings.text, style: style),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: exportWidth.toDouble());

    // The shadow style needs its own painter: the same words in
    // semi-transparent black, painted first and shifted, so the real
    // letters land on top of their own shadow.
    final shadowPainter = settings.style == TitleStyle.shadow
        ? (TextPainter(
            text: TextSpan(
              text: settings.text,
              style: style.copyWith(color: const Color(0x99000000)),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: exportWidth.toDouble()))
        : null;

    // The canvas height: the laid-out text height plus the room the
    // style adds — the bar's top and bottom padding, or the shadow's
    // downward shift (at least one pixel overall, so a degenerate
    // layout can never make a 0-height image ffmpeg would choke on).
    final extraHeight = switch (settings.style) {
      TitleStyle.plain => 0.0,
      TitleStyle.solidBar => barPadY * 2,
      TitleStyle.shadow => shadowOffset,
    };
    final width = exportWidth;
    final height = (painter.height + extraHeight).ceil() < 1
        ? 1
        : (painter.height + extraHeight).ceil();

    // Where the letters start: centred horizontally; vertically at
    // the top for Plain/Shadow, or one bar-padding down for Bar so
    // the bar wraps them evenly.
    final textX = (width - painter.width) / 2;
    final textY = settings.style == TitleStyle.solidBar ? barPadY : 0.0;

    // Record the drawing.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    if (settings.style == TitleStyle.solidBar) {
      // The bar: a semi-transparent black rounded rectangle behind
      // the letters, padded by the amounts measured above.
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          textX - barPadX,
          0,
          painter.width + barPadX * 2,
          height.toDouble(),
        ),
        Radius.circular(barPadY),
      );
      canvas.drawRRect(barRect, Paint()..color = const Color(0xA6000000));
    }
    // The shadow copy goes down first (Shadow style only), shifted
    // down-right by the shadow offset.
    shadowPainter?.paint(
      canvas,
      Offset(textX + shadowOffset, shadowOffset),
    );
    // The letters themselves, on top of whatever the style drew.
    painter.paint(canvas, Offset(textX, textY));
    final picture = recorder.endRecording();

    // Rasterise the picture and encode it as PNG bytes.
    final image = await picture.toImage(width, height);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    // Release the drawing resources now that the bytes are out.
    image.dispose();
    picture.dispose();
    painter.dispose();
    shadowPainter?.dispose();
    if (byteData == null) {
      throw StateError('Could not encode the title image.');
    }

    // Write the PNG where the export can read it.
    final path =
        outputPath ?? '${Directory.systemTemp.path}/editor_title.png';
    await File(path).writeAsBytes(byteData.buffer.asUint8List());
    return path;
  }
}
