// update_manifest_test.dart — unit tests for the Updates feature's
// brain: parsing the update manifest JSON and deciding whether an
// update is available. Pure Dart, no network or device needed — the
// network half (update_service.dart) feeds these functions, so if these
// are right, the decision the user sees is right.

import 'dart:convert';

import 'package:editor/updates/update_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UpdateManifest.fromJson', () {
    test('parses a complete manifest', () {
      // The exact shape the server file uses (decoded from real JSON
      // text, the same way update_service.dart receives it).
      final manifest = UpdateManifest.fromJson(
        jsonDecode('''
          {
            "version": "1.1.0",
            "build": 2,
            "notes": "Adds the Updates screen.",
            "apkUrl": "https://example.com/app-release.apk"
          }
        ''') as Map<String, dynamic>,
      );
      expect(manifest.version, '1.1.0');
      expect(manifest.build, 2);
      expect(manifest.notes, 'Adds the Updates screen.');
      expect(manifest.apkUrl, 'https://example.com/app-release.apk');
    });

    test('missing fields fall back to empty / zero instead of crashing',
        () {
      // An empty JSON object: every field takes its safe default, and
      // build 0 can never look "newer" than a real installed app.
      final manifest = UpdateManifest.fromJson(const {});
      expect(manifest.version, '');
      expect(manifest.build, 0);
      expect(manifest.notes, '');
      expect(manifest.apkUrl, '');
    });

    test('a partly-filled manifest keeps what it has', () {
      final manifest = UpdateManifest.fromJson(const {'build': 5});
      expect(manifest.build, 5);
      expect(manifest.version, '');
      expect(manifest.notes, '');
      expect(manifest.apkUrl, '');
    });

    test('wrongly typed fields are tolerated', () {
      // Hand-written JSON goes wrong in predictable ways: the build as
      // a string still counts; nonsense values become the safe default.
      final manifest = UpdateManifest.fromJson(const {
        'version': 110,
        'build': '3',
        'notes': true,
        'apkUrl': null,
      });
      expect(manifest.version, '');
      expect(manifest.build, 3);
      expect(manifest.notes, '');
      expect(manifest.apkUrl, '');
    });
  });

  group('isUpdateAvailable', () {
    // Helper: a manifest whose only relevant field is its build number.
    UpdateManifest manifestWithBuild(int build) => UpdateManifest(
          version: '',
          build: build,
          notes: '',
          apkUrl: '',
        );

    test('a newer build than the installed app means update available',
        () {
      expect(
        isUpdateAvailable(manifest: manifestWithBuild(3), currentBuild: 2),
        isTrue,
      );
    });

    test('the same build means no update (already installed)', () {
      expect(
        isUpdateAvailable(manifest: manifestWithBuild(2), currentBuild: 2),
        isFalse,
      );
    });

    test('an older build means no update (stale manifest)', () {
      expect(
        isUpdateAvailable(manifest: manifestWithBuild(1), currentBuild: 2),
        isFalse,
      );
    });
  });
}
