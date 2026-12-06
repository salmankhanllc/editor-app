// clipper_screen.dart — the CLIPPER door (wave 63, step 1
// of the GTA 6 Clipper port): paste a YouTube stream link,
// see the video the link names, and download it — the
// finished file starts a NEW project as its first clip
// (the shell does that part; this screen hands it back as
// a [ClipperResult] through the navigator, the History
// screen's return pattern).
//
// Wave 65 gave the screen its professional dress (sal's
// order: "make screen like professional apps") — the
// flows, the seam and every outcome below are wave 63's,
// untouched; only the presentation changed.
//
// Wave 66 added the quality choice (sal's order: "add
// quality like 1080 plus"): the confirm card now carries
// a quality picker — one row per option the fetch built
// (1080p and above included, each with its finished
// container and total size), the tallest standing
// selected. The spec chips speak for the SELECTED option,
// and a pair option's download shows its two phases
// honestly: "Downloading…" for the parts, "Merging…" for
// ffmpeg's join.
//
// The screen's shape, top to bottom:
//   1. A branded header: the back button, an accent-tinted
//      scissors mark and the "Clipper" title.
//   2. One tight hint line saying what the door does.
//   3. The link field — the theme's filled soft surface,
//      with a link icon, a Paste button (the clipboard
//      lands in the field exactly as if typed) and a clear
//      (×) button while the field holds text. A link that
//      is not a YouTube video link is refused under the
//      field, in plain words, before anything is fetched.
//      When the field loses the user's attention its view
//      returns to the START of the link, so a long URL is
//      never left showing its clipped middle.
//   4. The Fetch button (icon + words; a spinner stands in
//      its place while a fetch runs).
//   5. The confirm card, once a fetch lands: an elevated
//      card whose thumbnail runs full-bleed across its
//      top, wearing a duration badge and a play badge;
//      below it the title in strong type, the channel
//      beside its initial-letter avatar, and the exact
//      file to be downloaded as a row of spec chips
//      (length, frame size, container, size) — the user
//      agrees to THESE facts, never to a vague "download".
//   6. The download itself, inside the same card: a real
//      progress bar with its percentage (a plain moving
//      bar while YouTube has not stated the size) and a
//      working Cancel. A cancelled or failed download
//      leaves the card standing with the outcome in plain
//      words and the Download button ready again — never a
//      silent failure, never a fake success.
//
// All YouTube access goes through the ClipperSource seam
// (clipper/clipper_source.dart): the app uses the real
// YouTube source; tests pass a fake, so no test touches
// the network.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../clipper/clipper_source.dart';
import '../clipper/youtube_clipper_source.dart';
import '../engine/direct_clip_service.dart';
import '../engine/direct_clip_session.dart';
import '../engine/media_probe.dart';
import '../models/direct_clip.dart';
import '../storage/brand_store.dart';
import '../storage/cache_store.dart';
import '../storage/media_saver.dart';
import 'app_theme.dart';
import 'direct_clips_sheet.dart';

// What a finished Clipper download hands back to the
// shell: the downloaded file and the facts the new
// project's first clip is built from. The facts are the
// fetched video's own (the clip IS that exact stream, so
// its stated length and frame size are the file's).
class ClipperResult {
  // The downloaded file's full path (in the app's files
  // folder — a permanent home, see the source's note).
  final String filePath;

  // The video's title: the new project's name.
  final String title;

  // The video's length.
  final Duration duration;

  // The downloaded frame's size in pixels.
  final int width;
  final int height;

  const ClipperResult({
    required this.filePath,
    required this.title,
    required this.duration,
    required this.width,
    required this.height,
  });
}

// A video's length in the confirm card's clock words:
// "12:34" under an hour, "1:02:34" over it.
String formatClipperLength(Duration duration) {
  // Whole seconds (the card speaks in whole seconds).
  final total = duration.inSeconds;
  // The clock's parts.
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  // Seconds always two digits; minutes two digits only
  // when an hour stands in front of them.
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
  }
  return '$minutes:$ss';
}

// Which step the screen stands on.
enum _ClipperPhase {
  // The link field and Fetch button (the start, and where
  // "Use a different link" returns to).
  editing,

  // A fetch is running.
  fetching,

  // The confirm card stands, waiting for Download.
  confirm,

  // The download is running (the card shows its progress).
  downloading,

  // The download has landed and stands on the home
  // (wave 85, embedded mode only): its next steps —
  // make clips, save to Gallery, start over — stand
  // under it. The pushed door never stands here: it
  // pops its result instead.
  downloaded,
}

class ClipperScreen extends StatefulWidget {
  const ClipperScreen({
    super.key,
    this.source,
    this.directClipService,
    this.directClipSessionStore,
    this.brandStore,
    this.embedded = false,
    this.probe,
    this.mediaSaver,
    this.videoPicker,
  });

  // Optional YouTube source. The app leaves this null and
  // the real source is created; widget tests pass a fake,
  // so the fetch → confirm → download flow runs without
  // the network — the app's standing seam pattern.
  final ClipperSource? source;

  // Optional Direct Clips service for the "make clips"
  // path (wave 80): when one is handed in, the confirm
  // card offers "Download and make clips" beside plain
  // Download — the download lands first, then the Make
  // Clips sheet opens over the downloaded file. Null =
  // the plain download flow only (older tests, and any
  // embedder that does not wire the service).
  final DirectClipService? directClipService;

  // Optional Direct Clips session store (wave 82): the
  // Make Clips sheet's on-disk memory, handed to the
  // sheet with the service. Null = the sheet creates
  // the real app-files store itself.
  final DirectClipSessionStore? directClipSessionStore;

  // Optional My Brand kit store (wave 84): when one is
  // handed in, the Make Clips sheet is offered the kit
  // it loads from here, so its "Use my brand" switch can
  // stand. Null = no kit on this door: plain clips.
  final BrandStore? brandStore;

  // True when the screen stands as the app's HOME
  // (wave 85): the clipper-only app opens on this
  // screen and there is no editor behind it to hand a
  // result to, so nothing pops — a finished download
  // stands on the screen with its next steps (make
  // clips, save to Gallery), the "pick a video" entry
  // stands beside the link field, and a made clip's
  // Use button saves it to the Gallery instead of
  // opening an editor. False (every older embedder and
  // test) = the pushed door, popping its ClipperResult
  // exactly as before.
  final bool embedded;

  // Optional media probe for the home's "pick a video"
  // entry (wave 85): reads a picked file's facts for
  // the Make Clips sheet. Null = the real platform
  // probe.
  final MediaProbe? probe;

  // Optional Gallery saver for the home's save actions
  // (wave 85). Null = the real platform saver.
  final MediaSaver? mediaSaver;

  // Optional video picker seam for the home's "pick a
  // video" entry (wave 85): answers the picked file's
  // path, or null when the user cancels. Null = the
  // real file picker, videos only.
  final Future<String?> Function()? videoPicker;

  @override
  State<ClipperScreen> createState() => _ClipperScreenState();
}

class _ClipperScreenState extends State<ClipperScreen> {
  // The YouTube source: the one handed in (tests), or the
  // real one.
  late final ClipperSource _source =
      widget.source ?? createDefaultClipperSource();

  // The link field's controller (the field is the source
  // of the link while the screen stands).
  final TextEditingController _linkController = TextEditingController();

  // The link field's focus: when it goes, the field's
  // view returns to the link's start (see _onLinkFocus).
  final FocusNode _linkFocusNode = FocusNode();

  // Whether the link field currently holds any text: the
  // clear (×) button stands only while it does. Kept by
  // the controller's listener (see _onLinkText).
  bool _hasLinkText = false;

  // The step the screen stands on.
  _ClipperPhase _phase = _ClipperPhase.editing;

  // The link/fetch failure line ('' = nothing to say). Set
  // by a refused link and by a failed fetch, in the
  // failure's own plain words.
  String _error = '';

  // The fetched video the confirm card shows (null until a
  // fetch lands, and again after "Use a different link").
  ClipperVideoInfo? _info;

  // The quality the user has picked: an index into the
  // fetched video's options (wave 66). A fresh fetch
  // resets it to 0 — the tallest, which stands selected
  // until the user picks another row.
  int _selectedQuality = 0;

  // The running download and its progress subscription.
  ClipperDownload? _download;
  StreamSubscription<double?>? _progressSubscription;

  // The download's stage subscription (wave 66): a pair's
  // merge phase is the card's "Merging…" line.
  StreamSubscription<ClipperDownloadStage>? _stageSubscription;

  // The download's latest fraction (null = the total size
  // is unknown, so the bar moves without a number).
  double? _progress;

  // The download's current stage (wave 66): downloading
  // until a pair's parts are both in, then merging.
  ClipperDownloadStage _stage = ClipperDownloadStage.downloading;

  // The last download's outcome line, shown on the card
  // when a download ended without a file ("Download
  // cancelled.", or the failure's plain words). '' while
  // no download has ended that way.
  String _downloadNote = '';

  // The Gallery saver: the one handed in (tests), or
  // the real platform saver. Only the home's save
  // actions use it.
  late final MediaSaver _saver = widget.mediaSaver ?? MediaSaver();

  // The landed download the home stands on (wave 85,
  // embedded mode): its facts feed the downloaded
  // panel and the Make Clips sheet opened from it.
  // Null until a download lands in this visit.
  ClipperResult? _landed;

  // The home's save outcome line (wave 85): what the
  // last Gallery save answered, in plain words (''
  // = nothing saved yet in this visit).
  String _saveNote = '';

  @override
  void initState() {
    super.initState();
    // Keep the clear button's standing in step with the
    // field's text (typed, pasted or cleared alike).
    _linkController.addListener(_onLinkText);
    // Watch the field's focus for its leaving moment.
    _linkFocusNode.addListener(_onLinkFocus);
  }

  @override
  void dispose() {
    // Stop watching the field's text and focus.
    _linkController.removeListener(_onLinkText);
    _linkFocusNode.removeListener(_onLinkFocus);
    // Release the field's focus node.
    _linkFocusNode.dispose();
    // Release the link field.
    _linkController.dispose();
    // Stop watching the progress and the stage.
    unawaited(_progressSubscription?.cancel());
    unawaited(_stageSubscription?.cancel());
    // A download still running when the screen goes away
    // is cancelled: its partial file is removed by the
    // source, and no orphan download is left writing into
    // the app's folder. (After a success this is a no-op —
    // the download has already ended.)
    unawaited(_download?.cancel());
    super.dispose();
  }

  // The link field's text changed: the clear button
  // stands exactly while the field holds text. Typing,
  // pasting and clearing all arrive here, so the button
  // can never pose over an empty field (or hide over a
  // full one).
  void _onLinkText() {
    // The field's new standing.
    final hasText = _linkController.text.isNotEmpty;
    // Only a real flip is worth a rebuild.
    if (hasText == _hasLinkText || !mounted) return;
    setState(() => _hasLinkText = hasText);
  }

  // The link field lost the user's attention: return its
  // view to the START of the link. A long URL in a
  // single-line field scrolls as it is typed or pasted,
  // which leaves its beginning clipped out of sight; with
  // the cursor back at the start the whole field reads
  // from "https://…" again, the way professional link
  // fields rest.
  void _onLinkFocus() {
    // Only the leaving moment matters, and only over a
    // field that holds a link whose view has scrolled.
    if (_linkFocusNode.hasFocus) return;
    if (_linkController.text.isEmpty) return;
    if (_linkController.selection.start == 0) return;
    // Park the cursor at the very start: the field
    // scrolls its view back to match.
    _linkController.selection = const TextSelection.collapsed(offset: 0);
  }

  // The Paste button: the clipboard's text lands in the
  // field exactly as if the user had typed it (the same
  // controller, so the clear button, the focus habit and
  // Fetch all see it the same way). Pasted links arrive
  // trimmed of the stray spaces and line breaks copying
  // adds, and the view rests at the link's start. An
  // empty clipboard changes nothing.
  Future<void> _pasteLink() async {
    // The clipboard's current text (null when it holds
    // none).
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    // The pasted link, cleaned of its copying edges.
    final pasted = data?.text?.trim() ?? '';
    if (pasted.isEmpty || !mounted) return;
    // The field takes the link, its view at the start.
    _linkController.value = TextEditingValue(
      text: pasted,
      selection: const TextSelection.collapsed(offset: 0),
    );
  }

  // The clear (×) button: the field empties; its listener
  // retires the button itself.
  void _clearLink() {
    _linkController.clear();
  }

  // ---- fetching -----------------------------------------------------

  // The Fetch button: read the link, refuse a non-YouTube
  // one in plain words, then look the video up and stand
  // its confirm card up.
  Future<void> _fetch() async {
    // The keyboard folds away for the answer (and the
    // field's view returns to the link's start, through
    // its focus habit).
    FocusScope.of(context).unfocus();
    // The video id the pasted link names (null = not a
    // YouTube video link).
    final videoId = extractYouTubeVideoId(_linkController.text);
    if (videoId == null) {
      setState(() {
        _error = 'That is not a YouTube link. Paste a link '
            'like https://www.youtube.com/watch?v=… or a '
            'youtu.be link.';
      });
      return;
    }
    // The fetch begins: the old failure line goes, the
    // button shows its spinner.
    setState(() {
      _phase = _ClipperPhase.fetching;
      _error = '';
      _downloadNote = '';
    });
    try {
      // The video's facts and its quality options.
      final info = await _source.fetchInfo(videoId);
      if (!mounted) return;
      setState(() {
        _info = info;
        // The tallest option stands selected (wave 66).
        _selectedQuality = 0;
        _phase = _ClipperPhase.confirm;
      });
    } on ClipperException catch (error) {
      // A named failure (unavailable, age-restricted, no
      // connection, ...): its own words become the line,
      // and the screen returns to the link field.
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _phase = _ClipperPhase.editing;
      });
    } catch (error) {
      // Anything else: still named, never silent.
      if (!mounted) return;
      setState(() {
        _error = 'Something went wrong: $error';
        _phase = _ClipperPhase.editing;
      });
    }
  }

  // "Use a different link": the card goes away and the
  // link field (its text kept, so a small fix is easy)
  // stands again.
  void _useDifferentLink() {
    setState(() {
      _info = null;
      _error = '';
      _downloadNote = '';
      // The next fetch starts at the tallest again.
      _selectedQuality = 0;
      _phase = _ClipperPhase.editing;
    });
  }

  // A quality row tapped (wave 66): the pick becomes the
  // card's standing quality — the spec chips and the
  // Download button both speak for it from here.
  void _selectQuality(int index) {
    setState(() => _selectedQuality = index);
  }

  // ---- the home's other entries (wave 85) --------------

  // The home's "pick a video" entry: the file picker
  // (the seam, or the real one), then the probe reads
  // the picked file's facts, then the Make Clips sheet
  // stands over it — the same sheet a download opens,
  // over a file that was already on the phone. A file
  // the probe cannot read is refused in plain words,
  // with the probe's own reason — never a silent
  // nothing.
  Future<void> _pickVideo() async {
    // The picker: the seam when one was handed in.
    final picker = widget.videoPicker ?? _pickVideoFile;
    final path = await picker();
    if (path == null || !mounted) return;
    // The picked file's facts, for the sheet.
    final probe = widget.probe ?? createDefaultProbe();
    final MediaInfo info;
    try {
      info = await probe.probe(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'That video could not be read: $e';
      });
      return;
    }
    if (!mounted) return;
    // The sheet's name for the video: the file's own
    // name, no path dressing.
    final name = path.split('/').last;
    await _openMakeClips(
      ClipperResult(
        filePath: path,
        title: name,
        duration: info.duration,
        width: info.width,
        height: info.height,
      ),
      name,
    );
  }

  // The real video picker: the platform file picker,
  // videos only, answering the picked file's path (or
  // null when the pick was cancelled or carried no
  // path).
  static Future<String?> _pickVideoFile() async {
    final files = await FilePicker.pickFiles(type: FileType.video);
    return files.isEmpty ? null : files.first.path;
  }

  // The landed panel's Gallery save: the downloaded
  // video itself joins the Gallery (its app-files copy
  // stays — the Make Clips sheet reads it from there).
  // The outcome is written on the panel either way:
  // the saver's own location on success, its real
  // reason on failure.
  Future<void> _saveLandedToGallery() async {
    // The landed download (the panel only stands on one).
    final landed = _landed;
    if (landed == null) return;
    try {
      final location =
          await _saver.saveToGallery(landed.filePath, landed.title);
      if (!mounted) return;
      setState(() => _saveNote = 'Saved to your Gallery ($location).');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saveNote = 'That save did not happen: $e');
    }
  }

  // The landed panel's start-over: back to the link
  // field, the landed download forgotten by the
  // screen (its file stays on the phone — the user's
  // download is never deleted by a navigation).
  void _startOver() {
    setState(() {
      _landed = null;
      _saveNote = '';
    });
    _useDifferentLink();
  }

  // ---- downloading --------------------------------------------------

  // The Download button: start the download, watch its
  // progress, and hand the finished file back to the
  // shell (which starts the project). A cancel or failure
  // returns to the card with the outcome written on it.
  // With [makeClips] (wave 80), the landed file then
  // opens the Make Clips sheet instead of popping at
  // once: the screen pops with the clip the user chose
  // to open, or with the download itself when the sheet
  // closes without a pick — either way a project starts
  // from a real file, and the downloaded video stays
  // untouched on disk.
  Future<void> _startDownload({bool makeClips = false}) async {
    // The fetched video (the button only stands when one
    // is on the card).
    final info = _info;
    if (info == null) return;
    // The quality the user picked (the tallest until a
    // row is tapped — the index is always inside the list,
    // because a fetch resets it and rows only offer what
    // the list holds).
    final option = info.options[_selectedQuality];
    // The running download.
    final download = _source.startDownload(info, option);
    setState(() {
      _download = download;
      _progress = null;
      // A fresh download starts in its first stage.
      _stage = ClipperDownloadStage.downloading;
      _downloadNote = '';
      _phase = _ClipperPhase.downloading;
    });
    // Watch the progress into the bar.
    _progressSubscription = download.progress.listen((fraction) {
      if (mounted) setState(() => _progress = fraction);
    });
    // Watch the stage for the pair's "Merging…" line.
    _stageSubscription = download.stage.listen((stage) {
      if (mounted) setState(() => _stage = stage);
    });
    try {
      // The finished file.
      final file = await download.result;
      if (!mounted) return;
      // Hand the file and its facts back: the shell
      // creates the project and opens the editor. The
      // frame facts are the SELECTED option's (the file
      // IS that quality).
      final result = ClipperResult(
        filePath: file.path,
        title: info.title,
        duration: info.duration,
        width: option.width,
        height: option.height,
      );
      if (!makeClips) {
        if (widget.embedded) {
          // The home (wave 85): nothing pops — the
          // landed download stands on the screen with
          // its next steps under it.
          setState(() {
            _landed = result;
            _saveNote = '';
            _phase = _ClipperPhase.downloaded;
          });
          return;
        }
        Navigator.of(context).pop(result);
        return;
      }
      // The make-clips path: the sheet stands over the
      // landed file; what the screen finally pops with
      // is decided there.
      await _openMakeClips(result, info.title);
    } on ClipperException catch (error) {
      // Cancelled or failed: the card stands again, the
      // outcome written on it, Download ready to retry.
      if (!mounted) return;
      setState(() {
        _downloadNote = error.message;
        _phase = _ClipperPhase.confirm;
      });
    } catch (error) {
      // Anything else: still named, never silent.
      if (!mounted) return;
      setState(() {
        _downloadNote = 'The download failed: $error';
        _phase = _ClipperPhase.confirm;
      });
    } finally {
      // The progress and stage watches end with the
      // download.
      await _progressSubscription?.cancel();
      _progressSubscription = null;
      await _stageSubscription?.cancel();
      _stageSubscription = null;
    }
  }

  // The Make Clips sheet over a just-downloaded file
  // (wave 80): the sheet analyses the video, lists its
  // strongest moments and renders the ticked ones as
  // 9:16 clips. When the user opens one of them, the
  // screen pops with THAT clip's facts (the shell starts
  // its project from the made file); when the sheet
  // closes without a pick, the screen pops with the
  // download's own facts — the plain flow's outcome.
  // The downloaded video is never changed either way.
  Future<void> _openMakeClips(
      ClipperResult downloaded, String videoTitle) async {
    // The service (the button only stands when one was
    // handed in, but stay safe).
    final service = widget.directClipService;
    if (service == null) {
      if (!widget.embedded) {
        Navigator.of(context).pop(downloaded);
      }
      return;
    }
    // The My Brand kit (wave 84), loaded fresh for this
    // visit: the sheet's "Use my brand" switch offers
    // whatever the kit holds NOW, not what it held when
    // this screen opened. A store that cannot be read
    // hands the sheet no kit — plain clips, never a
    // stopped flow.
    BrandKit? kit;
    try {
      kit = await widget.brandStore?.load();
    } catch (_) {
      kit = null;
    }
    if (!mounted) return;
    // The home's sheet (wave 85): a made clip's button
    // SAVES it to the Gallery (there is no editor to
    // open it in), and the sheet stays open for the
    // rest of the batch. The pushed door's sheet keeps
    // its standing shape: the chosen clip is remembered
    // and the screen pops with it below.
    if (widget.embedded) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        enableDrag: false,
        builder: (sheetContext) => DirectClipsSheet(
          videoName: videoTitle,
          sourcePath: downloaded.filePath,
          sourceDuration: downloaded.duration,
          sourceWidth: downloaded.width,
          sourceHeight: downloaded.height,
          introText: 'This finds the video\u2019s strongest '
              'moments and turns the ones you pick into '
              'short 9:16 clips, each with its title and '
              'captions. It runs on this phone \u2014 '
              'nothing is uploaded. The video itself is '
              'not changed.',
          service: service,
          sessionStore: widget.directClipSessionStore ??
              createDefaultDirectClipSessionStore(),
          // The My Brand kit (wave 84), loaded above.
          brandKit: kit,
          useLabel: 'Save to Gallery',
          usedLabel: 'Saved',
          closeOnUse: false,
          onUseClip: (made) async {
            // The Gallery copy is the user's to keep:
            // the saver's own words answer, and a
            // failure throws its real reason up to the
            // sheet's row (the sheet names it there).
            await _saver.saveToGallery(
              made.filePath,
              made.title.isEmpty
                  ? 'PlayCut clip'
                  : made.title,
            );
          },
        ),
      );
      if (!mounted) return;
      // Back on the home: when the sheet stood over a
      // fresh download, the landed panel takes the
      // screen (the same standing the plain download
      // leaves). Over a picked video there is no panel
      // — the screen simply stands as it was.
      if (_info != null) {
        setState(() {
          _landed = downloaded;
          _phase = _ClipperPhase.downloaded;
        });
      }
      return;
    }
    // The made clip the user chose to open, if any.
    MadeClip? chosen;
    // Drag-to-dismiss is OFF, like the guest sheets: a
    // render in flight must not be dismissible by
    // accident. The sheet owns the analysis, the list,
    // the render progress and the Cancel.
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (sheetContext) => DirectClipsSheet(
        videoName: videoTitle,
        sourcePath: downloaded.filePath,
        sourceDuration: downloaded.duration,
        sourceWidth: downloaded.width,
        sourceHeight: downloaded.height,
        introText: 'Your download is ready. This finds '
            'its strongest moments and turns the ones '
            'you pick into short 9:16 clips, each with '
            'its title and captions. It runs on this '
            'phone \u2014 nothing is uploaded. The '
            'downloaded video is not changed.',
        service: service,
        sessionStore: widget.directClipSessionStore ??
            createDefaultDirectClipSessionStore(),
        // The My Brand kit (wave 84), loaded above.
        brandKit: kit,
        useLabel: 'Open in editor',
        closeOnUse: true,
        onUseClip: (made) async {
          chosen = made;
        },
      ),
    );
    if (!mounted) return;
    // Pop with the chosen clip's facts, or the
    // download's own when none was chosen.
    final made = chosen;
    Navigator.of(context).pop(
      made == null
          ? downloaded
          : ClipperResult(
              filePath: made.filePath,
              title: made.title.isEmpty ? videoTitle : made.title,
              duration: made.duration,
              width: made.width,
              height: made.height,
            ),
    );
  }

  // The Cancel button: ask the download to stop. Its
  // result then lands in _startDownload's cancelled path,
  // which writes the outcome on the card.
  void _cancelDownload() {
    unawaited(_download?.cancel());
  }

  // ---- building -----------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // The ambient scheme: the accent and the error tones
    // dress the screen's marks and failure lines.
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        // The branded header: the PlayCut mark — the
        // black/yellow play-button brand image (wave 67) —
        // in a rounded square beside the name, the screen's
        // brand moment, in the DoorCards' icon tile
        // language. (The back button is the AppBar's own,
        // as on every pushed screen.)
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The mark's rounded square: the brand image
            // itself, clipped to the tile's corners.
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset(
                'assets/images/playcut-mark.png',
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 10),
            // The screen's name: the section's brand.
            const Text('PlayCut'),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // What this door does, in one tight line.
            Text(
              widget.embedded
                  ? 'Paste a YouTube link, or pick a video '
                      'from this phone, and make short clips '
                      'from it.'
                  : 'Paste a YouTube link and the video becomes a '
                      'new project.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 16),
            // The link field: the theme's filled soft
            // surface, a link icon at its head, and its
            // Paste / clear actions riding inside its tail.
            TextField(
              // A key so tests can type into the very field.
              key: const ValueKey<String>('clipper-link-field'),
              controller: _linkController,
              focusNode: _linkFocusNode,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: 'YouTube link',
                hintText: 'https://www.youtube.com/watch?v=…',
                // The field's link glyph.
                prefixIcon: const Icon(Icons.link),
                // The in-field actions: Paste always, the
                // clear (×) while the field holds text.
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Paste: the clipboard lands in the
                    // field as if typed.
                    TextButton(
                      // A key so tests can press the very
                      // button.
                      key: const ValueKey<String>('clipper-paste'),
                      onPressed: () => unawaited(_pasteLink()),
                      child: const Text('Paste'),
                    ),
                    // Clear: stands only over a full field.
                    if (_hasLinkText)
                      IconButton(
                        // A key so tests can press the very
                        // button.
                        key: const ValueKey<String>('clipper-clear'),
                        icon: const Icon(Icons.close, size: 20),
                        tooltip: 'Clear the link',
                        onPressed: _clearLink,
                      ),
                  ],
                ),
              ),
            ),
            // The failure line, when a link was refused or a
            // fetch failed: the failure's own words on a
            // soft error-tinted surface with its icon.
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 12),
              _buildNotice(context, _error,
                  key: const ValueKey<String>('clipper-error')),
            ],
            const SizedBox(height: 16),
            // The Fetch button: a spinner stands in its
            // place while a fetch runs.
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                // A key so tests can press the very button.
                key: const ValueKey<String>('clipper-fetch'),
                onPressed:
                    _phase == _ClipperPhase.fetching ? null : _fetch,
                child: _phase == _ClipperPhase.fetching
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                        ),
                      )
                    : const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // The lookup glyph.
                          Icon(Icons.search, size: 20),
                          SizedBox(width: 8),
                          // The button's words.
                          Text('Fetch video'),
                        ],
                      ),
              ),
            ),
            // The confirm card, once a fetch has landed.
            // (On the home, a landed download replaces it
            // with the landed panel below.)
            if (_info != null &&
                _phase != _ClipperPhase.downloaded) ...[
              const SizedBox(height: 24),
              _buildConfirmCard(context),
            ],
            // The home's second entry (wave 85): a video
            // already on the phone goes straight to Make
            // Clips — no link, no download. It stands
            // under the fetch half while the screen is
            // not standing on a landed download.
            if (widget.embedded &&
                _phase != _ClipperPhase.downloaded) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  // A key so tests can press the very button.
                  key: const ValueKey<String>('clipper-pick-video'),
                  onPressed: _phase == _ClipperPhase.fetching ||
                          _phase == _ClipperPhase.downloading
                      ? null
                      : _pickVideo,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The gallery glyph.
                      Icon(Icons.video_library_outlined, size: 20),
                      SizedBox(width: 8),
                      // The button's words.
                      Text('Pick a video from this phone'),
                    ],
                  ),
                ),
              ),
            ],
            // The landed panel (wave 85, the home only):
            // a finished download stands here with its
            // next steps — make its clips, save it to
            // the Gallery, or start over.
            if (widget.embedded &&
                _phase == _ClipperPhase.downloaded &&
                _landed != null) ...[
              const SizedBox(height: 24),
              _buildLandedPanel(context),
            ],
          ],
        ),
      ),
    );
  }

  // The landed panel (wave 85): the downloaded video's
  // title and the plain fact that it is saved on this
  // phone, then its three next steps. The save's
  // outcome line stands under the buttons when a save
  // has been tried.
  Widget _buildLandedPanel(BuildContext context) {
    // The landed download (the panel only builds on one).
    final landed = _landed!;
    return Card(
      key: const ValueKey<String>('clipper-downloaded'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The downloaded video's name.
            Text(
              landed.title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            // Where it stands, in plain words.
            const Text(
              'Downloaded — it is saved on this phone.',
            ),
            const SizedBox(height: 16),
            // The main next step: its clips.
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey<String>(
                    'clipper-downloaded-make-clips'),
                onPressed: () =>
                    _openMakeClips(landed, landed.title),
                child: const Text('Make clips from this video'),
              ),
            ),
            const SizedBox(height: 8),
            // The video itself into the Gallery.
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                key: const ValueKey<String>('clipper-downloaded-save'),
                onPressed: _saveLandedToGallery,
                child: const Text('Save the video to Gallery'),
              ),
            ),
            // The save's outcome, when one has been tried.
            if (_saveNote.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _saveNote,
                key: const ValueKey<String>('clipper-downloaded-note'),
              ),
            ],
            const SizedBox(height: 8),
            // Start over: back to the link field.
            TextButton(
              key: const ValueKey<String>('clipper-downloaded-again'),
              onPressed: _startOver,
              child: const Text('Start over'),
            ),
          ],
        ),
      ),
    );
  }

  // A plain-words outcome on a soft error-tinted surface:
  // an icon and the words themselves, which keep the
  // caller's key (the tests address the line by it). Used
  // by the link/fetch failure line and by the card's
  // download outcome — a download that ended without a
  // file is the same kind of news in both places.
  Widget _buildNotice(BuildContext context, String words, {Key? key}) {
    // The ambient scheme's error tones.
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(AppSpacing.controlRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The notice's icon.
          Icon(
            Icons.error_outline,
            size: 18,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          // The words themselves.
          Expanded(
            child: Text(
              words,
              // The caller's key rides the line itself.
              key: key,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }

  // The confirm card: an elevated card whose thumbnail
  // runs full-bleed across its top (duration and play
  // badges on the picture), then the fetched video's
  // title and channel, the exact file as spec chips, and
  // the Download / progress / Cancel controls for the
  // phase.
  Widget _buildConfirmCard(BuildContext context) {
    // The fetched video (the card only builds when one
    // stands).
    final info = _info!;
    // The quality standing selected (wave 66): the chips
    // and the Download button speak for THIS option.
    final option = info.options[_selectedQuality];
    // Whether the download is running (the card then shows
    // progress and Cancel instead of Download).
    final downloading = _phase == _ClipperPhase.downloading;
    return Card(
      // A key so tests can find the card itself.
      key: const ValueKey<String>('clipper-confirm-card'),
      // The shell card theme supplies the surface, the
      // hairline and the 24 corner; the elevation is
      // stated so the card lifts softly off the page.
      margin: EdgeInsets.zero,
      elevation: 3,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The video's picture, full-bleed across the
          // card's top (the card's clip rounds its top
          // corners), wearing its badges. A picture that
          // cannot load (no connection for the image host,
          // a missing thumbnail) falls back to a plain
          // tile — the card never breaks over its picture.
          Stack(
            children: [
              // The picture itself.
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.network(
                  info.thumbnailUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Container(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    child: const Center(
                      child: Icon(Icons.movie_outlined, size: 40),
                    ),
                  ),
                ),
              ),
              // The play badge: a quiet dark disc at the
              // picture's centre, the way video cards wear
              // it everywhere.
              Positioned.fill(
                child: Center(
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow,
                      size: 30,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              // The duration badge: a dark pill at the
              // picture's bottom-right naming the video's
              // length (only when YouTube stated one).
              if (info.duration > Duration.zero)
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Container(
                    // A key so tests can find the badge
                    // itself.
                    key: const ValueKey<String>(
                        'clipper-duration-badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      formatClipperLength(info.duration),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          // The card's words and controls, padded inside
          // the card's own content inset.
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.card,
              14,
              AppSpacing.card,
              AppSpacing.card,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The video's title, in strong title type.
                Text(
                  info.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                // The channel's row: its initial-letter
                // avatar beside its name.
                if (info.author.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      // The avatar: an accent-tinted circle
                      // carrying the channel's first letter.
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .primaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          // The channel's initial, upper-cased
                          // (the first character, surrogate-
                          // safe through its rune).
                          String.fromCharCode(
                            info.author.trim().runes.first,
                          ).toUpperCase(),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color:
                                Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // The channel's name.
                      Expanded(
                        child: Text(
                          info.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                // The facts as spec chips: the length (when
                // YouTube stated one), then the SELECTED
                // quality's exact file — frame size,
                // container, and its size when stated. The
                // chips follow the picker below: pick another
                // quality and they re-speak for it at once.
                Wrap(
                  // A key so tests can find the chips row
                  // itself.
                  key: const ValueKey<String>('clipper-spec-chips'),
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    // The length chip.
                    if (info.duration > Duration.zero)
                      _SpecChip(
                        icon: Icons.schedule,
                        label: formatClipperLength(info.duration),
                      ),
                    // The frame-size chip.
                    _SpecChip(
                      icon: Icons.aspect_ratio,
                      label: option.resolutionLabel,
                    ),
                    // The container chip.
                    _SpecChip(
                      icon: Icons.movie_outlined,
                      label: option.container.toUpperCase(),
                    ),
                    // The size chip (only when stated).
                    if (option.sizeBytes > 0)
                      _SpecChip(
                        icon: Icons.storage,
                        label: 'about ${formatBytes(option.sizeBytes)}',
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                // The quality picker (wave 66): one row per
                // option the fetch built, tallest first, the
                // standing pick marked. It sleeps while a
                // download runs (the card then shows progress
                // instead of the controls anyway).
                if (!downloading) ...[
                  _buildQualityPicker(context, info),
                  const SizedBox(height: 16),
                ],
                if (downloading) ...[
                  // The progress bar: a fraction when the
                  // size is known, a moving bar when it is
                  // not.
                  LinearProgressIndicator(
                    // A key so tests can find the bar itself.
                    key: const ValueKey<String>('clipper-progress'),
                    value: _progress,
                  ),
                  const SizedBox(height: 8),
                  // The phase line: the parts arriving, or
                  // — a pair's parts both in — ffmpeg joining
                  // them, with the percentage when a fraction
                  // exists (wave 66).
                  Text(
                    _stage == ClipperDownloadStage.merging
                        ? (_progress == null
                            ? 'Merging…'
                            : 'Merging… ${(_progress! * 100).round()}%')
                        : (_progress == null
                            ? 'Downloading…'
                            : 'Downloading… ${(_progress! * 100).round()}%'),
                  ),
                  const SizedBox(height: 12),
                  // The working Cancel.
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      // A key so tests can press the very
                      // button.
                      key: const ValueKey<String>('clipper-cancel'),
                      onPressed: _cancelDownload,
                      child: const Text('Cancel download'),
                    ),
                  ),
                ] else ...[
                  // The last download's outcome, when one
                  // ended without a file (cancelled or
                  // failed): the same soft notice the
                  // fetch failures wear.
                  if (_downloadNote.isNotEmpty) ...[
                    _buildNotice(context, _downloadNote,
                        key: const ValueKey<String>('clipper-note')),
                    const SizedBox(height: 12),
                  ],
                  // Download: the file lands in a new
                  // project.
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      // A key so tests can press the very
                      // button.
                      key: const ValueKey<String>('clipper-download'),
                      onPressed: () => _startDownload(),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // The download glyph.
                          Icon(Icons.download, size: 20),
                          SizedBox(width: 8),
                          // The button's words.
                          Text('Download and start project'),
                        ],
                      ),
                    ),
                  ),
                  // Make clips (wave 80): the same download,
                  // then the Make Clips sheet over the
                  // landed file — its strongest moments as
                  // 9:16 clips. Offered only when a Direct
                  // Clips service was handed in.
                  if (widget.directClipService != null) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        // A key so tests can press the very
                        // button.
                        key: const ValueKey<String>(
                            'clipper-make-clips'),
                        onPressed: () => _startDownload(makeClips: true),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // The clips glyph.
                            Icon(Icons.content_cut, size: 20),
                            SizedBox(width: 8),
                            // The button's words.
                            Text('Download and make clips'),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  // Back to the link field.
                  Center(
                    child: TextButton(
                      onPressed: _useDifferentLink,
                      child: const Text('Use a different link'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // The quality picker (wave 66): a "Quality" label over
  // one selectable row per option — the height in strong
  // type, then the finished file's container and total
  // size as one quiet line; the standing pick wears the
  // accent border and a filled radio mark. Rows are the
  // wave-65 card language: soft surfaces, rounded corners,
  // nothing shouting.
  Widget _buildQualityPicker(BuildContext context, ClipperVideoInfo info) {
    return Column(
      // A key so tests can find the picker itself.
      key: const ValueKey<String>('clipper-quality-picker'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The picker's label.
        Text(
          'Quality',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 8),
        // One row per option, tallest first (the list's
        // own order).
        for (var i = 0; i < info.options.length; i++) ...[
          // A breath between rows.
          if (i > 0) const SizedBox(height: 8),
          // This option's row.
          _buildQualityRow(context, info.options[i], i),
        ],
      ],
    );
  }

  // One quality row (see _buildQualityPicker): the whole
  // row is the tap target; [index] is the option's place
  // in the fetched list, which the tap selects.
  Widget _buildQualityRow(
    BuildContext context,
    ClipperQualityOption option,
    int index,
  ) {
    // The ambient scheme.
    final scheme = Theme.of(context).colorScheme;
    // Whether this row is the standing pick.
    final selected = index == _selectedQuality;
    return InkWell(
      // A key so tests can tap the very row (by its place
      // in the list).
      key: ValueKey<String>('clipper-quality-$index'),
      onTap: () => _selectQuality(index),
      borderRadius: BorderRadius.circular(AppSpacing.controlRadius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          // The pick stands on the accent-tinted surface;
          // the rest on the theme's soft surface.
          color: selected
              ? scheme.primaryContainer
              : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(AppSpacing.controlRadius),
          // The pick wears the accent's hairline.
          border: Border.all(
            color: selected ? scheme.primary : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            // The radio mark: filled for the pick, a plain
            // ring for the rest.
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 20,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            // The height in strong type ("1080p").
            Text(
              option.heightLabel,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(width: 10),
            // The finished file's facts as one quiet line:
            // container, then total size when stated.
            Expanded(
              child: Text(
                option.sizeBytes > 0
                    ? '${option.container.toUpperCase()} · '
                        'about ${formatBytes(option.sizeBytes)}'
                    : option.container.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// One spec chip on the confirm card: a small rounded
// soft-surface pill carrying one fact about the file to
// be downloaded — a tiny icon and the fact's words (the
// length "12:34", the frame "1280 × 720", the container
// "MP4", the size "about 10 MB"). Purely presentational:
// the card composes the facts, the chip only dresses
// one.
class _SpecChip extends StatelessWidget {
  // Creates a spec chip.
  const _SpecChip({required this.icon, required this.label});

  // The fact's tiny icon.
  final IconData icon;

  // The fact's exact words.
  final String label;

  @override
  Widget build(BuildContext context) {
    // The ambient scheme: the shell's soft tile fill, the
    // muted icon, the surface's own words.
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The fact's icon.
          Icon(icon, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: 5),
          // The fact's words.
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
          ),
        ],
      ),
    );
  }
}
