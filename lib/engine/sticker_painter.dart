// sticker_painter.dart — draws the animated stickers
// (wave 78): the user's own words in five animated text
// styles, and the eight built-in drawn graphics, all from
// shapes and letters on a canvas — no picture files, no
// downloads, nothing bundled from anyone else.
//
// The painter is deliberately dumb about TIME and FILES:
// it draws ONE moment of a sticker's loop onto any canvas
// it is handed, at any size. Two callers share it, so the
// preview the user trusts is the export they get:
//   * the library sheet's live stage (a CustomPainter fed
//     by an animation clock), and
//   * the render service (engine/animated_sticker_service
//     .dart), which records the loop frame by frame and
//     encodes the frames into the placement's animated PNG.
//
// The loops are built like GIF stickers behave: the words
// or shape ARRIVE (each style its own way), live a little
// (a breath, a rock, a beat), then fade — and the loop
// repeats for as long as the placement lasts. Every motion
// is eased (see the curves at the bottom): nothing moves
// at a constant robot rate.
//
// Text is drawn the app's title way: Anton, capitals, the
// colourway's main colour ringed by a dark outline (the
// Clipper caption technique — a stroked copy under the
// fill), so the words read over any footage.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../models/placed_sticker.dart';

// The frame rate every sticker loop is drawn and encoded
// at: high enough that the easings read as motion, low
// enough that a loop's frames stay a handful of small PNGs.
const int stickerFps = 15;

// Draws animated stickers, one loop moment at a time. All
// members are static: the painter holds no state, so the
// sheet's clock and the render service can share it freely.
class StickerPainter {
  // How long one loop of [spec] runs. Text styles take a
  // little longer (words need reading time); the heart is
  // the quickest (a beat wants a beat's pace).
  static Duration loopDuration(AnimatedStickerSpec spec) {
    // The loop's length in milliseconds, by kind and style.
    final ms = switch (spec.kind) {
      AnimatedStickerKind.text => switch (spec.style) {
          TextStickerStyle.pop => 1800,
          TextStickerStyle.slideUp => 2000,
          TextStickerStyle.wiggle => 1600,
          TextStickerStyle.typewriter => 2600,
          TextStickerStyle.stamp => 1800,
        },
      AnimatedStickerKind.graphic => switch (spec.graphic) {
          GraphicStickerKind.arrow => 1600,
          GraphicStickerKind.circle => 2000,
          GraphicStickerKind.starburst => 2400,
          GraphicStickerKind.heart => 1200,
          GraphicStickerKind.bell => 1600,
          _ => 1800, // the three word badges
        },
    };
    return Duration(milliseconds: ms);
  }

  // How many frames one loop of [spec] holds at
  // [stickerFps] (the render service's frame count).
  static int loopFrames(AnimatedStickerSpec spec) =>
      (loopDuration(spec).inMilliseconds * stickerFps / 1000).round();

  // The words as drawn: trimmed and in capitals — the
  // display rule the sheet states where the words are
  // typed (Anton is a capitals-first display face, and the
  // app's titles all speak in it).
  static String displayText(AnimatedStickerSpec spec) =>
      spec.text.trim().toUpperCase();

  // The canvas [spec] needs at render width [width]: a
  // text sticker is as tall as its laid-out words plus the
  // room its style's motion needs (the stamp lands from
  // twice its size, so its canvas carries the most air);
  // a graphic's height follows its own shape's aspect.
  static Size measure(AnimatedStickerSpec spec, double width) {
    if (spec.kind == AnimatedStickerKind.graphic) {
      // The shape's height as a share of the width.
      final aspect = switch (spec.graphic) {
        GraphicStickerKind.arrow => 0.78,
        GraphicStickerKind.circle => 1.0,
        GraphicStickerKind.starburst => 1.0,
        GraphicStickerKind.heart => 0.92,
        GraphicStickerKind.bell => 1.02,
        _ => 0.95, // the three word badges (a round star)
      };
      return Size(width, width * aspect);
    }
    // The words laid out at this width (the same layout
    // paint() draws — one source for both, so the measured
    // canvas is always the painted one).
    final layout = _layoutText(spec, width);
    // The air above and below the words, in font-size
    // units, by style (see the header note).
    final padFactor = switch (spec.style) {
      TextStickerStyle.pop => 0.55,
      TextStickerStyle.slideUp => 0.85,
      TextStickerStyle.wiggle => 0.60,
      TextStickerStyle.typewriter => 0.50,
      TextStickerStyle.stamp => 1.20,
    };
    // The canvas: the full width, the words plus their air.
    final height = layout.painter.height + layout.fontSize * padFactor * 2;
    // Release the layout's painter (measure paints nothing).
    layout.painter.dispose();
    return Size(width, height < 1 ? 1 : height);
  }

  // Draws [spec] at loop progress [t] (0 = the loop's
  // first moment, 1 = its last) onto [canvas], inside the
  // canvas [size] measure() promised for this width.
  static void paint(
    ui.Canvas canvas,
    AnimatedStickerSpec spec,
    Size size,
    double t,
  ) {
    // Pin the progress into the loop (a clock a hair past
    // the end still draws the last moment, never a crash).
    final progress = t.clamp(0.0, 1.0).toDouble();
    if (spec.kind == AnimatedStickerKind.graphic) {
      _paintGraphic(canvas, spec, size, progress);
    } else {
      _paintText(canvas, spec, size, progress);
    }
  }

  // ---- text stickers ------------------------------------

  // Lays the words out for a render [width]: Anton at a
  // sixth of the width, centred, wrapped inside the
  // style's share of the width (the stamp keeps its words
  // narrower — its ring must fit around them).
  static ({TextPainter painter, double fontSize, double maxWidth})
      _layoutText(
    AnimatedStickerSpec spec,
    double width,
  ) {
    // The font size: a sixth of the render width (at the
    // canonical 480-wide render, an 82px display letter).
    final fontSize = width * 0.17;
    // The widest the words may run, as a share of the
    // canvas (see the note above).
    final maxFactor = spec.style == TextStickerStyle.stamp ? 0.76 : 0.94;
    // The words' painter: Anton, the colourway's main
    // colour. (The outline copy is built at paint time —
    // its stroke is a foreground paint, not a colour.)
    final painter = TextPainter(
      text: TextSpan(
        text: displayText(spec),
        style: TextStyle(
          fontFamily: 'Anton',
          fontSize: fontSize,
          color: Color(spec.colourway.mainArgb),
          height: 1.12,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width * maxFactor);
    // The max width rides along: the ringed-words pass
    // re-lays its outline copy against the SAME width (a
    // TextPainter does not hand its layout width back).
    return (painter: painter, fontSize: fontSize, maxWidth: width * maxFactor);
  }

  // Draws one moment of a TEXT sticker: the style's
  // transform (arrival, life, exit) applied around the
  // canvas centre, then the words — ringed dark, filled
  // with the colourway's main — or, for the stamp, its
  // ringed badge.
  static void _paintText(
    ui.Canvas canvas,
    AnimatedStickerSpec spec,
    Size size,
    double t,
  ) {
    // Nothing typed, nothing drawn (the sheet refuses an
    // empty sticker before it can be placed; the painter
    // stays safe anyway).
    if (displayText(spec).isEmpty) return;
    // The words laid out at this canvas's width.
    final layout = _layoutText(spec, size.width);
    final painter = layout.painter;
    final fontSize = layout.fontSize;

    // The style's moment: its opacity, scale, turn and
    // rise at [t] (each style's own maths, below).
    final m = _textMoment(spec.style, t, displayText(spec).length);

    // The words' resting place: centred on the canvas.
    final textX = (size.width - painter.width) / 2;
    final textY = (size.height - painter.height) / 2;

    canvas.save();
    // The transform turns around the canvas centre (the
    // words' own centre, since they rest centred).
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(m.scale);
    canvas.rotate(m.rotation);
    canvas.translate(-size.width / 2, -size.height / 2);
    // The rise (Slide up): the whole drawing starts lower
    // and travels up into place.
    canvas.translate(0, m.rise * painter.height);

    // The drawing itself, at the moment's opacity: the
    // layer paint carries the alpha so the outline, the
    // fill and the stamp's ring all fade together. The
    // layer's bounds are the canvas TREBLED around its
    // centre: a saveLayer clips to its bounds, and the
    // stamp arrives at 2.4× its size — a canvas-sized
    // layer would slice its first frames off at the
    // edges. (What spills past the canvas itself is cut
    // by the picture's own edge when it rasterises, as
    // any drawing's would be.)
    canvas.saveLayer(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height / 2),
        width: size.width * 3,
        height: size.height * 3,
      ),
      Paint()..color = Color.fromRGBO(0, 0, 0, m.opacity),
    );
    if (spec.style == TextStickerStyle.stamp) {
      _paintStampWords(canvas, spec, painter, textX, textY, fontSize);
    } else if (spec.style == TextStickerStyle.typewriter) {
      _paintTypewriterWords(
        canvas,
        spec,
        painter,
        textX,
        textY,
        fontSize,
        m.visibleChars,
        m.cursorOn,
      );
    } else {
      _paintRingedWords(
        canvas,
        painter,
        textX,
        textY,
        fontSize,
        layout.maxWidth,
      );
    }
    canvas.restore();
    canvas.restore();
    painter.dispose();
  }

  // The words the plain way: a dark stroked copy under the
  // filled letters (the Clipper caption technique), so
  // they read over any footage.
  static void _paintRingedWords(
    ui.Canvas canvas,
    TextPainter fill,
    double x,
    double y,
    double fontSize,
    // The width the fill was laid out against: the outline
    // copy must wrap (or not) exactly as the fill did, or
    // the two would disagree on long words.
    double maxWidth,
  ) {
    // The outline painter: the same words as a dark stroke
    // (its text is the fill painter's own span).
    final outline = TextPainter(
      text: TextSpan(
        text: (fill.text as TextSpan).text,
        style: TextStyle(
          fontFamily: 'Anton',
          fontSize: fontSize,
          height: 1.12,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = fontSize * 0.11
            ..strokeJoin = StrokeJoin.round
            ..color = const Color(0xFF111111),
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    // The ring first, the letters over it.
    outline.paint(canvas, Offset(x, y));
    fill.paint(canvas, Offset(x, y));
    outline.dispose();
  }

  // The stamp's drawing: the words inside a double ring —
  // a thick outer line and a hairline inside it — in the
  // colourway's main, over a whisper of dark so the ring
  // reads on bright footage. The ring hugs the words with
  // a stamp's padding.
  static void _paintStampWords(
    ui.Canvas canvas,
    AnimatedStickerSpec spec,
    TextPainter painter,
    double x,
    double y,
    double fontSize,
  ) {
    // The ring's box: the words plus a stamp's padding
    // (wider at the sides than above/below, like a real
    // rubber stamp's plate).
    final padX = fontSize * 0.38;
    final padY = fontSize * 0.20;
    final rect = Rect.fromLTWH(
      x - padX,
      y - padY,
      painter.width + padX * 2,
      painter.height + padY * 2,
    );
    // The corner rounding: a stamp plate is nearly square.
    final radius = Radius.circular(fontSize * 0.12);
    // The main colour, both rings and the words.
    final ink = Paint()..color = Color(spec.colourway.mainArgb);
    // The soft dark backing: the whole plate at a whisper
    // of black, so the stamp separates from a bright scene.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, radius),
      Paint()..color = const Color(0x2E000000),
    );
    // The outer ring: a thick stroke just inside the box.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(fontSize * 0.035),
        radius,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = fontSize * 0.07
        ..color = ink.color,
    );
    // The inner hairline.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(fontSize * 0.13),
        radius,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = fontSize * 0.025
        ..color = ink.color,
    );
    // The words themselves (the fill painter already wears
    // the colourway's main).
    painter.paint(canvas, Offset(x, y));
  }

  // The typewriter's drawing: only the first
  // [visibleChars] letters stand, drawn from the words'
  // left edge so the line grows the way typing grows; a
  // block cursor blinks after them while [cursorOn].
  static void _paintTypewriterWords(
    ui.Canvas canvas,
    AnimatedStickerSpec spec,
    TextPainter full,
    double x,
    double y,
    double fontSize,
    int visibleChars,
    bool cursorOn,
  ) {
    // The words as they will stand when fully typed.
    final words = displayText(spec);
    // How many letters stand now (never more than typed).
    final count = visibleChars.clamp(0, words.length);
    if (count == 0 && !cursorOn) return;
    // The standing prefix, laid out with the full line's
    // own style (its span carries the colour and face).
    final prefix = TextPainter(
      text: TextSpan(
        text: words.substring(0, count),
        style: (full.text as TextSpan).style,
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // The prefix's ringed drawing, at the full line's left
    // edge (the line is centred, so its left edge is [x]).
    // The prefix itself was laid out unbounded (a growing
    // line never wraps), so its outline is too.
    if (count > 0) {
      _paintRingedWords(canvas, prefix, x, y, fontSize, double.infinity);
    }
    // The cursor: a block just past the last typed letter,
    // in the colourway's main, standing only on its blink.
    if (cursorOn) {
      // The cursor's box: a third of a letter wide, the
      // letters' height, a small gap after the prefix.
      final cursorWidth = fontSize * 0.32;
      final cursorX = x + prefix.width + fontSize * 0.08;
      canvas.drawRect(
        Rect.fromLTWH(cursorX, y, cursorWidth, prefix.height),
        Paint()..color = Color(spec.colourway.mainArgb),
      );
    }
    prefix.dispose();
  }

  // One text style's moment at loop progress [t]: the
  // opacity, scale, rotation (radians), rise (in units of
  // the words' own height) and — for the typewriter — how
  // many of [charCount] letters stand and whether its
  // cursor shows. Every arrival is eased; every exit is a
  // plain fade in the loop's last stretch, so the loop can
  // repeat forever without a jump cut at the seam.
  static ({
    double opacity,
    double scale,
    double rotation,
    double rise,
    int visibleChars,
    bool cursorOn,
  }) _textMoment(
    TextStickerStyle style,
    double t,
    int charCount,
  ) {
    // The shared exit: the last 12% of the loop fades out.
    final exit = t > 0.88 ? 1 - (t - 0.88) / 0.12 : 1.0;
    switch (style) {
      case TextStickerStyle.pop:
        // Arrival: a spring pop over the first 28% (the
        // easeOutBack overshoot IS the bounce).
        final arrive = _easeOutBack(_phase(t, 0, 0.28));
        // Life: a slow breath, ±3%, across the held stretch.
        final breath = t > 0.28 && t < 0.88
            ? 1 + 0.03 * math.sin((t - 0.28) / 0.60 * 2 * math.pi)
            : 1.0;
        return (
          opacity: (t / 0.06).clamp(0.0, 1.0) * exit,
          scale: arrive * breath * (1 - 0.12 * (1 - exit)),
          rotation: 0.0,
          rise: 0.0,
          visibleChars: charCount,
          cursorOn: false,
        );
      case TextStickerStyle.slideUp:
        // Arrival: rise one word-height while fading in,
        // over the first 30%, on an ease-out (fast start,
        // gentle landing).
        final arrive = _easeOutCubic(_phase(t, 0, 0.30));
        return (
          opacity: _easeInCubic(_phase(t, 0, 0.30)) * exit,
          scale: 1.0,
          rotation: 0.0,
          rise: (1 - arrive) * 0.9,
          visibleChars: charCount,
          cursorOn: false,
        );
      case TextStickerStyle.wiggle:
        // Arrival: a small spring over the first 20%.
        final arrive = _easeOutBack(_phase(t, 0, 0.20));
        // Life: the rock — two full side-to-side swings per
        // loop, ±5 degrees, plus a whisper of breathing.
        final rock = math.sin(t * 2 * math.pi * 2) * 0.085;
        return (
          opacity: (t / 0.05).clamp(0.0, 1.0) * exit,
          scale: arrive * (1 + 0.02 * math.sin(t * 2 * math.pi * 2)),
          rotation: rock,
          rise: 0.0,
          visibleChars: charCount,
          cursorOn: false,
        );
      case TextStickerStyle.typewriter:
        // The typing: letters land evenly across the first
        // 55% (a steady typist — the letters' ARRIVAL is
        // the motion; easing them would bunch the words).
        final typed = (charCount * _phase(t, 0, 0.55)).floor();
        // The cursor blinks twice a second while typing
        // and through the hold, gone in the fade.
        final cursorOn = t < 0.88 && (t * 13).floor() % 2 == 0;
        return (
          opacity: (t / 0.04).clamp(0.0, 1.0) * exit,
          scale: 1.0,
          rotation: 0.0,
          rise: 0.0,
          visibleChars: typed,
          cursorOn: cursorOn,
        );
      case TextStickerStyle.stamp:
        // Arrival: the slam — from 2.4× down to size over
        // the first 20%, accelerating in (a stamp falls
        // faster as it lands), the tilt settling from a
        // loose -16° to its resting -6°.
        final slam = _easeInCubic(_phase(t, 0, 0.20));
        // The landing's rebound: a 4% bump that rings out
        // over the next eighth of the loop.
        final rebound = t > 0.20 && t < 0.34
            ? 1 + 0.04 * math.sin((t - 0.20) / 0.14 * math.pi)
            : 1.0;
        return (
          opacity: (t / 0.04).clamp(0.0, 1.0) * exit,
          scale: (2.4 - 1.4 * slam) * rebound,
          rotation: -0.28 + 0.175 * slam,
          rise: 0.0,
          visibleChars: charCount,
          cursorOn: false,
        );
    }
  }

  // ---- graphic stickers ---------------------------------

  // Draws one moment of a GRAPHIC sticker: the shape's own
  // small performance (draw-on, pulse, beat, swing) inside
  // the canvas, under the shared fade envelope.
  static void _paintGraphic(
    ui.Canvas canvas,
    AnimatedStickerSpec spec,
    Size size,
    double t,
  ) {
    // The shared envelope: in over the first 8%, out over
    // the last 10% — the loop's seam stays invisible.
    final envelope = (t / 0.08).clamp(0.0, 1.0) *
        (t > 0.90 ? 1 - (t - 0.90) / 0.10 : 1.0);
    // The drawing rect: the canvas with a shape's margin.
    final rect = Offset.zero & size;
    final inner = rect.deflate(size.width * 0.06);
    // The colours this drawing is made of.
    final main = Color(spec.colourway.mainArgb);
    final accent = Color(spec.colourway.accentArgb);

    canvas.saveLayer(
      // Trebled bounds, like the text path's layer: a
      // saveLayer clips to its bounds, and the starburst's
      // pop arrives overshot past its resting size.
      Rect.fromCenter(
        center: rect.center,
        width: size.width * 3,
        height: size.height * 3,
      ),
      Paint()..color = Color.fromRGBO(0, 0, 0, envelope),
    );
    switch (spec.graphic) {
      case GraphicStickerKind.arrow:
        _paintArrow(canvas, inner, main, accent, t);
      case GraphicStickerKind.circle:
        _paintCircle(canvas, inner, main, t);
      case GraphicStickerKind.starburst:
        _paintStarburst(canvas, inner, main, accent, t, null);
      case GraphicStickerKind.heart:
        _paintHeart(canvas, inner, main, t);
      case GraphicStickerKind.bell:
        _paintBell(canvas, inner, main, accent, t);
      case GraphicStickerKind.newBadge ||
            GraphicStickerKind.wowBadge ||
            GraphicStickerKind.lookBadge:
        // A badge is a starburst wearing its word.
        _paintStarburst(
          canvas,
          inner,
          main,
          accent,
          t,
          spec.graphic.badgeText,
        );
    }
    canvas.restore();
  }

  // The arrow: a curved shaft that DRAWS ITSELF over the
  // loop's first third (its path is revealed by length),
  // then keeps nudging along its own direction — "look
  // here", said twice a loop. A wider, fainter copy under
  // it gives the line its glow.
  static void _paintArrow(
    ui.Canvas canvas,
    Rect r,
    Color main,
    Color accent,
    double t,
  ) {
    // The shaft's curve: from low-left, bowing up, to the
    // head's point at upper-right.
    final start = Offset(r.left + r.width * 0.10, r.top + r.height * 0.82);
    final control = Offset(r.left + r.width * 0.38, r.top + r.height * 0.02);
    final end = Offset(r.left + r.width * 0.82, r.top + r.height * 0.30);
    final shaft = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
    // The head: two short lines back from the point, along
    // the curve's arriving direction (roughly up-right).
    final headA = Offset(end.dx - r.width * 0.20, end.dy + r.height * 0.03);
    final headB = Offset(end.dx - r.width * 0.03, end.dy + r.height * 0.26);
    final head = Path()
      ..moveTo(headA.dx, headA.dy)
      ..lineTo(end.dx, end.dy)
      ..lineTo(headB.dx, headB.dy);
    // How much of the drawing stands: the draw-on, eased,
    // over the first 35% — then the whole thing.
    final drawn = _easeInOutCubic(_phase(t, 0, 0.35));
    // The nudge: after the draw-on, a small push along the
    // arrow's direction, twice per loop, easing in and out
    // (a pointing finger's insistence).
    final nudge = t > 0.35
        ? math.sin(_phase(t, 0.35, 1.0) * 2 * math.pi * 2) * 0.5 + 0.5
        : 0.0;
    final shift = Offset(r.width * 0.03 * nudge, -r.height * 0.03 * nudge);

    canvas.save();
    canvas.translate(shift.dx, shift.dy);
    // Draws [path] revealed to [fraction] of its length.
    void drawRevealed(Path path, double fraction, Paint paint) {
      // The path's tape measure: extractPath walks it.
      for (final metric in path.computeMetrics()) {
        canvas.drawPath(
          metric.extractPath(0, metric.length * fraction),
          paint,
        );
      }
    }

    // The glow copy: wider, faint, the accent colour.
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r.width * 0.13
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = accent.withValues(alpha: 0.35);
    drawRevealed(shaft, drawn, glow);
    if (drawn > 0.92) drawRevealed(head, (drawn - 0.92) / 0.08, glow);
    // The arrow itself: the main colour, a confident line.
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r.width * 0.085
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = main;
    drawRevealed(shaft, drawn, line);
    if (drawn > 0.92) drawRevealed(head, (drawn - 0.92) / 0.08, line);
    canvas.restore();
  }

  // The circling highlight: an ellipse that draws itself
  // around the spot over the first 40%, then breathes —
  // its line thickening and a faint twin swelling outside
  // it — so the eye keeps returning to the circled place.
  static void _paintCircle(ui.Canvas canvas, Rect r, Color main, double t) {
    // The ellipse the highlight draws: nearly the whole
    // rect, a touch wider than tall (a hand circle's lie).
    final ellipse = Rect.fromLTWH(
      r.left + r.width * 0.04,
      r.top + r.height * 0.16,
      r.width * 0.92,
      r.height * 0.68,
    );
    // The draw-on: the arc sweeps from the top around,
    // eased, over the first 40%.
    final sweep = _easeInOutCubic(_phase(t, 0, 0.40)) * 2 * math.pi;
    // The breath after: the line's weight pulses ±18%.
    final breath = t > 0.40
        ? 1 + 0.18 * math.sin(_phase(t, 0.40, 1.0) * 2 * math.pi * 2)
        : 1.0;
    // The faint twin, swelling outside on the same breath.
    if (t > 0.40) {
      canvas.drawOval(
        ellipse.inflate(r.width * 0.035 * breath),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r.width * 0.02
          ..color = main.withValues(alpha: 0.40),
      );
    }
    // The circle itself, drawn as an arc from the top.
    canvas.drawArc(
      ellipse,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r.width * 0.055 * breath
        ..strokeCap = StrokeCap.round
        ..color = main,
    );
  }

  // The starburst: a twelve-point star that turns slowly
  // and pulses; with [word] (the badges) the word stands
  // at its centre in the accent colour, riding the same
  // pulse but never the turn (words must stay readable).
  static void _paintStarburst(
    ui.Canvas canvas,
    Rect r,
    Color main,
    Color accent,
    double t,
    String? word,
  ) {
    // The star's centre and reach.
    final centre = r.center;
    final outer = r.width * 0.47;
    final innerR = outer * 0.74;
    // The performance: a pop arrival (the badges' shared
    // spring), a slow quarter-turn across the loop, and a
    // gentle pulse.
    final arrive = _easeOutBack(_phase(t, 0, 0.25));
    final turn = t * math.pi / 2;
    final pulse = 1 + 0.05 * math.sin(t * 2 * math.pi * 2);
    // The star's points, alternating outer and inner
    // radius around the centre.
    final star = Path();
    for (var i = 0; i < 24; i++) {
      // This point's angle and radius.
      final angle = turn + i * math.pi / 12 - math.pi / 2;
      final radius = i.isEven ? outer : innerR;
      final point = Offset(
        centre.dx + radius * math.cos(angle),
        centre.dy + radius * math.sin(angle),
      );
      if (i == 0) {
        star.moveTo(point.dx, point.dy);
      } else {
        star.lineTo(point.dx, point.dy);
      }
    }
    star.close();
    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.scale(arrive * pulse);
    canvas.translate(-centre.dx, -centre.dy);
    // A dark whisper of an outline first, so the star
    // separates from a bright scene (the ringed-words
    // rule, for shapes).
    canvas.drawPath(
      star,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r.width * 0.02
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0x59111111),
    );
    // The star itself.
    canvas.drawPath(star, Paint()..color = main);
    canvas.restore();
    // The badge's word, unturned, at the centre: Anton,
    // fitted inside the star's waist.
    if (word != null && word.isNotEmpty) {
      // The word's painter, sized to sit inside the inner
      // radius with room to spare.
      final painter = TextPainter(
        text: TextSpan(
          text: word,
          style: TextStyle(
            fontFamily: 'Anton',
            fontSize: r.width * 0.20,
            color: accent,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: innerR * 1.7);
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      canvas.scale(arrive * pulse);
      canvas.translate(-centre.dx, -centre.dy);
      painter.paint(
        canvas,
        Offset(
          centre.dx - painter.width / 2,
          centre.dy - painter.height / 2,
        ),
      );
      canvas.restore();
      painter.dispose();
    }
  }

  // The heart: the classic two-lobed path, beating — two
  // thumps and a rest, twice per loop would be a panic;
  // once per loop is a heartbeat.
  static void _paintHeart(ui.Canvas canvas, Rect r, Color main, double t) {
    // The beat's shape: a thump at the loop's start and a
    // softer one just after, then rest (the lub-dub).
    double thump(double x) => x <= 0 || x >= 1
        ? 0
        : math.sin(x * math.pi) * math.sin(x * math.pi);
    final beat = thump(_phase(t, 0.02, 0.30)) +
        0.7 * thump(_phase(t, 0.34, 0.58));
    final scale = 1 + 0.13 * beat;
    // The heart's path, drawn on the rect: two arcs over a
    // tapered bottom (the universal heart construction).
    final w = r.width;
    final h = r.height;
    final heart = Path()
      ..moveTo(r.left + w * 0.50, r.top + h * 0.92)
      ..cubicTo(
        r.left + w * 0.06,
        r.top + h * 0.58,
        r.left + w * 0.02,
        r.top + h * 0.30,
        r.left + w * 0.16,
        r.top + h * 0.14,
      )
      ..cubicTo(
        r.left + w * 0.30,
        r.top + h * 0.00,
        r.left + w * 0.48,
        r.top + h * 0.06,
        r.left + w * 0.50,
        r.top + h * 0.24,
      )
      ..cubicTo(
        r.left + w * 0.52,
        r.top + h * 0.06,
        r.left + w * 0.70,
        r.top + h * 0.00,
        r.left + w * 0.84,
        r.top + h * 0.14,
      )
      ..cubicTo(
        r.left + w * 0.98,
        r.top + h * 0.30,
        r.left + w * 0.94,
        r.top + h * 0.58,
        r.left + w * 0.50,
        r.top + h * 0.92,
      )
      ..close();
    canvas.save();
    canvas.translate(r.center.dx, r.center.dy);
    canvas.scale(scale);
    canvas.translate(-r.center.dx, -r.center.dy);
    // The dark whisper outline, then the heart.
    canvas.drawPath(
      heart,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.02
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0x59111111),
    );
    canvas.drawPath(heart, Paint()..color = main);
    // The shine: a small soft white ellipse on the left
    // lobe — a sticker's gloss.
    canvas.drawOval(
      Rect.fromLTWH(
        r.left + w * 0.24,
        r.top + h * 0.16,
        w * 0.14,
        h * 0.09,
      ),
      Paint()..color = const Color(0x66FFFFFF),
    );
    canvas.restore();
  }

  // The bell: a swinging bell with ring waves at its
  // sides — the subscribe reminder as a drawn shape. The
  // swing hangs from the bell's top; the waves swell as
  // the swing peaks, twice per loop.
  static void _paintBell(
    ui.Canvas canvas,
    Rect r,
    Color main,
    Color accent,
    double t,
  ) {
    // The swing: two full swings per loop, ±10 degrees,
    // eased by the sine itself (a pendulum IS a sine).
    final swing = math.sin(t * 2 * math.pi * 2) * 0.17;
    // The waves' strength follows the swing's speed: they
    // swell as the bell passes the bottom of its arc.
    final ring = 0.5 + 0.5 * math.cos(t * 2 * math.pi * 2).abs();
    // The bell's body, on the rect: a dome, a flared
    // skirt, and the clapper below.
    final w = r.width;
    final h = r.height;
    final bell = Path()
      ..moveTo(r.left + w * 0.50, r.top + h * 0.08)
      ..cubicTo(
        r.left + w * 0.66,
        r.top + h * 0.08,
        r.left + w * 0.74,
        r.top + h * 0.22,
        r.left + w * 0.74,
        r.top + h * 0.48,
      )
      ..cubicTo(
        r.left + w * 0.74,
        r.top + h * 0.62,
        r.left + w * 0.80,
        r.top + h * 0.70,
        r.left + w * 0.86,
        r.top + h * 0.74,
      )
      ..lineTo(r.left + w * 0.14, r.top + h * 0.74)
      ..cubicTo(
        r.left + w * 0.20,
        r.top + h * 0.70,
        r.left + w * 0.26,
        r.top + h * 0.62,
        r.left + w * 0.26,
        r.top + h * 0.48,
      )
      ..cubicTo(
        r.left + w * 0.26,
        r.top + h * 0.22,
        r.left + w * 0.34,
        r.top + h * 0.08,
        r.left + w * 0.50,
        r.top + h * 0.08,
      )
      ..close();
    // The hanger: the swing's pivot, at the dome's top.
    final pivot = Offset(r.left + w * 0.50, r.top + h * 0.10);
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(swing);
    canvas.translate(-pivot.dx, -pivot.dy);
    // The dark whisper outline, then the bell, then its
    // clapper in the accent colour.
    canvas.drawPath(
      bell,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.02
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0x59111111),
    );
    canvas.drawPath(bell, Paint()..color = main);
    canvas.drawCircle(
      Offset(r.left + w * 0.50, r.top + h * 0.82),
      w * 0.075,
      Paint()..color = accent,
    );
    canvas.restore();
    // The ring waves: an arc either side of the bell,
    // swelling with the swing (drawn unswung — sound does
    // not lean with the bell).
    for (final side in [-1.0, 1.0]) {
      // This side's wave: an arc facing outward.
      final waveRect = Rect.fromCenter(
        center: Offset(
          r.center.dx + side * w * 0.46,
          r.top + h * 0.38,
        ),
        width: w * 0.30,
        height: h * 0.42,
      );
      canvas.drawArc(
        waveRect,
        side < 0 ? math.pi * 0.65 : -math.pi * 0.15,
        math.pi * 0.7,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.035
          ..strokeCap = StrokeCap.round
          ..color = main.withValues(alpha: 0.25 + 0.55 * ring),
      );
    }
  }

  // ---- the easing curves --------------------------------
  //
  // The house rule (the wave's whole point): NOTHING moves
  // at a constant rate. Arrivals land soft or spring;
  // draw-ons breathe at both ends. Each curve maps a
  // phase 0..1 to an eased 0..1 (the back curve overshoots
  // past 1 on purpose — that overshoot IS the bounce).

  // Where [t] sits inside the phase [start]..[end],
  // pinned to 0..1 (before the phase: 0; after it: 1).
  static double _phase(double t, double start, double end) =>
      ((t - start) / (end - start)).clamp(0.0, 1.0).toDouble();

  // Fast start, gentle landing (a rise, a settle).
  static double _easeOutCubic(double x) => 1 - math.pow(1 - x, 3).toDouble();

  // Slow start, fast finish (a fade-in, a falling stamp).
  static double _easeInCubic(double x) => x * x * x;

  // Gentle at both ends (a draw-on, a reveal).
  static double _easeInOutCubic(double x) =>
      x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3).toDouble() / 2;

  // The spring: rushes past the mark, then settles back
  // onto it — the pop's bounce, in one curve (the
  // standard easeOutBack, strength 1.70158).
  static double _easeOutBack(double x) {
    // The curve's two constants (its overshoot strength
    // and the cubic's shape).
    const c1 = 1.70158;
    const c3 = c1 + 1;
    return 1 + c3 * math.pow(x - 1, 3).toDouble() +
        c1 * math.pow(x - 1, 2).toDouble();
  }
}
