// project_package_test.dart — Project packages (wave 15): the
// pure-Dart stored-ZIP container, the media-reference scan and
// rewrite over a project payload, the export plan (measured
// BEFORE anything is built), the manifest refusals, and the
// full export → import round trip on a synthetic project with
// two clips, a song and a LUT.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/project_package.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/project_library.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A scratch folder for one test, removed when the test ends.
Directory scratch(String label) {
  // A fresh temp folder under the system's temp.
  final dir = Directory.systemTemp.createTempSync('editor_pkg_${label}_');
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

// Writes a file with the given bytes inside [dir] and returns it.
File writeFile(Directory dir, String name, List<int> bytes) {
  // The file, written in one go.
  final file = File('${dir.path}/$name');
  file.writeAsBytesSync(bytes);
  return file;
}

// Deep equality for JSON-shaped values (maps, lists, scalars) —
// the round-trip law compares whole payloads, and a stored
// payload's key order is not part of its meaning.
bool deepEquals(Object? a, Object? b) {
  // Maps: same keys, deeply equal values.
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !deepEquals(a[key], b[key])) {
        return false;
      }
    }
    return true;
  }
  // Lists: same length, deeply equal items in order.
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  // Scalars (and null): plain equality.
  return a == b;
}

// A package service working over two scratch folders.
AppProjectPackageService serviceOver(Directory filesDir, Directory cacheDir) {
  return AppProjectPackageService(
    filesDirPath: () async => filesDir.path,
    cacheDirPath: () async => cacheDir.path,
  );
}

// A synthetic project payload: two clips (from two files), a
// song, and a LUT — every path-bearing field a project has.
Map<String, dynamic> syntheticPayload({
  required File clipA,
  required File clipB,
  required File song,
  required File lut,
}) {
  // One clip value over the given file.
  Clip clip(String id, File file, String name) => Clip(
        id: id,
        sourcePath: file.path,
        fileName: name,
        sourceDuration: const Duration(seconds: 8),
        trimStart: Duration.zero,
        trimEnd: const Duration(seconds: 8),
      );
  // The project, through the real models so its JSON shape is
  // the app's own.
  return Project(
    clips: [clip('a', clipA, 'beach.mp4'), clip('b', clipB, 'hill.mp4')],
    audio: AudioSettings(musicPath: song.path, musicName: 'song.mp3'),
    filter: FilterSettings(lutPath: lut.path, lutName: 'warm.cube'),
  ).toJson();
}

void main() {
  group('crc32', () {
    test('matches the standard check value', () {
      // "123456789" is the CRC-32 catalogue's check string.
      expect(crc32Of(utf8.encode('123456789')), 0xCBF43926);
    });

    test('of a file equals of its bytes', () async {
      // A scratch file with known content.
      final dir = scratch('crc');
      final file = writeFile(dir, 'data.bin', utf8.encode('123456789'));
      // The streamed file checksum is the same number.
      final found = await crc32OfFile(file);
      expect(found.crc, 0xCBF43926);
      expect(found.length, 9);
    });
  });

  group('stored ZIP', () {
    test('bytes and file entries round-trip whole', () async {
      // The archive and its file entry's source.
      final dir = scratch('zip');
      final source = writeFile(dir, 'clip.mp4', List.filled(5000, 7));
      final zipFile = File('${dir.path}/out.zip');
      await writeStoredZip(zipFile, [
        ZipBytesEntry('package.json', utf8.encode('{"app":"Editor"}')),
        ZipFileEntry('media/0_clip.mp4', source),
      ]);
      // Open it back and read both entries.
      final reader = await StoredZipReader.open(zipFile);
      expect(
        reader.entryNames,
        ['package.json', 'media/0_clip.mp4'],
      );
      expect(
        utf8.decode(await reader.readEntry('package.json')),
        '{"app":"Editor"}',
      );
      // The file entry extracts byte for byte.
      final extracted = File('${dir.path}/copy.mp4');
      await reader.extractEntry('media/0_clip.mp4', extracted);
      expect(await extracted.readAsBytes(), await source.readAsBytes());
    });

    test('a non-ZIP file is refused at open', () async {
      // Plain text wearing a .zip name.
      final dir = scratch('zipbad');
      final fake = writeFile(dir, 'fake.zip', utf8.encode('not a zip'));
      await expectLater(
        StoredZipReader.open(fake),
        throwsA(isA<ZipFormatException>()),
      );
    });

    test('a damaged entry fails its checksum', () async {
      // A one-entry archive whose data byte is then flipped.
      final dir = scratch('zipcrc');
      final zipFile = File('${dir.path}/out.zip');
      await writeStoredZip(zipFile, [
        ZipBytesEntry('note.txt', utf8.encode('hello world')),
      ]);
      // Flip one byte inside the entry's data (found by
      // searching for the text itself in the archive bytes).
      final bytes = await zipFile.readAsBytes();
      var dataAt = -1;
      final textBytes = utf8.encode('hello world');
      for (var i = 0; i + textBytes.length <= bytes.length; i++) {
        if (bytes.sublist(i, i + textBytes.length).join(',') ==
            textBytes.join(',')) {
          dataAt = i;
          break;
        }
      }
      expect(dataAt, greaterThanOrEqualTo(0));
      bytes[dataAt] = bytes[dataAt] ^ 0xFF;
      await zipFile.writeAsBytes(bytes);
      // The read refuses: the checksum no longer matches.
      final reader = await StoredZipReader.open(zipFile);
      await expectLater(
        reader.readEntry('note.txt'),
        throwsA(isA<ZipFormatException>()),
      );
    });

    test('a compressed entry is refused at open', () async {
      // A stored archive with its method fields patched to 8
      // (deflate): the directory read must refuse it.
      final dir = scratch('zipdef');
      final zipFile = File('${dir.path}/out.zip');
      await writeStoredZip(zipFile, [
        ZipBytesEntry('note.txt', utf8.encode('hello')),
      ]);
      final bytes = await zipFile.readAsBytes();
      // The local header's method sits at offset 8.
      bytes[8] = 8;
      // The central record's method: find the record signature.
      for (var i = 0; i + 4 <= bytes.length; i++) {
        if (bytes[i] == 0x50 &&
            bytes[i + 1] == 0x4B &&
            bytes[i + 2] == 0x01 &&
            bytes[i + 3] == 0x02) {
          bytes[i + 10] = 8;
          break;
        }
      }
      await zipFile.writeAsBytes(bytes);
      await expectLater(
        StoredZipReader.open(zipFile),
        throwsA(isA<ZipFormatException>()),
      );
    });
  });

  group('media references', () {
    test('scan order is clips, music, LUT — deduplicated', () {
      // A payload whose two clips share one source file.
      final payload = <String, dynamic>{
        'clips': [
          {'sourcePath': '/v/a.mp4', 'fileName': 'a.mp4'},
          {'sourcePath': '/v/a.mp4', 'fileName': 'a.mp4'},
          {'sourcePath': '/v/b.mp4', 'fileName': 'b.mp4'},
        ],
        'audio': {'musicPath': '/m/song.mp3', 'musicName': 'song.mp3'},
        'filter': {'lutPath': '/l/warm.cube', 'lutName': 'warm.cube'},
      };
      final refs = scanMediaRefs(payload);
      // Four references — the shared source travels once — in
      // the fixed order: clips, then the music, then the LUT.
      expect(
        refs.map((r) => r.path).toList(),
        ['/v/a.mp4', '/v/b.mp4', '/m/song.mp3', '/l/warm.cube'],
      );
      // Entry names follow the same scan order.
      expect(
        refs.map((r) => r.entryName).toList(),
        [
          'media/0_a.mp4',
          'media/1_b.mp4',
          'media/2_song.mp3',
          'media/3_warm.cube',
        ],
      );
    });

    test('scan names entries in order and keeps display names', () {
      // One of each kind of reference.
      final payload = <String, dynamic>{
        'clips': [
          {'sourcePath': '/v/a.mp4', 'fileName': 'a.mp4'},
        ],
        'audio': {'musicPath': '/m/song.mp3', 'musicName': 'song.mp3'},
        'filter': {'lutPath': '/l/warm.cube', 'lutName': 'warm.cube'},
      };
      final refs = scanMediaRefs(payload);
      expect(refs.length, 3);
      expect(refs[0].entryName, 'media/0_a.mp4');
      expect(refs[1].entryName, 'media/1_song.mp3');
      expect(refs[2].entryName, 'media/2_warm.cube');
      expect(refs[1].displayName, 'song.mp3');
    });

    test('rewrite moves paths both ways', () {
      // A payload with one of each reference.
      Map<String, dynamic> payload() => <String, dynamic>{
            'clips': [
              {'sourcePath': '/v/a.mp4', 'fileName': 'a.mp4'},
            ],
            'audio': {'musicPath': '/m/song.mp3', 'musicName': 'song.mp3'},
            'filter': {'lutPath': null, 'lutName': ''},
          };
      // Outward: phone paths become entry names.
      final outward = payload();
      rewriteMediaPaths(outward, {
        '/v/a.mp4': 'media/0_a.mp4',
        '/m/song.mp3': 'media/1_song.mp3',
      });
      expect((outward['clips'] as List).single['sourcePath'], 'media/0_a.mp4');
      expect((outward['audio'] as Map)['musicPath'], 'media/1_song.mp3');
      // Inward: entry names become the unpacked phone paths.
      rewriteMediaPaths(outward, {
        'media/0_a.mp4': '/files/imported/p1/media/0_a.mp4',
        'media/1_song.mp3': '/files/imported/p1/media/1_song.mp3',
      });
      expect(
        (outward['clips'] as List).single['sourcePath'],
        '/files/imported/p1/media/0_a.mp4',
      );
      expect(
        (outward['audio'] as Map)['musicPath'],
        '/files/imported/p1/media/1_song.mp3',
      );
    });
  });

  group('export plan and build', () {
    test('the plan measures present and missing before any build',
        () async {
      // Two real files and one path that names nothing.
      final dir = scratch('plan');
      final clipFile = writeFile(dir, 'beach.mp4', List.filled(100, 1));
      final payload = <String, dynamic>{
        'clips': [
          {'sourcePath': clipFile.path, 'fileName': 'beach.mp4'},
          {'sourcePath': '${dir.path}/gone.mp4', 'fileName': 'gone.mp4'},
        ],
        'audio': {'musicPath': null, 'musicName': ''},
        'filter': {'lutPath': null, 'lutName': ''},
      };
      final plan = await serviceOver(dir, dir).planExport(payload);
      // One present (100 bytes), one missing, named.
      expect(plan.presentCount, 1);
      expect(plan.totalBytes, 100);
      expect(plan.missing.length, 1);
      expect(plan.missing.single.ref.displayName, 'gone.mp4');
    });

    test('the built package holds manifest, project and media',
        () async {
      // The full synthetic project, all files real.
      final dir = scratch('build');
      final payload = syntheticPayload(
        clipA: writeFile(dir, 'beach.mp4', List.filled(64, 3)),
        clipB: writeFile(dir, 'hill.mp4', List.filled(32, 4)),
        song: writeFile(dir, 'song.mp3', List.filled(16, 5)),
        lut: writeFile(dir, 'warm.cube', utf8.encode('LUT_3D_SIZE 2')),
      );
      final service = serviceOver(dir, dir);
      final plan = await service.planExport(payload);
      final zipFile = await service.buildExport(
        projectName: 'Beach Trip',
        payloadJson: payload,
        plan: plan,
      );
      // The archive's entries, in build order.
      final reader = await StoredZipReader.open(zipFile);
      expect(reader.entryNames, [
        'package.json',
        'project.json',
        'media/0_beach.mp4',
        'media/1_hill.mp4',
        'media/2_song.mp3',
        'media/3_warm.cube',
      ]);
      // The manifest says what the file is.
      final manifest = jsonDecode(
        utf8.decode(await reader.readEntry('package.json')),
      ) as Map<String, dynamic>;
      expect(manifest['app'], 'Editor');
      expect(manifest['kind'], 'project-package');
      expect(manifest['version'], 1);
      expect(manifest['projectName'], 'Beach Trip');
      // The travelling project points at entry names, never at
      // this phone's paths.
      final travelling = jsonDecode(
        utf8.decode(await reader.readEntry('project.json')),
      ) as Map<String, dynamic>;
      final clips = travelling['clips'] as List;
      expect(clips[0]['sourcePath'], 'media/0_beach.mp4');
      expect(clips[1]['sourcePath'], 'media/1_hill.mp4');
      expect((travelling['audio'] as Map)['musicPath'], 'media/2_song.mp3');
      expect((travelling['filter'] as Map)['lutPath'], 'media/3_warm.cube');
    });

    test('a missing file is absent from the package but named in it',
        () async {
      // One real clip and one whose file is not on the phone.
      final dir = scratch('missing');
      final real = writeFile(dir, 'beach.mp4', List.filled(10, 9));
      final payload = <String, dynamic>{
        'clips': [
          {'sourcePath': real.path, 'fileName': 'beach.mp4'},
          {'sourcePath': '${dir.path}/gone.mp4', 'fileName': 'gone.mp4'},
        ],
        'audio': {'musicPath': null, 'musicName': ''},
        'filter': {'lutPath': null, 'lutName': ''},
      };
      final service = serviceOver(dir, dir);
      final plan = await service.planExport(payload);
      final zipFile = await service.buildExport(
        projectName: 'Gaps',
        payloadJson: payload,
        plan: plan,
      );
      final reader = await StoredZipReader.open(zipFile);
      // Only the real file travelled...
      expect(reader.hasEntry('media/0_beach.mp4'), isTrue);
      expect(reader.hasEntry('media/1_gone.mp4'), isFalse);
      // ...but the travelling project still names the gap by its
      // entry name, so an import counts it instead of inheriting
      // this phone's path.
      final travelling = jsonDecode(
        utf8.decode(await reader.readEntry('project.json')),
      ) as Map<String, dynamic>;
      expect(
        (travelling['clips'] as List)[1]['sourcePath'],
        'media/1_gone.mp4',
      );
    });

    test('building twice keeps both packages', () async {
      // The cache must not overwrite an earlier share.
      final dir = scratch('twice');
      final payload = <String, dynamic>{
        'clips': const [],
        'audio': {'musicPath': null, 'musicName': ''},
        'filter': {'lutPath': null, 'lutName': ''},
      };
      final service = serviceOver(dir, dir);
      final plan = await service.planExport(payload);
      final first = await service.buildExport(
        projectName: 'Same Name',
        payloadJson: payload,
        plan: plan,
      );
      final second = await service.buildExport(
        projectName: 'Same Name',
        payloadJson: payload,
        plan: plan,
      );
      expect(first.path, isNot(second.path));
      expect(await first.exists(), isTrue);
      expect(await second.exists(), isTrue);
    });
  });

  group('import refusals', () {
    // Imports [file] into a fresh library and returns the thrown
    // package exception's message (failing the test if none).
    Future<String> refusalFor(File file, Directory dir) async {
      // A fresh library over a memory store.
      final library = ProjectLibrary(MemoryKeyValueStore());
      try {
        await serviceOver(dir, dir).importPackage(
          packagePath: file.path,
          library: library,
        );
      } on ProjectPackageException catch (e) {
        return e.message;
      }
      fail('the import should have been refused');
    }

    test('a plain file is not a package', () async {
      final dir = scratch('refuse1');
      final file = writeFile(dir, 'notes.zip', utf8.encode('hello'));
      expect(
        await refusalFor(file, dir),
        'This file is not an Editor project package.',
      );
    });

    test('a ZIP without a manifest is not a package', () async {
      final dir = scratch('refuse2');
      final file = File('${dir.path}/bare.zip');
      await writeStoredZip(file, [
        ZipBytesEntry('project.json', utf8.encode('{}')),
      ]);
      expect(
        await refusalFor(file, dir),
        'This file is not an Editor project package.',
      );
    });

    test('a manifest of the wrong kind is refused', () async {
      final dir = scratch('refuse3');
      final file = File('${dir.path}/wrong.zip');
      await writeStoredZip(file, [
        ZipBytesEntry(
          'package.json',
          utf8.encode(jsonEncode({
            'app': 'Editor',
            'kind': 'something-else',
            'version': 1,
            'projectName': 'X',
          })),
        ),
        ZipBytesEntry('project.json', utf8.encode('{}')),
      ]);
      expect(
        await refusalFor(file, dir),
        'This file is not an Editor project package.',
      );
    });

    test('a manifest of a newer version is refused', () async {
      final dir = scratch('refuse4');
      final file = File('${dir.path}/future.zip');
      await writeStoredZip(file, [
        ZipBytesEntry(
          'package.json',
          utf8.encode(jsonEncode({
            'app': 'Editor',
            'kind': 'project-package',
            'version': 2,
            'projectName': 'X',
          })),
        ),
        ZipBytesEntry('project.json', utf8.encode('{}')),
      ]);
      expect(
        await refusalFor(file, dir),
        'This file is not an Editor project package.',
      );
    });

    test('a sound manifest with a broken project is damaged, '
        'not refused', () async {
      final dir = scratch('refuse5');
      final file = File('${dir.path}/damaged.zip');
      await writeStoredZip(file, [
        ZipBytesEntry(
          'package.json',
          utf8.encode(jsonEncode({
            'app': 'Editor',
            'kind': 'project-package',
            'version': 1,
            'projectName': 'X',
          })),
        ),
        ZipBytesEntry('project.json', utf8.encode('not json at all')),
      ]);
      expect(
        await refusalFor(file, dir),
        'This package is damaged — its project could not be read.',
      );
    });
  });

  group('the round trip', () {
    test('export then import reproduces the project', () async {
      // The sender's world: real media files in one folder.
      final sender = scratch('sender');
      final clipA = writeFile(sender, 'beach.mp4', List.filled(111, 3));
      final clipB = writeFile(sender, 'hill.mp4', List.filled(222, 4));
      final song = writeFile(sender, 'song.mp3', List.filled(33, 5));
      final lut = writeFile(sender, 'warm.cube', utf8.encode('LUT_3D_SIZE 2'));
      final payload = syntheticPayload(
        clipA: clipA,
        clipB: clipB,
        song: song,
        lut: lut,
      );
      // Export from the sender's payload.
      final service = serviceOver(sender, sender);
      final plan = await service.planExport(payload);
      final zipFile = await service.buildExport(
        projectName: 'Beach Trip',
        payloadJson: payload,
        plan: plan,
      );
      // Import into a FRESH library, on the "other phone" (its
      // own files folder).
      final receiverFiles = scratch('receiver');
      final library = ProjectLibrary(MemoryKeyValueStore());
      final imported = await serviceOver(receiverFiles, receiverFiles)
          .importPackage(packagePath: zipFile.path, library: library);
      // The name travelled; nothing was missing.
      expect(imported.summary.name, 'Beach Trip');
      expect(imported.missingCount, 0);
      // The stored payload: every media path now points into
      // imported/<new id>/, at a copy whose bytes are the
      // original's.
      final stored = await library.loadPayloadJson(imported.summary.id);
      expect(stored, isNotNull);
      final base = '${receiverFiles.path}/imported/${imported.summary.id}';
      final storedClips = stored!['clips'] as List;
      expect(storedClips[0]['sourcePath'], '$base/media/0_beach.mp4');
      expect(storedClips[1]['sourcePath'], '$base/media/1_hill.mp4');
      expect(
        (stored['audio'] as Map)['musicPath'],
        '$base/media/2_song.mp3',
      );
      expect(
        (stored['filter'] as Map)['lutPath'],
        '$base/media/3_warm.cube',
      );
      // The copies' bytes are the originals' bytes.
      expect(
        await File('$base/media/0_beach.mp4').readAsBytes(),
        await clipA.readAsBytes(),
      );
      expect(
        await File('$base/media/1_hill.mp4').readAsBytes(),
        await clipB.readAsBytes(),
      );
      expect(
        await File('$base/media/2_song.mp3').readAsBytes(),
        await song.readAsBytes(),
      );
      expect(
        await File('$base/media/3_warm.cube').readAsBytes(),
        await lut.readAsBytes(),
      );
      // The round-trip law: with the paths mapped back, the
      // imported payload EQUALS the original — every setting,
      // every clip field, nothing lost or invented.
      final mappedBack = jsonDecode(jsonEncode(stored)) as Map<String, dynamic>;
      rewriteMediaPaths(mappedBack, {
        '$base/media/0_beach.mp4': clipA.path,
        '$base/media/1_hill.mp4': clipB.path,
        '$base/media/2_song.mp3': song.path,
        '$base/media/3_warm.cube': lut.path,
      });
      expect(deepEquals(mappedBack, payload), isTrue);
      // And the library's ordinary load reads the project whole:
      // two clips, the music, the LUT.
      final loaded = await library.load(imported.summary.id);
      expect(loaded, isNotNull);
      expect(loaded!.clips.length, 2);
      expect(loaded.audio.musicPath, '$base/media/2_song.mp3');
      expect(loaded.filter.lutPath, '$base/media/3_warm.cube');
    });

    test('a name already in the library gains "(imported)"', () async {
      // A library that already holds a "Beach Trip".
      final dir = scratch('dupe');
      final library = ProjectLibrary(MemoryKeyValueStore());
      await library.create(name: 'Beach Trip');
      // A package also named "Beach Trip" (no media at all).
      final payload = <String, dynamic>{
        'clips': const [],
        'audio': {'musicPath': null, 'musicName': ''},
        'filter': {'lutPath': null, 'lutName': ''},
      };
      final service = serviceOver(dir, dir);
      final zipFile = await service.buildExport(
        projectName: 'Beach Trip',
        payloadJson: payload,
        plan: await service.planExport(payload),
      );
      final imported = await service.importPackage(
        packagePath: zipFile.path,
        library: library,
      );
      expect(imported.summary.name, 'Beach Trip (imported)');
    });

    test('a gap in the package imports as a gap, counted', () async {
      // Export a project one of whose files is missing: the
      // package is built without it (see the build test), and
      // the import must count it and keep the clip's reference
      // pointing at a file that does not exist.
      final dir = scratch('gap');
      final real = writeFile(dir, 'beach.mp4', List.filled(10, 9));
      // A hand-shaped payload (the package steps only read its
      // clips/audio/filter maps — no model decode is involved).
      final payload = <String, dynamic>{
        'clips': [
          {
            'id': 'a',
            'sourcePath': real.path,
            'fileName': 'beach.mp4',
            'sourceDurationUs': 8000000,
            'trimStartUs': 0,
            'trimEndUs': 8000000,
            'sourceWidth': 0,
            'sourceHeight': 0,
            'hasAudio': true,
            'speed': 1.0,
          },
          {
            'id': 'b',
            'sourcePath': '${dir.path}/gone.mp4',
            'fileName': 'gone.mp4',
            'sourceDurationUs': 8000000,
            'trimStartUs': 0,
            'trimEndUs': 8000000,
            'sourceWidth': 0,
            'sourceHeight': 0,
            'hasAudio': true,
            'speed': 1.0,
          },
        ],
        'audio': {'musicPath': null, 'musicName': ''},
        'filter': {'lutPath': null, 'lutName': ''},
      };
      final service = serviceOver(dir, dir);
      final zipFile = await service.buildExport(
        projectName: 'Gaps',
        payloadJson: payload,
        plan: await service.planExport(payload),
      );
      // Import into a fresh library over its own files folder.
      final receiverFiles = scratch('gapreceiver');
      final library = ProjectLibrary(MemoryKeyValueStore());
      final imported = await serviceOver(receiverFiles, receiverFiles)
          .importPackage(packagePath: zipFile.path, library: library);
      // One file was missing from the package.
      expect(imported.missingCount, 1);
      // The stored project keeps BOTH clips: the present one
      // points at its unpacked copy, the missing one at the path
      // its copy would have had — a file that does not exist.
      final stored = await library.loadPayloadJson(imported.summary.id);
      final clips = stored!['clips'] as List;
      expect(clips.length, 2);
      final base = '${receiverFiles.path}/imported/${imported.summary.id}';
      expect(clips[0]['sourcePath'], '$base/media/0_beach.mp4');
      expect(await File(clips[0]['sourcePath'] as String).exists(), isTrue);
      expect(clips[1]['sourcePath'], '$base/media/1_gone.mp4');
      expect(await File(clips[1]['sourcePath'] as String).exists(), isFalse);
    });
  });
}
