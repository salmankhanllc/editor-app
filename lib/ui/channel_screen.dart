// channel_screen.dart — the CHANNEL screen (wave 86):
// where a pasted YouTube channel link lands. The
// screen fetches the channel through the existing
// NewPipe engine (ClipperSource.fetchChannel — the
// same seam the video door uses), shows its name,
// picture and recent videos, and lets the user tick
// videos for the download queue
// (clipper/channel_download_queue.dart), which runs
// them one at a time in the best quality. Every
// finished download lands exactly like a home
// download: the same on-disk home, and the same next
// steps on its row — Make clips and Save to Gallery
// on the PlayCut home; "Use this video" in the pushed
// door, which pops with the download's facts.
//
// The honesty lines stand in the open, as everywhere
// in this app: downloads happen one at a time on this
// phone in the best quality, nothing is uploaded, a
// live video cannot be downloaded yet, and a failure
// is named on its own row — never silent.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../clipper/channel_download_queue.dart';
import '../clipper/clipper_source.dart';
import '../clipper/download_library.dart';
import '../engine/batch_clip_queue.dart';
import '../engine/cover_service.dart';
import '../engine/ai_moments.dart';
import '../engine/direct_clip_service.dart';
import '../engine/direct_clip_session.dart';
import '../engine/look_service.dart';
import '../storage/brand_store.dart';
import '../storage/look_store.dart';
import '../storage/media_saver.dart';
import 'app_theme.dart';
import 'batch_clips_screen.dart';
import 'clipper_screen.dart' show ClipperResult, formatClipperLength;
import 'cover_editor.dart';
import 'direct_clips_sheet.dart';

class ChannelScreen extends StatefulWidget {
  const ChannelScreen({
    super.key,
    required this.channelUrl,
    required this.source,
    this.directClipService,
    this.directClipSessionStore,
    this.brandStore,
    this.aiKeyStore,
    this.lookStore,
    this.lookService,
    this.mediaSaver,
    this.embedded = false,
    this.coverService,
    this.downloadLibraryStore,
    this.batchSessionStore,
  });

  // The canonical channel URL the pasted link named
  // (clipper_source.dart's extractYouTubeChannelUrl
  // built it).
  final String channelUrl;

  // The YouTube source: the one the home handed in
  // (tests pass a fake; the app passes its real one —
  // the same instance the video door uses).
  final ClipperSource source;

  // Optional Direct Clips service for a finished
  // download's "Make clips" (the home's seam; null =
  // no Make clips on this screen, like the door).
  final DirectClipService? directClipService;

  // Optional Direct Clips session store, handed to
  // the Make Clips sheet with the service.
  final DirectClipSessionStore? directClipSessionStore;

  // Optional My Brand kit store, handed to the sheet
  // the same way the door hands it.
  final BrandStore? brandStore;

  // Optional AI key store (wave 92): the user's own
  // Gemini key, read fresh for each sheet opening
  // like the kit above — through THIS injected store
  // (the shell builds it over the app's one key-value
  // store), never a fresh default: a default store's
  // platform read can hang a door that was handed
  // fakes. Null = no key on this door: the sheet
  // opens exactly as before the wave.
  final AiKeyStore? aiKeyStore;

  // Optional matched-looks store and reader (wave
  // 89), handed to the sheet the same way the door
  // hands them (the sheet's link fetcher is built
  // over this screen's own source).
  final LookStore? lookStore;
  final LookService? lookService;

  // Optional Gallery saver for the Save actions.
  // Null = the real platform saver.
  final MediaSaver? mediaSaver;

  // Optional Cover Maker service for a finished
  // download's "Make a cover" (wave 87). Null = the
  // screen builds the platform one from the Direct
  // Clips service's frame grabs and its saver; tests
  // hand in a fake.
  final CoverService? coverService;

  // True when the screen stands over the PlayCut
  // HOME (wave 85's embedded clipper): a finished
  // download's steps are Make clips / Save, the home's
  // own. False = the pushed door: a finished
  // download's step is "Use this video", popping this
  // screen with its facts for the door to hand back.
  final bool embedded;

  // Optional downloads record store (wave 90): the
  // home's list — a download landing here over the
  // home is written into it. Null = the platform
  // default store.
  final DownloadLibraryStore? downloadLibraryStore;

  // Optional Batch Clips session store (wave 90),
  // handed to the batch screen. Null = the platform
  // default store.
  final BatchClipSessionStore? batchSessionStore;

  @override
  State<ChannelScreen> createState() => _ChannelScreenState();
}

class _ChannelScreenState extends State<ChannelScreen> {
  // The channel's facts (null until the fetch lands).
  ClipperChannelInfo? _info;

  // True while the channel fetch runs.
  bool _loading = true;

  // The fetch failure's plain words ('' = none).
  String _error = '';

  // The ticked videos' ids: every downloadable video
  // starts ticked (the channel flow's whole point is
  // "the app downloads it all"), and the user unticks
  // what they do not want.
  final Set<String> _selected = {};

  // The download queue, once a download run has been
  // started (null = none yet: the rows are plain list
  // rows until then).
  ChannelDownloadQueue? _queue;

  // Per-row outcome lines for the landed actions (a
  // Save's answer, a Make clips note), by video id.
  final Map<String, String> _rowNotes = {};

  // The landed downloads already written into the
  // home's record (wave 90), by video id: a landing
  // is recorded once, however often the queue speaks
  // afterwards.
  final Set<String> _recordedDone = {};

  // The finished downloads' batch selection (wave
  // 90): whether the batch tick mode stands, and the
  // ticked finished videos' ids while it does.
  bool _batchMode = false;
  final Set<String> _batchPicked = {};

  // The Gallery saver: the one handed in (tests), or
  // the real platform saver.
  late final MediaSaver _saver = widget.mediaSaver ?? MediaSaver();

  @override
  void initState() {
    super.initState();
    // The fetch starts with the screen.
    unawaited(_fetch());
  }

  @override
  void dispose() {
    // The queue goes with the screen (its dispose
    // brakes a running download — no orphan writes).
    _queue?.dispose();
    super.dispose();
  }

  // The channel fetch: the engine reads the channel,
  // and its facts (or its failure's own words) land
  // on the screen.
  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final info = await widget.source.fetchChannel(widget.channelUrl);
      if (!mounted) return;
      setState(() {
        _info = info;
        _loading = false;
        // Every downloadable video starts ticked; a
        // live item cannot be downloaded and is never
        // ticked (its row says why).
        _selected
          ..clear()
          ..addAll([
            for (final video in info.videos)
              if (!video.isLive) video.videoId,
          ]);
      });
    } on ClipperException catch (error) {
      // A named failure: its own words become the line.
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (error) {
      // Anything else: still named, never silent.
      if (!mounted) return;
      setState(() {
        _error = 'Something went wrong: $error';
        _loading = false;
      });
    }
  }

  // The Download button: build the queue from the
  // ticked videos, in list order, and start it. A
  // queue already standing (a finished run) is
  // replaced — its landed items' files stay on the
  // phone either way.
  void _startDownloads() {
    final info = _info;
    if (info == null) return;
    // The ticked videos, in the list's order.
    final picked = [
      for (final video in info.videos)
        if (_selected.contains(video.videoId)) video,
    ];
    if (picked.isEmpty) return;
    // The old queue (if any) is retired first.
    _queue?.dispose();
    final queue = ChannelDownloadQueue(source: widget.source, videos: picked);
    queue.addListener(_onQueueChanged);
    setState(() => _queue = queue);
    unawaited(queue.start());
  }

  // The queue spoke: landed downloads over the home
  // are written into its record (wave 90), once
  // each, and the screen rebuilds so its rows tell
  // the new standing.
  void _onQueueChanged() {
    if (widget.embedded) {
      final queue = _queue;
      if (queue != null) {
        for (final item in queue.items) {
          if (item.state == ChannelQueueItemState.done &&
              !_recordedDone.contains(item.video.videoId)) {
            _recordedDone.add(item.video.videoId);
            _recordLanded(item);
          }
        }
      }
    }
    if (mounted) setState(() {});
  }

  // Writes one landed download into the home's
  // record (wave 90): its file and facts, with this
  // channel as its author. Best-effort, like every
  // memory here — a store that cannot write leaves
  // the download landed and the list unchanged.
  void _recordLanded(ChannelQueueItem item) {
    // The landed facts (the item only stands done
    // with all three).
    final file = item.file;
    final info = item.info;
    final option = item.option;
    if (file == null || info == null || option == null) return;
    // The store in force (the handed one, or the
    // platform default).
    final store =
        widget.downloadLibraryStore ?? createDefaultDownloadLibraryStore();
    unawaited(
      store
          .record(
            DownloadRecord(
              filePath: file.path,
              title: info.title,
              duration: info.duration,
              width: option.width,
              height: option.height,
              author: _info?.name,
              viewCount: item.video.viewCount,
              landedAtMs: DateTime.now().millisecondsSinceEpoch,
            ),
          )
          .catchError((_) {}),
    );
  }

  // The queue item a video's row speaks for (null
  // before any run, or for a video the run did not
  // include).
  ChannelQueueItem? _itemFor(String videoId) {
    final queue = _queue;
    if (queue == null) return null;
    for (final item in queue.items) {
      if (item.video.videoId == videoId) return item;
    }
    return null;
  }

  // A finished download's "Use this video" (the
  // pushed door): pop with its facts, exactly the
  // result a single download hands back.
  void _useItem(ChannelQueueItem item) {
    final file = item.file;
    final info = item.info;
    final option = item.option;
    if (file == null || info == null || option == null) return;
    Navigator.of(context).pop(
      ClipperResult(
        filePath: file.path,
        title: info.title,
        duration: info.duration,
        width: option.width,
        height: option.height,
      ),
    );
  }

  // The batch settings pass over [picked] finished
  // downloads (wave 90): the Make Clips sheet's batch
  // variant collects the one settings pass, and the
  // batch screen then runs it over the picked files.
  // A sheet closed without its Make button starts
  // nothing.
  Future<void> _openBatchSettings(List<ChannelQueueItem> picked) async {
    // The service (the mode's door only stands when
    // one was handed in, but stay safe).
    final service = widget.directClipService;
    if (service == null || picked.isEmpty) return;
    // The My Brand kit, loaded fresh for this pass
    // (the Make Clips habit).
    BrandKit? kit;
    try {
      kit = await widget.brandStore?.load();
    } catch (_) {
      kit = null;
    }
    if (!mounted) return;
    // The batch's videos, in the list's order, from
    // the picked downloads' own facts.
    final videos = [
      for (final item in picked)
        BatchClipVideo(
          sourcePath: item.file!.path,
          title: item.info!.title,
          duration: item.info!.duration,
          width: item.option!.width,
          height: item.option!.height,
          author: _info?.name,
          viewCount: item.video.viewCount,
        ),
    ];
    // The settings pass itself.
    final settings = await showModalBottomSheet<BatchClipSettings>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (sheetContext) => DirectClipsSheet.batch(
        videos: videos,
        introText:
            'These settings are used for '
            'every video in the batch: each '
            'video\u2019s strongest moments become '
            '9:16 clips in this style, one video at '
            'a time. It runs on this phone \u2014 '
            'nothing is uploaded. The videos '
            'themselves are not changed.',
        service: service,
        brandKit: kit,
        // The matched looks (wave 89): the shelf and
        // the reader ride to the batch pass too (a
        // saved look is a style like any other); the
        // match row itself does not stand in a batch.
        lookStore: widget.lookStore,
        lookService: widget.lookService,
        lookReferenceFetcher: widget.lookStore == null
            ? null
            : ClipperLookReferenceFetcher(widget.source),
      ),
    );
    if (!mounted || settings == null) return;
    // The tick mode is left behind: the batch is set.
    setState(() => _batchMode = false);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BatchClipsScreen(
          videos: videos,
          settings: settings,
          service: service,
          sessionStore: widget.directClipSessionStore,
          batchStore: widget.batchSessionStore,
          brandKit: kit,
          lookStore: widget.lookStore,
          // A finished batch clip's Save: the same
          // Gallery save the rows offer, under the
          // clip's own title.
          onUseClip: (made) async {
            await _saver.saveToGallery(
              made.filePath,
              made.title.isEmpty ? 'PlayCut clip' : made.title,
            );
          },
        ),
      ),
    );
  }

  // A finished download's Gallery save (the home):
  // the saver's own words land under the row either
  // way.
  Future<void> _saveItem(ChannelQueueItem item) async {
    final file = item.file;
    final info = item.info;
    if (file == null || info == null) return;
    try {
      final location = await _saver.saveToGallery(file.path, info.title);
      if (!mounted) return;
      setState(
        () => _rowNotes[item.video.videoId] =
            'Saved to your Gallery ($location).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _rowNotes[item.video.videoId] = 'That save did not happen: $e',
      );
    }
  }

  // A finished download's Make clips (the home): the
  // same sheet the home opens over its landed
  // download, over this file — a made clip's button
  // saves it to the Gallery, the home's standing
  // shape. The channel is the video's author, and the
  // sheet hears it (a style's title card names it).
  Future<void> _makeClips(ChannelQueueItem item) async {
    final service = widget.directClipService;
    final file = item.file;
    final info = item.info;
    final option = item.option;
    if (service == null || file == null || info == null || option == null) {
      return;
    }
    // The My Brand kit, loaded fresh for this visit
    // (the door's habit: the sheet offers what the
    // kit holds NOW; an unreadable store hands no
    // kit, never a stopped flow).
    BrandKit? kit;
    try {
      kit = await widget.brandStore?.load();
    } catch (_) {
      kit = null;
    }
    // The user's own AI key (wave 92), read fresh
    // for this visit like the kit: no key saved =
    // the sheet opens exactly as before the wave.
    var aiKey = '';
    try {
      aiKey = await widget.aiKeyStore?.load() ?? '';
    } catch (_) {
      aiKey = '';
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (sheetContext) => DirectClipsSheet(
        videoName: info.title,
        sourcePath: file.path,
        sourceDuration: info.duration,
        sourceWidth: option.width,
        sourceHeight: option.height,
        introText:
            'This finds the video\u2019s strongest '
            'moments and turns the ones you pick into '
            'short 9:16 clips, each with its title and '
            'captions. It runs on this phone \u2014 '
            'nothing is uploaded. The video itself is '
            'not changed.',
        service: service,
        sessionStore:
            widget.directClipSessionStore ??
            createDefaultDirectClipSessionStore(),
        brandKit: kit,
        // The AI picker + the user's key (wave 92):
        // the sheet shows its engine choice only
        // when the key is non-empty.
        ai: createDefaultMomentAi(),
        aiApiKey: aiKey,
        // The matched looks (wave 89): the shelf, the
        // reader, and the link fetcher over this
        // screen's own source.
        lookStore: widget.lookStore,
        lookService: widget.lookService,
        lookReferenceFetcher: widget.lookStore == null
            ? null
            : ClipperLookReferenceFetcher(widget.source),
        // The video's channel, for a style's title
        // card (wave 86).
        sourceAuthor: _info?.name,
        // The video's view count (wave 88): the
        // channel list's own stated count for this
        // video, for the Fact card's count-up.
        sourceViewCount: item.video.viewCount,
        useLabel: 'Save to Gallery',
        usedLabel: 'Saved',
        closeOnUse: false,
        onUseClip: (made) async {
          // The Gallery copy is the user's to keep:
          // the saver's own words answer, and a
          // failure throws its real reason up to the
          // sheet's row.
          await _saver.saveToGallery(
            made.filePath,
            made.title.isEmpty ? 'PlayCut clip' : made.title,
          );
        },
      ),
    );
  }

  // A finished download's Cover Maker (wave 87): the
  // cover editor over this file — the video's own
  // title standing in the field, the brand kit's look
  // when a kit stands (loaded fresh, the Make clips
  // habit). The video itself is never changed.
  Future<void> _makeCover(ChannelQueueItem item) async {
    final service = widget.directClipService;
    final file = item.file;
    final info = item.info;
    if (service == null || file == null || info == null) return;
    // The My Brand kit, loaded fresh for this visit
    // (the Make clips habit).
    BrandKit? kit;
    try {
      kit = await widget.brandStore?.load();
    } catch (_) {
      kit = null;
    }
    if (!mounted) return;
    // The cover working half: the one handed in, or
    // the platform one built from this screen's seams.
    final coverService =
        widget.coverService ??
        AppCoverService(grabFrame: service.grabFrame, saver: _saver);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CoverEditor(
          videoPath: file.path,
          videoDuration: info.duration,
          // A downloaded video has no moment: its own
          // title is the default (the defaulting rule).
          defaultTitle: coverDefaultTitle(
            momentTitle: '',
            videoTitle: info.title,
          ),
          accentArgb: coverAccentArgb(brandKit: kit),
          brandKit: kit,
          coverService: coverService,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // The screen's name: the channel's, once it is
        // known; the plain word until then.
        title: Text(_info?.name ?? 'Channel'),
      ),
      body: _buildBody(context),
    );
  }

  // The body by standing: loading, failed, or the
  // channel itself.
  Widget _buildBody(BuildContext context) {
    if (_loading) {
      // The fetch is running: a spinner and the plain
      // fact of what is happening.
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Reading the channel\u2026'),
          ],
        ),
      );
    }
    if (_error.isNotEmpty) {
      // The fetch failed: its own words, and a retry.
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error,
                key: const ValueKey<String>('channel-error'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const ValueKey<String>('channel-retry'),
                onPressed: () => unawaited(_fetch()),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    final info = _info;
    if (info == null) {
      // Neither loading nor failed nor loaded cannot
      // happen (the fetch always lands one way), but
      // the build must still answer something.
      return const SizedBox.shrink();
    }
    // The channel: its header, the queue's controls,
    // and its video list.
    return Column(
      children: [
        // The list scrolls; the download bar below
        // stays where the thumb can reach it.
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.page),
            children: [
              _buildHeader(context, info),
              const SizedBox(height: 16),
              // The standing honesty line: how the
              // queue works, printed before anything
              // runs.
              const Text(
                'Downloads run one at a time on this '
                'phone, each in its best quality \u2014 '
                'nothing is uploaded.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              if (info.videos.isEmpty)
                // A channel whose videos could not be
                // listed: said plainly, never an empty
                // silence.
                const Text(
                  'No videos could be listed for this '
                  'channel.',
                  key: ValueKey<String>('channel-empty'),
                )
              else
                for (final video in info.videos) ...[
                  _buildVideoRow(context, video),
                  const SizedBox(height: 8),
                ],
            ],
          ),
        ),
        // The download bar: the run's button, or its
        // standing while it runs.
        _buildDownloadBar(context, info),
      ],
    );
  }

  // The channel's header: its picture, its name, and
  // its subscriber count when YouTube states one.
  Widget _buildHeader(BuildContext context, ClipperChannelInfo info) {
    // The name's initial, for the picture's place when
    // no avatar stands (or none loads).
    final initial = info.name.isNotEmpty
        ? info.name.characters.first.toUpperCase()
        : '?';
    return Row(
      children: [
        // The channel's picture in a circle.
        CircleAvatar(
          radius: 28,
          backgroundImage: info.avatarUrl.isNotEmpty
              ? NetworkImage(info.avatarUrl)
              : null,
          onBackgroundImageError: info.avatarUrl.isNotEmpty ? (_, _) {} : null,
          child: info.avatarUrl.isEmpty ? Text(initial) : null,
        ),
        const SizedBox(width: 12),
        // The name and the count.
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(info.name, style: Theme.of(context).textTheme.titleMedium),
              if (info.subscriberCount != null)
                Text(
                  '${formatCompactCount(info.subscriberCount!)} '
                  'subscribers',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ],
    );
  }

  // One video's row: its tick, its thumbnail, its
  // title and facts — and, once a queue stands, its
  // standing in the run (progress, outcome, actions).
  Widget _buildVideoRow(BuildContext context, ClipperChannelVideo video) {
    // This video's queue item (null before a run).
    final item = _itemFor(video.videoId);
    // Whether the queue is mid-run: the ticks sleep
    // while it is (a run's set is fixed at its start).
    final running = _queue?.isRunning ?? false;
    return Card(
      key: ValueKey<String>('channel-video-${video.videoId}'),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The tick — a live video has none: it
                // cannot be downloaded yet. In the
                // batch mode (wave 90) the tick is the
                // batch's, and only a finished download
                // can be ticked.
                if (_batchMode)
                  if (item?.state == ChannelQueueItemState.done)
                    Material(
                      type: MaterialType.transparency,
                      child: Checkbox(
                        key: ValueKey<String>(
                          'channel-batch-tick-${video.videoId}',
                        ),
                        value: _batchPicked.contains(video.videoId),
                        onChanged: (ticked) {
                          setState(() {
                            if (ticked ?? false) {
                              _batchPicked.add(video.videoId);
                            } else {
                              _batchPicked.remove(video.videoId);
                            }
                          });
                        },
                      ),
                    )
                  else
                    const SizedBox(width: 40)
                else if (!video.isLive)
                  Material(
                    type: MaterialType.transparency,
                    child: Checkbox(
                      key: ValueKey<String>('channel-tick-${video.videoId}'),
                      value: _selected.contains(video.videoId),
                      onChanged: running
                          ? null
                          : (ticked) {
                              setState(() {
                                if (ticked ?? false) {
                                  _selected.add(video.videoId);
                                } else {
                                  _selected.remove(video.videoId);
                                }
                              });
                            },
                    ),
                  ),
                // The thumbnail, or its placeholder.
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 112,
                    height: 63,
                    child: video.thumbnailUrl.isEmpty
                        ? _thumbPlaceholder(context)
                        : Image.network(
                            video.thumbnailUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stack) =>
                                _thumbPlaceholder(context),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                // The title and the facts.
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _factsLine(video),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // The queue standing / landed actions, when
            // this video is in a run.
            if (item != null) ...[
              const SizedBox(height: 8),
              _buildItemStanding(context, item),
            ],
            // A landed action's outcome line.
            if (_rowNotes[video.videoId] != null) ...[
              const SizedBox(height: 6),
              Text(
                _rowNotes[video.videoId]!,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // The thumbnail's placeholder tile (no picture, or
  // one that would not load).
  Widget _thumbPlaceholder(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Icon(Icons.movie_outlined),
    );
  }

  // A video's facts line: its length, its view count
  // when stated — or the live word for a broadcast.
  String _factsLine(ClipperChannelVideo video) {
    if (video.isLive) return 'Live \u2014 not finished yet';
    // The parts that are known, joined plainly.
    final parts = <String>[
      if (video.duration > Duration.zero) formatClipperLength(video.duration),
      if (video.viewCount != null)
        '${formatCompactCount(video.viewCount!)} views',
    ];
    return parts.join(' \u00b7 ');
  }

  // A queue item's standing on its row: the waiting
  // word, the running progress with its Cancel, the
  // failure with its Retry, or the landed actions.
  Widget _buildItemStanding(BuildContext context, ChannelQueueItem item) {
    // In the batch mode (wave 90) a finished
    // download's own steps step aside: its batch
    // tick speaks for it.
    if (_batchMode && item.state == ChannelQueueItemState.done) {
      return const SizedBox.shrink();
    }
    switch (item.state) {
      case ChannelQueueItemState.waiting:
        return const Text('Waiting\u2026', style: TextStyle(fontSize: 12));
      case ChannelQueueItemState.working:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: LinearProgressIndicator(
                    key: ValueKey<String>(
                      'channel-progress-${item.video.videoId}',
                    ),
                    value: item.progress,
                  ),
                ),
                // The item's own stop.
                TextButton(
                  key: ValueKey<String>('channel-cancel-${item.video.videoId}'),
                  onPressed: () => _queue?.cancelItem(item.video.videoId),
                  child: const Text('Cancel'),
                ),
              ],
            ),
            Text(
              item.stage == ClipperDownloadStage.merging
                  ? 'Merging\u2026'
                  : (item.progress == null
                        ? 'Downloading\u2026'
                        : 'Downloading\u2026 '
                              '${(item.progress! * 100).round()}%'),
              style: const TextStyle(fontSize: 12),
            ),
          ],
        );
      case ChannelQueueItemState.failed:
        return Row(
          children: [
            Expanded(
              child: Text(
                'Could not download: ${item.failure}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
            TextButton(
              key: ValueKey<String>('channel-retry-item-${item.video.videoId}'),
              onPressed: () => _queue?.retryItem(item.video.videoId),
              child: const Text('Retry'),
            ),
          ],
        );
      case ChannelQueueItemState.cancelled:
        return Row(
          children: [
            const Expanded(
              child: Text('Cancelled.', style: TextStyle(fontSize: 12)),
            ),
            TextButton(
              key: ValueKey<String>('channel-retry-item-${item.video.videoId}'),
              onPressed: () => _queue?.retryItem(item.video.videoId),
              child: const Text('Retry'),
            ),
          ],
        );
      case ChannelQueueItemState.done:
        // Landed: the home's next steps, or the
        // door's Use.
        if (!widget.embedded) {
          return Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonal(
              key: ValueKey<String>('channel-use-${item.video.videoId}'),
              onPressed: () => _useItem(item),
              child: const Text('Use this video'),
            ),
          );
        }
        return Wrap(
          spacing: 8,
          children: [
            if (widget.directClipService != null)
              FilledButton.tonal(
                key: ValueKey<String>(
                  'channel-make-clips-${item.video.videoId}',
                ),
                onPressed: () => unawaited(_makeClips(item)),
                child: const Text('Make clips'),
              ),
            OutlinedButton(
              key: ValueKey<String>('channel-save-${item.video.videoId}'),
              onPressed: () => unawaited(_saveItem(item)),
              child: const Text('Save to Gallery'),
            ),
            // The video's cover (wave 87): its own
            // picture and title as a still, under the
            // same condition as Make clips (the cover
            // grabs its frames through that service).
            if (widget.directClipService != null)
              OutlinedButton(
                key: ValueKey<String>('channel-cover-${item.video.videoId}'),
                onPressed: () => unawaited(_makeCover(item)),
                child: const Text('Make a cover'),
              ),
          ],
        );
    }
  }

  // The download bar under the list: the Download
  // button with its count, or the run's standing with
  // its Cancel all.
  Widget _buildDownloadBar(BuildContext context, ClipperChannelInfo info) {
    final queue = _queue;
    // The batch mode's bar (wave 90): the ticked
    // finished downloads go to the batch settings
    // pass, and Done leaves the mode.
    if (_batchMode) {
      // The ticked finished downloads, in list order.
      final picked = [
        for (final item in queue?.items ?? const <ChannelQueueItem>[])
          if (item.state == ChannelQueueItemState.done &&
              _batchPicked.contains(item.video.videoId))
            item,
      ];
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Row(
            children: [
              Expanded(child: Text('${picked.length} picked for the batch')),
              TextButton(
                key: const ValueKey<String>('channel-batch-mode-off'),
                onPressed: () => setState(() {
                  _batchMode = false;
                  _batchPicked.clear();
                }),
                child: const Text('Done'),
              ),
              FilledButton(
                key: const ValueKey<String>('channel-batch-make'),
                onPressed: picked.isEmpty
                    ? null
                    : () => unawaited(_openBatchSettings(picked)),
                child: Text(
                  'Make clips from ${picked.length} '
                  'video${picked.length == 1 ? '' : 's'}',
                ),
              ),
            ],
          ),
        ),
      );
    }
    // A run standing (alive or finished): its summary
    // and, while it is alive, its stop.
    if (queue != null) {
      final running = queue.isRunning;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  running
                      ? 'Downloading\u2026 ${queue.doneCount} of '
                            '${queue.items.length} done'
                      : 'Downloaded ${queue.doneCount} of '
                            '${queue.items.length}',
                  key: const ValueKey<String>('channel-queue-status'),
                ),
              ),
              if (running)
                TextButton(
                  key: const ValueKey<String>('channel-cancel-all'),
                  onPressed: () => queue.cancelAll(),
                  child: const Text('Cancel all'),
                )
              else
                // A finished run can be run again for a
                // fresh tick set (the ticks stand free
                // again once no run is alive).
                FilledButton(
                  key: const ValueKey<String>('channel-download'),
                  onPressed: _selected.isEmpty ? null : _startDownloads,
                  child: Text('Download ${_selected.length} selected'),
                ),
              // The finished downloads' batch door
              // (wave 90): over the home, with clips
              // to make, a finished run offers the
              // batch tick mode beside the re-download.
              if (!running &&
                  widget.embedded &&
                  queue.doneCount > 0 &&
                  widget.directClipService != null)
                TextButton(
                  key: const ValueKey<String>('channel-batch-mode'),
                  onPressed: () => setState(() => _batchMode = true),
                  child: const Text('Make clips in batch'),
                ),
            ],
          ),
        ),
      );
    }
    // No run yet: the Download button, counting the
    // ticks.
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.page),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey<String>('channel-download'),
            onPressed: _selected.isEmpty ? null : _startDownloads,
            child: Text('Download ${_selected.length} selected'),
          ),
        ),
      ),
    );
  }
}

// A count in compact words: 950 stays "950", 12,300
// becomes "12K", 3,400,000 becomes "3.4M" — the shape
// channel pages themselves use, at one decimal where
// it earns it.
String formatCompactCount(int count) {
  if (count < 1000) return '$count';
  if (count < 1000000) {
    // Thousands: one decimal under 10K would pretend
    // to a precision the rounding does not have at
    // 100K+, so the decimal stands only below 100K.
    final k = count / 1000;
    return k < 100
        ? '${k.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')}K'
        : '${k.round()}K';
  }
  final m = count / 1000000;
  return '${m.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')}M';
}
