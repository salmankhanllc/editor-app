// title_png.dart — draws the project's overlays into PNG files:
// the text title, the emoji sticker, and the graphic badges.
//
// Why PNGs: the export overlays pictures, not live text, so an
// overlay looks exactly the same on every platform and the ffmpeg
// graph stays simple (one overlay filter per PNG — see the command
// builder). Each PNG is drawn fresh at every export from the
// project's settings, so it always matches what the panels say.
//
// The drawing uses dart:ui directly (TextPainter + Canvas). For the
// title, the text is laid out in the chosen colour, bold, at a font
// size scaled to the export width, centred on a transparent canvas
// exactly as wide as the exported frame; the chosen STYLE changes
// the drawing around the letters: Plain is the letters alone, Bar
// first paints a semi-transparent black rounded bar behind them,
// Shadow first paints a dark copy of the letters shifted slightly
// down-right, and Outline paints the letters as a dark translucent
// fill edged with a stroke in the chosen colour. A sticker is one
// emoji glyph drawn on a canvas of its own size; a badge is a
// rounded pill in the badge's colour with its words in bold white.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../models/sticker_settings.dart';
import '../models/title_settings.dart';

// Draws overlay PNGs (titles, stickers, badges). One instance is
// reusable; every call writes a complete new file.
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
    // letters), the shadow's shift (about 3% of the font size) and
    // the outline's stroke width (about 7% of the font size).
    final barPadX = fontSize * 0.35;
    final barPadY = fontSize * 0.18;
    final shadowOffset = fontSize * 0.03;
    final outlineStroke = fontSize * 0.07;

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

    // The outline style needs TWO painters of its own: the letters
    // as a dark translucent fill, and the same letters stroked in
    // the chosen colour. Together they replace the plain letters
    // painter (which is still laid out above — its metrics size
    // the canvas for every style).
    final outlineFillPainter = settings.style == TitleStyle.outline
        ? (TextPainter(
            text: TextSpan(
              text: settings.text,
              style: style.copyWith(color: const Color(0x80000000)),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: exportWidth.toDouble()))
        : null;
    final outlineStrokePainter = settings.style == TitleStyle.outline
        ? (TextPainter(
            text: TextSpan(
              text: settings.text,
              style: style.copyWith(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = outlineStroke
                  ..strokeJoin = StrokeJoin.round
                  ..color = Color(settings.color.argb),
              ),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: exportWidth.toDouble()))
        : null;

    // The canvas height: the laid-out text height plus the room the
    // style adds — the bar's top and bottom padding, the shadow's
    // downward shift, or the outline stroke's full width (half of
    // it spills above the letters, half below) — at least one pixel
    // overall, so a degenerate layout can never make a 0-height
    // image ffmpeg would choke on.
    final extraHeight = switch (settings.style) {
      TitleStyle.plain => 0.0,
      TitleStyle.solidBar => barPadY * 2,
      TitleStyle.shadow => shadowOffset,
      TitleStyle.outline => outlineStroke,
    };
    final width = exportWidth;
    final height = (painter.height + extraHeight).ceil() < 1
        ? 1
        : (painter.height + extraHeight).ceil();

    // Where the letters start: centred horizontally; vertically at
    // the top for Plain/Shadow, one bar-padding down for Bar so the
    // bar wraps them evenly, or half a stroke down for Outline so
    // the stroke's top half is not clipped off the canvas.
    final textX = (width - painter.width) / 2;
    final textY = switch (settings.style) {
      TitleStyle.solidBar => barPadY,
      TitleStyle.outline => outlineStroke / 2,
      _ => 0.0,
    };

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
    if (outlineFillPainter != null && outlineStrokePainter != null) {
      // Outline style: the dark fill first, then the coloured
      // stroke over it — the plain letters painter is NOT painted.
      outlineFillPainter.paint(canvas, Offset(textX, textY));
      outlineStrokePainter.paint(canvas, Offset(textX, textY));
    } else {
      // The letters themselves, on top of whatever the style drew.
      painter.paint(canvas, Offset(textX, textY));
    }
    final picture = recorder.endRecording();

    // Rasterise and write the PNG, then release the painters.
    final path = await _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_title.png',
    );
    painter.dispose();
    shadowPainter?.dispose();
    outlineFillPainter?.dispose();
    outlineStrokePainter?.dispose();
    return path;
  }

  // Draws ONE emoji (any text glyph, really — the renderer draws
  // whatever string it is given) into a PNG of the glyph's own
  // size, for the sticker overlay. The glyph's font size is TWICE
  // the title fraction of the export width: at the same size
  // choice a sticker must read as a sticker, not as a letter.
  // Returns the path written. The caller only calls this when a
  // sticker is chosen (StickerSettings.hasSticker).
  Future<String> renderSticker({
    required String emoji,
    required TitleSize size,
    required int exportWidth,
    String? outputPath,
  }) async {
    // The glyph's font size (see the note above).
    final fontSize = exportWidth * size.widthFraction * 2;

    // Lay the glyph out with no width constraint: the canvas hugs
    // the glyph exactly, so the overlay's centre placement is the
    // glyph's centre.
    final painter = TextPainter(
      text: TextSpan(text: emoji, style: TextStyle(fontSize: fontSize)),
      textDirection: TextDirection.ltr,
    )..layout();

    // The canvas: exactly the laid-out glyph (at least one pixel,
    // as in render()).
    final width = painter.width.ceil() < 1 ? 1 : painter.width.ceil();
    final height = painter.height.ceil() < 1 ? 1 : painter.height.ceil();

    // Record the drawing: the glyph alone on transparency.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    painter.paint(canvas, Offset.zero);
    final picture = recorder.endRecording();

    // Rasterise and write the PNG, then release the painter.
    final path = await _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_sticker.png',
    );
    painter.dispose();
    return path;
  }

  // Draws one graphic badge (StickerBadge) into a PNG: a rounded
  // pill filled with the badge's colour, its words in bold white
  // centred inside. The pill's text is drawn at the title's font
  // size for the size choice, so a badge and a title at the same
  // size choice read at the same scale. Returns the path written.
  Future<String> renderBadge({
    required StickerBadge badge,
    required TitleSize size,
    required int exportWidth,
    String? outputPath,
  }) async {
    // The words' font size: the title fraction of the export width.
    final fontSize = exportWidth * size.widthFraction;

    // The pill's padding, scaled from the font size like the title
    // bar's: about 0.6em at the sides, 0.3em above and below.
    final padX = fontSize * 0.6;
    final padY = fontSize * 0.3;

    // The words' style: bold white on the badge's colour.
    final textStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.bold,
      color: const Color(0xFFFFFFFF),
    );
    // The REC badge's dot is red while its words stay white, so its
    // text is two spans; every other badge is a single white span.
    final span = badge == StickerBadge.rec
        ? TextSpan(
            children: [
              TextSpan(
                text: '●',
                style:
                    textStyle.copyWith(color: const Color(0xFFFF1744)),
              ),
              const TextSpan(text: ' REC'),
            ],
            style: textStyle,
          )
        : TextSpan(text: badge.text, style: textStyle);

    // Lay the words out (no wrapping — a badge is one short line).
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
    )..layout();

    // The canvas: the words plus their padding, exactly the pill.
    final width = (painter.width + padX * 2).ceil();
    final height = (painter.height + padY * 2).ceil();

    // Record the drawing: the pill, then the words centred in it.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    // The pill: fully rounded ends (radius = half the height).
    final pill = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Radius.circular(height / 2),
    );
    canvas.drawRRect(pill, Paint()..color = Color(badge.argb));
    // The words, centred in the pill.
    painter.paint(
      canvas,
      Offset((width - painter.width) / 2, (height - painter.height) / 2),
    );
    final picture = recorder.endRecording();

    // Rasterise and write the PNG, then release the painter.
    final path = await _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_badge.png',
    );
    painter.dispose();
    return path;
  }

  // Rasterises [picture] at [width]x[height], encodes it as PNG
  // bytes and writes them to [outputPath] (or a temp file named
  // [fallbackName] when no path is given). Returns the path
  // written. Shared by every render method above — the encode and
  // write are identical whatever was drawn. The picture is
  // disposed here; the callers dispose their own painters.
  Future<String> _encodeAndWrite(
    ui.Picture picture,
    int width,
    int height,
    String? outputPath,
    String fallbackName,
  ) async {
    // Rasterise the picture and encode it as PNG bytes.
    final image = await picture.toImage(width, height);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    // Release the drawing resources now that the bytes are out.
    image.dispose();
    picture.dispose();
    if (byteData == null) {
      throw StateError('Could not encode the overlay image.');
    }

    // Write the PNG where the export can read it.
    final path =
        outputPath ?? '${Directory.systemTemp.path}/$fallbackName';
    await File(path).writeAsBytes(byteData.buffer.asUint8List());
    return path;
  }
}
