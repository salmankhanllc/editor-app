// captions_test.dart — the manual captions model (wave 32):
// the settings / style / line values, their JSON round-trip
// and lenient legacy loading (a save from before captions
// existed loads with captions off), the sorted-by-start
// invariant, the window pinning (clamped + linesForDuration),
// the style mappings onto the title renderer's own choices,
// and the .srt writer — its timestamps EXACTLY (millisecond
// rounding, the minute/hour rollovers) and its document shape
// (numbered blocks, blank lines skipped without a number).

import 'package:editor/models/captions.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CaptionLine', () {
    test('round-trips through JSON', () {
      const line = CaptionLine(
        startSeconds: 1.5,
        endSeconds: 3.25,
        text: 'Hello there',
      );
      expect(CaptionLine.fromJson(line.toJson()), line);
    });

    test('a legacy line (missing fields) loads pinned and blank', () {
      // Nothing saved at all: zeros and no words — and the end
      // is pinned to the shortest stay past the start.
      final line = CaptionLine.fromJson(const {});
      expect(line.startSeconds, 0);
      expect(line.endSeconds, CaptionLine.durationMin);
      expect(line.text, '');
    });

    test('clamped pins a negative window to the video start', () {
      const line = CaptionLine(
        startSeconds: -5,
        endSeconds: -1,
        text: 'x',
      );
      final pinned = line.clamped();
      expect(pinned.startSeconds, 0);
      expect(pinned.endSeconds, CaptionLine.durationMin);
    });

    test('clamped gives a too-short stay the shortest stay', () {
      const line = CaptionLine(
        startSeconds: 2,
        endSeconds: 2.05,
        text: 'x',
      );
      expect(line.clamped().endSeconds, 2 + CaptionLine.durationMin);
    });

    test('hasText is false for blank and whitespace-only words', () {
      expect(
        const CaptionLine(startSeconds: 0, endSeconds: 1, text: '')
            .hasText,
        isFalse,
      );
      expect(
        const CaptionLine(startSeconds: 0, endSeconds: 1, text: '  ')
            .hasText,
        isFalse,
      );
      expect(
        const CaptionLine(startSeconds: 0, endSeconds: 1, text: ' hi ')
            .hasText,
        isTrue,
      );
    });
  });

  group('CaptionStyle', () {
    test('round-trips through JSON', () {
      const style = CaptionStyle(
        size: CaptionSize.large,
        background: CaptionBackground.plain,
        color: TitleColor.yellow,
      );
      expect(CaptionStyle.fromJson(style.toJson()), style);
    });

    test('an unknown saved name falls back to the default', () {
      final style = CaptionStyle.fromJson(const {
        'size': 'enormous',
        'background': 'sparkly',
        'color': 'green',
      });
      expect(style, const CaptionStyle());
    });

    test('the sizes map onto the title renderer sizes', () {
      expect(CaptionSize.small.titleSize, TitleSize.small);
      expect(CaptionSize.medium.titleSize, TitleSize.medium);
      expect(CaptionSize.large.titleSize, TitleSize.large);
    });

    test('the backgrounds map onto the title bar / plain styles', () {
      expect(CaptionBackground.bar.titleStyle, TitleStyle.solidBar);
      expect(CaptionBackground.plain.titleStyle, TitleStyle.plain);
    });
  });

  group('CaptionSettings', () {
    // A full set: on, two lines in order, a non-default style.
    const full = CaptionSettings(
      enabled: true,
      lines: [
        CaptionLine(startSeconds: 0, endSeconds: 2, text: 'First'),
        CaptionLine(startSeconds: 2, endSeconds: 4.5, text: 'Second'),
      ],
      style: CaptionStyle(
        size: CaptionSize.small,
        background: CaptionBackground.plain,
        color: TitleColor.cyan,
      ),
    );

    test('round-trips through JSON', () {
      expect(CaptionSettings.fromJson(full.toJson()), full);
    });

    test('a legacy save (no fields at all) loads off and empty', () {
      final settings = CaptionSettings.fromJson(const {});
      expect(settings.enabled, isFalse);
      expect(settings.lines, isEmpty);
      expect(settings.style, const CaptionStyle());
      expect(settings.hasCaptions, isFalse);
    });

    test('a wrongly-shaped line list loads as no lines', () {
      final settings = CaptionSettings.fromJson(const {
        'enabled': true,
        'lines': 'not a list',
      });
      expect(settings.enabled, isTrue);
      expect(settings.lines, isEmpty);
    });

    test('loading sorts the lines by start', () {
      final settings = CaptionSettings.fromJson(const {
        'enabled': true,
        'lines': [
          {'start': 5.0, 'end': 7.0, 'text': 'Later'},
          {'start': 1.0, 'end': 3.0, 'text': 'Earlier'},
        ],
      });
      expect(settings.lines.map((l) => l.text), ['Earlier', 'Later']);
    });

    test('sorted() is stable: equal starts keep their order', () {
      const settings = CaptionSettings(
        enabled: true,
        lines: [
          CaptionLine(startSeconds: 2, endSeconds: 3, text: 'B1'),
          CaptionLine(startSeconds: 1, endSeconds: 2, text: 'A'),
          CaptionLine(startSeconds: 2, endSeconds: 4, text: 'B2'),
        ],
      );
      // B1 stays before B2 (they share a start; the stored
      // order is the overlap draw order and must survive).
      expect(
        settings.sorted().lines.map((l) => l.text),
        ['A', 'B1', 'B2'],
      );
    });

    test('hasCaptions needs the switch AND a worded line', () {
      expect(full.hasCaptions, isTrue);
      expect(full.copyWith(enabled: false).hasCaptions, isFalse);
      const blankOnly = CaptionSettings(
        enabled: true,
        lines: [CaptionLine(startSeconds: 0, endSeconds: 2, text: ' ')],
      );
      expect(blankOnly.hasCaptions, isFalse);
    });

    test('linesForDuration pins ends, drops late and blank lines',
        () {
      const settings = CaptionSettings(
        enabled: true,
        lines: [
          CaptionLine(startSeconds: 0, endSeconds: 2, text: 'A'),
          // Straddles the end: its end is pulled back to it.
          CaptionLine(startSeconds: 3, endSeconds: 9, text: 'B'),
          // Starts past the end: dropped.
          CaptionLine(startSeconds: 5, endSeconds: 6, text: 'C'),
          // Blank: dropped.
          CaptionLine(startSeconds: 1, endSeconds: 2, text: '  '),
        ],
      );
      final used = settings.linesForDuration(4);
      expect(used.map((l) => l.text), ['A', 'B']);
      expect(used[1].endSeconds, 4);
    });
  });

  group('the Project carries the captions', () {
    test('the captions survive a project JSON round-trip', () {
      const project = Project(
        clips: [],
        captions: CaptionSettings(
          enabled: true,
          lines: [
            CaptionLine(startSeconds: 1, endSeconds: 3, text: 'Words'),
          ],
        ),
      );
      final restored = Project.fromJson(project.toJson());
      expect(restored.captions, project.captions);
    });

    test('a project save without the captions key loads them off',
        () {
      // A save written before captions existed: the key is
      // simply absent, and the project must still load.
      final legacy =
          const Project(clips: []).toJson()..remove('captions');
      final restored = Project.fromJson(legacy);
      expect(restored.captions, const CaptionSettings());
      expect(restored.captions.enabled, isFalse);
    });
  });

  group('srtTimestamp', () {
    test('zero', () {
      expect(srtTimestamp(0), '00:00:00,000');
    });

    test('seconds and milliseconds', () {
      expect(srtTimestamp(1.5), '00:00:01,500');
      expect(srtTimestamp(2.3456), '00:00:02,346');
    });

    test('millisecond rounding rolls over the minute', () {
      // 59.9996s is 59999.6ms, which rounds to exactly 60000 —
      // the timestamp must roll to the next minute, never print
      // a 1000th millisecond.
      expect(srtTimestamp(59.9996), '00:01:00,000');
    });

    test('the hour rollover', () {
      expect(srtTimestamp(3661.5), '01:01:01,500');
      expect(srtTimestamp(3600), '01:00:00,000');
    });

    test('hours grow past two digits', () {
      expect(srtTimestamp(360000), '100:00:00,000');
    });

    test('a negative moment reads as the start', () {
      expect(srtTimestamp(-3), '00:00:00,000');
    });
  });

  group('buildSrt', () {
    test('an empty set writes an empty document', () {
      expect(buildSrt(const []), '');
    });

    test('the document shape: numbered blocks, blank line '
        'between, trailing newline', () {
      final srt = buildSrt(const [
        CaptionLine(startSeconds: 1, endSeconds: 3, text: 'Hello there'),
        CaptionLine(
          startSeconds: 3.5,
          endSeconds: 5.25,
          text: 'Second line',
        ),
        // A blank line: skipped, and it takes NO number.
        CaptionLine(startSeconds: 5.5, endSeconds: 6, text: '   '),
        CaptionLine(
          startSeconds: 61.5,
          endSeconds: 62,
          text: 'A minute in',
        ),
      ]);
      expect(
        srt,
        '1\n'
        '00:00:01,000 --> 00:00:03,000\n'
        'Hello there\n'
        '\n'
        '2\n'
        '00:00:03,500 --> 00:00:05,250\n'
        'Second line\n'
        '\n'
        '3\n'
        '00:01:01,500 --> 00:01:02,000\n'
        'A minute in\n'
        '\n',
      );
    });

    test('the words are trimmed in the document', () {
      final srt = buildSrt(const [
        CaptionLine(startSeconds: 0, endSeconds: 2, text: '  Words  '),
      ]);
      expect(srt, '1\n00:00:00,000 --> 00:00:02,000\nWords\n\n');
    });
  });
}
