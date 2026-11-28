// update_service.dart — the working half of the Updates feature:
// reads this app's own version, fetches the update manifest, downloads
// the new APK, and hands it to the installer (app_installer.dart).
//
// Everything uses dart:io's built-in HttpClient — no extra packages —
// and every failure throws with the REAL reason in the message, so the
// Updates screen can show the user the truth (LESSONS.md rule 3).

import 'dart:convert';
import 'dart:io';

import 'package:package_info_plus/package_info_plus.dart';

import 'app_installer.dart';
import 'update_manifest.dart';

// The one address where the update manifest lives. Publishing an update
// means: build the new APK, then update this JSON file (and the APK it
// points to) in the editor-app repository.
const String updateManifestUrl =
    'https://raw.githubusercontent.com/salmankhanllc/editor-app/main/updates/editor-update.json';

// File name the downloaded update is saved under in the app cache dir.
const String _updateFileName = 'editor-update.apk';

// What the app needs to know about its own installed version.
class CurrentVersion {
  // Display version from the build config, e.g. "1.1.0".
  final String version;

  // Build number from the build config, e.g. 2 (0 if unparseable).
  final int build;

  const CurrentVersion({required this.version, required this.build});

  // "1.1.0 (build 2)" — the label the Updates screen shows.
  String get label => '$version (build $build)';
}

// Fetches, downloads and installs updates. One instance is stateless —
// all state lives in the Updates screen.
class UpdateService {
  // The installer bridge (Android platform channel).
  final AppInstaller installer = AppInstaller();

  // Reads the version + build of the app that is running right now,
  // from the build config via package_info_plus — never typed by hand
  // (LESSONS.md rule 4).
  Future<CurrentVersion> currentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return CurrentVersion(
      version: info.version,
      build: int.tryParse(info.buildNumber) ?? 0,
    );
  }

  // Downloads the update manifest and parses it.
  //
  // Throws with a plain, real message on any problem: no connection,
  // a non-200 answer from the server, or a body that is not JSON.
  Future<UpdateManifest> fetchManifest() async {
    final client = HttpClient()
      // A stuck server must not leave the user staring at a spinner.
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(Uri.parse(updateManifestUrl));
      final response = await request.close();
      // Read the whole (small) body as text.
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Update server answered HTTP ${response.statusCode} '
          '(${response.reasonPhrase})',
          uri: Uri.parse(updateManifestUrl),
        );
      }
      // The body must be a JSON object; anything else is a real error.
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Update file is not a JSON object');
      }
      return UpdateManifest.fromJson(decoded);
    } finally {
      client.close();
    }
  }

  // Downloads the APK at [apkUrl] into the app's cache/temp directory as
  // editor-update.apk, reporting progress through [onProgress] as
  // (bytes received, total bytes) — total is -1 when the server does not
  // announce a size. Returns the saved file.
  //
  // A fresh download always replaces the previous one, so a re-tap after
  // a failed attempt never installs a half-finished file.
  Future<File> downloadApk(
    String apkUrl, {
    required void Function(int received, int total) onProgress,
  }) async {
    final target = File('${Directory.systemTemp.path}/$_updateFileName');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(Uri.parse(apkUrl));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Download server answered HTTP ${response.statusCode} '
          '(${response.reasonPhrase})',
          uri: Uri.parse(apkUrl),
        );
      }
      // Stream the body straight to disk, counting bytes for the
      // progress bar (contentLength is -1 when the size is unknown).
      final total = response.contentLength;
      var received = 0;
      final sink = target.openWrite();
      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      }
      await sink.close();
      return target;
    } finally {
      client.close();
    }
  }
}
