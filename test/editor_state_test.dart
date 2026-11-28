// editor_state_test.dart — unit tests for every editing operation the
// user can perform: add, trim, split, delete, reorder and undo.
// These run against EditorState directly (no UI, no files), using clips
// built from fake paths — the state never touches the files themselves.

import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Helper: a state pre-loaded with three 10-second clips (a, b, c).
  EditorState loadedState() {
    final state = EditorState();
    state.addClips([
      state.makeClip(
          sourcePath: '/fake/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: const Duration(seconds: 10)),
      state.makeClip(
          sourcePath: '/fake/b.mp4',
          fileName: 'b.mp4',
          sourceDuration: const Duration(seconds: 10)),
      state.makeClip(
          sourcePath: '/fake/c.mp4',
          fileName: 'c.mp4',
          sourceDuration: const Duration(seconds: 10)),
    ]);
    return state;
  }

  test('addClips appends and selects the first added clip', () {
    final state = loadedState();
    expect(state.project.clips.length, 3);
    expect(state.project.totalDuration, const Duration(seconds: 30));
    expect(state.selectedClip?.fileName, 'a.mp4');
  });

  test('setTrim changes the used window and the total duration', () {
    final state = loadedState();
    final a = state.project.clips[0];
    state.setTrim(a.id,
        trimStart: const Duration(seconds: 2),
        trimEnd: const Duration(seconds: 5));
    expect(state.project.clips[0].effectiveDuration,
        const Duration(seconds: 3));
    expect(state.project.totalDuration, const Duration(seconds: 23));
  });

  test('setTrim clamps to the source and keeps a minimum length', () {
    final state = loadedState();
    final a = state.project.clips[0];
    // Asking for start == end must still leave a small usable clip.
    state.setTrim(a.id,
        trimStart: const Duration(seconds: 5),
        trimEnd: const Duration(seconds: 5));
    final trimmed = state.project.clips[0];
    expect(trimmed.effectiveDuration,
        greaterThanOrEqualTo(const Duration(milliseconds: 100)));
    expect(trimmed.trimStart, greaterThanOrEqualTo(Duration.zero));
    expect(trimmed.trimEnd,
        lessThanOrEqualTo(const Duration(seconds: 10)));
  });

  test('splitClip makes two clips with the same total length', () {
    final state = loadedState();
    final b = state.project.clips[1];
    state.splitClip(b.id, const Duration(seconds: 4));
    expect(state.project.clips.length, 4);
    expect(state.project.clips[1].effectiveDuration,
        const Duration(seconds: 4));
    expect(state.project.clips[2].effectiveDuration,
        const Duration(seconds: 6));
    expect(state.project.totalDuration, const Duration(seconds: 30));
    // The second half becomes the selection so the user can keep editing.
    expect(state.selectedClip?.id, state.project.clips[2].id);
  });

  test('splitClip ignores offsets outside the used part', () {
    final state = loadedState();
    final b = state.project.clips[1];
    state.splitClip(b.id, Duration.zero);
    state.splitClip(b.id, const Duration(seconds: 10));
    expect(state.project.clips.length, 3);
  });

  test('deleteClip removes the clip and its duration', () {
    final state = loadedState();
    final b = state.project.clips[1];
    state.deleteClip(b.id);
    expect(state.project.clips.length, 2);
    expect(state.project.totalDuration, const Duration(seconds: 20));
    expect(state.project.clips.map((c) => c.fileName), ['a.mp4', 'c.mp4']);
  });

  test('moveClip reorders the timeline', () {
    final state = loadedState();
    state.moveClip(0, 2);
    expect(state.project.clips.map((c) => c.fileName),
        ['b.mp4', 'c.mp4', 'a.mp4']);
    state.moveClip(2, 0);
    expect(state.project.clips.map((c) => c.fileName),
        ['a.mp4', 'b.mp4', 'c.mp4']);
  });

  test('canvas and quality changes are stored on the project', () {
    final state = loadedState();
    state.setCanvas(CanvasPreset.square11);
    state.setQuality(ExportQuality.p720);
    expect(state.project.canvas, CanvasPreset.square11);
    expect(state.project.quality, ExportQuality.p720);
  });

  test('undo walks back through every edit, then stops', () {
    final state = EditorState();
    expect(state.canUndo, isFalse);
    state.undo(); // must be a safe no-op
    expect(state.project.clips, isEmpty);

    final state2 = loadedState();
    final b = state2.project.clips[1];
    state2.splitClip(b.id, const Duration(seconds: 4));
    expect(state2.project.clips.length, 4);

    state2.undo(); // undo the split
    expect(state2.project.clips.length, 3);
    expect(state2.project.totalDuration, const Duration(seconds: 30));

    state2.undo(); // undo the add
    expect(state2.project.clips, isEmpty);
    expect(state2.canUndo, isFalse);
  });
}
