// title_png.dart — draws the project's overlays into PNG files:
// the text title, the emoji sticker, the graphic badges, and the
// user's own photo stickers (resized from the photo file itself).
//
// Why PNGs: the export overlays pictures, not live text, so an
// overlay looks exactly the same on every platform and the ffmpeg
// graph stays simple (one overlay filter per PNG — see the command
// builder). Each PNG is drawn fresh at every export from the
// project's settings, so it always matches what the panels say.
//
// The drawing uses dart:ui directly (TextPainter + Canvas). For the
// title, the text is laid out in the chosen colour, bold, at a font
// size scaled to the export width — with the title's letter spacing
// scaled the same way, and its words capitalised when its ALL CAPS
// choice is on (TitleSettings.displayText) — centred on a
// transparent canvas exactly as wide as the exported frame; the
// chosen STYLE changes
// the drawing around the letters: Plain is the letters alone, Bar
// first paints a semi-transparent black rounded bar behind them,
// Shadow first paints a dark copy of the letters shifted slightly
// down-right, and Outline paints the letters as a dark translucent
// fill edged with a stroke in the chosen colour. The Clipper style
// (wave 67) is a different drawing altogether — the GTA6 hook
// heading: Anton, all capitals, white on a bordered black box,
// ALL-CAPS-typed words in yellow — drawn by _renderClipper. A title with a
// BEND is drawn cluster by cluster along an arc instead (see
// _renderBent). A title with an EFFECT is transformed whole-image
// on top of that drawing: Hollow swaps the letters for a
// stroke-only drawing, and Glow / Echo / Splice composite copies
// of the finished drawing around it (see _encodeWithEffect); a
// bent title draws no effect — the arc paints letter by letter
// while effects are whole-image, and the Text panel says so where
// the choice is made. A sticker is one
// emoji glyph drawn on a canvas of its own size; a badge is a
// rounded pill in the badge's colour with its words in bold white.

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:characters/characters.dart';
import 'package:flutter/painting.dart';

import '../models/logo_settings.dart';
import '../models/sticker_settings.dart';
import '../models/title_settings.dart';
import 'fact_card.dart';

// Draws overlay PNGs (titles, stickers, badges). One instance is
// reusable; every call writes a complete new file.
class TitlePngRenderer {
  // Draws [settings]' title for a frame [exportWidth] pixels wide and
  // writes the PNG to [outputPath] (or a fixed temp file when no path
  // is given). Returns the path written. The caller only calls this
  // when the title has text (TitleSettings.hasTitle).
  //
  // [scale] multiplies the render width (and so the font size and
  // every measurement derived from it — the whole drawing scales
  // proportionally, layout and wrapping included): it is how a
  // motion track's sampled moments draw the title at that moment's
  // size (models/motion_track.dart). The default 1 draws exactly
  // the PNG this method has always drawn, byte for byte.
  Future<String> render({
    required TitleSettings settings,
    required int exportWidth,
    String? outputPath,
    double scale = 1.0,
    // The My Brand accent (wave 84): when the kit names one,
    // a CLIPPER title wears it in place of the standing accent
    // yellow (its border and its shouted words). Null — every
    // caller that does not pass it — draws the yellow exactly
    // as always. Other styles never read it.
    int? clipperAccentArgb,
  }) async {
    // The width this render actually draws at: the export width
    // scaled (at least one pixel, so a tiny scale on a small
    // frame can never ask for a zero-width image).
    exportWidth = (exportWidth * scale).round();
    if (exportWidth < 1) exportWidth = 1;
    // A CLIPPER title (wave 67) is drawn by its own method:
    // the boxed hook heading owns its whole look (its words,
    // its case, its colours), so none of the painters below —
    // and neither the bend nor the whole-image effects, which
    // transform a letters drawing the box is not — apply to
    // it. A bend stored on a Clipper title stays stored and
    // draws again if the style changes back.
    if (settings.style == TitleStyle.clipper) {
      return _renderClipper(
        settings: settings,
        exportWidth: exportWidth,
        outputPath: outputPath,
        accentArgb: clipperAccentArgb,
      );
    }
    // A BENT title (TitleSettings.bend != 0) is drawn letter by
    // letter along an arc — a different layout from everything
    // below, in its own method. Bend 0 never reaches it, so a
    // straight title's PNG stays byte-identical to what it has
    // always been. (An empty title has no clusters to bend and
    // takes the straight path too, exactly as before.) The
    // title's EFFECT is not drawn on the arc: effects are
    // whole-image and the arc paints letter by letter — the
    // Text panel disables the effect tiles while a bend is on
    // and prints the limit there, and the stored effect draws
    // again as soon as the title is straight.
    if (settings.bend != 0 && settings.displayText.characters.isNotEmpty) {
      return _renderBent(
        settings: settings,
        exportWidth: exportWidth,
        outputPath: outputPath,
      );
    }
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

    // The words as drawn: capitalised when the title's ALL CAPS
    // choice is on, exactly as typed when it is off (the model
    // owns the transform — see TitleSettings.displayText). Every
    // painter below draws THIS string, so the styles can never
    // disagree about the case.
    final words = settings.displayText;

    // The letter spacing at THIS render's width: the stored value
    // is measured at the model's reference width and scales with
    // the frame like the font size (TitleSettings.letterSpacing).
    // At the default 0 the TextStyle is built WITHOUT the property
    // at all, so a default title's layout — and therefore its PNG
    // bytes — is exactly what it was before the choice existed.
    final spacing = settings.letterSpacing *
        exportWidth /
        TitleSettings.letterSpacingReferenceWidth;

    // The text style: bold, the chosen colour, no background — the
    // canvas stays transparent around the letters. The colour is
    // the title's EFFECTIVE argb (models/title_settings.dart):
    // a custom My Brand colour when one is chosen, the built-in
    // colour otherwise — every painter in this file reads that
    // one getter, so a brand colour draws everywhere the built-in
    // colour used to (letters, outline stroke, glow tint, arc).
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.bold,
      color: Color(settings.effectiveArgb),
      letterSpacing: settings.letterSpacing == 0 ? null : spacing,
    );

    // Lay the words out across the full export width so long titles
    // wrap instead of running off the frame.
    final painter = TextPainter(
      text: TextSpan(text: words, style: style),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: exportWidth.toDouble());

    // The shadow style needs its own painter: the same words in
    // semi-transparent black, painted first and shifted, so the real
    // letters land on top of their own shadow.
    final shadowPainter = settings.style == TitleStyle.shadow
        ? (TextPainter(
            text: TextSpan(
              text: words,
              style: style.copyWith(color: const Color(0x99000000)),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: exportWidth.toDouble()))
        : null;

    // True when the Hollow EFFECT is on: the letters draw as a
    // stroke only, whichever style is chosen (the bar and the
    // shadow still draw as the style asks — see the painters and
    // the painting below).
    final hollow = settings.effect == TitleEffect.hollow;

    // The outline style needs TWO painters of its own: the letters
    // as a dark translucent fill, and the same letters stroked in
    // the chosen colour. Together they replace the plain letters
    // painter (which is still laid out above — its metrics size
    // the canvas for every style). Under the Hollow effect the
    // pair is not built at all: the hollow painter below replaces
    // both — a stroke with NO fill under it is the whole effect.
    final outlineFillPainter = settings.style == TitleStyle.outline &&
            !hollow
        ? (TextPainter(
            text: TextSpan(
              text: words,
              style: style.copyWith(color: const Color(0x80000000)),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: exportWidth.toDouble()))
        : null;
    final outlineStrokePainter = settings.style == TitleStyle.outline &&
            !hollow
        ? (TextPainter(
            text: TextSpan(
              text: words,
              style: style.copyWith(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = outlineStroke
                  ..strokeJoin = StrokeJoin.round
                  ..color = Color(settings.effectiveArgb),
              ),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: exportWidth.toDouble()))
        : null;

    // The Hollow effect's painter: the letters as an OUTLINE ONLY
    // — a TextStyle whose foreground is a stroke Paint makes
    // TextPainter draw the glyph paths' edges in the chosen
    // colour and fill nothing (the same stroke route the Outline
    // style's second painter takes, minus its dark fill). Same
    // stroke width as the Outline style, so the two hollow looks
    // sit at the same weight.
    final hollowStrokePainter = hollow
        ? (TextPainter(
            text: TextSpan(
              text: words,
              style: style.copyWith(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = outlineStroke
                  ..strokeJoin = StrokeJoin.round
                  ..color = Color(settings.effectiveArgb),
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
    //
    // The Hollow effect's stroke spills the same way, so a Plain
    // or Shadow title under Hollow adds the stroke's width too
    // (the Bar's padding and the Outline style's own allowance
    // already cover their hollow spill).
    final hollowRoom = hollow &&
            (settings.style == TitleStyle.plain ||
                settings.style == TitleStyle.shadow)
        ? outlineStroke
        : 0.0;
    final extraHeight = switch (settings.style) {
          TitleStyle.plain => 0.0,
          TitleStyle.solidBar => barPadY * 2,
          TitleStyle.shadow => shadowOffset,
          TitleStyle.outline => outlineStroke,
          // Unreachable (Clipper returns through _renderClipper
          // above); the arm keeps the switch exhaustive.
          TitleStyle.clipper => 0.0,
        } +
        hollowRoom;
    final width = exportWidth;
    final height = (painter.height + extraHeight).ceil() < 1
        ? 1
        : (painter.height + extraHeight).ceil();

    // Where the letters start: centred horizontally; vertically at
    // the top for Plain/Shadow, one bar-padding down for Bar so the
    // bar wraps them evenly, or half a stroke down for Outline so
    // the stroke's top half is not clipped off the canvas. A
    // Hollow Plain/Shadow title also starts half a stroke down —
    // its stroke's top half needs the same room (added above).
    final textX = (width - painter.width) / 2;
    final textY = switch (settings.style) {
      TitleStyle.solidBar => barPadY,
      TitleStyle.outline => outlineStroke / 2,
      _ when hollow => outlineStroke / 2,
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
    if (hollowStrokePainter != null) {
      // Hollow effect: the stroke ALONE — no fill of any kind
      // under it, so the letters are pure outline. (The bar and
      // the shadow above still drew: they belong to the style.)
      hollowStrokePainter.paint(canvas, Offset(textX, textY));
    } else if (outlineFillPainter != null && outlineStrokePainter != null) {
      // Outline style: the dark fill first, then the coloured
      // stroke over it — the plain letters painter is NOT painted.
      outlineFillPainter.paint(canvas, Offset(textX, textY));
      outlineStrokePainter.paint(canvas, Offset(textX, textY));
    } else {
      // The letters themselves, on top of whatever the style drew.
      painter.paint(canvas, Offset(textX, textY));
    }
    final picture = recorder.endRecording();

    // The whole-image effects (Glow / Echo / Splice) transform
    // the finished drawing: rasterise it and composite the
    // effect around it (see _encodeWithEffect). None and Hollow
    // encode the drawing exactly as recorded — for None that is
    // byte-for-byte the PNG this method has always written.
    final path = settings.effect == TitleEffect.glow ||
            settings.effect == TitleEffect.echo ||
            settings.effect == TitleEffect.splice
        ? await _encodeWithEffect(
            basePicture: picture,
            baseWidth: width,
            baseHeight: height,
            settings: settings,
            fontSize: fontSize,
            outputPath: outputPath,
          )
        : await _encodeAndWrite(
            picture,
            width,
            height,
            outputPath,
            'editor_title.png',
          );
    // Release the painters now that the PNG is written.
    painter.dispose();
    shadowPainter?.dispose();
    outlineFillPainter?.dispose();
    outlineStrokePainter?.dispose();
    hollowStrokePainter?.dispose();
    return path;
  }

  // Draws the CLIPPER title (TitleStyle.clipper, wave 67) —
  // the GTA6 Clipper hook heading — and writes the PNG exactly
  // as [render] does. The drawing follows the skill's own
  // measures (its hook-title code), scaled from the font size
  // the size choice gives, the way every style here scales:
  // the words ALL uppercased in Anton on a solid near-black
  // rounded box (#111111 at 238/255 alpha) hugging the words —
  // padding 0.42em at the sides, 0.22em above and below,
  // corner radius 0.28em — edged with a thin border in the
  // accent yellow #FFD21F (5px at the skill's 76px reference
  // size, so 5/76 em here), lines at 1.12em. The words are
  // white, EXCEPT any word the user typed in ALL CAPS, which
  // is drawn in the accent yellow (see clipperWordIsAccent) —
  // the drama-word rule the skill's headings use, so the user
  // shouts a word by typing it in capitals. The canvas is the
  // full export width, as for every title, so the overlay
  // machinery centres the box on the frame unchanged.
  Future<String> _renderClipper({
    required TitleSettings settings,
    required int exportWidth,
    String? outputPath,
    // The My Brand accent (wave 84), handed down from
    // [render]: the colour the border and the shouted words
    // wear. Null wears the standing accent yellow.
    int? accentArgb,
  }) async {
    // The accent in force for this drawing: the kit's, when
    // one was handed in, else the standing yellow.
    final accent = Color(accentArgb ?? clipperAccentArgb);
    // The font size: the size choice as a share of the export
    // width, exactly as render() computes it.
    final fontSize = exportWidth * settings.size.widthFraction;

    // The skill's box measures at THIS render's font size (see
    // the note above): the padding, the corner radius and the
    // border's width.
    final padX = fontSize * 0.42;
    final padY = fontSize * 0.22;
    final radius = fontSize * 0.28;
    final borderWidth = fontSize * (5 / 76);

    // The words as typed, split for colouring: the colour rule
    // reads the TYPED word (capitals the user typed on purpose),
    // while the letters drawn are its uppercased form.
    final typedWords = settings.text
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();

    // The heading's base style: Anton (its one weight — the
    // face is already a heavy display cut, so no bold), white,
    // lines at the skill's 1.12em.
    const white = Color(0xFFFFFFFF);
    final baseStyle = TextStyle(
      fontFamily: 'Anton',
      fontSize: fontSize,
      height: 1.12,
      color: white,
    );
    // The heading as spans: each typed word uppercased, in the
    // accent yellow when the word-colour rule says so, white
    // otherwise, single spaces between words. (An all-spaces
    // title has no words: one span of the raw heading, so the
    // layout below still has something honest to measure.)
    final span = typedWords.isEmpty
        ? TextSpan(text: clipperHeadingText(settings.text), style: baseStyle)
        : TextSpan(
            style: baseStyle,
            children: [
              for (var i = 0; i < typedWords.length; i++) ...[
                // The gap before every word but the first.
                if (i > 0) const TextSpan(text: ' '),
                // The word itself, in its earned colour.
                TextSpan(
                  text: typedWords[i].toUpperCase(),
                  style: clipperWordIsAccent(typedWords[i])
                      ? baseStyle.copyWith(
                          color: accent,
                        )
                      : null,
                ),
              ],
            ],
          );

    // Lay the heading out inside the box's inner width — the
    // export width less the box's side padding — so a long
    // heading wraps to a second line inside its box instead
    // of running off the frame (the skill caps its headings
    // at two lines by shrinking; wrapping is this renderer's
    // standing answer to an over-wide title, as in render()).
    final painter = TextPainter(
      text: span,
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: exportWidth - padX * 2);

    // The canvas: the full export width; the height is the
    // box's — the laid-out words plus their top and bottom
    // padding — at least one pixel, as everywhere here.
    final width = exportWidth;
    final boxWidth = painter.width + padX * 2;
    final boxHeight = painter.height + padY * 2;
    final height = boxHeight.ceil() < 1 ? 1 : boxHeight.ceil();

    // Where the box sits: centred horizontally on the frame,
    // at the canvas's top — the overlay's placement (top by
    // default, the upper third) does the rest downstream.
    final boxX = (width - boxWidth) / 2;

    // Record the drawing.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    // The box: the solid near-black rounded rect hugging the
    // words (its rect is the canvas's full height).
    final boxRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(boxX, 0, boxWidth, height.toDouble()),
      Radius.circular(radius),
    );
    canvas.drawRRect(boxRect, Paint()..color = const Color(clipperBoxArgb));
    // The border: the same rounded rect stroked in the accent
    // yellow, inset by half its width so the whole stroke
    // stands on the box, never half off the canvas edge.
    final borderRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        boxX + borderWidth / 2,
        borderWidth / 2,
        boxWidth - borderWidth,
        height - borderWidth,
      ),
      Radius.circular(radius),
    );
    canvas.drawRRect(
      borderRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..color = accent,
    );
    // The words themselves, centred in the box.
    painter.paint(canvas, Offset(boxX + padX, padY));
    final picture = recorder.endRecording();

    // Rasterise and write the PNG, then release the painter.
    final path = await _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_title.png',
    );
    painter.dispose();
    return path;
  }

  // Draws ONE caption line in the CLIPPER caption look
  // (CaptionLook.clipper, wave 68) — the GTA6 Clipper caption
  // style — and writes the PNG exactly as [render] does. The
  // drawing follows the skill's own caption measures: the
  // words ALL uppercased in Montserrat Black, white with a
  // black outline (a stroked copy of the whole line under the
  // filled letters, the Outline style's technique), ONE line,
  // centred, shrunk to fit the frame when it would run wider.
  // The word at [highlightWord] (an index into the line's
  // words, or -1 for none) is filled in the accent yellow
  // instead of white — the word being spoken at the moment
  // this PNG stands for. The export renders one of these per
  // highlight window (models/captions.dart's
  // captionHighlightWindows), so the yellow walks the line as
  // the speech does; a line without word timings renders once
  // with no highlight.
  Future<String> renderCaption({
    required String text,
    required TitleSize size,
    required int exportWidth,
    int highlightWord = -1,
    String? outputPath,
    // The My Brand accent (wave 84): when the kit names one,
    // the highlighted word wears it in place of the standing
    // accent yellow. Null — every caller that does not pass
    // it — draws the yellow exactly as always.
    int? highlightArgb,
  }) async {
    // The words as drawn: the line uppercased, then split —
    // the style's own case rule, like the Clipper heading's.
    final words = text
        .toUpperCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    // The line as one string again (single spaces): what the
    // outline painter draws, and the fill painter's canvas.
    final line = words.join(' ');

    // The font size: the caption size choice as a share of
    // the export width, exactly as render() computes it.
    var fontSize = exportWidth * size.widthFraction;
    // The outline's width, scaled from the font size (about
    // an eighth of it — a caption's outline must survive
    // busy footage at phone size).
    var strokeWidth = fontSize * 0.12;

    // The widest the line may run: the frame less a small
    // margin at each side (the skill's caption_max_width
    // habit — a phrase is shrunk to fit, never wrapped).
    final maxLineWidth = exportWidth * 0.94;

    // Builds the line's two painters at the current size:
    // the outline (the whole line stroked in black) and the
    // fill (the words as spans, the highlighted one yellow).
    (TextPainter, TextPainter) buildPainters() {
      // The letters' shared metrics: Montserrat Black (its
      // 900 weight — the bundled face), no colour yet (each
      // painter sets its own paint).
      final metrics = TextStyle(
        fontFamily: 'Montserrat',
        fontWeight: FontWeight.w900,
        fontSize: fontSize,
      );
      // The outline painter: the whole line as a black
      // stroke — painted first, it rings every letter.
      final outline = TextPainter(
        text: TextSpan(
          text: line,
          style: metrics.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth
              ..strokeJoin = StrokeJoin.round
              ..color = const Color(0xFF000000),
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: exportWidth.toDouble());
      // The fill painter: one span per word (its trailing
      // space riding with it — a space draws nothing, so its
      // colour is invisible either way), the highlighted
      // word in the accent yellow, the rest white.
      final fill = TextPainter(
        text: TextSpan(
          style: metrics,
          children: [
            for (var i = 0; i < words.length; i++)
              TextSpan(
                text: i == words.length - 1 ? words[i] : '${words[i]} ',
                style: TextStyle(
                  color: Color(
                    i == highlightWord
                        ? (highlightArgb ?? clipperAccentArgb)
                        : 0xFFFFFFFF,
                  ),
                ),
              ),
          ],
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: exportWidth.toDouble());
      return (outline, fill);
    }

    // The first build, at the promised size.
    var (outlinePainter, fillPainter) = buildPainters();
    // FIT: a line wider than the frame shrinks to fit one
    // line (the bent title's fit, the skill's own habit) —
    // painters rebuilt once at the smaller size, the stroke
    // shrinking with the letters.
    if (fillPainter.width > maxLineWidth && fillPainter.width > 0) {
      // How much smaller the whole line must be.
      final scale = maxLineWidth / fillPainter.width;
      outlinePainter.dispose();
      fillPainter.dispose();
      fontSize *= scale;
      strokeWidth *= scale;
      (outlinePainter, fillPainter) = buildPainters();
    }

    // The canvas: the full export width (so the overlay
    // machinery centres the line unchanged); the height is
    // the letters' plus the stroke's full width — half of it
    // spills above the letters, half below.
    final width = exportWidth;
    final height = (fillPainter.height + strokeWidth).ceil() < 1
        ? 1
        : (fillPainter.height + strokeWidth).ceil();

    // Where the letters start: centred horizontally, half a
    // stroke down so the outline's top half is not clipped.
    final textX = (width - fillPainter.width) / 2;
    final textY = strokeWidth / 2;

    // Record the drawing: the outline first, the fill over
    // it — white (and one yellow) letters ringed in black.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    outlinePainter.paint(canvas, Offset(textX, textY));
    fillPainter.paint(canvas, Offset(textX, textY));
    final picture = recorder.endRecording();

    // Rasterise and write the PNG, then release the painters.
    final path = await _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_caption.png',
    );
    outlinePainter.dispose();
    fillPainter.dispose();
    return path;
  }

  // Draws an opening TITLE CARD (wave 86, the Showcase
  // style): a full-canvas transparent PNG carrying the
  // SOURCE VIDEO'S OWN title in clean type — a short
  // accent rule, the title itself in large quiet
  // letters, and the channel's name beneath in small
  // spaced capitals — centred a breath above the
  // frame's middle, so the export can lay it over the
  // clip's own (blur-filled) picture for its opening
  // seconds. The words are the video's, handed in by
  // the caller: this draws exactly what it is given
  // and invents nothing — an empty author simply
  // leaves the channel line off. Returns the path
  // written, like every render here.
  Future<String> renderTitleCard({
    required String title,
    required String author,
    required int width,
    required int height,
    String? outputPath,
    // The accent the rule wears (ARGB): the style's
    // own colour — white for Showcase's clean look.
    // Null draws the standing clipper yellow.
    int? accentArgb,
  }) async {
    // The drawing's measures, all from the canvas
    // width so the card scales with the export: the
    // title's type at about a nineteenth of the width
    // (57 px on the 1080-wide canvas — a heading, not
    // a shout), the channel line at about half that,
    // the rule a short bar a twentieth of the width.
    final titleSize = width * 0.053;
    final authorSize = width * 0.028;
    final ruleWidth = width * 0.11;
    final ruleHeight = (width * 0.006).clamp(3.0, 10.0);
    // The text's measure: titles wrap inside 84% of
    // the canvas, centred.
    final textWidth = width * 0.84;
    final textLeft = (width - textWidth) / 2;

    // The title painter: clean type — semibold, white,
    // a whisper of letter spacing, centred, wrapped.
    final titlePainter = TextPainter(
      text: TextSpan(
        text: title,
        style: TextStyle(
          fontSize: titleSize,
          fontWeight: FontWeight.w600,
          color: const Color(0xFFFFFFFF),
          letterSpacing: titleSize * 0.01,
          height: 1.25,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: textWidth);

    // The channel painter, when a channel is known:
    // small capitals, widely spaced, white at a softer
    // strength — a credit line, not a second title.
    final authorPainter = author.trim().isEmpty
        ? null
        : (TextPainter(
            text: TextSpan(
              text: author.trim().toUpperCase(),
              style: TextStyle(
                fontSize: authorSize,
                fontWeight: FontWeight.w500,
                color: const Color(0xB3FFFFFF),
                letterSpacing: authorSize * 0.32,
              ),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: textWidth));

    // The block's whole height: rule, a breath, the
    // title's lines, a breath, the channel line when
    // one stands. The block is centred on 48% of the
    // frame height — a breath above the middle, where
    // title cards rest.
    final gapAfterRule = titleSize * 0.55;
    final gapAfterTitle = titleSize * 0.5;
    final blockHeight = ruleHeight +
        gapAfterRule +
        titlePainter.height +
        (authorPainter == null
            ? 0.0
            : gapAfterTitle + authorPainter.height);
    var y = height * 0.48 - blockHeight / 2;

    // Draw: the rule first, then the title, then the
    // channel line — each centred on the canvas.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          (width - ruleWidth) / 2,
          y,
          ruleWidth,
          ruleHeight,
        ),
        Radius.circular(ruleHeight / 2),
      ),
      Paint()..color = Color(accentArgb ?? clipperAccentArgb),
    );
    y += ruleHeight + gapAfterRule;
    titlePainter.paint(canvas, Offset(textLeft, y));
    y += titlePainter.height;
    if (authorPainter != null) {
      y += gapAfterTitle;
      authorPainter.paint(canvas, Offset(textLeft, y));
    }
    final picture = recorder.endRecording();

    // Rasterise and write the PNG, the shared way.
    return _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_title_card.png',
    );
  }

  // Draws the END CARD (wave 89): a full-canvas
  // closing card for a clip's last seconds — a solid
  // near-black frame carrying the CREATOR'S OWN
  // branding: the source video's CHANNEL name in
  // clean type (the title card's own hand, at rest
  // instead of over the picture), the accent rule
  // above it, and the user's brand-kit logo above
  // that when the kit holds one. There is NO PlayCut
  // mark on it, ever: the card is the creator's
  // sign-off, not the app's watermark (the fence in
  // SPEC.md — the app never marks its clips). The
  // words and the logo are exactly what the caller
  // hands in: an empty channel name leaves the name
  // off (the logo then stands alone), and a logo
  // file that cannot be read is skipped, never
  // fatal — the cover's logo rule. Returns the path
  // written, like every render here.
  Future<String> renderEndCard({
    required String channelName,
    required String? logoPath,
    required int width,
    required int height,
    String? outputPath,
    // The accent the rule wears (ARGB): the accent
    // in force for the clip (the kit's, the style's).
    // Null draws the standing clipper yellow.
    int? accentArgb,
  }) async {
    // The drawing's measures, from the canvas width
    // like the title card's: the name's type a
    // heading's size, the rule a short bar, the logo
    // at most a third of the width.
    final nameSize = width * 0.055;
    final ruleWidth = width * 0.11;
    final ruleHeight = (width * 0.006).clamp(3.0, 10.0);
    final textWidth = width * 0.84;
    final textLeft = (width - textWidth) / 2;

    // The logo, decoded first (its drawn height
    // shapes the block): the kit's own file, drawn
    // whole at its own aspect. A file that cannot be
    // read draws nothing (see the header).
    ui.Image? logoImage;
    if (logoPath != null) {
      try {
        final logoBytes = await File(logoPath).readAsBytes();
        final logoCodec = await ui.instantiateImageCodec(logoBytes);
        logoImage = (await logoCodec.getNextFrame()).image;
      } catch (_) {
        // The logo is skipped (see the header).
        logoImage = null;
      }
    }
    final logoWidth = logoImage == null ? 0.0 : width * 0.34;
    final logoHeight = logoImage == null
        ? 0.0
        : logoWidth * logoImage.height / logoImage.width;

    // The channel painter, when a channel is known:
    // clean semibold white, centred, wrapped — the
    // title card's credit hand at heading size. An
    // unknown channel leaves the painter null and
    // the logo stands alone.
    final name = channelName.trim();
    final namePainter = name.isEmpty
        ? null
        : (TextPainter(
            text: TextSpan(
              text: name,
              style: TextStyle(
                fontSize: nameSize,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFFFFFFF),
                letterSpacing: nameSize * 0.01,
                height: 1.25,
              ),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: textWidth));

    // The block's whole height: the logo, a breath,
    // the rule, a breath, the name — centred on the
    // frame's middle, where a sign-off rests.
    final gapAfterLogo = nameSize * 0.8;
    final gapAfterRule = nameSize * 0.55;
    final blockHeight = logoHeight +
        (logoImage != null && namePainter != null ? gapAfterLogo : 0.0) +
        (namePainter != null ? ruleHeight + gapAfterRule : 0.0) +
        (namePainter?.height ?? 0.0);
    var y = height / 2 - blockHeight / 2;

    // Draw: the solid frame first, then the block —
    // logo, rule, name, each centred on the canvas.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = const Color(0xFF111111),
    );
    if (logoImage != null) {
      canvas.drawImageRect(
        logoImage,
        Rect.fromLTWH(
          0,
          0,
          logoImage.width.toDouble(),
          logoImage.height.toDouble(),
        ),
        Rect.fromLTWH(
          (width - logoWidth) / 2,
          y,
          logoWidth,
          logoHeight,
        ),
        Paint()..filterQuality = ui.FilterQuality.high,
      );
      y += logoHeight;
      if (namePainter != null) y += gapAfterLogo;
      logoImage.dispose();
    }
    if (namePainter != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            (width - ruleWidth) / 2,
            y,
            ruleWidth,
            ruleHeight,
          ),
          Radius.circular(ruleHeight / 2),
        ),
        Paint()..color = Color(accentArgb ?? clipperAccentArgb),
      );
      y += ruleHeight + gapAfterRule;
      namePainter.paint(canvas, Offset(textLeft, y));
    }
    final picture = recorder.endRecording();

    // Rasterise and write the PNG, the shared way.
    return _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_end_card.png',
    );
  }

  // Draws ONE FRAME of the animated FACT CARD (wave
  // 88, engine/fact_card.dart): a band-sized PNG —
  // the export frame's width, the card's own height —
  // holding the fact card at the instant [state]
  // describes: the dark panel with its accent rule,
  // the source video's own title as its heading, and
  // the fact rows standing at that instant (their
  // labels in small capitals, their values bold, a
  // counting fact's number mid-climb). The card's
  // whole fade and rise ride IN the pixels (the panel
  // is composited at the state's solidity, lowered
  // by the state's shift), so the strip the frames
  // join into needs no graph-side animation at all —
  // the export simply lays the strip down for the
  // card's window (the caption strip's economy, one
  // band input for the whole animation). The words
  // are the facts the caller handed in — this draws
  // exactly what [data] holds and invents nothing.
  // Returns the path written, like every render here.
  Future<String> renderFactCardFrame({
    required FactCardData data,
    required FactCardFrameState state,
    required int width,
    String? outputPath,
    // The accent the rule wears (ARGB): the style's
    // own colour, or the brand kit's when one stands
    // (the render's accent-in-force rule). Null draws
    // the standing clipper yellow.
    int? accentArgb,
  }) async {
    // The card's measurements at this width (the one
    // source the drawing and the placement both read).
    final metrics = FactCardMetrics(width);
    final hasTitle = data.titleLine != null;
    // The panel's and the band's sizes, whole pixels.
    final panelWidth = metrics.panelWidth.round();
    final panelHeight = metrics
        .panelHeight(rowCount: data.rows.length, hasTitle: hasTitle)
        .round();
    final bandHeight = metrics
        .bandHeight(rowCount: data.rows.length, hasTitle: hasTitle)
        .round();

    // A colour at a fraction of its own strength: the
    // rows fade in with their alpha scaled (drawn over
    // the panel in the same picture, so a faded row
    // blends into the panel exactly as a fade should).
    Color faded(int argb, double strength) => Color.fromRGBO(
          (argb >> 16) & 0xFF,
          (argb >> 8) & 0xFF,
          argb & 0xFF,
          ((argb >> 24) & 0xFF) / 255 * strength,
        );

    // ---- the card itself, drawn on its own canvas --
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, panelWidth.toDouble(), panelHeight.toDouble()),
    );
    // The panel: the Clipper box's near-black, a
    // breath off solid, its corners rounded like the
    // heading box's.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, panelWidth.toDouble(), panelHeight.toDouble()),
        Radius.circular(width * 0.018),
      ),
      Paint()..color = const Color(0xF2111111),
    );
    // The text's measure: the panel less its padding.
    final textWidth = panelWidth - metrics.padX * 2;
    // The heading block, when the card carries a
    // title: the accent rule, then the title itself —
    // ONE line, ellipsised by the layout when the
    // video's title runs long (the card never wraps
    // its heading into a paragraph).
    var rowsTop = metrics.padTop;
    if (hasTitle) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            metrics.padX,
            metrics.padTop,
            metrics.ruleWidth,
            metrics.ruleHeight,
          ),
          Radius.circular(metrics.ruleHeight / 2),
        ),
        Paint()..color = Color(accentArgb ?? clipperAccentArgb),
      );
      final titlePainter = TextPainter(
        text: TextSpan(
          text: data.titleLine,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: metrics.titleSize,
            fontWeight: FontWeight.w600,
            color: const Color(0xFFFFFFFF),
            letterSpacing: metrics.titleSize * 0.01,
          ),
        ),
        textAlign: TextAlign.left,
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '\u2026',
      )..layout(maxWidth: textWidth);
      titlePainter.paint(
        canvas,
        Offset(
          metrics.padX,
          metrics.padTop + metrics.ruleHeight + metrics.gapAfterRule,
        ),
      );
      titlePainter.dispose();
      // The rows start under the heading block.
      rowsTop += metrics.ruleHeight +
          metrics.gapAfterRule +
          metrics.titleLineHeight +
          metrics.gapAfterTitle;
    }
    // The rows standing at this instant: each at ITS
    // OWN height (its index in the card's list — a
    // row that appears late never pulls the rows
    // above it down), its label left, its value
    // right, both faded by the row's own solidity.
    for (final row in state.rows) {
      // This row's vertical span and centre.
      final rowTop = rowsTop + row.index * metrics.rowHeight;
      final rowCentre = rowTop + metrics.rowHeight / 2;
      // The label: small capitals, softly lit.
      final labelPainter = TextPainter(
        text: TextSpan(
          text: row.fact.label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: metrics.labelSize,
            fontWeight: FontWeight.w600,
            color: faded(0xB3FFFFFF, row.opacity),
            letterSpacing: metrics.labelSize * 0.08,
          ),
        ),
        textAlign: TextAlign.left,
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '\u2026',
      )..layout(maxWidth: textWidth * 0.45);
      labelPainter.paint(
        canvas,
        Offset(metrics.padX, rowCentre - labelPainter.height / 2),
      );
      labelPainter.dispose();
      // The value: bold, right-aligned to the panel's
      // padded edge.
      final valuePainter = TextPainter(
        text: TextSpan(
          text: row.valueText,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: metrics.valueSize,
            fontWeight: FontWeight.w700,
            color: faded(0xFFFFFFFF, row.opacity),
          ),
        ),
        textAlign: TextAlign.right,
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '\u2026',
      )..layout(maxWidth: textWidth * 0.6);
      valuePainter.paint(
        canvas,
        Offset(
          // The value's right edge must land on the
          // panel's padded right edge: the painter is
          // placed by its OWN measured width, so the
          // edge holds whether the painter's box fills
          // its share or shrinks to the words.
          metrics.padX + textWidth - valuePainter.width,
          rowCentre - valuePainter.height / 2,
        ),
      );
      valuePainter.dispose();
    }
    final cardPicture = recorder.endRecording();

    // ---- the band: the card composited at its state -
    // Rasterise the card, then lay it into the band
    // at its margin, lowered by the state's remaining
    // slide and faded by the state's solidity (the
    // whole-image technique the title effects use: a
    // white modulate scales the alpha, the colours
    // ride untouched).
    final cardImage = await cardPicture.toImage(panelWidth, panelHeight);
    cardPicture.dispose();
    final bandRecorder = ui.PictureRecorder();
    final bandCanvas = Canvas(
      bandRecorder,
      Rect.fromLTWH(0, 0, width.toDouble(), bandHeight.toDouble()),
    );
    bandCanvas.drawImage(
      cardImage,
      Offset(metrics.marginX, state.yShiftPx),
      Paint()
        ..filterQuality = ui.FilterQuality.high
        ..colorFilter = ColorFilter.mode(
          Color.fromRGBO(255, 255, 255, state.opacity.clamp(0.0, 1.0)),
          BlendMode.modulate,
        ),
    );
    cardImage.dispose();
    final picture = bandRecorder.endRecording();

    // Rasterise and write the PNG, the shared way.
    return _encodeAndWrite(
      picture,
      width,
      bandHeight,
      outputPath,
      'editor_fact_card.png',
    );
  }

  // Draws a COVER (wave 87, the Cover Maker): one frame
  // of the video itself, filled onto the tall canvas,
  // wearing the video's own title in the Clipper
  // caption's bold letters over a darkened foot, an
  // accent bar in the standing style's (or the brand
  // kit's) colour, and — when the kit hands one in —
  // the kit's logo in the kit's own corner, size and
  // opacity. That is the whole cover: the video's own
  // picture, its own title, its own brand — nothing is
  // drawn that the video did not provide. An empty
  // title draws the frame (and the logo) alone.
  // Returns the path written, like every render here.
  Future<String> renderCover({
    required String framePath,
    required String title,
    required int width,
    required int height,
    String? outputPath,
    // The accent the bar wears (ARGB): the style's or
    // the kit's colour. Null draws the standing clipper
    // yellow.
    int? accentArgb,
    // The brand kit's logo file, when the kit holds one
    // and it is still on the phone (the caller checks);
    // null draws no logo.
    String? logoPath,
    // The kit's own placing for its logo: its corner,
    // its size as a percent of the canvas width, and
    // its opacity (0–100). They speak only when a logo
    // stands.
    LogoPosition logoPosition = LogoPosition.bottomRight,
    int logoSizePercent = 18,
    int logoOpacity = 100,
  }) async {
    // Decode the frame (the codec reads whatever the
    // grab wrote) — its pixels ARE the cover's picture.
    final frameBytes = await File(framePath).readAsBytes();
    final frameCodec = await ui.instantiateImageCodec(frameBytes);
    final frameImage = (await frameCodec.getNextFrame()).image;

    // Record the drawing on the tall canvas.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );

    // The frame, COVER-fit: scaled until it fills the
    // canvas on both axes, centred, its overflow
    // cropped — the source rectangle is the centred
    // slice of the frame with the canvas's own aspect.
    final canvasAspect = width / height;
    final frameAspect = frameImage.width / frameImage.height;
    final Rect sourceRect;
    if (frameAspect > canvasAspect) {
      // A wider frame: its sides are cropped.
      final sliceWidth = frameImage.height * canvasAspect;
      sourceRect = Rect.fromLTWH(
        (frameImage.width - sliceWidth) / 2,
        0,
        sliceWidth,
        frameImage.height.toDouble(),
      );
    } else {
      // A taller frame: its top and foot are cropped.
      final sliceHeight = frameImage.width / canvasAspect;
      sourceRect = Rect.fromLTWH(
        0,
        (frameImage.height - sliceHeight) / 2,
        frameImage.width.toDouble(),
        sliceHeight,
      );
    }
    canvas.drawImageRect(
      frameImage,
      sourceRect,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..filterQuality = ui.FilterQuality.high,
    );

    // The title block, when the cover wears a title:
    // a darkened foot so the letters read over any
    // picture, the accent bar, then the title itself.
    final words = title.trim();
    if (words.isNotEmpty) {
      // The scrim: a gradient over the frame's lower
      // half, clear at its top, near-black at the foot.
      final scrimTop = height * 0.45;
      canvas.drawRect(
        Rect.fromLTWH(0, scrimTop, width.toDouble(), height - scrimTop),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, scrimTop),
            Offset(0, height.toDouble()),
            const [Color(0x00000000), Color(0xC7000000)],
          ),
      );
      // The title's painters: the Clipper caption look
      // (renderCaption's own technique) at cover size —
      // Montserrat Black, uppercase, wrapped centred
      // inside 88% of the width, the outline stroked
      // black under the white fill. Up to three lines:
      // a cover title that runs longer is cut by the
      // layout, never shrunk to nothing.
      final fontSize = width * 0.088;
      final strokeWidth = fontSize * 0.12;
      final textWidth = width * 0.88;
      final metrics = TextStyle(
        fontFamily: 'Montserrat',
        fontWeight: FontWeight.w900,
        fontSize: fontSize,
        height: 1.12,
      );
      final upper = words.toUpperCase();
      final outline = TextPainter(
        text: TextSpan(
          text: upper,
          style: metrics.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth
              ..strokeJoin = StrokeJoin.round
              ..color = const Color(0xFF000000),
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 3,
      )..layout(maxWidth: textWidth);
      final fill = TextPainter(
        text: TextSpan(
          text: upper,
          style: metrics.copyWith(color: const Color(0xFFFFFFFF)),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 3,
      )..layout(maxWidth: textWidth);
      // The block stands at the frame's foot: the
      // title's bottom rests at 90% of the height, the
      // bar a breath above the title.
      final titleBottom = height * 0.90;
      final titleTop = titleBottom - fill.height;
      final textLeft = (width - textWidth) / 2;
      // The accent bar: centred, a sixth of the width,
      // above the title with a gap of half the type.
      final barWidth = width * 0.16;
      final barHeight = (width * 0.009).clamp(6.0, 14.0);
      final barTop = titleTop - fontSize * 0.5 - barHeight;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH((width - barWidth) / 2, barTop, barWidth, barHeight),
          Radius.circular(barHeight / 2),
        ),
        Paint()..color = Color(accentArgb ?? clipperAccentArgb),
      );
      outline.paint(canvas, Offset(textLeft, titleTop));
      fill.paint(canvas, Offset(textLeft, titleTop));
      outline.dispose();
      fill.dispose();
    }

    // The kit's logo, when one stands: decoded, drawn
    // at the kit's corner with the kit's size and
    // opacity, a margin of 4.5% of the width from the
    // canvas edges. A logo file that cannot be read
    // draws nothing — the cover stands without it,
    // never broken over a missing piece.
    if (logoPath != null) {
      try {
        final logoBytes = await File(logoPath).readAsBytes();
        final logoCodec = await ui.instantiateImageCodec(logoBytes);
        final logoImage = (await logoCodec.getNextFrame()).image;
        // The logo's drawn size: its width the kit's
        // percent of the canvas, its height following
        // the logo's own aspect.
        final logoWidth = width * logoSizePercent / 100;
        final logoHeight = logoWidth * logoImage.height / logoImage.width;
        final margin = width * 0.045;
        // The corner's origin for the logo's rectangle.
        final (logoX, logoY) = switch (logoPosition) {
          LogoPosition.topLeft => (margin, margin),
          LogoPosition.topRight => (width - margin - logoWidth, margin),
          LogoPosition.bottomLeft => (
              margin,
              height - margin - logoHeight,
            ),
          LogoPosition.bottomRight => (
              width - margin - logoWidth,
              height - margin - logoHeight,
            ),
        };
        canvas.drawImageRect(
          logoImage,
          Rect.fromLTWH(
            0,
            0,
            logoImage.width.toDouble(),
            logoImage.height.toDouble(),
          ),
          Rect.fromLTWH(logoX, logoY, logoWidth, logoHeight),
          Paint()
            ..filterQuality = ui.FilterQuality.high
            // The kit's opacity: a white modulate at the
            // chosen strength (the echo effect's own
            // technique) — 100 leaves the logo whole.
            ..colorFilter = ColorFilter.mode(
              Color.fromRGBO(255, 255, 255, logoOpacity.clamp(0, 100) / 100),
              BlendMode.modulate,
            ),
        );
        logoImage.dispose();
      } catch (_) {
        // The logo is skipped (see the note above).
      }
    }
    frameImage.dispose();
    final picture = recorder.endRecording();

    // Rasterise and write the PNG, the shared way.
    return _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_cover.png',
    );
  }

  // Draws NOTHING: a fully transparent PNG of exactly
  // [width]x[height], written exactly as [renderCaption]
  // writes (wave 83). The Direct Clips caption strip
  // (engine/direct_clip_service.dart) is one timed file
  // whose frames are the caption states; the stretches
  // where no caption stands are frames of this blank, so
  // the strip's silence is drawn by the same hand as its
  // words. A blank drawn any other way (an ffmpeg colour
  // source, say) could come back with an alpha the
  // overlay reads as a faint veil instead of nothing.
  Future<String> renderBlank({
    required int width,
    required int height,
    String? outputPath,
  }) async {
    // The recording of an empty canvas: nothing painted,
    // so every pixel keeps the canvas's own transparency.
    final recorder = ui.PictureRecorder();
    Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    final picture = recorder.endRecording();

    // Rasterise and write the PNG, the shared way.
    return _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_caption_blank.png',
    );
  }

  // Rasterises the title drawing [render] recorded and composites
  // one of the whole-image EFFECTS around it (Glow / Echo /
  // Splice — see TitleEffect), then writes the result exactly as
  // [_encodeAndWrite] writes any title PNG. An effect treats the
  // drawn title — letters with their style — as ONE picture: the
  // halo, the trailing copies and the cut bands all take the
  // whole block, bar and shadow included.
  //
  // The canvas GROWS to hold the effect (the halo's blur room,
  // the echo's trail, the splice's shift room), padded evenly
  // around the drawing wherever the effect allows, so the
  // overlay — which centres the PNG on the frame — keeps the
  // title itself where it was; only the effect spills into the
  // new room.
  Future<String> _encodeWithEffect({
    required ui.Picture basePicture,
    required int baseWidth,
    required int baseHeight,
    required TitleSettings settings,
    required double fontSize,
    required String? outputPath,
  }) async {
    // Rasterise the base drawing: the effects draw COPIES of it.
    final baseImage = await basePicture.toImage(baseWidth, baseHeight);
    // The recorded picture has been rasterised; release it.
    basePicture.dispose();

    // The effect's measurements, all scaled from the font size
    // so they grow and shrink with the title itself:
    // Glow — the blur's reach (its sigma) and the room the halo
    // needs around the drawing (three sigma: past that the blur
    // has faded to nothing).
    final glowSigma = fontSize * 0.10;
    final glowPad = (glowSigma * 3).ceil();
    // Echo — how far the far copy trails the real title, right
    // and down.
    final echoX = fontSize * 0.14;
    final echoY = fontSize * 0.10;
    // Splice — how far the middle band shifts (4% of the
    // drawing's width) and the room that shift needs at the
    // sides so the shifted band never clips off the canvas.
    final spliceShift = baseWidth * 0.04;
    final splicePad = spliceShift.ceil();

    // The grown canvas, per effect (see the note above). Echo's
    // extra width splits around the title: one offset of room at
    // the left, the trail's offset at the right.
    final (width, height) = switch (settings.effect) {
      TitleEffect.glow => (baseWidth + glowPad * 2, baseHeight + glowPad * 2),
      TitleEffect.echo => (
          baseWidth + (echoX * 2).ceil(),
          baseHeight + echoY.ceil(),
        ),
      TitleEffect.splice => (baseWidth + splicePad * 2, baseHeight),
      // None and Hollow never reach this method (render encodes
      // them directly); the base size is the honest fallback.
      _ => (baseWidth, baseHeight),
    };

    // Record the composite.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    switch (settings.effect) {
      case TitleEffect.glow:
        // The halo first: the drawing blurred hard and tinted
        // with the title's colour — the srcIn colour filter
        // keeps the drawing's alpha shape and replaces its
        // colours with the one colour, so the halo is the
        // title's own colour, softened by the blur.
        canvas.drawImage(
          baseImage,
          Offset(glowPad.toDouble(), glowPad.toDouble()),
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: glowSigma,
              sigmaY: glowSigma,
              tileMode: ui.TileMode.decal,
            )
            ..colorFilter = ColorFilter.mode(
              Color(settings.effectiveArgb),
              BlendMode.srcIn,
            ),
        );
        // The drawing itself, sharp, on top of its halo.
        canvas.drawImage(
          baseImage,
          Offset(glowPad.toDouble(), glowPad.toDouble()),
          Paint(),
        );
      case TitleEffect.echo:
        // A paint that scales a copy's alpha and leaves its
        // colours alone: a white modulate filter multiplies
        // every channel by (1, 1, 1, alpha).
        Paint faded(double alpha) => Paint()
          ..colorFilter = ColorFilter.mode(
            Color.fromRGBO(255, 255, 255, alpha),
            BlendMode.modulate,
          );
        // The far copy first: the full offset down-right, the
        // faintest of the two.
        canvas.drawImage(
          baseImage,
          Offset(echoX * 2, echoY),
          faded(0.22),
        );
        // The near copy: half the offset, half the strength.
        canvas.drawImage(
          baseImage,
          Offset(echoX * 1.5, echoY / 2),
          faded(0.45),
        );
        // The drawing itself, at full strength, one offset in
        // from the left — the trail spills right and down from
        // it, and the title stays centred in the grown canvas.
        canvas.drawImage(baseImage, Offset(echoX, 0), Paint());
      case TitleEffect.splice:
        // The three bands: the drawing cut into horizontal
        // thirds — top and bottom sitting in the padded centre,
        // the middle third shifted right by the splice amount.
        // (Drawn top, bottom, middle: the bands never overlap,
        // so the order is only for the reader.)
        final band = baseHeight / 3;
        // Draws the base rows [y0, y1) at horizontal offset [dx].
        void drawBand(double y0, double y1, double dx) {
          canvas.drawImageRect(
            baseImage,
            Rect.fromLTWH(0, y0, baseWidth.toDouble(), y1 - y0),
            Rect.fromLTWH(dx, y0, baseWidth.toDouble(), y1 - y0),
            Paint(),
          );
        }

        drawBand(0, band, splicePad.toDouble());
        drawBand(band * 2, baseHeight.toDouble(), splicePad.toDouble());
        drawBand(band, band * 2, splicePad + spliceShift);
      case TitleEffect.none || TitleEffect.hollow:
        // Unreachable (see the size switch's note): draw the
        // base plainly rather than write an empty PNG.
        canvas.drawImage(baseImage, Offset.zero, Paint());
    }
    final picture = recorder.endRecording();

    // Write the composite (the write rasterises it, which is
    // what the base image had to stay alive for), then release
    // the base image.
    final path = await _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_title.png',
    );
    baseImage.dispose();
    return path;
  }

  // Draws [settings]' title BENT along an arc (see
  // TitleSettings.bend) and writes the PNG exactly as [render]
  // does. The canvas is the export width, as always — only the
  // height grows, to hold the arc — so every overlay downstream
  // treats a bent title exactly like a straight one.
  //
  // THE ARC MATHS. The bend amount becomes a total arc angle
  //   theta = bend / 100 × 120 degrees   (signed: + up, − down)
  // and the title's laid-out width W is treated as the arc's
  // LENGTH, which fixes the radius R = W / theta (signed, like
  // theta). A cluster whose centre sits at arc offset s from the
  // string's centre (s in −W/2…+W/2) then lands at
  //   angle    a = (s / W) × theta
  //   x        = frame centre + R × sin(a)
  //   y drop   = R × (1 − cos(a))     (from the arc's crown)
  //   rotation = a                    (tangent to the arc)
  // The signed R is what makes one formula serve both ways: for
  // a positive bend R is positive and the ends drop below the
  // crown (a rainbow); for a negative bend R is negative, the
  // "drop" comes out negative and the ends RISE (a smile), while
  // sin(a) keeps the ends on their own sides. Each cluster is
  // rotated by its own angle, so the letters lean along the arc.
  //
  // Two honest differences from the straight renderer: an arc
  // cannot wrap, so a title wider than the frame SHRINKS to fit
  // one line instead of wrapping to two; and the letter spacing
  // is placed by hand between clusters (there is no single
  // TextPainter to hold the property).
  Future<String> _renderBent({
    required TitleSettings settings,
    required int exportWidth,
    String? outputPath,
  }) async {
    // The words as drawn (capitals applied — the model owns the
    // transform, as in render), split into grapheme clusters:
    // the arc is laid out cluster by cluster, so an emoji or an
    // accented letter is never split in half.
    final clusters = settings.displayText.characters.toList();

    // The font size, exactly as render() computes it (the fit
    // step below may shrink it for an over-wide title).
    var fontSize = exportWidth * settings.size.widthFraction;

    // The letter spacing at THIS render's width (the same
    // scaling as render), placed by hand between clusters.
    var spacing = settings.letterSpacing *
        exportWidth /
        TitleSettings.letterSpacingReferenceWidth;

    // Builds every cluster's painters at [size]: the main letters
    // painter, plus the shadow copy (Shadow style) or the fill +
    // stroke pair (Outline style) when the style asks — the same
    // painter set render() builds for the whole string, one
    // cluster at a time. The style carries NO letterSpacing
    // property: the gaps live between the clusters, not in them.
    List<_BentGlyph> buildGlyphs(double size) {
      // The letters' style at this size: bold, the chosen colour.
      final base = TextStyle(
        fontSize: size,
        fontWeight: FontWeight.bold,
        color: Color(settings.effectiveArgb),
      );
      // One cluster's painter in [style], laid out at its
      // natural width (no maxWidth — a cluster never wraps).
      TextPainter painterFor(String cluster, TextStyle style) {
        return TextPainter(
          text: TextSpan(text: cluster, style: style),
          textDirection: TextDirection.ltr,
        )..layout();
      }

      return [
        for (final cluster in clusters)
          _BentGlyph(
            main: painterFor(cluster, base),
            // The shadow copy: the same letters in dark glass.
            shadow: settings.style == TitleStyle.shadow
                ? painterFor(
                    cluster,
                    base.copyWith(color: const Color(0x99000000)),
                  )
                : null,
            // The outline fill: the letters in dark glass.
            outlineFill: settings.style == TitleStyle.outline
                ? painterFor(
                    cluster,
                    base.copyWith(color: const Color(0x80000000)),
                  )
                : null,
            // The outline stroke: a Paint in the chosen colour,
            // at the same 7%-of-font-size width render() uses.
            outlineStroke: settings.style == TitleStyle.outline
                ? painterFor(
                    cluster,
                    base.copyWith(
                      foreground: Paint()
                        ..style = PaintingStyle.stroke
                        ..strokeWidth = size * 0.07
                        ..strokeJoin = StrokeJoin.round
                        ..color = Color(settings.effectiveArgb),
                    ),
                  )
                : null,
          ),
      ];
    }

    // The line height a set of glyphs shares: the tallest main
    // painter. (Single clusters of one font share their metrics;
    // the max keeps a tall cluster — an emoji — centred right.)
    double lineHeightOf(List<_BentGlyph> glyphs) =>
        glyphs.fold(0.0, (m, g) => math.max(m, g.main.height));

    // The line's total advance: every cluster's width plus the
    // hand-placed spacing between neighbours.
    double totalWidthOf(List<_BentGlyph> glyphs) =>
        glyphs.fold(0.0, (sum, g) => sum + g.width) +
        (glyphs.length > 1 ? spacing * (glyphs.length - 1) : 0.0);

    // The first build, at the promised size.
    var glyphs = buildGlyphs(fontSize);
    var lineHeight = lineHeightOf(glyphs);
    var totalWidth = totalWidthOf(glyphs);

    // FIT: a title wider than the frame cannot wrap on an arc,
    // so it shrinks to fit one line (the fit every bent-text
    // tool applies) — painters rebuilt once at the smaller size.
    if (totalWidth > exportWidth && totalWidth > 0) {
      // How much smaller the whole line must be.
      final scale = exportWidth / totalWidth;
      for (final glyph in glyphs) {
        glyph.dispose();
      }
      fontSize *= scale;
      spacing *= scale;
      glyphs = buildGlyphs(fontSize);
      lineHeight = lineHeightOf(glyphs);
      totalWidth = totalWidthOf(glyphs);
    }

    // The style measurements, scaled from the (possibly shrunk)
    // font size by the same ratios render() uses.
    final barPadX = fontSize * 0.35;
    final barPadY = fontSize * 0.18;
    final shadowOffset = fontSize * 0.03;
    final outlineStroke = fontSize * 0.07;

    // The arc itself (see the maths note above): the total angle
    // and the signed radius the width implies.
    final theta = settings.bend / 100 * (2 * math.pi / 3);
    final radius = totalWidth / theta;

    // Every cluster's place: its centre (x, yDrop, angle), plus
    // the whole line's ink bounds — each cluster's box is its
    // advance width by the line height, rotated by its angle, so
    // its half-extents grow with the lean.
    final centres = <(double, double, double)>[];
    var advance = 0.0;
    var minY = double.infinity;
    var maxY = double.negativeInfinity;
    var minX = double.infinity;
    var maxX = double.negativeInfinity;
    for (final glyph in glyphs) {
      // This cluster's centre as an arc offset from the middle.
      final s = advance + glyph.width / 2 - totalWidth / 2;
      // Its angle on the arc (a zero-width line — all spaces —
      // would divide by zero; its clusters just sit unbent).
      final a = totalWidth <= 0 ? 0.0 : s / totalWidth * theta;
      // Its centre in frame coordinates (see the maths note).
      final x = exportWidth / 2 + radius * math.sin(a);
      final yDrop = radius * (1 - math.cos(a));
      // The rotated box's half-extents.
      final halfW = (glyph.width * math.cos(a).abs() +
              lineHeight * math.sin(a).abs()) /
          2;
      final halfH = (glyph.width * math.sin(a).abs() +
              lineHeight * math.cos(a).abs()) /
          2;
      centres.add((x, yDrop, a));
      // Grow the ink bounds by this cluster's box.
      minY = math.min(minY, yDrop - halfH);
      maxY = math.max(maxY, yDrop + halfH);
      minX = math.min(minX, x - halfW);
      maxX = math.max(maxX, x + halfW);
      // The next cluster starts after this one plus the gap.
      advance += glyph.width + spacing;
    }

    // The canvas: the export width (as always), and a height
    // holding the arc's full rise/fall plus the style's own room
    // and a safety margin on every side, so a rotated corner can
    // never touch the edge and get clipped by the overlay. The
    // margin is a generous 6px, not a hair: a font's INK can
    // spill a pixel or so past its layout box (the test font's
    // box glyph does exactly that), and the margin must absorb
    // the spill as well as the rotation.
    const safety = 6.0;
    final topPad = safety +
        (settings.style == TitleStyle.solidBar ? barPadY : 0) +
        (settings.style == TitleStyle.outline ? outlineStroke / 2 : 0);
    final bottomPad = safety +
        (settings.style == TitleStyle.solidBar ? barPadY : 0) +
        (settings.style == TitleStyle.outline ? outlineStroke / 2 : 0) +
        (settings.style == TitleStyle.shadow ? shadowOffset : 0);
    final width = exportWidth;
    var height = ((maxY - minY) + topPad + bottomPad).ceil();
    if (height < 1) height = 1;

    // Horizontal insurance: shift the whole arc sideways if a
    // rotated corner would cross the safety margin (reachable
    // only by a frame-filling title; ordinary titles sit well
    // inside). If the ink were wider than the frame outright,
    // the second rule wins and the overflow is centred.
    var shiftX = 0.0;
    if (minX < safety) shiftX = safety - minX;
    if (maxX + shiftX > width - safety) shiftX = width - safety - maxX;

    // Record the drawing.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    if (settings.style == TitleStyle.solidBar) {
      // The bar: one rounded rect behind the whole arc, padded
      // by the same amounts as the straight bar (its rect spans
      // the ink plus the padding, top to bottom of the canvas
      // less the safety margins).
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          minX + shiftX - barPadX,
          topPad - barPadY,
          maxX + shiftX + barPadX,
          height - bottomPad + barPadY,
        ),
        Radius.circular(barPadY),
      );
      canvas.drawRRect(barRect, Paint()..color = const Color(0xA6000000));
    }

    // Paints one cluster's [painter] at the arc point (cx, cy),
    // rotated by [angle] so the letters lean along the arc, the
    // painter centred on the point within the shared line height.
    void paintGlyph(TextPainter painter, double cx, double cy, double angle) {
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(angle);
      painter.paint(
        canvas,
        Offset(
          -painter.width / 2,
          -lineHeight / 2 + (lineHeight - painter.height) / 2,
        ),
      );
      canvas.restore();
    }

    // First pass: the shadow copies (Shadow style only), each
    // shifted down-right by the shadow offset, like the straight
    // renderer's whole-string shadow.
    if (settings.style == TitleStyle.shadow) {
      for (var i = 0; i < glyphs.length; i++) {
        // This cluster's arc point, in canvas coordinates.
        final (x, yDrop, a) = centres[i];
        paintGlyph(
          glyphs[i].shadow!,
          x + shiftX + shadowOffset,
          topPad + (yDrop - minY) + shadowOffset,
          a,
        );
      }
    }
    // Second pass: the letters themselves — fill then stroke
    // for Outline, the plain painter for every other style.
    for (var i = 0; i < glyphs.length; i++) {
      // This cluster's arc point, in canvas coordinates.
      final (x, yDrop, a) = centres[i];
      final cx = x + shiftX;
      final cy = topPad + (yDrop - minY);
      final glyph = glyphs[i];
      if (glyph.outlineFill != null && glyph.outlineStroke != null) {
        paintGlyph(glyph.outlineFill!, cx, cy, a);
        paintGlyph(glyph.outlineStroke!, cx, cy, a);
      } else {
        paintGlyph(glyph.main, cx, cy, a);
      }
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
    for (final glyph in glyphs) {
      glyph.dispose();
    }
    return path;
  }

  // Draws ONE emoji (any text glyph, really — the renderer draws
  // whatever string it is given) into a PNG of the glyph's own
  // size, for the sticker overlay. The glyph's font size is TWICE
  // the title fraction of the export width: at the same size
  // choice a sticker must read as a sticker, not as a letter.
  // Returns the path written. The caller only calls this when a
  // sticker is chosen (StickerSettings.hasSticker).
  //
  // [scale] multiplies the glyph's size (a motion track's sampled
  // moments — see render); the default 1 draws exactly the PNG
  // this method has always drawn.
  Future<String> renderSticker({
    required String emoji,
    required TitleSize size,
    required int exportWidth,
    String? outputPath,
    double scale = 1.0,
  }) async {
    // The glyph's font size (see the note above), scaled.
    final fontSize = exportWidth * size.widthFraction * 2 * scale;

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

  // Draws one of the user's OWN photos (a My Stickers photo —
  // StickerSettings.imagePath) into the sticker PNG: the photo
  // itself, resized. The sticker's WIDTH is the emoji sticker's
  // own measure — twice the title fraction of the export width,
  // the width renderSticker's glyph lands at — and the height
  // follows the photo's own aspect, so a wide photo stays wide
  // and a tall one stays tall: the photo is never stretched or
  // cropped into a square it is not. Returns the path written.
  // The caller only calls this when the photo file is there (a
  // missing photo is the export's named gap, never a render
  // attempted on a file that is not there).
  //
  // [scale] multiplies the size (a motion track's sampled
  // moments — see renderSticker); the default 1 draws at exactly
  // the size choice's measure.
  Future<String> renderImageSticker({
    required String imagePath,
    required TitleSize size,
    required int exportWidth,
    String? outputPath,
    double scale = 1.0,
  }) async {
    // Decode the photo file (whatever format the phone saved it
    // in — the codec reads them all) to learn its true size and
    // to have its pixels to draw.
    final bytes = await File(imagePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    // The decoded photo (its size is the source rectangle).
    final source = frame.image;

    // The sticker's width: the emoji sticker's measure (see the
    // note above), scaled — at least one pixel, as everywhere.
    var width = (exportWidth * size.widthFraction * 2 * scale).round();
    if (width < 1) width = 1;
    // The height the photo's own aspect gives that width (at
    // least one pixel too).
    var height = (width * source.height / source.width).round();
    if (height < 1) height = 1;

    // Record the drawing: the whole photo scaled into the
    // sticker's rectangle, nothing else on the canvas.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    canvas.drawImageRect(
      source,
      Rect.fromLTWH(
        0,
        0,
        source.width.toDouble(),
        source.height.toDouble(),
      ),
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      // High-quality scaling: a photo shrunk to sticker size
      // should stay smooth, not blocky.
      Paint()..filterQuality = ui.FilterQuality.high,
    );
    final picture = recorder.endRecording();

    // Rasterise and write the PNG, then release the photo.
    final path = await _encodeAndWrite(
      picture,
      width,
      height,
      outputPath,
      'editor_sticker.png',
    );
    source.dispose();
    codec.dispose();
    return path;
  }

  // Draws one graphic badge (StickerBadge) into a PNG: a rounded
  // pill filled with the badge's colour, its words in bold white
  // centred inside. The pill's text is drawn at the title's font
  // size for the size choice, so a badge and a title at the same
  // size choice read at the same scale. Returns the path written.
  //
  // [scale] multiplies the pill's size (a motion track's sampled
  // moments — see render); the default 1 draws exactly the PNG
  // this method has always drawn.
  Future<String> renderBadge({
    required StickerBadge badge,
    required TitleSize size,
    required int exportWidth,
    String? outputPath,
    double scale = 1.0,
  }) async {
    // The words' font size: the title fraction of the export
    // width, scaled.
    final fontSize = exportWidth * size.widthFraction * scale;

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

// The Clipper heading's accent yellow (wave 67): the exact
// #FFD21F the GTA6 Clipper skill's hook titles use for their
// border and their shouted words.
const int clipperAccentArgb = 0xFFFFD21F;

// The Clipper heading's box colour (wave 67): the skill's
// #111111 at its 238/255 alpha — a solid near-black, not the
// Bar style's glass.
const int clipperBoxArgb = 0xEE111111;

// The Clipper heading as drawn from the words as typed: ALL
// uppercased, always — the style's own case rule, independent
// of the title's ALL CAPS choice (which the style ignores).
String clipperHeadingText(String typed) => typed.toUpperCase();

// True when a word AS TYPED earns the Clipper heading's accent
// yellow: the word carries at least two letters and every one
// of them is a capital — the drama-word rule from the skill's
// hook titles, minus the skill's own name blacklist (GTA, NPC
// and friends are that show's content, not this style's rule:
// here ANY word the user shouts in capitals earns the yellow).
// Digits and punctuation do not count as letters and do not
// break a word's capitals ("LAP!" and "EPIC2" both qualify on
// their letters).
bool clipperWordIsAccent(String typedWord) {
  // The word's letters alone (A–Z, either case).
  final letters = typedWord.replaceAll(RegExp(r'[^A-Za-z]'), '');
  // Two or more letters, and not one of them lowercase.
  return letters.length >= 2 && letters == letters.toUpperCase();
}

// One grapheme cluster's painters for the bent title renderer
// (TitlePngRenderer._renderBent): the cluster's letters drawn on
// their own, so the renderer can place and rotate each cluster
// along the arc. Which painters exist follows the title's style,
// exactly as in the straight renderer.
class _BentGlyph {
  // The cluster's letters in the title's colour.
  final TextPainter main;

  // Shadow style only: the cluster's letters in dark glass,
  // painted first and shifted down-right.
  final TextPainter? shadow;

  // Outline style only: the cluster's letters as a dark fill…
  final TextPainter? outlineFill;

  // …and as a coloured stroke over that fill.
  final TextPainter? outlineStroke;

  _BentGlyph({
    required this.main,
    this.shadow,
    this.outlineFill,
    this.outlineStroke,
  });

  // This cluster's advance: its laid-out letters' width.
  double get width => main.width;

  // Releases every painter this cluster holds.
  void dispose() {
    main.dispose();
    shadow?.dispose();
    outlineFill?.dispose();
    outlineStroke?.dispose();
  }
}
