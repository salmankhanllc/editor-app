// my_stickers_store_test.dart — the My Stickers shelf's
// promises (wave 39): an added photo is COPIED into the app's
// own stickers folder (the original never touched, so the
// shelf never points at a path that can vanish), the shelf is
// newest-first and capped at 24 with the oldest copy DELETED
// past the cap, and a remove takes the entry and its copy
// together.
//
// The store's files-directory answer is injected with a
// scratch folder, so the REAL store runs end to end here —
// copy, list, cap, delete — with no platform channel involved.

import 'dart:io';

import 'package:editor/storage/my_stickers_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // The scratch world each test builds: a "files dir" the store
  // is pointed at, and a "picked photo" living outside it.
  late Directory scratch;
  late MemoryKeyValueStore kv;
  late AppMyStickersStore store;

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('editor_stkrs_');
    kv = MemoryKeyValueStore();
    store = AppMyStickersStore(
      kv,
      filesDirPath: () async => scratch.path,
    );
  });

  tearDown(() async {
    if (scratch.existsSync()) {
      await scratch.delete(recursive: true);
    }
  });

  // Writes a picked photo with known bytes outside the store's
  // folder and returns its path.
  Future<String> pickedPhoto(String name, List<int> bytes) async {
    final file = File('${scratch.path}/picked_$name');
    await file.writeAsBytes(bytes);
    return file.path;
  }

  test('add copies the photo into the stickers folder, original '
      'untouched', () async {
    final source = await pickedPhoto('cat.png', [1, 2, 3, 4]);
    final shelf = await store.add(source, 'My Cat.png');

    // One entry: a copy inside a stickers folder under the
    // files dir, holding the source's exact bytes.
    expect(shelf, hasLength(1));
    final stored = shelf.single;
    expect(stored, contains('/stickers/'));
    expect(stored, isNot(source));
    expect(await File(stored).readAsBytes(), [1, 2, 3, 4]);
    // The original is still there, byte for byte.
    expect(await File(source).readAsBytes(), [1, 2, 3, 4]);
    // The stored name is sanitised and still says which photo.
    final name = stored.split('/').last;
    expect(name, isNot(contains(' ')));
    expect(name, contains('My_Cat.png'));
    // And the shelf reads back the same through load().
    expect(await store.load(), shelf);
  });

  test('the shelf is newest first', () async {
    final a = await pickedPhoto('a.png', [1]);
    final b = await pickedPhoto('b.png', [2]);
    await store.add(a, 'a.png');
    final shelf = await store.add(b, 'b.png');
    expect(shelf, hasLength(2));
    // The second add stands in front of the first.
    expect(shelf.first, contains('b.png'));
    expect(shelf.last, contains('a.png'));
  });

  test('past the cap the oldest copy leaves AND is deleted', () async {
    // Fill the shelf to the cap, remembering the first (oldest)
    // copy's path.
    String? oldest;
    for (var i = 0; i < AppMyStickersStore.maxStickers; i++) {
      final source = await pickedPhoto('p$i.png', [i]);
      final shelf = await store.add(source, 'p$i.png');
      oldest ??= shelf.last;
    }
    expect(await store.load(), hasLength(AppMyStickersStore.maxStickers));
    expect(File(oldest!).existsSync(), isTrue);

    // One more: the shelf stays at the cap, the oldest entry is
    // gone from it, and its copy is deleted from the folder.
    final extra = await pickedPhoto('extra.png', [99]);
    final shelf = await store.add(extra, 'extra.png');
    expect(shelf, hasLength(AppMyStickersStore.maxStickers));
    expect(shelf, isNot(contains(oldest)));
    expect(File(oldest).existsSync(), isFalse);
    // The newcomer stands in front, its copy present.
    expect(shelf.first, contains('extra.png'));
    expect(File(shelf.first).existsSync(), isTrue);
  });

  test('remove takes the entry and its copy together', () async {
    final source = await pickedPhoto('dog.png', [7]);
    final shelf = await store.add(source, 'dog.png');
    final stored = shelf.single;
    expect(File(stored).existsSync(), isTrue);

    final after = await store.remove(stored);
    expect(after, isEmpty);
    expect(await store.load(), isEmpty);
    expect(File(stored).existsSync(), isFalse);
  });

  test('removing a path not on the shelf changes and deletes '
      'nothing', () async {
    final source = await pickedPhoto('dog.png', [7]);
    final shelf = await store.add(source, 'dog.png');
    // A stranger file that merely sits in the same folder.
    final stranger = File('${scratch.path}/stickers_stranger.png');
    await stranger.writeAsBytes([0]);

    final after = await store.remove(stranger.path);
    expect(after, shelf);
    expect(stranger.existsSync(), isTrue);
  });

  test('an unreadable saved shelf reads as empty, never a crash',
      () async {
    await kv.setString(AppMyStickersStore.stickersKey, 'not json');
    expect(await store.load(), isEmpty);
    await kv.setString(AppMyStickersStore.stickersKey, '{"a":1}');
    expect(await store.load(), isEmpty);
  });
}
