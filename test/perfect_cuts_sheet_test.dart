// perfect_cuts_sheet_test.dart — WAVE 75: the Perfect
// Cuts sheet and its Audio panel section, driven
// through the real widgets with the fake silence
// listener.
//
// The sheet half pumps PerfectCutsSheet over a host
// button: a Review lists all three proposal kinds with
// their words, the before/after line follows the ticks,
// a threshold change re-reads the stored scan without a
// second listen, Apply hands the merged ticked ranges
// to the caller's hand and closes with its counts, and
// the no-captions state says so plainly and routes to
// Auto Captions.
//
// The panel half pumps the real editor: the section
// stands in the Audio panel with its gates, and the
// full flow — open the sheet, review, apply — lands the
// cuts on the project as one undo step and leaves the
// outcome line standing in the section.

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/silence_range.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/perfect_cuts_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A segment standing in the clip's window (the analyser
// tests' helper, mirrored).
RecognizedSegment seg(String text, double startSec, double endSec) {
  return RecognizedSegment(
    text: text,
    start: Duration(microseconds: (startSec * 1e6).round()),
    end: Duration(microseconds: (endSec * 1e6).round()),
  );
}

// A silence range in seconds (the analyser tests'
// helper, mirrored).
SilenceRange gap(double startSec, double endSec) {
  return SilenceRange(
    start: Duration(microseconds: (startSec * 1e6).round()),
    end: Duration(microseconds: (endSec * 1e6).round()),
  );
}

// The sheet scenario's transcript: a repeated line at
// 2–5s (said again at 7–10s) and an unfinished try at
// 14–15.2s (restarted at 16–19s), in a 40s window.
final sheetSegments = [
  seg('welcome back to the channel everyone', 2, 5),
  seg('welcome back to the channel everyone', 7, 10),
  seg('i went to the', 14, 15.2),
  seg('i went to the store yesterday', 16, 19),
];

// The sheet scenario's scan: one 4s pause at 30–34s.
final sheetSilences = [gap(30, 34)];

// Pumps a fixed stretch of frames instead of
// pumpAndSettle (the panel tests' bounded pump: the
// editor's preview spinner never settles).
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// Opens the sheet over a host button and records how it
// closes in [answer]. The sheet is built by [build]
// with the scenario's seams unless a test overrides
// them.
Future<void> openSheet(
  WidgetTester tester, {
  required void Function(Object? answer) onAnswer,
  SilenceFinder? silenceFinder,
  List<RecognizedSegment>? transcriptSegments,
  ({int cut, int tooSmall}) Function(List<SilenceRange>)? onApply,
  bool withTranscript = true,
}) async {
  // The removals the Apply hand was last given.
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
                  builder: (sheetContext) => PerfectCutsSheet(
                    clipName: 'clip.mp4',
                    sourcePath: '/media/clip.mp4',
                    windowStart: Duration.zero,
                    windowLength: const Duration(seconds: 40),
                    silenceFinder: silenceFinder ??
                        FakeSilenceFinder(sheetSilences),
                    transcriptSegments: withTranscript
                        ? (transcriptSegments ?? sheetSegments)
                        : null,
                    onApply: onApply ??
                        (removals) => (cut: removals.length, tooSmall: 0),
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
  // The sheet stands.
  expect(
    find.byKey(const ValueKey<String>('perfect-cuts-sheet')),
    findsOneWidget,
  );
}

// Taps the sheet's Review button and lets the fake scan
// land.
Future<void> review(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const ValueKey<String>('perfect-cuts-review')),
  );
  await pumpFrames(tester);
}

// One proposal row by its index.
Finder row(int i) => find.byKey(ValueKey<String>('perfect-cut-row-$i'));

// The summary line's current words.
String summaryText(WidgetTester tester) {
  final widget = tester.widget<Text>(
    find.byKey(const ValueKey<String>('perfect-cuts-summary')),
  );
  return widget.data!;
}

void main() {
  group('PerfectCutsSheet', () {
    testWidgets('a review lists all three kinds with their words',
        (tester) async {
      await openSheet(tester, onAnswer: (_) {});
      await review(tester);
      // Three proposals stand: the repeated line, the
      // unfinished try, the pause — in window order.
      expect(row(0), findsOneWidget);
      expect(row(1), findsOneWidget);
      expect(row(2), findsOneWidget);
      expect(find.textContaining('Repeated line'), findsWidgets);
      expect(find.textContaining('Unfinished try'), findsWidgets);
      expect(find.textContaining('Pause'), findsWidgets);
      // The words the cuts rest on are printed: the cut
      // line and the line that stays.
      expect(
        find.text('Cut: \u201Cwelcome back to the channel '
            'everyone\u201D'),
        findsOneWidget,
      );
      expect(
        find.text('Cut: \u201Ci went to the\u201D'),
        findsOneWidget,
      );
      expect(
        find.text('Kept: \u201Ci went to the store '
            'yesterday\u201D'),
        findsOneWidget,
      );
      // The pause row prints what it keeps.
      expect(find.text('keeps a 0.3s breath'), findsOneWidget);
      // The count line and the before/after line: 40s
      // window, 3 + 1.2 + 3.7 = 7.9s ticked out → 0:40
      // becomes 0:32, removing 0:08 (whole seconds).
      expect(find.text('Found 3 suggested cuts'), findsOneWidget);
      expect(summaryText(tester), '0:40 → 0:32 · removes 0:08');
    });

    testWidgets('unticking a row moves the before/after line',
        (tester) async {
      await openSheet(tester, onAnswer: (_) {});
      await review(tester);
      // Untick the pause (the last row): only the two
      // word cuts remain ticked — 4.2s out of 40s.
      await tester.ensureVisible(row(2));
      await tester.tap(row(2));
      await pumpFrames(tester);
      expect(summaryText(tester), '0:40 → 0:36 · removes 0:04');
    });

    testWidgets('apply hands the merged ticked ranges over and '
        'closes with the counts', (tester) async {
      // The answer the sheet closed with, and the
      // removals the hand was given.
      Object? answer;
      List<SilenceRange>? applied;
      await openSheet(
        tester,
        onAnswer: (a) => answer = a,
        onApply: (removals) {
          applied = removals;
          return (cut: 3, tooSmall: 1);
        },
      );
      await review(tester);
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('perfect-cuts-apply')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('perfect-cuts-apply')),
      );
      await pumpFrames(tester);
      // The hand got the three ticked spans, merged and
      // in order (the pause trimmed to its middle).
      expect(applied, [
        gap(2, 5),
        gap(14, 15.2),
        gap(30.15, 33.85),
      ]);
      // The sheet closed with the hand's own counts.
      expect(answer, (cut: 3, tooSmall: 1));
      expect(
        find.byKey(const ValueKey<String>('perfect-cuts-sheet')),
        findsNothing,
      );
    });

    testWidgets('apply with nothing ticked says so and stays open',
        (tester) async {
      // Whether the hand was ever called.
      var applyCalls = 0;
      await openSheet(
        tester,
        onAnswer: (_) {},
        onApply: (removals) {
          applyCalls++;
          return (cut: 0, tooSmall: 0);
        },
      );
      await review(tester);
      // Untick everything.
      for (var i = 0; i < 3; i++) {
        await tester.ensureVisible(row(i));
        await tester.tap(row(i));
        await pumpFrames(tester);
      }
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('perfect-cuts-apply')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('perfect-cuts-apply')),
      );
      await pumpFrames(tester);
      // The sheet stays, says why, and the hand was
      // never called.
      expect(find.text('Tick at least one cut to apply it.'),
          findsOneWidget);
      expect(applyCalls, 0);
      expect(
        find.byKey(const ValueKey<String>('perfect-cuts-sheet')),
        findsOneWidget,
      );
    });

    testWidgets('a threshold change re-reads the scan without a '
        'second listen', (tester) async {
      // The finder: a 1.5s gap — proposed at the 1.2s
      // default, gone at the 3s threshold.
      final finder = FakeSilenceFinder([gap(10, 11.5)]);
      await openSheet(
        tester,
        onAnswer: (_) {},
        silenceFinder: finder,
        transcriptSegments: const [],
      );
      await review(tester);
      // The pause stands at the default threshold.
      expect(find.text('Found 1 suggested cut'), findsOneWidget);
      // Raise the threshold to 3s: the list empties, and
      // the finder was asked exactly once — the stored
      // scan was re-read, not re-listened.
      await tester.tap(
        find.byKey(const ValueKey<String>('perfect-cuts-pause-3000')),
      );
      await pumpFrames(tester);
      expect(
        find.text('No cuts to suggest — this clip is already '
            'tight.'),
        findsOneWidget,
      );
      expect(finder.asks, hasLength(1));
      // The one ask was about the clip's exact window.
      expect(finder.asks.single.$1, '/media/clip.mp4');
      expect(finder.asks.single.$2, Duration.zero);
      expect(finder.asks.single.$3, const Duration(seconds: 40));
    });

    testWidgets('no captions: the sheet says so and routes to '
        'Auto Captions', (tester) async {
      // The answer the sheet closed with.
      Object? answer;
      await openSheet(
        tester,
        onAnswer: (a) => answer = a,
        withTranscript: false,
      );
      // The limit stands in plain words, with its route.
      expect(
        find.textContaining('This clip has no captions yet'),
        findsOneWidget,
      );
      // The route: tapping closes the sheet with the
      // captions answer (the caller opens Auto Captions).
      await tester.tap(
        find.byKey(const ValueKey<String>('perfect-cuts-make-captions')),
      );
      await pumpFrames(tester);
      expect(answer, perfectCutsMakeCaptions);
    });

    testWidgets('an empty review is an outcome, said plainly',
        (tester) async {
      // No silences over the threshold and no transcript
      // proposals: the review lands empty.
      await openSheet(
        tester,
        onAnswer: (_) {},
        silenceFinder: FakeSilenceFinder(const []),
        transcriptSegments: const [],
      );
      await review(tester);
      expect(
        find.text('No cuts to suggest — this clip is already '
            'tight.'),
        findsOneWidget,
      );
    });

    testWidgets('a failed scan shows the real reason', (tester) async {
      // A finder that throws: the sheet carries its
      // words, not a generic failure (LESSONS rule 3).
      await openSheet(
        tester,
        onAnswer: (_) {},
        silenceFinder: _ThrowingSilenceFinder(),
      );
      await review(tester);
      expect(
        find.textContaining('Could not listen to this clip:'),
        findsOneWidget,
      );
      expect(find.textContaining('the file is gone'), findsOneWidget);
    });
  });

  group('Perfect Cuts in the Audio panel', () {
    // An editor state holding one 40-second clip,
    // selected, with captions standing inside it: a
    // repeated line at 2–5s / 7–10s on the timeline (the
    // clip stands first, so timeline and window agree).
    EditorState seededState() {
      // A fresh state, as the app would start with.
      final state = EditorState();
      // One clip built from made-up probe facts.
      final clip = state.makeClip(
        sourcePath: '/tmp/test_clip.mp4',
        fileName: 'test_clip.mp4',
        sourceDuration: const Duration(seconds: 40),
        sourceWidth: 1280,
        sourceHeight: 720,
      );
      // Put it on the timeline (this also selects it).
      state.addClips([clip]);
      // The captions: the same line twice, as Auto
      // Captions would have stored them.
      state.setCaptions(
        const CaptionSettings(
          enabled: true,
          lines: [
            CaptionLine(
              startSeconds: 2,
              endSeconds: 5,
              text: 'welcome back to the channel everyone',
            ),
            CaptionLine(
              startSeconds: 7,
              endSeconds: 10,
              text: 'welcome back to the channel everyone',
            ),
          ],
        ),
      );
      return state;
    }

    // Pumps the editor open on [state] with [finder] as
    // its silence listener, and opens the Audio panel.
    Future<void> openAudioPanel(
      WidgetTester tester,
      EditorState state,
      SilenceFinder finder,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService(),
            filterPreviewService: FakeFilterPreviewService(),
            silenceFinder: finder,
            fileExists: (_) => true,
          ),
        ),
      );
      await pumpFrames(tester);
      // Open the Audio tool from the tool line (the panel
      // tests' shape: slide the label into view, tap).
      final label = find.descendant(
        of: find.byKey(const ValueKey<String>('tool-line')),
        matching: find.text('Audio'),
      );
      await tester.scrollUntilVisible(
        label,
        120,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(label);
      await tester.pump();
      await tester.tap(label);
      await pumpFrames(tester);
    }

    // Scrolls the Audio panel until [finder] shows.
    Future<void> revealInAudioPanel(
      WidgetTester tester,
      Finder finder,
    ) async {
      final scrollable = find
          .descendant(
            of: find.byKey(
              const ValueKey<String>('audio-panel-scroll'),
            ),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
      await tester.ensureVisible(finder);
      await pumpFrames(tester);
    }

    testWidgets('the full flow: review in the sheet, apply, and '
        'the outcome stands in the section', (tester) async {
      // The state and the fake scan (one 4s pause).
      final state = seededState();
      final finder = FakeSilenceFinder([gap(30, 34)]);
      await openAudioPanel(tester, state, finder);
      // The section stands with its Review button.
      await revealInAudioPanel(
        tester,
        find.byKey(const ValueKey<String>('perfect-cuts-open')),
      );
      expect(find.text('Perfect Cuts'), findsOneWidget);
      // Open the sheet and run the review: the repeated
      // line (from the captions) and the pause stand.
      await tester.tap(
        find.byKey(const ValueKey<String>('perfect-cuts-open')),
      );
      await pumpFrames(tester);
      expect(
        find.byKey(const ValueKey<String>('perfect-cuts-sheet')),
        findsOneWidget,
      );
      await review(tester);
      expect(find.text('Found 2 suggested cuts'), findsOneWidget);
      // Apply: the sheet closes, the cuts land on the
      // project (the 40s clip now plays 33.3s: 3s of
      // repeated line and 3.7s of pause ignored), and
      // the section carries the outcome line.
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('perfect-cuts-apply')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('perfect-cuts-apply')),
      );
      await pumpFrames(tester);
      expect(
        find.byKey(const ValueKey<String>('perfect-cuts-sheet')),
        findsNothing,
      );
      expect(
        state.project.totalDuration,
        const Duration(milliseconds: 33300),
      );
      await revealInAudioPanel(tester, find.text('Cut 2 suggested cuts'));
      expect(find.text('Cut 2 suggested cuts'), findsOneWidget);
      // One Undo in the state brings the whole apply
      // back (the flow spent exactly one step on it,
      // after the seeding steps are undone — the apply
      // is the top step, so a single undo from here
      // restores the 40s clip).
      state.undo();
      expect(
        state.project.totalDuration,
        const Duration(seconds: 40),
      );
    });

    testWidgets('a sped-up clip is gated in plain words', (tester) async {
      // The seeded clip, sped up: the section refuses
      // with the gate line and offers no Review button.
      final state = seededState();
      final clip = state.project.clips.single;
      state.setSpeed(clip.id, 1.5);
      await openAudioPanel(tester, state, FakeSilenceFinder(const []));
      await revealInAudioPanel(tester, find.text('Perfect Cuts'));
      expect(
        find.byKey(const ValueKey<String>('perfect-cuts-open')),
        findsNothing,
      );
    });
  });
}

// A SilenceFinder that always throws: the sheet's
// failure path, with words a test can recognise.
class _ThrowingSilenceFinder implements SilenceFinder {
  @override
  Future<List<SilenceRange>> find(
    String path, {
    required Duration start,
    required Duration duration,
  }) async {
    throw Exception('the file is gone');
  }
}
