// auto_sfx_sheet_test.dart — WAVE 76: the Auto SFX
// sheet, driven through the real widgets with the fake
// loudness listener and the fake sound service.
//
// The sheet is pumped over a host button: a Review
// lists all three proposal kinds with their evidence,
// unticking follows the summary line, Apply makes
// exactly the ticked sounds (rendered once per effect,
// copied per placement) and hands them to the caller's
// hand in one call, closing with the counts; a failed
// making keeps the sheet open with the real reason;
// and the no-captions state says so plainly and routes
// to Auto Captions.

import 'dart:io';

import 'package:editor/engine/auto_sfx.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/engine/sfx_service.dart';
import 'package:editor/models/placed_sound.dart';
import 'package:editor/ui/auto_sfx_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A segment standing on the project's timeline (the
// analyser tests' helper, mirrored).
RecognizedSegment seg(String text, double startSec, double endSec) {
  return RecognizedSegment(
    text: text,
    start: Duration(microseconds: (startSec * 1e6).round()),
    end: Duration(microseconds: (endSec * 1e6).round()),
  );
}

// The sheet scenario's transcript: a "wow" at 2s and a
// question line ending at 23s, in a 40s project.
final sheetSegments = [
  seg('wow look at that', 2, 5),
  seg('where did it go?', 20, 23),
];

// The sheet scenario's loudness: a flat -30 dB series
// with one -6 dB second at index 30 (a +24 dB peak).
List<double> sheetSeries() {
  // Flat, with the peak second set.
  final series = List<double>.filled(40, -30);
  series[30] = -6;
  return series;
}

// Pumps a fixed stretch of frames instead of
// pumpAndSettle (the panel tests' bounded pump: the
// editor's preview spinner never settles).
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// One placed entry the Apply hand was given.
typedef PlacedEntry = ({
  String path,
  String name,
  Duration at,
  Duration duration,
});

// Opens the sheet over a host button and records how
// it closes in [onAnswer]. The sheet is built with the
// scenario's seams unless a test overrides them;
// [onPlace] records the entries it is handed and
// answers stored-shaped placements.
Future<void> openSheet(
  WidgetTester tester, {
  required void Function(Object? answer) onAnswer,
  required List<PlacedEntry> placedEntries,
  MomentFinder? momentFinder,
  SfxService? sfxService,
  bool withTranscript = true,
}) async {
  // The fakes' folder: a fresh temp dir per opening.
  final fakeDir = Directory.systemTemp.createTempSync('auto_sfx_sheet');
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () async {
                // The sheet, answering how it closed.
                final answer = await showModalBottomSheet<Object>(
                  context: context,
                  isScrollControlled: true,
                  enableDrag: false,
                  builder: (sheetContext) => AutoSfxSheet(
                    totalDuration: const Duration(seconds: 40),
                    boundaries: const [
                      AutoSfxBoundary(
                        timelineStart: Duration(seconds: 10),
                        clipName: 'b.mp4',
                      ),
                    ],
                    transcriptSegments:
                        withTranscript ? sheetSegments : null,
                    loudnessAsks: const [
                      AutoSfxLoudnessAsk(
                        clipName: 'a.mp4',
                        sourcePath: '/media/a.mp4',
                        windowStart: Duration.zero,
                        windowLength: Duration(seconds: 40),
                        timelineStart: Duration.zero,
                      ),
                    ],
                    skippedLoudClips: 0,
                    existingSoundStarts: const [],
                    momentFinder: momentFinder ??
                        FakeMomentFinder(series: sheetSeries()),
                    sfxService: sfxService ?? FakeSfxService(fakeDir),
                    onPlace: (entries) {
                      // Record what the hand was given.
                      placedEntries.addAll(entries);
                      // Answer as the state would: the
                      // placements as stored.
                      return [
                        for (final entry in entries)
                          PlacedSound(
                            id: 'sound-${entry.name}',
                            path: entry.path,
                            name: entry.name,
                            at: entry.at,
                            duration: entry.duration,
                          ),
                      ];
                    },
                  ),
                );
                onAnswer(answer);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await pumpFrames(tester);
}

// Taps Review and lets the listening land.
Future<void> review(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const ValueKey<String>('auto-sfx-review')),
  );
  await pumpFrames(tester);
}

void main() {
  group('AutoSfxSheet', () {
    testWidgets('a review lists all three kinds with '
        'their evidence', (tester) async {
      // The closing answer and the placed entries.
      Object? answer;
      final placedEntries = <PlacedEntry>[];
      await openSheet(
        tester,
        onAnswer: (a) => answer = a,
        placedEntries: placedEntries,
      );
      expect(
        find.byKey(const ValueKey<String>('auto-sfx-sheet')),
        findsOneWidget,
      );
      // The keyword map is printed in the sheet, as the
      // task demands: the rules are never a secret.
      expect(find.textContaining('Word sounds:'), findsOneWidget);
      expect(find.textContaining('Laughter words'), findsOneWidget);
      // Review: the list stands — a Pop on the word, a
      // Whoosh on the cut, a Ding on the question, an
      // Impact Boom on the loud second.
      await review(tester);
      expect(find.text('Found 4 suggested sounds'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('auto-sfx-row-0')),
        findsOneWidget,
      );
      expect(
        find.text('Pop · 0:02.0 · Word moment'),
        findsOneWidget,
      );
      expect(
        find.text('Whoosh · 0:09.7 · Transition'),
        findsOneWidget,
      );
      expect(
        find.text('Ding · 0:23.0 · Word moment'),
        findsOneWidget,
      );
      expect(
        find.text('Impact Boom · 0:30.0 · Loud moment'),
        findsOneWidget,
      );
      // The evidence under the rows: the word, the cut,
      // the question, the measured height.
      expect(find.text('Word: \u201Cwow\u201D'), findsOneWidget);
      expect(find.text('Cut to b.mp4'), findsOneWidget);
      expect(
        find.text('Question: \u201Cwhere did it go?\u201D'),
        findsOneWidget,
      );
      expect(
        find.textContaining('+24 dB louder than usual in a.mp4'),
        findsOneWidget,
      );
      // The summary counts everything ticked.
      expect(
        find.byKey(const ValueKey<String>('auto-sfx-summary')),
        findsOneWidget,
      );
      expect(
        find.text('4 of 4 sounds will be placed'),
        findsOneWidget,
      );
      // Nothing placed yet, and the sheet is still open.
      expect(placedEntries, isEmpty);
      expect(answer, isNull);
    });

    testWidgets('apply makes exactly the ticked sounds '
        'and closes with the counts', (tester) async {
      // The closing answer and the placed entries.
      Object? answer;
      final placedEntries = <PlacedEntry>[];
      // The sound service, kept for its ask records.
      final fakeDir =
          Directory.systemTemp.createTempSync('auto_sfx_apply');
      final sfx = FakeSfxService(fakeDir);
      await openSheet(
        tester,
        onAnswer: (a) => answer = a,
        placedEntries: placedEntries,
        sfxService: sfx,
      );
      await review(tester);
      // Untick the first row (the Pop at 2s): the
      // summary follows the tick.
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('auto-sfx-row-0')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('auto-sfx-row-0')),
      );
      await pumpFrames(tester);
      expect(find.text('3 of 4 sounds will be placed'), findsOneWidget);
      // Apply: the sheet closes with the counts.
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('auto-sfx-apply')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('auto-sfx-apply')),
      );
      await pumpFrames(tester);
      expect(
        find.byKey(const ValueKey<String>('auto-sfx-sheet')),
        findsNothing,
      );
      expect(answer, (placed: 3, failed: 0));
      // The hand was given exactly the ticked three, in
      // timeline order — the Whoosh, the Ding, the
      // Impact Boom — each with its own placed copy.
      expect(
        placedEntries.map((e) => e.name),
        ['Whoosh', 'Ding', 'Impact Boom'],
      );
      expect(
        placedEntries.map((e) => e.at),
        [
          const Duration(milliseconds: 9650),
          const Duration(seconds: 23),
          const Duration(seconds: 30),
        ],
      );
      for (final entry in placedEntries) {
        expect(entry.path, contains('placed'));
      }
      // The unticked Pop was never rendered; the three
      // placed effects were rendered once each and
      // copied once each.
      expect(
        sfx.renderAsks.map((e) => e.id),
        ['whoosh', 'ding', 'impact-boom'],
      );
      expect(sfx.copyAsks, hasLength(3));
    });

    testWidgets('apply with nothing ticked says so and '
        'stays open', (tester) async {
      // The closing answer and the placed entries.
      Object? answer;
      final placedEntries = <PlacedEntry>[];
      await openSheet(
        tester,
        onAnswer: (a) => answer = a,
        placedEntries: placedEntries,
      );
      await review(tester);
      // Untick every row.
      for (var i = 0; i < 4; i++) {
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('auto-sfx-row-$i')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('auto-sfx-row-$i')),
        );
        await pumpFrames(tester);
      }
      expect(find.text('0 of 4 sounds will be placed'), findsOneWidget);
      // Apply: a plain line, no placement, sheet open.
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('auto-sfx-apply')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('auto-sfx-apply')),
      );
      await pumpFrames(tester);
      expect(
        find.text('Tick at least one sound to place it.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('auto-sfx-sheet')),
        findsOneWidget,
      );
      expect(placedEntries, isEmpty);
      expect(answer, isNull);
    });

    testWidgets('when no sound can be made, the sheet '
        'stays open with the real reason', (tester) async {
      // The closing answer and the placed entries.
      Object? answer;
      final placedEntries = <PlacedEntry>[];
      // A sound service that fails everything with a
      // named reason.
      final fakeDir =
          Directory.systemTemp.createTempSync('auto_sfx_fail');
      await openSheet(
        tester,
        onAnswer: (a) => answer = a,
        placedEntries: placedEntries,
        sfxService: FakeSfxService(fakeDir, failure: 'no room'),
      );
      await review(tester);
      // Apply: nothing lands, the reason stands.
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('auto-sfx-apply')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('auto-sfx-apply')),
      );
      await pumpFrames(tester);
      expect(
        find.textContaining('None of the sounds could be made'),
        findsOneWidget,
      );
      expect(find.textContaining('no room'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('auto-sfx-sheet')),
        findsOneWidget,
      );
      expect(placedEntries, isEmpty);
      expect(answer, isNull);
    });

    testWidgets('no captions: said plainly, with the '
        'Auto Captions route', (tester) async {
      // The closing answer and the placed entries.
      Object? answer;
      final placedEntries = <PlacedEntry>[];
      await openSheet(
        tester,
        onAnswer: (a) => answer = a,
        placedEntries: placedEntries,
        withTranscript: false,
      );
      // The honest limit and its route stand in the
      // sheet before any review.
      expect(
        find.textContaining('Word moments are found from captions.'),
        findsOneWidget,
      );
      // Take the route: the sheet closes with the
      // captions answer.
      await tester.tap(
        find.byKey(const ValueKey<String>('auto-sfx-make-captions')),
      );
      await pumpFrames(tester);
      expect(answer, autoSfxMakeCaptions);
    });
  });
}
