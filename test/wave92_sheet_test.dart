// wave92_sheet_test.dart — WAVE 92 in the Make
// Clips sheet, over the fake service + fake AI:
//   * no key → the engine choice and the Meaning
//     mode never render (the sheet is exactly the
//     pre-wave sheet — the AI-off fence);
//   * with a key: "Moments found by" stands; an AI
//     pick lands with the "Moments by AI" header,
//     the drop count, and the AI's titles, and its
//     moments render through the standing path;
//   * an AI failure shows its own message and the
//     offered fallback — the phone list does NOT
//     appear until the user taps it (no silent
//     switch);
//   * the topic search's Meaning mode: the AI's
//     moments stand as rows and a tap renders one;
//     its failure offers the Words mode.

import 'dart:io';

import 'package:editor/engine/ai_moments.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// The view tall enough for the whole sheet (the
// wave 91 harness's shape).
void tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

// Sixty one-second words, 100–160 s: "w100"…"w159".
RecognizedSegment wordSegment() {
  final words = [
    for (var i = 0; i < 60; i++)
      RecognizedWord(
        word: 'w${100 + i}',
        start: Duration(seconds: 100 + i),
        end: Duration(seconds: 101 + i),
      ),
  ];
  return RecognizedSegment(
    text: words.map((w) => w.word).join(' '),
    start: const Duration(seconds: 100),
    end: const Duration(seconds: 160),
    words: words,
  );
}

// The analysis the fake service answers with: one
// phone moment (600–630) and the word segment.
DirectClipAnalysis sheetAnalysis() {
  return DirectClipAnalysis(
    moments: [
      ClipMoment(
        start: const Duration(seconds: 600),
        end: const Duration(seconds: 630),
        peakAt: const Duration(seconds: 612),
        peakDb: -8,
        louderDb: 18,
        score: 88,
        segments: const [],
        title: 'the phone moment',
      ),
    ],
    speechFound: true,
    speechNote: null,
    segments: [wordSegment()],
  );
}

// Opens the sheet as a pushed page (the wave 91
// harness's shape), with the AI doors the test
// names (none = the no-key sheet).
Future<void> openSheet(
  WidgetTester tester, {
  required FakeDirectClipService service,
  MomentAi? ai,
  String aiApiKey = '',
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => DirectClipsSheet(
                    videoName: 'Harbour Stories',
                    sourcePath: '/video.mp4',
                    sourceDuration: const Duration(seconds: 3600),
                    sourceWidth: 1920,
                    sourceHeight: 1080,
                    introText: 'Make clips from this video.',
                    service: service,
                    sessionStore: FakeDirectClipSessionStore(),
                    sourceAuthor: 'Harbour Channel',
                    useLabel: 'Use',
                    onUseClip: (_) async {},
                    closeOnUse: false,
                    ai: ai,
                    aiApiKey: aiApiKey,
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

// Runs Find and lets the analysis (and any AI
// call over it) land.
Future<void> runFind(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
  await tester.pumpAndSettle();
}

// Lets real async work (the fake renders' real
// file writes) land from inside a widget test —
// the wave 91 harness's settleWhen.
Future<void> settleWhen(
  WidgetTester tester,
  bool Function() condition,
  String what,
) async {
  for (var i = 0; i < 300; i++) {
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  fail('never settled: $what');
}

// The title standing in moment row [i]'s field.
String rowTitle(WidgetTester tester, int i) {
  final field = tester.widget<TextField>(
    find.byKey(ValueKey('direct-clips-title-$i')),
  );
  return field.controller?.text ?? '';
}

void main() {
  group('no key: the pre-wave sheet', () {
    testWidgets('no engine choice, no Meaning mode', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave92_nokey_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir, analysis: sheetAnalysis());
      await openSheet(tester, service: service);
      await runFind(tester);
      expect(
        find.byKey(const ValueKey('direct-clips-engine-ai')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('direct-clips-moments-by')),
        findsOneWidget,
      );
      expect(find.text('Moments by phone'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('direct-clips-topic-mode-ai')),
        findsNothing,
      );
      // The phone list stands as always.
      expect(rowTitle(tester, 0), 'the phone moment');
    });
  });

  group('with a key', () {
    testWidgets(
        'the AI pick lands: header, drop count, titles, and the '
        'render path takes its moments', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave92_pick_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir, analysis: sheetAnalysis());
      final ai = FakeMomentAi()
        ..pickOutcome = const AiPickOutcome(
          moments: [
            AiPickedMoment(
              start: Duration(seconds: 100),
              end: Duration(seconds: 140),
              title: 'The AI story',
            ),
          ],
          dropped: 2,
        );
      await openSheet(tester, service: service, ai: ai, aiApiKey: 'KEY');
      // The engine choice stands, Phone picked.
      expect(
        find.byKey(const ValueKey('direct-clips-engine-ai')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-engine-ai')),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Only the words are sent to Google'),
        findsOneWidget,
      );
      await runFind(tester);
      // The AI was asked once, for the standing
      // count, over the analysis's segments.
      expect(ai.pickAsks, hasLength(1));
      expect(ai.pickAsks.single.segments, 1);
      // The header tells the truth, the drops are
      // counted out loud, and the row wears the
      // AI's title.
      expect(find.text('Moments by AI'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('direct-clips-ai-dropped')),
        findsOneWidget,
      );
      expect(find.textContaining('also suggested 2 moments'), findsOneWidget);
      expect(rowTitle(tester, 0), 'The AI story');
      // Make: the AI's window renders through the
      // standing path.
      await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
      await settleWhen(
        tester,
        () => service.renderAsks.isNotEmpty,
        'the AI moment\u2019s render',
      );
      expect(service.renderAsks, hasLength(1));
      expect(
        service.renderAsks.single.$1.start,
        const Duration(seconds: 100),
      );
      expect(
        service.renderAsks.single.$1.end,
        const Duration(seconds: 140),
      );
    });

    testWidgets(
        'an AI failure: its message + the offered fallback, and NO '
        'silent switch', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave92_fail_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir, analysis: sheetAnalysis());
      final ai = FakeMomentAi()
        ..pickError = const AiException(AiFailureKind.quota);
      await openSheet(tester, service: service, ai: ai, aiApiKey: 'KEY');
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-engine-ai')),
      );
      await tester.pumpAndSettle();
      await runFind(tester);
      // The quota message stands with the fallback
      // offer — and the phone list does NOT.
      expect(
        find.byKey(const ValueKey('direct-clips-ai-error')),
        findsOneWidget,
      );
      expect(find.textContaining('free limit'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('direct-clips-row-0')),
        findsNothing,
      );
      // The user chooses the fallback: the phone
      // list stands, honestly labelled.
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-ai-fallback')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Moments by phone'), findsOneWidget);
      expect(rowTitle(tester, 0), 'the phone moment');
    });
  });

  group('the topic search\u2019s Meaning mode', () {
    testWidgets('the AI\u2019s moments stand as rows; a tap renders one',
        (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave92_topic_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir, analysis: sheetAnalysis());
      final ai = FakeMomentAi()
        ..topicOutcome = const AiPickOutcome(
          moments: [
            AiPickedMoment(
              start: Duration(seconds: 100),
              end: Duration(seconds: 140),
              title: 'About the business',
            ),
          ],
          dropped: 0,
        );
      await openSheet(tester, service: service, ai: ai, aiApiKey: 'KEY');
      await runFind(tester);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-topic-mode-ai')),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Describe a podcast topic'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('direct-clips-topic-field')),
        'his first business',
      );
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-topic-find')),
      );
      await tester.pumpAndSettle();
      expect(ai.topicAsks, ['his first business']);
      expect(
        find.byKey(const ValueKey('direct-clips-topic-ai-match-0')),
        findsOneWidget,
      );
      // The row's line is the window's own words.
      expect(find.textContaining('w100 w101'), findsOneWidget);
      // Tap: the AI's window renders as-is.
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-topic-ai-match-0')),
      );
      await settleWhen(
        tester,
        () => service.renderAsks.isNotEmpty,
        'the topic clip\u2019s render',
      );
      expect(service.renderAsks, hasLength(1));
      expect(
        service.renderAsks.single.$1.start,
        const Duration(seconds: 100),
      );
      expect(
        service.renderAsks.single.$1.end,
        const Duration(seconds: 140),
      );
    });

    testWidgets('a Meaning failure offers the Words mode', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave92_tfail_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir, analysis: sheetAnalysis());
      final ai = FakeMomentAi()
        ..topicError = const AiException(AiFailureKind.network);
      await openSheet(tester, service: service, ai: ai, aiApiKey: 'KEY');
      await runFind(tester);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-topic-mode-ai')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('direct-clips-topic-field')),
        'anything',
      );
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-topic-find')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('direct-clips-topic-ai-error')),
        findsOneWidget,
      );
      expect(find.textContaining('could not be reached'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-topic-ai-fallback')),
      );
      await tester.pumpAndSettle();
      // Back in Words mode: the keyword line stands.
      expect(
        find.text('Finds where a word or phrase is spoken.'),
        findsOneWidget,
      );
    });
  });
}
