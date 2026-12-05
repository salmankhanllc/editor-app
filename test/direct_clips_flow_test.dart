// direct_clips_flow_test.dart — WAVE 80: the Make
// Clips sheet's flow, driven by the fake service.
//
// Proves the sheet's whole law: the list comes FIRST
// (nothing renders before a tick and the Make tap),
// titles start as the moment's own words and the
// user's edits are what get made, an unticked moment
// is never rendered, one render's failure stands on
// its row while the batch moves on, both Cancels stop
// their job with plain words, a loudness-only analysis
// is labelled as such, the count choice re-picks
// without a second listen, and a finished clip's Use
// hands the made clip to the caller (closing the
// sheet in the PlayCut home, marking the row in the
// editor home).

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/direct_clip_session.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A moment standing at [startSec] for 30 seconds, with
// speech (and its proposed title) or wordless.
ClipMoment momentAt(int startSec, {String title = '', bool speech = true}) {
  return ClipMoment(
    start: Duration(seconds: startSec),
    end: Duration(seconds: startSec + 30),
    peakAt: Duration(seconds: startSec + 10),
    peakDb: -10,
    louderDb: 20,
    score: 80,
    segments: speech
        ? [
            RecognizedSegment(
              text: title,
              start: Duration(seconds: startSec + 2),
              end: Duration(seconds: startSec + 12),
            ),
          ]
        : const [],
    title: title,
  );
}

// Three spoken moments, an hour of video apart from
// each other so the pick keeps them all.
DirectClipAnalysis threeMoments() {
  return DirectClipAnalysis(
    moments: [
      momentAt(100, title: 'the first big moment'),
      momentAt(1000, title: 'the second big moment'),
      momentAt(2000, title: 'the third big moment'),
    ],
    speechFound: true,
    speechNote: null,
  );
}

// Opens the sheet over a launcher button, the way both
// real homes open it (a modal sheet over the screen).
Future<void> openSheet(
  WidgetTester tester, {
  required FakeDirectClipService service,
  required bool closeOnUse,
  required void Function(MadeClip) onUse,
  DirectClipSessionStore? sessionStore,
  void Function(MadeClip)? onClipMade,
}) async {
  // A tall phone surface, so the whole sheet — list,
  // Make button and results — stands on screen at once
  // (the flow taps must land on visible widgets).
  tester.view.physicalSize = const Size(1080, 2800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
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
                  videoName: 'video.mp4',
                  sourcePath: '/video.mp4',
                  sourceDuration: const Duration(seconds: 3600),
                  sourceWidth: 1920,
                  sourceHeight: 1080,
                  introText: 'Intro words.',
                  service: service,
                  sessionStore: sessionStore,
                  onClipMade: onClipMade,
                  useLabel: closeOnUse ? 'Open in editor' : 'Add to project',
                  closeOnUse: closeOnUse,
                  onUseClip: (made) async => onUse(made),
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

// Taps Find and lets the canned analysis land.
Future<void> findMoments(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
  await tester.pumpAndSettle();
}

// Steps out of the fake-async zone (runAsync) and pumps
// while polling until [condition] holds — the flow
// tests' pattern, for flows that do real disk work
// (the fake service writes real files), which
// pumpAndSettle can outrun.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int tries = 160,
}) async {
  await tester.runAsync(() async {
    for (var i = 0; i < tries; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });
  await tester.pump();
}

// True when [finder] currently matches anything.
bool found(Finder finder) => finder.evaluate().isNotEmpty;

void main() {
  // The scratch folder the fake service writes into.
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dc_flow_test');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  testWidgets('find → list → edit → make → use, editor home',
      (tester) async {
    final service = FakeDirectClipService(dir, analysis: threeMoments());
    final used = <MadeClip>[];
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: used.add,
    );
    // The honesty line stands before anything runs.
    expect(find.textContaining('no AI picks them'), findsOneWidget);
    // Nothing renders before the list: no render asks.
    expect(service.renderAsks, isEmpty);

    await findMoments(tester);
    // The list stands: three rows, titles prefilled
    // with the moments' own words, the speech line
    // printed.
    expect(find.byKey(const ValueKey('direct-clips-row-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('direct-clips-row-2')), findsOneWidget);
    expect(
      find.text('Words were heard — each title below '
          'is the moment\u2019s own words.'),
      findsOneWidget,
    );
    final titleField = tester.widget<TextField>(
      find.byKey(const ValueKey('direct-clips-title-0')),
    );
    expect(titleField.controller!.text, 'the first big moment');
    // Still nothing rendered: the list waits for ticks.
    expect(service.renderAsks, isEmpty);

    // Untick the third moment; retitle the first.
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-tick-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-tick-2')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('direct-clips-title-0')),
      'My own title',
    );
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
    // Both renders do real disk work in the fake: wait
    // for the second result row rather than settling.
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey('direct-clips-result-1'))),
    );
    // Exactly the two ticked moments were made, with
    // the edited title on the first.
    expect(service.renderAsks, hasLength(2));
    expect(service.renderAsks[0].$2, 'My own title');
    expect(service.renderAsks[1].$2, 'the second big moment');
    // The results stand.
    expect(
        find.byKey(const ValueKey('direct-clips-result-0')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('direct-clips-result-1')), findsOneWidget);
    expect(find.text('My own title'), findsWidgets);

    // Use hands the made clip over and marks the row.
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-use-0')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-use-0')));
    await tester.pumpAndSettle();
    expect(used, hasLength(1));
    expect(used.single.title, 'My own title');
    expect(find.text('Added'), findsOneWidget);
    // The sheet stays open (the editor home).
    expect(find.byKey(const ValueKey('direct-clips-sheet')), findsOneWidget);
  });

  testWidgets('use closes the sheet in the PlayCut home', (tester) async {
    final service = FakeDirectClipService(dir, analysis: threeMoments());
    final used = <MadeClip>[];
    await openSheet(
      tester,
      service: service,
      closeOnUse: true,
      onUse: used.add,
    );
    await findMoments(tester);
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey('direct-clips-result-0'))),
    );
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-use-0')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-use-0')));
    await tester.pumpAndSettle();
    // The clip was handed over and the sheet closed.
    expect(used, hasLength(1));
    expect(find.byKey(const ValueKey('direct-clips-sheet')), findsNothing);
  });

  testWidgets('cancelling the analysis says so and changes nothing',
      (tester) async {
    final service = FakeDirectClipService(dir, hangAnalyse: true);
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
    );
    await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
    await tester.pump();
    // The progress and its Cancel stand.
    expect(
        find.byKey(const ValueKey('direct-clips-progress')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('direct-clips-cancel')));
    await tester.pumpAndSettle();
    // The brake reached the service; the stopped line
    // stands; no list was stood up.
    expect(service.cancelListeningCalls, 1);
    expect(find.text('Stopped — nothing was changed.'), findsOneWidget);
    expect(find.byKey(const ValueKey('direct-clips-row-0')), findsNothing);
  });

  testWidgets('one failed render stands on its row; the batch moves on',
      (tester) async {
    // The second moment's render is planted to fail.
    final service = FakeDirectClipService(
      dir,
      analysis: threeMoments(),
      failStarts: {const Duration(seconds: 1000)},
    );
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
    );
    await findMoments(tester);
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
    // The batch does real disk work in the fake: wait
    // for both landed results and the failure line —
    // the batch's own end state — rather than settling.
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey('direct-clips-result-1'))) &&
          found(find.textContaining('This clip could not be made:')),
    );
    // All three were attempted; two landed; the
    // failure's reason stands on its row.
    expect(service.renderAsks, hasLength(3));
    expect(
        find.byKey(const ValueKey('direct-clips-result-0')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('direct-clips-result-1')), findsOneWidget);
    expect(find.textContaining('This clip could not be made:'),
        findsOneWidget);
  });

  testWidgets('cancelling the batch keeps what was already made',
      (tester) async {
    final service = FakeDirectClipService(
      dir,
      analysis: threeMoments(),
      hangRender: true,
    );
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
    );
    await findMoments(tester);
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    await tester.pump();
    // The batch's progress and Cancel stand.
    expect(find.byKey(const ValueKey('direct-clips-make-progress')),
        findsOneWidget);
    await tester.tap(
        find.byKey(const ValueKey('direct-clips-cancel-make')));
    await tester.pumpAndSettle();
    expect(service.cancelRunCalls, 1);
    expect(
      find.text('Stopped — the clips already made are yours to keep.'),
      findsOneWidget,
    );
  });

  testWidgets('nothing ticked: the Make tap says so, renders nothing',
      (tester) async {
    final service = FakeDirectClipService(dir, analysis: threeMoments());
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
    );
    await findMoments(tester);
    // Untick everything.
    for (var i = 0; i < 3; i++) {
      await tester.ensureVisible(
          find.byKey(ValueKey('direct-clips-tick-$i')));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey('direct-clips-tick-$i')));
      await tester.pump();
    }
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    expect(find.text('Tick at least one moment to make its clip.'),
        findsOneWidget);
    expect(service.renderAsks, isEmpty);
  });

  testWidgets('the count choice re-picks without a second listen',
      (tester) async {
    // Six moments on offer.
    final service = FakeDirectClipService(
      dir,
      analysis: DirectClipAnalysis(
        moments: [
          for (var i = 0; i < 6; i++)
            momentAt(100 + i * 500, title: 'moment number $i'),
        ],
        speechFound: true,
        speechNote: null,
      ),
    );
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
    );
    await findMoments(tester);
    // The default count lists three.
    expect(find.byKey(const ValueKey('direct-clips-row-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('direct-clips-row-3')), findsNothing);
    // Choosing five re-picks from the same analysis.
    await tester.tap(find.byKey(const ValueKey('direct-clips-count-5')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('direct-clips-row-4')), findsOneWidget);
    expect(service.analyseAsks, hasLength(1));
  });

  testWidgets('a loudness-only analysis is labelled as such',
      (tester) async {
    final service = FakeDirectClipService(
      dir,
      analysis: DirectClipAnalysis(
        moments: [momentAt(100, speech: false)],
        speechFound: false,
        speechNote: 'No words could be heard in this video, '
            'so these moments are picked from loudness alone.',
      ),
    );
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
    );
    await findMoments(tester);
    // The note stands over the list, and the wordless
    // row wears its own label and title hint.
    expect(
      find.text('No words could be heard in this video, '
          'so these moments are picked from loudness alone.'),
      findsOneWidget,
    );
    expect(
      find.text('No words heard here — picked from loudness alone.'),
      findsOneWidget,
    );
  });

  testWidgets('a Tier 2 list wears the evenly-loud note', (tester) async {
    // Wave 81: the list came from the loudest-parts
    // fallback, and the sheet says so in the open, next
    // to the speech story.
    final service = FakeDirectClipService(
      dir,
      analysis: DirectClipAnalysis(
        moments: [momentAt(100, speech: false)],
        speechFound: false,
        speechNote: 'No words could be heard in this video, '
            'so these moments are picked from loudness alone.',
        evenlyLoud: true,
      ),
    );
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
    );
    await findMoments(tester);
    expect(
      find.byKey(const ValueKey('direct-clips-tier-note')),
      findsOneWidget,
    );
    expect(
      find.text('This video is evenly loud, so these are '
          'simply its loudest parts.'),
      findsOneWidget,
    );
    // The row still stands, with its loudness-only label.
    expect(find.byKey(const ValueKey('direct-clips-row-0')), findsOneWidget);
  });

  testWidgets('a fresh Find clears the old answer while it runs',
      (tester) async {
    // Wave 81's second phone failure: a re-run left the
    // previous attempt's "No loud moments" verdict on
    // screen under the running progress. The first Find
    // lands an EMPTY analysis (its verdict and speech
    // note standing); the second Find hangs in flight.
    final service = FakeDirectClipService(
      dir,
      analyses: [
        const DirectClipAnalysis(
          moments: [],
          speechFound: false,
          speechNote: 'No words could be heard in this '
              'video, so these moments are picked from '
              'loudness alone.',
        ),
      ],
      hangAnalyseCalls: {2},
    );
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
    );
    // The first Find: the empty verdict lands, with its
    // speech note above it.
    await findMoments(tester);
    expect(
      find.textContaining('No loud moments stand out'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('direct-clips-speech-note')),
      findsOneWidget,
    );
    // The second Find starts — and the old answer is
    // GONE while the new listening runs: no verdict, no
    // note, only the progress and its stage.
    await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('direct-clips-progress')),
      findsOneWidget,
    );
    expect(find.textContaining('No loud moments stand out'), findsNothing);
    expect(
      find.byKey(const ValueKey('direct-clips-speech-note')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('direct-clips-row-0')), findsNothing);
    // A further tap while it runs starts nothing: the
    // analyses never pile up.
    await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
    await tester.pump();
    expect(service.analyseAsks, hasLength(2));
    // Cancel ends it with the stopped line — and the
    // stale verdict does not come back.
    await tester.tap(find.byKey(const ValueKey('direct-clips-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Stopped — nothing was changed.'), findsOneWidget);
    expect(find.textContaining('No loud moments stand out'), findsNothing);
  });

  testWidgets('an analysis failure shows its own words', (tester) async {
    final service = FakeDirectClipService(
      dir,
      analysisFailure: const DirectClipException(
        'This video has no length to look through.',
      ),
    );
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
    );
    await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('direct-clips-error')),
      findsOneWidget,
    );
    expect(find.text('This video has no length to look through.'),
        findsOneWidget);
  });

  testWidgets('the step log is written at each step of a made clip',
      (tester) async {
    // Wave 82: the log is the crash evidence — it must
    // hear the analysis land, the batch start, every
    // render stage of the clip, its saving, and the
    // batch's own end line, in order.
    final store = FakeDirectClipSessionStore();
    final service = FakeDirectClipService(
      dir,
      analysis: DirectClipAnalysis(
        moments: [momentAt(100, title: 'the only big moment')],
        speechFound: true,
        speechNote: null,
      ),
    );
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
      sessionStore: store,
    );
    await findMoments(tester);
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
    await pumpUntil(
      tester,
      () => store.logLines.contains('batch finished'),
    );
    expect(
      store.logLines,
      containsAllInOrder([
        'analysis started',
        'analysis done',
        'batch started: 1',
        'clip 1 of 1: working',
        'clip 1 of 1: face',
        'clip 1 of 1: draw',
        'clip 1 of 1: make',
        'clip 1 of 1: finishing',
        'clip 1 of 1: saved',
        'batch finished',
      ]),
    );
    // The session holds the finished clip too.
    expect(store.session, isNotNull);
    expect(store.session!.made, hasLength(1));
    expect(store.session!.made.single.clip.title, 'the only big moment');
  });

  testWidgets('clip 1 stands in the session while clip 2 is still making',
      (tester) async {
    // Wave 82's phone shape, in the PlayCut home: the
    // batch dies (here: hangs) on the SECOND render —
    // the first clip must already be written down, in
    // the session and on screen, not held in memory
    // until the batch ends.
    final store = FakeDirectClipSessionStore();
    final service = FakeDirectClipService(
      dir,
      analysis: threeMoments(),
      hangRenderCalls: {2},
    );
    await openSheet(
      tester,
      service: service,
      closeOnUse: true,
      onUse: (_) {},
      sessionStore: store,
    );
    await findMoments(tester);
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
    await pumpUntil(
      tester,
      () => store.session != null &&
          store.session!.made.length == 1 &&
          store.logLines.contains('clip 1 of 3: saved'),
    );
    // The first clip stands: in the session, in the
    // results, and its file is real.
    expect(store.session!.made.single.momentStartMs, 100000);
    expect(store.session!.made.single.clip.title, 'the first big moment');
    expect(File(store.session!.made.single.clip.filePath).existsSync(),
        isTrue);
    expect(
        find.byKey(const ValueKey('direct-clips-result-0')), findsOneWidget);
    // The log's last word so far is the second clip's
    // start — exactly where an interruption would stop.
    expect(store.logLines.last, 'clip 2 of 3: working');
    // Stop the batch cleanly for the test's end.
    await tester.tap(find.byKey(const ValueKey('direct-clips-cancel-make')));
    await tester.pumpAndSettle();
    expect(store.logLines.last, 'batch stopped');
    expect(store.session!.made, hasLength(1));
  });

  testWidgets('reopening after an interruption restores and carries on',
      (tester) async {
    // Wave 82: a previous visit made clip 1, then died
    // while drawing clip 2. Its session and its
    // dangling log are seeded; the reopened sheet must
    // stand the made clip up, say where it stopped,
    // keep the rest ticked — and Make must make ONLY
    // the rest.
    final madeFile = File('${dir.path}/dc_made_1.mp4');
    // Written SYNCHRONOUSLY: inside a test body the
    // fake-async zone never completes a real IO future,
    // so an awaited write here would hang the test
    // forever (the wave-82 lesson, learned the hard way).
    madeFile.writeAsBytesSync(const [1, 2, 3]);
    final store = FakeDirectClipSessionStore(
      session: DirectClipSession(
        sourcePath: '/video.mp4',
        sourceDurationMs: 3600000,
        sourceWidth: 1920,
        sourceHeight: 1080,
        languageTag: 'en',
        analysis: threeMoments(),
        count: 3,
        tickedStartsMs: {100000, 1000000, 2000000},
        titles: const {},
        made: [
          DirectClipMadeEntry(
            momentStartMs: 100000,
            clip: MadeClip(
              filePath: madeFile.path,
              title: 'the first big moment',
              duration: const Duration(seconds: 30),
              width: 1080,
              height: 1920,
              hasAudio: true,
              faceLayout: false,
            ),
            used: false,
          ),
        ],
      ),
      logLines: [
        'analysis started',
        'analysis done',
        'batch started: 3',
        'clip 1 of 3: working',
        'clip 1 of 3: face',
        'clip 1 of 3: saved',
        'clip 2 of 3: working',
        'clip 2 of 3: draw',
      ],
    );
    final service = FakeDirectClipService(dir, analysis: threeMoments());
    await openSheet(
      tester,
      service: service,
      closeOnUse: true,
      onUse: (_) {},
      sessionStore: store,
    );
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey('direct-clips-recovery'))),
    );
    // The recovery line names the step and the clip,
    // and tells the truth about what stands.
    expect(
      find.text('Last time, making clips stopped while '
          'drawing the title and captions for clip 2 of 3. '
          'The finished clip is saved below — the rest are '
          'still ticked, so tap Make to carry on.'),
      findsOneWidget,
    );
    // The made clip stands in the results; the list
    // stands without any new Find; only the rest wait.
    expect(
        find.byKey(const ValueKey('direct-clips-result-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('direct-clips-row-2')), findsOneWidget);
    expect(find.text('Make 2 clips'), findsOneWidget);
    expect(service.analyseAsks, isEmpty);
    // Carrying on makes only the two remaining moments.
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey('direct-clips-result-2'))),
    );
    expect(service.renderAsks, hasLength(2));
    expect(service.renderAsks[0].$1.start, const Duration(seconds: 1000));
    expect(service.renderAsks[1].$1.start, const Duration(seconds: 2000));
    expect(store.session!.made, hasLength(3));
  });

  testWidgets('a failed face reading prints its note once, clips still land',
      (tester) async {
    // Wave 82: every clip's face reading failed — the
    // batch still lands all three full-frame clips,
    // and the sheet says why, once.
    final service = FakeDirectClipService(
      dir,
      analysis: threeMoments(),
      faceCheckFailedStarts: {
        const Duration(seconds: 100),
        const Duration(seconds: 1000),
        const Duration(seconds: 2000),
      },
    );
    await openSheet(
      tester,
      service: service,
      closeOnUse: false,
      onUse: (_) {},
      sessionStore: FakeDirectClipSessionStore(),
    );
    await findMoments(tester);
    await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-make')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey('direct-clips-result-2'))),
    );
    expect(service.renderAsks, hasLength(3));
    expect(
      find.byKey(const ValueKey('direct-clips-face-note')),
      findsOneWidget,
    );
    expect(
      find.text('The face reader could not run on this phone, so '
          'these clips are framed on the full picture.'),
      findsOneWidget,
    );
  });
}
