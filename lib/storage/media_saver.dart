// media_saver.dart — the Dart side of the "editor/media" platform
// channel: saves a finished export into the phone's Gallery and opens
// the Android share sheet for it (Kotlin side: MainActivity.kt).
// Videos go to the Movies/Editor album; finished photos (the photo
// editor's saves) go to Pictures/Editor by the mirrored methods.
//
// Why this exists: exports are rendered into the app's private temp
// folder, which the user can never browse to. Saving into the Gallery
// (the Movies/Editor album) is what makes "Export Video" actually
// deliver the video to the user (the v1.0.0 lesson — sal exported
// successfully and then could not find the file anywhere).
//
// Android only. On other platforms the channel has no handler, so the
// calls fail with a MissingPluginException — converted below into a
// MediaSaveException carrying that real message (LESSONS.md rule 3).

import 'package:flutter/services.dart';

// A save/share failure with the platform's own words in [message].
// toString() returns just the message, so showing the exception
// directly never adds "Exception:" noise in front of the real reason.
class MediaSaveException implements Exception {
  // The real reason, exactly as the platform reported it.
  final String message;

  const MediaSaveException(this.message);

  @override
  String toString() => message;
}

// Builds the friendly file name an export is saved under in the
// Gallery: "Editor_20261128_224501.mp4" for 28 Nov 2026, 22:45:01.
// Date-based names never collide with an earlier export and sort in
// order inside the album. Built by hand (padLeft) — no intl package.
String exportDisplayName(DateTime when) => _datedName(when, 'mp4');

// The photo twin of exportDisplayName: a finished photo is saved
// as "Editor_20261128_224501.jpg" in the Pictures/Editor album.
String imageDisplayName(DateTime when) => _datedName(when, 'jpg');

// The shared date-based name builder behind both display names:
// "Editor_<yyyyMMdd>_<HHmmss>.<extension>".
String _datedName(DateTime when, String extension) {
  // Two-digit padding for every field under 100 (month, day, ...).
  String two(int value) => value.toString().padLeft(2, '0');
  // Date part: yyyyMMdd.
  final date = '${when.year}${two(when.month)}${two(when.day)}';
  // Time part: HHmmss, 24-hour clock.
  final time = '${two(when.hour)}${two(when.minute)}${two(when.second)}';
  return 'Editor_${date}_$time.$extension';
}

// Thin wrapper over the platform channel, so the rest of the app never
// touches MethodChannel directly (same pattern as AppInstaller).
class MediaSaver {
  // The channel the Android side listens on — the name must match
  // MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/media');

  // Saves the video file at [srcPath] into the phone's Gallery under
  // the name [displayName] (see exportDisplayName).
  //
  // Returns a human location for the saved video, e.g.
  // "Movies/Editor/Editor_20261128_224501.mp4".
  // Throws a MediaSaveException with the platform's real message when
  // the save fails.
  Future<String> saveToGallery(String srcPath, String displayName) async {
    try {
      // The Android side copies the file into the Gallery and answers
      // with the human location of the copy.
      final location = await _channel.invokeMethod<String>(
        'saveToGallery',
        {'path': srcPath, 'name': displayName},
      );
      // A missing/empty answer means the save was not confirmed —
      // report that honestly instead of pretending success.
      if (location == null || location.isEmpty) {
        throw const MediaSaveException(
          'The phone did not confirm where the video was saved',
        );
      }
      return location;
    } on PlatformException catch (e) {
      // The Android side's own error message, shown as-is.
      throw MediaSaveException(e.message ?? e.toString());
    } on MissingPluginException catch (e) {
      // No Android side listening (e.g. desktop build) — real reason.
      throw MediaSaveException(e.message ?? e.toString());
    }
  }

  // Opens Android's share chooser for the video file at [srcPath], so
  // the user can send it to WhatsApp, Facebook, etc. straight away.
  //
  // Throws a MediaSaveException with the platform's real message when
  // the chooser cannot be opened.
  Future<void> shareVideo(String srcPath) async {
    try {
      // The Android side copies the file into the shareable cache,
      // wraps it in a content:// URI and fires the chooser intent.
      await _channel.invokeMethod<void>('shareVideo', {'path': srcPath});
    } on PlatformException catch (e) {
      // The Android side's own error message, shown as-is.
      throw MediaSaveException(e.message ?? e.toString());
    } on MissingPluginException catch (e) {
      // No Android side listening (e.g. desktop build) — real reason.
      throw MediaSaveException(e.message ?? e.toString());
    }
  }

  // Saves the finished photo at [srcPath] into the phone's Gallery
  // under the name [displayName] (see imageDisplayName), in the
  // Pictures/Editor album — the photo twin of saveToGallery.
  //
  // Returns a human location for the saved photo, e.g.
  // "Pictures/Editor/Editor_20261128_224501.jpg".
  // Throws a MediaSaveException with the platform's real message
  // when the save fails.
  Future<String> saveImageToGallery(
    String srcPath,
    String displayName,
  ) async {
    try {
      // The Android side copies the file into the Gallery and
      // answers with the human location of the copy.
      final location = await _channel.invokeMethod<String>(
        'saveImageToGallery',
        {'path': srcPath, 'name': displayName},
      );
      // A missing/empty answer means the save was not confirmed —
      // report that honestly instead of pretending success.
      if (location == null || location.isEmpty) {
        throw const MediaSaveException(
          'The phone did not confirm where the photo was saved',
        );
      }
      return location;
    } on PlatformException catch (e) {
      // The Android side's own error message, shown as-is.
      throw MediaSaveException(e.message ?? e.toString());
    } on MissingPluginException catch (e) {
      // No Android side listening (e.g. desktop build) — real reason.
      throw MediaSaveException(e.message ?? e.toString());
    }
  }

  // Opens Android's share chooser for the finished photo at
  // [srcPath] — the photo twin of shareVideo.
  //
  // Throws a MediaSaveException with the platform's real message
  // when the chooser cannot be opened.
  Future<void> shareImage(String srcPath) async {
    try {
      // The Android side copies the file into the shareable cache,
      // wraps it in a content:// URI and fires the chooser intent.
      await _channel.invokeMethod<void>('shareImage', {'path': srcPath});
    } on PlatformException catch (e) {
      // The Android side's own error message, shown as-is.
      throw MediaSaveException(e.message ?? e.toString());
    } on MissingPluginException catch (e) {
      // No Android side listening (e.g. desktop build) — real reason.
      throw MediaSaveException(e.message ?? e.toString());
    }
  }

  // Opens Android's share chooser for ANY file at [srcPath] — the
  // same route shareVideo uses (copy into the shareable cache,
  // content:// URI, chooser), but with the file's own type instead
  // of a video's. Used by "Download my data" to hand the user their
  // data file (account/data_export.dart).
  //
  // Throws a MediaSaveException with the platform's real message
  // when the chooser cannot be opened — including on builds whose
  // native side predates this method, where the caller falls back
  // to telling the user the file was saved (and where, in words).
  Future<void> shareFile(String srcPath) async {
    try {
      // The Android side copies the file into the shareable cache,
      // wraps it in a content:// URI and fires the chooser intent.
      await _channel.invokeMethod<void>('shareFile', {'path': srcPath});
    } on PlatformException catch (e) {
      // The Android side's own error message, shown as-is.
      throw MediaSaveException(e.message ?? e.toString());
    } on MissingPluginException catch (e) {
      // No Android side listening (e.g. desktop build) — real reason.
      throw MediaSaveException(e.message ?? e.toString());
    }
  }
}
