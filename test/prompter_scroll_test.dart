// prompter_scroll_test.dart — the Teleprompter's scroll
// engine (wave 72): the travel rate, pause holding the
// scroll, the end clamp, the reading line, and the
// reading-time estimate — the pure maths the record
// screen's band is drawn from.

import 'package:editor/models/prompter_scroll.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The standing measures the cases share: a 35px line
  // (26px text at the screen's 1.35 factor, near enough)
  // and a script long enough to scroll.
  const lineHeight = 35.0;
  const maxOffset = 350.0; // ten lines of travel

  group('the travel rate', () {
    test('pixels per second scales with line height and factor', () {
      // At the base pace: baseLinesPerSecond lines a
      // second, each lineHeight tall.
      expect(
        PrompterScrollModel.pixelsPerSecond(
          lineHeightPx: lineHeight,
          speedFactor: 1.0,
        ),
        lineHeight * PrompterScrollModel.baseLinesPerSecond,
      );
      // Double the factor, double the travel.
      expect(
        PrompterScrollModel.pixelsPerSecond(
          lineHeightPx: lineHeight,
          speedFactor: 2.0,
        ),
        lineHeight * PrompterScrollModel.baseLinesPerSecond * 2,
      );
    });
  });

  group('advance', () {
    test('a running scroll travels by rate times time', () {
      final model = PrompterScrollModel()..start();
      model.advance(
        const Duration(seconds: 2),
        lineHeightPx: lineHeight,
        speedFactor: 1.0,
        maxOffsetPx: maxOffset,
      );
      expect(
        model.offsetPx,
        closeTo(
          PrompterScrollModel.pixelsPerSecond(
                lineHeightPx: lineHeight,
                speedFactor: 1.0,
              ) *
              2,
          0.001,
        ),
      );
      expect(model.atEnd, isFalse);
      expect(model.playing, isTrue);
    });

    test('a paused scroll does not travel, and resumes cleanly', () {
      final model = PrompterScrollModel()..start();
      model.advance(
        const Duration(seconds: 1),
        lineHeightPx: lineHeight,
        speedFactor: 1.0,
        maxOffsetPx: maxOffset,
      );
      final held = model.offsetPx;
      // Paused: time passes, the scroll holds.
      model.pause();
      model.advance(
        const Duration(seconds: 5),
        lineHeightPx: lineHeight,
        speedFactor: 1.0,
        maxOffsetPx: maxOffset,
      );
      expect(model.offsetPx, held);
      // Resumed: it travels again from where it held.
      model.start();
      model.advance(
        const Duration(seconds: 1),
        lineHeightPx: lineHeight,
        speedFactor: 1.0,
        maxOffsetPx: maxOffset,
      );
      expect(model.offsetPx, greaterThan(held));
    });

    test('travel clamps at the last line and ends the scroll', () {
      final model = PrompterScrollModel()..start();
      model.advance(
        const Duration(minutes: 5),
        lineHeightPx: lineHeight,
        speedFactor: 1.0,
        maxOffsetPx: maxOffset,
      );
      expect(model.offsetPx, maxOffset);
      expect(model.atEnd, isTrue);
      expect(model.playing, isFalse);
      // A finished scroll stays finished under more time.
      model.advance(
        const Duration(seconds: 10),
        lineHeightPx: lineHeight,
        speedFactor: 1.0,
        maxOffsetPx: maxOffset,
      );
      expect(model.offsetPx, maxOffset);
    });

    test('reset returns to the top, unplayed and unended', () {
      final model = PrompterScrollModel()..start();
      model.advance(
        const Duration(minutes: 5),
        lineHeightPx: lineHeight,
        speedFactor: 1.0,
        maxOffsetPx: maxOffset,
      );
      model.reset();
      expect(model.offsetPx, 0);
      expect(model.playing, isFalse);
      expect(model.atEnd, isFalse);
    });
  });

  group('the reading line', () {
    test('maxOffsetFor is the last line\'s place', () {
      expect(
        PrompterScrollModel.maxOffsetFor(
          lineCount: 11,
          lineHeightPx: lineHeight,
        ),
        10 * lineHeight,
      );
      // One line (or none) cannot scroll.
      expect(
        PrompterScrollModel.maxOffsetFor(
          lineCount: 1,
          lineHeightPx: lineHeight,
        ),
        0,
      );
      expect(
        PrompterScrollModel.maxOffsetFor(
          lineCount: 0,
          lineHeightPx: lineHeight,
        ),
        0,
      );
    });

    test('currentLineIndex names the line centred on the marker', () {
      final model = PrompterScrollModel();
      expect(model.currentLineIndex(lineHeight), 0);
      // Just under halfway to line 3: line 2 still stands
      // at the marker.
      model.offsetPx = lineHeight * 2.4;
      expect(model.currentLineIndex(lineHeight), 2);
      // Halfway: the next line takes the marker.
      model.offsetPx = lineHeight * 2.5;
      expect(model.currentLineIndex(lineHeight), 3);
      model.offsetPx = lineHeight * 3;
      expect(model.currentLineIndex(lineHeight), 3);
    });
  });

  group('the reading-time estimate', () {
    test('words at the base pace, scaled by the factor', () {
      // 130 words at 130 wpm: one minute at factor 1.
      expect(
        PrompterScrollModel.estimatedReadTime(
          wordCount: 130,
          speedFactor: 1.0,
        ),
        const Duration(minutes: 1),
      );
      // Double the speed, half the time.
      expect(
        PrompterScrollModel.estimatedReadTime(
          wordCount: 130,
          speedFactor: 2.0,
        ),
        const Duration(seconds: 30),
      );
      // No words, no time.
      expect(
        PrompterScrollModel.estimatedReadTime(
          wordCount: 0,
          speedFactor: 1.0,
        ),
        Duration.zero,
      );
    });
  });
}
