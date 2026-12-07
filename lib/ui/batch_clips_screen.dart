// batch_clips_screen.dart — the BATCH CLIPS screen
// (wave 90): a batch of downloaded videos being
// clipped under one settings pass, watched as it
// runs.
//
// The screen is a watcher over the batch queue
// (engine/batch_clip_queue.dart): one card per video
// with its standing in the run — waiting, finding
// its moments, making clip k of m, done with its
// clips standing under it, moment-less, failed with
// the failure's own words, cancelled — an overall
// line over the top, a Cancel on every live row, a
// Cancel all while the batch runs, and a Retry on
// every row that ended short. A finished clip's
// button is the caller's own hand (on the PlayCut
// home: Save to Gallery — the single flow's standing
// for a made clip there), and using one marks it in
// both of the batch's memories.
//
// The screen stands two ways: FRESH, over a new
// selection and the settings the batch sheet just
// collected (it starts as soon as it stands), and
// RESTORED, over the batch the store remembered
// from a closed app — finished work standing as
// finished, interrupted work waiting again, and a
// Carry on button instead of an automatic start (a
// reopened app shows the batch; the user restarts
// it, the single flow's restore habit).

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../engine/batch_clip_queue.dart';
import '../engine/direct_clip_service.dart';
import '../engine/direct_clip_session.dart';
import '../models/clip_style.dart';
import '../models/direct_clip.dart';
import '../storage/brand_store.dart';
import '../storage/look_store.dart';
import 'app_theme.dart';
import 'clipper_screen.dart' show formatClipperLength;

class BatchClipsScreen extends StatefulWidget {
  /// A fresh batch: [videos] clipped under
  /// [settings], starting as soon as the screen
  /// stands.
  const BatchClipsScreen({
    super.key,
    required List<BatchClipVideo> videos,
    required BatchClipSettings settings,
    required this.service,
    this.sessionStore,
    this.batchStore,
    this.brandKit,
    this.lookStore,
    this.onUseClip,
  }) : _freshVideos = videos,
       _freshSettings = settings,
       restoredSession = null;

  /// A restored batch: the remembered [session]
  /// stands as it was left; nothing runs until the
  /// user taps Carry on.
  const BatchClipsScreen.restored({
    super.key,
    required BatchClipSession session,
    required this.service,
    this.sessionStore,
    this.batchStore,
    this.brandKit,
    this.lookStore,
    this.onUseClip,
  }) : _freshVideos = null,
       _freshSettings = null,
       restoredSession = session;

  /// The fresh batch's videos and settings (null in
  /// restored mode — the session carries them).
  final List<BatchClipVideo>? _freshVideos;
  final BatchClipSettings? _freshSettings;

  /// The batch's videos, whichever door opened the
  /// screen: a fresh batch's own, or the restored
  /// session's rows in their order.
  List<BatchClipVideo> get videos =>
      _freshVideos ?? [for (final item in restoredSession!.items) item.video];

  /// The batch's settings, whichever door opened
  /// the screen.
  BatchClipSettings get settings => _freshSettings ?? restoredSession!.settings;

  /// The remembered batch (restored mode only).
  final BatchClipSession? restoredSession;

  /// The working half, behind its seam (the single
  /// flow's own service — a fake in tests).
  final DirectClipService service;

  /// The per-video session store the queue writes
  /// each video's own visit into. Null = the queue
  /// is built over the platform default.
  final DirectClipSessionStore? sessionStore;

  /// The batch's own session store. Null = the
  /// platform default.
  final BatchClipSessionStore? batchStore;

  /// The user's My Brand kit as the settings pass
  /// loaded it: it rides the renders while the
  /// settings' style is My Brand (the sheet's own
  /// rule). In restored mode it is reloaded by the
  /// caller the same way.
  final BrandKit? brandKit;

  /// The saved matched looks' shelf, for resolving
  /// a settings pass that picked a look. Null = no
  /// looks: a look id then resolves to nothing and
  /// the render's standing look rules.
  final LookStore? lookStore;

  /// Runs when a finished clip's button is tapped:
  /// the caller's hand for the made clip (the
  /// PlayCut home saves it to the Gallery). Null =
  /// the clips stand without buttons (their files
  /// are the user's either way, and each video's own
  /// Make Clips visit holds them).
  final Future<void> Function(MadeClip clip)? onUseClip;

  @override
  State<BatchClipsScreen> createState() => _BatchClipsScreenState();
}

class _BatchClipsScreenState extends State<BatchClipsScreen> {
  // The queue the screen watches (null while the
  // style resolution is still landing).
  BatchClipQueue? _queue;

  // Per-clip outcome lines for the Save hand (its
  // answer, or its failure's words), by clip path.
  final Map<String, String> _saveNotes = {};

  // True in restored mode (the session constructor
  // was used): the run waits for Carry on.
  bool get _restored => widget.restoredSession != null;

  @override
  void initState() {
    super.initState();
    // Build the queue (the style resolution reads
    // the look shelf first), then — fresh mode only
    // — start it.
    unawaited(_build());
  }

  @override
  void dispose() {
    // The queue goes with the screen (its dispose
    // brakes the running work — no orphan renders).
    _queue?.dispose();
    super.dispose();
  }

  // Builds the queue over the resolved style: the
  // settings' id names a built-in, My Brand (the
  // handed kit rides), or a saved look (read from
  // the shelf). An id that no longer resolves leaves
  // the style null — the render's standing look,
  // never a crash (the sheet's lenient habit).
  Future<void> _build() async {
    // The settings in force (the fresh pass, or the
    // remembered one — the widget's getter carries
    // whichever door opened the screen).
    final settings = widget.settings;
    // The resolved style (null for My Brand and for
    // an unresolvable id — see the note above).
    ClipStyle? style;
    if (settings.styleId == ClipStyle.brandId) {
      style = null;
    } else {
      style = ClipStyle.byId(settings.styleId);
      if (style == null && widget.lookStore != null) {
        try {
          final looks = await widget.lookStore!.load();
          for (final look in looks) {
            if (look.id == settings.styleId) {
              style = look.toStyle();
              break;
            }
          }
        } catch (_) {
          // An unreadable shelf: the standing look
          // rules (see the note above).
        }
      }
    }
    if (!mounted) return;
    // The queue, over the stores in force (the
    // handed ones, or the platform defaults).
    final sessionStore =
        widget.sessionStore ?? createDefaultDirectClipSessionStore();
    final batchStore =
        widget.batchStore ?? createDefaultBatchClipSessionStore();
    final queue = _restored
        ? BatchClipQueue.restored(
            service: widget.service,
            session: widget.restoredSession!,
            style: style,
            brandKit: widget.brandKit,
            sessionStore: sessionStore,
            batchStore: batchStore,
          )
        : BatchClipQueue(
            service: widget.service,
            settings: settings,
            videos: widget.videos,
            style: style,
            brandKit: widget.brandKit,
            sessionStore: sessionStore,
            batchStore: batchStore,
          );
    queue.addListener(_onQueueChanged);
    setState(() => _queue = queue);
    // A fresh batch starts as it stands; a restored
    // one waits for its Carry on.
    if (!_restored) unawaited(queue.start());
  }

  // The queue spoke: rebuild so its rows tell the
  // new standing.
  void _onQueueChanged() {
    if (mounted) setState(() {});
  }

  // A finished clip's Save: the caller's hand runs;
  // its success marks the clip used in both memories
  // (through the queue), and a failure names its
  // real reason under the clip — a clip is never
  // marked used for a thing that did not happen
  // (the sheet's own rule).
  Future<void> _saveClip(BatchClipItem item, MadeClip clip) async {
    final hand = widget.onUseClip;
    final queue = _queue;
    if (hand == null || queue == null) return;
    try {
      await hand(clip);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _saveNotes[clip.filePath] = 'That save did not happen: $e',
      );
      return;
    }
    if (!mounted) return;
    queue.markClipUsed(item, clip);
    setState(() => _saveNotes[clip.filePath] = 'Saved to your Gallery.');
  }

  // The Clear button: the stored batch record goes
  // (the clips themselves stay — they are the user's
  // files, standing in each video's own visit), and
  // the screen closes.
  Future<void> _clear() async {
    final store = widget.batchStore ?? createDefaultBatchClipSessionStore();
    await store.clear();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final queue = _queue;
    return Scaffold(
      appBar: AppBar(title: const Text('Batch Clips')),
      body: queue == null
          ? const Center(child: CircularProgressIndicator())
          : _buildBody(context, queue),
    );
  }

  // The batch itself: the summary bar over the
  // per-video cards.
  Widget _buildBody(BuildContext context, BatchClipQueue queue) {
    return Column(
      children: [
        // The summary bar: the run's standing and its
        // whole-batch controls.
        _buildSummary(context, queue),
        // The videos, one card each, scrolling.
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.page),
            children: [
              // The standing honesty line: how the
              // batch works, printed while it works.
              const Text(
                'Videos are clipped one at a time, on '
                'this phone — nothing is uploaded. '
                'Each clip\u2019s title is its '
                'moment\u2019s own spoken words.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < queue.items.length; i++) ...[
                _buildItemCard(context, queue, i),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // The summary bar: how far the batch stands, and
  // the whole-batch controls its standing allows —
  // Cancel all while it runs, Carry on for a
  // restored batch with work left, Clear when the
  // record may go.
  Widget _buildSummary(BuildContext context, BatchClipQueue queue) {
    // The standing words: finished of total, and
    // the clips the batch has made.
    final total = queue.items.length;
    final done = queue.doneCount;
    final clips = queue.clipsMade;
    final running = queue.isRunning;
    // A restored batch with work left waits for its
    // Carry on (a live queue that drained offers
    // none — nothing is left to carry).
    final canCarryOn =
        !running &&
        queue.items.any((item) => item.state == BatchClipItemState.waiting);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.page),
        child: Row(
          children: [
            Expanded(
              child: Text(
                running
                    ? 'Clipping\u2026 $done of $total videos '
                          'done \u00b7 $clips clip${clips == 1 ? '' : 's'} made'
                    : '$done of $total videos done \u00b7 '
                          '$clips clip${clips == 1 ? '' : 's'} made',
                key: const ValueKey<String>('batch-summary'),
              ),
            ),
            if (running)
              TextButton(
                key: const ValueKey<String>('batch-cancel-all'),
                onPressed: queue.cancelAll,
                child: const Text('Cancel all'),
              )
            else if (canCarryOn)
              FilledButton(
                key: const ValueKey<String>('batch-carry-on'),
                onPressed: () => unawaited(queue.start()),
                child: const Text('Carry on'),
              ),
            if (!running)
              TextButton(
                key: const ValueKey<String>('batch-clear'),
                onPressed: () => unawaited(_clear()),
                child: const Text('Clear'),
              ),
          ],
        ),
      ),
    );
  }

  // One video's card: its title and facts, its
  // standing in the run, and — once clips stand —
  // the clips themselves with their Save buttons.
  Widget _buildItemCard(BuildContext context, BatchClipQueue queue, int index) {
    final item = queue.items[index];
    final video = item.video;
    return Card(
      key: ValueKey<String>('batch-row-$index'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The video's name and facts.
            Text(
              video.title.isEmpty
                  ? video.sourcePath.split('/').last
                  : video.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              formatClipperLength(video.duration),
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            // The standing, by state.
            _buildItemStanding(context, queue, item, index),
            // A finished video's own note (some of its
            // clips could not be made), when one stands.
            if (item.note != null && item.state == BatchClipItemState.done) ...[
              const SizedBox(height: 4),
              Text(item.note!, style: const TextStyle(fontSize: 12)),
            ],
            // The finished clips, once any stand.
            for (var c = 0; c < item.made.length; c++) ...[
              const SizedBox(height: 8),
              _buildClipRow(context, item, c),
            ],
          ],
        ),
      ),
    );
  }

  // A video's standing, by state: the waiting word,
  // the running work with its Cancel, the outcomes
  // with their Retry where a retry can help.
  Widget _buildItemStanding(
    BuildContext context,
    BatchClipQueue queue,
    BatchClipItem item,
    int index,
  ) {
    switch (item.state) {
      case BatchClipItemState.waiting:
        return Row(
          children: [
            const Expanded(
              child: Text('Waiting\u2026', style: TextStyle(fontSize: 12)),
            ),
            TextButton(
              key: ValueKey<String>('batch-cancel-$index'),
              onPressed: () => queue.cancelItem(item.video.sourcePath),
              child: const Text('Cancel'),
            ),
          ],
        );
      case BatchClipItemState.finding:
      case BatchClipItemState.making:
        // The running work: which clip (while making)
        // and the work's own stage words, with its
        // stop.
        final making = item.state == BatchClipItemState.making;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const LinearProgressIndicator(),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    making
                        ? 'Making clip ${item.clipNumber} of '
                              '${item.clipTotal}'
                              '${item.stage.isEmpty ? '' : ' — ${item.stage}'}'
                        : (item.stage.isEmpty
                              ? 'Finding moments\u2026'
                              : item.stage),
                    key: ValueKey<String>('batch-state-$index'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                TextButton(
                  key: ValueKey<String>('batch-cancel-$index'),
                  onPressed: () => queue.cancelItem(item.video.sourcePath),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
        );
      case BatchClipItemState.done:
        return Text(
          'Done — ${item.madeCount} '
          'clip${item.madeCount == 1 ? '' : 's'} made',
          key: ValueKey<String>('batch-state-$index'),
          style: const TextStyle(fontSize: 12),
        );
      case BatchClipItemState.noMoments:
        return Row(
          children: [
            Expanded(
              child: Text(
                item.note ?? 'No moments found in this one',
                key: ValueKey<String>('batch-state-$index'),
                style: const TextStyle(fontSize: 12),
              ),
            ),
            TextButton(
              key: ValueKey<String>('batch-retry-$index'),
              onPressed: () => queue.retryItem(item.video.sourcePath),
              child: const Text('Retry'),
            ),
          ],
        );
      case BatchClipItemState.failed:
        return Row(
          children: [
            Expanded(
              child: Text(
                'Could not make clips: ${item.failure}',
                key: ValueKey<String>('batch-state-$index'),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
            TextButton(
              key: ValueKey<String>('batch-retry-$index'),
              onPressed: () => queue.retryItem(item.video.sourcePath),
              child: const Text('Retry'),
            ),
          ],
        );
      case BatchClipItemState.cancelled:
        return Row(
          children: [
            const Expanded(
              child: Text('Cancelled.', style: TextStyle(fontSize: 12)),
            ),
            TextButton(
              key: ValueKey<String>('batch-retry-$index'),
              onPressed: () => queue.retryItem(item.video.sourcePath),
              child: const Text('Retry'),
            ),
          ],
        );
    }
  }

  // One finished clip's row: its title and length,
  // its Save button (the caller's hand) or its Saved
  // mark, and the save's outcome line when one was
  // tried.
  Widget _buildClipRow(
    BuildContext context,
    BatchClipItem item,
    int clipIndex,
  ) {
    final entry = item.made[clipIndex];
    final clip = entry.clip;
    // The item's index in the queue (the row keys
    // speak in it).
    final itemIndex = _queue?.items.indexOf(item) ?? 0;
    return Row(
      children: [
        // The clip glyph.
        const Icon(Icons.movie_outlined, size: 20),
        const SizedBox(width: 8),
        // The clip's title and length.
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                clip.title.isEmpty ? 'Untitled clip' : clip.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
              Text(
                formatClipperLength(clip.duration),
                style: const TextStyle(fontSize: 12),
              ),
              // The save's outcome, when one was tried.
              if (_saveNotes[clip.filePath] != null)
                Text(
                  _saveNotes[clip.filePath]!,
                  style: const TextStyle(fontSize: 12),
                ),
            ],
          ),
        ),
        // The Save hand, or its used mark.
        if (widget.onUseClip != null)
          entry.used
              ? const Text('Saved', style: TextStyle(fontSize: 12))
              : FilledButton.tonal(
                  key: ValueKey<String>('batch-save-$itemIndex-$clipIndex'),
                  onPressed: () => unawaited(_saveClip(item, clip)),
                  child: const Text('Save to Gallery'),
                ),
      ],
    );
  }
}
