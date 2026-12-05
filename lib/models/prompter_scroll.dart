// prompter_scroll.dart — the Teleprompter's scroll engine
// (wave 72): the pure maths of words travelling past a
// reading line, with no widget in sight, so the whole
// behaviour — pace, pause, the end of the script, which
// line stands at the marker — is unit-testable.
//
// THE MODEL. The script is laid out as wrapped lines of a
// fixed height (the record screen wraps the text at its
// band width and text size — see wrapPrompterLines). The
// scroll state is one number: how many pixels the text
// has travelled upward. At speed factor 1.0 the text
// travels [baseLinesPerSecond] lines per second — a
// comfortable speaking pace — and the factor scales it
// linearly, so doubling the factor doubles the travel
// whatever the text size (bigger text travels more PIXELS
// per line at the same LINES per second, which is exactly
// what a reader needs: the words-per-minute pace is the
// invariant, not the pixel rate).
//
// The reading line is the line centred at the scroll
// offset: line round(offset / lineHeight) — the line the
// record screen's marker highlight actually frames as
// the text travels (the wave-72 capture proved floor()
// styled the line ABOVE the framed one). The screen
// emphasises that line; every other line stands dimmer.
// When the offset reaches the last line's place the
// scroll stops (atEnd) — the recording itself runs on
// until the user stops it, so the final line can be
// finished aloud.

import 'package:flutter/painting.dart';

// The scroll state and its advance rule. Mutable by
// design: the record screen holds one model per record
// view and ticks it from its frame clock.
class PrompterScrollModel {
  // Lines travelled per second at speed factor 1.0. A
  // line of prompter text holds roughly six words, so
  // this is a speaking pace near 130 words a minute (see
  // estimatedReadTime, which quotes the same pace).
  static const double baseLinesPerSecond = 0.36;

  // The speaking pace the base rate assumes, in words
  // per minute — quoted by the editor's "about N minutes
  // to read" line, from the same constant family so the
  // estimate and the scroll can never drift apart.
  static const double baseWordsPerMinute = 130.0;

  // How far the text has travelled, in pixels. Never
  // negative, never past the end (advance clamps it).
  double offsetPx = 0;

  // Whether the scroll is running. The record screen
  // starts it when the countdown lands, and a tap on the
  // text band flips it (pause / resume).
  bool playing = false;

  // Whether the scroll has reached the script's last
  // line. Set by advance; cleared by reset.
  bool atEnd = false;

  // The travel rate in pixels per second for a line
  // height and speed factor: lines-per-second (scaled by
  // the factor) times the height of one line.
  static double pixelsPerSecond({
    required double lineHeightPx,
    required double speedFactor,
  }) {
    return lineHeightPx * baseLinesPerSecond * speedFactor;
  }

  // Starts (or resumes) the scroll.
  void start() => playing = true;

  // Holds the scroll where it stands.
  void pause() => playing = false;

  // Back to the top: no travel, not running, not ended.
  // The record screen resets when a new recording starts.
  void reset() {
    offsetPx = 0;
    playing = false;
    atEnd = false;
  }

  // Moves the scroll by [elapsed] of reading time. A
  // paused scroll does not move (the elapsed time is
  // simply not travel — pause/resume needs no bookkeeping
  // beyond the flag). Travel clamps at [maxOffsetPx] —
  // the last line's place — and arriving there sets
  // atEnd and stops the scroll.
  void advance(
    Duration elapsed, {
    required double lineHeightPx,
    required double speedFactor,
    required double maxOffsetPx,
  }) {
    // Held scrolls do not travel; neither do finished
    // ones, nor a zero/negative tick.
    if (!playing || atEnd || elapsed <= Duration.zero) return;
    // The distance this tick covers.
    final travel = pixelsPerSecond(
          lineHeightPx: lineHeightPx,
          speedFactor: speedFactor,
        ) *
        (elapsed.inMicroseconds / Duration.microsecondsPerSecond);
    // The new offset, clamped at the last line's place.
    offsetPx += travel;
    if (offsetPx >= maxOffsetPx) {
      offsetPx = maxOffsetPx;
      atEnd = true;
      playing = false;
    }
  }

  // The offset at which the script's LAST line stands at
  // the reading line: (lineCount - 1) line heights. A
  // script of one line (or none) cannot scroll at all —
  // its max offset is zero.
  static double maxOffsetFor({
    required int lineCount,
    required double lineHeightPx,
  }) {
    if (lineCount <= 1) return 0;
    return (lineCount - 1) * lineHeightPx;
  }

  // The index of the line standing at the reading line
  // for the current offset: the line CENTRED on the
  // marker — the offset's line count, rounded (see the
  // header: rounding is what the eye sees framed; the
  // offset clamp keeps it in range for a sound line
  // count).
  int currentLineIndex(double lineHeightPx) {
    if (lineHeightPx <= 0) return 0;
    return (offsetPx / lineHeightPx).round();
  }

  // How long the script takes to read aloud at a speed
  // factor: its words at the base speaking pace, the
  // pace divided by the factor (double speed, half the
  // time). An empty script takes no time.
  static Duration estimatedReadTime({
    required int wordCount,
    required double speedFactor,
  }) {
    if (wordCount <= 0) return Duration.zero;
    // Words per second at this factor.
    final wordsPerSecond = baseWordsPerMinute * speedFactor / 60.0;
    return Duration(
      milliseconds: (wordCount / wordsPerSecond * 1000).round(),
    );
  }
}

// Wraps a script's text into the visual lines the record
// screen scrolls: the user's own line breaks are kept
// (each source line wraps independently), blank source
// lines stand as blank scroll lines (a pause in the
// reading), and words are packed greedily up to
// [maxWidth] measured in [style] — the same style the
// screen draws with, so the wrap it computes is the wrap
// it shows. A single word wider than the band stands
// alone on its line (it can do nothing else). An empty
// script wraps to one empty line.
List<String> wrapPrompterLines(
  String text,
  TextStyle style,
  double maxWidth,
) {
  // The wrapped lines, in reading order.
  final lines = <String>[];
  // Each source line wraps on its own (the user's breaks
  // are paragraph breaks to a reader).
  for (final sourceLine in text.split('\n')) {
    // A blank source line stands as one blank line.
    if (sourceLine.trim().isEmpty) {
      lines.add('');
      continue;
    }
    // The line being packed, and its words.
    var current = '';
    for (final word in sourceLine.trim().split(RegExp(r'\s+'))) {
      // The line as it would stand with this word added.
      final trial = current.isEmpty ? word : '$current $word';
      // It fits (or the line is still empty — a lone long
      // word stands alone): keep packing.
      if (current.isEmpty || _prompterTextWidth(trial, style) <= maxWidth) {
        current = trial;
      } else {
        // Full: the packed line stands, the word starts
        // the next one.
        lines.add(current);
        current = word;
      }
    }
    // The last packed line of this source line stands.
    if (current.isNotEmpty) lines.add(current);
  }
  // Never an empty list: an empty script is one empty
  // line, so callers can always speak of "line 0".
  return lines.isEmpty ? const [''] : lines;
}

// Measures one string's painted width in [style] — the
// wrap's only measuring tool, so the wrap and the
// drawing can never disagree about a font.
double _prompterTextWidth(String text, TextStyle style) {
  // A throwaway painter: layout once, read the width,
  // dispose (the painter holds native resources).
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
