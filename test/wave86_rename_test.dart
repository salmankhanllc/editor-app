// wave86_rename_test.dart — WAVE 86's rename pins:
// the app is PlayCut now — the Android label, the
// icon set (legacy + adaptive), and every visible
// in-app brand string — while the identity that must
// NOT move (the package/application id) is pinned
// exactly where it was. These read the real files, so
// a future edit that drifts the brand (or, worse,
// drifts the identity) fails here first.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // The package root: the tests' working directory.
  final root = Directory.current.path;

  test('the Android label reads PlayCut', () {
    final manifest =
        File('$root/android/app/src/main/AndroidManifest.xml')
            .readAsStringSync();
    expect(manifest, contains('android:label="PlayCut"'));
    expect(manifest, isNot(contains('Cutroom')));
  });

  test('the identity that must not move did not move', () {
    // The application id is the update line: existing
    // installs only update because it is unchanged.
    final gradle =
        File('$root/android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('applicationId = "com.sal.editor"'));
    // The internal format stamp and the gallery album
    // keep their historical names (existing user files
    // depend on them): the stamps still say 'Editor'.
    final stamps = Directory('$root/lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .map((f) => f.readAsStringSync())
        .join('\n');
    expect(stamps, contains("'app': 'Editor'"));
  });

  test('no visible brand string still says Cutroom', () {
    // Every Dart file under lib/: the old name is
    // gone from strings and comments alike (the one
    // historical mention lives in main.dart's rename
    // note — which names it as the FORMER name, in a
    // comment; that is a record, not a brand string,
    // so it is allowed exactly there).
    for (final file in Directory('$root/lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final text = file.readAsStringSync();
      if (file.path.endsWith('main.dart')) continue;
      expect(
        text,
        isNot(contains('Cutroom')),
        reason: '${file.path} still names the old brand',
      );
    }
  });

  test('the PlayCut icon set is complete', () {
    final res = '$root/android/app/src/main/res';
    // The legacy densities.
    for (final density in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      final icon = File('$res/mipmap-$density/ic_launcher.png');
      expect(icon.existsSync(), isTrue, reason: density);
      // The adaptive foregrounds ride the same folders.
      final foreground =
          File('$res/mipmap-$density/ic_launcher_foreground.png');
      expect(foreground.existsSync(), isTrue, reason: density);
    }
    // The adaptive definition and its background.
    final adaptive =
        File('$res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync();
    expect(adaptive, contains('@mipmap/ic_launcher_foreground'));
    expect(adaptive, contains('@color/ic_launcher_background'));
    final colours =
        File('$res/values/ic_launcher_colors.xml').readAsStringSync();
    expect(colours, contains('#181818'));
    // The brand master the set was drawn from still
    // stands in the tree.
    expect(
      File('$root/assets/images/playcut-mark.png').existsSync(),
      isTrue,
    );
  });
}
