// photo_edit_file_test.dart — unit tests for wave 38's photo
// edit files: the pure writer/parser (a fully-loaded edit
// survives the round trip minus the paths), the strict envelope
// (wrong app, wrong kind, a future version and garbage all
// refuse), the path honesty (the photo itself never travels;
// the double exposure's photo is stripped with its gap named;
// the LUT rule is the look file's — name recorded, path never
// travels, import cleared), the Replay composition (only the
// base photo changes), and the cache-folder share service.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/background_settings.dart';
import 'package:editor/models/double_exposure.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/photo_colour.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/photo_edit_file.dart';
import 'package:flutter_test/flutter_test.dart';

// An edit exercising the whole model: a preset with sliders, a
// fix, deep colour, a title, a sticker, a fixed canvas, a turn,
// a flip, a background, a straighten, a double exposure and the
// PNG save format — on a photo that lives on the SENDER's phone.
const loadedEdit = PhotoEdit(
  sourcePath: '/sender/photos/beach.jpg',
  sourceWidth: 4000,
  sourceHeight: 3000,
  filter: FilterSettings(
    preset: VideoFilterPreset.warm,
    intensity: 0.6,
    brightness: 0.12,
    warmth: 15,
    blackPoint: 10,
  ),
  fix: FixSettings(denoise: 40, autoLight: true),
  colour: PhotoColourSettings(vibrance: 20, mixReds: 15, grain: 10),
  title: TitleSettings(
    text: 'Beach Day',
    position: TitlePosition.bottom,
    size: TitleSize.large,
  ),
  sticker: StickerSettings(emoji: '🔥'),
  canvas: PhotoCanvas.portrait45,
  quarterTurns: 1,
  flipH: true,
  background: BackgroundSettings(fill: BackgroundFill.blur),
  straighten: -8,
  doubleExposure: DoubleExposureSettings(
    secondPath: '/sender/photos/sky.jpg',
    blendMode: PhotoBlendMode.multiply,
    opacity: 70,
  ),
  saveFormat: PhotoSaveFormat.png,
);

// Builds a whole edit-file document around a payload, so the
// refusal tests can break one envelope field at a time.
String fileWith(Map<String, Object?> editPayload) {
  return jsonEncode(<String, Object?>{
    'app': 'Editor',
    'kind': 'photo-edit',
    'version': 1,
    'name': 'Some Edit',
    'edit': editPayload,
  });
}

void main() {
  group('writer/parser round trip', () {
    test('a fully-loaded edit survives minus the paths', () {
      // Write the edit out and read it back.
      final parsed =
          parsePhotoEditFile(buildPhotoEditFileJson('Golden Hour', loadedEdit));
      // It parses, under its own name.
      expect(parsed, isNotNull);
      expect(parsed!.name, 'Golden Hour');
      expect(parsed.usedLut, isFalse);
      expect(parsed.lutName, '');
      // The exposure's photo stayed behind (named by the flag).
      expect(parsed.hadExposurePhoto, isTrue);
      // The edit itself: byte-for-byte the sender's own map,
      // once the three path facts are taken out of both sides —
      // the photo's identity (empty path, no size) and the
      // exposure's second photo (gone; mode and strength kept).
      final expected = loadedEdit.toJson();
      expected['sourcePath'] = '';
      expected['sourceWidth'] = 0;
      expected['sourceHeight'] = 0;
      (expected['doubleExposure'] as Map<String, dynamic>)['secondPath'] =
          null;
      expect(
        jsonEncode(parsed.edit.toJson()),
        jsonEncode(expected),
      );
      // And the parsed edit indeed names no photo at all.
      expect(parsed.edit.sourcePath, '');
      expect(parsed.edit.doubleExposure.isActive, isFalse);
      expect(parsed.edit.doubleExposure.blendMode, PhotoBlendMode.multiply);
      expect(parsed.edit.doubleExposure.opacity, 70);
    });

    test('the file carries the strict envelope around the payload',
        () {
      // The written document, decoded.
      final doc = jsonDecode(buildPhotoEditFileJson('My Edit', loadedEdit))
          as Map<String, dynamic>;
      expect(doc['app'], 'Editor');
      expect(doc['kind'], 'photo-edit');
      expect(doc['version'], 1);
      expect(doc['name'], 'My Edit');
      expect(doc['edit'], isA<Map<String, dynamic>>());
    });

    test('the writer strips the photo path and size outright', () {
      // The written payload, decoded.
      final doc = jsonDecode(buildPhotoEditFileJson('My Edit', loadedEdit))
          as Map<String, dynamic>;
      final edit = doc['edit'] as Map<String, dynamic>;
      // No trace of the sender's photo: no keys, and the path
      // string appears nowhere in the whole file text.
      expect(edit.containsKey('sourcePath'), isFalse);
      expect(edit.containsKey('sourceWidth'), isFalse);
      expect(edit.containsKey('sourceHeight'), isFalse);
      expect(
        buildPhotoEditFileJson('My Edit', loadedEdit),
        isNot(contains('/sender/photos/beach.jpg')),
      );
      // The exposure's path is emptied, its trace flag set, and
      // its path string likewise appears nowhere.
      final exposure = edit['doubleExposure'] as Map<String, dynamic>;
      expect(exposure['secondPath'], isNull);
      expect(exposure['hadSecondPhoto'], isTrue);
      expect(
        buildPhotoEditFileJson('My Edit', loadedEdit),
        isNot(contains('/sender/photos/sky.jpg')),
      );
    });

    test('an edit with no exposure photo sets no trace flag', () {
      // A plain edit: no second photo was ever chosen.
      const plain = PhotoEdit(sourcePath: '/sender/photos/plain.jpg');
      final parsed =
          parsePhotoEditFile(buildPhotoEditFileJson('Plain', plain));
      expect(parsed, isNotNull);
      expect(parsed!.hadExposurePhoto, isFalse);
      expect(parsed.edit.doubleExposure.secondPath, isNull);
    });
  });

  group('envelope refusals', () {
    // A minimal sound payload the lenient reader accepts.
    final payload = <String, Object?>{'sourcePath': '/x.jpg'};

    test('a wrong kind refuses (a look file is not an edit file)',
        () {
      final doc = jsonDecode(fileWith(payload)) as Map<String, dynamic>;
      doc['kind'] = 'look';
      expect(parsePhotoEditFile(jsonEncode(doc)), isNull);
    });

    test('a wrong app refuses', () {
      final doc = jsonDecode(fileWith(payload)) as Map<String, dynamic>;
      doc['app'] = 'OtherApp';
      expect(parsePhotoEditFile(jsonEncode(doc)), isNull);
    });

    test('a future version refuses', () {
      final doc = jsonDecode(fileWith(payload)) as Map<String, dynamic>;
      doc['version'] = 99;
      expect(parsePhotoEditFile(jsonEncode(doc)), isNull);
    });

    test('garbage refuses', () {
      expect(parsePhotoEditFile('this is not json'), isNull);
      expect(parsePhotoEditFile(''), isNull);
    });

    test('a JSON list refuses (the envelope must be a map)', () {
      expect(parsePhotoEditFile('[1, 2, 3]'), isNull);
    });

    test('a missing or blank name refuses', () {
      final noName = jsonDecode(fileWith(payload)) as Map<String, dynamic>;
      noName.remove('name');
      expect(parsePhotoEditFile(jsonEncode(noName)), isNull);
      final blankName = jsonDecode(fileWith(payload)) as Map<String, dynamic>;
      blankName['name'] = '   ';
      expect(parsePhotoEditFile(jsonEncode(blankName)), isNull);
    });

    test('a missing payload refuses', () {
      final doc = <String, Object?>{
        'app': 'Editor',
        'kind': 'photo-edit',
        'version': 1,
        'name': 'Some Edit',
      };
      expect(parsePhotoEditFile(jsonEncode(doc)), isNull);
    });

    test('an unparseable payload refuses', () {
      // The lenient reader still needs the filter model's core
      // numbers: a filter map without them throws inside
      // fromJson, and the file refuses rather than half-loading.
      expect(
        parsePhotoEditFile(fileWith({
          'filter': {'preset': 'warm'},
        })),
        isNull,
      );
    });

    test('a copied file naming foreign paths never keeps them', () {
      // A hand-copied file that still carries the sender's
      // paths (photo, exposure): the parse succeeds, but every
      // foreign path is gone from the result.
      final parsed = parsePhotoEditFile(fileWith({
        'sourcePath': '/someone/else/photo.jpg',
        'sourceWidth': 999,
        'sourceHeight': 888,
        'doubleExposure': {
          'secondPath': '/someone/else/sky.jpg',
          'blendMode': 'screen',
          'opacity': 50,
        },
      }));
      expect(parsed, isNotNull);
      expect(parsed!.edit.sourcePath, '');
      expect(parsed.edit.sourceWidth, 0);
      expect(parsed.edit.sourceHeight, 0);
      expect(parsed.edit.doubleExposure.secondPath, isNull);
      // The exposure gap is still named (a path means there WAS
      // a second photo).
      expect(parsed.hadExposurePhoto, isTrue);
    });
  });

  group('LUT honesty', () {
    // An edit graded through a LUT, with hand adjustments too.
    const lutEdit = PhotoEdit(
      sourcePath: '/sender/photos/film.jpg',
      filter: FilterSettings(
        lutPath: '/data/user/0/com.sal.editor/luts/warm.cube',
        lutName: 'warm.cube',
        intensity: 0.8,
        brightness: 0.1,
      ),
    );

    test('the file records the LUT name and never the path', () {
      // The written document's filter map.
      final doc = jsonDecode(buildPhotoEditFileJson('Film', lutEdit))
          as Map<String, dynamic>;
      final filter = (doc['edit'] as Map<String, dynamic>)['filter']
          as Map<String, dynamic>;
      expect(filter['lutName'], 'warm.cube');
      expect(filter['lutPath'], isNull);
      expect(
        buildPhotoEditFileJson('Film', lutEdit),
        isNot(contains('/data/user/0/com.sal.editor/luts/warm.cube')),
      );
    });

    test('the import arrives with the LUT cleared, the rest kept',
        () {
      final parsed =
          parsePhotoEditFile(buildPhotoEditFileJson('Film', lutEdit));
      expect(parsed, isNotNull);
      expect(parsed!.usedLut, isTrue);
      expect(parsed.lutName, 'warm.cube');
      // The LUT is gone from the recipe; the rest is untouched.
      expect(parsed.edit.filter.hasLut, isFalse);
      expect(parsed.edit.filter.lutName, '');
      expect(parsed.edit.filter.intensity, 0.8);
      expect(parsed.edit.filter.brightness, 0.1);
    });
  });

  group('file names', () {
    test('the name is sanitised and ends .editorphoto.json', () {
      expect(photoEditFileName('My Edit'), 'My_Edit.editorphoto.json');
      expect(
        photoEditFileName('Golden Hour!'),
        'Golden_Hour_.editorphoto.json',
      );
      expect(photoEditFileName('   '), 'edit.editorphoto.json');
    });
  });

  group('replay composition', () {
    test('only the base photo changes; every setting rides along',
        () {
      // Replay, as the screen composes it: the same edit with a
      // new base identity (path + size) and nothing else.
      final replayed = loadedEdit.copyWith(
        sourcePath: '/receiver/photos/next.jpg',
        sourceWidth: 3000,
        sourceHeight: 2000,
      );
      // The two saves' maps differ in exactly the three base
      // keys — the double exposure's second photo included in
      // "unchanged": it is part of the edit's look.
      final before = loadedEdit.toJson();
      final after = replayed.toJson();
      for (final key in before.keys) {
        if (key == 'sourcePath' ||
            key == 'sourceWidth' ||
            key == 'sourceHeight') {
          continue;
        }
        expect(after[key], before[key], reason: 'key $key changed');
      }
      expect(after['sourcePath'], '/receiver/photos/next.jpg');
      expect(after['sourceWidth'], 3000);
      expect(after['sourceHeight'], 2000);
      expect(replayed.doubleExposure.secondPath, '/sender/photos/sky.jpg');
    });
  });

  group('share service', () {
    // A real temp folder stands in for the app cache.
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('photo_edit_file_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('writes into the cache folder and reads back', () async {
      // The real service over the injected cache folder.
      final service = AppPhotoEditShareService(
        cacheDirPath: () async => dir.path,
      );
      final file = await service.writeShareFile('Golden Hour', loadedEdit);
      // The file is where the service said, under the edit's
      // own file name, and it parses back to the same edit.
      expect(file.path, '${dir.path}/Golden_Hour.editorphoto.json');
      expect(await file.exists(), isTrue);
      final parsed = await service.readPhotoEditFile(file.path);
      expect(parsed, isNotNull);
      expect(parsed!.name, 'Golden Hour');
      expect(parsed.hadExposurePhoto, isTrue);
    });

    test('no cache folder refuses with the plain line', () async {
      // A platform that cannot answer its cache folder.
      final service = AppPhotoEditShareService(
        cacheDirPath: () async => null,
      );
      await expectLater(
        service.writeShareFile('X', loadedEdit),
        throwsA(
          isA<PhotoEditFileException>().having(
            (e) => e.message,
            'message',
            'There is no room to save the edit file on this phone.',
          ),
        ),
      );
    });

    test('an unreadable pick reads as not an edit file', () async {
      final service = AppPhotoEditShareService(
        cacheDirPath: () async => dir.path,
      );
      expect(
        await service.readPhotoEditFile('${dir.path}/missing.json'),
        isNull,
      );
    });
  });
}
