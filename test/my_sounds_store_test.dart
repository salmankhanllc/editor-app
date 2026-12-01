// my_sounds_store_test.dart — tests for the My Sounds shelf
// (wave 70): add copies the picked file into the app's own
// folder (the app's copy-on-import convention), the shelf
// round-trips through the string store, remove deletes the
// library copy only, and the 24-sound cap retires the oldest
// copy with its entry.

import 'dart:io';

import 'package:editor/storage/my_sounds_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // A fresh temp root per test, removed afterwards.
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('my_sounds_');
  });
  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  // The store over a memory string store and the temp root.
  AppMySoundsStore storeFor(MemoryKeyValueStore kv) =>
      AppMySoundsStore(kv, filesDirPath: () async => root.path);

  // Writes a picked file with known bytes and answers it.
  Future<File> picked(String name, List<int> bytes) async {
    // The file, under the temp root's "downloads".
    final file = File('${root.path}/downloads/$name');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes);
    return file;
  }

  test('add copies the file into the custom folder and '
      'shelves it', () async {
    // The store and its string store.
    final kv = MemoryKeyValueStore();
    final store = storeFor(kv);
    // A picked MP3 with known bytes.
    final source = await picked('my jingle.mp3', [5, 6, 7, 8]);
    // Shelve it.
    final entries = await store.add(
      source.path,
      'my jingle.mp3',
      const Duration(seconds: 3),
    );
    // One entry, with the pick's name and length.
    expect(entries.length, 1);
    expect(entries.single.name, 'my jingle.mp3');
    expect(entries.single.duration, const Duration(seconds: 3));
    // The stored copy lives under the app's custom folder and
    // holds the pick's bytes; the pick itself is untouched.
    expect(entries.single.path, contains('/sfx/custom/'));
    expect(await File(entries.single.path).readAsBytes(), [5, 6, 7, 8]);
    expect(await source.readAsBytes(), [5, 6, 7, 8]);
    // A fresh store over the same string store reads the
    // shelf back (the shelf survives the screen).
    final reloaded = await storeFor(kv).load();
    expect(reloaded.single.path, entries.single.path);
    expect(reloaded.single.duration, const Duration(seconds: 3));
  });

  test('two picks with the same name keep two copies', () async {
    // The store under test.
    final store = storeFor(MemoryKeyValueStore());
    // Two different files sharing a display name.
    final first = await picked('a/tone.wav', [1]);
    final second = await picked('b/tone.wav', [2]);
    await store.add(first.path, 'tone.wav', const Duration(seconds: 1));
    final entries = await store.add(
      second.path,
      'tone.wav',
      const Duration(seconds: 1),
    );
    // Two entries, two distinct stored files, own bytes each.
    expect(entries.length, 2);
    expect(entries[0].path, isNot(entries[1].path));
    expect(await File(entries[0].path).readAsBytes(), [2]);
    expect(await File(entries[1].path).readAsBytes(), [1]);
  });

  test('remove deletes the library copy and the entry — '
      'and nothing else', () async {
    // The store under test.
    final store = storeFor(MemoryKeyValueStore());
    // Two shelved sounds.
    final a = await picked('a.wav', [1, 1]);
    final b = await picked('b.wav', [2, 2]);
    await store.add(a.path, 'a.wav', const Duration(seconds: 1));
    final entries = await store.add(
      b.path,
      'b.wav',
      const Duration(seconds: 2),
    );
    // The newest (b) is first; remove it.
    final bEntry = entries.first;
    final after = await store.remove(bEntry.path);
    // The entry is gone and its copy is deleted; a's copy and
    // both original picks are untouched.
    expect(after.length, 1);
    expect(after.single.name, 'a.wav');
    expect(await File(bEntry.path).exists(), isFalse);
    expect(await File(after.single.path).exists(), isTrue);
    expect(await b.exists(), isTrue);
    // Removing an unknown path changes nothing.
    final same = await store.remove('${root.path}/sfx/custom/nope.wav');
    expect(same.length, 1);
  });

  test('the shelf caps at 24 and retires the oldest copy',
      () async {
    // The store under test.
    final store = storeFor(MemoryKeyValueStore());
    // Shelve 24 sounds.
    List<MySoundEntry> entries = const [];
    for (var i = 0; i < 24; i++) {
      final file = await picked('s$i.wav', [i]);
      entries = await store.add(
        file.path,
        's$i.wav',
        const Duration(seconds: 1),
      );
    }
    expect(entries.length, 24);
    // The oldest entry and its copy, before the 25th arrives.
    final oldest = entries.last;
    expect(oldest.name, 's0.wav');
    expect(await File(oldest.path).exists(), isTrue);
    // The 25th sound.
    final extra = await picked('s24.wav', [24]);
    entries = await store.add(
      extra.path,
      's24.wav',
      const Duration(seconds: 1),
    );
    // Still 24: the newest leads, the oldest left — entry
    // AND copy.
    expect(entries.length, 24);
    expect(entries.first.name, 's24.wav');
    expect(entries.any((entry) => entry.name == 's0.wav'), isFalse);
    expect(await File(oldest.path).exists(), isFalse);
  });

  test('a damaged shelf file reads as an empty shelf', () async {
    // A string store holding broken JSON under the key.
    final kv = MemoryKeyValueStore();
    await kv.setString('sfx.mine', 'this is not json');
    // The store reads it as empty rather than failing.
    expect(await storeFor(kv).load(), isEmpty);
  });
}
