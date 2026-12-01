// project_store_test.dart — the project auto-save: JSON round-trips
// of the models, the ProjectStore's save/load over the in-memory
// key-value fake, its defensive loading (corrupt saves and deleted
// clip files), and the EditorState change hook the app wires to it.
//
// The store's missing-file check looks at the REAL disk, so the
// store tests create real (tiny, empty) files in a temp directory
// to stand in for the user's videos — only their existence matters.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/project_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // A project with EVERYTHING set: two clips with trims, speeds
  // and an effect, a filter preset at partial intensity plus all
  // five sliders moved, a transition, a styled title, music with
  // a volume, the original sound muted and both fades on, and a
  // badge sticker. If a field exists on a model, it is non-default
  // here, so the round-trip tests below prove that field survives.
  Project fullyLoadedProject({
    String firstPath = '/videos/a.mp4',
    String secondPath = '/videos/b.mp4',
  }) {
    return Project(
      canvas: CanvasPreset.landscape169,
      quality: ExportQuality.p720,
      filter: const FilterSettings(
        preset: VideoFilterPreset.sepia,
        intensity: 0.6,
        brightness: 0.12,
        contrast: 1.25,
        saturation: 0.6,
        sharpen: 40,
        warmth: -20,
      ),
      transition: TransitionKind.pixelize,
      title: const TitleSettings(
        text: 'My Holiday',
        position: TitlePosition.bottom,
        size: TitleSize.large,
        color: TitleColor.yellow,
        style: TitleStyle.solidBar,
        timing: TitleTiming.first5s,
        animation: TitleAnimation.typewriter,
      ),
      background: const BackgroundSettings(
        fill: BackgroundFill.blur,
        colour: BackgroundColour.blue,
      ),
      audio: const AudioSettings(
        musicPath: '/music/song.mp3',
        musicName: 'song.mp3',
        musicVolume: 0.35,
        originalMuted: true,
        musicFadeIn: true,
        musicFadeOut: true,
      ),
      sticker: const StickerSettings(
        badge: StickerBadge.subscribe,
        position: TitlePosition.top,
        size: TitleSize.large,
        timing: TitleTiming.first3s,
      ),
      clips: [
        Clip(
          id: 'clip-1',
          sourcePath: firstPath,
          fileName: 'a.mp4',
          sourceDuration: const Duration(seconds: 12, milliseconds: 500),
          trimStart: const Duration(seconds: 1, milliseconds: 250),
          trimEnd: const Duration(seconds: 9, milliseconds: 750),
          sourceWidth: 1920,
          sourceHeight: 1080,
          hasAudio: true,
          speed: 1.5,
          effect: ClipEffect.slowZoom,
        ),
        Clip(
          id: 'clip-2',
          sourcePath: secondPath,
          fileName: 'b.mp4',
          sourceDuration: const Duration(seconds: 8),
          trimStart: Duration.zero,
          trimEnd: const Duration(seconds: 8),
          sourceWidth: 640,
          sourceHeight: 360,
          hasAudio: false,
          speed: 0.5,
        ),
      ],
    );
  }

  group('model JSON round-trips', () {
    test('a fully-loaded project survives toJson -> fromJson intact',
        () {
      // The original project and its rebuilt twin.
      final project = fullyLoadedProject();
      final restored = Project.fromJson(project.toJson());
      // Every field of every model is in the map, so equal maps
      // mean a completely equal project.
      expect(restored.toJson(), project.toJson());
      // Spot-check the values most likely to be lost by accident:
      // the second clip's speed, the title's style, the mute.
      expect(restored.clips[1].speed, 0.5);
      expect(restored.clips[0].trimStart,
          const Duration(seconds: 1, milliseconds: 250));
      expect(restored.title.style, TitleStyle.solidBar);
      expect(restored.audio.originalMuted, isTrue);
      expect(restored.transition, TransitionKind.pixelize);
      expect(restored.filter.preset, VideoFilterPreset.sepia);
      // And the library wave's fields: the first clip's effect,
      // the filter's intensity/sharpen/warmth, the music fades and
      // the badge sticker.
      expect(restored.clips[0].effect, ClipEffect.slowZoom);
      expect(restored.clips[1].effect, ClipEffect.none);
      expect(restored.filter.intensity, 0.6);
      expect(restored.filter.sharpen, 40);
      expect(restored.filter.warmth, -20);
      expect(restored.audio.musicFadeIn, isTrue);
      expect(restored.audio.musicFadeOut, isTrue);
      expect(restored.sticker.badge, StickerBadge.subscribe);
      expect(restored.sticker.hasSticker, isTrue);
      // And wave 4's fields: the title's animation and the
      // project's background fill + swatch.
      expect(restored.title.animation, TitleAnimation.typewriter);
      expect(restored.background.fill, BackgroundFill.blur);
      expect(restored.background.colour, BackgroundColour.blue);
    });

    test('a save from before the library wave loads with defaults',
        () {
      // The pre-wave JSON shape: no sticker key on the project, no
      // effect key on the clips, no intensity/sharpen/warmth in
      // the filter, no fade keys in the audio. Loading it must
      // succeed and fill the new fields with their defaults — a
      // project saved by the previous version keeps working.
      final oldSave = fullyLoadedProject().toJson();
      oldSave.remove('sticker');
      // Wave 4's keys go too: no project 'background', no title
      // 'animation' — the load must default both.
      oldSave.remove('background');
      (oldSave['title'] as Map<String, dynamic>).remove('animation');
      (oldSave['filter'] as Map<String, dynamic>)
        ..remove('intensity')
        ..remove('sharpen')
        ..remove('warmth');
      (oldSave['audio'] as Map<String, dynamic>)
        ..remove('musicFadeIn')
        ..remove('musicFadeOut');
      for (final raw in oldSave['clips'] as List<dynamic>) {
        (raw as Map<String, dynamic>).remove('effect');
      }
      final restored = Project.fromJson(oldSave);
      expect(restored.sticker.hasSticker, isFalse);
      expect(restored.clips[0].effect, ClipEffect.none);
      expect(restored.filter.intensity, 1.0);
      expect(restored.filter.sharpen, 0);
      expect(restored.filter.warmth, 0);
      expect(restored.audio.musicFadeIn, isFalse);
      expect(restored.audio.musicFadeOut, isFalse);
      // Wave 4's fields default: black background, no animation.
      expect(restored.background.fill, BackgroundFill.black);
      expect(restored.title.animation, TitleAnimation.none);
      // The old fields survive untouched.
      expect(restored.filter.preset, VideoFilterPreset.sepia);
      expect(restored.title.text, 'My Holiday');
    });

    test('an emoji sticker round-trips', () {
      // The badge case rides the fully-loaded project above; the
      // emoji case is a different field of the same model.
      const project = Project(
        clips: [],
        sticker: StickerSettings(emoji: '🔥'),
      );
      final restored = Project.fromJson(project.toJson());
      expect(restored.sticker.emoji, '🔥');
      expect(restored.sticker.badge, isNull);
      expect(restored.sticker.hasSticker, isTrue);
    });

    test('the JSON text itself round-trips (encode -> decode)', () {
      // The store saves TEXT, so prove the text form survives too:
      // encode, decode, rebuild — same project.
      final project = fullyLoadedProject();
      final restored = Project.fromJson(
        (jsonDecode(jsonEncode(project.toJson())) as Map)
            .cast<String, dynamic>(),
      );
      expect(restored.toJson(), project.toJson());
    });

    test('an empty project round-trips', () {
      // The fresh-install shape: no clips, all defaults.
      final restored = Project.fromJson(Project.empty().toJson());
      expect(restored.toJson(), Project.empty().toJson());
    });
  });

  group('wave 4 models', () {
    test('typewriter prefixes grow one character at a time', () {
      // Plain ASCII: one prefix per letter, each one longer.
      const title = TitleSettings(text: 'ABCD');
      expect(title.typewriterPrefixes, ['A', 'AB', 'ABC', 'ABCD']);
    });

    test('typewriter prefixes never split an emoji or an accent', () {
      // 'é' written as e + combining accent is ONE perceived
      // character, and so is the fire emoji: two prefixes total,
      // the first already the whole accented letter.
      const title = TitleSettings(text: 'é🔥');
      expect(title.typewriterPrefixes, ['é', 'é🔥']);
    });

    test('the typewriter step is the typing pace for a short title',
        () {
      // 4 characters, whole-video window: the natural 0.09s pace
      // fits easily, so it is used unchanged.
      const title = TitleSettings(text: 'ABCD');
      expect(title.typewriterStep,
          const Duration(milliseconds: 90));
    });

    test('the typewriter step shrinks so typing fits its window',
        () {
      // 100 characters in the first-3s window: 2.7s of typing
      // budget → 27ms per character, not the 90ms pace (which
      // would need 9 seconds and be cut off mid-word).
      final title = TitleSettings(
        text: 'x' * 100,
        timing: TitleTiming.first3s,
      );
      expect(title.typewriterStep,
          const Duration(milliseconds: 27));
      // And the whole typing fits the window with room to spare.
      expect(
        title.typewriterStep * 100,
        lessThan(const Duration(seconds: 3)),
      );
    });

    test('an empty title has no prefixes and no step', () {
      const title = TitleSettings();
      expect(title.typewriterPrefixes, isEmpty);
      expect(title.typewriterStep, Duration.zero);
    });

    test('background colours format as ffmpeg pad colours', () {
      // 0xRRGGBB, uppercase, alpha dropped.
      expect(BackgroundColour.white.ffmpegColour, '0xFFFFFF');
      expect(BackgroundColour.yellow.ffmpegColour, '0xFFEB3B');
      expect(BackgroundColour.blue.ffmpegColour, '0x1E88E5');
    });

    test('a damaged background name falls back to the defaults', () {
      // Unknown enum names in a save load as black + white.
      final restored = BackgroundSettings.fromJson(
        const {'fill': 'sparkles', 'colour': 'invisible'},
      );
      expect(restored.fill, BackgroundFill.black);
      expect(restored.colour, BackgroundColour.white);
    });
  });

  group('ProjectStore', () {
    // Creates a real empty file standing in for a video and returns
    // its path (only existence matters to the store).
    Future<String> realFile(Directory dir, String name) async {
      final file = File('${dir.path}/$name');
      await file.create();
      return file.path;
    }

    test('save then load returns the same project', () async {
      // Real files for both clips, so nothing is dropped on load.
      final dir = await Directory.systemTemp.createTemp('editor_save_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final a = await realFile(dir, 'a.mp4');
      final b = await realFile(dir, 'b.mp4');
      // The store over the in-memory fake.
      final store = ProjectStore(MemoryKeyValueStore());
      final project = fullyLoadedProject(firstPath: a, secondPath: b);
      await store.save(project);
      // The loaded project equals the saved one, field for field.
      final loaded = await store.load();
      expect(loaded, isNotNull);
      expect(loaded!.toJson(), project.toJson());
    });

    test('no save yet loads as null', () async {
      // A fresh store: nothing was ever written.
      final store = ProjectStore(MemoryKeyValueStore());
      expect(await store.load(), isNull);
    });

    test('a corrupt save loads as null, never a crash', () async {
      // Damaged text where the JSON should be.
      final kv = MemoryKeyValueStore();
      final store = ProjectStore(kv);
      kv.data['project.current'] = 'this is not json {';
      expect(await store.load(), isNull);
      // Valid JSON of the wrong shape is just as unusable.
      kv.data['project.current'] = '{"clips": 42}';
      expect(await store.load(), isNull);
    });

    test('a clip whose file is gone drops out; the settings survive',
        () async {
      // One real file, one path that does not exist.
      final dir = await Directory.systemTemp.createTemp('editor_drop_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final a = await realFile(dir, 'a.mp4');
      final gone = '${dir.path}/deleted.mp4';
      // Save the full project, then load it back.
      final store = ProjectStore(MemoryKeyValueStore());
      await store.save(
        fullyLoadedProject(firstPath: a, secondPath: gone),
      );
      final loaded = await store.load();
      expect(loaded, isNotNull);
      // Only the surviving clip is on the timeline...
      expect(loaded!.clips.length, 1);
      expect(loaded.clips.single.sourcePath, a);
      // ...and every project setting came through untouched.
      expect(loaded.transition, TransitionKind.pixelize);
      expect(loaded.title.text, 'My Holiday');
      expect(loaded.filter.preset, VideoFilterPreset.sepia);
      expect(loaded.audio.musicName, 'song.mp3');
      expect(loaded.canvas, CanvasPreset.landscape169);
    });

    test('when every clip file is gone, settings return with no clips',
        () async {
      // Both paths point at files that do not exist.
      final store = ProjectStore(MemoryKeyValueStore());
      await store.save(fullyLoadedProject());
      final loaded = await store.load();
      // The project itself still resumes — empty timeline, settings
      // intact — rather than being thrown away.
      expect(loaded, isNotNull);
      expect(loaded!.clips, isEmpty);
      expect(loaded.title.style, TitleStyle.solidBar);
      expect(loaded.quality, ExportQuality.p720);
    });

    test('clear removes the save', () async {
      // Save, clear, and the next load finds nothing.
      final store = ProjectStore(MemoryKeyValueStore());
      await store.save(fullyLoadedProject());
      await store.clear();
      expect(await store.load(), isNull);
    });
  });

  group('EditorState auto-save hook', () {
    test('every committed change fires the callback with the new project',
        () {
      // The projects the hook received, in order.
      final seen = <Project>[];
      final state = EditorState(onProjectChanged: seen.add);
      // An edit: adding a clip commits a new project.
      state.addClips([
        state.makeClip(
          sourcePath: '/fake/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: const Duration(seconds: 10),
        ),
      ]);
      expect(seen.length, 1);
      expect(seen.single.clips.length, 1);
      // Another edit: the transition choice commits too.
      state.setTransition(TransitionKind.circleOpen);
      expect(seen.length, 2);
      expect(seen.last.transition, TransitionKind.circleOpen);
      // An undo fires as well, carrying the RESTORED project.
      state.undo();
      expect(seen.length, 3);
      expect(seen.last.transition, TransitionKind.none);
      expect(seen.last.clips.length, 1);
    });

    test('a state resumed from a project keeps ids unique', () {
      // Resume from a project whose clip already owns clip-1...
      final state = EditorState(initialProject: fullyLoadedProject());
      expect(state.project.clips.length, 2);
      // ...then add a clip: its generated id must not collide with
      // either resumed id (clip-1 / clip-2).
      final added = state.makeClip(
        sourcePath: '/fake/new.mp4',
        fileName: 'new.mp4',
        sourceDuration: const Duration(seconds: 5),
      );
      final ids = [
        for (final clip in state.project.clips) clip.id,
        added.id,
      ];
      expect(ids.toSet().length, ids.length);
    });
  });
}
