// editor_state.dart — holds the project being edited and performs every
// editing operation (add, trim, split, delete, reorder, speed, filter,
// effects, transition, title, sticker, background music, markers and
// the split point, undo).
//
// Design notes for whoever maintains this next:
//   * The UI never edits the Project directly. It calls these methods,
//     each method pushes the OLD project onto the undo stack first, then
//     swaps in a new Project and notifies listeners. That one habit is
//     what makes Undo trivial and keeps every screen consistent.
//   * Clips and Projects are immutable values (see models/), so a history
//     snapshot is just keeping a reference — no copying needed.

import 'package:flutter/foundation.dart';

import '../models/audio_fix.dart';
import '../models/audio_settings.dart';
import '../models/background_settings.dart';
import '../models/captions.dart';
import '../models/clip.dart';
import '../models/clip_effect.dart';
import '../models/facecam_box.dart';
import '../models/fix_settings.dart';
import '../models/logo_settings.dart';
import '../models/overlay_settings.dart';
import '../models/placed_sound.dart';
import '../models/placed_sticker.dart';
import '../models/polish_recipe.dart';
import '../models/project.dart';
import '../models/saved_setup.dart';
import '../models/silence_range.dart';
import '../models/structural_template.dart';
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
    _continueClipNumbering();
  }

  // Continues the clip-id counter past the highest id the
  // current project already carries, so a clip made later can
  // never reuse an id that is still on the timeline (ids must
  // stay unique for selection/undo). Runs when a project
  // arrives wholesale: at construction (a resumed project) and
  // at a Takes restore (replaceProject).
  void _continueClipNumbering() {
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

  // The SPLIT POINT for the selected clip (wave 34): where the
  // Split tool will cut, measured from the start of the clip's
  // used part in export time — the same offset splitClip takes.
  // Null means "the middle of the used part", which is where
  // Split has cut since v1.0; the Trim panel's Split point
  // slider sets a real value (setSplitOffset, with marker
  // snapping), and changing the selection clears it back to the
  // middle, so the point always belongs to the clip it was set
  // on. Like the selection itself it is TRANSIENT: not part of
  // the Project, not an undo step, never auto-saved.
  Duration? _splitOffset;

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
      // The selection moved: the split point belonged to the
      // clip that is gone, so it falls back to the middle.
      _splitOffset = null;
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
    // Selecting a DIFFERENT clip retires the split point: it was
    // a position inside the old clip's used part and means
    // nothing inside the new one — the new clip starts from its
    // middle, as Split always has.
    if (clipId != _selectedClipId) _splitOffset = null;
    _selectedClipId = clipId;
    notifyListeners();
  }

  // Adds already-probed clips to the end of the timeline and selects the
  // first added one, so the user immediately sees controls for it.
  //
  // When the project carries a structural template's slot plan,
  // each added clip fills the NEXT unfilled slot and is trimmed to
  // that slot's target length (see _fitToSlot) — the template
  // flow's one piece of machinery. A project with no plan adds
  // clips exactly as it always has.
  void addClips(List<Clip> newClips) {
    if (newClips.isEmpty) return;
    // The plan the project is filling, if any.
    final plan = _project.templatePlan;
    // Where the first added clip lands: the slot it fills is the
    // one at its own position in the chain (plan fullness is
    // derived from the clip count — see TemplatePlan).
    final firstIndex = _project.clips.length;
    // The clips as they will land: plan-fitted, in order.
    final fitted = [
      for (var i = 0; i < newClips.length; i++)
        _fitToSlot(newClips[i], plan, firstIndex + i),
    ];
    _commit(_project.copyWith(clips: [..._project.clips, ...fitted]));
    _selectedClipId = fitted.first.id;
    // The selection moved to a new clip: its split point starts
    // at the middle, like every fresh selection.
    _splitOffset = null;
    notifyListeners();
  }

  // Trims [clip] to the target length of the plan's slot at
  // [slotIndex], counting from the clip's trim start — the
  // picker-trims-to-the-slot behaviour of a template fill
  // (VIVAVIDEO-TEARDOWN VV3). Three cases keep the clip untouched:
  // there is no plan, the slot index is past the plan's end (the
  // template is full; extra clips are ordinary clips), or the
  // clip's available length is already at or under the target —
  // a short clip is never stretched or padded to fit.
  Clip _fitToSlot(Clip clip, TemplatePlan? plan, int slotIndex) {
    if (plan == null || slotIndex >= plan.slotCount) return clip;
    // The slot's target length.
    final target = plan.slotDuration(slotIndex);
    // What the clip can offer from its trim start.
    final available = clip.sourceDuration - clip.trimStart;
    if (available <= target) return clip;
    return clip.copyWith(trimEnd: clip.trimStart + target);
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
    // The new window, with one honest consequence: a backwards
    // clip whose window grows past the reverse length cap
    // (Clip.maxReversedLength) loses its Play backwards in the
    // same step — the flag may never stand over the cap (the
    // Trim panel prints the cap under the switch, so the user
    // can see why it went off).
    var next = clip.copyWith(trimStart: start, trimEnd: end);
    if (next.reversed && next.trimLength > Clip.maxReversedLength) {
      next = next.copyWith(reversed: false);
    }
    clips[index] = next;
    _commit(_project.copyWith(clips: clips));
  }

  // Replaces one clip's SOURCE video with another file (wave 57 —
  // the Trim panel's "Replace this clip's video…"): the clip
  // keeps its id, its place on the timeline and EVERY edit fact —
  // the trim window, the speed and any curve, Play backwards, the
  // freeze, the ignored state, the effect and its amount, the
  // Voice Fix — while the SOURCE facts (path, display name,
  // source duration, pixel size, has-audio) become the new
  // file's, probed by the caller the way the import flow probes
  // (see makeClip for the same fact list). One commit: the whole
  // swap is one undo step, and one Undo restores the old source
  // AND the old window byte-for-byte.
  //
  // THE CLAMP DEALING: the kept window was measured against the
  // OLD file, so against a shorter new file it is pulled in to
  // fit, in two grades — the window's END clamps to the new
  // length, and when the window's START lands at or past the
  // new end too, the window becomes the whole new file. A third,
  // smaller pull keeps setTrim's standing invariant (a used
  // window is never under 100 ms): when the clamping leaves a
  // sliver under that floor and the new file itself is longer,
  // the start pulls back to give the window the floor. Returns
  // true when the window moved at all, so the panel can say the
  // new video was shorter and the used part was pulled in; a
  // swap that fits returns false and the panel's plain line
  // stands. Nothing else is re-judged here on purpose: Play
  // backwards' length cap re-reads itself through the model's
  // own word (Clip.reverseApplies) over the window as it now
  // stands, and the Trim panel's cap line does that telling.
  //
  // The split point is retired (back to the clip's middle, the
  // selection-change habit): it was a position inside the OLD
  // file's used part and means nothing inside the new one. It
  // is transient panel state, never part of the commit.
  bool replaceClipSource(
    String clipId, {
    required String sourcePath,
    required String fileName,
    required Duration sourceDuration,
    int sourceWidth = 0,
    int sourceHeight = 0,
    bool hasAudio = true,
  }) {
    // Where the clip sits on the timeline (nothing to swap
    // without it — and no undo step is spent on the miss).
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return false;
    // The clip being re-sourced.
    final clip = _project.clips[index];

    // The kept window, pulled in to fit the new file (see the
    // header for the dealing). [clamped] remembers whether the
    // window moved at all.
    var start = clip.trimStart;
    var end = clip.trimEnd;
    var clamped = false;
    if (start >= sourceDuration) {
      // The whole window sits past the new file's end: the
      // used part becomes the whole new file.
      start = Duration.zero;
      end = sourceDuration;
      clamped = true;
    } else if (end > sourceDuration) {
      // Only the tail overhangs: the end pulls in to the new
      // length, the start stands.
      end = sourceDuration;
      clamped = true;
    }
    // The 100 ms floor (setTrim's minimum used length): a
    // clamping that leaves a sliver pulls the start back to
    // meet it — unless the new file itself is shorter than the
    // floor, when the whole file is the only honest window.
    // Only a window the clamping itself shrank is pulled: a
    // window that already stood under the floor (a split can
    // leave a very short piece) is the user's own and stands.
    const minLength = Duration(milliseconds: 100);
    if (clamped && end - start < minLength && sourceDuration >= minLength) {
      start = end - minLength;
    }

    // The clip re-sourced: the source facts and the (possibly
    // pulled-in) window change; every edit fact rides through
    // copyWith untouched.
    final clips = [..._project.clips];
    clips[index] = clip.copyWith(
      sourcePath: sourcePath,
      fileName: fileName,
      sourceDuration: sourceDuration,
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      hasAudio: hasAudio,
      trimStart: start,
      trimEnd: end,
    );
    // The split point belonged to the old file's window (see
    // the header): retire it before the commit lands.
    _splitOffset = null;
    // One commit = one undo step for the whole swap.
    _commit(_project.copyWith(clips: clips));
    return clamped;
  }

  // Splits one clip into two at [atOffset] measured from the start of
  // the clip's USED part in EXPORT time (the timeline's time: at 2x
  // speed, 2 seconds along the used part is 4 seconds into the source
  // window). Both halves keep the clip's speed setup. Does nothing
  // when the offset is not strictly inside the used part.
  void splitClip(String clipId, Duration atOffset) {
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    final clip = _project.clips[index];
    if (atOffset <= Duration.zero || atOffset >= clip.effectiveDuration) {
      return;
    }
    // Convert the export-time offset into source time: the model
    // maps it through the clip's speed — × the constant speed, or
    // piece by piece through the speed curve when one is chosen.
    // (Both halves then keep the clip's speed setup: a curve's
    // fractions re-normalise over each half's own window.)
    final sourceOffset = clip.sourceOffsetForOutputOffset(atOffset);
    // The cut's place inside the window. A forwards clip is cut
    // that far from its START; a backwards clip plays its window
    // end-first, so the part that plays first is the window's
    // END — the cut lands the same distance from the end, and
    // the first half below takes the later window. (A backwards
    // clip never carries a curve — the two are mutually
    // exclusive — so the offset here is always the plain-speed
    // mapping.)
    final cutPoint = clip.reversed
        ? clip.trimEnd - sourceOffset
        : clip.trimStart + sourceOffset;
    // Rounding at the extremes must never produce an empty half.
    if (cutPoint <= clip.trimStart || cutPoint >= clip.trimEnd) return;
    // The two halves: forwards, the first keeps the window's
    // start; backwards, the first half is the piece that PLAYS
    // first — the window's end portion — so it takes the later
    // window and the second half the earlier one. Each half
    // keeps the backwards flag (copyWith), so the halves joined
    // play exactly the whole clip backwards, cut where the user
    // cut.
    //
    // The freeze stays with the SECOND half only (cleared on
    // the first, kept through copyWith on the second): the
    // freeze belongs to the clip's END, and the second half
    // is the one that ends where the clip ended — for a
    // backwards clip it is the piece that plays last, which
    // is still the half that ends the clip's play. The first
    // half's end is this cut, not an ending, so a hold there
    // would freeze the picture mid-video.
    //
    // The sound fades divide the same way, by PLAYED end:
    // the fade in belongs to the clip's played START, so the
    // first half (the one that plays first) keeps it and
    // drops the fade out; the fade out belongs to the played
    // END, so the second half keeps it and drops the fade
    // in. Each half's other end is this cut — a fade there
    // would dip the sound in the middle of the joined video.
    // The two branches below are both written in play order
    // (first = plays first), so the dealing is the same for
    // a backwards clip: its fades follow its played ends,
    // not its window ends. A kept fade longer than its new
    // half clamps when read (Clip.effectiveFadeIn /
    // effectiveFadeOut), so no half can inherit a fade that
    // starts before it does.
    final first = clip.reversed
        ? clip.copyWith(
            trimStart: cutPoint,
            freezeDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
          )
        : clip.copyWith(
            trimEnd: cutPoint,
            freezeDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
          );
    final second = clip.reversed
        ? clip.copyWith(
            id: 'clip-${_nextId++}',
            trimEnd: cutPoint,
            fadeInDuration: Duration.zero,
          )
        : clip.copyWith(
            id: 'clip-${_nextId++}',
            trimStart: cutPoint,
            fadeInDuration: Duration.zero,
          );
    final clips = [..._project.clips];
    clips.replaceRange(index, index + 1, [first, second]);
    _commit(_project.copyWith(clips: clips));
    _selectedClipId = second.id;
    // The selection moved to the second half: the split point
    // the user set belonged to the clip that was just cut, so
    // the new clip starts from its own middle.
    _splitOffset = null;
    notifyListeners();
  }

  // --- Markers and the split point (wave 34) -------------------
  //
  // Markers are the project's bookmarks for cuts (Project.markers,
  // in project-timeline seconds). The split point is the one
  // position they steer: the Trim panel's slider sets it, a set
  // within Project.markerSnapSeconds of a marker snaps exactly
  // onto it, "Add marker" drops a marker AT it, and tapping a
  // marker in the panel moves it there. The conversion between
  // the two clocks — a clip's own export time (splitClip's
  // offset) and the project's timeline (the markers' seconds) —
  // is clipStartOffset plus the offset; every method below goes
  // through it, so the two features share one notion of "here".

  // Where [clip] starts on the project timeline, in export time:
  // the summed used lengths of the clips before it, with ignored
  // clips contributing nothing — the same counting as
  // Project.totalDuration, so a marker position and the total
  // length always agree. Zero for a clip that is not in the
  // project (and for the first clip).
  Duration clipStartOffset(Clip clip) {
    // The running total of used lengths before [clip].
    var start = Duration.zero;
    for (final other in _project.clips) {
      if (other.id == clip.id) return start;
      if (!other.ignored) start += other.effectiveDuration;
    }
    return Duration.zero;
  }

  // Where Split will cut [clip]: the stored split point when one
  // was set for the currently selected clip (pinned into the
  // used part — a trim since may have shrunk it), otherwise the
  // middle of the used part, exactly where Split has always cut.
  // The used part here is the MOVING part (Clip.playedDuration):
  // a freeze tail is one held frame and holds nothing to cut,
  // so a point aimed into it pins to the moving part's end —
  // where splitClip's own guard then declines, as it always
  // has at the very end.
  Duration splitOffsetFor(Clip clip) {
    // The stored point belongs to the selected clip only.
    final stored = clip.id == _selectedClipId ? _splitOffset : null;
    if (stored == null) return clip.playedDuration ~/ 2;
    // Pin the stored point into the moving part as it stands now.
    if (stored < Duration.zero) return Duration.zero;
    if (stored > clip.playedDuration) return clip.playedDuration;
    return stored;
  }

  // The split point of the SELECTED clip as a position on the
  // project timeline, in seconds — the value "Add marker"
  // stores. Null when nothing is selected, and null for an
  // IGNORED selected clip: an ignored clip occupies no export
  // time, so a position inside it has no place on the timeline
  // the markers live on.
  double? get splitPointTimelineSeconds {
    // The clip the point belongs to.
    final clip = selectedClip;
    if (clip == null || clip.ignored) return null;
    // Clip-local offset → project timeline, the one conversion.
    return (clipStartOffset(clip) + splitOffsetFor(clip)).inMicroseconds /
        Duration.microsecondsPerSecond;
  }

  // Sets the split point for the selected clip (the Trim panel's
  // Split point slider, on release). The value is pinned into
  // the used part, then SNAPPED: converted to the project
  // timeline, if a marker lies within Project.markerSnapSeconds
  // of it the stored point becomes the marker's exact position
  // (converted back), so a cut aimed at a marker lands ON it,
  // not a hair beside it. An ignored clip never snaps — it has
  // no timeline span for a marker to lie in. Transient like the
  // selection: no undo step, no auto-save.
  void setSplitOffset(Duration offset) {
    // The clip the point belongs to.
    final clip = selectedClip;
    if (clip == null) return;
    // Pin the incoming point into the used part — the MOVING
    // part (Clip.playedDuration), like splitOffsetFor: the
    // point is a place to cut, and a freeze tail holds
    // nothing to cut. (The snap below works in the markers'
    // clock and may land the stored value a hair past the
    // pin; splitOffsetFor pins again when it is read.)
    var next = offset;
    if (next < Duration.zero) next = Duration.zero;
    if (next > clip.playedDuration) next = clip.playedDuration;
    // Snapping, in the markers' own clock.
    if (!clip.ignored) {
      // The point's position on the project timeline, in seconds.
      final startSeconds =
          clipStartOffset(clip).inMicroseconds / Duration.microsecondsPerSecond;
      final position =
          startSeconds + next.inMicroseconds / Duration.microsecondsPerSecond;
      // The nearest marker inside the snap window, if any.
      double? nearest;
      for (final marker in _project.markers) {
        final distance = (marker - position).abs();
        if (distance <= Project.markerSnapSeconds &&
            (nearest == null ||
                distance < (nearest - position).abs())) {
          nearest = marker;
        }
      }
      // A marker in reach: the stored point becomes the
      // marker's exact position, converted back to clip time.
      if (nearest != null) {
        next = Duration(
          microseconds:
              ((nearest - startSeconds) * Duration.microsecondsPerSecond)
                  .round(),
        );
      }
    }
    _splitOffset = next;
    notifyListeners();
  }

  // Moves the split point onto the marker at [atSeconds] (the
  // Trim panel's marker rows): selects the clip whose span of
  // the export timeline holds the marker and sets the point to
  // the marker's exact position inside it. Returns false —
  // changing nothing — when no kept clip's span holds it (a
  // marker at a join the clips no longer make, or past the end).
  bool moveSplitPointToMarker(double atSeconds) {
    // The running start of the clip being walked, in seconds.
    var startSeconds = 0.0;
    for (final clip in _project.clips) {
      // Ignored clips hold no span of the timeline.
      if (clip.ignored) continue;
      // This clip's span of the timeline.
      final lengthSeconds =
          clip.effectiveDuration.inMicroseconds / Duration.microsecondsPerSecond;
      final endSeconds = startSeconds + lengthSeconds;
      // The marker lands in this clip when it sits inside the
      // span — the end itself included, so a marker at the very
      // end of the video still finds the last clip.
      if (atSeconds >= startSeconds && atSeconds <= endSeconds) {
        _selectedClipId = clip.id;
        // The point: the marker's position inside this clip.
        // Stored directly, not via setSplitOffset — the value
        // IS a marker's position, so there is nothing to snap.
        _splitOffset = Duration(
          microseconds:
              ((atSeconds - startSeconds) * Duration.microsecondsPerSecond)
                  .round(),
        );
        notifyListeners();
        return true;
      }
      startSeconds = endSeconds;
    }
    return false;
  }

  // Drops a marker at [atSeconds] on the project timeline (one
  // undo step). The value is pinned into the project's length;
  // a value within Project.markerSpacingSeconds of an existing
  // marker is a NO-OP — no duplicate, no undo step — because
  // two bookmarks that close together are one bookmark tapped
  // twice. An empty project takes no markers.
  void addMarker(double atSeconds) {
    // The timeline the marker must land on.
    final totalSeconds = _project.totalDuration.inMicroseconds /
        Duration.microsecondsPerSecond;
    if (totalSeconds <= 0 || !atSeconds.isFinite) return;
    // Pin the value into the timeline.
    var at = atSeconds;
    if (at < 0) at = 0;
    if (at > totalSeconds) at = totalSeconds;
    // The duplicate rule: too near an existing marker.
    for (final marker in _project.markers) {
      if ((marker - at).abs() <= Project.markerSpacingSeconds) return;
    }
    // Insert keeping the list sorted (the stored shape).
    final markers = [..._project.markers, at]..sort();
    _commit(_project.copyWith(markers: markers));
  }

  // Removes the marker at [atSeconds] (one undo step). The
  // panel passes a stored value back, so the match is exact up
  // to a thousandth of a second of float dust; no match is a
  // no-op that spends no undo step.
  void removeMarker(double atSeconds) {
    // The stored marker this value names, if any.
    final index = _project.markers
        .indexWhere((marker) => (marker - atSeconds).abs() <= 0.001);
    if (index < 0) return;
    // The list without it (still sorted — a removal keeps order).
    final markers = [..._project.markers]..removeAt(index);
    _commit(_project.copyWith(markers: markers));
  }

  // The shortest piece a split may create: the same 100 ms floor
  // setTrim enforces, so a cut can never produce a clip the trim
  // tool itself would refuse.
  static const Duration _minPiece = Duration(milliseconds: 100);

  // Cuts the confirmed silences out of one clip: the clip is split
  // at each silence's boundaries and the silent pieces are marked
  // IGNORED (not deleted — the user can restore any of them from
  // the Trim panel), all in ONE undo step however many silences
  // were ticked. [silences] are the ranges the user confirmed in
  // the Audio panel's list, measured from the start of the clip's
  // trim window in source time (the scan only runs at plain 1x
  // speed, so no speed mapping applies).
  //
  // A silence is SKIPPED — counted in the result's tooSmall and
  // left exactly as it is — when cutting it would strand a piece
  // shorter than [_minPiece]: the silence itself is shorter than
  // that (the scan never reports one, but this method does not
  // trust its caller), or the sound between it and the previous
  // cut (or the window's start) or between it and the next silence
  // (or the window's end) is shorter than that. A silence touching
  // an edge or a neighbour silence leaves NO piece on that side,
  // which is always fine. When nothing could be cut the project is
  // left untouched — no undo step is spent on a no-op.
  //
  // A clip carrying a freeze (Clip.freezeDuration) is refused
  // outright — zeroes returned, no undo step spent: the scan's
  // ranges are positions inside the moving window, while the
  // freeze is a still picture with generated silence appended
  // AFTER the window, outside everything the scan hears and
  // the piece maths below describes. The pieces built here
  // inherit the clip's settings through copyWith, so a freeze
  // carried onto them would land on whichever piece ends the
  // window — possibly an ignored silent piece, where it would
  // silently vanish from the export. The Trim panel's gate
  // says the same in plain words; this is its backstop.
  //
  // Returns how many silences were cut and how many were skipped
  // as too small, for the panel's plain-words result line.
  ({int cut, int tooSmall}) cutSilences(
    String clipId,
    List<SilenceRange> silences,
  ) {
    // Where the clip sits on the timeline (nothing to cut without it).
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0 || silences.isEmpty) return (cut: 0, tooSmall: 0);
    // The clip being cut.
    final clip = _project.clips[index];
    // The freeze refusal (see the note above).
    if (clip.freezeDuration > Duration.zero) {
      return (cut: 0, tooSmall: 0);
    }
    // The shared piece-building walk (see _piecesAfterCutting):
    // split at the silences' boundaries, the silent pieces
    // ignored.
    final built = _piecesAfterCutting(clip, silences);
    // Nothing could be cut: leave the project exactly as it is.
    if (built.ordered == null) {
      return (cut: 0, tooSmall: built.tooSmall);
    }
    // Swap the clip for its pieces — one commit, one undo step.
    final clips = [..._project.clips];
    clips.replaceRange(index, index + 1, built.ordered!);
    _commit(_project.copyWith(clips: clips));
    return (cut: built.cut, tooSmall: built.tooSmall);
  }

  // Applies the Perfect Cuts review's confirmed removals to
  // one clip (wave 75): the ticked proposals' ranges, merged
  // by the sheet (engine/perfect_cuts.dart), are cut out of
  // the clip's used window exactly the way Cut Silences cuts
  // — the clip is split at each range's boundaries and the
  // removed pieces are marked IGNORED (not deleted — the
  // user can restore any of them from the Trim panel), all
  // in ONE undo step however many ranges were ticked.
  // [removals] are measured from the start of the clip's
  // trim window in source time (the review only runs at
  // plain 1x speed, so no speed mapping applies).
  //
  // The refusals are Cut Silences' own, for the same
  // reasons: a missing clip or an empty list changes
  // nothing, and a clip carrying a freeze is refused
  // outright — the review's ranges are positions inside
  // the moving window, while the freeze stands after it,
  // outside everything the review heard (see cutSilences).
  // A range whose cutting would strand a piece shorter
  // than [_minPiece] is skipped and counted in the
  // result's tooSmall, left exactly as it is.
  //
  // Returns how many ranges were cut and how many were
  // skipped as too small, for the panel's plain-words
  // result line.
  ({int cut, int tooSmall}) applyPerfectCuts(
    String clipId,
    List<SilenceRange> removals,
  ) {
    // Where the clip sits on the timeline (nothing to cut
    // without it).
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0 || removals.isEmpty) return (cut: 0, tooSmall: 0);
    // The clip being cut.
    final clip = _project.clips[index];
    // The freeze refusal (see cutSilences' note).
    if (clip.freezeDuration > Duration.zero) {
      return (cut: 0, tooSmall: 0);
    }
    // The shared piece-building walk (see _piecesAfterCutting):
    // split at the ranges' boundaries, the ranged pieces
    // ignored.
    final built = _piecesAfterCutting(clip, removals);
    // Nothing could be cut: leave the project exactly as it is.
    if (built.ordered == null) {
      return (cut: 0, tooSmall: built.tooSmall);
    }
    // Swap the clip for its pieces — one commit, one undo step.
    final clips = [..._project.clips];
    clips.replaceRange(index, index + 1, built.ordered!);
    _commit(_project.copyWith(clips: clips));
    return (cut: built.cut, tooSmall: built.tooSmall);
  }

  // The piece-building walk Cut Silences and Perfect Cuts
  // share: given [clip] and the window-relative [ranges] to
  // cut out of its used window, build the clips the clip
  // becomes — the sound between the ranges as ordinary
  // pieces, each range itself as an IGNORED piece — in
  // timeline order (reversed for a backwards clip, whose
  // pieces must stand end-first to play the window
  // backwards with the cut pieces left out). Answers the
  // pieces (null when nothing could be cut) and the
  // outcome counts.
  //
  // A range is SKIPPED — counted in tooSmall and left
  // exactly as it is — when cutting it would strand a
  // piece shorter than [_minPiece]: the range itself is
  // shorter than that, or the sound between it and the
  // previous cut (or the window's start) or between it
  // and the next range (or the window's end) is shorter
  // than that. A range touching an edge or a neighbour
  // range leaves NO piece on that side, which is always
  // fine. Overlapping ranges collapse into one another
  // as the walk passes them.
  ({List<Clip>? ordered, int cut, int tooSmall}) _piecesAfterCutting(
    Clip clip,
    List<SilenceRange> ranges,
  ) {
    // The window's length: every range is measured inside it.
    final window = clip.trimLength;
    // The ranges in window order (the callers report them
    // so, but the boundary walk below depends on it — sort
    // a copy).
    final sorted = [...ranges]
      ..sort((a, b) => a.start.compareTo(b.start));
    // The pieces to build, as window-relative (start, end,
    // cutOut) spans. Sound pieces keep the clip's own
    // ignored flag (the panels never offer these operations
    // on an ignored clip, but the pieces of one would stay
    // ignored, honestly); cut-out pieces are always ignored.
    final pieces = <({Duration start, Duration end, bool cutOut})>[];
    // The window position the last cut ended at: the next
    // sound piece starts here.
    var cursor = Duration.zero;
    // The outcome counts for the callers' result lines.
    var cut = 0;
    var tooSmall = 0;
    for (var i = 0; i < sorted.length; i++) {
      // This range, clamped into the window and past the
      // cursor (an overlap with the previous cut collapses
      // into it).
      var start = sorted[i].start;
      if (start < cursor) start = cursor;
      var end = sorted[i].end;
      if (end > window) end = window;
      // Nothing of this range is left inside the window (it
      // sat wholly past the end, or a previous cut consumed
      // it): it is neither cut nor counted — it was never
      // really offered.
      if (end <= start) continue;
      // The sound this cut would leave on its left: from the
      // cursor to the range's start.
      final leftPiece = start - cursor;
      // The sound it would leave on its right: from its end
      // to the next range's start (clamped into the window),
      // or to the window's end when no range follows.
      var nextStart = window;
      if (i + 1 < sorted.length && sorted[i + 1].start < nextStart) {
        nextStart = sorted[i + 1].start;
      }
      final rightPiece = nextStart > end ? nextStart - end : Duration.zero;
      // Too small to cut: the range itself under the floor,
      // or a non-empty neighbouring sound piece under the
      // floor. The range stays in the video, untouched.
      if (end - start < _minPiece ||
          (leftPiece > Duration.zero && leftPiece < _minPiece) ||
          (rightPiece > Duration.zero && rightPiece < _minPiece)) {
        tooSmall++;
        continue;
      }
      // The sound before the range becomes a piece of its
      // own (unless the range touches the cursor — then
      // there is none).
      if (start > cursor) {
        pieces.add((start: cursor, end: start, cutOut: false));
      }
      // The range itself: a piece, marked to be ignored.
      pieces.add((start: start, end: end, cutOut: true));
      // The next sound starts where this range ended.
      cursor = end;
      cut++;
    }
    // Nothing could be cut: the caller leaves the project
    // exactly as it is (no undo step is spent on a no-op).
    if (cut == 0) return (ordered: null, cut: 0, tooSmall: tooSmall);
    // The sound after the last cut, out to the window's end.
    if (cursor < window) {
      pieces.add((start: cursor, end: window, cutOut: false));
    }
    // Build the piece clips: the first keeps the clip's id
    // (so a selection on it survives), the rest get fresh
    // ids. Every piece inherits the clip's settings through
    // copyWith; only the window, the ignored flag and the
    // sound fades differ — the pieces are born FADELESS
    // (both fades zeroed): a piece is a fragment of the
    // clip, not an ending or a beginning of one, and the
    // original's fades riding onto the pieces would dip
    // the sound at every cut the operation makes. The user
    // can fade any piece afterwards like any clip.
    final newClips = <Clip>[];
    for (var k = 0; k < pieces.length; k++) {
      // This piece's span and nature.
      final piece = pieces[k];
      newClips.add(clip.copyWith(
        id: k == 0 ? clip.id : 'clip-${_nextId++}',
        trimStart: clip.trimStart + piece.start,
        trimEnd: clip.trimStart + piece.end,
        ignored: piece.cutOut || clip.ignored,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
      ));
    }
    // A backwards clip plays its window end-first, so its
    // pieces must stand in REVERSE window order (each piece
    // still backwards itself, through copyWith): joined that
    // way they play the whole window backwards with the cut
    // pieces left out — the same cut, in the direction the
    // clip plays. (The id-keeping piece lands last in that
    // order; the selection follows the id, not the position,
    // so it survives just the same.)
    final ordered =
        clip.reversed ? newClips.reversed.toList() : newClips;
    return (ordered: ordered, cut: cut, tooSmall: tooSmall);
  }

  // Removes one clip from the timeline.
  void deleteClip(String clipId) {
    final clips = _project.clips.where((c) => c.id != clipId).toList();
    if (clips.length == _project.clips.length) return;
    _commit(_project.copyWith(clips: clips));
    if (_selectedClipId == clipId) {
      _selectedClipId = clips.isEmpty ? null : clips.last.id;
      // The selection moved: the split point belonged to the
      // deleted clip, so it falls back to the middle.
      _splitOffset = null;
    }
    notifyListeners();
  }

  // Copies one clip (wave 61): inserts an exact duplicate of
  // it IMMEDIATELY AFTER it on the timeline — same source,
  // same window, every edit fact it carries (speed and curve,
  // effect and amount, Voice Fix, backwards, freeze, fades,
  // ignored) — under a FRESH id minted the splitClip way, so
  // selection, undo and the builder can tell the two apart
  // like any two clips. One commit = one undo step: one Undo
  // takes the copy back off and restores the project
  // byte-for-byte.
  //
  // The SELECTION dealing follows the selection's own habits:
  // copying the SELECTED clip moves the selection onto the
  // copy — the user just made a new clip and is now working
  // on it (the mirror of deleteClip, where the selection
  // moves because the old clip went away; here it moves
  // because the new one is the point of the tap). Copying a
  // clip that is NOT selected leaves the selection where it
  // stands. And the SPLIT POINT stays with the ORIGINAL
  // clip: it is a stored position inside one clip's used
  // part, so it never rides onto the copy — when the copied
  // clip was the selected one, the selection's move retires
  // the point to the middle, exactly as splitClip's
  // selection move does; when it was not, the point stands
  // untouched against the clip it was set on.
  void copyClip(String clipId) {
    // Where the clip sits on the timeline (nothing to copy
    // without it — and no undo step is spent on the miss).
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    // The clip being copied.
    final clip = _project.clips[index];
    // The copy: every fact rides through copyWith; only the
    // id is new.
    final copy = clip.copyWith(id: 'clip-${_nextId++}');
    // The copy lands immediately after its original.
    final clips = [..._project.clips];
    clips.insert(index + 1, copy);
    // Whether the copied clip was the selected one decides
    // the selection dealing (see the header).
    final wasSelected = _selectedClipId == clipId;
    // One commit = one undo step for the whole copy.
    _commit(_project.copyWith(clips: clips));
    if (wasSelected) {
      // The selection moves onto the copy, and the split
      // point — a position inside the ORIGINAL clip's used
      // part — falls back to the middle (see the header).
      _selectedClipId = copy.id;
      _splitOffset = null;
    }
    notifyListeners();
  }

  // Inserts an already-built clip (wave 73) IMMEDIATELY
  // AFTER the clip named by [afterClipId] — the Person
  // Cutout bake's landing: the cutout is a NEW clip made
  // from the original's used window, and it belongs next
  // to the clip it came from, not at the timeline's end
  // (addClips' home) where the user would have to hunt for
  // it. The clip arrives fully built (the caller probed
  // its file and made it with makeClip, so its id is fresh
  // and its window is its whole file). One commit = one
  // undo step: one Undo takes the cutout back off and
  // restores the project byte-for-byte; the original clip
  // is never touched. The selection moves onto the new
  // clip — the user just made it and is now working on it
  // (copyClip's habit) — and the split point falls back
  // to the middle, as every selection move does. A miss
  // (the original left the timeline while its bake ran)
  // spends no undo step and lands nothing. The template
  // plan's slot fitting (addClips' _fitToSlot) does NOT
  // apply here: a bake is not a template fill.
  void insertClipAfter(String afterClipId, Clip newClip) {
    // Where the original sits on the timeline (nothing to
    // land after without it — and no undo step is spent
    // on the miss).
    final index = _project.clips.indexWhere((c) => c.id == afterClipId);
    if (index < 0) return;
    // The new clip lands immediately after its original.
    final clips = [..._project.clips];
    clips.insert(index + 1, newClip);
    // One commit = one undo step for the whole landing.
    _commit(_project.copyWith(clips: clips));
    // The selection moves onto the new clip (see the
    // header), and its split point starts at the middle.
    _selectedClipId = newClip.id;
    _splitOffset = null;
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

  // Remembers the file name the user chose for this project's
  // main export (the Export panel's File name field, wave 69).
  //
  // Deliberately NOT an undo step: a file name is export
  // furniture, not an edit — undoing a trim must never reach
  // back and rename the next export, and typing a name must
  // never flood the undo history with one step per letter.
  // The project IS replaced and the auto-save DOES hear about
  // it (the _notifyProjectChanged call), so the name is still
  // there when the project is opened again — which is the
  // whole point of remembering it. An unchanged name is a
  // no-op, so a field echoing its own seed costs nothing.
  void setExportName(String name) {
    // Nothing changed: no replacement, no save, no rebuild.
    if (name == _project.exportName) return;
    _project = _project.copyWith(exportName: name);
    notifyListeners();
    // The auto-save hears about it, exactly like a commit —
    // only the undo history is skipped (see the note above).
    _notifyProjectChanged();
  }

  // Changes what fills the canvas space a clip does not cover
  // (black / the clip itself blurred / a flat colour — the Size
  // panel's Background row). One undo step, like every settings
  // change here.
  void setBackground(BackgroundSettings background) {
    _commit(_project.copyWith(background: background));
  }

  // Changes the playback speed of one clip. Only the speeds the Speed
  // tool offers are accepted (Clip.allowedSpeeds); anything else is
  // ignored, so a clip's speed is always one the export engine and the
  // UI both understand. The clip's used duration follows automatically
  // — it is derived from the speed in Clip.effectiveDuration.
  // Picking a plain speed also clears any speed curve on the clip,
  // in the same undo step: the two are mutually exclusive, and the
  // tap that chooses one must retire the other.
  void setSpeed(String clipId, double speed) {
    if (!Clip.allowedSpeeds.contains(speed)) return;
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    final clips = [..._project.clips];
    clips[index] =
        clips[index].copyWith(speed: speed, speedCurve: SpeedCurve.none);
    _commit(_project.copyWith(clips: clips));
  }

  // Chooses the speed curve of one clip (the Speed panel's Curves
  // row). The clip's constant speed is left parked, untouched:
  // while the curve is chosen it replaces the speed everywhere,
  // and choosing SpeedCurve.none hands the clip back to exactly
  // the speed it had. The clip's used duration follows
  // automatically — it is the pieces' sum in
  // Clip.effectiveDuration.
  // Choosing a real curve also retires Play backwards in the
  // same step: the two are mutually exclusive (see
  // Clip.reversed). Choosing None is not choosing a curve — a
  // backwards clip keeps its flag.
  void setSpeedCurve(String clipId, SpeedCurve curve) {
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    final clips = [..._project.clips];
    clips[index] = curve == SpeedCurve.none
        ? clips[index].copyWith(speedCurve: curve)
        : clips[index].copyWith(speedCurve: curve, reversed: false);
    _commit(_project.copyWith(clips: clips));
  }

  // Chooses the project's filter preset (None / Bright Clean / Vivid /
  // ...). The grade slot holds ONE source, so choosing a preset also
  // clears any loaded LUT. The slider adjustments are left exactly
  // as they are.
  void setFilterPreset(VideoFilterPreset preset) {
    _commit(
      _project.copyWith(
        filter: _project.filter.copyWith(preset: preset, clearLut: true),
      ),
    );
  }

  // Loads an imported .cube LUT as the project's grade (the Filters
  // panel's "Add LUT" flow, after the importer has copied the file
  // into the app's own storage). [path] is the STORED file's path,
  // [name] its display name for the panel tile. The grade slot
  // holds one source, so the preset goes back to none in the same
  // step; the intensity and the slider adjustments are left exactly
  // as they are — the intensity doses the LUT just as it dosed the
  // preset it replaces.
  void setFilterLut(String path, String name) {
    _commit(
      _project.copyWith(
        filter: _project.filter.copyWith(
          preset: VideoFilterPreset.none,
          lutPath: path,
          lutName: name,
        ),
      ),
    );
  }

  // Clears the filter grade entirely — the Filters panel's "None"
  // tile: the preset goes back to none, any loaded LUT is removed,
  // AND the intensity goes back to full, in ONE undo step (the
  // three are one gesture to the user). The hand adjustments stay —
  // they are separate controls with their own Reset.
  void clearFilterPreset() {
    _commit(
      _project.copyWith(
        filter: _project.filter.copyWith(
          preset: VideoFilterPreset.none,
          intensity: 1,
          clearLut: true,
        ),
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

  // Sets the Character dose (0.0–1.0; the panel shows it as a
  // percentage): how much of the fixed fade + contrast-tilt +
  // grain bundle rides inside the graded branch. The value is
  // clamped to that range, like the intensity. The grade source
  // and the intensity are left exactly as they are — Character is
  // its own axis, and it works even with no grade chosen (the
  // bundle alone then forms the branch).
  void setFilterCharacter(double character) {
    _commit(
      _project.copyWith(
        filter: _project.filter
            .copyWith(character: character.clamp(0.0, 1.0).toDouble()),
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
    double? highlights,
    double? shadows,
    double? sharpen,
    double? warmth,
    double? tint,
    int? blackPoint,
    int? midtones,
    int? whitePoint,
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
          highlights: highlights?.clamp(
            FilterSettings.highlightsMin,
            FilterSettings.highlightsMax,
          ).toDouble(),
          shadows: shadows?.clamp(
            FilterSettings.shadowsMin,
            FilterSettings.shadowsMax,
          ).toDouble(),
          sharpen: sharpen?.clamp(
            FilterSettings.sharpenMin,
            FilterSettings.sharpenMax,
          ).toDouble(),
          warmth: warmth?.clamp(
            FilterSettings.warmthMin,
            FilterSettings.warmthMax,
          ).toDouble(),
          tint: tint?.clamp(
            FilterSettings.tintMin,
            FilterSettings.tintMax,
          ).toDouble(),
          // The Levels trio is stored in whole numbers, so the
          // clamp lands on an int (the Fix denoise dose's habit).
          blackPoint: blackPoint?.clamp(
            FilterSettings.blackPointMin,
            FilterSettings.blackPointMax,
          ),
          midtones: midtones?.clamp(
            FilterSettings.midtonesMin,
            FilterSettings.midtonesMax,
          ),
          whitePoint: whitePoint?.clamp(
            FilterSettings.whitePointMin,
            FilterSettings.whitePointMax,
          ),
        ),
      ),
    );
  }

  // Puts the eleven adjustment sliders back to neutral (brightness 0,
  // contrast 1, saturation 1, highlights 0, shadows 0, sharpen 0,
  // warmth 0, tint 0, and the Levels trio at 0). The chosen grade
  // (preset or LUT) and its intensity stay — Reset is about the
  // hand adjustments, not the one-tap grade.
  void resetFilterAdjustments() {
    _commit(
      _project.copyWith(
        filter: _project.filter.copyWith(
          brightness: 0,
          contrast: 1,
          saturation: 1,
          highlights: 0,
          shadows: 0,
          sharpen: 0,
          warmth: 0,
          tint: 0,
          blackPoint: 0,
          midtones: 0,
          whitePoint: 0,
        ),
      ),
    );
  }

  // Applies a WHOLE colour look at once — the My Looks shelf's
  // tap: the grade source (preset or LUT), the intensity, the
  // Character dose and all eleven adjustments land together, in
  // ONE undo step, because to the user it is one gesture (the
  // Title Styles tiles' habit). The value is stored exactly as
  // given: a saved look was clamped when its parts were set, and
  // the panel sliders clamp what they show regardless.
  void setFilter(FilterSettings filter) {
    _commit(_project.copyWith(filter: filter));
  }

  // Sets the project's whole Fix shelf at once (the Filters
  // panel's Fix section: the denoise slider's drag-end and the
  // two switches each land here) — one undo step per change,
  // because to the user each is one gesture. The value is stored
  // CLAMPED, so the stored fix is always one the panel's slider
  // can show and the chains can speak (the setFilterAdjustments
  // habit).
  void setFix(FixSettings fix) {
    _commit(_project.copyWith(fix: fix.clamped()));
  }

  // Ignores or restores one clip (the Trim panel's toggle). An
  // ignored clip stays on the timeline but leaves the export and
  // the total length; restoring brings it back exactly as it was.
  // Setting the state the clip already has is a no-op — no undo
  // step is spent on it.
  void setClipIgnored(String clipId, bool ignored) {
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    if (_project.clips[index].ignored == ignored) return;
    final clips = [..._project.clips];
    clips[index] = clips[index].copyWith(ignored: ignored);
    _commit(_project.copyWith(clips: clips));
  }

  // Plays one clip backwards, or forwards again (the Trim
  // panel's Play backwards switch). One undo step per flip, the
  // Ignore habit. Two refusals spend no step at all: setting
  // the state the clip already has, and turning backwards ON
  // for a clip whose used window is longer than the reverse
  // cap (Clip.maxReversedLength) — the panel disables the
  // switch there and prints the cap in plain words, so this
  // refusal is the state's own backstop, never a surprise the
  // user meets first. Turning backwards ON also retires any
  // speed curve in the same step: the two are mutually
  // exclusive (see Clip.reversed). An ignored clip may carry
  // the flag — it is moot while the clip is out of the export,
  // and restoring the clip brings the backwards play with it.
  void setClipReversed(String clipId, bool reversed) {
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    final clip = _project.clips[index];
    if (clip.reversed == reversed) return;
    if (reversed && clip.trimLength > Clip.maxReversedLength) return;
    final clips = [..._project.clips];
    clips[index] = reversed
        ? clip.copyWith(reversed: true, speedCurve: SpeedCurve.none)
        : clip.copyWith(reversed: false);
    _commit(_project.copyWith(clips: clips));
  }

  // Sets one clip's freeze: how long its last played picture
  // holds at its end (the Trim panel's Freeze the ending
  // chips). One undo step per change — the Ignore habit.
  // Only the panel's offered lengths (Clip.freezeChoices)
  // are accepted: anything else is ignored, so a stored
  // freeze is always one the chips can show selected (the
  // setSpeed habit with allowedSpeeds). Setting the length
  // the clip already has spends no step at all. An ignored
  // clip may carry a freeze — it is moot while the clip is
  // out of the export, and restoring the clip brings the
  // freeze with it (the Play backwards habit).
  void setClipFreeze(String clipId, Duration freeze) {
    // Refuse a length the panel never offered.
    if (!Clip.freezeChoices.contains(freeze)) return;
    // Where the clip sits on the timeline (nothing to set
    // without it).
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    // The clip being frozen.
    final clip = _project.clips[index];
    // Nothing to change (spends no undo step).
    if (clip.freezeDuration == freeze) return;
    // The clips with this one carrying its new freeze.
    final clips = [..._project.clips];
    clips[index] = clip.copyWith(freezeDuration: freeze);
    // One commit = one undo step.
    _commit(_project.copyWith(clips: clips));
  }

  // Sets one clip's facecam box (wave 67): where the
  // streamer's camera sits in this clip's frame, steering
  // the next Clipper Layout bake (engine/layout_service
  // .dart). One undo step per change — the Ignore habit.
  // The box is pinned inside the frame as it is stored
  // (FacecamBox.clamped), so no caller — the sheet's drag,
  // a test, a future tool — can store a box the bake would
  // have to guess at. Setting the box the clip already has
  // spends no step at all. The box is a SETTING, not an
  // edit: it changes no file and no duration, and it rides
  // through a bake untouched (see Clip.facecamBox).
  void setClipFacecamBox(String clipId, FacecamBox box) {
    // Where the clip sits on the timeline (nothing to set
    // without it).
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    // The clip being boxed.
    final clip = _project.clips[index];
    // The box as it will be stored: pinned inside the frame.
    final pinned = box.clamped();
    // Nothing to change (spends no undo step). (Field by
    // field: the box has no value equality, like the other
    // models here.)
    if (clip.facecamBox.x == pinned.x &&
        clip.facecamBox.y == pinned.y &&
        clip.facecamBox.w == pinned.w &&
        clip.facecamBox.h == pinned.h) {
      return;
    }
    // The clips with this one carrying its new box.
    final clips = [..._project.clips];
    clips[index] = clip.copyWith(facecamBox: pinned);
    // One commit = one undo step.
    _commit(_project.copyWith(clips: clips));
  }

  // Sets one clip's sound fade IN: how long its own sound
  // takes to rise from silence at its start (the Audio
  // panel's Sound Fades chips). One undo step per change —
  // the Ignore habit. Only the panel's offered lengths
  // (Clip.fadeChoices) are accepted: anything else is
  // ignored, so a stored fade is always one the chips can
  // show selected (the setClipFreeze habit). Setting the
  // length the clip already has spends no step at all. An
  // ignored clip — or one whose file has no sound — may
  // carry a fade: it is moot while it cannot be heard, and
  // restoring the clip (or swapping in a file with sound)
  // brings the fade with it (the Play backwards habit).
  void setClipFadeIn(String clipId, Duration fade) {
    // Refuse a length the panel never offered.
    if (!Clip.fadeChoices.contains(fade)) return;
    // Where the clip sits on the timeline (nothing to set
    // without it).
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    // The clip being faded.
    final clip = _project.clips[index];
    // Nothing to change (spends no undo step).
    if (clip.fadeInDuration == fade) return;
    // The clips with this one carrying its new fade in.
    final clips = [..._project.clips];
    clips[index] = clip.copyWith(fadeInDuration: fade);
    // One commit = one undo step.
    _commit(_project.copyWith(clips: clips));
  }

  // Sets one clip's sound fade OUT: how long its own sound
  // takes to settle back to silence at its end (the Audio
  // panel's Sound Fades chips). [setClipFadeIn]'s twin —
  // same offered lengths, same one-step habit, same
  // no-step no-op.
  void setClipFadeOut(String clipId, Duration fade) {
    // Refuse a length the panel never offered.
    if (!Clip.fadeChoices.contains(fade)) return;
    // Where the clip sits on the timeline (nothing to set
    // without it).
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    // The clip being faded.
    final clip = _project.clips[index];
    // Nothing to change (spends no undo step).
    if (clip.fadeOutDuration == fade) return;
    // The clips with this one carrying its new fade out.
    final clips = [..._project.clips];
    clips[index] = clip.copyWith(fadeOutDuration: fade);
    // One commit = one undo step.
    _commit(_project.copyWith(clips: clips));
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

  // Sets how STRONGLY one clip's effect is applied (the Effects
  // panel's Amount slider: 0–100, 100 = full strength). Per-clip,
  // like the effect itself. The incoming amount is pinned to the
  // slider's range first, so a stored amount is always one the
  // slider can show. Setting the amount the clip already has is
  // a no-op — no undo step is spent on it (the Voice Fix habit;
  // a drag that ends where it started must not cost an undo).
  void setEffectAmount(String clipId, int amount) {
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    // The amount as it would be stored (pinned to 0–100).
    final stored = amount.clamp(0, 100).toInt();
    if (_project.clips[index].effectAmount == stored) return;
    final clips = [..._project.clips];
    clips[index] = clips[index].copyWith(effectAmount: stored);
    _commit(_project.copyWith(clips: clips));
  }

  // Sets the Voice Fix of one clip (the Audio panel's Voice Fix
  // section). Per-clip, like the effect: the rest of the timeline
  // keeps its own fixes. The incoming fix is clamped into its
  // ranges first, so a stored fix is always one the panel's
  // sliders can show. Setting the fix the clip already has is a
  // no-op — no undo step is spent on it (the Ignore toggle's
  // habit; the panel's preset chips rely on it when the user taps
  // the already-chosen preset again).
  void setAudioFix(String clipId, AudioFix fix) {
    final index = _project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return;
    // The fix as it would be stored (values pinned to their ranges).
    final stored = fix.clamped();
    if (_project.clips[index].audioFix == stored) return;
    final clips = [..._project.clips];
    clips[index] = clips[index].copyWith(audioFix: stored);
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

  // Replaces the project's logo placement (on/off + corner +
  // size + opacity — models/logo_settings.dart). The placement
  // is pinned to its ranges on the way in, so no caller can
  // store a size or opacity the export would have to guess at.
  // The logo FILE is not set here: it lives in the My Brand kit
  // (storage/brand_store.dart), one logo for every project.
  void setLogo(LogoSettings logo) {
    _commit(_project.copyWith(logo: logo.clamped()));
  }

  // Replaces the project's picture-in-picture overlay (file +
  // on/off + spot + size + opacity + its window on the timeline
  // — models/overlay_settings.dart). The settings are pinned to
  // their ranges on the way in, so no caller can store a size,
  // opacity or window the export would have to guess at.
  void setOverlay(OverlaySettings overlay) {
    _commit(_project.copyWith(overlay: overlay.clamped()));
  }

  // Replaces the project's manual captions (the on/off switch,
  // the hand-typed lines and their shared style — models/
  // captions.dart). The lines are stored SORTED by start, the
  // settings' invariant, so the panel, the export and the .srt
  // sidecar all read the same order whatever order the lines
  // were edited in.
  void setCaptions(CaptionSettings captions) {
    _commit(_project.copyWith(captions: captions.sorted()));
  }

  // Chooses the project's background music file. [name] is the
  // display name the Audio panel shows (usually the file's name).
  // [fromVideo] says the file is a video whose SOUND alone is the
  // music (wave 54) — the panel words its row from the fact; the
  // export reads the file's audio stream either way. Picking a
  // file always replaces the previous pick, kind included. The
  // volume and the mute choice are left exactly as they are.
  void setMusic(String path, String name, {bool fromVideo = false}) {
    _commit(
      _project.copyWith(
        audio: _project.audio.copyWith(
          musicPath: path,
          musicName: name,
          musicFromVideo: fromVideo,
        ),
      ),
    );
  }

  // Places ONE sound effect on the project at [at] (export
  // time — the playhead moment the Audio panel hands in): the
  // file at [path] (the placement's own copy, made by the
  // sound service before this call), known by [name], running
  // [duration]. The start is pinned into the project as it
  // stands (never before its first frame, never past its
  // end), the list stays sorted by start time, and the whole
  // placement is ONE undo step (the _commit habit). Answers
  // the placement as stored, so the caller can speak about
  // exactly what landed ("Whoosh added at 0:12.").
  PlacedSound addSound({
    required String path,
    required String name,
    required Duration at,
    required Duration duration,
  }) {
    // The start, pinned into the project: a playhead read a
    // hair past the end (a paused-at-the-last-frame player)
    // still lands the sound at the end, not beyond it.
    var start = at;
    if (start < Duration.zero) start = Duration.zero;
    if (start > _project.totalDuration) start = _project.totalDuration;
    // The placement itself, with a fresh id from the same
    // counter the clips use (ids only need to be unique).
    final sound = PlacedSound(
      id: 'sound-${_nextId++}',
      path: path,
      name: name,
      at: start,
      duration: duration,
    );
    // The list with the new sound, kept in start order (the
    // panel lists them in the order they will be heard).
    final sounds = [..._project.sounds, sound]
      ..sort((a, b) => a.at.compareTo(b.at));
    _commit(_project.copyWith(sounds: sounds));
    return sound;
  }

  // Places SEVERAL sounds on the project at once — the
  // Auto SFX review's Apply (wave 76): each entry is one
  // placement (its own file copy, made by the sound
  // service before this call, its name, its timeline
  // moment, its length), and the WHOLE batch lands as
  // ONE undo step, so one Undo takes back exactly what
  // one Apply placed — never a drip of single-sound
  // steps the user must unwind one by one. Starts are
  // pinned into the project like addSound's, the merged
  // list stays sorted by start time, and an empty batch
  // commits nothing (no phantom undo step). Answers the
  // placements as stored, in start order.
  List<PlacedSound> addSounds(
    List<({String path, String name, Duration at, Duration duration})>
        entries,
  ) {
    // Nothing to place: no commit, no phantom undo step.
    if (entries.isEmpty) return const [];
    // The batch's placements: each start pinned into
    // the project as it stands (addSound's own pinning),
    // each with a fresh id from the clips' counter.
    final placed = <PlacedSound>[];
    for (final entry in entries) {
      // The start, pinned: never before the first frame,
      // never past the end.
      var start = entry.at;
      if (start < Duration.zero) start = Duration.zero;
      if (start > _project.totalDuration) start = _project.totalDuration;
      placed.add(
        PlacedSound(
          id: 'sound-${_nextId++}',
          path: entry.path,
          name: entry.name,
          at: start,
          duration: entry.duration,
        ),
      );
    }
    // The project's sounds with the batch folded in,
    // kept in start order (the panel lists them in the
    // order they will be heard).
    final sounds = [..._project.sounds, ...placed]
      ..sort((a, b) => a.at.compareTo(b.at));
    // ONE commit: the whole batch is one undo step.
    _commit(_project.copyWith(sounds: sounds));
    // The batch as stored, in the order it will be heard.
    placed.sort((a, b) => a.at.compareTo(b.at));
    return placed;
  }

  // Removes the placed sound with [soundId] — one undo step,
  // like its adding. The sound's file copy is NOT deleted:
  // undo may bring the placement back, and an orphaned copy
  // in the placed folder is harmless (the Layout bake's
  // leftover rule). An unknown id changes nothing.
  void removeSound(String soundId) {
    // Nothing to remove: no commit, no phantom undo step.
    if (!_project.sounds.any((sound) => sound.id == soundId)) return;
    _commit(
      _project.copyWith(
        sounds: [
          for (final sound in _project.sounds)
            if (sound.id != soundId) sound,
        ],
      ),
    );
  }

  // Places ONE animated sticker on the project (wave 78):
  // the sticker the spec describes, drawn into the file at
  // [renderPath] (the placement's own copy, made by the
  // sticker service before this call), appearing at [at]
  // (export time — the playhead moment the sheet hands in)
  // for [duration], centred on [position]'s spot at
  // [sizePercent] of the frame's width. The start is pinned
  // into the project as it stands and the length is pinned
  // to a half-second floor (a shorter sticker would be a
  // blink, not a sticker), the list stays sorted by start
  // time, and the whole placement is ONE undo step (the
  // _commit habit). Answers the placement as stored, so
  // the caller can speak about exactly what landed.
  PlacedSticker addAnimatedSticker({
    required AnimatedStickerSpec spec,
    required String renderPath,
    required Duration at,
    Duration duration = PlacedSticker.defaultDuration,
    StickerPositionPreset position = StickerPositionPreset.center,
    double? freeX,
    double? freeY,
    int sizePercent = PlacedSticker.defaultSizePercent,
  }) {
    // The start, pinned into the project: a playhead read
    // a hair past the end still lands the sticker at the
    // end, not beyond it (addSound's own pinning).
    var start = at;
    if (start < Duration.zero) start = Duration.zero;
    if (start > _project.totalDuration) start = _project.totalDuration;
    // The length, floored at half a second (see the note
    // above).
    var length = duration;
    if (length < const Duration(milliseconds: 500)) {
      length = const Duration(milliseconds: 500);
    }
    // A dragged free centre, pinned into the frame's safe
    // margin like an update's (see updateAnimatedSticker):
    // the centre may roam, never off an edge.
    double? pinCentre(double? value) =>
        value?.clamp(0.05, 0.95).toDouble();
    // The placement itself, with a fresh id from the same
    // counter the clips and sounds use.
    final sticker = PlacedSticker(
      id: 'animsticker-${_nextId++}',
      spec: spec,
      renderPath: renderPath,
      at: start,
      duration: length,
      position: position,
      freeX: pinCentre(freeX),
      freeY: pinCentre(freeY),
      sizePercent: sizePercent
          .clamp(
            PlacedSticker.minSizePercent,
            PlacedSticker.maxSizePercent,
          )
          .toInt(),
    );
    // The list with the new sticker, kept in start order
    // (the sheet lists them in the order they will appear).
    final stickers = [..._project.animatedStickers, sticker]
      ..sort((a, b) => a.at.compareTo(b.at));
    _commit(_project.copyWith(animatedStickers: stickers));
    return sticker;
  }

  // Removes the placed animated sticker with [stickerId] —
  // one undo step, like its adding. The sticker's file copy
  // is NOT deleted: undo may bring the placement back, and
  // an orphaned copy in the placed folder is harmless (the
  // placed sounds' rule). An unknown id changes nothing.
  void removeAnimatedSticker(String stickerId) {
    // Nothing to remove: no commit, no phantom undo step.
    if (!_project.animatedStickers
        .any((sticker) => sticker.id == stickerId)) {
      return;
    }
    _commit(
      _project.copyWith(
        animatedStickers: [
          for (final sticker in _project.animatedStickers)
            if (sticker.id != stickerId) sticker,
        ],
      ),
    );
  }

  // Replaces the placed animated sticker that shares
  // [updated]'s id with [updated] itself — the sheet's one
  // call for every placement edit (a drag's landing, a
  // preset tap, a size or length change), so each edit is
  // exactly ONE undo step. The stored facts are re-pinned
  // on the way in (the start into the project, the length
  // to its floor, the size into its range, a free centre
  // into the frame's safe margin), the list stays sorted
  // by start time, and an unknown id changes nothing.
  void updateAnimatedSticker(PlacedSticker updated) {
    // Nothing to update: no commit, no phantom undo step.
    if (!_project.animatedStickers
        .any((sticker) => sticker.id == updated.id)) {
      return;
    }
    // The start, pinned into the project as it stands.
    var start = updated.at;
    if (start < Duration.zero) start = Duration.zero;
    if (start > _project.totalDuration) start = _project.totalDuration;
    // The length, floored like a fresh placement's.
    var length = updated.duration;
    if (length < const Duration(milliseconds: 500)) {
      length = const Duration(milliseconds: 500);
    }
    // A free centre, pinned into the frame's safe margin:
    // the sticker's centre may roam, but never so far that
    // the sticker could be lost off an edge.
    double? pinCentre(double? value) =>
        value?.clamp(0.05, 0.95).toDouble();
    // The placement as stored.
    final stored = updated.copyWith(
      at: start,
      duration: length,
      sizePercent: updated.sizePercent
          .clamp(
            PlacedSticker.minSizePercent,
            PlacedSticker.maxSizePercent,
          )
          .toInt(),
      freeX: pinCentre(updated.freeX),
      freeY: pinCentre(updated.freeY),
    );
    // The list with the edit folded in, kept in start
    // order (a moved start re-sorts its row).
    final stickers = [
      for (final sticker in _project.animatedStickers)
        if (sticker.id == stored.id) stored else sticker,
    ]..sort((a, b) => a.at.compareTo(b.at));
    _commit(_project.copyWith(animatedStickers: stickers));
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

  // Sets how hard the music dips under the clips' own sound in the
  // export (off / weak / medium / strong). Stored even before a
  // music file is picked, like the fades.
  void setDucking(DuckingStrength strength) {
    _commit(
      _project.copyWith(
        audio: _project.audio.copyWith(ducking: strength),
      ),
    );
  }

  // Adds one volume-envelope point for the music: at [at] into the
  // finished video the music plays at [level] (clamped to 0.0–1.0).
  // A point added at the same time as an existing one REPLACES it —
  // one moment has one level. The stored list stays sorted by time,
  // which is the order the Audio panel lists the points in.
  void addEnvelopePoint(Duration at, double level) {
    // The points without any at this moment, plus the new one.
    final points = [
      for (final point in _project.audio.envelope)
        if (point.at != at) point,
      EnvelopePoint(
        at: at,
        level: level.clamp(0.0, 1.0).toDouble(),
      ),
    ]..sort((a, b) => a.at.compareTo(b.at));
    _commit(
      _project.copyWith(
        audio: _project.audio.copyWith(envelope: points),
      ),
    );
  }

  // Removes the envelope point at [index] in the (time-sorted)
  // stored list — the index the Audio panel's list shows.
  void removeEnvelopePoint(int index) {
    final points = [..._project.audio.envelope]..removeAt(index);
    _commit(
      _project.copyWith(
        audio: _project.audio.copyWith(envelope: points),
      ),
    );
  }

  // Sets the curve of the envelope point at [index] (in the
  // time-sorted stored list — the index the Audio panel's list
  // shows): the shape of the segment FROM that point to the next
  // one. The point's time and level do not move.
  void setEnvelopePointCurve(int index, EnvelopeCurve curve) {
    final points = [..._project.audio.envelope];
    points[index] = points[index].copyWith(curve: curve);
    _commit(
      _project.copyWith(
        audio: _project.audio.copyWith(envelope: points),
      ),
    );
  }

  // Applies a one-tap envelope shape (the Audio panel's chips):
  // the whole envelope is replaced by the preset's points over
  // the project's current length, as ONE undo step. On an empty
  // project there is no length to shape over, so nothing happens
  // (and no undo step is spent on it).
  void applyEnvelopePreset(EnvelopePreset preset) {
    final points = preset.pointsFor(_project.totalDuration);
    if (points.isEmpty) return;
    _commit(
      _project.copyWith(
        audio: _project.audio.copyWith(envelope: points),
      ),
    );
  }

  // Switches the export's loudness even-out on or off: on, the
  // finished audio is normalised to the social platforms' level
  // (-14 LUFS) by the builder's loudnorm step. An export choice,
  // stored on the project beside the quality it sits next to in
  // the Quality panel.
  void setEvenOutLoudness(bool on) {
    _commit(_project.copyWith(evenOutLoudness: on));
  }

  // Applies the one-tap Polish recipe (wave 50 — the recipe
  // itself lives in models/polish_recipe.dart) as ONE undo
  // step: the recipe's look, its flicker fix and the loudness
  // even-out are composed from the project's CURRENT settings
  // (the parts the recipe does not name are carried over
  // untouched) and land together in a single _commit, because
  // to the user the tap is one gesture — one Undo takes the
  // whole polish back (the setFilter habit, widened to the
  // three shelves the recipe touches). The fix is stored
  // CLAMPED, like setFix stores it.
  void applyPolish() {
    _commit(
      _project.copyWith(
        filter: PolishRecipe.filterFor(_project.filter),
        fix: PolishRecipe.fixFor(_project.fix).clamped(),
        evenOutLoudness: PolishRecipe.evenOutLoudness,
      ),
    );
  }

  // Applies one saved setup (wave 51 — My Setups, the bundle
  // in models/saved_setup.dart) as ONE undo step: every slot
  // the setup holds lands together in a single _commit,
  // because to the user the tap is one gesture (the
  // applyPolish habit). What the setup does NOT hold never
  // moves: the clips, the title's words and its unheld
  // fields, the caption lines and their switch, the music
  // file and its levels, the overlay, the logo, the
  // background, the canvas and quality all stay exactly as
  // this project has them. Two slots land by MERGE, because
  // the setup holds only part of them: the title keeps its
  // own words (and effect, timing, letter spacing, capitals
  // and motion) and takes the setup's style fields; the
  // captions keep their own switch and lines and take the
  // setup's style. The look lands through the setup's
  // filterToApply, so a LUT the setup only names is cleared,
  // never pointed at (the caller names that gap — see
  // SavedSetup.gapNote). The fix is stored CLAMPED, like
  // setFix stores it.
  void applySetup(SavedSetup setup) {
    // The setup's title style, merged into this project's own
    // title below.
    final style = setup.titleStyle;
    _commit(
      _project.copyWith(
        filter: setup.filterToApply,
        fix: setup.fix.clamped(),
        transition: setup.transition,
        evenOutLoudness: setup.evenOutLoudness,
        // Only the ducking strength travels in the audio
        // settings; the file and its levels stay this
        // project's own (the copyWith leaves them untouched).
        audio: _project.audio.copyWith(ducking: setup.ducking),
        title: _project.title.copyWith(
          style: style.style,
          position: style.position,
          size: style.size,
          color: style.color,
          // The colour is the pair (built-in choice, custom
          // brand colour): a setup whose colour is a built-in
          // clears any custom colour this title carries, and
          // one with a custom colour sets it.
          customArgb: style.customArgb,
          clearCustomArgb: style.customArgb == null,
          animation: style.animation,
          bend: style.bend,
        ),
        sticker: setup.sticker,
        captions: _project.captions.copyWith(style: setup.captionStyle),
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

  // Replaces the whole project at once — a Takes restore
  // landing in the open editor (wave 48). This mirrors how a
  // wholesale replacement has always reached the editor: a
  // structural template's fill and a project package's import
  // both hand the shell a finished project that arrives as a
  // FRESH EditorState over it (the constructor's
  // initialProject), whose undo and redo stacks are empty, whose
  // selection is nothing, and whose clip numbering continues
  // past the project's own ids. A restore does exactly that, in
  // place: swap the value, clear both stacks (the edits from
  // before the restore belong to a project that is no longer
  // standing — the restore's own safety net is the "Before
  // going back" take the library kept, not Undo), clear the
  // selection and the split point, continue the clip numbering,
  // then notify and tell the auto-save, as an undo does.
  void replaceProject(Project next) {
    _project = next;
    _history.clear();
    _redoStack.clear();
    _selectedClipId = null;
    // The split point belonged to a clip of the project that
    // was replaced; the new project's clips start from their
    // middles, like a fresh selection's.
    _splitOffset = null;
    _continueClipNumbering();
    notifyListeners();
    // The auto-save must store the restored project, not the
    // one that was replaced.
    _notifyProjectChanged();
  }
}
