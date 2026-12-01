// lut_store_test.dart — the LUT importer's promise: the picked
// .cube is COPIED into the app's own luts folder (so the project
// never points at a path that can vanish), under a cleaned-up
// unique name, with its bytes untouched.
//
// On this machine there is no Android platform to answer the
// storage channel, so AppLutStore takes its documented fallback
// (the system temp folder) — the copy, naming and uniqueness
// behaviour under test are identical either way.

import 'dart:io';

import 'package:editor/storage/lut_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The binding lets the storage channel call resolve (to its
  // unanswered fallback) instead of throwing for want of one.
  TestWidgetsFlutterBinding.ensureInitialized();

  test('importLut copies the file into the luts folder, renamed safe',
      () async {
    // A source .cube in a scratch spot, with known bytes.
    final src = File(
      '${Directory.systemTemp.path}/lut_store_test_src.cube',
    )..writeAsStringSync('TITLE "x"\nLUT_3D_SIZE 2\n');
    addTearDown(() {
      if (src.existsSync()) src.deleteSync();
    });

    final store = AppLutStore();
    // The display name carries the characters a file picker would
    // happily hand over: spaces and an apostrophe.
    final stored = await store.importLut(src.path, "Sal's Warm LUT.cube");
    addTearDown(() {
      final f = File(stored);
      if (f.existsSync()) f.deleteSync();
    });

    // The copy exists, lives in a luts folder, and holds the
    // source's exact bytes.
    final storedFile = File(stored);
    expect(storedFile.existsSync(), isTrue);
    expect(stored, contains('/luts/'));
    expect(await storedFile.readAsString(), await src.readAsString());

    // The stored name is sanitised (no spaces, no apostrophe) and
    // still a .cube file.
    final name = stored.split('/').last;
    expect(name, isNot(contains(' ')));
    expect(name, isNot(contains("'")));
    expect(name, endsWith('.cube'));

    // A second import of the same-named file gets its OWN stored
    // file — imports never overwrite each other.
    final stored2 = await store.importLut(src.path, "Sal's Warm LUT.cube");
    addTearDown(() {
      final f = File(stored2);
      if (f.existsSync()) f.deleteSync();
    });
    expect(stored2, isNot(stored));
    expect(File(stored2).existsSync(), isTrue);
  });
}
