// media_saver.dart — the Dart side of the "editor/media" platform
// channel: saves a finished export into the phone's Gallery, opens
// the Android share sheet for it, and hands it straight to the
// TikTok app when one is installed (the "Post to TikTok" flow —
// Kotlin side: MainActivity.kt).
// Videos go to the Movies/Editor album; finished photos (the photo
// editor's saves) and GIF exports go to Pictures/Editor by the
// mirrored methods; audio-only exports go to the Music/Editor
// album of the phone's Music library.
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

// The Android package ids of the TikTok app, in the order the
// "Post to TikTok" flow prefers them: the global app first, then
// the regional build some markets are given instead. A phone has
// at most one of them in practice; the first one installed wins.
const List<String> tiktokPackageIds = [
  'com.zhiliaoapp.musically',
  'com.ss.android.ugc.trill',
];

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

// The PNG twin of imageDisplayName: a photo saved in the PNG
// format is "Editor_20261128_224501.png" — the .png ending is
// what makes the Android side file it under the PNG type (see
// MainActivity.kt's imageMimeType).
String pngImageDisplayName(DateTime when) => _datedName(when, 'png');

// The GIF export's name: "Editor_20261128_224501.gif" — saved
// through the image route into the Pictures/Editor album.
String gifDisplayName(DateTime when) => _datedName(when, 'gif');

// The DRAFT export's name: "Editor_Draft_20261128_224501.mp4" —
// the Draft word rides in the name itself, so a half-size check
// render can never be mistaken for the final video in the album.
String draftDisplayName(DateTime when) => _datedName(when, 'mp4', 'Draft');

// The audio-only export's name: "Editor_Audio_20261128_224501.m4a"
// — saved into the Music/Editor album (see saveAudioToGallery).
String audioDisplayName(DateTime when) => _datedName(when, 'm4a', 'Audio');

// The single-clip export's name: "Editor_Clip_20261128_224501.mp4"
// — one clip rendered on its own, named so it cannot be mistaken
// for the whole project's export in the album.
String clipDisplayName(DateTime when) => _datedName(when, 'mp4', 'Clip');

// The Post Generator card's name (wave 74):
// "Editor_Post_20261128_224501.png" — saved through the image
// route into the Pictures/Editor album; the .png ending is
// what makes the Android side file it under the PNG type.
String postImageDisplayName(DateTime when) => _datedName(when, 'png', 'Post');

// The Cover Maker's name (wave 87):
// "Editor_Cover_20261128_224501.png" — a made cover, saved
// through the image route into the Pictures/Editor album
// like every still this app saves.
String coverDisplayName(DateTime when) => _datedName(when, 'png', 'Cover');

// The shared date-based name builder behind the display names:
// "Editor_<yyyyMMdd>_<HHmmss>.<extension>", with an optional
// [infix] word between "Editor_" and the date ("Editor_Draft_…").
String _datedName(DateTime when, String extension, [String? infix]) {
  // Two-digit padding for every field under 100 (month, day, ...).
  String two(int value) => value.toString().padLeft(2, '0');
  // Date part: yyyyMMdd.
  final date = '${when.year}${two(when.month)}${two(when.day)}';
  // Time part: HHmmss, 24-hour clock.
  final time = '${two(when.hour)}${two(when.minute)}${two(when.second)}';
  // The infix word, when one rides in the name (Draft/Audio/Clip).
  final infixPart = infix == null ? '' : '${infix}_';
  return 'Editor_$infixPart${date}_$time.$extension';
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

  // Saves the exported GIF at [srcPath] into the phone's Gallery
  // under the name [displayName] (see gifDisplayName), in the
  // Pictures/Editor album. A GIF is a picture as far as the
  // Gallery is concerned, so this rides the image save channel
  // method — the Android side reads the .gif name and files it
  // under the GIF type, not JPEG (see MainActivity.kt).
  //
  // Returns a human location for the saved GIF, e.g.
  // "Pictures/Editor/Editor_20261128_224501.gif".
  // Throws a MediaSaveException with the platform's real message
  // when the save fails.
  Future<String> saveGifToGallery(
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
          'The phone did not confirm where the GIF was saved',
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

  // Saves the audio-only export at [srcPath] into the phone's
  // Music library under the name [displayName] (see
  // audioDisplayName), in the Music/Editor album — the audio
  // sibling of saveToGallery: the file lands where the user's
  // music apps look, not in a share sheet they must babysit.
  //
  // Returns a human location for the saved audio, e.g.
  // "Music/Editor/Editor_Audio_20261128_224501.m4a".
  // Throws a MediaSaveException with the platform's real message
  // when the save fails.
  Future<String> saveAudioToGallery(
    String srcPath,
    String displayName,
  ) async {
    try {
      // The Android side copies the file into the Music library
      // and answers with the human location of the copy.
      final location = await _channel.invokeMethod<String>(
        'saveAudioToGallery',
        {'path': srcPath, 'name': displayName},
      );
      // A missing/empty answer means the save was not confirmed —
      // report that honestly instead of pretending success.
      if (location == null || location.isEmpty) {
        throw const MediaSaveException(
          'The phone did not confirm where the audio was saved',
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

  // Answers whether the app's own album for [kind] already
  // holds a file named [displayName]: 'video' asks the
  // Movies/Editor album, 'image' the Pictures/Editor album
  // (photos and GIFs both live there), 'audio' the
  // Music/Editor album. The export flows probe with this
  // before saving, so a name the user chose is uniquified
  // ("My Video 2.mp4") instead of silently overwriting the
  // file that is already there (the pre-API-29 save route is
  // a plain file copy, which WOULD overwrite — see
  // MainActivity.kt).
  //
  // A probe that cannot answer — no Android side listening
  // (a desktop build), a native side older than this method,
  // or the platform reporting an error — answers FALSE ("not
  // there"): the save that follows then proceeds exactly as
  // it always has, and reports its own real outcome. A probe
  // is a question, not a delivery, so it never fails an
  // export by itself.
  Future<bool> galleryNameExists({
    required String kind,
    required String displayName,
  }) async {
    try {
      // Ask the Android side about this one name in this
      // kind's album.
      final answer = await _channel.invokeMethod<bool>(
        'galleryNameExists',
        {'kind': kind, 'name': displayName},
      );
      // Only a plain "yes" counts as taken; a missing or
      // misshapen answer is "not there" (see the note above).
      return answer ?? false;
    } catch (_) {
      // MissingPluginException (no/old native side) and
      // PlatformException alike: "not there" (see above).
      return false;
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

  // Answers which TikTok app this phone has, if any: the first id
  // in tiktokPackageIds the platform reports as installed, or null
  // when neither build is on the phone.
  //
  // Each id is asked about separately (the "isPackageInstalled"
  // channel method), so the preference order lives here in Dart,
  // not in the Android side. A platform ERROR (PlatformException)
  // surfaces as a MediaSaveException with the real message, like
  // every other method here — but a MISSING platform side (no
  // Android handler listening at all, e.g. a desktop build) simply
  // answers null: the question was "which TikTok is installed",
  // and on such a build the honest answer is "none this app can
  // hand a video to". The caller then falls back to the plain
  // share sheet, which reports its own real outcome.
  Future<String?> findTikTokPackage() async {
    // Preference order: global build first, regional build second.
    for (final packageId in tiktokPackageIds) {
      try {
        // Ask the Android side about this one package id.
        final installed = await _channel.invokeMethod<bool>(
          'isPackageInstalled',
          {'package': packageId},
        );
        // The first installed build wins — stop asking.
        if (installed ?? false) return packageId;
      } on MissingPluginException {
        // No Android side listening: no TikTok to find (see above).
        return null;
      } on PlatformException catch (e) {
        // The Android side's own error message, shown as-is.
        throw MediaSaveException(e.message ?? e.toString());
      }
    }
    // Neither build is installed.
    return null;
  }

  // Hands the video at [srcPath] DIRECTLY to the TikTok app named
  // by [packageName] (one of tiktokPackageIds, as answered by
  // findTikTokPackage): Android opens TikTok's own posting screen
  // with the video attached, and the user finishes the post inside
  // TikTok — this app never posts anything itself and never claims
  // the video was posted.
  //
  // Returns true when TikTok was opened with the video. Returns
  // false when the hand-over could not be started even though the
  // package check said installed (the app was removed in between,
  // or no screen of it accepts a video) — the caller then falls
  // back to the ordinary share sheet. Real failures (missing file
  // and the like) throw a MediaSaveException with the platform's
  // own message, exactly like shareVideo.
  Future<bool> shareVideoToPackage(String srcPath, String packageName) async {
    try {
      // The Android side copies the file into the shareable cache,
      // wraps it in a content:// URI and fires a send intent aimed
      // at this one package — no chooser in between.
      final started = await _channel.invokeMethod<bool>(
        'shareVideoToPackage',
        {'path': srcPath, 'package': packageName},
      );
      // A missing answer is not a success: report "not started" so
      // the caller falls back instead of believing TikTok opened.
      return started ?? false;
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
