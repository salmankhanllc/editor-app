// look_file_test.dart — unit tests for wave 35's look files:
// the pure writer/parser (a look survives the round trip
// byte-for-byte as settings), the strict envelope (wrong app,
// wrong kind, a future version and garbage all refuse), the LUT
// honesty (the file records the LUT's NAME, never its path; the
// import arrives with the LUT cleared and the rest kept), the
// store integration (an import lands on the shared shelf and
// the cap is honoured), and the cache-folder share service.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/look_file.dart';
import 'package:editor/storage/looks_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // A recipe exercising the whole model: a preset, both dose
  // axes, the three eq sliders, the tone pair, sharpen, warmth,
  // tint and the Levels trio.
  const recipe = FilterSettings(
    preset: VideoFilterPreset.warm,
    intensity: 0.6,
    character: 0.4,
    brightness: 0.12,
    contrast: 1.2,
    saturation: 0.9,
    highlights: 30,
    shadows: -20,
    sharpen: 40,
    warmth: 15,
    tint: -10,
    blackPoint: 10,
    midtones: -5,
    whitePoint: 25,
  );
  const look = SavedLook(name: 'Golden Tea', filter: recipe);

  group('writer/parser round trip', () {
    test('a look with preset, sliders and character survives '
        'byte-for-byte as settings', () {
      // Write the look out and read it back.
      final parsed = parseLookFile(buildLookFileJson(look));
      // It parses, under its own name, with no LUT involved.
      expect(parsed, isNotNull);
      expect(parsed!.look.name, 'Golden Tea');
      expect(parsed.usedLut, isFalse);
      expect(parsed.lutName, '');
      // The settings are byte-for-byte the recipe's own map.
      expect(
        jsonEncode(parsed.look.filter.toJson()),
        jsonEncode(recipe.toJson()),
      );
    });

    test('the file carries the strict envelope around the recipe',
        () {
      // The written document, decoded back.
      final doc = jsonDecode(buildLookFileJson(look))
          as Map<String, dynamic>;
      // The envelope fields, exactly as specified.
      expect(doc['app'], 'Editor');
      expect(doc['kind'], 'look');
      expect(doc['version'], 1);
      expect(doc['name'], 'Golden Tea');
      // The recipe rides inside, the shelf's own stored map.
      expect(doc['filter'], recipe.toJson());
    });
  });

  group('envelope refusals', () {
    // A valid file's text with some fields swapped out.
    String fileWith(Map<String, Object?> overrides) {
      final doc = <String, Object?>{
        'app': 'Editor',
        'kind': 'look',
        'version': 1,
        'name': 'Some Look',
        'filter': recipe.toJson(),
      }..addAll(overrides);
      return jsonEncode(doc);
    }

    test('a wrong kind refuses', () {
      expect(
        parseLookFile(fileWith({'kind': 'project-package'})),
        isNull,
      );
    });

    test('a wrong app refuses', () {
      expect(parseLookFile(fileWith({'app': 'OtherApp'})), isNull);
    });

    test('a future version refuses', () {
      expect(parseLookFile(fileWith({'version': 99})), isNull);
    });

    test('garbage refuses', () {
      expect(parseLookFile('this is not json at all'), isNull);
      expect(parseLookFile(''), isNull);
    });

    test('a JSON list refuses (the envelope must be a map)', () {
      expect(parseLookFile('[1, 2, 3]'), isNull);
    });

    test('a missing or blank name refuses', () {
      expect(parseLookFile(fileWith({'name': ''})), isNull);
      expect(parseLookFile(fileWith({'name': '   '})), isNull);
      // No name key at all.
      final doc = <String, Object?>{
        'app': 'Editor',
        'kind': 'look',
        'version': 1,
        'filter': recipe.toJson(),
      };
      expect(parseLookFile(jsonEncode(doc)), isNull);
    });

    test('a missing recipe refuses', () {
      final doc = <String, Object?>{
        'app': 'Editor',
        'kind': 'look',
        'version': 1,
        'name': 'Some Look',
      };
      expect(parseLookFile(jsonEncode(doc)), isNull);
    });

    test('an unparseable recipe refuses', () {
      // The lenient reader still needs its core numbers: a
      // recipe map without them throws inside fromJson, and the
      // file refuses rather than half-loading.
      expect(
        parseLookFile(fileWith({
          'filter': {'preset': 'warm'},
        })),
        isNull,
      );
    });
  });

  group('LUT honesty', () {
    // A look graded through a LUT, with hand adjustments too.
    const lutRecipe = FilterSettings(
      lutPath: '/data/user/0/com.sal.editor/luts/warm.cube',
      lutName: 'warm.cube',
      intensity: 0.8,
      brightness: 0.1,
      warmth: 20,
    );
    const lutLook = SavedLook(name: 'Film Warm', filter: lutRecipe);

    test('the file records the LUT name and never the path', () {
      // The written document's recipe map.
      final doc = jsonDecode(buildLookFileJson(lutLook))
          as Map<String, dynamic>;
      final filter = doc['filter'] as Map<String, dynamic>;
      // The path is emptied (it names a file on the sender's
      // phone); the display name is what the file records.
      expect(filter['lutPath'], isNull);
      expect(filter['lutName'], 'warm.cube');
      // Everything else in the recipe rides unchanged.
      expect(filter['intensity'], 0.8);
      expect(filter['brightness'], 0.1);
      expect(filter['warmth'], 20.0);
    });

    test('the import arrives with the LUT cleared and the rest '
        'kept', () {
      // Read the written file back.
      final parsed = parseLookFile(buildLookFileJson(lutLook));
      expect(parsed, isNotNull);
      // The gap is flagged, with the recorded name.
      expect(parsed!.usedLut, isTrue);
      expect(parsed.lutName, 'warm.cube');
      // The arriving recipe: no LUT (neither path nor name), and
      // every other value exactly the sender's — wave 13's
      // clearLut behaviour, byte-for-byte.
      expect(parsed.look.filter.hasLut, isFalse);
      expect(parsed.look.filter.lutName, '');
      expect(
        jsonEncode(parsed.look.filter.toJson()),
        jsonEncode(lutRecipe.copyWith(clearLut: true).toJson()),
      );
    });

    test('a copied file still carrying a path never keeps it',
        () {
      // A hand-copied file whose recipe still names the sender's
      // path: the import must clear it, not store a foreign path.
      final doc = <String, Object?>{
        'app': 'Editor',
        'kind': 'look',
        'version': 1,
        'name': 'Copied',
        'filter': lutRecipe.toJson(),
      };
      final parsed = parseLookFile(jsonEncode(doc));
      expect(parsed, isNotNull);
      expect(parsed!.usedLut, isTrue);
      expect(parsed.look.filter.lutPath, isNull);
      expect(parsed.look.filter.hasLut, isFalse);
    });
  });

  group('file name', () {
    test('the look name, made safe, with the look ending', () {
      expect(lookFileName('My Look 1'), 'My_Look_1.editorlook.json');
      expect(lookFileName('a/b:c'), 'a_b_c.editorlook.json');
      // A name that sanitises to nothing still gets a name.
      expect(lookFileName('   '), 'look.editorlook.json');
    });
  });

  group('store integration', () {
    test('an imported look lands on the shared shelf', () async {
      // The shelf over the in-memory store.
      final store = LooksStore(MemoryKeyValueStore());
      // Parse a written file and save the parse, as the panels do.
      final parsed = parseLookFile(buildLookFileJson(look))!;
      await store.addLook(parsed.look.name, parsed.look.filter);
      // The shelf holds it, recipe intact.
      final shelf = await store.load();
      expect(shelf, hasLength(1));
      expect(shelf.single.name, 'Golden Tea');
      expect(
        jsonEncode(shelf.single.filter.toJson()),
        jsonEncode(recipe.toJson()),
      );
    });

    test('the cap is honoured: an import past 24 pushes the '
        'oldest out', () async {
      // A full shelf: 24 looks, "Look 1" the oldest.
      final store = LooksStore(MemoryKeyValueStore());
      for (var i = 1; i <= LooksStore.maxLooks; i++) {
        await store.addLook('Look $i', recipe);
      }
      // Bring one more in, through the file.
      final parsed = parseLookFile(buildLookFileJson(look))!;
      final shelf =
          await store.addLook(parsed.look.name, parsed.look.filter);
      // Still capped, the import in front, the oldest gone.
      expect(shelf, hasLength(LooksStore.maxLooks));
      expect(shelf.first.name, 'Golden Tea');
      expect(shelf.any((l) => l.name == 'Look 1'), isFalse);
    });
  });

  group('AppLookShareService', () {
    test('writes the look file into the cache folder and reads '
        'it back', () async {
      // A real temp folder standing in for the app's cache.
      final dir =
          await Directory.systemTemp.createTemp('look_file_test_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final service =
          AppLookShareService(cacheDirPath: () async => dir.path);
      // Write the look out.
      final file = await service.writeShareFile(look);
      // It landed under the look's own file name, in the folder.
      expect(file.path, '${dir.path}/Golden_Tea.editorlook.json');
      expect(await file.exists(), isTrue);
      // And it reads back as the same look.
      final parsed = await service.readLookFile(file.path);
      expect(parsed, isNotNull);
      expect(parsed!.look.name, 'Golden Tea');
      expect(
        jsonEncode(parsed.look.filter.toJson()),
        jsonEncode(recipe.toJson()),
      );
    });

    test('an unreadable pick reads as not-a-look (null)', () async {
      final service =
          AppLookShareService(cacheDirPath: () async => '/unused');
      expect(await service.readLookFile('/no/such/file.json'), isNull);
    });

    test('no cache folder refuses in plain words', () async {
      // A platform that cannot name a cache folder.
      final service =
          AppLookShareService(cacheDirPath: () async => null);
      await expectLater(
        service.writeShareFile(look),
        throwsA(
          isA<LookFileException>().having(
            (e) => e.message,
            'message',
            'There is no room to save the look file on this phone.',
          ),
        ),
      );
    });
  });
}
