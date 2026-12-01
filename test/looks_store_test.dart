// looks_store_test.dart — unit tests for the My Looks shelf
// (v2.2.0 wave 13): the store's save / list / cap / ordering /
// lenient habits, the FilterSettings round-trip (including a
// LUT-carrying look), the missing-LUT resolution (the gap is
// named and everything else applies — never a silent
// substitute), and the apply layer's "one undo step" in both
// editors: the video side through EditorState.setFilter, the
// photo side through a PhotoStore round-trip of an applied look.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/looks_store.dart';
import 'package:editor/storage/photo_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // A distinctive non-neutral recipe used across the tests: a
  // preset, a partial intensity, a Character dose and two hand
  // adjustments — so a round-trip that drops any part shows.
  const recipe = FilterSettings(
    preset: VideoFilterPreset.vivid,
    intensity: 0.6,
    character: 0.25,
    brightness: 0.2,
    contrast: 1.1,
  );

  group('LooksStore', () {
    test('an untouched store reads as an empty shelf', () async {
      // A fresh in-memory store: nothing was ever saved.
      final store = LooksStore(MemoryKeyValueStore());
      expect(await store.load(), isEmpty);
    });

    test('addLook saves under looks.mine, newest first', () async {
      // The fake store the shelf writes into.
      final kv = MemoryKeyValueStore();
      final store = LooksStore(kv);
      // Two looks saved in order.
      await store.addLook('First', recipe);
      final shelf = await store.addLook('Second', recipe);
      // The newest leads the shelf.
      expect(shelf.map((l) => l.name), ['Second', 'First']);
      // And the shelf really persisted under the one key, as the
      // same JSON list a fresh store reads back identically.
      expect(kv.data.containsKey(LooksStore.looksKey), isTrue);
      final reread = await LooksStore(kv).load();
      expect(reread.map((l) => l.name), ['Second', 'First']);
    });

    test('the cap keeps 24 looks and drops the OLDEST', () async {
      // The fake store the shelf writes into.
      final kv = MemoryKeyValueStore();
      final store = LooksStore(kv);
      // Save one look past the cap.
      for (var i = 1; i <= LooksStore.maxLooks + 1; i++) {
        await store.addLook('Look $i', recipe);
      }
      // The shelf as it stands after the overflow save.
      final shelf = await store.load();
      // Exactly the cap, newest first...
      expect(shelf.length, LooksStore.maxLooks);
      expect(shelf.first.name, 'Look ${LooksStore.maxLooks + 1}');
      // ...and the oldest look (the very first saved) is the one
      // that fell off — the printed rule.
      expect(shelf.map((l) => l.name), isNot(contains('Look 1')));
      expect(shelf.last.name, 'Look 2');
    });

    test('load skips junk entries and survives a junk save',
        () async {
      // The fake store, seeded by hand with a damaged shelf: not
      // JSON at all, then JSON of the wrong shape, then a list
      // mixing junk entries with one sound look.
      final kv = MemoryKeyValueStore();
      final store = LooksStore(kv);
      // Not JSON: reads as empty, never throws.
      kv.data[LooksStore.looksKey] = 'not json at all';
      expect(await store.load(), isEmpty);
      // JSON but not a list: reads as empty.
      kv.data[LooksStore.looksKey] = '{"name":"x"}';
      expect(await store.load(), isEmpty);
      // A list of junk around one sound entry: the numbers, the
      // nameless map, the map whose recipe will not parse (a
      // FilterSettings missing its required numbers) all drop
      // out; the sound look survives.
      kv.data[LooksStore.looksKey] = jsonEncode([
        42,
        'a string',
        {'filter': recipe.toJson()},
        {'name': 'Broken', 'filter': {'preset': 'vivid'}},
        {'name': 'Sound', 'filter': recipe.toJson()},
      ]);
      final shelf = await store.load();
      expect(shelf.map((l) => l.name), ['Sound']);
      expect(shelf.single.filter.preset, VideoFilterPreset.vivid);
    });

    test('a LUT-carrying look round-trips whole', () async {
      // The fake store the shelf writes into.
      final kv = MemoryKeyValueStore();
      final store = LooksStore(kv);
      // A look whose grade is a LUT, with the rest of the recipe
      // set too (intensity, Character, one adjustment).
      const lutLook = FilterSettings(
        lutPath: '/app/luts/teal.cube',
        lutName: 'teal.cube',
        intensity: 0.8,
        character: 0.5,
        warmth: 12,
      );
      await store.addLook('Teal Day', lutLook);
      // The look as read back.
      final back = (await store.load()).single;
      expect(back.name, 'Teal Day');
      // The LUT's path and name survive exactly (the recipe
      // stores the reference, never the file's bytes).
      expect(back.filter.lutPath, '/app/luts/teal.cube');
      expect(back.filter.lutName, 'teal.cube');
      expect(back.filter.hasLut, isTrue);
      // And the rest of the recipe rides along untouched.
      expect(back.filter.intensity, 0.8);
      expect(back.filter.character, 0.5);
      expect(back.filter.warmth, 12);
    });

    test('deleteLook removes only the named look', () async {
      // The fake store the shelf writes into.
      final kv = MemoryKeyValueStore();
      final store = LooksStore(kv);
      // Two looks with DIFFERENT recipes (a delete matches name
      // AND recipe, so same-name looks stay distinct).
      await store.addLook('Keep', recipe);
      await store.addLook(
        'Drop',
        recipe.copyWith(brightness: -0.1),
      );
      // Delete the second by its own value.
      final shelf = await store.load();
      final after = await store.deleteLook(
        shelf.firstWhere((l) => l.name == 'Drop'),
      );
      expect(after.map((l) => l.name), ['Keep']);
      // Deleting a look that is not on the shelf changes nothing.
      final unchanged = await store.deleteLook(
        const SavedLook(name: 'Ghost', filter: recipe),
      );
      expect(unchanged.map((l) => l.name), ['Keep']);
    });
  });

  group('missing-LUT resolution', () {
    test('a gone LUT file: the look applies without it, the rest '
        'kept', () {
      // A look pointing at a LUT file that does not exist.
      const look = SavedLook(
        name: 'Gone LUT',
        filter: FilterSettings(
          lutPath: '/no/such/folder/gone.cube',
          lutName: 'gone.cube',
          intensity: 0.7,
          brightness: 0.15,
        ),
      );
      // The gap is detectable (the panels name it from this).
      expect(look.lutFileIsGone, isTrue);
      // The applied settings drop the LUT — path AND name...
      final applied = look.settingsToApply;
      expect(applied.hasLut, isFalse);
      expect(applied.lutPath, isNull);
      expect(applied.lutName, '');
      // ...and keep everything else exactly (no substitute grade
      // is invented: the preset stays none).
      expect(applied.preset, VideoFilterPreset.none);
      expect(applied.intensity, 0.7);
      expect(applied.brightness, 0.15);
    });

    test('a LUT file still there: the look applies whole',
        () async {
      // A real stand-in .cube file in a temp folder.
      final dir = await Directory.systemTemp.createTemp('looks_');
      addTearDown(() => dir.delete(recursive: true));
      final cube = File('${dir.path}/real.cube');
      await cube.writeAsString('TITLE "stand-in"\n');
      // A look pointing at that real file.
      final look = SavedLook(
        name: 'Real LUT',
        filter: FilterSettings(
          lutPath: cube.path,
          lutName: 'real.cube',
          intensity: 0.9,
        ),
      );
      // No gap, and the applied settings are the look itself.
      expect(look.lutFileIsGone, isFalse);
      expect(look.settingsToApply.hasLut, isTrue);
      expect(look.settingsToApply.lutPath, cube.path);
      expect(look.settingsToApply.intensity, 0.9);
    });

    test('a preset look never reports a missing LUT', () {
      // A plain preset look: no LUT slot in play at all.
      const look = SavedLook(name: 'Preset', filter: recipe);
      expect(look.lutFileIsGone, isFalse);
      // And it applies exactly as saved.
      expect(
        jsonEncode(look.settingsToApply.toJson()),
        jsonEncode(recipe.toJson()),
      );
    });
  });

  group('the apply layer', () {
    test('EditorState.setFilter lands a whole look in ONE undo '
        'step', () {
      // A bare video-editor state (its project starts neutral).
      final state = EditorState();
      expect(state.canUndo, isFalse);
      // Apply the whole recipe at once, as a tile tap does.
      state.setFilter(recipe);
      // Every part of the recipe is on the project...
      expect(state.project.filter.preset, VideoFilterPreset.vivid);
      expect(state.project.filter.intensity, 0.6);
      expect(state.project.filter.character, 0.25);
      expect(state.project.filter.brightness, 0.2);
      expect(state.project.filter.contrast, 1.1);
      // ...and exactly ONE undo brings the neutral look back —
      // the apply was a single commit, not one per slider.
      expect(state.canUndo, isTrue);
      state.undo();
      expect(state.project.filter.preset, VideoFilterPreset.none);
      expect(state.project.filter.brightness, 0);
      expect(state.canUndo, isFalse);
    });

    test('a photo edit carrying an applied look round-trips '
        'through PhotoStore', () async {
      // A real stand-in photo file (PhotoStore.load rightly
      // refuses a save whose photo file is gone).
      final dir = await Directory.systemTemp.createTemp('looks_');
      addTearDown(() => dir.delete(recursive: true));
      final photo = File('${dir.path}/one.jpg');
      await photo.writeAsBytes([1, 2, 3]);
      // The fake store the photo save lives in.
      final kv = MemoryKeyValueStore();
      final store = PhotoStore(kv);
      // The photo with the look applied the way the panel applies
      // it (the whole recipe becomes the edit's filter).
      final edit = PhotoEdit(
        sourcePath: photo.path,
        sourceWidth: 640,
        sourceHeight: 480,
        filter: recipe,
      );
      await store.save(edit);
      // The edit as remembered.
      final back = await store.load();
      expect(back, isNotNull);
      // The whole recipe survived the save: the photo editor
      // reopens with the look exactly as applied.
      expect(back!.filter.preset, VideoFilterPreset.vivid);
      expect(back.filter.intensity, 0.6);
      expect(back.filter.character, 0.25);
      expect(back.filter.brightness, 0.2);
      expect(back.filter.contrast, 1.1);
    });
  });
}
