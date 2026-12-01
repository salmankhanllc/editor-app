// editor_state_test.dart — unit tests for every editing operation the
// user can perform: add, trim, split, delete, reorder and undo.
// These run against EditorState directly (no UI, no files), using clips
// built from fake paths — the state never touches the files themselves.

import 'package:editor/models/audio_fix.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/silence_range.dart';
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

  test('setExportName remembers the name WITHOUT an undo step '
      'and the auto-save hears it (wave 69)', () {
    // A state whose auto-save hook records what it is handed.
    final saved = <Project>[];
    final state = EditorState(onProjectChanged: saved.add);
    state.addClips([
      state.makeClip(
        sourcePath: '/fake/a.mp4',
        fileName: 'a.mp4',
        sourceDuration: const Duration(seconds: 10),
      ),
    ]);
    // The add was one undo step and one save.
    expect(state.canUndo, isTrue);
    expect(saved.length, 1);

    state.setExportName('My Video');
    // The name is on the project and the auto-save heard it...
    expect(state.project.exportName, 'My Video');
    expect(saved.length, 2);
    expect(saved.last.exportName, 'My Video');
    // ...but the undo history did not grow: one Undo still
    // undoes the ADD, and the project it restores predates
    // the name (the name was never an edit).
    state.undo();
    expect(state.project.clips, isEmpty);
    expect(state.canUndo, isFalse);

    // An unchanged name is a no-op: no save, no notification.
    final before = saved.length;
    state.setExportName(state.project.exportName);
    expect(saved.length, before);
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

  test('setSpeedCurve and setSpeed are mutually exclusive', () {
    final state = loadedState();
    final a = state.project.clips[0]; // a 10-second clip

    // Choosing a curve replaces the plain speed's effect: Hero
    // Time's pieces sum to the window, so the clip still plays
    // 10s — but through the curve, not the parked 1x. (Thirds of
    // a 10s window leave a microsecond of rounding dust in the
    // sum, so the length is checked to within 2µs.)
    state.setSpeedCurve(a.id, SpeedCurve.heroTime);
    expect(state.project.clips[0].speedCurve, SpeedCurve.heroTime);
    expect(state.project.clips[0].effectiveDuration.inMicroseconds,
        closeTo(10000000, 2));

    // The constant speed stays parked while the curve rules.
    expect(state.project.clips[0].speed, 1.0);

    // Picking a plain speed retires the curve in the same step.
    state.setSpeed(a.id, 2.0);
    expect(state.project.clips[0].speedCurve, SpeedCurve.none);
    expect(state.project.clips[0].speed, 2.0);
    expect(state.project.clips[0].effectiveDuration,
        const Duration(seconds: 5));

    // Choosing None hands the clip back to its parked speed.
    state.setSpeedCurve(a.id, SpeedCurve.fastIn);
    state.setSpeedCurve(a.id, SpeedCurve.none);
    expect(state.project.clips[0].speedCurve, SpeedCurve.none);
    expect(state.project.clips[0].speed, 2.0);
    expect(state.project.clips[0].effectiveDuration,
        const Duration(seconds: 5));
  });

  test('splitClip measures its offset through the speed curve', () {
    final state = loadedState();
    final a = state.project.clips[0]; // 10 source seconds
    state.setSpeedCurve(a.id, SpeedCurve.heroTime);
    // Hero Time over 10s: out 0–1.667 ↔ src 0–3.333 (2x),
    // out 1.667–8.333 ↔ src 3.333–6.667 (0.5x), then 2x again.
    // A cut 5 export-seconds in lands at src 3.333 + (5−1.667)·0.5
    // = 5 source seconds.
    state.splitClip(a.id, const Duration(seconds: 5));
    expect(state.project.clips.length, 4);
    expect(state.project.clips[0].trimLength, const Duration(seconds: 5));
    expect(state.project.clips[1].trimStart, const Duration(seconds: 5));
    // Both halves keep the curve.
    expect(state.project.clips[0].speedCurve, SpeedCurve.heroTime);
    expect(state.project.clips[1].speedCurve, SpeedCurve.heroTime);
  });

  test('filter character clamps to 0..1 and undoes', () {
    final state = loadedState();
    state.setFilterCharacter(1.4); // past the maximum
    expect(state.project.filter.character, 1.0);
    state.setFilterCharacter(-0.2); // below the minimum
    expect(state.project.filter.character, 0.0);
    state.setFilterCharacter(0.5);
    expect(state.project.filter.character, 0.5);
    // The grade and intensity are untouched by the dose.
    expect(state.project.filter.preset, VideoFilterPreset.none);
    state.undo();
    expect(state.project.filter.character, 0.0);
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

  test('the Levels trio clamps to -100..100 and resets with the '
      'other sliders (wave 22)', () {
    final state = loadedState();
    // Past-the-end values land on the range ends, stored whole.
    state.setFilterAdjustments(
      blackPoint: 250,
      midtones: -140,
      whitePoint: 75,
    );
    expect(state.project.filter.blackPoint, FilterSettings.blackPointMax);
    expect(state.project.filter.midtones, FilterSettings.midtonesMin);
    expect(state.project.filter.whitePoint, 75);
    expect(state.project.filter.levelsChain, isNotNull);
    // A partial update leaves the other two where they were.
    state.setFilterAdjustments(midtones: 20);
    expect(state.project.filter.blackPoint, FilterSettings.blackPointMax);
    expect(state.project.filter.midtones, 20);
    // Reset clears the trio with the rest of the sliders.
    state.resetFilterAdjustments();
    expect(state.project.filter.blackPoint, 0);
    expect(state.project.filter.midtones, 0);
    expect(state.project.filter.whitePoint, 0);
    expect(state.project.filter.adjustIsNeutral, isTrue);
  });

  test('setFilterLut loads the LUT and clears the preset in one step',
      () {
    final state = loadedState();
    state.setFilterPreset(VideoFilterPreset.vivid);
    state.setFilterLut('/luts/lut_1_warm.cube', 'warm.cube');
    final look = state.project.filter;
    // One grade slot, two sources: the LUT is in, the preset out.
    expect(look.hasLut, isTrue);
    expect(look.lutPath, '/luts/lut_1_warm.cube');
    expect(look.lutName, 'warm.cube');
    expect(look.preset, VideoFilterPreset.none);
    // One undo restores the preset look the LUT replaced.
    state.undo();
    expect(state.project.filter.hasLut, isFalse);
    expect(state.project.filter.preset, VideoFilterPreset.vivid);
  });

  test('choosing a preset clears a loaded LUT', () {
    final state = loadedState();
    state.setFilterLut('/luts/lut_1_warm.cube', 'warm.cube');
    state.setFilterPreset(VideoFilterPreset.food);
    final look = state.project.filter;
    expect(look.preset, VideoFilterPreset.food);
    expect(look.hasLut, isFalse);
    expect(look.lutName, '');
  });

  test('clearFilterPreset also removes a loaded LUT, in one step',
      () {
    final state = loadedState();
    state.setFilterLut('/luts/lut_1_warm.cube', 'warm.cube');
    state.setFilterIntensity(0.4);
    state.clearFilterPreset();
    expect(state.project.filter.hasLut, isFalse);
    expect(state.project.filter.preset, VideoFilterPreset.none);
    expect(state.project.filter.intensity, 1.0);
    // One undo restores BOTH the LUT and the intensity.
    state.undo();
    expect(state.project.filter.hasLut, isTrue);
    expect(state.project.filter.intensity, 0.4);
  });

  test('highlights, shadows and tint clamp to their slider ranges',
      () {
    final state = loadedState();
    state.setFilterAdjustments(
      highlights: 140, // past the 100 maximum
      shadows: -140, // past the -100 minimum
      tint: 250, // past the 100 maximum
    );
    final look = state.project.filter;
    expect(look.highlights, FilterSettings.highlightsMax);
    expect(look.shadows, FilterSettings.shadowsMin);
    expect(look.tint, FilterSettings.tintMax);
    // Untouched sliders keep their values across partial updates.
    state.setFilterAdjustments(tint: -250);
    expect(state.project.filter.tint, FilterSettings.tintMin);
    expect(state.project.filter.highlights, FilterSettings.highlightsMax);
  });

  test('resetFilterAdjustments clears all eight sliders', () {
    final state = loadedState();
    state.setFilterAdjustments(
      brightness: 0.2,
      highlights: 60,
      shadows: -40,
      sharpen: 50,
      warmth: 20,
      tint: -30,
    );
    expect(state.project.filter.adjustIsNeutral, isFalse);
    state.resetFilterAdjustments();
    final look = state.project.filter;
    expect(look.highlights, 0);
    expect(look.shadows, 0);
    expect(look.tint, 0);
    expect(look.adjustIsNeutral, isTrue);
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

  group('ignore state (wave 8)', () {
    test('setClipIgnored drops the clip from the total but keeps it '
        'on the timeline, and undo restores it', () {
      final state = loadedState();
      final b = state.project.clips[1];
      state.setClipIgnored(b.id, true);
      // Still three clips — but only 20 of the 30 seconds count.
      expect(state.project.clips.length, 3);
      expect(state.project.clips[1].ignored, isTrue);
      expect(state.project.totalDuration, const Duration(seconds: 20));
      // One undo step brings the clip (and its seconds) back.
      state.undo();
      expect(state.project.clips[1].ignored, isFalse);
      expect(state.project.totalDuration, const Duration(seconds: 30));
    });

    test('setting the flag the clip already has spends no undo step',
        () {
      // An initial project starts with an EMPTY history, so the
      // undo bookkeeping below counts only this test's own edits.
      final state = EditorState(
        initialProject: Project(clips: [
          Clip(
            id: 'clip-1',
            sourcePath: '/fake/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: const Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 10),
          ),
        ]),
      );
      state.setClipIgnored('clip-1', true);
      state.setClipIgnored('clip-1', true);
      // ONE undo must fully restore the clip — and leave the
      // history empty: the second call was a no-op, not a second
      // history entry.
      state.undo();
      expect(state.project.clips.single.ignored, isFalse);
      expect(state.canUndo, isFalse);
    });

    test('setClipIgnored on a missing clip is a safe no-op', () {
      final state = loadedState();
      state.setClipIgnored('nope', true);
      expect(state.project.clips.every((c) => !c.ignored), isTrue);
      expect(state.project.totalDuration, const Duration(seconds: 30));
    });
  });

  group('cutSilences (wave 8)', () {
    // A state holding ONE 10-second clip, selected, with an EMPTY
    // undo history (an initial project is not an undo step), so
    // the tests can count exactly the steps cutSilences spends.
    EditorState oneClipState() {
      final state = EditorState(
        initialProject: Project(clips: [
          Clip(
            id: 'clip-1',
            sourcePath: '/fake/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: const Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 10),
          ),
        ]),
      );
      // The import flow's habit: the clip on the timeline is the
      // selected one.
      state.selectClip('clip-1');
      return state;
    }

    test('splits at the silence and ignores the silent piece, in '
        'one undo step', () {
      final state = oneClipState();
      final clip = state.project.clips.single;
      final result = state.cutSilences(clip.id, [
        const SilenceRange(
          start: Duration(seconds: 3),
          end: Duration(milliseconds: 4500),
        ),
      ]);
      expect(result.cut, 1);
      expect(result.tooSmall, 0);
      // Three pieces: sound / silence (ignored) / sound.
      final pieces = state.project.clips;
      expect(pieces.length, 3);
      expect(pieces[0].trimStart, Duration.zero);
      expect(pieces[0].trimEnd, const Duration(seconds: 3));
      expect(pieces[0].ignored, isFalse);
      expect(pieces[1].trimStart, const Duration(seconds: 3));
      expect(pieces[1].trimEnd, const Duration(milliseconds: 4500));
      expect(pieces[1].ignored, isTrue);
      expect(pieces[2].trimStart, const Duration(milliseconds: 4500));
      expect(pieces[2].trimEnd, const Duration(seconds: 10));
      expect(pieces[2].ignored, isFalse);
      // The first piece keeps the clip's id (selection survives),
      // and the total is the window minus the silence.
      expect(pieces[0].id, clip.id);
      expect(state.project.totalDuration,
          const Duration(milliseconds: 8500));
      // ONE undo restores the single original clip — and the
      // history is then empty, proving the whole cut was a
      // single step.
      state.undo();
      expect(state.project.clips.length, 1);
      expect(state.project.clips.single.id, clip.id);
      expect(state.project.totalDuration, const Duration(seconds: 10));
      expect(state.canUndo, isFalse);
    });

    test('ranges are measured from the trim window, not the file',
        () {
      final state = oneClipState();
      final clip = state.project.clips.single;
      // Trim the clip to 2–8s first: the silence at window 1–2s is
      // the file's 3–4s.
      state.setTrim(clip.id,
          trimStart: const Duration(seconds: 2),
          trimEnd: const Duration(seconds: 8));
      final result = state.cutSilences(clip.id, [
        const SilenceRange(
          start: Duration(seconds: 1),
          end: Duration(seconds: 2),
        ),
      ]);
      expect(result.cut, 1);
      final pieces = state.project.clips;
      expect(pieces.length, 3);
      expect(pieces[0].trimStart, const Duration(seconds: 2));
      expect(pieces[0].trimEnd, const Duration(seconds: 3));
      expect(pieces[1].trimStart, const Duration(seconds: 3));
      expect(pieces[1].trimEnd, const Duration(seconds: 4));
      expect(pieces[1].ignored, isTrue);
      expect(pieces[2].trimStart, const Duration(seconds: 4));
      expect(pieces[2].trimEnd, const Duration(seconds: 8));
    });

    test('a silence touching both edges leaves one ignored clip',
        () {
      final state = oneClipState();
      final clip = state.project.clips.single;
      final result = state.cutSilences(clip.id, [
        const SilenceRange(
          start: Duration.zero,
          end: Duration(seconds: 10),
        ),
      ]);
      expect(result.cut, 1);
      expect(state.project.clips.length, 1);
      expect(state.project.clips.single.ignored, isTrue);
      expect(state.project.totalDuration, Duration.zero);
    });

    test('a silence too close to the window start is left as is',
        () {
      final state = oneClipState();
      final clip = state.project.clips.single;
      // Cutting this silence would strand a 50 ms sound piece
      // before it — under the 100 ms floor.
      final result = state.cutSilences(clip.id, [
        const SilenceRange(
          start: Duration(milliseconds: 50),
          end: Duration(seconds: 2),
        ),
      ]);
      expect(result.cut, 0);
      expect(result.tooSmall, 1);
      // Untouched: one clip, no undo step spent.
      expect(state.project.clips.length, 1);
      expect(state.project.clips.single.ignored, isFalse);
      expect(state.canUndo, isFalse);
    });

    test('a small gap between two silences spares the first and '
        'cuts the second', () {
      final state = oneClipState();
      final clip = state.project.clips.single;
      final result = state.cutSilences(clip.id, [
        const SilenceRange(
          start: Duration(seconds: 2),
          end: Duration(seconds: 3),
        ),
        const SilenceRange(
          start: Duration(milliseconds: 3050),
          end: Duration(seconds: 4),
        ),
      ]);
      // The 50 ms of sound between them cannot stand alone, so
      // the first silence stays (left as is) and the second —
      // whose left side is now the whole opening — is cut.
      expect(result.cut, 1);
      expect(result.tooSmall, 1);
      final pieces = state.project.clips;
      expect(pieces.length, 3);
      expect(pieces[0].trimEnd, const Duration(milliseconds: 3050));
      expect(pieces[0].ignored, isFalse);
      expect(pieces[1].trimStart, const Duration(milliseconds: 3050));
      expect(pieces[1].trimEnd, const Duration(seconds: 4));
      expect(pieces[1].ignored, isTrue);
      expect(pieces[2].trimStart, const Duration(seconds: 4));
      expect(state.project.totalDuration,
          const Duration(milliseconds: 9050));
    });

    test('no silences (or a missing clip) changes nothing', () {
      final state = oneClipState();
      final clip = state.project.clips.single;
      expect(state.cutSilences(clip.id, const []), (cut: 0, tooSmall: 0));
      expect(
        state.cutSilences('nope', [
          const SilenceRange(
            start: Duration(seconds: 1),
            end: Duration(seconds: 2),
          ),
        ]),
        (cut: 0, tooSmall: 0),
      );
      expect(state.project.clips.length, 1);
      expect(state.canUndo, isFalse);
    });
  });

  group('setAudioFix', () {
    test('stores the fix on the named clip only, as one undo '
        'step', () {
      final state = loadedState();
      // The first clip gets the Voice preset...
      final a = state.project.clips[0];
      state.setAudioFix(a.id, AudioFix.voice);
      expect(state.project.clips[0].audioFix, AudioFix.voice);
      // ...the others stay untouched...
      expect(state.project.clips[1].audioFix, const AudioFix());
      expect(state.project.clips[2].audioFix, const AudioFix());
      // ...and one Undo takes the whole fix back off.
      state.undo();
      expect(state.project.clips[0].audioFix, const AudioFix());
    });

    test('the stored fix is clamped to the honest ranges', () {
      final state = loadedState();
      // A fix with numbers outside every range (a hand-fed or
      // corrupt value) is stored clamped, never raw.
      final a = state.project.clips[0];
      state.setAudioFix(
        a.id,
        const AudioFix(
          gateOn: true,
          gateThresholdDb: -100,
          compOn: true,
          compRatio: 99,
          eqLow: -99,
        ),
      );
      final stored = state.project.clips[0].audioFix;
      expect(stored.gateThresholdDb, AudioFix.gateMinDb);
      expect(stored.compRatio, AudioFix.ratioMax);
      expect(stored.eqLow, AudioFix.eqMinDb);
    });

    test('setting the fix the clip already has spends no undo '
        'step', () {
      // An initial-project state, so the undo history starts
      // empty (addClips would have committed the add itself).
      final state = EditorState(
        initialProject: Project(clips: [
          Clip(
            id: 'clip-1',
            sourcePath: '/fake/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: const Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 10),
          ),
        ]),
      );
      // A fresh clip already holds the default fix: setting the
      // default again must not push an undo entry (the panel's
      // switches and sliders re-report values on rebuilds).
      state.setAudioFix('clip-1', const AudioFix());
      expect(state.canUndo, isFalse);
      // And a missing clip is ignored quietly, like the other
      // per-clip setters.
      state.setAudioFix('nope', AudioFix.voice);
      expect(state.canUndo, isFalse);
    });
  });
}
