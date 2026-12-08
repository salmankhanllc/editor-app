// batch_clip_queue.dart — BATCH CLIPS (wave 90): the
// queue that makes clips from MANY downloaded videos
// in one run, under ONE settings pass.
//
// WHY THIS EXISTS. Wave 86 lets a user download a
// whole channel's videos; until now each one had to
// be clipped by hand — open the video, find its
// moments, tick, make, repeat. CreatorSuite-style
// tools process a batch, so this closes the loop:
// the user picks the videos, picks the style and
// toggles ONCE (the Make Clips sheet's batch variant
// collects them into a [BatchClipSettings]), and this
// queue runs the standing single-video flow over
// each video in turn — analyse, take the top moments
// the count names, render each with its proposed
// title (the moment's own spoken words; a batch has
// no per-moment title editing, and the batch sheet
// says so before anything runs).
//
// The rules the screen (and the user) rely on, the
// channel download queue's own rules restated:
//   - One video at a time, in list order. Inside a
//     video, one clip at a time, the single flow's
//     own order.
//   - A failure NEVER kills the batch: the video's
//     row carries the failure's own plain words and
//     the queue moves on. A video whose finder finds
//     nothing says so on its row ("No moments found
//     in this one") and the batch moves on.
//   - Cancel works per video and for the whole
//     batch: a waiting video is simply marked; the
//     running video is stopped through the service's
//     own brakes, exactly the sheet's way (the
//     listening brake while finding, the run brake
//     while making).
//   - Everything is written down AS IT HAPPENS (the
//     wave 82 discipline): the batch's own session
//     (batch_session.json) after every change, so a
//     reopened app shows the batch's state and what
//     finished; and each video's own Direct Clips
//     session as that video is worked, so the clips
//     land exactly where single-video clips land —
//     opening Make Clips over the video later
//     restores them there too.
//   - The stores are safety nets, never gates: a
//     store that cannot write leaves the batch
//     running in memory, exactly as before it.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/clip_style.dart';
import '../models/direct_clip.dart';
import '../storage/brand_store.dart';
import 'caption_recognizer.dart';
import 'direct_clip_moments.dart';
import 'direct_clip_service.dart';
import 'direct_clip_session.dart';

/// One video handed to a batch: the file the clips
/// are made from, and the facts the renders speak in
/// — the same facts the Make Clips sheet is handed
/// for a single video (its title, its length, its
/// frame size, its channel and view count when the
/// home knows them).
class BatchClipVideo {
  /// The downloaded file's full path.
  final String sourcePath;

  /// The video's own title (a style's title card and
  /// the Fact card name it).
  final String title;

  /// The video's length.
  final Duration duration;

  /// The downloaded frame's size in pixels (0 when
  /// unknown — the render then skips the face
  /// reading, the single flow's own rule).
  final int width;
  final int height;

  /// The video's channel, when the home knows it.
  final String? author;

  /// The video's view count, when the fetch stated
  /// one (the Fact card's counting fact).
  final int? viewCount;

  const BatchClipVideo({
    required this.sourcePath,
    required this.title,
    required this.duration,
    required this.width,
    required this.height,
    this.author,
    this.viewCount,
  });

  /// This video as plain JSON-able values.
  Map<String, Object?> toJson() => {
    'sourcePath': sourcePath,
    'title': title,
    'durationMs': duration.inMilliseconds,
    'width': width,
    'height': height,
    'author': author,
    'viewCount': viewCount,
  };

  /// A video read back from [toJson]'s values.
  factory BatchClipVideo.fromJson(Map<String, Object?> json) {
    return BatchClipVideo(
      sourcePath: json['sourcePath'] as String? ?? '',
      title: json['title'] as String? ?? '',
      duration: Duration(
        milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0,
      ),
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      author: json['author'] as String?,
      viewCount: (json['viewCount'] as num?)?.toInt(),
    );
  }
}

/// The ONE settings pass a batch runs under: every
/// choice the Make Clips sheet's batch variant
/// collects, applied identically to every video (the
/// wave's own rule — the args-level tests prove two
/// different videos are rendered with the same
/// standings). The style is carried by its ID (a
/// built-in's, the brand id, or a saved look's): the
/// screen resolves it to the render's style/kit hands
/// when it builds the queue, and re-resolves it the
/// same way when a stored batch is restored — a
/// choice that can no longer stand falls back to
/// Classic, the sheet's lenient habit.
class BatchClipSettings {
  /// The picked style's id (see the note above).
  final String styleId;

  /// The sheet's toggles, as they stood.
  final bool tightenPauses;
  final bool factCard;
  final bool hookTeaser;
  final bool endCard;

  /// The captions choice (wave 90): true = the
  /// centre place, false = the standing place.
  final bool captionCentre;

  /// The Layout choice (wave 91), as the
  /// DirectClipLayoutChoice's name ('auto',
  /// 'followFace', 'fullFrame') — one settings pass
  /// for the whole batch, like every other choice
  /// here.
  final String layoutChoice;

  /// The listening language's tag (CaptionLanguage
  /// .tag) every analysis is made in.
  final String languageTag;

  /// How many of each video's moments become clips:
  /// the top [count] the finder proposes (fewer when
  /// a video holds fewer).
  final int count;

  const BatchClipSettings({
    required this.styleId,
    this.tightenPauses = false,
    this.factCard = false,
    this.hookTeaser = false,
    this.endCard = false,
    this.captionCentre = false,
    this.layoutChoice = 'auto',
    this.languageTag = 'en',
    this.count = defaultClipCount,
  });

  /// The listening language these settings name (an
  /// unknown tag reads as English, the sheet's own
  /// fallback).
  CaptionLanguage get language => CaptionLanguage.values.firstWhere(
    (language) => language.tag == languageTag,
    orElse: () => CaptionLanguage.english,
  );

  /// The captions placement these settings name.
  DirectClipCaptionPlacement get captionPlacement => captionCentre
      ? DirectClipCaptionPlacement.centre
      : DirectClipCaptionPlacement.standard;

  /// The Layout choice these settings name (an
  /// unknown name reads as Auto, the standing
  /// layout).
  DirectClipLayoutChoice get layout => DirectClipLayoutChoice.values
      .firstWhere(
        (choice) => choice.name == layoutChoice,
        orElse: () => DirectClipLayoutChoice.auto,
      );

  /// These settings as plain JSON-able values.
  Map<String, Object?> toJson() => {
    'styleId': styleId,
    'tightenPauses': tightenPauses,
    'factCard': factCard,
    'hookTeaser': hookTeaser,
    'endCard': endCard,
    'captionCentre': captionCentre,
    'layoutChoice': layoutChoice,
    'languageTag': languageTag,
    'count': count,
  };

  /// Settings read back from [toJson]'s values (a
  /// key saved before it existed reads as its
  /// standing default, the session store's rule).
  factory BatchClipSettings.fromJson(Map<String, Object?> json) {
    return BatchClipSettings(
      styleId: json['styleId'] as String? ?? ClipStyle.classic.id,
      tightenPauses: json['tightenPauses'] as bool? ?? false,
      factCard: json['factCard'] as bool? ?? false,
      hookTeaser: json['hookTeaser'] as bool? ?? false,
      endCard: json['endCard'] as bool? ?? false,
      captionCentre: json['captionCentre'] as bool? ?? false,
      layoutChoice: json['layoutChoice'] as String? ?? 'auto',
      languageTag: json['languageTag'] as String? ?? 'en',
      count: (json['count'] as num?)?.toInt() ?? defaultClipCount,
    );
  }
}

/// Where one batched video stands.
enum BatchClipItemState {
  /// In line, not yet started.
  waiting,

  /// Its moments are being found.
  finding,

  /// Its clips are being made, one at a time.
  making,

  /// Its clips are made (the count stands on it).
  done,

  /// The finder found no moments in it — said
  /// plainly on its row; not a failure.
  noMoments,

  /// It ended with a failure (whose words stand on
  /// it).
  failed,

  /// The user stopped it (or the whole batch).
  cancelled,
}

/// One batched video and its standing (see the file
/// header). The screen reads these fields; only the
/// queue writes them.
class BatchClipItem {
  /// The video this item clips.
  final BatchClipVideo video;

  /// Where the item stands.
  BatchClipItemState state = BatchClipItemState.waiting;

  /// The running work's own stage words (the
  /// analysis's or the render's), for the row's
  /// second line.
  String stage = '';

  /// While making: which clip of how many (1-based;
  /// 0 = not making). The row speaks "Making clip
  /// k of m" from these.
  int clipNumber = 0;
  int clipTotal = 0;

  /// A failed item's plain-words reason (the
  /// failure's own message — never a generic
  /// "failed").
  String? failure;

  /// A note that is not a failure: a finished video
  /// some of whose clips could not be made carries
  /// their count and the first reason here.
  String? note;

  /// The finished clips, in the order they were
  /// made (the single flow's own entry shape, so
  /// the per-video session writes them unchanged).
  final List<DirectClipMadeEntry> made = [];

  /// True once a cancel has been asked for this
  /// item: the running work reads it at its
  /// checkpoints.
  bool cancelRequested = false;

  /// The running work's brake (null between runs).
  DirectClipToken? token;

  BatchClipItem(this.video);

  /// How many clips stand finished for this video.
  int get madeCount => made.length;

  /// This item's persisted shape (see
  /// [BatchClipSession]).
  Map<String, Object?> toJson() => {
    'video': video.toJson(),
    'state': state.name,
    'failure': failure,
    'note': note,
    'clipTotal': clipTotal,
    'made': [for (final entry in made) entry.toJson()],
  };

  /// An item read back from [toJson]'s values. A
  /// state caught mid-work (finding / making) reads
  /// back as WAITING: the work itself did not
  /// survive the close, so the honest standing is
  /// "still to do" — its finished clips stand in
  /// [made], and a resumed run skips them.
  factory BatchClipItem.fromJson(Map<String, Object?> json) {
    final item = BatchClipItem(
      BatchClipVideo.fromJson(
        ((json['video'] as Map?) ?? const {}).cast<String, Object?>(),
      ),
    );
    // The stored standing, by name (an unknown name
    // reads as waiting, never a crash).
    final stored = BatchClipItemState.values.asNameMap()[json['state']];
    item.state = switch (stored) {
      BatchClipItemState.finding ||
      BatchClipItemState.making ||
      null => BatchClipItemState.waiting,
      BatchClipItemState standing => standing,
    };
    item.failure = json['failure'] as String?;
    item.note = json['note'] as String?;
    item.clipTotal = (json['clipTotal'] as num?)?.toInt() ?? 0;
    item.made.addAll([
      for (final entry in (json['made'] as List?) ?? const [])
        DirectClipMadeEntry.fromJson((entry as Map).cast<String, Object?>()),
    ]);
    return item;
  }
}

/// A whole batch, written down (see the file
/// header): the settings it runs under and every
/// item's standing — the memory a reopened app
/// restores the batch screen from.
class BatchClipSession {
  /// The settings the batch runs under.
  final BatchClipSettings settings;

  /// The items, in run order.
  final List<BatchClipItem> items;

  const BatchClipSession({required this.settings, required this.items});

  /// True while any item still waits to be worked
  /// (a restored batch with work left offers its
  /// Carry on; a drained one does not).
  bool get hasUnfinished =>
      items.any((item) => item.state == BatchClipItemState.waiting);

  /// This session as plain JSON-able values.
  Map<String, Object?> toJson() => {
    'settings': settings.toJson(),
    'items': [for (final item in items) item.toJson()],
  };

  /// A session read back from [toJson]'s values.
  factory BatchClipSession.fromJson(Map<String, Object?> json) {
    return BatchClipSession(
      settings: BatchClipSettings.fromJson(
        ((json['settings'] as Map?) ?? const {}).cast<String, Object?>(),
      ),
      items: [
        for (final entry in (json['items'] as List?) ?? const [])
          BatchClipItem.fromJson((entry as Map).cast<String, Object?>()),
      ],
    );
  }
}

/// What every batch session store must be able to
/// do. Every method is best-effort (see the file
/// header): load answers null when there is nothing
/// (readable) to restore, and the writes simply do
/// not happen when they cannot.
abstract class BatchClipSessionStore {
  /// The stored batch, or null when none stands (or
  /// the stored one cannot be read back).
  Future<BatchClipSession?> load();

  /// Writes [session] down, replacing the stored
  /// one.
  Future<void> save(BatchClipSession session);

  /// Removes the stored batch (the screen's Clear:
  /// the batch is over and its record goes with the
  /// user's say-so — the clips themselves stay).
  Future<void> clear();
}

/// Picks the platform's store: the app-files
/// implementation below.
BatchClipSessionStore createDefaultBatchClipSessionStore() =>
    AppBatchClipSessionStore();

/// The production store: batch_session.json inside
/// the files folder's direct_clips subfolder — the
/// same home the single sessions keep (the batch's
/// memory sits with what it remembers). The folder
/// is asked from the platform through the
/// "editor/storage" channel, the services' own
/// route (tests inject their answer instead).
class AppBatchClipSessionStore implements BatchClipSessionStore {
  /// The platform channel that answers the app's
  /// folders. The name must match MainActivity.kt
  /// exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  /// The files-folder answer, injected by tests
  /// (null = ask the platform).
  final Future<String?> Function()? _filesDirOverride;

  AppBatchClipSessionStore({Future<String?> Function()? filesDirPath})
    : _filesDirOverride = filesDirPath;

  /// The app's private files folder, asked from the
  /// platform (null when it cannot be answered —
  /// every method then quietly does nothing).
  Future<String?> _filesDir() async {
    if (_filesDirOverride != null) return _filesDirOverride();
    try {
      return await _channel.invokeMethod<String>('filesDirPath');
    } catch (_) {
      return null;
    }
  }

  /// The direct-clips folder, created when missing;
  /// null when the files folder itself is unknown.
  Future<Directory?> _folder() async {
    final files = await _filesDir();
    if (files == null) return null;
    final folder = Directory('$files/direct_clips');
    await folder.create(recursive: true);
    return folder;
  }

  /// The stored batch's file.
  Future<File?> _file() async {
    final folder = await _folder();
    if (folder == null) return null;
    return File('${folder.path}/batch_session.json');
  }

  @override
  Future<BatchClipSession?> load() async {
    try {
      final file = await _file();
      if (file == null || !await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return BatchClipSession.fromJson(decoded.cast<String, Object?>());
    } catch (_) {
      // A memory that cannot be read is no memory.
      return null;
    }
  }

  @override
  Future<void> save(BatchClipSession session) async {
    try {
      final file = await _file();
      if (file == null) return;
      await file.writeAsString(jsonEncode(session.toJson()));
    } catch (_) {
      // Best-effort (see the file header).
    }
  }

  @override
  Future<void> clear() async {
    try {
      final file = await _file();
      if (file == null) return;
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Best-effort (see the file header).
    }
  }
}

/// The batch queue itself: a ChangeNotifier the
/// batch screen listens to, driving its items
/// through the standing Direct Clips service one
/// video at a time (see the file header).
class BatchClipQueue extends ChangeNotifier {
  /// The service every video is analysed and
  /// rendered through (the single flow's own seam —
  /// the real one in the app, a fake in tests).
  final DirectClipService service;

  /// The one settings pass every video runs under.
  final BatchClipSettings settings;

  /// The resolved style the renders wear (the
  /// screen resolved [settings.styleId] before
  /// building the queue): null while My Brand
  /// stands (the kit then rides instead) or when
  /// the id no longer resolves — the render's own
  /// standing look then rules, never a crash.
  final ClipStyle? style;

  /// The user's My Brand kit, when one stands: it
  /// rides the renders only while the settings'
  /// style IS My Brand (the sheet's own rule).
  final BrandKit? brandKit;

  /// The per-video session store (wave 82's): each
  /// video's visit is written into it as the video
  /// is worked, so its clips land where single-video
  /// clips land. Null = no per-video memory.
  final DirectClipSessionStore? sessionStore;

  /// The batch's own session store: the whole
  /// batch's standing, written after every change.
  /// Null = no batch memory.
  final BatchClipSessionStore? batchStore;

  /// The items, in the order they will run.
  final List<BatchClipItem> items;

  /// The item currently running (null between items
  /// and when the queue stands still).
  BatchClipItem? _current;

  /// The analyses the runs have landed, by video
  /// path: kept so a used-mark (markClipUsed) can
  /// rewrite a video's own session standing on the
  /// analysis it was made from. A restored queue
  /// holds none — its used-marks then land in the
  /// batch's memory alone, and the video's own visit
  /// may offer a saved clip once more (a duplicate
  /// Gallery copy, never a lost clip).
  final Map<String, DirectClipAnalysis> _analyses = {};

  /// True while the run loop is alive: start()
  /// during a run is a no-op (the loop picks new
  /// waiting items up itself — see retry).
  bool _running = false;

  /// Whether dispose has run: the run loop reads it
  /// so a queue whose screen is gone starts nothing
  /// new.
  bool _disposed = false;

  BatchClipQueue({
    required this.service,
    required this.settings,
    required List<BatchClipVideo> videos,
    this.style,
    this.brandKit,
    this.sessionStore,
    this.batchStore,
  }) : items = [for (final video in videos) BatchClipItem(video)];

  /// A queue rebuilt from a stored session (the
  /// restore path): its items stand as they were
  /// written — finished work finished, interrupted
  /// work waiting again.
  BatchClipQueue.restored({
    required this.service,
    required BatchClipSession session,
    this.style,
    this.brandKit,
    this.sessionStore,
    this.batchStore,
  }) : settings = session.settings,
       items = session.items;

  /// True while any item is running or waiting to
  /// run under a living loop.
  bool get isRunning => _running;

  /// How many items have landed (clips made, or
  /// honestly moment-less).
  int get doneCount => items
      .where(
        (i) =>
            i.state == BatchClipItemState.done ||
            i.state == BatchClipItemState.noMoments,
      )
      .length;

  /// How many clips the batch has made so far.
  int get clipsMade => items.fold<int>(0, (sum, item) => sum + item.madeCount);

  /// Starts (or resumes) the run: waiting items are
  /// worked one at a time, in order, until none are
  /// left waiting. A call while a run is alive does
  /// nothing — the living loop sees waiting items
  /// itself, which is what makes retry-during-a-run
  /// work without a second loop ever existing.
  Future<void> start() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        // The next waiting item, in list order (null
        // = the queue is drained).
        BatchClipItem? next;
        for (final item in items) {
          if (item.state == BatchClipItemState.waiting) {
            next = item;
            break;
          }
        }
        if (next == null) break;
        await _runItem(next);
        // A disposed queue stops here: no further
        // item is started for a screen that is gone.
        if (_disposed) break;
      }
    } finally {
      _running = false;
      _notify();
    }
  }

  /// Asks one item to stop: a waiting item is marked
  /// cancelled where it stands; the running item is
  /// braked through the service's own brakes for the
  /// phase it stands in (the sheet's own way — the
  /// listening brake while finding, the run brake
  /// while making), and its token is cancelled so
  /// the work stops at its next checkpoint too.
  void cancelItem(String sourcePath) {
    for (final item in items) {
      if (item.video.sourcePath != sourcePath) continue;
      switch (item.state) {
        case BatchClipItemState.waiting:
          item.state = BatchClipItemState.cancelled;
          _persist();
          _notify();
        case BatchClipItemState.finding:
          item.cancelRequested = true;
          item.token?.cancel();
          service.cancelListening();
        case BatchClipItemState.making:
          item.cancelRequested = true;
          item.token?.cancel();
          service.cancelCurrentRun();
        default:
          // Done, moment-less, failed or already
          // cancelled: nothing to stop.
          break;
      }
    }
  }

  /// Asks every unfinished item to stop (the
  /// screen's Cancel all): waiting items are marked,
  /// the running one is braked like cancelItem's.
  void cancelAll() {
    for (final item in items) {
      if (item.state == BatchClipItemState.waiting) {
        item.state = BatchClipItemState.cancelled;
      }
    }
    final current = _current;
    if (current != null) {
      if (current.state == BatchClipItemState.finding) {
        current.cancelRequested = true;
        current.token?.cancel();
        service.cancelListening();
      } else if (current.state == BatchClipItemState.making) {
        current.cancelRequested = true;
        current.token?.cancel();
        service.cancelCurrentRun();
      }
    }
    _persist();
    _notify();
  }

  /// Puts a failed, cancelled or moment-less item
  /// back in line and makes sure a run is alive to
  /// reach it: its old outcome is cleared (its
  /// finished clips STAND — a resumed run skips the
  /// moments already made), and start() is (re)joined
  /// — the living loop picks it up in order, or a
  /// fresh loop starts when none is alive.
  void retryItem(String sourcePath) {
    for (final item in items) {
      if (item.video.sourcePath != sourcePath) continue;
      if (item.state == BatchClipItemState.failed ||
          item.state == BatchClipItemState.cancelled ||
          item.state == BatchClipItemState.noMoments) {
        item.state = BatchClipItemState.waiting;
        item.failure = null;
        item.note = null;
        item.stage = '';
        item.cancelRequested = false;
        _persist();
        _notify();
        unawaited(start());
      }
    }
  }

  /// Marks one finished clip as used (the batch
  /// screen's Save hand ran for it): the mark is
  /// written into both memories, so neither the
  /// batch's restore nor the video's own Make Clips
  /// visit offers the same clip twice.
  void markClipUsed(BatchClipItem item, MadeClip clip) {
    for (final entry in item.made) {
      if (entry.clip.filePath == clip.filePath) {
        // The entry is immutable: it is replaced by
        // its used twin.
        final index = item.made.indexOf(entry);
        item.made[index] = DirectClipMadeEntry(
          momentStartMs: entry.momentStartMs,
          clip: entry.clip,
          used: true,
        );
      }
    }
    _persist();
    _persistVideoSession(item, null);
    _notify();
  }

  /// Works one item to its end: find its moments,
  /// then render the picked ones one at a time.
  /// Every ending — landed, moment-less, failed,
  /// cancelled — is written onto the item and into
  /// both memories; this never throws (the batch
  /// must survive any single video).
  Future<void> _runItem(BatchClipItem item) async {
    _current = item;
    final token = DirectClipToken();
    item.token = token;
    item.cancelRequested = false;
    item.failure = null;
    item.state = BatchClipItemState.finding;
    item.stage = 'Finding moments…';
    _persist();
    _notify();
    // The analysis this item stands on (kept for
    // the per-video session writes below).
    DirectClipAnalysis? analysis;
    try {
      analysis = await service.analyse(
        sourcePath: item.video.sourcePath,
        duration: item.video.duration,
        language: settings.language,
        token: token,
        onProgress: (fraction, stage) {
          item.stage = stage;
          _notify();
        },
      );
    } on DirectClipCancelled {
      // The user's own stop, or a cancel that landed
      // while listening.
      item.state = BatchClipItemState.cancelled;
      item.stage = '';
      _persist();
      _notify();
      _current = null;
      item.token = null;
      return;
    } catch (error) {
      // A named failure (a DirectClipException's own
      // words, or anything else's): it stands on the
      // row and the batch moves on.
      if (item.cancelRequested || token.isCancelled) {
        item.state = BatchClipItemState.cancelled;
      } else {
        item.state = BatchClipItemState.failed;
        item.failure = error is DirectClipException ? error.message : '$error';
      }
      item.stage = '';
      _persist();
      _notify();
      _current = null;
      item.token = null;
      return;
    }
    // The analysis landed: it is remembered for the
    // session writes, and the video's own session is
    // written now (the single flow's moment — see
    // _persistVideoSession), before any clip is made.
    _analyses[item.video.sourcePath] = analysis;
    _persistVideoSession(item, analysis);
    // A cancel that landed while the analysis was
    // finishing (its own checkpoints let it land):
    // the video ends here, its analysis already
    // written down for its own visit.
    if (token.isCancelled || item.cancelRequested) {
      item.state = BatchClipItemState.cancelled;
      item.stage = '';
      _persist();
      _notify();
      _current = null;
      item.token = null;
      return;
    }
    // The picked moments: the top [count] the
    // finder proposed, the single flow's own pick.
    final picked = pickTopMoments(analysis.moments, settings.count);
    item.clipTotal = picked.length;
    if (picked.isEmpty) {
      // No moments: said plainly on the row, and the
      // batch moves on — an outcome, not a failure.
      item.state = BatchClipItemState.noMoments;
      item.note = 'No moments found in this one';
      item.stage = '';
      _persist();
      _notify();
      _current = null;
      item.token = null;
      return;
    }
    // The moments already made (a resumed item's):
    // they are skipped, never made twice.
    final madeStarts = {for (final entry in item.made) entry.momentStartMs};
    item.state = BatchClipItemState.making;
    _persist();
    _notify();
    // The render failures this video met (the first
    // one's words are the row's; the count rides
    // with them).
    var renderFailures = 0;
    String? firstFailure;
    for (var k = 0; k < picked.length; k++) {
      final moment = picked[k];
      // Already made in an earlier run of this
      // item: stands, skipped.
      if (madeStarts.contains(moment.start.inMilliseconds)) continue;
      // A cancel asked between renders ends this
      // video here.
      if (token.isCancelled || item.cancelRequested) break;
      item.clipNumber = k + 1;
      item.stage = 'Making the clip…';
      _notify();
      try {
        final made = await service.render(
          sourcePath: item.video.sourcePath,
          sourceWidth: item.video.width,
          sourceHeight: item.video.height,
          sourceDuration: item.video.duration,
          moment: moment,
          // The batch's titles are the moments' own
          // proposed words (see the file header).
          title: moment.title,
          token: token,
          // The one settings pass, applied exactly as
          // the single sheet applies it: the kit
          // while My Brand stands, the resolved style
          // otherwise.
          brandKit: settings.styleId == ClipStyle.brandId ? brandKit : null,
          style: settings.styleId == ClipStyle.brandId ? null : style,
          sourceTitle: item.video.title,
          sourceAuthor: item.video.author,
          tightenPauses: settings.tightenPauses,
          factCard: settings.factCard,
          sourceViewCount: item.video.viewCount,
          hookTeaser: settings.hookTeaser,
          endCard: settings.endCard,
          captionPlacement: settings.captionPlacement,
          layoutChoice: settings.layout,
          onProgress: (fraction, stage) {
            item.stage = stage;
            _notify();
          },
        );
        // The clip is written down THE MOMENT it
        // lands (the wave 82 rule): into the item,
        // the batch's memory and the video's own
        // session — a finished clip can never vanish
        // with a closed app again.
        item.made.add(
          DirectClipMadeEntry(
            momentStartMs: moment.start.inMilliseconds,
            clip: made,
            used: false,
          ),
        );
        madeStarts.add(moment.start.inMilliseconds);
        _persist();
        _persistVideoSession(item, analysis);
        _notify();
      } on DirectClipCancelled {
        // The user's own stop: this video ends here.
        break;
      } on DirectClipException catch (error) {
        // This render failed: its words are kept and
        // the video moves on to its next moment (the
        // single flow's row rule, at batch scale).
        renderFailures++;
        firstFailure ??= error.message;
      } catch (error) {
        // Anything else: still named, still moving.
        renderFailures++;
        firstFailure ??= '$error';
      }
    }
    // The video's ending, from what actually stands.
    if (token.isCancelled || item.cancelRequested) {
      item.state = BatchClipItemState.cancelled;
    } else if (item.made.isEmpty && renderFailures > 0) {
      // Nothing landed and renders failed: the
      // video failed, with the first reason's words.
      item.state = BatchClipItemState.failed;
      item.failure = firstFailure;
    } else {
      item.state = BatchClipItemState.done;
      if (renderFailures > 0) {
        // Some clips landed and some did not: the
        // row says both halves, plainly.
        item.note = renderFailures == 1
            ? '1 clip could not be made: $firstFailure'
            : '$renderFailures clips could not be made: '
                  '$firstFailure';
      }
    }
    item.stage = '';
    item.clipNumber = 0;
    _persist();
    _persistVideoSession(item, analysis);
    _notify();
    _current = null;
    item.token = null;
  }

  /// Writes the batch's own memory (best-effort,
  /// fire-and-forget: the store's failures are its
  /// own to swallow, and the app's store does).
  void _persist() {
    final store = batchStore;
    if (store == null) return;
    unawaited(
      store
          .save(BatchClipSession(settings: settings, items: items))
          .catchError((_) {}),
    );
  }

  /// Writes one video's own Direct Clips session
  /// (the wave 82 memory) as the batch works it: the
  /// analysis the moment it lands, and again the
  /// moment each clip finishes — so the video's
  /// clips stand in its own Make Clips visit exactly
  /// as if the sheet had made them. A null
  /// [analysis] (a used-mark rewrite) falls back to
  /// the analysis this queue landed for the video;
  /// with neither standing, the write is skipped.
  void _persistVideoSession(BatchClipItem item, DirectClipAnalysis? analysis) {
    final store = sessionStore;
    // The analysis the session stands on (see the
    // note above).
    final landed = analysis ?? _analyses[item.video.sourcePath];
    if (store == null || landed == null) return;
    // The picked moments' starts (the visit's ticks:
    // the batch makes the picked set, so the sheet's
    // restore finds them ticked, minus the made).
    final picked = pickTopMoments(landed.moments, settings.count);
    final session = DirectClipSession(
      sourcePath: item.video.sourcePath,
      sourceDurationMs: item.video.duration.inMilliseconds,
      sourceWidth: item.video.width,
      sourceHeight: item.video.height,
      languageTag: settings.languageTag,
      styleId: settings.styleId,
      tightenPauses: settings.tightenPauses,
      factCard: settings.factCard,
      hookTeaser: settings.hookTeaser,
      endCard: settings.endCard,
      captionCentre: settings.captionCentre,
      analysis: landed,
      count: settings.count,
      tickedStartsMs: {
        for (final moment in picked) moment.start.inMilliseconds,
      },
      titles: const {},
      made: List.of(item.made),
    );
    unawaited(store.save(session).catchError((_) {}));
  }

  @override
  void dispose() {
    // The running work is braked: a queue never
    // leaves orphan work writing into the app's
    // folder after its screen is gone (the door's
    // own dispose rule). The batch's memory already
    // holds the standing — a reopened app restores
    // it, with the interrupted item waiting again.
    _disposed = true;
    final current = _current;
    if (current != null) {
      current.cancelRequested = true;
      current.token?.cancel();
      if (current.state == BatchClipItemState.finding) {
        service.cancelListening();
      } else if (current.state == BatchClipItemState.making) {
        service.cancelCurrentRun();
      }
    }
    super.dispose();
  }

  /// Notifies, unless the queue is already disposed
  /// (a landing callback can fire after the screen
  /// is gone; ChangeNotifier refuses a post-dispose
  /// call).
  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
