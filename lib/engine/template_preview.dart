// template_preview.dart — WAVE 93: a Podcast
// Template's card preview, composed by the app's
// OWN title renderer (engine/title_png.dart) — a
// real preview, not an icon: the template's name
// drawn as a title in its own style (its title
// treatment and accent), over a dark card, with
// its sample caption line drawn by the caption
// renderer underneath, one word lit in the
// accent. When the user's brand kit is in force,
// the kit's accent is handed in and the preview
// wears it instead — the standing precedence, so
// the card never promises colours the render
// would not use.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../models/podcast_template.dart';
import '../models/title_settings.dart';
import 'title_png.dart';

// The seam the sheet's card previews come
// through: tests hand in a fake; the app hands in
// [AppTemplatePreviewRenderer].
abstract class TemplatePreviewRenderer {
  // Draws [template]'s preview to [outputPath]
  // and answers the path. [kitAccentArgb], when
  // given, is the brand kit's accent in force —
  // it replaces the template's own accent in the
  // title's border/shouted words and the caption's
  // lit word.
  Future<String> render({
    required PodcastTemplate template,
    required String outputPath,
    int? kitAccentArgb,
  });
}

// The production renderer: the title renderer
// draws the two parts, and this class composites
// them onto the card with dart:ui.
class AppTemplatePreviewRenderer implements TemplatePreviewRenderer {
  // The title/caption renderer both parts come
  // from.
  final TitlePngRenderer _titles;

  AppTemplatePreviewRenderer({TitlePngRenderer? titles})
    : _titles = titles ?? TitlePngRenderer();

  // The card's measures: a 3:2 card, wide enough
  // for the renderer's type to read at card size.
  static const int cardWidth = 480;
  static const int cardHeight = 320;

  @override
  Future<String> render({
    required PodcastTemplate template,
    required String outputPath,
    int? kitAccentArgb,
  }) async {
    // The accent in force: the kit's when one is
    // in force, else the template style's own
    // (null = the renderer's standing yellow).
    final accent = kitAccentArgb ?? template.style.accentArgb;
    // The two parts, drawn by the standing
    // renderer at the card's width, beside the
    // card's own file.
    final titlePath = await _titles.render(
      settings: TitleSettings(
        text: template.name,
        position: TitlePosition.top,
        size: TitleSize.large,
        style: template.style.titleStyle,
        timing: TitleTiming.wholeVideo,
      ),
      exportWidth: cardWidth,
      outputPath: '$outputPath.title.png',
      clipperAccentArgb: accent,
    );
    final captionPath = await _titles.renderCaption(
      text: template.sampleCaption,
      size: TitleSize.medium,
      exportWidth: cardWidth,
      highlightWord: template.sampleHighlight,
      outputPath: '$outputPath.caption.png',
      highlightArgb: accent,
    );
    // The composite: the dark card, the title in
    // the upper third, the caption line in the
    // lower third, both centred and fitted inside
    // the card's width with a margin.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      const Rect.fromLTWH(0, 0, cardWidth * 1.0, cardHeight * 1.0),
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, cardWidth * 1.0, cardHeight * 1.0),
      Paint()..color = const Color(0xFF14141C),
    );
    await _drawPart(
      canvas,
      titlePath,
      top: 34,
      maxWidth: cardWidth * 0.86,
    );
    await _drawPart(
      canvas,
      captionPath,
      top: cardHeight - 104,
      maxWidth: cardWidth * 0.9,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(cardWidth, cardHeight);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(outputPath).writeAsBytes(bytes!.buffer.asUint8List());
    return outputPath;
  }

  // Draws one rendered part PNG onto the card:
  // decoded, scaled down to [maxWidth] when wider,
  // centred horizontally, its top at [top].
  Future<void> _drawPart(
    Canvas canvas,
    String path, {
    required double top,
    required double maxWidth,
  }) async {
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final part = frame.image;
    final scale = part.width > maxWidth ? maxWidth / part.width : 1.0;
    final drawnWidth = part.width * scale;
    final drawnHeight = part.height * scale;
    final left = (cardWidth - drawnWidth) / 2;
    canvas.drawImageRect(
      part,
      Rect.fromLTWH(0, 0, part.width * 1.0, part.height * 1.0),
      Rect.fromLTWH(left, top, drawnWidth, drawnHeight),
      Paint()..filterQuality = FilterQuality.medium,
    );
    part.dispose();
  }
}
