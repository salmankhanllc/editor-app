// update_manifest.dart — the model for the small JSON file the app
// fetches to learn whether a newer version of itself exists.
//
// The manifest lives on the project's GitHub (see update_service.dart for
// the exact address) and looks like this:
//
//   {
//     "version": "1.1.0",                     // display name of the release
//     "build": 2,                             // build number (the decider)
//     "notes": "What's new text",             // shown to the user
//     "apkUrl": "https://.../app-release.apk" // where the new APK lives
//   }
//
// The BUILD number is what decides "is there an update?" — never the
// version name — because build numbers only ever go up, while version
// names are just labels (LESSONS.md rule 4: one source of truth).

// One parsed update manifest.
class UpdateManifest {
  // Display name of the newest release, e.g. "1.1.0" ('' if not given).
  final String version;

  // Build number of the newest release (0 if not given — 0 can never be
  // newer than a real installed app, so a broken manifest offers nothing).
  final int build;

  // "What's new" text shown to the user before they update ('' if none).
  final String notes;

  // Direct download address of the new APK file ('' if not given).
  final String apkUrl;

  const UpdateManifest({
    required this.version,
    required this.build,
    required this.notes,
    required this.apkUrl,
  });

  // Builds a manifest from decoded JSON, tolerating missing or wrongly
  // typed fields: a half-written manifest must never crash the app, it
  // just yields empty/zero values (and therefore no update offer).
  factory UpdateManifest.fromJson(Map<String, dynamic> json) {
    return UpdateManifest(
      version: _asString(json['version']),
      build: _asBuild(json['build']),
      notes: _asString(json['notes']),
      apkUrl: _asString(json['apkUrl']),
    );
  }

  // Reads a JSON value as a String; anything that is not a String
  // becomes the empty string.
  static String _asString(Object? value) => value is String ? value : '';

  // Reads a JSON value as a build number. Accepts a real number (2, 2.0)
  // or a numeric string ("2") — both appear in hand-written JSON files.
  // Anything else becomes 0 (never newer, so never offered).
  static int _asBuild(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}

// The update decision, as one pure function so it can be unit-tested
// without any network, files or platform calls:
//
// An update is available exactly when the manifest's build number is
// HIGHER than the build number of the app currently running. The same
// build (already installed) and older builds (a stale manifest) both
// mean "no update".
bool isUpdateAvailable({
  required UpdateManifest manifest,
  required int currentBuild,
}) {
  return manifest.build > currentBuild;
}
