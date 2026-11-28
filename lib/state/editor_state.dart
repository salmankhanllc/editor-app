// editor_state.dart — holds the project being edited and performs every
// editing operation (add, trim, split, delete, reorder, undo).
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
import '../models/project.dart';

class EditorState extends ChangeNotifier {
  // The project as it looks right now.
  Project _project = Project.empty();

  // Id of the clip the user has tapped on the timeline (null = none).
  String? _selectedClipId;

  // Undo history: previous projects, most recent last. Capped so a long
  // session cannot grow it without limit.
  final List<Project> _history = [];
  static const int _historyCap = 50;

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

  // Saves the current project for Undo, then replaces it.
  void _commit(Project next) {
    _history.add(_project);
    if (_history.length > _historyCap) {
      _history.removeAt(0);
    }
    _project = next;
    notifyListeners();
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

  // Splits one clip into two at [atOffset] measured from the start of the
  // clip's USED part (not the source). The second half gets a fresh id.
  // Does nothing when the offset is not strictly inside the used part.
  void splitClip(String clipId, Duration atOffset) {
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    final clip = _project.clips[index];
    if (atOffset <= Duration.zero || atOffset >= clip.effectiveDuration) {
      return;
    }
    final cutPoint = clip.trimStart + atOffset;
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

  // Restores the project from before the last edit. Selection follows the
  // restored project when the selected clip no longer exists.
  void undo() {
    if (_history.isEmpty) return;
    _project = _history.removeLast();
    if (_selectedClipId != null &&
        !_project.clips.any((c) => c.id == _selectedClipId)) {
      _selectedClipId =
          _project.clips.isEmpty ? null : _project.clips.last.id;
    }
    notifyListeners();
  }
}
