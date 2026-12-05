// teleprompter_screen.dart — the TELEPROMPTER door
// (wave 72): write the words, stand in front of the
// camera, and read them as they scroll — the finished
// recording starts a NEW project as its first clip (the
// shell does that part; this screen hands it back as a
// [TeleprompterResult] through the navigator, the
// Clipper screen's return pattern).
//
// The screen's three stages, in the order a visit runs:
//   1. THE SHELF: the user's saved scripts, newest-touched
//      first (storage/prompter_scripts_store.dart), each
//      with its word count and reading time, a Record
//      button and an edit tap. The empty shelf explains
//      itself and offers the first script.
//   2. THE EDITOR: a name field and the words themselves,
//      with the live word count and reading-time estimate
//      under them. Save keeps the script on the shelf;
//      "Record with this script" saves and walks straight
//      to the camera.
//   3. THE RECORD VIEW: the camera preview full-bleed,
//      the script scrolling in a band across it (models/
//      prompter_scroll.dart does the maths), a 3-2-1
//      countdown before the recording and the scroll
//      start TOGETHER (so the video holds no countdown),
//      speed and text-size steppers, a camera flip, and
//      the one big record/stop button. A tap on the words
//      pauses or resumes the scroll — the recording runs
//      on either way. Stopping probes the finished file
//      and hands its facts back as the result.
//
// THE CAMERA IS A SEAM (engine/prompter_camera.dart):
// the app uses the plugin camera; tests pass a fake, so
// the whole flow — countdown, scroll, pause, stop — runs
// without a phone. Where the camera cannot be had, the
// record view shows the seam's named reason and nothing
// pretends otherwise; the shelf and editor never needed
// the camera at all.
//
// VOICE-FOLLOW, HONESTLY: Monito's prompter follows the
// speaker's voice. This one does not, and the reason is
// structural, not effort: the app's only speech listener
// (wave 68's captions channel) hears FILES after the
// fact, not a live microphone — and a live listener
// would fight the recording itself for the phone's one
// microphone, risking the video's own sound. Rather
// than dress a timer up as listening, the scroll is a
// steady, user-paced one (speed steppers, tap to pause),
// and this note stands where a future wave can find it.

import 'dart:async';

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../account/key_value_store.dart';
import '../engine/media_probe.dart';
import '../engine/prompter_camera.dart';
import '../models/prompter_script.dart';
import '../models/prompter_scroll.dart';
import '../storage/prompter_scripts_store.dart';

// What a finished Teleprompter recording hands back to
// the shell: the file and its probed facts — the shape
// the shell builds the new project's first clip from
// (the ClipperResult shape, mirrored).
class TeleprompterResult {
  // The recorded video's file, in the app's own files
  // folder (the camera seam files it there).
  final String filePath;

  // The recording's length, from the probe.
  final Duration duration;

  // The recorded frame's pixel size, from the probe.
  final int width;
  final int height;

  // The name of the script that was read — the new
  // project is named after it.
  final String scriptName;

  const TeleprompterResult({
    required this.filePath,
    required this.duration,
    required this.width,
    required this.height,
    required this.scriptName,
  });
}

// The screen's stage: the shelf, the script editor, or
// the record view. One route, three stages — the back
// button walks them in reverse (record → shelf, editor
// → shelf) and only the shelf's back leaves the door.
enum _Stage { shelf, editor, record }

// The record view's own phases, in running order.
enum _RecordPhase {
  // The camera is being stood up.
  opening,

  // The camera could not be had: the reason stands.
  unavailable,

  // Preview live, standing by: the next record tap runs
  // the countdown.
  ready,

  // The 3-2-1 is running: nothing records yet.
  countdown,

  // The camera records and the script scrolls.
  recording,

  // The stop landed: the file is being probed before
  // the result travels back to the shell.
  finishing,
}

// The Teleprompter door's screen.
class TeleprompterScreen extends StatefulWidget {
  const TeleprompterScreen({
    super.key,
    this.store,
    this.camera,
    this.probe,
  });

  // Optional script shelf. The app leaves this null and
  // the shell hands its own (built over the app's
  // key-value store); widget tests may pass one over an
  // in-memory store. When null AND no shell handed one,
  // the screen builds the SharedPreferences-backed one.
  final PrompterScriptsStore? store;

  // Optional camera seam (tests pass a fake, so the
  // record flow runs without a phone). Null = the real
  // plugin camera.
  final PrompterCamera? camera;

  // Optional media probe for the finished recording's
  // facts (tests pass a fake). Null = the platform probe.
  final MediaProbe? probe;

  @override
  State<TeleprompterScreen> createState() => _TeleprompterScreenState();
}

class _TeleprompterScreenState extends State<TeleprompterScreen>
    with SingleTickerProviderStateMixin {
  // The script shelf: the one handed in, or the real
  // SharedPreferences-backed store.
  late final PrompterScriptsStore _store = widget.store ??
      PrompterScriptsStore(SharedPreferencesKeyValueStore());

  // The camera: the one handed in (tests), or the real
  // plugin camera.
  late final PrompterCamera _camera =
      widget.camera ?? createDefaultPrompterCamera();

  // The probe for the finished recording's facts.
  late final MediaProbe _probe = widget.probe ?? createDefaultProbe();

  // ---- shared state ------------------------------------

  // Which stage stands.
  _Stage _stage = _Stage.shelf;

  // The shelf as loaded (and as every save returns it),
  // newest-touched first.
  List<PrompterScript> _scripts = const [];

  // The reading settings, loaded with the shelf and
  // saved on every change the record view makes.
  PrompterSettings _settings = const PrompterSettings();

  // True until the first shelf load lands: the shelf
  // shows a spinner rather than flashing its empty state
  // at a user who has scripts.
  bool _loading = true;

  // ---- editor state ------------------------------------

  // The script being edited, or null while a NEW script
  // is being written (its id is minted at save).
  PrompterScript? _editing;

  // The name field's controller.
  final TextEditingController _nameController = TextEditingController();

  // The words field's controller.
  final TextEditingController _textController = TextEditingController();

  // The words field's live word count (the estimate line
  // under the field reads it; kept by the controller's
  // listener).
  int _draftWordCount = 0;

  // ---- record state ------------------------------------

  // The script being read on camera.
  PrompterScript? _recordScript;

  // The record view's phase.
  _RecordPhase _phase = _RecordPhase.opening;

  // The named reason the camera could not be had, while
  // the phase is unavailable.
  String? _cameraReason;

  // The scroll engine for this record visit.
  final PrompterScrollModel _scroll = PrompterScrollModel();

  // The frame clock: drives the countdown, the scroll
  // and the recording timer from one heartbeat.
  Ticker? _ticker;

  // The last tick's stamp, for the tick's own length.
  Duration _lastTick = Duration.zero;

  // How long the countdown has run (its number is what's
  // left of three seconds).
  Duration _countdownElapsed = Duration.zero;

  // How long the camera has been recording.
  Duration _recordedElapsed = Duration.zero;

  // The wrapped lines for the standing text size and
  // band width, with the key they were wrapped for — the
  // wrap is measured work, so it is redone only when its
  // inputs change, never per frame (see _wrappedLines).
  List<String> _linesCache = const [];
  String _linesCacheKey = '';

  // The standing line height and scroll ceiling, written
  // by the record view's build (which knows the size and
  // the wrapped lines) and read by the tick (which knows
  // the time) — the two halves of the scroll meet here.
  double _lineHeightPx = 0;
  double _maxOffsetPx = 0;

  // Why finishing failed, while the phase stands at
  // finishing with the reason shown (the recording's
  // file is kept either way — see _stopAndFinish).
  String? _finishReason;

  // The countdown's whole length.
  static const Duration _countdownLength = Duration(seconds: 3);

  // The gap between the script text's size and its line
  // height: a line stands this factor of the font tall.
  static const double _lineHeightFactor = 1.35;

  @override
  void initState() {
    super.initState();
    // The words field's listener keeps the draft word
    // count (and with it the estimate line) live.
    _textController.addListener(_onDraftText);
    // Load the shelf and the settings.
    unawaited(_load());
  }

  @override
  void dispose() {
    // The clock and the camera go with the screen,
    // whatever stage stands.
    _ticker?.dispose();
    unawaited(_camera.close());
    _nameController.dispose();
    _textController.dispose();
    super.dispose();
  }

  // Reads the shelf and the settings. Any failure leaves
  // the empty shelf and the default settings — the
  // store's readers are lenient by contract, and a store
  // hiccup must never crash this screen either.
  Future<void> _load() async {
    try {
      // Both reads before the first frame of content.
      final scripts = await _store.load();
      final settings = await _store.loadSettings();
      if (!mounted) return;
      setState(() {
        _scripts = scripts;
        _settings = settings;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  // The draft's word count, recomputed as the words
  // change (the estimate line under the field reads it).
  void _onDraftText() {
    // Counted the model's own way, off a throwaway
    // script shape so the rule lives in one place.
    final count = PrompterScript(
      id: '',
      name: '',
      text: _textController.text,
      updatedAtMs: 0,
    ).wordCount;
    if (count != _draftWordCount) {
      setState(() => _draftWordCount = count);
    }
  }

  // ---- shelf -------------------------------------------

  // Opens the editor on a NEW script: blank fields, no
  // script held.
  void _newScript() {
    setState(() {
      _editing = null;
      _nameController.clear();
      _textController.clear();
      _draftWordCount = 0;
      _stage = _Stage.editor;
    });
  }

  // Opens the editor on an existing script: its name and
  // words in the fields.
  void _editScript(PrompterScript script) {
    setState(() {
      _editing = script;
      _nameController.text = script.name;
      _textController.text = script.text;
      _draftWordCount = script.wordCount;
      _stage = _Stage.editor;
    });
  }

  // Deletes a script from the shelf, after the user's
  // confirmation (a script is hand-written work; one
  // stray tap must never be its end). The shelf reloads
  // from the store's answer. Answers whether the script
  // was actually deleted (the editor's delete leaves for
  // the shelf only when it was).
  Future<bool> _deleteScript(PrompterScript script) async {
    // The confirmation: name the script, ask plainly.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this script?'),
        content: Text(
          '“${script.name}” will be removed from your '
          'Teleprompter shelf. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            key: const ValueKey<String>('prompter-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    // Off the shelf; the store answers the shelf as it
    // now stands.
    final scripts = await _store.removeScript(script.id);
    if (!mounted) return false;
    setState(() => _scripts = scripts);
    return true;
  }

  // ---- editor ------------------------------------------

  // The name a save uses: the typed name when it holds
  // words; otherwise the text's first line, shortened;
  // otherwise a plain standing name.
  String _saveName(String text) {
    // The typed name wins.
    final typed = _nameController.text.trim();
    if (typed.isNotEmpty) return typed;
    // The first line, capped so a long opening sentence
    // does not become an unwieldy shelf name.
    final first = PrompterScript(
      id: '',
      name: '',
      text: text,
      updatedAtMs: 0,
    ).firstLine;
    if (first.isEmpty) return 'Untitled script';
    return first.length <= 42 ? first : '${first.substring(0, 42)}…';
  }

  // Saves the draft: a new script is minted and added
  // (the shelf-full rule applies — see the store), an
  // existing one is updated. Answers the saved script,
  // or null when the save did not happen (blank words,
  // or a full shelf for a new script — both said in
  // plain words before this answers).
  Future<PrompterScript?> _saveDraft() async {
    // The words as written; blank words save nothing.
    final text = _textController.text;
    if (text.trim().isEmpty) {
      _say('Write a few words first — a script needs '
          'something to read.');
      return null;
    }
    // The save moment, shared by the script's stamp and
    // (for a new script) its minted id.
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // The name the save uses.
    final name = _saveName(text);
    // An existing script: update it in place (id kept).
    final editing = _editing;
    if (editing != null) {
      final saved = editing.copyWith(
        name: name,
        text: text,
        updatedAtMs: nowMs,
      );
      final scripts = await _store.updateScript(saved);
      if (!mounted) return null;
      setState(() {
        _scripts = scripts;
        _editing = saved;
        _nameController.text = name;
      });
      return saved;
    }
    // A new script on a FULL shelf: refuse in words, the
    // store's cap rule spoken by the screen (the store
    // itself would refuse silently as a backstop).
    if (_scripts.length >= PrompterScriptsStore.maxScripts) {
      _say('Your shelf holds all '
          '${PrompterScriptsStore.maxScripts} scripts. '
          'Delete one to add another.');
      return null;
    }
    // Mint, add, and stand the shelf as saved.
    final saved = PrompterScript(
      id: PrompterScriptsStore.mintId(nowMs, _scripts),
      name: name,
      text: text,
      updatedAtMs: nowMs,
    );
    final scripts = await _store.addScript(saved);
    if (!mounted) return null;
    setState(() {
      _scripts = scripts;
      _editing = saved;
      _nameController.text = name;
    });
    return saved;
  }

  // The Save tap: save the draft, say so, and return to
  // the shelf (where the saved script stands at the top).
  Future<void> _onSaveTap() async {
    final saved = await _saveDraft();
    if (saved == null || !mounted) return;
    _say('Script saved.');
    setState(() => _stage = _Stage.shelf);
  }

  // The editor's Record tap: save the draft, then walk
  // straight to the camera with it.
  Future<void> _onEditorRecordTap() async {
    final saved = await _saveDraft();
    if (saved == null || !mounted) return;
    await _startRecord(saved);
  }

  // A short line said at the screen's foot (the house
  // snackbar habit).
  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // ---- record ------------------------------------------

  // Walks to the record view with [script]: the script
  // becomes the last-used one (settings) and stands at
  // the shelf's top (a touch), the scroll is reset, and
  // the camera is stood up.
  Future<void> _startRecord(PrompterScript script) async {
    // The settings remember this script; the shelf
    // stands it first. Both are shelf bookkeeping — a
    // failure in either must not bar the camera, so they
    // ride unawaited behind the walk.
    unawaited(_store.touchScript(
      script.id,
      DateTime.now().millisecondsSinceEpoch,
    ));
    unawaited(_store.saveSettings(
      _settings.copyWith(lastScriptId: script.id),
    ));
    setState(() {
      _recordScript = script;
      _settings = _settings.copyWith(lastScriptId: script.id);
      _stage = _Stage.record;
      _phase = _RecordPhase.opening;
      _cameraReason = null;
      _finishReason = null;
      _recordedElapsed = Duration.zero;
      _countdownElapsed = Duration.zero;
      _scroll.reset();
    });
    // Stand the camera up; its answer decides the phase.
    // (The frame clock starts only when the countdown
    // does — a standing-by record view needs no heartbeat,
    // and an idle ticker would turn the phone's frames
    // for nothing.)
    try {
      await _camera.open();
      if (!mounted || _stage != _Stage.record) return;
      setState(() => _phase = _RecordPhase.ready);
    } on PrompterCameraException catch (e) {
      if (!mounted || _stage != _Stage.record) return;
      setState(() {
        _phase = _RecordPhase.unavailable;
        _cameraReason = e.message;
      });
    } catch (_) {
      if (!mounted || _stage != _Stage.record) return;
      setState(() {
        _phase = _RecordPhase.unavailable;
        _cameraReason = 'The camera could not be opened. '
            'Try again in a moment.';
      });
    }
  }

  // Leaves the record view for the shelf: the camera is
  // closed and the clock stopped. Mid-recording, leaving
  // is not offered (the stop button is the way out, and
  // it keeps the recording) — the back affordances below
  // all respect that.
  Future<void> _leaveRecord() async {
    _stopTicker();
    await _camera.close();
    if (!mounted) return;
    setState(() => _stage = _Stage.shelf);
    // The shelf may have been re-ordered by the touch at
    // record entry: reload it so it stands true.
    unawaited(_load());
  }

  // Starts the frame clock (idempotent — one ticker per
  // record visit).
  void _startTicker() {
    if (_ticker != null) return;
    _lastTick = Duration.zero;
    _ticker = createTicker(_onTick)..start();
  }

  // Stops and drops the frame clock.
  void _stopTicker() {
    _ticker?.dispose();
    _ticker = null;
  }

  // One heartbeat of the record view: the countdown runs
  // down (and lands in the recording), the scroll and
  // the recording timer run while the camera records.
  void _onTick(Duration elapsed) {
    // This tick's length (the first tick measures from
    // zero and moves nothing).
    final dt = elapsed - _lastTick;
    _lastTick = elapsed;
    if (dt <= Duration.zero) return;
    switch (_phase) {
      case _RecordPhase.countdown:
        // The countdown accrues; its landing starts the
        // recording itself (see _beginRecording).
        _countdownElapsed += dt;
        if (_countdownElapsed >= _countdownLength) {
          unawaited(_beginRecording());
        }
        if (mounted) setState(() {});
      case _RecordPhase.recording:
        // The timer and the scroll accrue together.
        _recordedElapsed += dt;
        _scroll.advance(
          dt,
          lineHeightPx: _lineHeightPx,
          speedFactor: _settings.speedFactor,
          maxOffsetPx: _maxOffsetPx,
        );
        if (mounted) setState(() {});
      default:
        // Every other phase stands still under the clock.
        break;
    }
  }

  // The countdown landed: the camera starts recording
  // and the scroll starts with it — together, so the
  // video holds no countdown and no dead air.
  Future<void> _beginRecording() async {
    try {
      await _camera.startRecording();
    } on PrompterCameraException catch (e) {
      // The camera refused at the last moment: say why
      // and stand back at ready (the user may retry).
      if (!mounted) return;
      _stopTicker();
      setState(() {
        _phase = _RecordPhase.ready;
        _countdownElapsed = Duration.zero;
      });
      _say(e.message);
      return;
    }
    if (!mounted || _stage != _Stage.record) return;
    setState(() {
      _phase = _RecordPhase.recording;
      _recordedElapsed = Duration.zero;
      _scroll.start();
    });
  }

  // The record button's tap, by phase: ready starts the
  // countdown; the countdown's tap cancels back to ready;
  // recording's tap is the stop.
  void _onRecordButton() {
    switch (_phase) {
      case _RecordPhase.ready:
        // The countdown starts the frame clock (it drives
        // the count, then the scroll and the timer).
        _startTicker();
        setState(() {
          _phase = _RecordPhase.countdown;
          _countdownElapsed = Duration.zero;
          _scroll.reset();
        });
      case _RecordPhase.countdown:
        // Cancelled before it landed: the clock stops and
        // the view stands by again.
        _stopTicker();
        setState(() {
          _phase = _RecordPhase.ready;
          _countdownElapsed = Duration.zero;
        });
      case _RecordPhase.recording:
        unawaited(_stopAndFinish());
      default:
        // Opening, unavailable, finishing: no action.
        break;
    }
  }

  // The stop: the camera hands the finished file over,
  // the probe reads its facts, and the result travels
  // back to the shell, which starts the project. A probe
  // failure keeps the file and says why, standing at
  // finishing with the reason and a way back — the
  // recording is never silently dropped.
  Future<void> _stopAndFinish() async {
    // The clock's work is done (the scroll and the timer
    // both stop with the recording).
    _stopTicker();
    setState(() => _phase = _RecordPhase.finishing);
    // The camera's half: stop and answer the file.
    final String path;
    try {
      path = await _camera.stopRecording();
    } on PrompterCameraException catch (e) {
      if (!mounted) return;
      setState(() => _finishReason = e.message);
      return;
    }
    // The probe's half: the file's facts.

    final MediaInfo info;
    try {
      info = await _probe.probe(path);
    } catch (e) {
      if (!mounted) return;
      setState(() => _finishReason =
          'Your recording was saved, but its details could '
          'not be read: $e');
      return;
    }
    if (!mounted) return;
    // The result travels: file, facts, and the script's
    // name (the project takes it).
    Navigator.of(context).pop<TeleprompterResult>(
      TeleprompterResult(
        filePath: path,
        duration: info.duration,
        width: info.width,
        height: info.height,
        scriptName: _recordScript?.name ?? 'Teleprompter recording',
      ),
    );
  }

  // A tap on the words while recording: pause the scroll
  // where it stands, or resume it. The recording itself
  // never pauses — only the words hold.
  void _onBandTap() {
    if (_phase != _RecordPhase.recording) return;
    setState(() {
      if (_scroll.playing) {
        _scroll.pause();
      } else if (!_scroll.atEnd) {
        _scroll.start();
      }
    });
  }

  // The camera flip tap: the seam swaps cameras and the
  // preview rebuilds. Only standing still (ready) — a
  // flip mid-recording is not offered.
  Future<void> _onFlip() async {
    if (_phase != _RecordPhase.ready) return;
    try {
      await _camera.flip();
      if (mounted) setState(() {});
    } on PrompterCameraException catch (e) {
      _say(e.message);
    }
  }

  // A speed step: the factor moves one step within its
  // bounds, and the settings are saved (the record view
  // reopens as left).
  void _stepSpeed(int direction) {
    final next = PrompterSettings.clampSpeed(
      _settings.speedFactor + direction * PrompterSettings.speedStep,
    );
    if (next == _settings.speedFactor) return;
    setState(() => _settings = _settings.copyWith(speedFactor: next));
    unawaited(_store.saveSettings(_settings));
  }

  // A text-size step: the size moves one step within its
  // bounds and the settings are saved. The wrap follows
  // on the next build (its cache key holds the size).
  void _stepFontSize(int direction) {
    final next = PrompterSettings.clampFontSize(
      _settings.fontSize + direction * PrompterSettings.fontSizeStep,
    );
    if (next == _settings.fontSize) return;
    setState(() => _settings = _settings.copyWith(fontSize: next));
    unawaited(_store.saveSettings(_settings));
  }

  // The wrapped lines for the standing script, size and
  // band width — cached on exactly those inputs, so the
  // per-frame rebuilds while scrolling never re-measure
  // the text (see the fields' note).
  List<String> _wrappedLines(double bandWidth) {
    // The script's words and the standing text style.
    final script = _recordScript;
    if (script == null) return const [];
    final style = _prompterTextStyle(_settings.fontSize);
    // The cache key: everything the wrap depends on.
    final key = '${script.id}|${script.text.hashCode}|'
        '${_settings.fontSize}|$bandWidth';
    if (key != _linesCacheKey) {
      _linesCacheKey = key;
      _linesCache = wrapPrompterLines(script.text, style, bandWidth);
    }
    return _linesCache;
  }

  // The script text's style at a size: white, half-bold,
  // the standing line-height factor. One builder so the
  // wrap measures exactly what the band draws.
  TextStyle _prompterTextStyle(double fontSize) {
    return TextStyle(
      fontSize: fontSize,
      height: _lineHeightFactor,
      fontWeight: FontWeight.w600,
      color: Colors.white,
    );
  }

  // ---- build -------------------------------------------

  @override
  Widget build(BuildContext context) {
    // The record view is its own full-screen world (the
    // camera, in the dark) — it builds apart from the
    // shelved stages.
    if (_stage == _Stage.record) return _buildRecord(context);
    return Scaffold(
      appBar: AppBar(
        // The editor's title says what stands in it; the
        // shelf's is the door's own name.
        title: Text(_stage == _Stage.editor ? 'Script' : 'Teleprompter'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            // From the editor, back is to the shelf; from
            // the shelf, back leaves the door.
            if (_stage == _Stage.editor) {
              setState(() => _stage = _Stage.shelf);
            } else {
              Navigator.of(context).pop();
            }
          },
        ),
      ),
      body: _stage == _Stage.editor
          ? _buildEditor(context)
          : _buildShelf(context),
    );
  }

  // The shelf stage: the scripts, newest-touched first,
  // over a New script button.
  Widget _buildShelf(BuildContext context) {
    // Still loading: a spinner, never a flashed empty
    // state.
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    // The empty shelf explains itself and offers the
    // first script.
    if (_scripts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.subtitles_outlined, size: 56),
              const SizedBox(height: 16),
              const Text(
                'No scripts yet',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              const Text(
                'Write the words you will say on camera, '
                'then read them here as they scroll while '
                'you record.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const ValueKey<String>('prompter-new-script'),
                onPressed: _newScript,
                icon: const Icon(Icons.add),
                label: const Text('Write your first script'),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The new-script button stands over the shelf.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: FilledButton.icon(
            key: const ValueKey<String>('prompter-new-script'),
            onPressed: _newScript,
            icon: const Icon(Icons.add),
            label: const Text('New script'),
          ),
        ),
        // The shelf-full note, when the shelf is full
        // (the store's cap, quoted from its own constant).
        if (_scripts.length >= PrompterScriptsStore.maxScripts)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Your shelf is full — delete a script to add '
              'another.',
            ),
          ),
        // The scripts themselves.
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            itemCount: _scripts.length,
            itemBuilder: (context, index) =>
                _scriptCard(context, _scripts[index]),
          ),
        ),
      ],
    );
  }

  // One script's shelf card: its name, its opening line,
  // its length in words and reading time, and its two
  // actions — record with it, delete it. The card itself
  // opens the editor.
  Widget _scriptCard(BuildContext context, PrompterScript script) {
    // The reading time at the standing speed setting.
    final readTime = PrompterScrollModel.estimatedReadTime(
      wordCount: script.wordCount,
      speedFactor: _settings.speedFactor,
    );
    return Card(
      key: ValueKey<String>('prompter-script-${script.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _editScript(script),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // The name, taking the row's room.
                  Expanded(
                    child: Text(
                      script.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  // Record with this script.
                  IconButton(
                    key: ValueKey<String>('prompter-record-${script.id}'),
                    icon: const Icon(Icons.videocam_outlined),
                    tooltip: 'Record with this script',
                    onPressed: () => unawaited(_startRecord(script)),
                  ),
                  // Delete this script (confirmed — see
                  // _deleteScript).
                  IconButton(
                    key: ValueKey<String>('prompter-delete-${script.id}'),
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Delete this script',
                    onPressed: () => unawaited(_deleteScript(script)),
                  ),
                ],
              ),
              // The opening line, as a preview.
              Text(
                script.firstLine,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
              const SizedBox(height: 6),
              // The length line: words and reading time.
              Text(
                '${script.wordCount} words · '
                '${_readingTimeWords(readTime)} to read',
                style: const TextStyle(fontSize: 12.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The script editor stage: the name field, the words,
  // the live estimate, and the actions (delete when the
  // script exists, save, record).
  Widget _buildEditor(BuildContext context) {
    // The estimate at the standing speed setting.
    final readTime = PrompterScrollModel.estimatedReadTime(
      wordCount: _draftWordCount,
      speedFactor: _settings.speedFactor,
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The name field (optional — the first line
          // names the script when this stands empty).
          TextField(
            key: const ValueKey<String>('prompter-editor-name'),
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Script name',
              hintText: 'The first line works too',
              border: OutlineInputBorder(),
            ),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          // The words themselves: the field takes the
          // stage's remaining room.
          Expanded(
            child: TextField(
              key: const ValueKey<String>('prompter-editor-text'),
              controller: _textController,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: const InputDecoration(
                labelText: 'Your words',
                hintText: 'Write the words you will read…',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
          ),
          const SizedBox(height: 8),
          // The live estimate line.
          Text(
            '$_draftWordCount words · '
            '${_readingTimeWords(readTime)} to read',
            style: const TextStyle(fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          // The actions: delete (existing scripts only),
          // save, and the walk to the camera.
          Row(
            children: [
              if (_editing != null)
                TextButton.icon(
                  key: const ValueKey<String>('prompter-editor-delete'),
                  onPressed: () async {
                    // Delete from the editor: confirmed by
                    // the same dialog, and back to the
                    // shelf only when the delete landed
                    // (a cancelled dialog stays here).
                    final editing = _editing;
                    if (editing == null) return;
                    final deleted = await _deleteScript(editing);
                    if (!deleted || !mounted) return;
                    setState(() => _stage = _Stage.shelf);
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                ),
              const Spacer(),
              OutlinedButton(
                key: const ValueKey<String>('prompter-editor-save'),
                onPressed: () => unawaited(_onSaveTap()),
                child: const Text('Save'),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                key: const ValueKey<String>('prompter-editor-record'),
                onPressed: () => unawaited(_onEditorRecordTap()),
                icon: const Icon(Icons.videocam_outlined),
                label: const Text('Record'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // A reading time in words: under a minute it quotes
  // seconds, over it minutes (rounded to the nearest
  // half minute under five, whole minutes above — a
  // reader's estimate, not a stopwatch).
  String _readingTimeWords(Duration time) {
    if (time.inSeconds < 60) return 'about ${time.inSeconds} seconds';
    final minutes = time.inSeconds / 60.0;
    if (minutes < 5) {
      // Half-minute steps read honestly at this scale.
      final halves = (minutes * 2).round() / 2;
      return 'about ${halves == halves.roundToDouble() ? halves.toInt() : halves} minutes';
    }
    return 'about ${minutes.round()} minutes';
  }

  // A recording clock in words: m:ss.
  String _clockWords(Duration time) {
    final minutes = time.inMinutes;
    final seconds = time.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  // ---- the record view ---------------------------------

  // The record stage: the camera full-bleed in the dark,
  // the script band across it, and the controls standing
  // clear of the one button that matters.
  Widget _buildRecord(BuildContext context) {
    // The standing text metrics: the tick reads these
    // fields, the band below writes them (see the fields'
    // note) — the line height from the size, the ceiling
    // from the wrapped lines at the band's width.
    final fontSize = _settings.fontSize;
    _lineHeightPx = fontSize * _lineHeightFactor;
    final bandWidth = MediaQuery.sizeOf(context).width - 40;
    final lines = _wrappedLines(bandWidth);
    _maxOffsetPx = PrompterScrollModel.maxOffsetFor(
      lineCount: lines.length,
      lineHeightPx: _lineHeightPx,
    );
    return Scaffold(
      key: const ValueKey<String>('prompter-record-view'),
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // The camera preview, covering the whole view —
          // except when the camera could not be had (its
          // panel stands below instead).
          if (_phase != _RecordPhase.unavailable)
            Positioned.fill(child: _coverPreview()),
          // While the camera stands up, a spinner over
          // the dark.
          if (_phase == _RecordPhase.opening)
            const Center(child: CircularProgressIndicator()),
          // The unavailable panel: the seam's named
          // reason, and the way back.
          if (_phase == _RecordPhase.unavailable)
            _unavailablePanel(context),
          // The script band (never over the unavailable
          // panel — there is nothing to read without a
          // camera).
          if (_phase != _RecordPhase.unavailable &&
              _phase != _RecordPhase.opening)
            Positioned(
              left: 0,
              right: 0,
              top: 104,
              child: _buildBand(context, lines),
            ),
          // The countdown's number, centre-screen.
          if (_phase == _RecordPhase.countdown)
            Center(
              child: Text(
                '$_countdownNumber',
                key: const ValueKey<String>('prompter-countdown'),
                style: const TextStyle(
                  fontSize: 120,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  shadows: [
                    Shadow(color: Colors.black54, blurRadius: 24),
                  ],
                ),
              ),
            ),
          // The finishing veil: a spinner while the probe
          // runs, the reason and a way back if it failed.
          if (_phase == _RecordPhase.finishing) _finishingVeil(context),
          // The top bar stands over everything but the
          // countdown number: back, the script's name, and
          // the recording light.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: _recordTopBar(context),
          ),
          // The bottom controls: the steppers, then the
          // record button — never over the unavailable
          // panel (its own button stands there).
          if (_phase != _RecordPhase.unavailable)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _recordControls(context),
            ),
        ],
      ),
    );
  }

  // The countdown's standing number: what's left of the
  // three seconds, rounded up (3 at the start, 1 at the
  // last moment).
  int get _countdownNumber {
    final leftMs =
        (_countdownLength - _countdownElapsed).inMilliseconds;
    if (leftMs <= 0) return 1;
    return (leftMs / 1000).ceil();
  }

  // The camera preview stretched to cover the view: the
  // seam's preview at its own aspect, scaled by cover —
  // the frame fills the screen and its edges crop, the
  // way every phone camera shows itself.
  Widget _coverPreview() {
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            // A stand-in size at the camera's own aspect:
            // the cover fit scales it to the screen.
            width: _camera.aspectRatio * 100,
            height: 100,
            child: _camera.buildPreview(),
          ),
        ),
      ),
    );
  }

  // The panel that stands when the camera could not be
  // had: the named reason, word for word from the seam,
  // and the way back to the shelf.
  Widget _unavailablePanel(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.videocam_off_outlined,
              size: 56,
              color: Colors.white70,
            ),
            const SizedBox(height: 16),
            Text(
              _cameraReason ?? 'The camera could not be opened.',
              key: const ValueKey<String>('prompter-unavailable'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 20),
            FilledButton(
              key: const ValueKey<String>('prompter-unavailable-back'),
              onPressed: () => unawaited(_leaveRecord()),
              child: const Text('Back to scripts'),
            ),
          ],
        ),
      ),
    );
  }

  // The veil that stands while a stopped recording is
  // probed: a spinner and a line while it runs; the
  // reason and the way back when the probe failed (the
  // file is kept — see _stopAndFinish).
  Widget _finishingVeil(BuildContext context) {
    return Container(
      color: Colors.black54,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: _finishReason == null
              ? const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text(
                      'Saving your recording…',
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _finishReason!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const ValueKey<String>('prompter-finish-back'),
                      onPressed: () => unawaited(_leaveRecord()),
                      child: const Text('Back to scripts'),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  // The record view's top bar: the way back (never while
  // the camera rolls — the stop button is the way out
  // then, and it keeps the recording), the script's
  // name, and the recording light with its clock.
  Widget _recordTopBar(BuildContext context) {
    // Back stands except while recording or finishing
    // without a reason (a probe in flight).
    final backStands = _phase != _RecordPhase.recording &&
        !(_phase == _RecordPhase.finishing && _finishReason == null);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
        child: Row(
          children: [
            // The way back to the shelf.
            SizedBox(
              width: 48,
              child: backStands
                  ? IconButton(
                      key: const ValueKey<String>('prompter-record-back'),
                      icon: const Icon(
                        Icons.arrow_back,
                        color: Colors.white,
                        shadows: [
                          Shadow(color: Colors.black54, blurRadius: 8),
                        ],
                      ),
                      onPressed: () => unawaited(_leaveRecord()),
                    )
                  : null,
            ),
            // The script being read.
            Expanded(
              child: Text(
                _recordScript?.name ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                ),
              ),
            ),
            // The recording light and clock, while the
            // camera rolls.
            SizedBox(
              width: 76,
              child: _phase == _RecordPhase.recording
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        const Icon(
                          Icons.circle,
                          size: 11,
                          color: Colors.red,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _clockWords(_recordedElapsed),
                          key: const ValueKey<String>('prompter-elapsed'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  // The script band: the wrapped lines travelling upward
  // behind a reading line. The current line stands full
  // white and bold against a soft highlight; its
  // neighbours fade with distance. A tap on the band
  // pauses or resumes the scroll (see _onBandTap).
  Widget _buildBand(BuildContext context, List<String> lines) {
    // The line at the reading line right now.
    final current = _scroll.currentLineIndex(_lineHeightPx);
    // The band stands four lines tall: one above the
    // reading line (the words just read), the reading
    // line, and two below (the words coming).
    final bandHeight = _lineHeightPx * 4;
    return GestureDetector(
      key: const ValueKey<String>('prompter-band'),
      behavior: HitTestBehavior.opaque,
      onTap: _onBandTap,
      child: Container(
        height: bandHeight,
        color: Colors.black.withValues(alpha: 0.55),
        child: ClipRect(
          child: Stack(
            children: [
              // The reading line's highlight, standing at
              // the band's second row.
              Positioned(
                left: 10,
                right: 10,
                top: _lineHeightPx,
                height: _lineHeightPx,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              // The reading line's accent edge.
              Positioned(
                left: 0,
                top: _lineHeightPx,
                width: 3,
                height: _lineHeightPx,
                child: const ColoredBox(color: Color(0xFFFFC107)),
              ),
              // The travelling column of lines: its top
              // stands one line above the band's top, less
              // the distance scrolled — so the current
              // line rides the highlight.
              Positioned(
                left: 20,
                right: 20,
                top: _lineHeightPx - _scroll.offsetPx,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < lines.length; i++)
                      SizedBox(
                        height: _lineHeightPx,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            lines[i],
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.clip,
                            style: _prompterTextStyle(_settings.fontSize)
                                .copyWith(
                              // The current line full white;
                              // its neighbours fade with
                              // their distance from it.
                              color: Colors.white.withValues(
                                alpha: i == current
                                    ? 1.0
                                    : (i - current).abs() == 1
                                        ? 0.65
                                        : 0.38,
                              ),
                              fontWeight: i == current
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              // The paused chip, at the band's foot, while
              // the scroll holds mid-recording.
              if (_phase == _RecordPhase.recording &&
                  !_scroll.playing &&
                  !_scroll.atEnd)
                Positioned(
                  right: 10,
                  bottom: 6,
                  child: Container(
                    key: const ValueKey<String>('prompter-paused-chip'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Scroll paused — tap the words to continue',
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
              // The end chip, when the last line stands at
              // the reading line.
              if (_phase == _RecordPhase.recording && _scroll.atEnd)
                Positioned(
                  right: 10,
                  bottom: 6,
                  child: Container(
                    key: const ValueKey<String>('prompter-end-chip'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'End of script',
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // The record view's bottom controls: the speed and
  // size steppers with the camera flip, then the one big
  // record button with its standing label. Everything
  // stands clear of the band, and nothing here starts or
  // stops the recording except the record button itself.
  Widget _recordControls(BuildContext context) {
    // The steppers and flip work while standing by (and
    // the steppers while recording — a reader may need
    // the pace changed mid-read; the flip may not).
    final standing = _phase == _RecordPhase.ready ||
        _phase == _RecordPhase.countdown ||
        _phase == _RecordPhase.recording;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The stepper row: speed, size, flip. The
            // steppers are compact and their values stand
            // over tiny captions, so the whole row fits a
            // phone's width with room to spare (a wider
            // first cut of this row overflowed it — the
            // wave-72 capture caught that).
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Speed: slower, the standing factor over
                // its caption, faster.
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const ValueKey<String>('prompter-speed-minus'),
                      onPressed: standing ? () => _stepSpeed(-1) : null,
                      icon: const Icon(Icons.remove_circle_outline),
                      color: Colors.white,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_settings.speedFactor}×',
                          key: const ValueKey<String>('prompter-speed-label'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Text(
                          'SPEED',
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      key: const ValueKey<String>('prompter-speed-plus'),
                      onPressed: standing ? () => _stepSpeed(1) : null,
                      icon: const Icon(Icons.add_circle_outline),
                      color: Colors.white,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                    ),
                  ],
                ),
                // Text size: smaller, the standing size
                // over its caption, bigger.
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const ValueKey<String>('prompter-size-minus'),
                      onPressed: standing ? () => _stepFontSize(-1) : null,
                      icon: const Icon(Icons.text_decrease),
                      color: Colors.white,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_settings.fontSize.toInt()}',
                          key: const ValueKey<String>('prompter-size-label'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Text(
                          'SIZE',
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      key: const ValueKey<String>('prompter-size-plus'),
                      onPressed: standing ? () => _stepFontSize(1) : null,
                      icon: const Icon(Icons.text_increase),
                      color: Colors.white,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                    ),
                  ],
                ),
                // The camera flip, when a second camera
                // stands the other way.
                if (_camera.canFlip)
                  IconButton(
                    key: const ValueKey<String>('prompter-flip'),
                    onPressed:
                        _phase == _RecordPhase.ready ? _onFlip : null,
                    icon: const Icon(Icons.flip_camera_ios_outlined),
                    color: Colors.white,
                  )
                else
                  const SizedBox(width: 48),
              ],
            ),
            const SizedBox(height: 6),
            // The record button itself: a red disc
            // standing by, the countdown's cancel during
            // the count, a stop square while rolling, a
            // spinner while the file is probed.
            GestureDetector(
              key: const ValueKey<String>('prompter-record-button'),
              onTap: _onRecordButton,
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 4),
                  color: _phase == _RecordPhase.recording
                      ? Colors.white24
                      : Colors.red,
                ),
                child: Center(
                  child: _phase == _RecordPhase.finishing
                      ? const CircularProgressIndicator(
                          color: Colors.white,
                        )
                      : _phase == _RecordPhase.recording
                          ? Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: Colors.red,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            )
                          : _phase == _RecordPhase.countdown
                              ? const Icon(
                                  Icons.close,
                                  color: Colors.white,
                                  size: 34,
                                )
                              : const Icon(
                                  Icons.fiber_manual_record,
                                  color: Colors.white,
                                  size: 40,
                                ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // The button's standing label, by phase.
            Text(
              switch (_phase) {
                _RecordPhase.opening => 'Opening the camera…',
                _RecordPhase.ready => 'Record',
                _RecordPhase.countdown => 'Starting… tap to cancel',
                _RecordPhase.recording =>
                  'Recording — tap the square to stop',
                _RecordPhase.finishing => 'Saving…',
                _RecordPhase.unavailable => '',
              },
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
