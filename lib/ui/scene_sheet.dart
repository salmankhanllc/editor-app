// scene_sheet.dart — the 3D Photo Scene setup sheet
// (wave 79): the photo on a stage with the camera's
// current view drawn over it, the four styles, the
// Camera section (one-tap presets with a Strength, or
// the user's own recorded keyframe views), the Depth
// and Focus the person layers make possible, the Light
// section, the colour look, the feature's limits in
// plain words, and — while the bake runs — its real
// progress with a working Cancel.
//
// The sheet is a guest in two homes (the Photo to
// Video door and the video editor's Trim panel):
// everything it needs is handed in — the stage picture,
// the words that differ between a picked photo and a
// clip's frame (the callers compose them), the scene's
// length and the photo's size (the limits line is built
// from them, with the probe's answer, by
// models/scene_settings.dart), the person probe, and
// the onApply hand-off that runs the bake through the
// caller's own service seam.
//
// The honesty lines live here, where the user reads
// them: the probe runs when the sheet opens (one
// reading, on the phone, nothing uploaded), and Depth
// and Focus stand ONLY when it finds a person — with
// the reason standing in their place when it does not.
// The camera's legal box is never hidden either: the
// stage draws the view the camera will actually take,
// every key is clamped into the photo as it is edited,
// and the limits line prints the zoom's span and the
// size advice before the bake starts.

import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Easing;

import '../engine/scene_service.dart';
import '../models/motion_track.dart';
import '../models/scene_settings.dart';

/// The 3D Photo Scene setup sheet. See the header for
/// what is handed in.
class SceneSheet extends StatefulWidget {
  const SceneSheet({
    super.key,
    required this.frameFile,
    required this.aspect,
    required this.introText,
    required this.duration,
    required this.photoWidth,
    required this.photoHeight,
    required this.blockedReason,
    required this.probePerson,
    required this.onDiscardProbe,
    required this.onApply,
    required this.onCancelRun,
  });

  /// The stage picture (the picked photo, or the clip's
  /// frame); null = a plain placeholder at the shape.
  final File? frameFile;

  /// The frame's shape (width / height) for the stage.
  final double aspect;

  /// What happens, in the caller's words for its subject
  /// (a photo: a new project is made; a clip: a new clip
  /// is added after it).
  final String introText;

  /// The scene's length (the door's chosen length, or
  /// the clip's used window).
  final Duration duration;

  /// The photo's true size (the limits line's advice is
  /// read against it; 0 when unknown).
  final int photoWidth;
  final int photoHeight;

  /// Why the bake cannot start for this subject right
  /// now (a window past the spoken limit), or null when
  /// it can. Shown in place of an enabled Make button —
  /// the bake refuses in the same words if ever asked.
  final String? blockedReason;

  /// Runs the one person reading on the caller's photo
  /// or frame and answers the probe (found + mask, or
  /// not found with the reason in its note). Called once
  /// when the sheet opens.
  final Future<ScenePersonProbe> Function() probePerson;

  /// Throws a probe's mask away (the sheet closed
  /// without a bake consuming it).
  final void Function(String? maskPath) onDiscardProbe;

  /// Runs the bake with the chosen settings and the
  /// probe's mask (null when no person stands — the
  /// bake CONSUMES a handed mask either way the bake
  /// ends). Answers null when the bake landed, or the
  /// failure's plain words.
  final Future<String?> Function(
    SceneSettings settings,
    String? maskPath,
    SceneProgress onProgress,
    SceneCancelToken token,
  ) onApply;

  /// Stops a running ffmpeg stage NOW (the token alone
  /// only stops the bake between stages): the caller's
  /// service cancel, wired to its Cancel button here.
  final void Function() onCancelRun;

  @override
  State<SceneSheet> createState() => _SceneSheetState();
}

// The sheet's state: the choice as it stands, the
// probe's answer, the recorded keys being edited, and
// the bake's progress while it runs.
class _SceneSheetState extends State<SceneSheet> {
  // The scene choice: starts as a gentle Slow Push with
  // depth ready — the settings' own defaults.
  SceneSettings _settings = const SceneSettings();

  // The style whose bundle stands in the controls, or
  // null once any control is touched by hand (a style
  // is a bundle of real values; editing one unmakes it
  // — see sceneStyleSettings).
  SceneStyle? _style;

  // True while the user's own keyframes drive the
  // camera (the Camera section's "My keyframes" mode).
  bool _recordMode = false;

  // The recorded keys being edited (the record mode's
  // working copy): 2–3 views over the scene's length,
  // seeded as a centred push the moment the mode opens.
  List<MotionKey> _keys = const [];

  // The recorded key the editor stands on.
  int _selectedKey = 0;

  // True while the stage shows the track's END view
  // (preset mode's Start/End stage toggle).
  bool _stageShowsEnd = false;

  // The probe: running, then its answer (null until it
  // lands — Depth and Focus wait for it, never guess).
  bool _probing = true;
  ScenePersonProbe? _probe;

  // Whether the probe's mask has been handed to a bake
  // (which consumes it — the sheet then owes no discard
  // on the way out).
  bool _maskHandedOver = false;

  // True while a bake runs: the choices rest, the
  // progress stands, and Cancel is the bake's brake.
  bool _busy = false;

  // The running bake's progress: its fraction and stage.
  double _progress = 0;
  String _stageName = '';

  // The running bake's cancel token (created per bake).
  SceneCancelToken? _token;

  // The last bake's refusal/failure words, '' while none.
  String _error = '';

  // The scene's length in seconds (the key times' span).
  double get _durationSeconds => widget.duration.inMilliseconds / 1000;

  // Whether a person stands for Depth and Focus to work
  // on (the probe's landed answer; false while it runs).
  bool get _hasPerson => _probe?.found ?? false;

  @override
  void initState() {
    super.initState();
    // The one reading, started as the sheet opens.
    _runProbe();
  }

  @override
  void dispose() {
    // A mask no bake consumed is the sheet's to throw
    // away (the probe's folder is scratch once nobody
    // will film with it).
    if (!_maskHandedOver) {
      widget.onDiscardProbe(_probe?.maskPath);
    }
    super.dispose();
  }

  // The probe: one reading through the caller's seam.
  // A throw from the seam itself (the files folder
  // missing) lands as a not-found probe carrying its
  // words — the sheet must still open and say them.
  Future<void> _runProbe() async {
    ScenePersonProbe probe;
    try {
      probe = await widget.probePerson();
    } catch (e) {
      probe = ScenePersonProbe(
        found: false,
        personFraction: 0,
        maskPath: null,
        note: '$e',
      );
    }
    // The sheet may be gone by now.
    if (!mounted) {
      // Nobody will bake with this mask: discard it here
      // (dispose already ran, or is about to, without
      // knowing the probe's answer).
      widget.onDiscardProbe(probe.maskPath);
      return;
    }
    setState(() {
      _probe = probe;
      _probing = false;
    });
  }

  // A hand edit: the values change and any standing
  // style unmakes (see _style's note).
  void _edit(SceneSettings next) {
    setState(() {
      _settings = next;
      _style = null;
    });
  }

  // A style tap: the bundle's values land in the
  // controls whole, and the camera returns to its
  // preset (a style speaks in presets).
  void _applyStyle(SceneStyle style) {
    setState(() {
      _settings = sceneStyleSettings(style);
      _style = style;
      _recordMode = false;
    });
  }

  // Opens the record mode: the keys seed as a centred
  // push (whole photo → a gentle push in) the first
  // time, so the user edits a real move, never a void.
  void _openRecordMode() {
    setState(() {
      _recordMode = true;
      _style = null;
      if (_keys.isEmpty) {
        _keys = [
          MotionKey(
            t: 0,
            x: 0.5,
            y: 0.5,
            scale: 1,
            easing: Easing.easeInOut,
          ),
          MotionKey(
            t: _durationSeconds,
            x: 0.5,
            y: 0.5,
            scale: 1.3,
            easing: Easing.easeInOut,
          ),
        ];
        _selectedKey = 0;
      }
    });
  }

  // The camera track as it now stands, for the stage:
  // the recorded keys in record mode, else the chosen
  // preset's written track.
  MotionTrack get _stageTrack => _recordMode
      ? MotionTrack(custom: true, keys: _keys)
      : sceneCameraTrack(_settings, _durationSeconds);

  // The key the stage draws: the selected recorded key,
  // or the preset track's first/last key by the toggle.
  MotionKey get _stageKey {
    // The track as it stands, keys in time order.
    final track = _stageTrack;
    if (track.keys.isEmpty) {
      // A defensive still view (no track, no move).
      return const MotionKey(t: 0, x: 0.5, y: 0.5, scale: 1);
    }
    final ordered = [...track.keys]..sort((a, b) => a.t.compareTo(b.t));
    if (_recordMode) {
      // The selected key, pinned into the list.
      final index = _selectedKey.clamp(0, ordered.length - 1).toInt();
      return ordered[index];
    }
    return _stageShowsEnd ? ordered.last : ordered.first;
  }

  // The stage label for a view: its moment, its place,
  // its zoom — the words the key rows also speak.
  String _viewWords(MotionKey key) {
    // The zoom, to one decimal (1 → "1.0×").
    final zoom = key.scale.toStringAsFixed(1);
    return 'View at ${key.t.toStringAsFixed(1)}s \u2014 '
        '${movePlaceName(key.x, key.y).toLowerCase()}, $zoom\u00d7 zoom';
  }

  // Whether Make may be pressed: not while busy, not
  // while the caller blocks the start, and not before
  // the probe has landed (the bake needs its answer).
  bool get _canMake => !_busy && !_probing && widget.blockedReason == null;

  // The bake's Cancel: pull the token and stop a
  // running ffmpeg stage at once.
  void _cancelBake() {
    _token?.cancel();
    widget.onCancelRun();
  }

  // Make: hand the choice (and the probe's mask) to the
  // caller's flow; close when the bake landed (or was
  // cancelled — the panel outside carries that line),
  // stand the reason when it did not.
  Future<void> _apply() async {
    // The settings as they will be baked: in record
    // mode the edited keys ride in as the camera track
    // (sorted and clamped — the model's own guard); in
    // preset mode any old track is cleared.
    var settings = _settings;
    if (_recordMode) {
      final ordered = [..._keys]..sort((a, b) => a.t.compareTo(b.t));
      settings = settings.copyWith(
        cameraTrack: clampSceneCameraTrack(
          MotionTrack(custom: true, keys: ordered),
        ),
      );
    } else {
      settings = settings.copyWith(clearCameraTrack: true);
    }
    // The mask this bake will consume (null when no
    // person stands): from here it is the bake's, and
    // the sheet owes no discard for it.
    final maskPath = _probe?.maskPath;
    _maskHandedOver = maskPath != null;
    // This bake's token, held for the Cancel button.
    final token = SceneCancelToken();
    setState(() {
      _busy = true;
      _error = '';
      _progress = 0;
      _stageName = 'Starting';
      _token = token;
    });
    // The bake (the caller's flow runs its service).
    final error = await widget.onApply(
      settings,
      maskPath,
      (fraction, stage) {
        // Progress lands only while the sheet stands.
        if (!mounted) return;
        setState(() {
          _progress = fraction;
          _stageName = stage;
        });
      },
      token,
    );
    // The sheet may be gone by now.
    if (!mounted) return;
    // Landed, or cancelled by the user's own hand: the
    // sheet's work is done either way.
    if (error == null || token.isCancelled) {
      Navigator.of(context).pop();
      return;
    }
    // Refused or failed: stay open, reason standing.
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The ambient scheme: the error tone for the reason
    // lines, the accent for the chosen chips and the
    // stage's view box.
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      // A key so tests can find the very sheet.
      child: Padding(
        key: const ValueKey<String>('scene-sheet'),
        padding: const EdgeInsets.all(16),
        // The content scrolls: the camera editor and the
        // standing reasons run taller than a short screen.
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The sheet's name.
              Text(
                '3D Photo Scene',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              // What happens, in the caller's words.
              Text(widget.introText),
              const SizedBox(height: 12),
              // The stage (its own builder: the photo, the
              // view box, the view's words).
              _stage(scheme),
              const SizedBox(height: 12),
              // The probe's standing line: looking, found,
              // or not found (with its reason).
              _probeLine(scheme),
              const SizedBox(height: 12),
              // The styles.
              _sectionTitle('Style'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final style in SceneStyle.values)
                    ChoiceChip(
                      key: ValueKey<String>('scene-style-${style.name}'),
                      label: Text(style.label),
                      selected: _style == style,
                      onSelected: _busy ? null : (_) => _applyStyle(style),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'A style sets the controls below \u2014 change '
                'any of them and the scene is your own.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              // The camera.
              _sectionTitle('Camera'),
              _cameraSection(scheme),
              const SizedBox(height: 12),
              // Depth and Focus (the person layers' section).
              _sectionTitle('Depth & Focus'),
              _depthSection(scheme),
              const SizedBox(height: 12),
              // The light.
              _sectionTitle('Light'),
              SegmentedButton<SceneLightKind>(
                segments: const [
                  ButtonSegment(
                    value: SceneLightKind.none,
                    label: Text('None'),
                  ),
                  ButtonSegment(
                    value: SceneLightKind.goldenSweep,
                    label: Text('Golden Sweep'),
                  ),
                  ButtonSegment(
                    value: SceneLightKind.warmGlow,
                    label: Text('Warm Glow'),
                  ),
                ],
                selected: {_settings.light},
                onSelectionChanged: _busy
                    ? null
                    : (s) => _edit(_settings.copyWith(light: s.first)),
              ),
              const SizedBox(height: 4),
              const Text(
                'Golden Sweep crosses the scene once, over '
                'its whole length. Warm Glow rests over the '
                'middle, steady.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              // The colour look.
              _sectionTitle('Colour look'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final grade in SceneGrade.values)
                    ChoiceChip(
                      key: ValueKey<String>('scene-grade-${grade.name}'),
                      label: Text(grade.label),
                      selected: _settings.grade == grade,
                      onSelected: _busy
                          ? null
                          : (_) => _edit(_settings.copyWith(grade: grade)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // The limits, printed before the bake: the
              // model's own words for this photo and the
              // probe's answer.
              Text(
                sceneLimitsText(
                  duration: widget.duration,
                  photoWidth: widget.photoWidth,
                  photoHeight: widget.photoHeight,
                  hasPerson: _probing ? null : _hasPerson,
                ),
                style: const TextStyle(fontSize: 12),
              ),
              // The caller's block on starting, in the
              // error tone.
              if (widget.blockedReason != null) ...[
                const SizedBox(height: 8),
                Text(
                  widget.blockedReason!,
                  style: TextStyle(color: scheme.error),
                ),
              ],
              // While the bake runs: its true progress and
              // the Cancel that stops it.
              if (_busy) ...[
                const SizedBox(height: 12),
                Text('$_stageName\u2026'),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: _progress),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text('${(_progress * 100).round()}%'),
                    const Spacer(),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('scene-cancel'),
                      onPressed: _cancelBake,
                      icon: const Icon(Icons.close),
                      label: const Text('Cancel'),
                    ),
                  ],
                ),
              ],
              // The last failure's words, standing to be read.
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_error, style: TextStyle(color: scheme.error)),
              ],
              const SizedBox(height: 12),
              // The sheet's own buttons: rest (close) and Make.
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const ValueKey<String>('scene-make'),
                    onPressed: _canMake ? _apply : null,
                    icon: const Icon(Icons.movie_creation_outlined),
                    label: const Text('Make scene'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // A section's heading (the sheets' shared shape).
  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }

  // The stage: the photo at its own shape (capped in
  // height), the current view's box drawn over it, the
  // view's words under it, and — in preset mode — the
  // Start/End toggle that chooses which of the track's
  // ends the box shows.
  Widget _stage(ColorScheme scheme) {
    // The view the box draws.
    final key = _stageKey;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180),
            child: AspectRatio(
              aspectRatio: widget.aspect,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // The stage's true size, for the box's
                  // fractions (the view's window is 1/zoom
                  // of the frame, centred on its centre).
                  final w = constraints.maxWidth;
                  final h = constraints.maxHeight;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // The photo itself (or the placeholder).
                      Container(
                        color: Colors.black26,
                        child: widget.frameFile != null
                            ? Image.file(widget.frameFile!, fit: BoxFit.cover)
                            : const Icon(Icons.image_outlined, size: 48),
                      ),
                      // The view box: the part of the photo
                      // the camera frame holds at this view.
                      Positioned(
                        left: (key.x - 0.5 / key.scale) * w,
                        top: (key.y - 0.5 / key.scale) * h,
                        width: w / key.scale,
                        height: h / key.scale,
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: scheme.primary,
                              width: 2,
                            ),
                            color: scheme.primary.withValues(alpha: 0.08),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        // The view's words, and the preset mode's toggle.
        Row(
          children: [
            Expanded(child: Text(_viewWords(key))),
            if (!_recordMode)
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Start')),
                  ButtonSegment(value: true, label: Text('End')),
                ],
                selected: {_stageShowsEnd},
                onSelectionChanged: _busy
                    ? null
                    : (s) => setState(() => _stageShowsEnd = s.first),
              ),
          ],
        ),
      ],
    );
  }

  // The probe's standing line: while it runs, what it
  // is doing; when it lands, what it found — or why the
  // scene will move as one picture.
  Widget _probeLine(ColorScheme scheme) {
    if (_probing) {
      return const Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text('Looking for a person in this photo\u2026'),
          ),
        ],
      );
    }
    if (_hasPerson) {
      return const Text(
        'A person was found \u2014 Depth and Focus can work '
        'on them. The reading happened on this phone; '
        'nothing was uploaded.',
        style: TextStyle(fontSize: 12),
      );
    }
    // Not found: the reader's own note when it could not
    // answer, else the plain no-person words.
    return Text(
      _probe?.note ??
          'No person was found in this photo, so the scene '
              'moves as one picture.',
      style: TextStyle(fontSize: 12, color: scheme.error),
    );
  }

  // The Camera section: the source toggle (a preset, or
  // the user's own keyframes), then the chosen source's
  // own controls.
  Widget _cameraSection(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Ready moves')),
            ButtonSegment(value: true, label: Text('My keyframes')),
          ],
          selected: {_recordMode},
          onSelectionChanged: _busy
              ? null
              : (s) {
                  if (s.first) {
                    _openRecordMode();
                  } else {
                    setState(() => _recordMode = false);
                  }
                },
        ),
        const SizedBox(height: 8),
        if (!_recordMode) ...[
          // The five presets.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in SceneCameraPreset.values)
                ChoiceChip(
                  key: ValueKey<String>('scene-preset-${preset.name}'),
                  label: Text(preset.label),
                  selected: _settings.cameraPreset == preset,
                  onSelected: _busy
                      ? null
                      : (_) =>
                          _edit(_settings.copyWith(cameraPreset: preset)),
                ),
            ],
          ),
          // The strength: how far the preset travels.
          Row(
            children: [
              const Text('Strength'),
              Expanded(
                child: Slider(
                  key: const ValueKey<String>('scene-strength'),
                  value: _settings.strength,
                  onChanged: _busy
                      ? null
                      : (v) => _edit(_settings.copyWith(strength: v)),
                ),
              ),
              Text('${(_settings.strength * 100).round()}%'),
            ],
          ),
        ] else
          _keyEditor(scheme),
      ],
    );
  }

  // The record mode's key editor: the key chips, the
  // selected key's time / place / zoom / easing, and the
  // add/remove row. Every edit clamps the key into the
  // photo at once (clampSceneCameraKey), so the stage
  // box never promises a view the render cannot take.
  Widget _keyEditor(ColorScheme scheme) {
    // The selected key, pinned into the list.
    final index = _selectedKey.clamp(0, _keys.length - 1).toInt();
    final key = _keys.isEmpty ? null : _keys[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The keys, as chips with their moments.
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < _keys.length; i++)
              ChoiceChip(
                key: ValueKey<String>('scene-key-$i'),
                label: Text(
                  'View ${i + 1} \u00b7 ${_keys[i].t.toStringAsFixed(1)}s',
                ),
                selected: i == index,
                onSelected: _busy ? null : (_) => setState(() => _selectedKey = i),
              ),
            // Add a view (up to three): it lands halfway
            // between the selected key and the next, or
            // at the end when the last key stands.
            if (_keys.length < 3)
              ActionChip(
                key: const ValueKey<String>('scene-key-add'),
                label: const Text('Add view'),
                onPressed: _busy ? null : _addKey,
              ),
            // Remove the selected view (two must stand).
            if (_keys.length > 2)
              ActionChip(
                key: const ValueKey<String>('scene-key-remove'),
                label: const Text('Remove view'),
                onPressed: _busy ? null : () => _removeKey(index),
              ),
          ],
        ),
        if (key != null) ...[
          const SizedBox(height: 8),
          // The key's moment along the scene.
          Row(
            children: [
              const Text('Time'),
              Expanded(
                child: Slider(
                  key: const ValueKey<String>('scene-key-time'),
                  value: key.t.clamp(0, _durationSeconds).toDouble(),
                  min: 0,
                  max: _durationSeconds <= 0 ? 1 : _durationSeconds,
                  onChanged: _busy
                      ? null
                      : (v) => _editKey(index, key.copyWithTime(v)),
                ),
              ),
              Text('${key.t.toStringAsFixed(1)}s'),
            ],
          ),
          // The key's place: the nine-point grid the
          // app's key editors speak (models/motion_track).
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final place in MovePlace.values)
                ChoiceChip(
                  key: ValueKey<String>('scene-place-${place.name}'),
                  label: Text(place.label),
                  selected: movePlaceAt(key.x, key.y) == place,
                  onSelected: _busy
                      ? null
                      : (_) => _editKey(
                            index,
                            key.copyWithCentre(place.x, place.y),
                          ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          // The key's zoom.
          Row(
            children: [
              const Text('Zoom'),
              Expanded(
                child: Slider(
                  key: const ValueKey<String>('scene-key-zoom'),
                  value: key.scale,
                  min: 1,
                  max: sceneMaxZoom,
                  onChanged: _busy
                      ? null
                      : (v) => _editKey(index, key.copyWithZoom(v)),
                ),
              ),
              Text('${key.scale.toStringAsFixed(1)}\u00d7'),
            ],
          ),
          // The easing of the segment FROM this key (the
          // last key has none — it has no next). Only the
          // four smooth easings are offered: an
          // overshooting one could swing the frame past
          // the photo's edge mid-segment.
          if (index < _keys.length - 1) ...[
            const Text(
              'Glide to the next view',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final easing in const [
                  Easing.linear,
                  Easing.easeIn,
                  Easing.easeOut,
                  Easing.easeInOut,
                ])
                  ChoiceChip(
                    key: ValueKey<String>('scene-easing-${easing.name}'),
                    label: Text(easing.label),
                    selected: key.easing == easing,
                    onSelected: _busy
                        ? null
                        : (_) => _editKey(
                              index,
                              key.copyWithEasing(easing),
                            ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          const Text(
            'Camera views use the smooth glides only, so '
            'the frame never swings past the photo\u2019s edge.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ],
    );
  }

  // Adds a recorded view: halfway between the selected
  // key and the next in time (or a second past the last,
  // pinned into the scene), wearing the selected key's
  // framing — a real view to edit, never a void.
  void _addKey() {
    // The keys in time order (the editor works on the
    // ordered list from here).
    final ordered = [..._keys]..sort((a, b) => a.t.compareTo(b.t));
    // The selected key in that order.
    final index = _selectedKey.clamp(0, ordered.length - 1).toInt();
    final base = ordered[index];
    // The new key's moment: the midpoint to the next
    // key, or just after the last (pinned to the end).
    final double t;
    if (index < ordered.length - 1) {
      t = (base.t + ordered[index + 1].t) / 2;
    } else {
      t = (base.t + 1).clamp(0, _durationSeconds).toDouble();
    }
    final added = clampSceneCameraKey(MotionKey(
      t: t,
      x: base.x,
      y: base.y,
      scale: base.scale,
      easing: base.easing,
    ));
    setState(() {
      _keys = [...ordered, added]..sort((a, b) => a.t.compareTo(b.t));
      _selectedKey = _keys.indexOf(added);
      _style = null;
    });
  }

  // Removes the recorded view at [index] (the editor
  // only offers it while more than two stand).
  void _removeKey(int index) {
    setState(() {
      _keys = [..._keys]..removeAt(index);
      _selectedKey = 0;
      _style = null;
    });
  }

  // One recorded key edited: the replacement is clamped
  // into the photo at once (see the editor's note) and
  // the list re-sorts around it, the selection following
  // the key to its new place.
  void _editKey(int index, MotionKey next) {
    // The clamped replacement.
    final clamped = clampSceneCameraKey(next);
    setState(() {
      final keys = [..._keys];
      keys[index] = clamped;
      keys.sort((a, b) => a.t.compareTo(b.t));
      _keys = keys;
      _selectedKey = keys.indexOf(clamped);
      _style = null;
    });
  }

  // The Depth & Focus section: the depth slider and the
  // focus switch, standing only when the probe found a
  // person — with the reason in their place when it did
  // not (and a waiting line while it runs).
  Widget _depthSection(ColorScheme scheme) {
    if (_probing) {
      return const Text(
        'Looking for a person first \u2014 Depth and Focus '
        'need one to work on.',
        style: TextStyle(fontSize: 12),
      );
    }
    if (!_hasPerson) {
      return Text(
        'Depth and Focus are off for this photo: they '
        'work on the person\u2019s layer, and no person was '
        'found in it.',
        style: TextStyle(fontSize: 12, color: scheme.error),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The depth: how far the scene lags the person.
        Row(
          children: [
            const Text('Depth'),
            Expanded(
              child: Slider(
                key: const ValueKey<String>('scene-depth'),
                value: _settings.depth,
                onChanged: _busy
                    ? null
                    : (v) => _edit(_settings.copyWith(depth: v)),
              ),
            ),
            Text('${(_settings.depth * 100).round()}%'),
          ],
        ),
        const Text(
          'The scene travels slower than the person, so '
          'the push-in feels deep. A little softening '
          'comes with it, so the person\u2019s edges sit '
          'cleanly.',
          style: TextStyle(fontSize: 12),
        ),
        // The focus: the person sharp, the scene blurred.
        SwitchListTile(
          key: const ValueKey<String>('scene-focus'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Focus on the person'),
          subtitle: const Text(
            'The person stays sharp and the scene behind '
            'them blurs. It is a still softness, not a '
            'moving focus pull.',
            style: TextStyle(fontSize: 12),
          ),
          value: _settings.focusPerson,
          onChanged: _busy
              ? null
              : (v) => _edit(_settings.copyWith(focusPerson: v)),
        ),
      ],
    );
  }
}

// Small copy helpers for the sheet's key editor: a
// MotionKey with one field replaced (the model carries
// no copyWith of its own — its keys are written whole
// by the move builders, and the sheet follows suit).
extension on MotionKey {
  // This key at a new moment.
  MotionKey copyWithTime(double t) =>
      MotionKey(t: t, x: x, y: y, scale: scale, easing: easing);

  // This key at a new centre.
  MotionKey copyWithCentre(double nx, double ny) =>
      MotionKey(t: t, x: nx, y: ny, scale: scale, easing: easing);

  // This key at a new zoom.
  MotionKey copyWithZoom(double zoom) =>
      MotionKey(t: t, x: x, y: y, scale: zoom, easing: easing);

  // This key with a new segment easing.
  MotionKey copyWithEasing(Easing e) =>
      MotionKey(t: t, x: x, y: y, scale: scale, easing: e);
}
