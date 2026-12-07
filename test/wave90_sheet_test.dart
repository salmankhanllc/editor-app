// wave90_sheet_test.dart — WAVE 90's sheet and
// entry points, as widgets:
//   * the BATCH variant of the Make Clips sheet:
//     no Find, no moment list — one settings pass
//     (style, toggles, captions choice, clips per
//     video) that pops as a BatchClipSettings when
//     its Make button is tapped;
//   * the captions choice in the SINGLE flow: the
//     Centre chip persists into the session and
//     rides the render;
//   * the home's "Your downloads" list: the batch
//     tick mode, its count, and the road from the
//     ticks through the settings sheet to the batch
//     screen;
//   * the channel screen's batch mode over its
//     finished downloads.

import 'dart:io';

import 'package:editor/clipper/download_library.dart';
import 'package:editor/engine/batch_clip_queue.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/channel_screen.dart';
import 'package:editor/ui/clipper_screen.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A moment for the sheet flows (the wave 89 sheet
// fixture's shape).
ClipMoment sheetMoment() {
  return ClipMoment(
    start: const Duration(seconds: 600),
    end: const Duration(seconds: 630),
    peakAt: const Duration(seconds: 612),
    peakDb: -8,
    louderDb: 18,
    score: 88,
    segments: const [],
    title: 'the moment\u2019s own words',
  );
}

// An analysis carrying the one moment.
DirectClipAnalysis oneMoment() {
  return DirectClipAnalysis(
    moments: [sheetMoment()],
    speechFound: true,
    speechNote: null,
  );
}

// A batch video for the sheet.
BatchClipVideo batchVideo(String path, String title) {
  return BatchClipVideo(
    sourcePath: path,
    title: title,
    duration: const Duration(seconds: 300),
    width: 1920,
    height: 1080,
    author: 'Some Channel',
    viewCount: 5000,
  );
}

// The downloads record store, in memory.
class MemoryLibraryStore implements DownloadLibraryStore {
  MemoryLibraryStore(this.records);

  final List<DownloadRecord> records;
  final List<DownloadRecord> written = [];

  @override
  Future<List<DownloadRecord>> load() async => List.of(records);

  @override
  Future<void> record(DownloadRecord record) async {
    written.add(record);
  }
}

// The batch session store, in memory.
class MemoryBatchStore implements BatchClipSessionStore {
  BatchClipSession? session;

  @override
  Future<BatchClipSession?> load() async => session;

  @override
  Future<void> save(BatchClipSession session) async {
    this.session = session;
  }

  @override
  Future<void> clear() async {
    session = null;
  }
}

// Tall test surface, so a whole sheet stands on it
// (the wave 89 harness's habit).
void tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

// Lets a batch finish from inside a widget test:
// the queue lives in the test's fake-async zone
// while the fake renders land real file writes, so
// real time and frame pumps take turns until the
// batch's own memory shows every video done.
Future<void> letBatchFinish(
  WidgetTester tester,
  MemoryBatchStore store,
) async {
  for (var i = 0; i < 300; i++) {
    final session = store.session;
    if (session != null &&
        session.items.every(
          (item) => item.state == BatchClipItemState.done,
        )) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  fail('the batch never finished');
}

void main() {
  group('the batch sheet', () {
    testWidgets('one settings pass, popped whole', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave90_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir);
      BatchClipSettings? popped;
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    popped =
                        await showModalBottomSheet<BatchClipSettings>(
                      context: context,
                      isScrollControlled: true,
                      enableDrag: false,
                      builder: (_) => DirectClipsSheet.batch(
                        videos: [
                          batchVideo('/a.mp4', 'Video A'),
                          batchVideo('/b.mp4', 'Video B'),
                        ],
                        introText: 'Settings for every video.',
                        service: service,
                      ),
                    );
                    closed = true;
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

      // The batch face: its title, no Find, no
      // moment rows, the count choice and the Make
      // button counting the videos.
      expect(find.text('Batch Clips'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('direct-clips-find')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('direct-clips-row-0')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('direct-clips-batch-count-5')),
        findsOneWidget,
      );
      expect(
        find.text('Make clips from 2 videos'),
        findsOneWidget,
      );
      // The captions choice stands with its plain
      // fallback line.
      expect(
        find.byKey(const ValueKey('direct-clips-captions-centre')),
        findsOneWidget,
      );
      expect(
        find.textContaining('keeps its captions under the split'),
        findsOneWidget,
      );

      // The pass: Royal style, fact card on, end
      // card on (the videos carry an author, so it
      // stands awake), centre captions, five clips
      // per video.
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-style-royal')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-fact-card')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-end-card')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-captions-centre')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-batch-count-5')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-batch-make')),
      );
      await tester.pumpAndSettle();

      expect(closed, isTrue);
      expect(popped, isNotNull);
      expect(popped!.styleId, 'royal');
      expect(popped!.factCard, isTrue);
      expect(popped!.endCard, isTrue);
      expect(popped!.captionCentre, isTrue);
      expect(popped!.count, 5);
      expect(popped!.tightenPauses, isFalse);
      // Nothing was analysed or rendered: the sheet
      // only collects.
      expect(service.analyseAsks, isEmpty);
      expect(service.renderAsks, isEmpty);
    });

    testWidgets('the end card sleeps when no video names a channel '
        'and no kit stands', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave90_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showModalBottomSheet<BatchClipSettings>(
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
      // The end card's switch sleeps, saying why.
      final tile = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey('direct-clips-end-card')),
      );
      expect(tile.onChanged, isNull);
      expect(
        find.textContaining('no channel name'),
        findsOneWidget,
      );
    });
  });

  group('the single flow\u2019s captions choice', () {
    testWidgets('centre persists into the session and rides the '
        'render', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave90_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir, analysis: oneMoment());
      final store = FakeDirectClipSessionStore();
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
                      videoName: 'Big Jets of the World',
                      sourcePath: '/video.mp4',
                      sourceDuration: const Duration(seconds: 3600),
                      sourceWidth: 1920,
                      sourceHeight: 1080,
                      introText: 'Intro words.',
                      service: service,
                      sessionStore: store,
                      sourceAuthor: 'Aircraft Weekly',
                      useLabel: 'Save to Gallery',
                      closeOnUse: false,
                      onUseClip: (_) async {},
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

      // Standard stands chosen; centre is a tap away.
      final standard = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('direct-clips-captions-standard')),
      );
      expect(standard.selected, isTrue);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-captions-centre')),
      );
      await tester.pumpAndSettle();

      // Find: the session is written with the choice.
      await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
      await tester.pumpAndSettle();
      expect(store.session?.captionCentre, isTrue);

      // Make: the render is handed the centre place.
      await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
      await tester.pumpAndSettle();
      expect(service.renderCaptionPlacements, [
        DirectClipCaptionPlacement.centre,
      ]);
    });
  });

  group('the home\u2019s downloads list', () {
    testWidgets('tick mode runs the road to the batch screen',
        (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave90_home_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final library = MemoryLibraryStore([
        DownloadRecord(
          filePath: '/a.mp4',
          title: 'Video A',
          duration: const Duration(seconds: 300),
          width: 1920,
          height: 1080,
          author: 'Chan',
          landedAtMs: 2000,
        ),
        DownloadRecord(
          filePath: '/b.mp4',
          title: 'Video B',
          duration: const Duration(seconds: 240),
          width: 1280,
          height: 720,
          author: 'Chan',
          landedAtMs: 1000,
        ),
      ]);
      final service = FakeDirectClipService(
        dir,
        analyses: [oneMoment(), oneMoment()],
      );
      final batchStore = MemoryBatchStore();
      await tester.pumpWidget(
        MaterialApp(
          home: ClipperScreen(
            source: FakeClipperSource(dir),
            directClipService: service,
            directClipSessionStore: FakeDirectClipSessionStore(),
            embedded: true,
            downloadLibraryStore: library,
            batchSessionStore: batchStore,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The remembered downloads stand with their
      // own Make clips.
      expect(find.text('Your downloads'), findsOneWidget);
      expect(find.text('Video A'), findsOneWidget);
      expect(find.text('Video B'), findsOneWidget);

      // The tick mode: both ticked, the button
      // counts them.
      await tester.tap(
        find.byKey(const ValueKey('clipper-batch-mode')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('clipper-download-tick-0')),
      );
      await tester.tap(
        find.byKey(const ValueKey('clipper-download-tick-1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Make clips from 2 videos'), findsOneWidget);

      // The settings sheet, then the batch screen,
      // which runs both videos to done.
      await tester.tap(
        find.byKey(const ValueKey('clipper-batch-make')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Batch Clips'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-batch-make')),
      );
      await tester.pump();
      // The batch runs (real file writes under a
      // fake-async tree — see letBatchFinish).
      await letBatchFinish(tester, batchStore);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('batch-summary')),
        findsOneWidget,
      );
      expect(find.textContaining('Done — 1 clip made'), findsWidgets);
      expect(service.analyseAsks.map((a) => a.$1), ['/a.mp4', '/b.mp4']);
    });

    testWidgets('a waiting batch offers its resume row', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave90_home_');
      addTearDown(() => dir.deleteSync(recursive: true));
      // A batch store holding an unfinished batch.
      final batchStore = MemoryBatchStore()
        ..session = BatchClipSession(
          settings: const BatchClipSettings(styleId: 'classic', count: 1),
          items: [BatchClipItem(batchVideo('/a.mp4', 'Video A'))],
        );
      final service = FakeDirectClipService(dir, analyses: [oneMoment()]);
      await tester.pumpWidget(
        MaterialApp(
          home: ClipperScreen(
            source: FakeClipperSource(dir),
            directClipService: service,
            directClipSessionStore: FakeDirectClipSessionStore(),
            embedded: true,
            downloadLibraryStore: MemoryLibraryStore(const []),
            batchSessionStore: batchStore,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('clipper-batch-resume')),
        findsOneWidget,
      );
      // Resume: the restored batch screen stands,
      // waiting for its Carry on — nothing runs yet.
      await tester.tap(
        find.byKey(const ValueKey('clipper-batch-resume')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('batch-carry-on')),
        findsOneWidget,
      );
      expect(service.analyseAsks, isEmpty);
      // Carry on: the batch finishes (see
      // letBatchFinish for the real-time dance).
      await tester.tap(
        find.byKey(const ValueKey('batch-carry-on')),
      );
      await tester.pump();
      await letBatchFinish(tester, batchStore);
      await tester.pump();
      expect(find.textContaining('Done — 1 clip made'), findsWidgets);
    });
  });

  group('the channel screen\u2019s batch mode', () {
    testWidgets('finished downloads tick into a batch, and land in '
        'the home\u2019s record', (tester) async {
      tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave90_chan_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final library = MemoryLibraryStore([]);
      final batchStore = MemoryBatchStore();
      final service = FakeDirectClipService(
        dir,
        analyses: [oneMoment(), oneMoment()],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ChannelScreen(
            channelUrl: 'https://www.youtube.com/@FakeChannel',
            source: FakeClipperSource(dir),
            directClipService: service,
            directClipSessionStore: FakeDirectClipSessionStore(),
            embedded: true,
            downloadLibraryStore: library,
            batchSessionStore: batchStore,
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Download both ticked videos.
      await tester.tap(
        find.byKey(const ValueKey<String>('channel-download')),
      );
      // The fake downloads land in real time: pump
      // inside real async until the run reports
      // itself drained (the wave 86 harness's way).
      await tester.runAsync(() async {
        for (var i = 0; i < 160; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find.text('Downloaded 2 of 2').evaluate().isNotEmpty) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pump();
      expect(find.text('Downloaded 2 of 2'), findsOneWidget);
      // Both landings were written into the home's
      // record, under the channel's name.
      expect(library.written, hasLength(2));
      expect(
        library.written.map((r) => r.author),
        everyElement('Fake Channel'),
      );

      // The batch mode: tick both finished rows and
      // go through the settings sheet to the batch.
      await tester.tap(
        find.byKey(const ValueKey<String>('channel-batch-mode')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const ValueKey<String>('channel-batch-tick-chanvideo01'),
        ),
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('channel-batch-tick-chanvideo02'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Make clips from 2 videos'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('channel-batch-make')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Batch Clips'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-batch-make')),
      );
      await tester.pump();
      // The batch runs (see letBatchFinish for the
      // real-time dance).
      await letBatchFinish(tester, batchStore);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('batch-summary')),
        findsOneWidget,
      );
      expect(find.textContaining('Done — 1 clip made'), findsWidgets);
      expect(service.analyseAsks, hasLength(2));
    });
  });
}
