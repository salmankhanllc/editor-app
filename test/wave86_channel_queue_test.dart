// wave86_channel_queue_test.dart — WAVE 86's
// download queue behaviour (clipper/
// channel_download_queue.dart) over the fake source:
// one at a time in list order, a per-item cancel, a
// failure that never kills the queue, and a retry
// that puts an item back in line.

import 'dart:io';

import 'package:editor/clipper/channel_download_queue.dart';
import 'package:editor/clipper/clipper_source.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// One channel-list video for the queue to work on.
ClipperChannelVideo queueVideo(String id) {
  return ClipperChannelVideo(
    videoId: id,
    title: 'Video $id',
    duration: const Duration(minutes: 5),
    viewCount: 100,
    thumbnailUrl: '',
    isLive: false,
  );
}

// Waits until [condition] holds, checking on the
// event loop's own turns (the fake downloads land on
// microtasks and short futures): a bounded wait, so a
// stuck queue fails the test instead of hanging it.
Future<void> until(bool Function() condition, {int tries = 500}) async {
  for (var i = 0; i < tries; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  fail('condition never became true');
}

void main() {
  // The scratch folder the fake downloads land in.
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('wave86_queue_');
  });
  tearDown(() {
    dir.deleteSync(recursive: true);
  });

  test('downloads run one at a time, in list order', () async {
    final source = FakeClipperSource(dir)..downloadsHang = true;
    final queue = ChannelDownloadQueue(
      source: source,
      videos: [
        queueVideo('chanvideo01'),
        queueVideo('chanvideo02'),
        queueVideo('chanvideo03'),
      ],
    );
    addTearDown(queue.dispose);

    // The run starts; only the first download exists.
    final run = queue.start();
    await until(() => source.downloads.length == 1);
    expect(queue.items[0].state, ChannelQueueItemState.working);
    expect(queue.items[1].state, ChannelQueueItemState.waiting);
    expect(queue.items[2].state, ChannelQueueItemState.waiting);
    // The first ask was for the first video.
    expect(source.fetchedIds, ['chanvideo01']);

    // The first lands: the second starts, the third
    // still waits.
    await source.downloads[0].succeed();
    await until(() => source.downloads.length == 2);
    expect(queue.items[0].state, ChannelQueueItemState.done);
    // A landed item carries its landed facts.
    expect(queue.items[0].file, isNotNull);
    expect(queue.items[0].info?.videoId, 'chanvideo01');
    expect(queue.items[0].option, isNotNull);
    expect(queue.items[1].state, ChannelQueueItemState.working);
    expect(queue.items[2].state, ChannelQueueItemState.waiting);

    // The rest land in order; the run ends drained.
    await source.downloads[1].succeed();
    await until(() => source.downloads.length == 3);
    await source.downloads[2].succeed();
    await run;
    expect(
      queue.items.map((i) => i.state),
      everyElement(ChannelQueueItemState.done),
    );
    expect(queue.doneCount, 3);
    expect(queue.isRunning, isFalse);
    expect(
      source.fetchedIds,
      ['chanvideo01', 'chanvideo02', 'chanvideo03'],
    );
  });

  test('cancelling a waiting item leaves the rest of the queue',
      () async {
    final source = FakeClipperSource(dir)..downloadsHang = true;
    final queue = ChannelDownloadQueue(
      source: source,
      videos: [queueVideo('chanvideo01'), queueVideo('chanvideo02')],
    );
    addTearDown(queue.dispose);
    final run = queue.start();
    await until(() => source.downloads.length == 1);

    // The second item is cancelled where it stands.
    queue.cancelItem('chanvideo02');
    expect(queue.items[1].state, ChannelQueueItemState.cancelled);

    // The first lands; no second download ever starts.
    await source.downloads[0].succeed();
    await run;
    expect(source.downloads.length, 1);
    expect(queue.items[0].state, ChannelQueueItemState.done);
    expect(queue.items[1].state, ChannelQueueItemState.cancelled);
  });

  test('cancelling the running item moves the queue on', () async {
    final source = FakeClipperSource(dir)..downloadsHang = true;
    final queue = ChannelDownloadQueue(
      source: source,
      videos: [queueVideo('chanvideo01'), queueVideo('chanvideo02')],
    );
    addTearDown(queue.dispose);
    final run = queue.start();
    await until(() => source.downloads.length == 1);

    // The running item is cancelled through its
    // download's own brake.
    queue.cancelItem('chanvideo01');
    expect(source.downloads[0].cancelled, isTrue);
    await until(() => queue.items[0].state == ChannelQueueItemState.cancelled);

    // The queue moved on to the second item by itself.
    await until(() => source.downloads.length == 2);
    await source.downloads[1].succeed();
    await run;
    expect(queue.items[1].state, ChannelQueueItemState.done);
  });

  test('one failure never kills the queue', () async {
    final source = FakeClipperSource(dir)
      ..failDownloadIds.add('chanvideo01');
    final queue = ChannelDownloadQueue(
      source: source,
      videos: [queueVideo('chanvideo01'), queueVideo('chanvideo02')],
    );
    addTearDown(queue.dispose);

    // Nothing hangs: the whole run drains on its own.
    await queue.start();
    // The bad apple failed, wearing its own words…
    expect(queue.items[0].state, ChannelQueueItemState.failed);
    expect(queue.items[0].failure, contains('unavailable (fake)'));
    // …and the good one still landed.
    expect(queue.items[1].state, ChannelQueueItemState.done);
    expect(queue.doneCount, 1);
  });

  test('a failed item can be retried back to done', () async {
    final source = FakeClipperSource(dir)
      ..failDownloadIds.add('chanvideo01');
    final queue = ChannelDownloadQueue(
      source: source,
      videos: [queueVideo('chanvideo01')],
    );
    addTearDown(queue.dispose);
    await queue.start();
    expect(queue.items[0].state, ChannelQueueItemState.failed);

    // The plant is lifted and the item retried: it
    // runs again and lands.
    source.failDownloadIds.clear();
    queue.retryItem('chanvideo01');
    await until(() => queue.items[0].state == ChannelQueueItemState.done);
    expect(queue.items[0].failure, isNull);
    expect(queue.items[0].file, isNotNull);
  });

  test('cancel all stops waiting and running alike', () async {
    final source = FakeClipperSource(dir)..downloadsHang = true;
    final queue = ChannelDownloadQueue(
      source: source,
      videos: [
        queueVideo('chanvideo01'),
        queueVideo('chanvideo02'),
        queueVideo('chanvideo03'),
      ],
    );
    addTearDown(queue.dispose);
    final run = queue.start();
    await until(() => source.downloads.length == 1);

    queue.cancelAll();
    await run;
    expect(
      queue.items.map((i) => i.state),
      everyElement(ChannelQueueItemState.cancelled),
    );
    // Nothing beyond the first download ever started.
    expect(source.downloads.length, 1);
  });
}
