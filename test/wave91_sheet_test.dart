// wave91_sheet_test.dart — WAVE 91 in the Make
// Clips sheet, as widgets:
//   * the Layout choice: its chips, its honest
//     lines (Auto's, Follow's, and the zoom-style
//     refusal), the choice riding the render and
//     persisting into the session, and its place in
//     the batch variant's settings;
//   * the Follow fallback note: a clip that was
//     not follow-framed under the Follow choice
//     says so on the sheet;
//   * Find a topic: the section standing on an
//     analysis, a search's match rows (time +
//     spoken line), a tap making the centred clip
//     through the standing path, the no-match line,
//     and the no-words explanation standing in
//     place of the field;
//   * "Captions (.srt)" on a result row: a clip
//     with words exports through the seam and says
//     so; a clip without words explains instead.

import 'dart:io';

import 'package:editor/engine/batch_clip_queue.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Tall test surface, so a whole sheet stands on it
// (the wave 89 harness's habit).
void tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

// One moment for the sheet flows.
ClipMoment sheetMoment({int startSeconds = 600}) {
  return ClipMoment(
    start: Duration(seconds: startSeconds),
    end: Duration(seconds: startSeconds + 30),
    peakAt: Duration(seconds: startSeconds + 12),
    peakDb: -8,
    louderDb: 18,
    score: 88,
    segments: const [],
    title: 'the moment\u2019s own words',
  );
}

// The topic fixture's sentence: seven words, one
// second apart, standing at 280–287.
RecognizedSegment harbourSentence() {
  const words = [
    'the',
    'harbour',
    'lights',
    'were',
    'fading',
    'fast',
    'tonight',
  ];
  return RecognizedSegment(
    text: words.join(' '),
    start: const Duration(seconds: 280),
    end: const Duration(seconds: 287),
    words: [
      for (var i = 0; i < words.length; i++)
        RecognizedWord(
          word: words[i],
          start: Duration(seconds: 280 + i),
          end: Duration(seconds: 281 + i),
        ),
    ],
  );
}

// An analysis carrying [moments] and the topic
// sentence as its full recognised words.
DirectClipAnalysis analysisWith({
  List<ClipMoment>? moments,
  bool withWords = true,
}) {
  return DirectClipAnalysis(
    moments: moments ?? [sheetMoment()],
    speechFound: withWords,
    speechNote: withWords
        ? null
        : 'No words could be heard in this video, so '
              'these moments are picked from loudness alone.',
    segments: withWords ? [harbourSentence()] : const [],
  );
}

// Opens the single-flow sheet over a button and
// answers the service (the wave 90 harness's
// shape).
Future<void> openSheet(
  WidgetTester tester, {
  required FakeDirectClipService service,
  FakeDirectClipSessionStore? store,
  FakeClipSrtExporter? srtExporter,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                enableDrag: false,
                builder: (_) => DirectClipsSheet(
                  videoName: 'Harbour Stories',
                  sourcePath: '/video.mp4',
                  sourceDuration: const Duration(seconds: 3600),
                  sourceWidth: 1920,
                  sourceHeight: 1080,
                  introText: 'Intro words.',
                  service: service,
                  sessionStore: store,
                  srtExporter: srtExporter,
                  sourceAuthor: 'Harbour Channel',
                  useLabel: 'Use',
                  onUseClip: (_) async {},
                  closeOnUse: false,
                ),
              ),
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

// Runs the sheet's Find and lets the analysis land.
Future<void> runFind(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
  await tester.pumpAndSettle();
}

// Lets real async work (the fake renders' real file
// writes) land from inside a widget test: real time
// and frame pumps take turns until [condition]
// stands — the batch harness's letBatchFinish
// habit, for the single sheet's makes.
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

void main() {
  group('the Layout choice', () {
    testWidgets('chips stand, the line follows the choice, and the '
        'choice rides the render and the session', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave91_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir, analysis: analysisWith());
      final store = FakeDirectClipSessionStore();
      await openSheet(tester, service: service, store: store);
      // Auto stands first, with its line.
      expect(
        find.textContaining('Auto: a face standing in the moment'),
        findsOneWidget,
      );
      // Follow face: its own honest line.
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-layout-follow')),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('The frame follows the main face'),
        findsOneWidget,
      );
      // Find, then Make: the render is handed the
      // choice, and the session keeps it.
      await runFind(tester);
      await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
      await tester.pumpAndSettle();
      expect(service.renderLayoutChoices, [
        DirectClipLayoutChoice.followFace,
      ]);
      expect(store.session?.layoutChoice, 'followFace');
      // The clip WAS followed (the fake's standing
      // answer under Follow): no fallback note.
      expect(
        find.byKey(const ValueKey('direct-clips-follow-note')),
        findsNothing,
      );
    });

    testWidgets('a zoom style\u2019s line refuses the follow in the open',
        (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave91_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir, analysis: analysisWith());
      await openSheet(tester, service: service);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-layout-follow')),
      );
      await tester.pumpAndSettle();
      // Pick Impact (a zoom style) from the style
      // rows: the layout line now states the refusal.
      await tester.tap(find.text('Impact'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Follow face cannot ride with a zoom'),
        findsOneWidget,
      );
    });

    testWidgets('the fallback note stands when a clip was not followed',
        (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave91_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      // The moment's clip reports it was NOT
      // follow-framed (no face could be followed).
      final service = FakeDirectClipService(
        dir,
        analysis: analysisWith(),
        unfollowedStarts: {const Duration(seconds: 600)},
      );
      await openSheet(tester, service: service);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-layout-follow')),
      );
      await tester.pumpAndSettle();
      await runFind(tester);
      await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
      await settleWhen(
        tester,
        () => find
            .byKey(const ValueKey('direct-clips-follow-note'))
            .evaluate()
            .isNotEmpty,
        'the follow fallback note',
      );
      expect(
        find.textContaining('No face could be followed in this video'),
        findsOneWidget,
      );
    });

    testWidgets('the batch sheet pops the layout choice with its '
        'settings', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave91_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir);
      BatchClipSettings? popped;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    popped = await showModalBottomSheet<BatchClipSettings>(
                      context: context,
                      isScrollControlled: true,
                      enableDrag: false,
                      builder: (_) => DirectClipsSheet.batch(
                        videos: const [
                          BatchClipVideo(
                            sourcePath: '/a.mp4',
                            title: 'Video A',
                            duration: Duration(seconds: 300),
                            width: 1920,
                            height: 1080,
                          ),
                        ],
                        introText: 'Settings for every video.',
                        service: service,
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
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-layout-follow')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-batch-make')),
      );
      await tester.pumpAndSettle();
      expect(popped, isNotNull);
      expect(popped!.layoutChoice, 'followFace');
      expect(popped!.layout, DirectClipLayoutChoice.followFace);
    });
  });

  group('Find a topic', () {
    testWidgets('a search lists matches with time and line; a tap '
        'makes the centred clip', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave91_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir, analysis: analysisWith());
      await openSheet(tester, service: service);
      await runFind(tester);
      // The section stands, saying what it does.
      expect(find.text('Find a topic'), findsOneWidget);
      expect(
        find.text('Finds where a word or phrase is spoken.'),
        findsOneWidget,
      );
      // Search "harbour": one match, its line the
      // whole sentence, its time the word's own.
      await tester.enterText(
        find.byKey(const ValueKey('direct-clips-topic-field')),
        'harbour',
      );
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-topic-find')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('direct-clips-topic-match-0')),
        findsOneWidget,
      );
      expect(
        find.text('the harbour lights were fading fast tonight'),
        findsWidgets,
      );
      // Tap the match: one render, of the moment
      // shaped around it — centred on the match's
      // middle (281.5 s): 10 s before, 20 s after.
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-topic-match-0')),
      );
      await settleWhen(
        tester,
        () => find.text('Your clips').evaluate().isNotEmpty,
        'the topic clip in the results',
      );
      expect(service.renderAsks, hasLength(1));
      final made = service.renderAsks.single.$1;
      expect(made.start, const Duration(milliseconds: 271500));
      expect(made.end, const Duration(milliseconds: 301500));
      // The clip stands in the results like any other.
      expect(find.text('Your clips'), findsOneWidget);
    });

    testWidgets('no match says so plainly', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave91_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir, analysis: analysisWith());
      await openSheet(tester, service: service);
      await runFind(tester);
      await tester.enterText(
        find.byKey(const ValueKey('direct-clips-topic-field')),
        'zeppelin',
      );
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-topic-find')),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No match for'),
        findsOneWidget,
      );
      expect(service.renderAsks, isEmpty);
    });

    testWidgets('no words: the explanation stands in place of the field',
        (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave91_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(
        dir,
        analysis: analysisWith(withWords: false),
      );
      await openSheet(tester, service: service);
      await runFind(tester);
      // The section stands with its explanation and
      // the analysis's own speech note — and no
      // field that could only answer "no match".
      expect(
        find.byKey(const ValueKey('direct-clips-topic-nowords')),
        findsOneWidget,
      );
      expect(
        find.textContaining('No words could be heard in this video'),
        findsWidgets,
      );
      expect(
        find.byKey(const ValueKey('direct-clips-topic-field')),
        findsNothing,
      );
    });
  });

  group('Captions (.srt)', () {
    testWidgets('a clip with words exports; a clip without explains',
        (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave91_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      // Two moments: the first's clip carries the
      // canned SRT, the second's carries none.
      final service = FakeDirectClipService(
        dir,
        analysis: analysisWith(
          moments: [sheetMoment(), sheetMoment(startSeconds: 900)],
        ),
        srtStarts: {const Duration(seconds: 600)},
      );
      final exporter = FakeClipSrtExporter();
      await openSheet(tester, service: service, srtExporter: exporter);
      await runFind(tester);
      await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
      await settleWhen(
        tester,
        () =>
            service.renderAsks.length == 2 &&
            find
                .byKey(const ValueKey('direct-clips-srt-1'))
                .evaluate()
                .isNotEmpty,
        'both clips in the results',
      );
      expect(service.renderAsks, hasLength(2));
      // The first clip's button exports through the
      // seam, and the sheet says so.
      await tester.tap(find.byKey(const ValueKey('direct-clips-srt-0')));
      await tester.pumpAndSettle();
      expect(exporter.asks, hasLength(1));
      expect(exporter.asks.single.captionsSrt, fakeSrtText);
      expect(
        find.textContaining('The caption file is ready'),
        findsOneWidget,
      );
      // The second clip's button explains instead —
      // and nothing more is exported.
      await tester.tap(find.byKey(const ValueKey('direct-clips-srt-1')));
      await tester.pumpAndSettle();
      expect(exporter.asks, hasLength(1));
      expect(
        find.textContaining('no caption words to save'),
        findsOneWidget,
      );
    });
  });
}
