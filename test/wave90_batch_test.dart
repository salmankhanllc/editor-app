// wave90_batch_test.dart — WAVE 90's Batch Clips
// engine: the queue that runs the single flow per
// video, strictly one at a time, under ONE settings
// pass.
//
// Proved here, over the fake service:
//   * the order is the list's order, and no two
//     videos are ever worked at once;
//   * the settings pass lands IDENTICALLY on every
//     video (style, every toggle, the captions
//     placement), while each video's own facts
//     (title, author, views) ride its own renders;
//   * a video with no moments says so on its row
//     ("No moments found in this one") and the batch
//     moves on; a video whose analysis fails fails
//     alone, with the reason's own words; a render
//     failure costs that clip, not the video — and
//     costs the video only when nothing landed;
//   * cancel per video (waiting / finding / making)
//     and cancel-all brake through the service's own
//     brakes, and the batch carries on past a
//     cancelled video;
//   * the batch's memory round-trips: a batch left
//     mid-work (a render hanging, as a closed app
//     leaves it) restores with its finished clips
//     standing, its interrupted work waiting, and a
//     resumed run SKIPS the moments already made;
//   * a retry re-runs a failed video; a used-mark
//     lands in both memories (the batch's and the
//     video's own session);
//   * the downloads record: upsert by file, newest
//     first, gone files pruned on load.

import 'dart:async';
import 'dart:io';

import 'package:editor/clipper/download_library.dart';
import 'package:editor/engine/batch_clip_queue.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/direct_clip_session.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A moment at [startSec], twenty seconds long, its
// own proposed title riding it (the batch's titles
// are the moments' own words).
ClipMoment momentAt(int startSec, {int score = 90}) {
  return ClipMoment(
    start: Duration(seconds: startSec),
    end: Duration(seconds: startSec + 20),
    peakAt: Duration(seconds: startSec + 5),
    peakDb: -6,
    louderDb: 20,
    score: score,
    segments: const [],
    title: 'moment at $startSec',
  );
}

// An analysis carrying [moments].
DirectClipAnalysis analysisOf(List<ClipMoment> moments) {
  return DirectClipAnalysis(
    moments: moments,
    speechFound: false,
    speechNote: null,
  );
}

// A batch video with its own facts.
BatchClipVideo video(String path, String title, {int? viewCount}) {
  return BatchClipVideo(
    sourcePath: path,
    title: title,
    duration: const Duration(seconds: 300),
    width: 1920,
    height: 1080,
    author: 'Author of $title',
    viewCount: viewCount,
  );
}

// The batch's own store, in memory: the last saved
// session stands for load() to answer.
class MemoryBatchStore implements BatchClipSessionStore {
  BatchClipSession? session;
  int saves = 0;

  @override
  Future<BatchClipSession?> load() async => session;

  @override
  Future<void> save(BatchClipSession session) async {
    saves++;
    this.session = session;
  }

  @override
  Future<void> clear() async {
    session = null;
  }
}

// A service that fails the ANALYSIS of chosen paths
// (the stock fake's failure is global; a batch test
// needs it per video) and delegates everything else
// to the stock fake.
class AnalyseFailService implements DirectClipService {
  AnalyseFailService(this.inner, {required this.failPaths});

  final FakeDirectClipService inner;
  final Set<String> failPaths;

  @override
  Future<DirectClipAnalysis> analyse({
    required String sourcePath,
    required Duration duration,
    required CaptionLanguage language,
    required DirectClipToken token,
    required DirectClipProgress onProgress,
  }) {
    if (failPaths.contains(sourcePath)) {
      throw const DirectClipException(
        'The video file could not be read (fake).',
      );
    }
    return inner.analyse(
      sourcePath: sourcePath,
      duration: duration,
      language: language,
      token: token,
      onProgress: onProgress,
    );
  }

  @override
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
    int? maxLongSide,
  }) =>
      inner.grabFrame(videoPath: videoPath, at: at, maxLongSide: maxLongSide);

  @override
  Future<MadeClip> render({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration sourceDuration,
    required ClipMoment moment,
    required String title,
    required DirectClipToken token,
    required DirectClipProgress onProgress,
    BrandKit? brandKit,
    ClipStyle? style,
    String? sourceTitle,
    String? sourceAuthor,
    bool tightenPauses = false,
    bool factCard = false,
    int? sourceViewCount,
    bool hookTeaser = false,
    bool endCard = false,
    DirectClipCaptionPlacement captionPlacement =
        DirectClipCaptionPlacement.standard,
    DirectClipLayoutChoice layoutChoice = DirectClipLayoutChoice.auto,
    CaptionSize? captionSizeOverride,
  }) =>
      inner.render(
        sourcePath: sourcePath,
        sourceWidth: sourceWidth,
        sourceHeight: sourceHeight,
        sourceDuration: sourceDuration,
        moment: moment,
        title: title,
        token: token,
        onProgress: onProgress,
        brandKit: brandKit,
        style: style,
        sourceTitle: sourceTitle,
        sourceAuthor: sourceAuthor,
        tightenPauses: tightenPauses,
        factCard: factCard,
        sourceViewCount: sourceViewCount,
        hookTeaser: hookTeaser,
        endCard: endCard,
        captionPlacement: captionPlacement,
        layoutChoice: layoutChoice,
        captionSizeOverride: captionSizeOverride,
      );

  @override
  void cancelListening() => inner.cancelListening();

  @override
  void cancelCurrentRun() => inner.cancelCurrentRun();
}

// Waits until [condition] stands (the hang tests
// park the queue mid-work; this polls its standing).
Future<void> until(bool Function() condition, {String? reason}) async {
  for (var i = 0; i < 400; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail(reason ?? 'the condition never stood');
}

void main() {
  // The scratch folder the fake service writes into.
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wave90_batch_');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  // The plain settings most tests run under.
  BatchClipSettings settings({int count = 2}) =>
      BatchClipSettings(styleId: ClipStyle.classic.id, count: count);

  test('order: videos run in list order, one at a time', () async {
    final fake = FakeDirectClipService(
      dir,
      analyses: [
        analysisOf([momentAt(10), momentAt(60)]),
        analysisOf([momentAt(20)]),
        analysisOf([momentAt(30), momentAt(80)]),
      ],
    );
    final queue = BatchClipQueue(
      service: fake,
      settings: settings(),
      videos: [
        video('/a.mp4', 'Video A'),
        video('/b.mp4', 'Video B'),
        video('/c.mp4', 'Video C'),
      ],
      style: ClipStyle.classic,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: MemoryBatchStore(),
    );
    await queue.start();
    // Every video done, with its own clips.
    expect(queue.items.map((i) => i.state), [
      BatchClipItemState.done,
      BatchClipItemState.done,
      BatchClipItemState.done,
    ]);
    expect(queue.items.map((i) => i.madeCount), [2, 1, 2]);
    expect(queue.clipsMade, 5);
    // The analyses were asked in the list's order…
    expect(fake.analyseAsks.map((a) => a.$1), ['/a.mp4', '/b.mp4', '/c.mp4']);
    // …and the renders grouped per video, in order:
    // A's two moments, B's one, C's two — never
    // interleaved (one at a time, always).
    expect(
      fake.renderAsks.map((a) => a.$1.start.inSeconds),
      [10, 60, 20, 30, 80],
    );
    // The titles are the moments' own proposed words.
    expect(fake.renderAsks.map((a) => a.$2), [
      'moment at 10',
      'moment at 60',
      'moment at 20',
      'moment at 30',
      'moment at 80',
    ]);
    queue.dispose();
  });

  test('the settings pass lands identically on every video', () async {
    final fake = FakeDirectClipService(
      dir,
      analyses: [
        analysisOf([momentAt(10), momentAt(60)]),
        analysisOf([momentAt(20), momentAt(70)]),
      ],
    );
    final queue = BatchClipQueue(
      service: fake,
      settings: const BatchClipSettings(
        styleId: 'punch',
        tightenPauses: true,
        factCard: true,
        hookTeaser: true,
        endCard: true,
        captionCentre: true,
        count: 2,
      ),
      videos: [
        video('/a.mp4', 'Video A', viewCount: 111),
        video('/b.mp4', 'Video B', viewCount: 222),
      ],
      style: ClipStyle.punch,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: MemoryBatchStore(),
    );
    await queue.start();
    expect(fake.renderAsks, hasLength(4));
    // The style and every toggle: the same on all
    // four renders, whichever video they belong to.
    expect(fake.renderStyles, everyElement(ClipStyle.punch));
    expect(fake.renderTightens, everyElement(isTrue));
    expect(fake.renderFactCards, everyElement(isTrue));
    expect(fake.renderHookTeasers, everyElement(isTrue));
    expect(fake.renderEndCards, everyElement(isTrue));
    expect(
      fake.renderCaptionPlacements,
      everyElement(DirectClipCaptionPlacement.centre),
    );
    expect(fake.renderBrands, everyElement(isNull));
    // Each video's own facts ride its own renders.
    expect(fake.renderSourceFacts, [
      ('Video A', 'Author of Video A'),
      ('Video A', 'Author of Video A'),
      ('Video B', 'Author of Video B'),
      ('Video B', 'Author of Video B'),
    ]);
    expect(fake.renderViewCounts, [111, 111, 222, 222]);
    queue.dispose();
  });

  test('My Brand: the kit rides every render, no style does', () async {
    const kit = BrandKit();
    final fake = FakeDirectClipService(
      dir,
      analyses: [
        analysisOf([momentAt(10)]),
        analysisOf([momentAt(20)]),
      ],
    );
    final queue = BatchClipQueue(
      service: fake,
      settings: const BatchClipSettings(styleId: ClipStyle.brandId, count: 1),
      videos: [video('/a.mp4', 'Video A'), video('/b.mp4', 'Video B')],
      brandKit: kit,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: MemoryBatchStore(),
    );
    await queue.start();
    expect(fake.renderBrands, everyElement(kit));
    expect(fake.renderStyles, everyElement(isNull));
    queue.dispose();
  });

  test('no moments: the row says so and the batch moves on', () async {
    final fake = FakeDirectClipService(
      dir,
      analyses: [
        analysisOf([momentAt(10)]),
        analysisOf(const []),
        analysisOf([momentAt(30)]),
      ],
    );
    final queue = BatchClipQueue(
      service: fake,
      settings: settings(count: 1),
      videos: [
        video('/a.mp4', 'Video A'),
        video('/b.mp4', 'Video B'),
        video('/c.mp4', 'Video C'),
      ],
      style: ClipStyle.classic,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: MemoryBatchStore(),
    );
    await queue.start();
    expect(queue.items[0].state, BatchClipItemState.done);
    expect(queue.items[1].state, BatchClipItemState.noMoments);
    expect(queue.items[1].note, 'No moments found in this one');
    expect(queue.items[1].madeCount, 0);
    expect(queue.items[2].state, BatchClipItemState.done);
    queue.dispose();
  });

  test('an analysis failure fails that video alone, in its own words',
      () async {
    final inner = FakeDirectClipService(
      dir,
      analyses: [
        analysisOf([momentAt(10)]),
        analysisOf([momentAt(30)]),
      ],
    );
    final service = AnalyseFailService(inner, failPaths: {'/b.mp4'});
    final queue = BatchClipQueue(
      service: service,
      settings: settings(count: 1),
      videos: [
        video('/a.mp4', 'Video A'),
        video('/b.mp4', 'Video B'),
        video('/c.mp4', 'Video C'),
      ],
      style: ClipStyle.classic,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: MemoryBatchStore(),
    );
    await queue.start();
    expect(queue.items[0].state, BatchClipItemState.done);
    expect(queue.items[1].state, BatchClipItemState.failed);
    expect(
      queue.items[1].failure,
      'The video file could not be read (fake).',
    );
    expect(queue.items[2].state, BatchClipItemState.done);
    queue.dispose();
  });

  test('a render failure costs the clip, not the video — unless '
      'nothing landed', () async {
    // A: two moments, the second's render fails.
    // B: one moment, its render fails too.
    final fails = {const Duration(seconds: 60), const Duration(seconds: 20)};
    final fake = FakeDirectClipService(
      dir,
      analyses: [
        analysisOf([momentAt(10), momentAt(60)]),
        analysisOf([momentAt(20)]),
      ],
      failStarts: fails,
    );
    final queue = BatchClipQueue(
      service: fake,
      settings: settings(),
      videos: [video('/a.mp4', 'Video A'), video('/b.mp4', 'Video B')],
      style: ClipStyle.classic,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: MemoryBatchStore(),
    );
    await queue.start();
    // A landed one of two: done, with the plain note.
    expect(queue.items[0].state, BatchClipItemState.done);
    expect(queue.items[0].madeCount, 1);
    expect(
      queue.items[0].note,
      '1 clip could not be made: '
      'This moment could not be made (fake).',
    );
    // B landed nothing: failed, with the reason.
    expect(queue.items[1].state, BatchClipItemState.failed);
    expect(
      queue.items[1].failure,
      'This moment could not be made (fake).',
    );
    queue.dispose();
  });

  test('cancel-all while finding brakes the listening and marks '
      'the rest', () async {
    final fake = FakeDirectClipService(dir, hangAnalyse: true);
    final queue = BatchClipQueue(
      service: fake,
      settings: settings(count: 1),
      videos: [
        video('/a.mp4', 'Video A'),
        video('/b.mp4', 'Video B'),
        video('/c.mp4', 'Video C'),
      ],
      style: ClipStyle.classic,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: MemoryBatchStore(),
    );
    final running = queue.start();
    await until(
      () => queue.items[0].state == BatchClipItemState.finding,
      reason: 'the first video never stood finding',
    );
    queue.cancelAll();
    await running;
    expect(queue.items.map((i) => i.state), [
      BatchClipItemState.cancelled,
      BatchClipItemState.cancelled,
      BatchClipItemState.cancelled,
    ]);
    // The listening brake was the one pulled, and
    // the later videos were never even analysed.
    expect(fake.cancelListeningCalls, greaterThanOrEqualTo(1));
    expect(fake.analyseAsks, hasLength(1));
    queue.dispose();
  });

  test('cancel one video while making: it ends, the batch carries on',
      () async {
    final fake = FakeDirectClipService(
      dir,
      analyses: [
        analysisOf([momentAt(10)]),
        analysisOf([momentAt(20)]),
      ],
      hangRenderCalls: {1},
    );
    final queue = BatchClipQueue(
      service: fake,
      settings: settings(count: 1),
      videos: [video('/a.mp4', 'Video A'), video('/b.mp4', 'Video B')],
      style: ClipStyle.classic,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: MemoryBatchStore(),
    );
    final running = queue.start();
    await until(
      () => queue.items[0].state == BatchClipItemState.making,
      reason: 'the first video never stood making',
    );
    queue.cancelItem('/a.mp4');
    await running;
    expect(queue.items[0].state, BatchClipItemState.cancelled);
    expect(queue.items[1].state, BatchClipItemState.done);
    // The run brake was the one pulled.
    expect(fake.cancelRunCalls, 1);
    queue.dispose();
  });

  test('a waiting video can be cancelled before its turn', () async {
    final fake = FakeDirectClipService(
      dir,
      analyses: [analysisOf([momentAt(10)])],
      hangAnalyseCalls: {1},
    );
    final queue = BatchClipQueue(
      service: fake,
      settings: settings(count: 1),
      videos: [video('/a.mp4', 'Video A'), video('/b.mp4', 'Video B')],
      style: ClipStyle.classic,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: MemoryBatchStore(),
    );
    final running = queue.start();
    await until(
      () => queue.items[0].state == BatchClipItemState.finding,
      reason: 'the first video never stood finding',
    );
    // B is cancelled where it stands; A is then
    // cancelled too so the run can end.
    queue.cancelItem('/b.mp4');
    expect(queue.items[1].state, BatchClipItemState.cancelled);
    queue.cancelItem('/a.mp4');
    await running;
    expect(queue.items[0].state, BatchClipItemState.cancelled);
    // B was never analysed.
    expect(fake.analyseAsks, hasLength(1));
    queue.dispose();
  });

  test('persistence: a batch left mid-work is written down as it '
      'stands', () async {
    // The real batch store over a scratch folder:
    // the round-trip goes through the file, exactly
    // as a closed app leaves it.
    final batchStore = AppBatchClipSessionStore(
      filesDirPath: () async => dir.path,
    );
    // The run "dies" during A's second render (the
    // hang stands where the phone went away).
    final dying = FakeDirectClipService(
      dir,
      analyses: [
        analysisOf([momentAt(10), momentAt(60)]),
        analysisOf([momentAt(20)]),
      ],
      hangRenderCalls: {2},
    );
    final queue = BatchClipQueue(
      service: dying,
      settings: const BatchClipSettings(
        styleId: 'punch',
        captionCentre: true,
        count: 2,
      ),
      videos: [video('/a.mp4', 'Video A'), video('/b.mp4', 'Video B')],
      style: ClipStyle.punch,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: batchStore,
    );
    unawaited(queue.start());
    // Poll the stored batch until A's first clip
    // stands written (the write that follows a
    // landed clip — a finished clip can never
    // vanish with a closed app).
    BatchClipSession? stored;
    for (var i = 0; i < 400; i++) {
      stored = await batchStore.load();
      if (stored?.items[0].madeCount == 1) break;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(
      stored?.items[0].madeCount,
      1,
      reason: 'the first clip was never written down',
    );
    // A stands mid-work in the file (its state is
    // written as making; the read-back rule turns
    // that into waiting — proved in the next test),
    // its finished clip standing, B untouched.
    expect(stored!.items[0].made.single.momentStartMs, 10000);
    expect(stored.items[1].state, BatchClipItemState.waiting);
    expect(stored.items[1].madeCount, 0);
    // The settings were written whole.
    expect(stored.settings.styleId, 'punch');
    expect(stored.settings.captionCentre, isTrue);
    expect(stored.settings.count, 2);
    expect(stored.hasUnfinished, isTrue);
    queue.dispose();
  });

  test('persistence: a stored mid-work batch restores and resumes '
      'without remaking', () async {
    final batchStore = AppBatchClipSessionStore(
      filesDirPath: () async => dir.path,
    );
    final videoStore = FakeDirectClipSessionStore();
    // A batch as a closed app leaves it: A caught
    // mid-making with one clip landed, B waiting.
    final landedClip = MadeClip(
      filePath: '${dir.path}/dc_fake_1.mp4',
      title: 'moment at 10',
      duration: const Duration(seconds: 20),
      width: 1080,
      height: 1920,
      hasAudio: true,
      faceLayout: false,
      faceCheckFailed: false,
    );
    final itemA = BatchClipItem(video('/a.mp4', 'Video A'))
      ..state = BatchClipItemState.making
      ..clipTotal = 2
      ..made.add(
        DirectClipMadeEntry(
          momentStartMs: 10000,
          clip: landedClip,
          used: false,
        ),
      );
    final left = BatchClipSession(
      settings: const BatchClipSettings(
        styleId: 'punch',
        captionCentre: true,
        count: 2,
      ),
      items: [itemA, BatchClipItem(video('/b.mp4', 'Video B'))],
    );
    await batchStore.save(left);

    // Read back cold: the interrupted work reads as
    // waiting, its finished clip standing.
    final stored = await batchStore.load();
    expect(stored, isNotNull);
    expect(stored!.settings.styleId, 'punch');
    expect(stored.settings.captionCentre, isTrue);
    expect(stored.items[0].state, BatchClipItemState.waiting);
    expect(stored.items[0].madeCount, 1);
    expect(stored.items[0].made.single.momentStartMs, 10000);
    expect(stored.items[1].state, BatchClipItemState.waiting);
    expect(stored.hasUnfinished, isTrue);

    // The restored queue finishes the batch — and
    // A's already-made moment is NOT rendered again.
    final fresh = FakeDirectClipService(
      dir,
      analyses: [
        analysisOf([momentAt(10), momentAt(60)]),
        analysisOf([momentAt(20)]),
      ],
    );
    final restored = BatchClipQueue.restored(
      service: fresh,
      session: stored,
      style: ClipStyle.punch,
      sessionStore: videoStore,
      batchStore: batchStore,
    );
    await restored.start();
    expect(restored.items.map((i) => i.state), [
      BatchClipItemState.done,
      BatchClipItemState.done,
    ]);
    expect(restored.items[0].madeCount, 2);
    expect(fresh.renderAsks.map((a) => a.$1.start.inSeconds), [60, 20]);
    // And the batch now stands finished in memory.
    final after = await batchStore.load();
    expect(after!.hasUnfinished, isFalse);
    restored.dispose();
  });

  test('retry: a failed video runs again and lands', () async {
    final fails = {const Duration(seconds: 10)};
    final fake = FakeDirectClipService(
      dir,
      analyses: [
        analysisOf([momentAt(10)]),
        analysisOf([momentAt(10)]),
      ],
      failStarts: fails,
    );
    final queue = BatchClipQueue(
      service: fake,
      settings: settings(count: 1),
      videos: [video('/a.mp4', 'Video A')],
      style: ClipStyle.classic,
      sessionStore: FakeDirectClipSessionStore(),
      batchStore: MemoryBatchStore(),
    );
    await queue.start();
    expect(queue.items[0].state, BatchClipItemState.failed);
    // The failure's cause goes away; the retry runs.
    fails.clear();
    queue.retryItem('/a.mp4');
    await until(
      () => queue.items[0].state == BatchClipItemState.done,
      reason: 'the retried video never landed',
    );
    expect(queue.items[0].madeCount, 1);
    expect(queue.items[0].failure, isNull);
    queue.dispose();
  });

  test('markClipUsed lands in both memories', () async {
    final batchStore = MemoryBatchStore();
    final videoStore = FakeDirectClipSessionStore();
    final fake = FakeDirectClipService(
      dir,
      analyses: [analysisOf([momentAt(10)])],
    );
    final queue = BatchClipQueue(
      service: fake,
      settings: settings(count: 1),
      videos: [video('/a.mp4', 'Video A')],
      style: ClipStyle.classic,
      sessionStore: videoStore,
      batchStore: batchStore,
    );
    await queue.start();
    final item = queue.items[0];
    expect(item.made.single.used, isFalse);
    queue.markClipUsed(item, item.made.single.clip);
    expect(item.made.single.used, isTrue);
    // The batch's memory…
    expect(batchStore.session!.items[0].made.single.used, isTrue);
    // …and the video's own session memory.
    expect(videoStore.session!.made.single.used, isTrue);
    queue.dispose();
  });

  test('the downloads record: upsert, newest first, gone files pruned',
      () async {
    final store = AppDownloadLibraryStore(
      filesDirPath: () async => dir.path,
    );
    // Two real files on the shelf.
    final a = File('${dir.path}/a.mp4');
    final b = File('${dir.path}/b.mp4');
    await a.writeAsBytes(const [1]);
    await b.writeAsBytes(const [2]);
    DownloadRecord record(File file, String title, int at) =>
        DownloadRecord(
          filePath: file.path,
          title: title,
          duration: const Duration(seconds: 60),
          width: 1920,
          height: 1080,
          landedAtMs: at,
        );
    await store.record(record(a, 'First A', 1000));
    await store.record(record(b, 'Bee', 2000));
    // A lands again (a re-download): the record is
    // replaced, not doubled, and stands newest.
    await store.record(record(a, 'Second A', 3000));
    var shelf = await store.load();
    expect(shelf.map((r) => r.title), ['Second A', 'Bee']);
    // B's file goes away: the next load prunes it.
    await b.delete();
    shelf = await store.load();
    expect(shelf.map((r) => r.title), ['Second A']);
  });

  test('the batch settings JSON round-trips whole', () {
    const settings = BatchClipSettings(
      styleId: 'royal',
      tightenPauses: true,
      factCard: true,
      hookTeaser: true,
      endCard: true,
      captionCentre: true,
      languageTag: 'ur',
      count: 5,
    );
    final back = BatchClipSettings.fromJson(settings.toJson());
    expect(back.styleId, 'royal');
    expect(back.tightenPauses, isTrue);
    expect(back.factCard, isTrue);
    expect(back.hookTeaser, isTrue);
    expect(back.endCard, isTrue);
    expect(back.captionCentre, isTrue);
    expect(back.languageTag, 'ur');
    expect(back.count, 5);
    expect(back.captionPlacement, DirectClipCaptionPlacement.centre);
    expect(back.language, CaptionLanguage.urdu);
  });
}
