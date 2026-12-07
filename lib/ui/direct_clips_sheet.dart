// direct_clips_sheet.dart — the Make Clips sheet
// (wave 80): PlayCut's direct clips, from one downloaded
// video to a list of proposed moments to finished 9:16
// clips.
//
// The sheet is a guest in two homes (the Scene sheet's
// pattern): the PlayCut door, where it stands over a
// just-downloaded video, and the video editor's Trim
// panel, where it stands over the selected clip's
// source file. Everything it needs is handed in — the
// video's facts, the caller's own intro words for its
// home, the service behind its seam, and the Use hand
// (what a finished clip's button does in that home:
// open it in the editor, or add it to the project).
//
// The flow follows the app's standing law for automatic
// features (Perfect Cuts' shape): the finder PROPOSES,
// the user disposes. The analysis lists the moments
// first — thumbnail, span, length, the moment's own
// words as its proposed title (editable), and its score
// printed plainly — and nothing renders until the user
// ticks the moments they want and taps Make. A render
// that fails says why, on its own row, and never stops
// the rest of the batch.
//
// The honesty lines live here, where the user reads
// them: moments are picked ON THIS PHONE from loudness
// and speech — no AI picks them; a title is the
// moment's own spoken words, never invented; and when
// no words could be heard (none in the video, or the
// phone could not listen — the language-pack wording
// rides in the service's note), the moments are
// labelled loudness-only, with the reason standing in
// the open. Wave 81 adds the tier line: when the list
// came from the loudest-parts fallback (no second
// cleared the standing loudness line), the sheet says
// the video is evenly loud and these are simply its
// loudest parts.
//
// Wave 82 adds the sheet's MEMORY (engine/
// direct_clip_session.dart): the visit persists itself
// to disk as it happens — the analysis the moment it
// lands, every tick and title edit, and each finished
// clip the moment it completes — and a step log records
// the batch's stages as they start. On the feature's
// first phone run the app closed mid-batch and the
// whole visit vanished with the sheet's memory; now
// the sheet opens by restoring whatever stands in the
// store for this video, and an unfinished batch in the
// log becomes a plain recovery line saying exactly
// where it stopped. The store is best-effort: with no
// store handed in (older tests) or a store that cannot
// write, the sheet behaves exactly as it did before.
//
// Wave 87 adds two things: the "Cut the pauses" toggle
// (the sheet's dead-air choice — persisted in the
// session like the style, handed to every render, its
// line carrying the honest trade: pauses are cut on
// the full frame), and a finished clip's "Make a
// cover" button, which pushes the Cover Maker
// (ui/cover_editor.dart) over the clip.
//
// Wave 88 adds the "Fact card" toggle: the animated
// card of the source video's OWN known facts (engine/
// fact_card.dart), persisted like the pauses toggle
// and handed to every render with the view count the
// home knew. Its line is honest both ways: what the
// card carries when it can stand, and — when this
// video holds fewer than two known facts — the plain
// words saying so, with the switch asleep.
//
// Wave 89 adds three things: the "Hook teaser" and
// "End card" toggles (persisted like the others; the
// teaser opens the clip with the moment's peak and
// shifts everything after it, the card closes the
// clip with the channel's own name and the kit's
// logo — never a PlayCut mark), and the saved
// MATCHED LOOKS in the style picker: rows beside the
// shelf styles, selectable like any style, each with
// its own small delete, and a "Match a look…" row
// that pushes the match screen (ui/look_match_
// screen.dart). The looks stand only while the home
// hands a look store in.
//
// Wave 90 adds two things: the CAPTIONS choice (the
// standing place, or the frame's centre — persisted
// like the toggles, handed to every render as a
// placement only; its line carries the face-split
// rule in the open), and the sheet's BATCH VARIANT
// (the DirectClipsSheet.batch constructor): the same
// style picker, toggles, captions choice, language
// and a per-video count, collected as ONE settings
// pass over many videos and handed back to the
// caller as a BatchClipSettings — no analysis, no
// moment list, no title fields (a batch's titles are
// the moments' own proposed words, and the batch
// intro says so). The batch queue (engine/
// batch_clip_queue.dart) does the rest.

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../engine/batch_clip_queue.dart';
import '../engine/caption_recognizer.dart';
import '../engine/cover_service.dart';
import '../engine/direct_clip_moments.dart';
import '../engine/direct_clip_service.dart';
import '../engine/direct_clip_session.dart';
import '../engine/look_service.dart';
import '../models/clip_style.dart';
import '../models/direct_clip.dart';
import '../storage/brand_store.dart';
import '../storage/look_store.dart';
import '../storage/media_saver.dart';
import 'cover_editor.dart';
import 'look_match_screen.dart';

/// The Make Clips sheet. See the header for what is
/// handed in and how the two homes differ.
class DirectClipsSheet extends StatefulWidget {
  const DirectClipsSheet({
    super.key,
    required this.videoName,
    required this.sourcePath,
    required this.sourceDuration,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.introText,
    required this.service,
    this.sessionStore,
    this.brandKit,
    this.lookStore,
    this.lookService,
    this.lookReferenceFetcher,
    this.sourceAuthor,
    this.sourceViewCount,
    this.coverService,
    this.onClipMade,
    required this.useLabel,
    this.usedLabel = 'Added',
    required this.onUseClip,
    required this.closeOnUse,
    // The batch variant's videos (wave 90): left
    // null by every single-video visit (the named
    // batch constructor is the one that fills it).
    this.batchVideos,
  });

  /// The video's name, shown so the user knows whose
  /// moments these are.
  final String videoName;

  /// The video's file: the analysis reads exactly this
  /// file, whole.
  final String sourcePath;

  /// The video's length (the analysis's whole world).
  final Duration sourceDuration;

  /// The video's frame size in pixels (0 when unknown —
  /// the render then skips the face reading and frames
  /// the full picture).
  final int sourceWidth;
  final int sourceHeight;

  /// What happens, in the caller's words for its home
  /// (a download: its project still starts whole; an
  /// editor clip: the whole video it came from is what
  /// is looked through).
  final String introText;

  /// The working half, behind its seam (a fake in
  /// tests, the platform service in the app).
  final DirectClipService service;

  /// The visit's on-disk memory (wave 82): the store
  /// the analysis, ticks, titles and finished clips
  /// are written to as they happen, and read back when
  /// the sheet opens. Null = no memory (the sheet then
  /// behaves exactly as it did before wave 82); both
  /// real homes hand in the app-files store.
  final DirectClipSessionStore? sessionStore;

  /// The user's My Brand kit (wave 84), when the home
  /// hands one in: the sheet's Style picker offers it
  /// as the "My Brand" choice (only while the kit
  /// holds something a clip can wear — a logo, an
  /// accent colour, a default track), standing picked,
  /// and each render is handed the kit while it stands
  /// picked. Null = no kit: no such choice, plain
  /// styles only, exactly as before.
  final BrandKit? brandKit;

  /// The saved matched looks' shelf (wave 89), when
  /// the home hands one in: the picker lists the
  /// saved looks beside the shelf styles and offers
  /// the "Match a look…" row. Null = no looks: the
  /// picker stands exactly as before.
  final LookStore? lookStore;

  /// The look reader for the match screen (wave 89).
  /// Null = the sheet builds the production reader
  /// over the sheet's own service's frame grabber
  /// (the cover service's defaulting habit).
  final LookService? lookService;

  /// The pasted-link fetcher for the match screen
  /// (wave 89), when the home hands one in (the
  /// clipper doors build it over their source). Null
  /// = the match screen offers no link option.
  final LookReferenceFetcher? lookReferenceFetcher;

  /// The source video's channel (wave 86), when the
  /// home knows it: handed to every render with the
  /// video's own name ([videoName] is the title the
  /// homes hand in), so a style with a title card
  /// (Showcase) can name the video AND its channel.
  /// Null = not known (a picked file): the card then
  /// names the title alone.
  final String? sourceAuthor;

  /// The source video's view count (wave 88), when
  /// the home knows it: the Fact card's counting
  /// fact, handed to every render. Null = the
  /// extractor stated none (the home's own fetch, or
  /// a picked file): the card then carries no views
  /// row — and when too few facts remain, no card at
  /// all (see _factCardFactCount).
  final int? sourceViewCount;

  /// The Cover Maker's working half (wave 87), for a
  /// finished clip's "Make a cover" button. Null = the
  /// sheet builds the platform one from [service]'s
  /// frame grabs and the real Gallery saver; tests
  /// hand in a fake.
  final CoverService? coverService;

  /// Told about every clip the moment it lands (wave
  /// 82): the editor home lands each finished clip in
  /// the timeline THERE AND THEN, so a clip made before
  /// an interruption stands in the project even if its
  /// row was never "used". The PlayCut home leaves this
  /// null — its clips stand in the sheet's own results,
  /// written into the session the moment they land.
  final void Function(MadeClip clip)? onClipMade;

  /// The words on a finished clip's button, in this
  /// home ('Open in editor' / 'Add to project').
  final String useLabel;

  /// The words a used clip's button wears (wave 85):
  /// 'Added' in the editor home's language; the
  /// clipper home passes 'Saved', for its Gallery save.
  final String usedLabel;

  /// Runs when a finished clip's button is tapped: the
  /// caller's hand for the made clip (the shell starts
  /// its project; the editor adds it after the selected
  /// clip).
  final Future<void> Function(MadeClip clip) onUseClip;

  /// True when using a clip ends the whole flow (the
  /// PlayCut door: the sheet and the screen both close
  /// onto the made clip's project). False when the
  /// sheet stays open and the used row simply marks
  /// itself (the editor: more clips can be added).
  final bool closeOnUse;

  /// The BATCH variant's videos (wave 90): non-null
  /// turns the sheet into the one settings pass over
  /// many videos (see the file header and the batch
  /// constructor). Null — every single-video visit —
  /// leaves the sheet exactly as it was.
  final List<BatchClipVideo>? batchVideos;

  /// The batch variant (wave 90): the settings pass
  /// over [videos] — the style picker, the toggles,
  /// the captions choice, the language and a
  /// per-video count, with no analysis and no moment
  /// list. The sheet pops with the collected
  /// [BatchClipSettings]; the caller runs the batch.
  /// The single-video fields stand at inert defaults
  /// (no video is analysed here), and no session
  /// store stands (a batch visit keeps no single
  /// visit's memory — the batch queue keeps its own).
  const DirectClipsSheet.batch({
    super.key,
    required List<BatchClipVideo> videos,
    required this.introText,
    required this.service,
    this.brandKit,
    this.lookStore,
    this.lookService,
    this.lookReferenceFetcher,
  }) : batchVideos = videos,
       videoName = '',
       sourcePath = '',
       sourceDuration = Duration.zero,
       sourceWidth = 0,
       sourceHeight = 0,
       sessionStore = null,
       sourceAuthor = null,
       sourceViewCount = null,
       coverService = null,
       onClipMade = null,
       useLabel = '',
       usedLabel = 'Added',
       onUseClip = _batchNoUse,
       closeOnUse = false;

  @override
  State<DirectClipsSheet> createState() => _DirectClipsSheetState();
}

/// The batch variant's Use hand (wave 90): never
/// called — a batch sheet makes no clips, so no
/// clip's button can be tapped — but the field must
/// hold a hand, and an honest one does nothing.
Future<void> _batchNoUse(MadeClip clip) async {}

// The sheet's state: the language standing, the
// analysis in flight and its outcome, the picked list
// and the user's ticks and title edits over it, the
// thumbnails as they land, and the batch's progress
// and results.
class _DirectClipsSheetState extends State<DirectClipsSheet> {
  // The language the recogniser is asked for: the
  // sheet's picker, starting at English (the caption
  // seam's own default).
  CaptionLanguage _language = CaptionLanguage.english;

  // The style this visit's clips are made in (wave
  // 85): a built-in style's id, or ClipStyle.brandId
  // while the clips wear the user's My Brand kit. The
  // standing starts at My Brand when a kit with
  // something wearable was handed in (wave 84's
  // switch-ON default, kept), Classic otherwise; a
  // restored session's saved choice replaces it (see
  // _restoreSession). Set in initState.
  late String _styleId;

  // Whether the batch wears the user's kit: the
  // style standing on the brand choice.
  bool get _useBrand => _styleId == ClipStyle.brandId;

  // The "Cut the pauses" standing (wave 87): when on,
  // every render in the batch is handed the toggle and
  // the service cuts each moment's long silences out
  // (jump-cut, full frame — the toggle's own line says
  // so). Starts OFF; a restored session's saved choice
  // replaces it (see _restoreSession), and every flip
  // is written into the session like the other choices.
  bool _tightenPauses = false;

  // The "Fact card" standing (wave 88): when on, every
  // render in the batch is handed the toggle and the
  // service lays the animated card of this video's own
  // known facts over the clip. Starts OFF; a restored
  // session's saved choice replaces it, like the
  // pauses standing. The toggle can only stand while
  // the video holds enough known facts (see
  // _factCardAvailable) — its line says so when it
  // cannot.
  bool _factCard = false;

  // The "Hook teaser" standing (wave 89): when on,
  // every render in the batch opens with the
  // moment's peak 2 s, then plays the moment whole.
  // Starts OFF; a restored session's saved choice
  // replaces it, like the others.
  bool _hookTeaser = false;

  // The "End card" standing (wave 89): when on,
  // every render in the batch closes with a 2 s card
  // of the channel's name (and the kit's logo while
  // My Brand stands picked with one). Starts OFF;
  // restored like the others. The toggle can only
  // stand while the card would hold something (see
  // _endCardAvailable) — its line says so when it
  // cannot.
  bool _endCard = false;

  // The captions choice (wave 90): true while the
  // captions stand in the frame's CENTRE, false at
  // their standing place. Starts at the standing
  // place; a restored session's saved choice
  // replaces it, like the toggles, and every render
  // is handed it as a placement only (the strip's
  // timings never move with it).
  bool _captionCentre = false;

  // True while this sheet stands as the BATCH
  // variant (wave 90): the one settings pass over
  // many videos — no analysis, no list, no results;
  // its Make button hands the collected settings
  // back to the caller instead.
  bool get _batchMode => widget.batchVideos != null;

  // The saved matched looks (wave 89), loaded from
  // the handed-in look store when the sheet opens —
  // BEFORE the session restore, so a standing whose
  // id is a look's resolves to it. Empty while no
  // store was handed in.
  List<SavedLook> _looks = const [];

  // How many facts a Fact card over THIS video would
  // carry (wave 88): the pool's own count, from the
  // facts this sheet was handed — the video's title,
  // its channel, its view count, its length, its
  // frame size — plus the one fact every moment
  // always holds, its place in the video. The render
  // builds the true pool from the same facts (its
  // frame size read from the file's probe, the same
  // numbers for any real download); this count is
  // the toggle's gate, so the two must agree.
  int get _factCardFactCount {
    // The moment's place: every moment has one.
    var count = 1;
    if (widget.videoName.trim().isNotEmpty) count++;
    if ((widget.sourceAuthor ?? '').trim().isNotEmpty) count++;
    if (widget.sourceViewCount != null) count++;
    if (widget.sourceDuration > Duration.zero) count++;
    if (widget.sourceWidth > 0 && widget.sourceHeight > 0) count++;
    return count;
  }

  // True when a Fact card can stand over this video:
  // at least two known facts (engine/fact_card.dart's
  // rule — the same one the render stands on).
  bool get _factCardAvailable => _factCardFactCount >= 2;

  // Whether an End card over THIS video would hold
  // anything (wave 89): the card carries the
  // channel's name and the kit's logo, so it can
  // stand while either stands — the channel name
  // this sheet was handed, or a logo in the handed
  // kit. Neither: the card would be an empty black
  // frame, and the toggle sleeps with its line
  // saying so (the Fact card gate's own pattern).
  // In the batch variant (wave 90) the gate is the
  // batch's: ANY video's channel name, or the kit's
  // logo — a video with neither simply gets no card
  // when the batch runs (the render's own rule).
  bool get _endCardAvailable {
    if (_batchMode) {
      return widget.batchVideos!.any(
            (video) => (video.author ?? '').trim().isNotEmpty,
          ) ||
          widget.brandKit?.logoPath != null;
    }
    return (widget.sourceAuthor ?? '').trim().isNotEmpty ||
        widget.brandKit?.logoPath != null;
  }

  // The End card toggle's line (wave 90): what the
  // card carries when it can stand, and the plain
  // reason when it cannot — worded for one video, or
  // for the batch's videos while the batch variant
  // stands (a batch video with neither a channel
  // name nor a logo gets no card; the line says so).
  String get _endCardLine {
    if (!_endCardAvailable) {
      return _batchMode
          ? 'Nothing to put on a card for these '
                'videos — no channel names are known '
                'and no brand logo stands.'
          : 'Nothing to put on a card for '
                'this video — no channel name is '
                'known and no brand logo stands.';
    }
    if (_batchMode) {
      return 'Each clip closes with a 2-second '
          'card carrying its channel\u2019s name '
          '(and your brand logo while My Brand is '
          'picked) — the clip grows by those 2 '
          'seconds. A video with neither gets no '
          'card.';
    }
    return 'Each clip closes with a 2-second '
        'card carrying the channel\u2019s '
        'name (and your brand logo while '
        'My Brand is picked) — the clip '
        'grows by those 2 seconds.';
  }

  // The style the render (and the cover) runs with
  // (wave 89): a built-in by id, a saved look's built
  // style, or null while the standing is My Brand
  // (the kit then rides instead, as it always has) or
  // an id nothing answers to anymore (a look deleted
  // elsewhere — the render falls back to the
  // standing look, never a crash).
  ClipStyle? _pickedStyle() {
    // A built-in answers first.
    final builtIn = ClipStyle.byId(_styleId);
    if (builtIn != null) return builtIn;
    // A saved look answers by its id.
    for (final look in _looks) {
      if (look.id == _styleId) return look.toStyle();
    }
    return null;
  }

  // True while an analysis is listening.
  bool _analysing = false;

  // The running job's progress and stage words (the
  // analysis's and the batch's alike — only one runs
  // at a time).
  double _progress = 0;
  String _stage = '';

  // The analysis in flight's brake (null between jobs).
  DirectClipToken? _analyseToken;

  // The last analysis (null until one lands).
  DirectClipAnalysis? _analysis;

  // The last analysis failure, in plain words
  // ('' = none).
  String _error = '';

  // A line for the user's last misstep or a stopped
  // job ('' = none).
  String _message = '';

  // How many moments the list shows: the count choice,
  // re-picked purely from the analysis when it changes
  // (no second listen — the analysis already holds
  // every candidate).
  int _count = defaultClipCount;

  // The moments the list currently shows (the picked
  // top [_count] of the analysis, strongest first).
  List<ClipMoment> _picked = const [];

  // The moments ticked for making (starts as all of
  // the picked — the list is a proposal the user trims,
  // like Perfect Cuts' ticks).
  final Set<ClipMoment> _ticked = {};

  // The title fields, one per picked moment (created
  // when the list lands; a moment still picked across a
  // count change keeps its field and its edits).
  final Map<ClipMoment, TextEditingController> _titles = {};

  // Every title field ever created, for disposal (a
  // field leaves _titles when its moment leaves the
  // list, but its controller is still ours to close).
  final List<TextEditingController> _allControllers = [];

  // The moment rows' thumbnails, by moment (a missing
  // entry = still grabbing, or the grab failed — the
  // row then shows its placeholder tile).
  final Map<ClipMoment, String> _thumbs = {};

  // True while the Make batch is rendering.
  bool _making = false;

  // The batch's brake (null between batches).
  DirectClipToken? _makeToken;

  // The batch's failures, by moment: a failed render
  // writes its real reason here and the batch moves on.
  final Map<ClipMoment, String> _failures = {};

  // The finished clips, in the order they were made.
  final List<MadeClip> _results = [];

  // The finished clips already used (the editor home's
  // "Added" mark; the PlayCut home closes on use, so
  // its set stays empty).
  final Set<String> _used = {};

  // The results' thumbnails, by file path.
  final Map<String, String> _resultThumbs = {};

  // Which moment each finished clip was made from, by
  // the clip's file path (wave 82): the session store
  // keys a made clip to its moment by the moment's
  // start, so the restore can match them back — and a
  // clip whose moment is already made is not ticked
  // again.
  final Map<String, int> _madeMoments = {};

  // The recovery line (wave 82): what an interrupted
  // previous visit's step log says, in plain words,
  // standing at the top of the sheet ('' = the log
  // showed no unfinished batch).
  String _recoveryLine = '';

  // The face reader's note (wave 82): printed once when
  // a made clip reports its face reading could not run
  // ('' = not printed / nothing to say).
  String _faceNote = '';

  // The step log's write chain (wave 82): appends are
  // async, so each one queues behind the last — the
  // log's lines land in the order they were written.
  Future<void> _logChain = Future<void>.value();

  @override
  void initState() {
    super.initState();
    // The style's first standing (wave 85): My Brand
    // while a wearable kit was handed in, Classic
    // otherwise. A restored session may replace it.
    _styleId = (widget.brandKit?.hasWearableBrand ?? false)
        ? ClipStyle.brandId
        : ClipStyle.classic.id;
    // Wave 82: restore whatever a previous visit over
    // this same video left in the store (see the file
    // header). Fire and forget: the sheet stands at
    // once, and the restore lands when it lands.
    // Wave 89: the looks load FIRST (a restored
    // standing may name a look's id) — see
    // _loadLooksThenRestore.
    unawaited(_loadLooksThenRestore());
  }

  // Loads the saved looks (wave 89), then restores
  // the session — the wave-82 restore with the looks
  // first. A shelf that cannot be read reads as no
  // looks: the picker simply stands without them.
  Future<void> _loadLooksThenRestore() async {
    // The store (null = this home keeps no looks:
    // nothing to load).
    final store = widget.lookStore;
    if (store != null) {
      try {
        final looks = await store.load();
        if (mounted) setState(() => _looks = looks);
      } catch (_) {
        // An unreadable shelf reads as no looks,
        // never a crash (the store's own rule too).
      }
    }
    if (!mounted) return;
    await _restoreSession();
  }

  // ---- the memory (wave 82) ---------------------------

  // Adds one line to the step log, behind the writes
  // already queued (see _logChain). A store that
  // cannot write simply does not — the log is a safety
  // net, never a gate.
  void _log(String line) {
    // The store in force (none = no memory).
    final store = widget.sessionStore;
    if (store == null) return;
    _logChain = _logChain.then((_) => store.appendLog(line)).catchError((_) {});
  }

  // Writes the visit as it now stands into the store
  // (wave 82): the analysis, the count, the ticks, the
  // title fields' words and the finished clips with
  // their used marks. Called the moment anything worth
  // keeping changes. Fire and forget, like the log.
  void _persistSession() {
    final store = widget.sessionStore;
    final analysis = _analysis;
    if (store == null || analysis == null) return;
    final session = DirectClipSession(
      sourcePath: widget.sourcePath,
      sourceDurationMs: widget.sourceDuration.inMilliseconds,
      sourceWidth: widget.sourceWidth,
      sourceHeight: widget.sourceHeight,
      languageTag: _language.tag,
      styleId: _styleId,
      tightenPauses: _tightenPauses,
      factCard: _factCard,
      hookTeaser: _hookTeaser,
      endCard: _endCard,
      captionCentre: _captionCentre,
      analysis: analysis,
      count: _count,
      tickedStartsMs: {
        for (final moment in _ticked) moment.start.inMilliseconds,
      },
      titles: {
        for (final entry in _titles.entries)
          entry.key.start.inMilliseconds: entry.value.text,
      },
      made: [
        for (final clip in _results)
          DirectClipMadeEntry(
            momentStartMs: _madeMoments[clip.filePath] ?? 0,
            clip: clip,
            used: _used.contains(clip.filePath),
          ),
      ],
    );
    unawaited(store.save(session).catchError((_) {}));
  }

  // The step key a render stage's words map to (wave
  // 82): the log speaks in these short keys, and the
  // recovery line turns the last one back into plain
  // words (see direct_clip_session.dart).
  String _stepKeyFor(String stage) {
    if (stage.contains('face')) return 'face';
    if (stage.contains('Cutting')) return 'cut';
    if (stage.contains('Stacking')) return 'layout';
    if (stage.contains('Drawing')) return 'draw';
    if (stage.contains('Making the clip')) return 'make';
    // The render's last word is its own step (wave 82):
    // a death after the export, before the sheet could
    // write "saved", reads as stopped while finishing —
    // never as a fresh "preparing".
    if (stage == 'Done') return 'finishing';
    return 'working';
  }

  // Restores a previous visit over THIS video from the
  // store (wave 82): its analysis stands the list up
  // again, its ticks and title edits come back, its
  // finished clips stand in the results (the ones whose
  // files still exist), and an unfinished batch in its
  // step log becomes the recovery line. A session for
  // another video, or none, leaves the sheet as it was.
  Future<void> _restoreSession() async {
    final store = widget.sessionStore;
    if (store == null) return;
    final session = await store.load();
    if (!mounted || session == null) return;
    if (session.sourcePath != widget.sourcePath) return;
    // The finished clips that still stand on disk, and
    // the moments they were made from.
    final made = <MadeClip>[];
    final usedPaths = <String>{};
    final madeStarts = <int>{};
    for (final entry in session.made) {
      if (await File(entry.clip.filePath).exists()) {
        made.add(entry.clip);
        madeStarts.add(entry.momentStartMs);
        _madeMoments[entry.clip.filePath] = entry.momentStartMs;
        if (entry.used) usedPaths.add(entry.clip.filePath);
      }
    }
    if (!mounted) return;
    setState(() {
      _language = CaptionLanguage.values.firstWhere(
        (language) => language.tag == session.languageTag,
        orElse: () => CaptionLanguage.english,
      );
      // The visit's style comes back (wave 85): the
      // saved choice stands again when it still can —
      // a built-in by its id, or My Brand while a
      // wearable kit stands in THIS visit too. A saved
      // choice that can no longer stand (the kit is
      // gone, the id unknown) leaves the opening
      // standing untouched.
      final savedStyle = session.styleId;
      if (savedStyle == ClipStyle.brandId &&
          (widget.brandKit?.hasWearableBrand ?? false)) {
        _styleId = ClipStyle.brandId;
      } else if (ClipStyle.byId(savedStyle) != null) {
        _styleId = savedStyle!;
      } else if (savedStyle != null &&
          _looks.any((look) => look.id == savedStyle)) {
        // A saved look's id (wave 89): the look stands
        // again while it is still on the shelf (the
        // looks loaded before this restore — see
        // initState). A deleted look leaves the
        // opening standing untouched, like a gone
        // kit.
        _styleId = savedStyle;
      }
      // The Cut the Pauses standing comes back too
      // (wave 87): the saved choice, exactly as left.
      _tightenPauses = session.tightenPauses;
      // The Fact card standing comes back with it
      // (wave 88): the saved choice, exactly as left.
      _factCard = session.factCard;
      // The Hook teaser and End card standings come
      // back too (wave 89): the saved choices,
      // exactly as left.
      _hookTeaser = session.hookTeaser;
      _endCard = session.endCard;
      // The captions choice comes back too (wave
      // 90): the saved place, exactly as left.
      _captionCentre = session.captionCentre;
      _analysis = session.analysis;
      _count = session.count;
      _standList();
      // The ticks come back as they were left, minus
      // the moments already made (their clips stand in
      // the results; making them again would duplicate).
      _ticked
        ..clear()
        ..addAll(
          _picked.where(
            (moment) =>
                session.tickedStartsMs.contains(moment.start.inMilliseconds) &&
                !madeStarts.contains(moment.start.inMilliseconds),
          ),
        );
      // The title edits come back into their fields.
      for (final moment in _picked) {
        final saved = session.titles[moment.start.inMilliseconds];
        if (saved != null) _titles[moment]?.text = saved;
      }
      _results.addAll(made);
      _used.addAll(usedPaths);
      // A restored clip whose face reading had failed
      // brings the reader's note back with it.
      if (made.any((clip) => clip.faceCheckFailed)) {
        _faceNote = _faceReaderNote;
      }
    });
    // The restored rows' and results' pictures.
    _grabThumbs();
    for (final clip in made) {
      _grabResultThumb(clip);
    }
    // The recovery line: the previous visit's log,
    // read for an unfinished batch.
    final lines = await store.readLog();
    if (!mounted) return;
    final line = directClipRecoveryLine(
      lines,
      finishedCount: made.length,
      remainingCount: _tickedMoments.length,
    );
    if (line != null) {
      setState(() => _recoveryLine = line);
    }
  }

  @override
  void dispose() {
    // Close every title field ever created.
    for (final controller in _allControllers) {
      controller.dispose();
    }
    // The grabbed thumbnails are scratch: they go with
    // the sheet (the made clips themselves stay — they
    // are the user's files now).
    for (final path in [..._thumbs.values, ..._resultThumbs.values]) {
      try {
        File(path).deleteSync();
      } catch (_) {
        // Already gone: nothing to clean.
      }
    }
    super.dispose();
  }

  // The Find flow: listen to the whole video (loudness,
  // then words), then stand the list up. Nothing is
  // made here — the list waits for ticks and the Make
  // tap (the feature's design law).
  Future<void> _find() async {
    // One analysis at a time: a second Find while one
    // is running starts NOTHING. The button sleeps
    // while analysing too, but the flow itself refuses
    // — wave 81's phone lesson: repeated taps must never
    // pile analyses up on top of each other.
    if (_analysing) return;
    // A new analysis begins a new story in the step
    // log (wave 82): the old visit's log is retired,
    // and this run's first line is written.
    final store = widget.sessionStore;
    if (store != null) {
      _logChain = _logChain.then((_) => store.startLog()).catchError((_) {});
      _log('analysis started');
    }
    // A fresh attempt retires the old list and lines AT
    // ONCE (wave 81): the previous analysis, its picked
    // list, its ticks, titles, thumbnails and failures
    // all go before the new listening starts, so nothing
    // stale — an old list, an old "no moments" verdict —
    // stands on screen under the running progress. (The
    // clips already MADE stay: they are finished files,
    // not an old answer.)
    for (final path in _thumbs.values) {
      try {
        File(path).deleteSync();
      } catch (_) {
        // Already gone: nothing to clean.
      }
    }
    final token = DirectClipToken();
    setState(() {
      _analyseToken = token;
      _analysing = true;
      _progress = 0;
      _stage = '';
      _error = '';
      _message = '';
      _analysis = null;
      _recoveryLine = '';
      _picked = const [];
      _ticked.clear();
      _titles.clear();
      _thumbs.clear();
      _failures.clear();
    });
    try {
      // The analysis itself, through the seam.
      final analysis = await widget.service.analyse(
        sourcePath: widget.sourcePath,
        duration: widget.sourceDuration,
        language: _language,
        token: token,
        onProgress: (fraction, stage) {
          if (mounted) {
            setState(() {
              _progress = fraction;
              _stage = stage;
            });
          }
        },
      );
      // The sheet may be gone by now.
      if (!mounted) return;
      setState(() {
        _analysing = false;
        _analysis = analysis;
        _standList();
      });
      // The visit writes itself down the moment the
      // analysis lands (wave 82): if anything closes
      // the app from here on, this list is what the
      // next opening restores.
      _log('analysis done');
      _persistSession();
      // The rows' pictures, grabbed one by one.
      _grabThumbs();
    } on DirectClipCancelled {
      // The user's own stop: said plainly, no error.
      _log('analysis stopped');
      if (!mounted) return;
      setState(() {
        _analysing = false;
        _message = 'Stopped — nothing was changed.';
      });
    } on DirectClipException catch (e) {
      // A named failure: its own words (LESSONS.md
      // rule 3) — never a generic "failed".
      _log('analysis stopped');
      if (!mounted) return;
      setState(() {
        _analysing = false;
        _error = e.message;
      });
    } catch (e) {
      // Anything else: still named, never silent.
      _log('analysis stopped');
      if (!mounted) return;
      setState(() {
        _analysing = false;
        _error = '$e';
      });
    }
  }

  // The analysis Cancel: the token stops the work
  // between stages, and the listening is stopped NOW
  // through the service's own brake.
  void _cancelAnalyse() {
    _analyseToken?.cancel();
    widget.service.cancelListening();
  }

  // Stands the picked list up from the standing
  // analysis at the standing count: the pick is pure,
  // the ticks start full, and each picked moment gets
  // its title field (a still-picked moment keeps the
  // field — and the edits — it already had).
  void _standList() {
    // The analysis this list reads (none yet: no list).
    final analysis = _analysis;
    if (analysis == null) {
      _picked = const [];
      return;
    }
    _picked = pickTopMoments(analysis.moments, _count);
    _ticked
      ..clear()
      ..addAll(_picked);
    // The fields: drop the ones whose moment left,
    // create the ones newly arrived.
    _titles.removeWhere((moment, _) => !_picked.contains(moment));
    for (final moment in _picked) {
      if (!_titles.containsKey(moment)) {
        // The field starts on the proposed title — the
        // moment's own words, ready to edit.
        final controller = TextEditingController(text: moment.title);
        _titles[moment] = controller;
        _allControllers.add(controller);
      }
    }
  }

  // Grabs the picked moments' thumbnails (one frame at
  // each moment's peak), one by one: a landed grab
  // paints its row; a failed one leaves the row's
  // placeholder — a missing picture never blocks the
  // list.
  Future<void> _grabThumbs() async {
    for (final moment in _picked) {
      // Already held (a count change re-picks): skip.
      if (_thumbs.containsKey(moment)) continue;
      try {
        final path = await widget.service.grabFrame(
          videoPath: widget.sourcePath,
          at: moment.peakAt,
        );
        if (!mounted) {
          // The sheet went away mid-grab: the frame is
          // scratch with no owner — delete it here.
          try {
            await File(path).delete();
          } catch (_) {
            // Already gone: nothing to clean.
          }
          return;
        }
        setState(() => _thumbs[moment] = path);
      } catch (_) {
        // The placeholder stands (see above).
      }
    }
  }

  // ---- the batch --------------------------------------

  // The ticked moments, in the list's order.
  List<ClipMoment> get _tickedMoments => [
    for (final moment in _picked)
      if (_ticked.contains(moment)) moment,
  ];

  // The Make flow: render the ticked moments one by
  // one. Each success lands in the results; each
  // failure writes its reason on its row and the batch
  // moves on; a cancel stops the batch after the
  // running render's stage answers, keeping whatever
  // was already made.
  Future<void> _make() async {
    // The ticked set, in list order.
    final ticked = _tickedMoments;
    if (ticked.isEmpty) {
      // Nothing ticked: say so instead of silently
      // doing nothing (the Perfect Cuts habit).
      setState(() {
        _message = 'Tick at least one moment to make its clip.';
      });
      return;
    }
    // The batch begins.
    final token = DirectClipToken();
    setState(() {
      _makeToken = token;
      _making = true;
      _message = '';
      _progress = 0;
      _stage = '';
    });
    // The batch writes itself into the step log and
    // the session (wave 82): if the app dies mid-batch,
    // the log's last line says where it stopped, and
    // the session holds every clip finished by then.
    _log('batch started: ${ticked.length}');
    _persistSession();
    // One render at a time, in list order.
    for (var i = 0; i < ticked.length; i++) {
      // A cancel asked between renders ends the batch.
      if (token.isCancelled) break;
      final moment = ticked[i];
      // The title this render wears: the field's words,
      // trimmed (an emptied field = no title at all).
      final title = _titles[moment]?.text.trim() ?? moment.title;
      setState(() {
        _stage = 'Clip ${i + 1} of ${ticked.length}';
        _progress = 0;
      });
      // This clip's first step-log line (wave 82), and
      // the step the render last reported (its changes
      // are logged as they come).
      _log('clip ${i + 1} of ${ticked.length}: working');
      var lastStep = 'working';
      try {
        final made = await widget.service.render(
          sourcePath: widget.sourcePath,
          sourceWidth: widget.sourceWidth,
          sourceHeight: widget.sourceHeight,
          sourceDuration: widget.sourceDuration,
          moment: moment,
          title: title,
          token: token,
          // The My Brand kit (wave 84), while the
          // sheet's Style picker stands on My Brand:
          // the clip wears the kit's logo, accent and
          // default track. Any other style (or no kit
          // handed in): null, and the picked style's
          // own knobs ride the render instead (wave 85).
          brandKit: _useBrand ? widget.brandKit : null,
          // The picked style (wave 85; wave 89: a
          // saved look resolves here too — see
          // _pickedStyle).
          style: _pickedStyle(),
          // The source video's own title and channel
          // (wave 86), for a style's title card: the
          // title is the name this sheet was handed
          // (the video's own title on the download
          // homes), the channel the home's own fact.
          sourceTitle: widget.videoName,
          sourceAuthor: widget.sourceAuthor,
          // The Cut the Pauses standing (wave 87):
          // the service cuts the moment's long
          // silences and remaps its timings when it
          // stands on.
          tightenPauses: _tightenPauses,
          // The Fact card standing (wave 88), with
          // the view count the home knew: the service
          // lays the animated card of this video's
          // own facts over the clip when it stands on.
          factCard: _factCard,
          sourceViewCount: widget.sourceViewCount,
          // The Hook teaser and End card standings
          // (wave 89): the service opens the clip with
          // the moment's peak and closes it with the
          // channel's card when they stand on.
          hookTeaser: _hookTeaser,
          endCard: _endCard,
          // The captions choice (wave 90): where the
          // caption band stands on the frame — a
          // placement only; the strip's timings are
          // the standing ones either way.
          captionPlacement: _captionCentre
              ? DirectClipCaptionPlacement.centre
              : DirectClipCaptionPlacement.standard,
          onProgress: (fraction, stage) {
            // The step log hears each new stage as it
            // starts (wave 82): the log's last line is
            // where a sudden death stopped.
            final step = _stepKeyFor(stage);
            if (step != lastStep) {
              lastStep = step;
              _log('clip ${i + 1} of ${ticked.length}: $step');
            }
            if (mounted) {
              setState(() {
                _progress = fraction;
                _stage = 'Clip ${i + 1} of ${ticked.length} — $stage';
              });
            }
          },
        );
        // The sheet may be gone by now.
        if (!mounted) return;
        // The clip is written down THE MOMENT it lands
        // (wave 82): its moment is remembered, the step
        // log hears it saved, and the session is saved
        // with it standing in the results — a finished
        // clip can never vanish with the sheet again.
        _madeMoments[made.filePath] = moment.start.inMilliseconds;
        setState(() {
          _results.add(made);
          _failures.remove(moment);
          // The face reader's note, the first time a
          // clip reports its reading could not run.
          if (made.faceCheckFailed && _faceNote.isEmpty) {
            _faceNote = _faceReaderNote;
          }
        });
        _log('clip ${i + 1} of ${ticked.length}: saved');
        _persistSession();
        // The host hears about the clip the moment it
        // lands (wave 82): the editor home lands it in
        // the timeline at once, so it stands in the
        // project from this second on.
        widget.onClipMade?.call(made);
        // The result's own picture, for its row.
        _grabResultThumb(made);
      } on DirectClipCancelled {
        // The user's own stop: the batch ends here.
        break;
      } on DirectClipException catch (e) {
        // This render failed: its real reason stands
        // on its row, and the batch moves on.
        _log('clip ${i + 1} of ${ticked.length}: failed');
        _persistSession();
        if (!mounted) return;
        setState(() => _failures[moment] = e.message);
      } catch (e) {
        // Anything else: still named, on the row.
        _log('clip ${i + 1} of ${ticked.length}: failed');
        _persistSession();
        if (!mounted) return;
        setState(() => _failures[moment] = '$e');
      }
    }
    // The batch is over, however it ended: its end is
    // written into the log (wave 82) — a batch whose
    // end line stands was NOT interrupted, and the
    // next opening knows it.
    _log(token.isCancelled ? 'batch stopped' : 'batch finished');
    _persistSession();
    if (!mounted) return;
    setState(() {
      _making = false;
      if (token.isCancelled) {
        _message =
            'Stopped — the clips already made '
            'are yours to keep.';
      }
    });
  }

  // The batch Cancel: the token stops the batch
  // between renders, and the running ffmpeg stage is
  // stopped NOW through the service's own brake.
  void _cancelMake() {
    _makeToken?.cancel();
    widget.service.cancelCurrentRun();
  }

  // The batch variant's Make button (wave 90): the
  // whole settings pass, collected exactly as the
  // choices stand, handed back to the caller as the
  // sheet pops. The End card rides only while it can
  // stand somewhere in the batch (its gate — see
  // _endCardAvailable); the Fact card rides as
  // picked, its per-video rule being the render's
  // own (a video with too few facts gets no card,
  // never a made-up one).
  void _popBatchSettings() {
    Navigator.of(context).pop<BatchClipSettings>(
      BatchClipSettings(
        styleId: _styleId,
        tightenPauses: _tightenPauses,
        factCard: _factCard,
        hookTeaser: _hookTeaser,
        endCard: _endCard && _endCardAvailable,
        captionCentre: _captionCentre,
        languageTag: _language.tag,
        count: _count,
      ),
    );
  }

  // Grabs one finished clip's thumbnail (a frame a
  // breath into it) for its result row.
  Future<void> _grabResultThumb(MadeClip made) async {
    try {
      final path = await widget.service.grabFrame(
        videoPath: made.filePath,
        at: const Duration(milliseconds: 500),
      );
      if (!mounted) {
        try {
          await File(path).delete();
        } catch (_) {
          // Already gone: nothing to clean.
        }
        return;
      }
      setState(() => _resultThumbs[made.filePath] = path);
    } catch (_) {
      // The placeholder stands on the result row.
    }
  }

  // A finished clip's button: the caller's hand runs;
  // then this home either closes onto the clip (the
  // PlayCut door) or marks the row used (the editor).
  // A hand that FAILS (wave 85: the home's Gallery
  // save can refuse) names its real reason on the
  // message line and the row stays unused — a clip is
  // never marked used for a thing that did not happen.
  Future<void> _use(MadeClip made) async {
    try {
      await widget.onUseClip(made);
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'That clip was not saved: $e');
      return;
    }
    if (!mounted) return;
    if (widget.closeOnUse) {
      // The used mark is written down before the sheet
      // goes (wave 82): a restored visit must not offer
      // to use the same clip twice.
      _used.add(made.filePath);
      _persistSession();
      Navigator.of(context).pop();
    } else {
      setState(() => _used.add(made.filePath));
      _persistSession();
    }
  }

  // What the My Brand style promises, in the kit's
  // own pieces (wave 84): only the pieces the kit
  // actually holds are named — a kit with no logo does
  // not promise one.
  String _brandPartsLine() {
    // The kit the home handed in (the row only stands
    // while one with wearable pieces does).
    final kit = widget.brandKit!;
    // The pieces, in the order the clip wears them.
    final parts = <String>[
      if (kit.logoPath != null) 'your logo',
      if (kit.accent != null) 'your accent colour',
      if (kit.musicPath != null) 'your music',
    ];
    return 'Clips are made wearing ${parts.join(', ')} '
        'from My Brand. Pick another style to make '
        'them plain this time.';
  }

  // One Style picker row (wave 85): the style's name
  // and its one-line blurb, a radio mark showing the
  // standing choice. Tapping picks it and writes the
  // visit down (the choice is a session choice, like
  // the ticks). While a batch is making, the rows
  // sleep — a style is chosen before making, never
  // during.
  Widget _styleRow({
    required String id,
    required String name,
    required String blurb,
  }) {
    // The standing choice wears the filled mark.
    final picked = _styleId == id;
    return ListTile(
      key: ValueKey<String>('direct-clips-style-$id'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        picked ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      title: Text(name),
      subtitle: Text(blurb),
      selected: picked,
      onTap: _making
          ? null
          : () {
              setState(() => _styleId = id);
              _persistSession();
            },
    );
  }

  // One saved look's picker row (wave 89): the style
  // row's shape — radio mark, name, blurb — with the
  // look's measured words for its blurb and a small
  // delete at its end (the picker's remove
  // affordance; a look is removed where it is
  // picked). While a wearable kit stands in the
  // visit, the blurb carries the precedence note the
  // brief asks for: the kit, picked as My Brand,
  // overrides this look — the same radio rule every
  // style on this shelf lives under.
  Widget _lookRow(SavedLook look) {
    // The standing choice wears the filled mark.
    final picked = _styleId == look.id;
    // The blurb: the measurement's own words, plus
    // the kit note while a kit stands (see above).
    final kitStands = widget.brandKit?.hasWearableBrand ?? false;
    final blurb = kitStands
        ? '${look.summary} Your My Brand kit, picked '
              'above, overrides this look.'
        : look.summary;
    return ListTile(
      key: ValueKey<String>('direct-clips-style-${look.id}'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        picked ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      title: Text(look.name),
      subtitle: Text(blurb),
      selected: picked,
      trailing: IconButton(
        key: ValueKey<String>('direct-clips-look-delete-${look.id}'),
        icon: const Icon(Icons.delete_outline),
        tooltip: 'Delete this look',
        onPressed: _making ? null : () => unawaited(_deleteLook(look)),
      ),
      onTap: _making
          ? null
          : () {
              setState(() => _styleId = look.id);
              _persistSession();
            },
    );
  }

  // Deletes a saved look (wave 89): the store drops
  // it, the shelf reloads, and — when the deleted
  // look was the standing choice — the standing
  // falls back to Classic, so a session never points
  // at a style that is gone.
  Future<void> _deleteLook(SavedLook look) async {
    // The store (the rows only stand while one was
    // handed in, but stay safe).
    final store = widget.lookStore;
    if (store == null) return;
    try {
      final shelf = await store.remove(look.id);
      if (!mounted) return;
      setState(() {
        _looks = shelf;
        // The standing fell with its look: Classic.
        if (_styleId == look.id) _styleId = ClipStyle.classic.id;
      });
      _persistSession();
    } catch (_) {
      // A shelf that cannot be written keeps its
      // looks: the row stands, nothing is claimed.
    }
  }

  // The "Match a look…" row's push (wave 89): the
  // match screen over THIS sheet's video (the
  // reference already on the phone), the look store,
  // the handed-in or defaulted reader, and the
  // handed-in fetcher. A saved look comes back as
  // the route's answer: the shelf reloads and the
  // new look stands picked at once.
  Future<void> _openMatchLook() async {
    // The store (the row only stands while one was
    // handed in, but stay safe).
    final store = widget.lookStore;
    if (store == null) return;
    // The reader: the handed-in service, or the
    // production one over this sheet's own service's
    // frame grabber.
    final lookService =
        widget.lookService ??
        AppLookService(grabFrame: widget.service.grabFrame);
    final saved = await Navigator.of(context).push<SavedLook>(
      MaterialPageRoute<SavedLook>(
        builder: (_) => LookMatchScreen(
          lookService: lookService,
          lookStore: store,
          referenceFetcher: widget.lookReferenceFetcher,
          currentVideo: LookReference(
            filePath: widget.sourcePath,
            title: widget.videoName,
            duration: widget.sourceDuration,
          ),
        ),
      ),
    );
    if (!mounted || saved == null) return;
    // The shelf as it now stands, with the new look
    // picked.
    try {
      final shelf = await store.load();
      if (!mounted) return;
      setState(() {
        _looks = shelf;
        _styleId = saved.id;
      });
      _persistSession();
    } catch (_) {
      // An unreadable shelf: the look was saved (the
      // screen said so); it will stand in the picker
      // on the next visit.
    }
  }

  // ---- building ---------------------------------------

  @override
  Widget build(BuildContext context) {
    // The analysis standing (null until one lands).
    final analysis = _analysis;
    return SafeArea(
      // A key so tests can find the very sheet.
      child: Padding(
        key: const ValueKey<String>('direct-clips-sheet'),
        padding: const EdgeInsets.all(16),
        // The content scrolls: a list of moments runs
        // taller than a short screen, and overflowing
        // is not an option (the Cutout sheet's lesson).
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The sheet's name (the batch variant
              // names the batch it is setting up).
              Text(
                _batchMode ? 'Batch Clips' : 'Make Clips',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              // What this does, in the caller's words for
              // its home.
              Text(widget.introText),
              const SizedBox(height: 8),
              // The standing honesty line: how the
              // moments are picked, and where a title
              // comes from — printed before anything
              // runs, not after. The batch variant's
              // line drops the editing promise: a
              // batch's titles stand as proposed.
              Text(
                _batchMode
                    ? 'Moments are picked on this phone '
                          'from loudness and speech — no AI '
                          'picks them, and nothing is '
                          'uploaded. Each clip\u2019s title '
                          'is its moment\u2019s own spoken '
                          'words.'
                    : 'Moments are picked on this phone from '
                          'loudness and speech — no AI picks them, '
                          'and nothing is uploaded. Each moment\u2019s '
                          'title is its own spoken words; edit any '
                          'title before making.',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              // The recovery line (wave 82): a previous
              // visit's unfinished batch, in plain words,
              // standing where the user cannot miss it.
              if (_recoveryLine.isNotEmpty) ...[
                Text(
                  _recoveryLine,
                  key: const ValueKey<String>('direct-clips-recovery'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
              ],
              // The Style picker (wave 85): the look
              // this batch's clips are made in — a
              // built-in style, or My Brand while a kit
              // with something wearable stands (the
              // kit's own choice, standing picked at
              // the open, exactly as wave 84's switch
              // stood ON). Picking is all that happens
              // here: the render reads the choice when
              // Make is tapped, and the choice is
              // written into the session like every
              // other choice on this sheet.
              const Text(
                'Style',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              for (final style in ClipStyle.builtIns)
                _styleRow(id: style.id, name: style.name, blurb: style.blurb),
              if (widget.brandKit != null && widget.brandKit!.hasWearableBrand)
                _styleRow(
                  id: ClipStyle.brandId,
                  name: 'My Brand',
                  blurb: _brandPartsLine(),
                ),
              // The saved matched looks (wave 89): one
              // row each beside the shelf styles,
              // selectable like any style, each with
              // its own small delete (see _lookRow).
              for (final look in _looks) _lookRow(look),
              // Match a look… (wave 89): the row that
              // opens the match screen. It stands only
              // while the home handed a look store in —
              // and never in the batch variant (wave
              // 90): matching reads ONE reference video,
              // and a batch has none standing.
              if (widget.lookStore != null && !_batchMode)
                ListTile(
                  key: const ValueKey<String>('direct-clips-match-look'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.color_lens_outlined),
                  title: const Text('Match a look\u2026'),
                  subtitle: const Text(
                    'Read the main colour and tone of a '
                    'video you like and save them as a '
                    'style.',
                  ),
                  onTap: _making ? null : _openMatchLook,
                ),
              // Cut the Pauses (wave 87): the sheet's
              // dead-air toggle. Its line carries the
              // honest trade in the open — the cut is
              // made on the full frame, so a tightened
              // clip never wears the face split. The
              // standing persists in the session like
              // every other choice here, and while a
              // batch is making the switch sleeps, like
              // the style rows.
              SwitchListTile(
                key: const ValueKey<String>('direct-clips-tighten'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Cut the pauses'),
                subtitle: const Text(
                  'Long pauses inside each moment are '
                  'cut out, so the clip jumps from line '
                  'to line. The pauses are cut on the '
                  'full frame — a clip made this way '
                  'does not use the face split.',
                ),
                value: _tightenPauses,
                onChanged: _making
                    ? null
                    : (value) {
                        setState(() => _tightenPauses = value);
                        _persistSession();
                      },
              ),
              // Fact card (wave 88): the sheet's toggle
              // for the animated card of this video's
              // own known facts. Its line is honest
              // both ways — what the card carries when
              // it can stand, and the plain reason when
              // this video holds too few known facts,
              // with the switch asleep in that case.
              // The standing persists in the session
              // like every other choice here, and while
              // a batch is making the switch sleeps,
              // like the pauses toggle above it. In
              // the batch variant (wave 90) the gate is
              // per video and the render's own, so the
              // switch never sleeps: its line says the
              // card stands on each video that holds
              // enough facts.
              SwitchListTile(
                key: const ValueKey<String>('direct-clips-fact-card'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Fact card'),
                subtitle: Text(
                  _batchMode
                      ? 'On each video that holds enough '
                            'known facts, a short card '
                            'early in the clip names them '
                            '— its title, channel, views '
                            'and length — with the views '
                            'counting up. Nothing on it is '
                            'made up.'
                      : _factCardAvailable
                      ? 'Early in the clip, a short card '
                            'names the facts this app knows '
                            'about this video — its title, '
                            'channel, views and length — '
                            'with the views counting up. '
                            'Nothing on it is made up.'
                      : 'Not enough known facts for a '
                            'card on this video.',
                ),
                value: _batchMode ? _factCard : _factCard && _factCardAvailable,
                onChanged: _making || (!_batchMode && !_factCardAvailable)
                    ? null
                    : (value) {
                        setState(() => _factCard = value);
                        _persistSession();
                      },
              ),
              // Hook teaser (wave 89): the sheet's
              // hook-first toggle. Its line states the
              // whole trade in the open — the clip
              // opens with the moment's loudest 2
              // seconds, then plays the moment whole,
              // and grows by those 2 seconds. The
              // standing persists like every other
              // choice here.
              SwitchListTile(
                key: const ValueKey<String>('direct-clips-hook-teaser'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Hook teaser'),
                subtitle: const Text(
                  'Each clip opens with the moment\u2019s '
                  'loudest 2 seconds as a teaser, then '
                  'plays the moment whole — the clip '
                  'grows by those 2 seconds.',
                ),
                value: _hookTeaser,
                onChanged: _making
                    ? null
                    : (value) {
                        setState(() => _hookTeaser = value);
                        _persistSession();
                      },
              ),
              // End card (wave 89): the sheet's closing
              // card toggle. Its line states what the
              // card carries — the channel's own name
              // and the kit's logo while My Brand
              // stands picked with one — and that the
              // clip grows by the card's 2 seconds.
              // When this video holds neither a channel
              // name nor a kit logo, the switch sleeps
              // and its line says why (the Fact card
              // gate's own pattern). It is the
              // creator's own branding — never a
              // PlayCut mark.
              SwitchListTile(
                key: const ValueKey<String>('direct-clips-end-card'),
                contentPadding: EdgeInsets.zero,
                title: const Text('End card'),
                subtitle: Text(_endCardLine),
                value: _endCard && _endCardAvailable,
                onChanged: _making || !_endCardAvailable
                    ? null
                    : (value) {
                        setState(() => _endCard = value);
                        _persistSession();
                      },
              ),
              // Captions place (wave 90): the sheet's
              // captions choice — the standing place, or
              // the frame's centre, the current
              // short-form look. Its line carries the
              // split rule in the open: the centre of
              // the frame is where a split clip's face
              // stands, so a split clip keeps its
              // captions under the split. The standing
              // persists in the session like every
              // other choice here.
              const SizedBox(height: 8),
              const Text(
                'Captions',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    key: const ValueKey<String>(
                      'direct-clips-captions-standard',
                    ),
                    label: const Text('Standard'),
                    selected: !_captionCentre,
                    onSelected: _making
                        ? null
                        : (_) {
                            setState(() => _captionCentre = false);
                            _persistSession();
                          },
                  ),
                  ChoiceChip(
                    key: const ValueKey<String>('direct-clips-captions-centre'),
                    label: const Text('Centre'),
                    selected: _captionCentre,
                    onSelected: _making
                        ? null
                        : (_) {
                            setState(() => _captionCentre = true);
                            _persistSession();
                          },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Standard: the captions stand under the '
                'title (under the face split on a split '
                'clip), as they always have. Centre: the '
                'captions stand in the middle of the '
                'frame — a clip framed with the face '
                'split keeps its captions under the '
                'split instead.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              // The language the listener is asked for:
              // exactly this language (the caption seam's
              // honest-language rule), so a video in
              // another tongue is listened to as what it
              // is.
              const Text(
                'Listen in',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final language in CaptionLanguage.values)
                    ChoiceChip(
                      key: ValueKey<String>(
                        'direct-clips-lang-${language.name}',
                      ),
                      label: Text(language.label),
                      selected: _language == language,
                      onSelected: _analysing
                          ? null
                          : (_) {
                              setState(() => _language = language);
                              _persistSession();
                            },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // The batch variant's tail (wave 90): how
              // many clips per video, and the one Make
              // button that hands the whole pass back to
              // the caller. There is no Find and no list
              // here — the batch finds each video's
              // moments itself when it runs.
              if (_batchMode) ...[
                const Text(
                  'How many clips per video',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final choice in const [3, 5, 10])
                      ChoiceChip(
                        key: ValueKey<String>(
                          'direct-clips-batch-count-$choice',
                        ),
                        label: Text('$choice'),
                        selected: _count == choice,
                        onSelected: (_) => setState(() => _count = choice),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Up to this many clips are made from '
                  'each video — fewer when a video holds '
                  'fewer strong moments.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey<String>('direct-clips-batch-make'),
                  onPressed: _popBatchSettings,
                  icon: const Icon(Icons.movie_creation_outlined),
                  label: Text(
                    'Make clips from ${widget.batchVideos!.length} '
                    'video${widget.batchVideos!.length == 1 ? '' : 's'}',
                  ),
                ),
              ] else
                // Find: run the analysis (disabled while
                // one runs). Before the first analysis
                // this is the sheet's one action; after
                // one, it listens again — a fresh list
                // is the honest answer if the language
                // changed.
                FilledButton.icon(
                  key: const ValueKey<String>('direct-clips-find'),
                  onPressed: _analysing ? null : _find,
                  icon: const Icon(Icons.content_cut),
                  label: Text(analysis == null ? 'Find moments' : 'Find again'),
                ),
              // While the analysis runs: its real progress
              // and stage, with a working Cancel.
              if (_analysing) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  key: const ValueKey<String>('direct-clips-progress'),
                  value: _progress,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    // The stage's words.
                    Expanded(child: Text(_stage)),
                    // The stop.
                    TextButton(
                      key: const ValueKey<String>('direct-clips-cancel'),
                      onPressed: _cancelAnalyse,
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ],
              // The analysis failure, when it failed.
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_error, key: const ValueKey<String>('direct-clips-error')),
              ],
              // A stopped job's or a misstep's line.
              if (_message.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_message),
              ],
              // The list, once an analysis has landed.
              if (analysis != null) ...[
                const SizedBox(height: 12),
                // The speech story, in the open: the
                // service's note when no words stand
                // (loudness-only, with its reason), or
                // the plain fact when they do.
                Text(
                  analysis.speechFound
                      ? 'Words were heard — each title below '
                            'is the moment\u2019s own words.'
                      : (analysis.speechNote ??
                            'No words could be heard, so these '
                                'moments are picked from loudness '
                                'alone.'),
                  key: const ValueKey<String>('direct-clips-speech-note'),
                  style: const TextStyle(fontSize: 12),
                ),
                // The tier story, also in the open (wave
                // 81): when no second of the video stood
                // the standing loudness line and the list
                // is the loudest-parts fallback, the sheet
                // says so plainly — the user must know
                // these moments were picked the gentler
                // way.
                if (analysis.evenlyLoud) ...[
                  const SizedBox(height: 6),
                  const Text(
                    'This video is evenly loud, so these '
                    'are simply its loudest parts.',
                    key: ValueKey<String>('direct-clips-tier-note'),
                    style: TextStyle(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                if (analysis.moments.isEmpty)
                  // An empty analysis is an outcome too,
                  // said in plain words.
                  const Text(
                    'No loud moments stand out in this '
                    'video — it may be quiet all through, '
                    'or its loud parts never rise far '
                    'above the rest.',
                  )
                else ...[
                  // How many clips the list proposes.
                  const Text(
                    'How many clips',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final choice in _countChoices(analysis))
                        ChoiceChip(
                          key: ValueKey<String>('direct-clips-count-$choice'),
                          label: Text('$choice'),
                          selected: _count == choice,
                          onSelected: _making
                              ? null
                              : (_) {
                                  setState(() {
                                    _count = choice;
                                    _standList();
                                  });
                                  // The count is written down
                                  // at once (wave 82).
                                  _persistSession();
                                },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // One row per picked moment.
                  for (var i = 0; i < _picked.length; i++)
                    _buildMomentRow(context, i),
                  const SizedBox(height: 8),
                  // Make: renders exactly the ticked set.
                  // While the batch runs, its progress and
                  // Cancel stand in the button's place.
                  if (_making) ...[
                    LinearProgressIndicator(
                      key: const ValueKey<String>('direct-clips-make-progress'),
                      value: _progress,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(child: Text(_stage)),
                        TextButton(
                          key: const ValueKey<String>(
                            'direct-clips-cancel-make',
                          ),
                          onPressed: _cancelMake,
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ] else
                    FilledButton.icon(
                      key: const ValueKey<String>('direct-clips-make'),
                      onPressed: _make,
                      icon: const Icon(Icons.movie_creation_outlined),
                      label: Text(
                        'Make ${_tickedMoments.length} '
                        'clip${_tickedMoments.length == 1 ? '' : 's'}',
                      ),
                    ),
                ],
              ],
              // The face reader's note (wave 82): printed
              // once, when a made clip's face reading
              // could not run — the user is told why the
              // clips wear the full-frame framing.
              if (_faceNote.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _faceNote,
                  key: const ValueKey<String>('direct-clips-face-note'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
              // The finished clips, once any stand.
              if (_results.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Your clips',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < _results.length; i++)
                  _buildResultRow(context, i),
              ],
              const SizedBox(height: 12),
              // The quiet way out: close and change
              // nothing more (made clips stay made).
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The count choices the chips offer: 3, 5 and 10
  // that the analysis can actually fill — or, when it
  // holds fewer than 3, its own count as the one
  // choice.
  List<int> _countChoices(DirectClipAnalysis analysis) {
    // The fillable standards.
    final choices = [
      for (final standard in const [3, 5, 10])
        if (standard <= analysis.moments.length) standard,
    ];
    // Fewer candidates than the smallest standard: the
    // one honest choice is all of them.
    if (choices.isEmpty) return [analysis.moments.length];
    return choices;
  }

  // One moment's row: its tick, its thumbnail, its
  // editable title, and its facts — span, length,
  // score, and the loudness-only label when the moment
  // holds no words. A failed render's reason stands
  // under the row.
  Widget _buildMomentRow(BuildContext context, int index) {
    // The moment this row speaks for.
    final moment = _picked[index];
    // Its thumbnail (null while grabbing, or when the
    // grab failed — the placeholder then stands).
    final thumb = _thumbs[moment];
    // This render's failure, when one stands.
    final failure = _failures[moment];
    return Padding(
      key: ValueKey<String>('direct-clips-row-$index'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The tick: in a transparent Material, for
              // the Perfect Cuts rows' reason (a bare
              // checkbox over the sheet loses its ink).
              Material(
                type: MaterialType.transparency,
                child: Checkbox(
                  key: ValueKey<String>('direct-clips-tick-$index'),
                  value: _ticked.contains(moment),
                  onChanged: _making
                      ? null
                      : (ticked) {
                          setState(() {
                            if (ticked ?? false) {
                              _ticked.add(moment);
                            } else {
                              _ticked.remove(moment);
                            }
                            // A fresh choice retires the
                            // nothing-ticked line.
                            _message = '';
                          });
                          // The tick is written down at
                          // once (wave 82).
                          _persistSession();
                        },
                ),
              ),
              // The moment's picture: the grabbed frame,
              // or a plain tile while it lands / when it
              // could not be grabbed.
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 84,
                  height: 48,
                  child: thumb == null
                      ? Container(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: const Icon(Icons.movie_outlined),
                        )
                      : Image.file(
                          File(thumb),
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              Container(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest,
                                child: const Icon(Icons.movie_outlined),
                              ),
                        ),
                ),
              ),
              const SizedBox(width: 10),
              // The title field and the facts.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The title: the moment's own words,
                    // editable — an emptied field makes a
                    // clip with no title.
                    TextField(
                      key: ValueKey<String>('direct-clips-title-$index'),
                      controller: _titles[moment],
                      enabled: !_making,
                      onChanged: (_) => _persistSession(),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: moment.hasSpeech
                            ? 'Title'
                            : 'No words heard — type a title',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 4),
                    // The facts: the span, the length, the
                    // score in the open, and the peak's
                    // height over the usual loudness.
                    Text(
                      '${_clockText(moment.start)} – '
                      '${_clockText(moment.end)} · '
                      '${_lengthText(moment.length)} · '
                      'Score ${moment.score} · '
                      '+${moment.louderDb.toStringAsFixed(0)} dB',
                      style: const TextStyle(fontSize: 12),
                    ),
                    // The loudness-only label, when the
                    // moment holds no words.
                    if (!moment.hasSpeech)
                      const Text(
                        'No words heard here — picked from '
                        'loudness alone.',
                        style: TextStyle(fontSize: 12),
                      ),
                  ],
                ),
              ),
            ],
          ),
          // The failed render's reason, under its row.
          if (failure != null) ...[
            const SizedBox(height: 4),
            Text(
              'This clip could not be made: $failure',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // One finished clip's row: its picture, its title and
  // length, and its Use button (this home's words; a
  // used row in the editor home marks itself and
  // sleeps).
  Widget _buildResultRow(BuildContext context, int index) {
    // The clip this row speaks for.
    final made = _results[index];
    // Its thumbnail (null while grabbing / on failure).
    final thumb = _resultThumbs[made.filePath];
    // Whether this home has already used it.
    final used = _used.contains(made.filePath);
    return Padding(
      key: ValueKey<String>('direct-clips-result-$index'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          // The clip's picture.
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 48,
              height: 84,
              child: thumb == null
                  ? Container(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      child: const Icon(Icons.movie_outlined),
                    )
                  : Image.file(
                      File(thumb),
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        child: const Icon(Icons.movie_outlined),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 10),
          // The clip's title and length.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  made.title.isEmpty ? 'Untitled clip' : made.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  _lengthText(made.duration),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          // The Use button: this home's words, or its
          // used mark — and under it, the clip's Cover
          // Maker (wave 87): the clip's own picture and
          // title as a still cover, in the standing
          // style's (or the kit's) look.
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              FilledButton.tonal(
                key: ValueKey<String>('direct-clips-use-$index'),
                onPressed: used ? null : () => _use(made),
                child: Text(used ? widget.usedLabel : widget.useLabel),
              ),
              TextButton(
                key: ValueKey<String>('direct-clips-cover-$index'),
                onPressed: () => _openCover(made),
                child: const Text('Make a cover'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // A finished clip's Cover Maker (wave 87): pushes
  // the cover editor over the clip — its frames to
  // pick from, its own title standing in the field,
  // the look of the style (or kit) the clip was made
  // in. The editor owns its saves and shares; nothing
  // about the clip itself changes.
  Future<void> _openCover(MadeClip made) async {
    // The kit the cover wears: the standing My Brand
    // choice's kit, or none (the picked style's own
    // accent then rules, through the helper).
    final kit = _useBrand ? widget.brandKit : null;
    // The cover working half: the one handed in, or
    // the platform one built from this sheet's own
    // seams (the service's frame grabs, the real
    // Gallery saver).
    final coverService =
        widget.coverService ??
        AppCoverService(
          grabFrame: widget.service.grabFrame,
          saver: MediaSaver(),
        );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CoverEditor(
          videoPath: made.filePath,
          videoDuration: made.duration,
          // The moment's own title first, the video's
          // when the clip wears none (the defaulting
          // rule, cover_service.dart).
          defaultTitle: coverDefaultTitle(
            momentTitle: made.title,
            videoTitle: widget.videoName,
          ),
          accentArgb: coverAccentArgb(
            brandKit: kit,
            // The picked style (wave 89: a saved look
            // resolves here too, so a cover over a
            // look's clip wears the look's accent).
            style: _pickedStyle(),
          ),
          brandKit: kit,
          coverService: coverService,
        ),
      ),
    );
  }
}

// A position inside the video as a clock: "0:03.2" —
// minutes always shown, tenths kept (the Perfect Cuts
// list's row shape, mirrored so this sheet stands on
// its own).
String _clockText(Duration d) {
  // Total length in fractional seconds.
  final totalSeconds = d.inMilliseconds / 1000;
  // Whole minutes contained in the duration.
  final minutes = totalSeconds ~/ 60;
  // Seconds left after removing the whole minutes.
  final seconds = totalSeconds - minutes * 60;
  return '$minutes:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
}

// A length as "0:30": whole seconds, minutes unpadded
// — the facts line's shape, where tenths would be
// noise.
String _lengthText(Duration d) {
  // The length in whole seconds, rounded.
  final totalSeconds = (d.inMilliseconds / 1000).round();
  // Whole minutes, and the seconds left over.
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

// The face reader's note (wave 82): the words the sheet
// prints, once, when a made clip reports its face
// reading could not run — the clips are then framed on
// the full picture, and the user is told that the
// reader, not the video, is the reason.
const String _faceReaderNote =
    'The face reader could not run on this phone, so '
    'these clips are framed on the full picture.';
