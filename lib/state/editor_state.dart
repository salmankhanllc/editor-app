// editor_state.dart — holds the project being edited and performs every
// editing operation (add, trim, split, delete, reorder, speed, filter,
// effects, transition, title, sticker, background music, undo).
//
// Design notes for whoever maintains this next:
//   * The UI never edits the Project directly. It calls these methods,
//     each method pushes the OLD project onto the undo stack first, then
//     swaps in a new Project and notifies listeners. That one habit is
//     what makes Undo trivial and keeps every screen consistent.
//   * Clips and Projects are immutable values (see models/), so a history
//     snapshot is just keeping a reference — no copying needed.

import 'package:flutter/foundation.dart';

import '../models/clip.dart';
import '../models/clip_effect.dart';
import '../models/project.dart';
import '../models/sticker_settings.dart';
import '../models/title_settings.dart';
import '../models/transition.dart';
import '../models/video_filter.dart';

class EditorState extends ChangeNotifier {
  // Creates the state with an empty project. The project's starting
  // size/quality are the given choices: the app passes the user's
  // saved defaults at start-up (see settings/editor_defaults.dart),
  // and the parameter defaults are the Project constructor's own —
  // so a bare EditorState() behaves exactly as it always has. The
  // starting project is NOT an undo step: there is nothing before it.
  //
  // When [initialProject] is given (the auto-save resume at start-up
  // — see storage/project_store.dart) the state starts from THAT
  // project instead, and the size/quality parameters do not apply:
  // a saved project wins over the defaults. [onProjectChanged] is
  // the auto-save hook: it is called with the new project after
  // every committed edit and every undo.
  EditorState({
    CanvasPreset initialCanvas = CanvasPreset.portrait916,
    ExportQuality initialQuality = ExportQuality.p1080,
    Project? initialProject,
    this.onProjectChanged,
  }) : _project = initialProject ??
            Project(
              clips: const [],
              canvas: initialCanvas,
              quality: initialQuality,
            ) {
    // A resumed project already carries clip ids (clip-1, clip-2,
    // ...). Continue numbering past the highest one, so a clip
    // added after the resume can never reuse an id that is still
    // on the timeline (ids must stay unique for selection/undo).
    for (final clip in _project.clips) {
      // The numeric tail of a generated id, when it has one.
      final match = RegExp(r'^clip-(\d+)$').firstMatch(clip.id);
      if (match != null) {
        // The id number this clip already used.
        final used = int.parse(match.group(1)!);
        if (used >= _nextId) _nextId = used + 1;
      }
    }
  }

  // The auto-save hook, wired by the app at start-up (null in tests
  // and anywhere else that does not persist): called with the new
  // project after every committed edit and every undo.
  void Function(Project project)? onProjectChanged;

  // The project as it looks right now.
  Project _project;

  // Id of the clip the user has tapped on the timeline (null = none).
  String? _selectedClipId;

  // Undo history: previous projects, most recent last. Capped so a long
  // session cannot grow it without limit.
  final List<Project> _history = [];
  static const int _historyCap = 50;

  // Redo stack: projects that were undone, most recently undone
  // last. Undo pushes onto it, Redo pops from it, and any fresh
  // edit clears it — a new change forks the timeline, so the old
  // "future" no longer exists (the habit every editor follows).
  final List<Project> _redoStack = [];

  // Counter for generating unique clip ids.
  var _nextId = 1;

  Project get project => _project;
  String? get selectedClipId => _selectedClipId;

  // The selected clip object, or null when nothing is selected.
  Clip? get selectedClip {
    for (final clip in _project.clips) {
      if (clip.id == _selectedClipId) return clip;
    }
    return null;
  }

  bool get canUndo => _history.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  // Saves the current project for Undo, then replaces it.
  void _commit(Project next) {
    _history.add(_project);
    if (_history.length > _historyCap) {
      _history.removeAt(0);
    }
    // A fresh edit forks the timeline: whatever was undone can no
    // longer be redone into existence.
    _redoStack.clear();
    _project = next;
    notifyListeners();
    // The auto-save hears about every committed edit.
    _notifyProjectChanged();
  }

  // Keeps the selection valid after the project is swapped by an
  // undo or a redo: when the selected clip no longer exists, the
  // selection falls to the last clip (or to none).
  void _fixSelectionAfterSwap() {
    if (_selectedClipId != null &&
        !_project.clips.any((c) => c.id == _selectedClipId)) {
      _selectedClipId =
          _project.clips.isEmpty ? null : _project.clips.last.id;
    }
  }

  // Hands the current project to the auto-save hook, when one is
  // wired. Called by the two paths that replace the project: a
  // committed edit (_commit) and an undo.
  void _notifyProjectChanged() {
    onProjectChanged?.call(_project);
  }

  // Selects a clip (timeline tap). Selection is not an undoable edit, so
  // it does not touch the history.
  void selectClip(String? clipId) {
    _selectedClipId = clipId;
    notifyListeners();
  }

  // Adds already-probed clips to the end of the timeline and selects the
  // first added one, so the user immediately sees controls for it.
  void addClips(List<Clip> newClips) {
    if (newClips.isEmpty) return;
    _commit(_project.copyWith(clips: [..._project.clips, ...newClips]));
    _selectedClipId = newClips.first.id;
    notifyListeners();
  }

  // Builds a Clip from probed media facts (used by the import flow).
  // The clip starts untrimmed: the whole file is used.
  Clip makeClip({
    required String sourcePath,
    required String fileName,
    required Duration sourceDuration,
    int sourceWidth = 0,
    int sourceHeight = 0,
    bool hasAudio = true,
  }) {
    return Clip(
      id: 'clip-${_nextId++}',
      sourcePath: sourcePath,
      fileName: fileName,
      sourceDuration: sourceDuration,
      trimStart: Duration.zero,
      trimEnd: sourceDuration,
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      hasAudio: hasAudio,
    );
  }

  // Changes the trim window of one clip. Values are clamped to the source
  // and a minimum used length of 100 ms is enforced, so a clip can never
  // become empty or invalid.
  void setTrim(String clipId, {Duration? trimStart, Duration? trimEnd}) {
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    final clip = _project.clips[index];

    const minLength = Duration(milliseconds: 100);
    var start = trimStart ?? clip.trimStart;
    var end = trimEnd ?? clip.trimEnd;
    if (start < Duration.zero) start = Duration.zero;
    if (end > clip.sourceDuration) end = clip.sourceDuration;
    if (end - start < minLength) {
      // Keep the edge the user did NOT move fixed where possible.
      if (trimStart != null) {
        end = start + minLength;
        if (end > clip.sourceDuration) {
          end = clip.sourceDuration;
          start = end - minLength;
        }
      } else {
        start = end - minLength;
        if (start < Duration.zero) {
          start = Duration.zero;
          end = start + minLength;
        }
      }
    }

    final clips = [..._project.clips];
    clips[index] = clip.copyWith(trimStart: start, trimEnd: end);
    _commit(_project.copyWith(clips: clips));
  }

  // Splits one clip into two at [atOffset] measured from the start of
  // the clip's USED part in EXPORT time (the timeline's time: at 2x
  // speed, 2 seconds along the used part is 4 seconds into the source
  // window). Both halves keep the clip's speed. Does nothing when the
  // offset is not strictly inside the used part.
  void splitClip(String clipId, Duration atOffset) {
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    final clip = _project.clips[index];
    if (atOffset <= Duration.zero || atOffset >= clip.effectiveDuration) {
      return;
    }
    // Convert the export-time offset into source time: the cut lands
    // atOffset × speed inside the trim window.
    final sourceOffset = Duration(
      microseconds: (atOffset.inMicroseconds * clip.speed).round(),
    );
    final cutPoint = clip.trimStart + sourceOffset;
    // Rounding at the extremes must never produce an empty half.
    if (cutPoint <= clip.trimStart || cutPoint >= clip.trimEnd) return;
    final first = clip.copyWith(trimEnd: cutPoint);
    final second = clip.copyWith(
      id: 'clip-${_nextId++}',
      trimStart: cutPoint,
    );
    final clips = [..._project.clips];
    clips.replaceRange(index, index + 1, [first, second]);
    _commit(_project.copyWith(clips: clips));
    _selectedClipId = second.id;
    notifyListeners();
  }

  // Removes one clip from the timeline.
  void deleteClip(String clipId) {
    final clips = _project.clips.where((c) => c.id != clipId).toList();
    if (clips.length == _project.clips.length) return;
    _commit(_project.copyWith(clips: clips));
    if (_selectedClipId == clipId) {
      _selectedClipId = clips.isEmpty ? null : clips.last.id;
    }
    notifyListeners();
  }

  // Moves the clip at [fromIndex] so it ends up at [toIndex] in the
  // final order (both indexes are positions in the current list).
  void moveClip(int fromIndex, int toIndex) {
    final length = _project.clips.length;
    if (fromIndex < 0 || fromIndex >= length) return;
    if (toIndex < 0 || toIndex >= length) return;
    if (fromIndex == toIndex) return;
    final clips = [..._project.clips];
    final moved = clips.removeAt(fromIndex);
    clips.insert(toIndex, moved);
    _commit(_project.copyWith(clips: clips));
  }

  // Changes the output frame shape (9:16 / 16:9 / 1:1 / original).
  void setCanvas(CanvasPreset canvas) {
    _commit(_project.copyWith(canvas: canvas));
  }

  // Changes the export resolution (720p / 1080p).
  void setQuality(ExportQuality quality) {
    _commit(_project.copyWith(quality: quality));
  }

  // Changes the playback speed of one clip. Only the speeds the Speed
  // tool offers are accepted (Clip.allowedSpeeds); anything else is
  // ignored, so a clip's speed is always one the export engine and the
  // UI both understand. The clip's used duration follows automatically
  // — it is derived from the speed in Clip.effectiveDuration.
  void setSpeed(String clipId, double speed) {
    if (!Clip.allowedSpeeds.contains(speed)) return;
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    final clips = [..._project.clips];
    clips[index] = clips[index].copyWith(speed: speed);
    _commit(_project.copyWith(clips: clips));
  }

  // Chooses the project's filter preset (None / Bright Clean / Vivid /
  // ...). The slider adjustments are left exactly as they are.
  void setFilterPreset(VideoFilterPreset preset) {
    _commit(
      _project.copyWith(filter: _project.filter.copyWith(preset: preset)),
    );
  }

  // Clears the filter grade entirely — the Filters panel's "None"
  // tile: the preset goes back to none AND the intensity back to
  // full, in ONE undo step (the two are one gesture to the user).
  // The hand adjustments stay — they are separate controls with
  // their own Reset.
  void clearFilterPreset() {
    _commit(
      _project.copyWith(
        filter: _project.filter
            .copyWith(preset: VideoFilterPreset.none, intensity: 1),
      ),
    );
  }

  // Sets how strongly the chosen preset is applied (0.0–1.0; the
  // panel shows it as a percentage). The value is clamped to that
  // range, so the stored strength is always one the slider can
  // show and the export's blend can apply.
  void setFilterIntensity(double intensity) {
    _commit(
      _project.copyWith(
        filter: _project.filter
            .copyWith(intensity: intensity.clamp(0.0, 1.0).toDouble()),
      ),
    );
  }

  // Moves the filter adjustment sliders. Any value given is clamped to
  // its slider range (FilterSettings holds the ranges), so the stored
  // look is always one the UI can show and ffmpeg can apply. Sliders
  // not mentioned keep their current values.
  void setFilterAdjustments({
    double? brightness,
    double? contrast,
    double? saturation,
    double? sharpen,
    double? warmth,
  }) {
    _commit(
      _project.copyWith(
        filter: _project.filter.copyWith(
          brightness: brightness?.clamp(
            FilterSettings.brightnessMin,
            FilterSettings.brightnessMax,
          ).toDouble(),
          contrast: contrast?.clamp(
            FilterSettings.contrastMin,
            FilterSettings.contrastMax,
          ).toDouble(),
          saturation: saturation?.clamp(
            FilterSettings.saturationMin,
            FilterSettings.saturationMax,
          ).toDouble(),
          sharpen: sharpen?.clamp(
            FilterSettings.sharpenMin,
            FilterSettings.sharpenMax,
          ).toDouble(),
          warmth: warmth?.clamp(
            FilterSettings.warmthMin,
            FilterSettings.warmthMax,
          ).toDouble(),
        ),
      ),
    );
  }

  // Puts the five adjustment sliders back to neutral (brightness 0,
  // contrast 1, saturation 1, sharpen 0, warmth 0). The chosen preset
  // and its intensity stay — Reset is about the hand adjustments,
  // not the one-tap grade.
  void resetFilterAdjustments() {
    _commit(
      _project.copyWith(
        filter: _project.filter.copyWith(
          brightness: 0,
          contrast: 1,
          saturation: 1,
          sharpen: 0,
          warmth: 0,
        ),
      ),
    );
  }

  // Sets the visual effect of one clip (the Effects tool). Per-clip,
  // like the speed: the rest of the timeline keeps its own effects.
  void setEffect(String clipId, ClipEffect effect) {
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    final clips = [..._project.clips];
    clips[index] = clips[index].copyWith(effect: effect);
    _commit(_project.copyWith(clips: clips));
  }

  // Chooses the transition applied at every join between clips
  // (any of the TransitionKind choices). One project-wide choice,
  // stored on the project like the filter look, so it undoes the
  // same way.
  void setTransition(TransitionKind kind) {
    _commit(_project.copyWith(transition: kind));
  }

  // Replaces the project's text title (words + position + size +
  // colour + timing) with the given settings. The Text panel builds
  // the new value from the current one with copyWith, so each control
  // in the panel changes exactly its own field.
  void setTitle(TitleSettings title) {
    _commit(_project.copyWith(title: title));
  }

  // Replaces the project's sticker (emoji or badge + position +
  // size + timing) with the given settings. The Sticker panel builds
  // the new value from the current one with copyWith — choosing an
  // emoji clears any badge and choosing a badge clears the emoji,
  // so a project always has at most one sticker.
  void setSticker(StickerSettings sticker) {
    _commit(_project.copyWith(sticker: sticker));
  }

  // Chooses the project's background music file. [name] is the
  // display name the Audio panel shows (usually the file's name).
  // The volume and the mute choice are left exactly as they are.
  void setMusic(String path, String name) {
    _commit(
      _project.copyWith(
        audio: _project.audio.copyWith(musicPath: path, musicName: name),
      ),
    );
  }

  // Removes the background music. The volume and mute choices stay —
  // they are the user's levels, and the mute alone still silences the
  // export (the Audio panel explains that case in plain words).
  void clearMusic() {
    _commit(
      _project.copyWith(audio: _project.audio.copyWith(clearMusic: true)),
    );
  }

  // Sets how loud the background music plays. The value is clamped
  // to 0.0–1.0, so the stored level is always one the slider can show
  // and the export engine can apply.
  void setMusicVolume(double volume) {
    _commit(
      _project.copyWith(
        audio: _project.audio
            .copyWith(musicVolume: volume.clamp(0.0, 1.0).toDouble()),
      ),
    );
  }

  // Mutes or unmutes the clips' own sound in the export. Muting with
  // music leaves music-only sound; muting without music leaves a
  // silent (but present) audio track.
  void setOriginalMuted(bool muted) {
    _commit(
      _project.copyWith(
        audio: _project.audio.copyWith(originalMuted: muted),
      ),
    );
  }

  // Switches the music's 1-second fade in on or off. The choice is
  // stored even before a music file is picked — it applies to
  // whatever music the project ends up with.
  void setMusicFadeIn(bool fadeIn) {
    _commit(
      _project.copyWith(
        audio: _project.audio.copyWith(musicFadeIn: fadeIn),
      ),
    );
  }

  // Switches the music's 1-second fade out on or off (same storing
  // habit as the fade in).
  void setMusicFadeOut(bool fadeOut) {
    _commit(
      _project.copyWith(
        audio: _project.audio.copyWith(musicFadeOut: fadeOut),
      ),
    );
  }

  // Restores the project from before the last edit. The project
  // being left goes onto the redo stack, so the edit can be
  // re-applied by redo(). Selection follows the restored project
  // when the selected clip no longer exists.
  void undo() {
    if (_history.isEmpty) return;
    _redoStack.add(_project);
    _project = _history.removeLast();
    _fixSelectionAfterSwap();
    notifyListeners();
    // An undo is a project change too: the auto-save must store the
    // restored project, not the one that was undone.
    _notifyProjectChanged();
  }

  // Re-applies the most recently undone edit (the mirror of
  // undo()). The project being left goes back onto the undo
  // history, so a redo can itself be undone.
  void redo() {
    if (_redoStack.isEmpty) return;
    _history.add(_project);
    if (_history.length > _historyCap) {
      _history.removeAt(0);
    }
    _project = _redoStack.removeLast();
    _fixSelectionAfterSwap();
    notifyListeners();
    // A redo is a project change too: the auto-save stores the
    // re-applied project.
    _notifyProjectChanged();
  }
}
