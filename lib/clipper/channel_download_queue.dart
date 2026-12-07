// channel_download_queue.dart — a channel's download
// QUEUE (wave 86): the channel screen ticks videos,
// and this runs their downloads ONE AT A TIME, in list
// order, through the same ClipperSource the single
// download door uses — so a queued file lands in the
// same on-disk home, with the same ranged downloader,
// the same merge and the same named failures as a
// Fetch-card download. Each item's quality is its
// video's standing choice (the tallest option, the
// confirm card's own default): a queue is a bulk
// action, and asking the user to grade every row
// would defeat it — the channel screen says so in the
// open.
//
// The rules the screen (and the user) rely on:
//   - One at a time, in order. The next item starts
//     only when the running one has landed, failed or
//     been cancelled.
//   - A failure NEVER kills the queue: the item's row
//     carries the failure's own plain words and the
//     queue moves on. Nothing fails silently.
//   - Cancel works per item: a waiting item is simply
//     marked; the running item's download is cancelled
//     through the download's own brake.
//   - A finished item carries everything the landed
//     actions need (its file, its fetched facts, the
//     quality it landed in), so the screen can offer
//     Make clips / Save exactly as the home's landed
//     panel does.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'clipper_source.dart';

// Where one queued item stands.
enum ChannelQueueItemState {
  // Ticked, not yet started.
  waiting,

  // Its facts are being fetched, or its file is
  // downloading / merging.
  working,

  // Its file has landed.
  done,

  // It ended with a failure (whose words stand on it).
  failed,

  // The user stopped it (or the whole queue).
  cancelled,
}

// One queued video and its standing (see the file
// header). The screen reads these fields; only the
// queue writes them.
class ChannelQueueItem {
  // The channel-list video this item downloads.
  final ClipperChannelVideo video;

  // Where the item stands.
  ChannelQueueItemState state = ChannelQueueItemState.waiting;

  // The running download's fraction (null = its size
  // is unknown, so the row shows a plain moving bar).
  double? progress;

  // The running download's phase (a pair's merge is
  // named on the row, like the confirm card names it).
  ClipperDownloadStage stage = ClipperDownloadStage.downloading;

  // A failed item's plain-words reason (the failure's
  // own message — never a generic "failed").
  String? failure;

  // A finished item's landed file (in the app's files
  // folder, the clipper downloads' home).
  File? file;

  // A finished item's fetched facts (its title and
  // length are YouTube's own, read at download time).
  ClipperVideoInfo? info;

  // The quality a finished item landed in (the frame
  // facts its landed actions speak in).
  ClipperQualityOption? option;

  // True once a cancel has been asked for this item:
  // the running work reads it at its checkpoints (a
  // cancel asked during the facts fetch cannot reach
  // the download yet, so it lands here instead).
  bool cancelRequested = false;

  ChannelQueueItem(this.video);
}

// The queue itself: a ChangeNotifier the channel
// screen listens to, driving its items through the
// source one at a time (see the file header).
class ChannelDownloadQueue extends ChangeNotifier {
  // The source every item downloads through (the
  // door's own seam — the real one in the app, a fake
  // in tests).
  final ClipperSource source;

  // The items, in the order they will run.
  final List<ChannelQueueItem> items;

  // The item currently running (null between items
  // and when the queue stands still).
  ChannelQueueItem? _current;

  // The running item's download and its watches.
  ClipperDownload? _download;
  StreamSubscription<double?>? _progressSubscription;
  StreamSubscription<ClipperDownloadStage>? _stageSubscription;

  // True while the run loop is alive: start() during
  // a run is a no-op (the loop picks new waiting items
  // up itself — see retry).
  bool _running = false;

  ChannelDownloadQueue({
    required this.source,
    required List<ClipperChannelVideo> videos,
  }) : items = [for (final video in videos) ChannelQueueItem(video)];

  // True while any item is running or waiting to run.
  bool get isRunning => _running;

  // How many items have landed.
  int get doneCount =>
      items.where((i) => i.state == ChannelQueueItemState.done).length;

  // Starts (or resumes) the run: waiting items are
  // worked one at a time, in order, until none are
  // left waiting. A call while a run is alive does
  // nothing — the living loop sees waiting items
  // itself, which is what makes retry-during-a-run
  // work without a second loop ever existing.
  Future<void> start() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        // The next waiting item, in list order (null =
        // the queue is drained).
        ChannelQueueItem? next;
        for (final item in items) {
          if (item.state == ChannelQueueItemState.waiting) {
            next = item;
            break;
          }
        }
        if (next == null) break;
        await _runItem(next);
        // A disposed queue stops here: no further item
        // is started for a screen that is gone.
        if (_disposed) break;
      }
    } finally {
      _running = false;
      _notify();
    }
  }

  // Asks one item to stop: a waiting item is marked
  // cancelled where it stands; the running item's
  // download is cancelled through its own brake (its
  // result then lands in _runItem's cancelled path);
  // an item still in its facts fetch is flagged, and
  // the fetch's landing reads the flag before any
  // download starts.
  void cancelItem(String videoId) {
    for (final item in items) {
      if (item.video.videoId != videoId) continue;
      switch (item.state) {
        case ChannelQueueItemState.waiting:
          item.state = ChannelQueueItemState.cancelled;
          _notify();
        case ChannelQueueItemState.working:
          item.cancelRequested = true;
          unawaited(_download?.cancel());
        default:
          // Done, failed or already cancelled: nothing
          // to stop.
          break;
      }
    }
  }

  // Asks every unfinished item to stop (the screen's
  // Cancel all): waiting items are marked, the running
  // one is braked like cancelItem's.
  void cancelAll() {
    for (final item in items) {
      if (item.video.videoId == _current?.video.videoId) continue;
      if (item.state == ChannelQueueItemState.waiting) {
        item.state = ChannelQueueItemState.cancelled;
      }
    }
    final current = _current;
    if (current != null &&
        current.state == ChannelQueueItemState.working) {
      current.cancelRequested = true;
      unawaited(_download?.cancel());
    }
    _notify();
  }

  // Puts a failed or cancelled item back in line and
  // makes sure a run is alive to reach it: its old
  // outcome is cleared, and start() is (re)joined —
  // the living loop picks it up in order, or a fresh
  // loop starts when none is alive.
  void retryItem(String videoId) {
    for (final item in items) {
      if (item.video.videoId != videoId) continue;
      if (item.state == ChannelQueueItemState.failed ||
          item.state == ChannelQueueItemState.cancelled) {
        item.state = ChannelQueueItemState.waiting;
        item.failure = null;
        item.progress = null;
        item.cancelRequested = false;
        _notify();
        unawaited(start());
      }
    }
  }

  // Works one item to its end: fetch its facts, then
  // download its standing quality, watching both
  // streams into the item's fields. Every ending —
  // landed, failed, cancelled — is written onto the
  // item; this never throws (the queue must survive
  // any single item).
  Future<void> _runItem(ChannelQueueItem item) async {
    _current = item;
    item.state = ChannelQueueItemState.working;
    item.progress = null;
    item.stage = ClipperDownloadStage.downloading;
    _notify();
    try {
      // The video's facts and quality options (the
      // same fetch the confirm card runs).
      final info = await source.fetchInfo(item.video.videoId);
      // A cancel asked during the fetch lands here:
      // no download is started for it.
      if (item.cancelRequested) {
        item.state = ChannelQueueItemState.cancelled;
        return;
      }
      // The standing quality: the tallest option, the
      // confirm card's own default.
      final option = info.defaultOption;
      // The download itself.
      final download = source.startDownload(info, option);
      _download = download;
      // Watch the progress and the stage into the item.
      _progressSubscription = download.progress.listen((fraction) {
        item.progress = fraction;
        _notify();
      });
      _stageSubscription = download.stage.listen((stage) {
        item.stage = stage;
        _notify();
      });
      // The finished file.
      final file = await download.result;
      // Landed: the facts the landed actions speak in
      // ride out on the item.
      item.file = file;
      item.info = info;
      item.option = option;
      item.state = ChannelQueueItemState.done;
    } on ClipperException catch (error) {
      // A named failure: a cancel (the kind, or the
      // flag the cancel set) is the item's cancelled
      // standing; anything else is a failure wearing
      // the failure's own words.
      if (error.kind == ClipperErrorKind.cancelled ||
          item.cancelRequested) {
        item.state = ChannelQueueItemState.cancelled;
      } else {
        item.state = ChannelQueueItemState.failed;
        item.failure = error.message;
      }
    } catch (error) {
      // Anything else: still named, never silent.
      if (item.cancelRequested) {
        item.state = ChannelQueueItemState.cancelled;
      } else {
        item.state = ChannelQueueItemState.failed;
        item.failure = '$error';
      }
    } finally {
      // The watches end with the item.
      await _progressSubscription?.cancel();
      _progressSubscription = null;
      await _stageSubscription?.cancel();
      _stageSubscription = null;
      _download = null;
      _current = null;
      _notify();
    }
  }

  // Whether dispose has run: the run loop reads it so
  // a queue whose screen is gone starts nothing new.
  bool _disposed = false;

  @override
  void dispose() {
    // The running download is braked: a queue never
    // leaves an orphan download writing into the
    // app's folder after its screen is gone (the
    // door's own dispose rule).
    _disposed = true;
    final current = _current;
    if (current != null) current.cancelRequested = true;
    unawaited(_download?.cancel());
    super.dispose();
  }

  // Notifies, unless the queue is already disposed (a
  // landing watch can fire after the screen is gone;
  // ChangeNotifier refuses a post-dispose call).
  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
