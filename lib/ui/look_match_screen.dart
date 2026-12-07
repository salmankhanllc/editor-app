// look_match_screen.dart — WAVE 89: the Match a
// Look screen. The user names a reference — a video
// they like the LOOK of — and the screen reads its
// main colour and its tone on this phone (engine/
// look_service.dart + look_matcher.dart) and builds
// a style from them, which the Make Clips picker
// then offers beside the shelf styles.
//
// The honesty line stands at the top and again
// under the result, in the open: PlayCut reads the
// reference's main colour and tone and builds a
// style from them — it does NOT copy the other
// creator's cuts or captions. The result shows what
// was measured in the measurement's own plain words
// ("Main colour: strong red · Tone: warm") before
// anything is saved, and a look is only saved when
// the user taps Save — the screen never keeps a
// look behind the user's back.
//
// The reference can be:
//   * the video the user is clipping (already on
//     this phone — a download, in the download
//     homes);
//   * a pasted YouTube link (downloaded through the
//     clipper engine's smallest quality, by the
//     fetcher the home hands in — the option stands
//     only while a fetcher does);
//   * a video picked from the phone (the gallery
//     route, the clipper home's own picker shape).

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/look_matcher.dart';
import '../engine/look_service.dart';
import '../engine/media_probe.dart';
import '../engine/title_png.dart' show clipperAccentArgb;
import '../storage/look_store.dart';

/// The standing honesty line: what a match reads,
/// and what it never does. Printed at the top of
/// the screen and again under a result.
const String lookMatchHonestyLine =
    'PlayCut reads the reference\u2019s main colour '
    'and tone and builds a style from them. It does '
    'not copy the other creator\u2019s cuts or '
    'captions.';

class LookMatchScreen extends StatefulWidget {
  const LookMatchScreen({
    super.key,
    required this.lookService,
    required this.lookStore,
    required this.currentVideo,
    this.referenceFetcher,
    this.videoPicker,
    this.probe,
  });

  /// The look reader (a fake in tests).
  final LookService lookService;

  /// The shelf the saved look joins.
  final LookStore lookStore;

  /// The video the user is clipping: the reference
  /// that is already on this phone.
  final LookReference currentVideo;

  /// The pasted-link fetcher, when the home hands
  /// one in (the clipper doors do; a home without a
  /// YouTube source simply offers no link option).
  final LookReferenceFetcher? referenceFetcher;

  /// The video picker seam (the real file picker
  /// when null, videos only).
  final Future<String?> Function()? videoPicker;

  /// The media probe for a picked video's facts
  /// (the real platform probe when null).
  final MediaProbe? probe;

  @override
  State<LookMatchScreen> createState() => _LookMatchScreenState();
}

// Which step the screen stands on.
enum _MatchPhase {
  // The reference choices (and any failure line).
  choosing,

  // A fetch or a reading is running.
  working,

  // The measurement stands, waiting for Save.
  result,
}

class _LookMatchScreenState extends State<LookMatchScreen> {
  // The link field's controller.
  final TextEditingController _linkController = TextEditingController();

  // The step the screen stands on.
  _MatchPhase _phase = _MatchPhase.choosing;

  // The working step's words ('' between steps).
  String _stage = '';

  // The failure line, in the failure's own plain
  // words ('' = nothing to say).
  String _error = '';

  // How many looks the shelf already holds (the
  // Save cap's truth — loaded when the screen opens
  // and refreshed after a save).
  int _savedCount = 0;

  // The measurement and the reference it came from
  // (null until a reading lands).
  LookMeasurement? _measurement;
  LookReference? _reference;

  @override
  void initState() {
    super.initState();
    // The shelf's standing, for the cap note.
    unawaited(_loadCount());
  }

  @override
  void dispose() {
    _linkController.dispose();
    super.dispose();
  }

  // The shelf's count, read fresh (the cap note must
  // speak for the shelf as it stands NOW).
  Future<void> _loadCount() async {
    try {
      final looks = await widget.lookStore.load();
      if (mounted) setState(() => _savedCount = looks.length);
    } catch (_) {
      // An unreadable shelf reads as its cap's safest
      // answer: the note simply does not stand.
    }
  }

  // True when the shelf holds its cap of looks: a
  // new one cannot be saved until one is deleted in
  // the picker (the store enforces the same cap at
  // its own door).
  bool get _shelfFull => _savedCount >= LookStore.maxLooks;

  // ---- the flows ------------------------------------

  // "Use the video you are clipping": it is already
  // on this phone — the reading starts at once.
  Future<void> _useCurrent() => _measure(widget.currentVideo);

  // The pasted link: the fetcher downloads the
  // video (its smallest quality), then the reading
  // runs over the landed file.
  Future<void> _fetchLink() async {
    // The fetcher (the button only stands while one
    // was handed in, but stay safe).
    final fetcher = widget.referenceFetcher;
    if (fetcher == null) return;
    setState(() {
      _phase = _MatchPhase.working;
      _stage = 'Downloading the reference\u2026';
      _error = '';
    });
    final LookReference reference;
    try {
      reference = await fetcher.downloadLink(_linkController.text.trim());
    } on LookException catch (e) {
      // The fetch's own words (a refused link, a
      // failed download): back to the choices with
      // the reason standing.
      if (!mounted) return;
      setState(() {
        _phase = _MatchPhase.choosing;
        _error = e.message;
      });
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _MatchPhase.choosing;
        _error = '$e';
      });
      return;
    }
    if (!mounted) return;
    await _measure(reference);
  }

  // "Pick a video from this phone": the picker, the
  // probe for its facts, then the reading. A file
  // the probe cannot read is refused in plain words
  // (the clipper home's own habit).
  Future<void> _pickVideo() async {
    // The picker: the seam when one was handed in.
    final picker = widget.videoPicker ?? _pickVideoFile;
    final path = await picker();
    if (path == null || !mounted) return;
    // The picked file's facts, for the frame spread.
    final probe = widget.probe ?? createDefaultProbe();
    final MediaInfo info;
    try {
      info = await probe.probe(path);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'That video could not be read: $e');
      return;
    }
    if (!mounted) return;
    await _measure(LookReference(
      filePath: path,
      // The file's own name is its title here (the
      // clipper home's rule for a picked video).
      title: path.split('/').last,
      duration: info.duration,
    ));
  }

  // The real video picker: the platform file picker,
  // videos only (the clipper home's own shape).
  static Future<String?> _pickVideoFile() async {
    final files = await FilePicker.pickFiles(type: FileType.video);
    return files.isEmpty ? null : files.first.path;
  }

  // The reading itself: the service measures the
  // reference, and the result stands with what was
  // measured. A failure returns to the choices with
  // its own words standing.
  Future<void> _measure(LookReference reference) async {
    setState(() {
      _phase = _MatchPhase.working;
      _stage = 'Reading its colours\u2026';
      _error = '';
    });
    try {
      final measurement = await widget.lookService.measure(
        filePath: reference.filePath,
        duration: reference.duration,
      );
      if (!mounted) return;
      setState(() {
        _measurement = measurement;
        _reference = reference;
        _phase = _MatchPhase.result;
      });
    } on LookException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _MatchPhase.choosing;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _MatchPhase.choosing;
        _error = '$e';
      });
    }
  }

  // Save: the look joins the shelf under a name
  // taken from the reference, and the screen pops
  // with it so the picker can stand on it at once.
  Future<void> _save() async {
    // The measurement and its reference (the button
    // only stands while both do, but stay safe).
    final measurement = _measurement;
    final reference = _reference;
    if (measurement == null || reference == null) return;
    // The look, whole: a fresh id (the save's own
    // stamp — two looks from one reference at
    // different times are two looks), the reference's
    // name, and the measurement's answers.
    final look = SavedLook(
      id: 'look-${DateTime.now().millisecondsSinceEpoch}',
      name: lookNameFor(reference.title),
      accentArgb: measurement.accentArgb,
      grade: measurement.grade,
      summary: measurement.summaryLine,
    );
    final List<SavedLook> shelf;
    try {
      shelf = await widget.lookStore.add(look);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'That look was not saved: $e');
      return;
    }
    if (!mounted) return;
    // The store's cap is the last word: a look the
    // shelf could not take (it filled between the
    // open and the save) is not announced as saved.
    if (!shelf.any((entry) => entry.id == look.id)) {
      setState(() {
        _savedCount = shelf.length;
        _error = 'Your shelf of looks is full '
            '(${LookStore.maxLooks}). Delete one in '
            'the style picker to save another.';
      });
      return;
    }
    Navigator.of(context).pop(look);
  }

  // ---- building -------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Match a look')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The honesty line, standing before
            // anything runs (see the file header).
            const Text(
              lookMatchHonestyLine,
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 16),
            // The failure line, when a step failed.
            if (_error.isNotEmpty) ...[
              Text(
                _error,
                key: const ValueKey<String>('look-match-error'),
              ),
              const SizedBox(height: 12),
            ],
            // The body by standing.
            switch (_phase) {
              _MatchPhase.choosing => _buildChoosing(context),
              _MatchPhase.working => _buildWorking(context),
              _MatchPhase.result => _buildResult(context),
            },
          ],
        ),
      ),
    );
  }

  // The choices: the video being clipped, the link
  // (while a fetcher stands), and the phone pick.
  Widget _buildChoosing(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The reference already on the phone.
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey<String>('look-match-current'),
            onPressed: _useCurrent,
            child: Text(
              'Use the video you are clipping: '
              '${widget.currentVideo.title}',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        const SizedBox(height: 16),
        // The pasted link, while the home handed a
        // fetcher in.
        if (widget.referenceFetcher != null) ...[
          TextField(
            key: const ValueKey<String>('look-match-link-field'),
            controller: _linkController,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'YouTube link',
              hintText: 'https://www.youtube.com/watch?v=\u2026',
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: const ValueKey<String>('look-match-fetch'),
              onPressed: _fetchLink,
              child: const Text('Download it and read its look'),
            ),
          ),
          const SizedBox(height: 8),
          // What the link download is, in the open:
          // the smallest quality, kept as a download.
          const Text(
            'The reference is downloaded in its '
            'smallest quality — a look needs its '
            'colours, not its size — and stays on '
            'this phone as a download.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 16),
        ],
        // A video already on the phone.
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            key: const ValueKey<String>('look-match-pick'),
            onPressed: _pickVideo,
            child: const Text('Pick a video from this phone'),
          ),
        ),
      ],
    );
  }

  // The working step: a spinner and its words.
  Widget _buildWorking(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LinearProgressIndicator(
          key: ValueKey<String>('look-match-progress'),
        ),
        const SizedBox(height: 12),
        Text(_stage),
      ],
    );
  }

  // The result: what was measured, in the
  // measurement's own words, the accent it will
  // wear, and the Save (or the cap's plain note).
  Widget _buildResult(BuildContext context) {
    // The measurement (the step only stands on one).
    final measurement = _measurement!;
    // The accent the style will wear: the measured
    // colour, or the standing yellow when none stood
    // out (the renderer's own rule, shown honestly).
    final accent = measurement.accentArgb ?? clipperAccentArgb;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The reference the look came from.
        Text(
          'From: ${_reference?.title ?? ''}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        // The measured words, with the accent beside
        // them as a swatch.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The accent swatch.
            Container(
              key: const ValueKey<String>('look-match-swatch'),
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Color(accent),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            ),
            const SizedBox(width: 12),
            // The words themselves.
            Expanded(
              child: Text(
                measurement.summaryLine,
                key: const ValueKey<String>('look-match-summary'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // What the look will be called.
        Text('It will be saved as \u201C${lookNameFor(_reference?.title ?? '')}\u201D.'),
        const SizedBox(height: 8),
        // The measured numbers, in plain form: the
        // facts under the words.
        Text(
          'Read from $lookFrameCount frames of the '
          'reference, on this phone.',
          style: const TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        // The honesty line again, under the result.
        const Text(
          lookMatchHonestyLine,
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 16),
        // Save — or the cap's note in its place.
        if (_shelfFull)
          Text(
            'You already keep ${LookStore.maxLooks} looks. '
            'Delete one in the style picker to save '
            'another.',
            key: const ValueKey<String>('look-match-full'),
          )
        else
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey<String>('look-match-save'),
              onPressed: _save,
              child: const Text('Save this look'),
            ),
          ),
      ],
    );
  }
}
