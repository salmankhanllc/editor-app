// editor_state_test.dart — unit tests for every editing operation the
// user can perform: add, trim, split, delete, reorder and undo.
// These run against EditorState directly (no UI, no files), using clips
// built from fake paths — the state never touches the files themselves.

import 'package:editor/models/clip_effect.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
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

  test('setSpeed halves the used duration at 2x and doubles it at 0.5x',
      () {
    final state = loadedState();
    final a = state.project.clips[0];

    // 2x: the 10-second clip takes 5 seconds in the export.
    state.setSpeed(a.id, 2.0);
    expect(state.project.clips[0].speed, 2.0);
    expect(state.project.clips[0].effectiveDuration,
        const Duration(seconds: 5));
    // The trim window itself is untouched — still 10 source seconds.
    expect(state.project.clips[0].trimLength, const Duration(seconds: 10));
    expect(state.project.totalDuration, const Duration(seconds: 25));

    // 0.5x: the same clip takes 20 seconds in the export.
    state.setSpeed(a.id, 0.5);
    expect(state.project.clips[0].effectiveDuration,
        const Duration(seconds: 20));
    expect(state.project.totalDuration, const Duration(seconds: 40));

    // Back to normal speed restores the original durations.
    state.setSpeed(a.id, 1.0);
    expect(state.project.clips[0].effectiveDuration,
        const Duration(seconds: 10));
    expect(state.project.totalDuration, const Duration(seconds: 30));
  });

  test('setSpeed ignores speeds the Speed tool does not offer', () {
    final state = loadedState();
    final a = state.project.clips[0];
    state.setSpeed(a.id, 3.0);
    state.setSpeed(a.id, 0.75);
    expect(state.project.clips[0].speed, 1.0);
  });

  test('splitClip measures its offset in export time when sped up', () {
    final state = loadedState();
    final a = state.project.clips[0];
    state.setSpeed(a.id, 2.0); // 10 source seconds play in 5
    // Split 2 export-seconds in: the cut lands 4 seconds into the
    // source window, so the halves play for 2s and 3s.
    state.splitClip(a.id, const Duration(seconds: 2));
    expect(state.project.clips.length, 4);
    expect(state.project.clips[0].trimLength, const Duration(seconds: 4));
    expect(state.project.clips[0].effectiveDuration,
        const Duration(seconds: 2));
    expect(state.project.clips[1].effectiveDuration,
        const Duration(seconds: 3));
    // Both halves kept the speed, and the total is unchanged.
    expect(state.project.clips[1].speed, 2.0);
    expect(state.project.totalDuration, const Duration(seconds: 25));
  });

  test('filter preset is stored on the project and undone like any edit',
      () {
    final state = loadedState();
    expect(state.project.filter.preset, VideoFilterPreset.none);
    state.setFilterPreset(VideoFilterPreset.brightClean);
    expect(state.project.filter.preset, VideoFilterPreset.brightClean);
    state.undo();
    expect(state.project.filter.preset, VideoFilterPreset.none);
  });

  test('filter adjustments clamp to the slider ranges', () {
    final state = loadedState();
    state.setFilterAdjustments(
      brightness: 0.9, // past the 0.3 maximum
      contrast: 0.1, // below the 0.7 minimum
      saturation: 7, // past the 2 maximum
    );
    final look = state.project.filter;
    expect(look.brightness, FilterSettings.brightnessMax);
    expect(look.contrast, FilterSettings.contrastMin);
    expect(look.saturation, FilterSettings.saturationMax);
  });

  test('resetFilterAdjustments neutralises sliders but keeps the preset',
      () {
    final state = loadedState();
    state.setFilterPreset(VideoFilterPreset.vintage);
    state.setFilterAdjustments(brightness: 0.2, saturation: 0.4);
    expect(state.project.filter.slidersAreNeutral, isFalse);
    state.resetFilterAdjustments();
    expect(state.project.filter.slidersAreNeutral, isTrue);
    expect(state.project.filter.preset, VideoFilterPreset.vintage);
  });

  test('filter intensity clamps to 0..1 and undoes', () {
    final state = loadedState();
    state.setFilterPreset(VideoFilterPreset.vivid);
    state.setFilterIntensity(1.4); // past the maximum
    expect(state.project.filter.intensity, 1.0);
    state.setFilterIntensity(-0.2); // below the minimum
    expect(state.project.filter.intensity, 0.0);
    state.setFilterIntensity(0.5);
    expect(state.project.filter.intensity, 0.5);
    // The preset survives every intensity change.
    expect(state.project.filter.preset, VideoFilterPreset.vivid);
    state.undo();
    expect(state.project.filter.intensity, 0.0);
  });

  test('clearFilterPreset resets preset and intensity in ONE step',
      () {
    final state = loadedState();
    state.setFilterPreset(VideoFilterPreset.vivid);
    state.setFilterIntensity(0.4);
    state.clearFilterPreset();
    expect(state.project.filter.preset, VideoFilterPreset.none);
    expect(state.project.filter.intensity, 1.0);
    // One undo restores BOTH — the None tile is a single edit.
    state.undo();
    expect(state.project.filter.preset, VideoFilterPreset.vivid);
    expect(state.project.filter.intensity, 0.4);
  });

  test('sharpen and warmth clamp to their slider ranges', () {
    final state = loadedState();
    state.setFilterAdjustments(sharpen: 250, warmth: -90);
    expect(state.project.filter.sharpen, FilterSettings.sharpenMax);
    expect(state.project.filter.warmth, FilterSettings.warmthMin);
    state.setFilterAdjustments(sharpen: -5, warmth: 90);
    expect(state.project.filter.sharpen, FilterSettings.sharpenMin);
    expect(state.project.filter.warmth, FilterSettings.warmthMax);
    // Untouched sliders keep their values across partial updates.
    state.setFilterAdjustments(brightness: 0.2);
    expect(state.project.filter.brightness, 0.2);
    expect(state.project.filter.warmth, FilterSettings.warmthMax);
  });

  test('resetFilterAdjustments also clears sharpen and warmth', () {
    final state = loadedState();
    state.setFilterAdjustments(sharpen: 60, warmth: 30);
    expect(state.project.filter.adjustIsNeutral, isFalse);
    state.resetFilterAdjustments();
    expect(state.project.filter.sharpen, 0);
    expect(state.project.filter.warmth, 0);
    expect(state.project.filter.adjustIsNeutral, isTrue);
  });

  test('setEffect changes one clip and split halves keep the effect',
      () {
    final state = loadedState();
    final id = state.project.clips.first.id;
    state.setEffect(id, ClipEffect.mirror);
    expect(state.project.clips.first.effect, ClipEffect.mirror);
    expect(state.project.clips[1].effect, ClipEffect.none);
    // Splitting the mirrored clip: both halves carry the effect.
    state.splitClip(id, const Duration(seconds: 2));
    expect(state.project.clips[0].effect, ClipEffect.mirror);
    expect(state.project.clips[1].effect, ClipEffect.mirror);
    // Undo walks back through the split, then the effect.
    state.undo();
    state.undo();
    expect(state.project.clips.first.effect, ClipEffect.none);
  });

  test('setSticker stores the choice and undoes', () {
    final state = loadedState();
    expect(state.project.sticker.hasSticker, isFalse);
    state.setSticker(const StickerSettings(emoji: '🔥'));
    expect(state.project.sticker.emoji, '🔥');
    state.setSticker(
      const StickerSettings(badge: StickerBadge.subscribe),
    );
    expect(state.project.sticker.badge, StickerBadge.subscribe);
    expect(state.project.sticker.emoji, '');
    state.undo();
    expect(state.project.sticker.emoji, '🔥');
    state.undo();
    expect(state.project.sticker.hasSticker, isFalse);
  });

  test('music fade toggles store on the audio settings and undo', () {
    final state = loadedState();
    state.setMusic('/music/song.mp3', 'song.mp3');
    state.setMusicFadeIn(true);
    state.setMusicFadeOut(true);
    expect(state.project.audio.musicFadeIn, isTrue);
    expect(state.project.audio.musicFadeOut, isTrue);
    // Removing the music keeps the fade choices for next time.
    state.clearMusic();
    expect(state.project.audio.musicPath, isNull);
    expect(state.project.audio.musicFadeIn, isTrue);
    expect(state.project.audio.musicFadeOut, isTrue);
  });

  test('transition is stored on the project and undone like any edit',
      () {
    final state = loadedState();
    expect(state.project.transition, TransitionKind.none);
    state.setTransition(TransitionKind.dissolve);
    expect(state.project.transition, TransitionKind.dissolve);
    state.setTransition(TransitionKind.slideLeft);
    expect(state.project.transition, TransitionKind.slideLeft);
    state.undo();
    expect(state.project.transition, TransitionKind.dissolve);
    state.undo();
    expect(state.project.transition, TransitionKind.none);
  });

  test('title is stored on the project and undone like any edit', () {
    final state = loadedState();
    // A fresh project has no title.
    expect(state.project.title.hasTitle, isFalse);
    state.setTitle(
      const TitleSettings(
        text: 'My Holiday',
        position: TitlePosition.bottom,
        size: TitleSize.large,
        color: TitleColor.yellow,
        timing: TitleTiming.first5s,
      ),
    );
    final title = state.project.title;
    expect(title.text, 'My Holiday');
    expect(title.position, TitlePosition.bottom);
    expect(title.size, TitleSize.large);
    expect(title.color, TitleColor.yellow);
    expect(title.timing, TitleTiming.first5s);
    expect(title.hasTitle, isTrue);
    // Field-by-field edits (the way the Text panel makes them) keep
    // the other fields untouched.
    state.setTitle(state.project.title.copyWith(text: 'New Words'));
    expect(state.project.title.text, 'New Words');
    expect(state.project.title.position, TitlePosition.bottom);
    // Undo walks back through both title edits.
    state.undo();
    expect(state.project.title.text, 'My Holiday');
    state.undo();
    expect(state.project.title.hasTitle, isFalse);
  });

  test('audio defaults: no music, half volume, video sound on', () {
    final state = EditorState();
    // A fresh project carries the model's defaults.
    final audio = state.project.audio;
    expect(audio.hasMusic, isFalse);
    expect(audio.musicPath, isNull);
    expect(audio.musicName, '');
    expect(audio.musicVolume, 0.5);
    expect(audio.originalMuted, isFalse);
  });

  test('setMusic stores path and name, and undo removes it', () {
    final state = loadedState();
    state.setMusic('/music/song.mp3', 'song.mp3');
    // Both halves of the choice are on the project.
    expect(state.project.audio.musicPath, '/music/song.mp3');
    expect(state.project.audio.musicName, 'song.mp3');
    expect(state.project.audio.hasMusic, isTrue);
    // Undo restores the no-music project.
    state.undo();
    expect(state.project.audio.hasMusic, isFalse);
    expect(state.project.audio.musicPath, isNull);
  });

  test('clearMusic removes the file but keeps volume and mute', () {
    final state = loadedState();
    state.setMusic('/music/song.mp3', 'song.mp3');
    state.setMusicVolume(0.8);
    state.setOriginalMuted(true);
    state.clearMusic();
    final audio = state.project.audio;
    // The file is gone, name and all...
    expect(audio.hasMusic, isFalse);
    expect(audio.musicPath, isNull);
    expect(audio.musicName, '');
    // ...but the user's levels survive the clear.
    expect(audio.musicVolume, 0.8);
    expect(audio.originalMuted, isTrue);
    // And clearing is itself an undoable edit.
    state.undo();
    expect(state.project.audio.hasMusic, isTrue);
  });

  test('setMusicVolume clamps to 0..1 and undoes', () {
    final state = loadedState();
    // Past the top clamps to full volume.
    state.setMusicVolume(1.4);
    expect(state.project.audio.musicVolume, 1.0);
    // Below zero clamps to silent.
    state.setMusicVolume(-0.2);
    expect(state.project.audio.musicVolume, 0.0);
    // An ordinary value is stored exactly.
    state.setMusicVolume(0.25);
    expect(state.project.audio.musicVolume, 0.25);
    // Undo returns to the previous (clamped) value.
    state.undo();
    expect(state.project.audio.musicVolume, 0.0);
  });

  test('setOriginalMuted toggles the video sound and undoes', () {
    final state = loadedState();
    state.setOriginalMuted(true);
    expect(state.project.audio.originalMuted, isTrue);
    state.undo();
    expect(state.project.audio.originalMuted, isFalse);
  });

  group('redo (the shell wave)', () {
    test('redo re-applies an undone edit', () {
      final state = loadedState();
      // Nothing to redo before any undo.
      expect(state.canRedo, isFalse);
      // An edit, then undo it: the clip count walks back...
      final b = state.project.clips[1];
      state.splitClip(b.id, const Duration(seconds: 4));
      expect(state.project.clips.length, 4);
      state.undo();
      expect(state.project.clips.length, 3);
      expect(state.canRedo, isTrue);
      // ...and redo brings the split back, exactly.
      state.redo();
      expect(state.project.clips.length, 4);
      expect(state.project.clips[1].effectiveDuration,
          const Duration(seconds: 4));
      expect(state.canRedo, isFalse);
    });

    test('redo is a safe no-op when there is nothing to redo', () {
      final state = loadedState();
      // No undo yet: redo must not throw or change anything.
      state.redo();
      expect(state.project.clips.length, 3);
      // After the one undo is redone, a second redo is also a no-op.
      state.setCanvas(CanvasPreset.square11);
      state.undo();
      state.redo();
      state.redo();
      expect(state.project.canvas, CanvasPreset.square11);
    });

    test('a fresh edit clears the redo stack', () {
      final state = loadedState();
      // Edit, undo (redo now possible), then make a DIFFERENT edit:
      // the timeline forked, so the undone edit is gone for good.
      state.setCanvas(CanvasPreset.square11);
      state.undo();
      expect(state.canRedo, isTrue);
      state.setCanvas(CanvasPreset.landscape169);
      expect(state.canRedo, isFalse);
      // Redo is now a no-op: the square canvas does not come back.
      state.redo();
      expect(state.project.canvas, CanvasPreset.landscape169);
    });

    test('a redone edit can itself be undone', () {
      final state = loadedState();
      state.setCanvas(CanvasPreset.square11);
      state.undo();
      expect(state.project.canvas, CanvasPreset.portrait916);
      state.redo();
      expect(state.project.canvas, CanvasPreset.square11);
      // Undo after redo walks back again.
      state.undo();
      expect(state.project.canvas, CanvasPreset.portrait916);
    });

    test('undo and redo fire the project-changed hook', () {
      // The auto-save must hear about undos and redos too, or the
      // saved project would keep the edit the user took back.
      var changes = 0;
      final state = EditorState(onProjectChanged: (_) => changes++);
      state.addClips([
        state.makeClip(
            sourcePath: '/fake/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: const Duration(seconds: 10)),
      ]);
      expect(changes, 1);
      state.undo();
      expect(changes, 2);
      state.redo();
      expect(changes, 3);
    });
  });
}
