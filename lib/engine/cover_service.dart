// cover_service.dart — WAVE 87: the Cover Maker's
// working half (CreatorSuite's thumbnails/covers, in
// this app's honest on-device shape). A cover is ONE
// frame of the video itself, its own title drawn over
// it in the standing style's (or the My Brand kit's)
// look, at the tall canvas's full 1080x1920 — no
// person cutout, no AI persona, nothing the video did
// not provide. This file owns the seams the cover
// editor (ui/cover_editor.dart) works through:
//
//   * grabFrame — a frame of the video at a chosen
//     second (the Direct Clips service's own grab,
//     handed in: the same machinery that grabs the
//     moment rows' thumbnails);
//   * composeCover — grab the chosen frame big and
//     draw the cover PNG over it (the title renderer's
//     renderCover), into the files folder's
//     direct_clips home;
//   * saveCover / shareCover — the finished PNG into
//     the Gallery (the image route: Pictures/Editor,
//     the standing album for stills) or out through
//     the share sheet, both through the MediaSaver.
//
// The pure helpers at the file's foot carry the
// feature's small rules where tests can pin them: the
// frame choices a cover offers, the title's default
// (the moment's own title, then the video's), and the
// accent in force (the kit's colour over the style's,
// the style's over the standing yellow).

import 'dart:io';

import 'package:flutter/services.dart';

import '../models/clip_style.dart';
import '../models/logo_settings.dart';
import '../storage/brand_store.dart';
import '../storage/media_saver.dart';
import 'layout_geometry.dart';
import 'title_png.dart';

/// A cover failure with the real reason in [message].
class CoverException implements Exception {
  /// The real reason, exactly as it was reported.
  final String message;

  const CoverException(this.message);

  @override
  String toString() => message;
}

/// What the cover editor needs done for it (see the
/// file header). A fake stands behind this seam in
/// tests.
abstract class CoverService {
  /// Grabs one frame of [videoPath] at [at] and
  /// answers the grabbed file's path. [maxLongSide]
  /// caps the frame's long side (the choice strip asks
  /// small; the cover itself asks the canvas's own
  /// league). Throws with the real reason on failure.
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
    int? maxLongSide,
  });

  /// Composes the cover of [videoPath] at [at]: grabs
  /// the frame and draws the 1080x1920 PNG wearing
  /// [title] in [accentArgb]'s look, with the
  /// [brandKit]'s logo in its own placing when the kit
  /// holds one that is still on the phone. Answers the
  /// PNG's path. Throws a CoverException with the real
  /// reason on failure.
  Future<String> composeCover({
    required String videoPath,
    required Duration at,
    required String title,
    required int accentArgb,
    BrandKit? brandKit,
  });

  /// Saves the composed PNG at [pngPath] into the
  /// Gallery and answers where it landed (the saver's
  /// own human location). Throws with the real reason
  /// on failure.
  Future<String> saveCover(String pngPath);

  /// Opens the share sheet for the composed PNG at
  /// [pngPath]. Throws with the real reason on failure.
  Future<void> shareCover(String pngPath);
}

/// The production cover service: the seams above over
/// the handed-in frame grabber, the title renderer and
/// the Gallery saver.
class AppCoverService implements CoverService {
  /// The platform channel that answers the app's
  /// folders. The name must match MainActivity.kt
  /// exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  /// The frame grabber: the Direct Clips service's own
  /// grabFrame, handed in by the home that opened the
  /// editor (its signature is the seam's own).
  final Future<String> Function({
    required String videoPath,
    required Duration at,
    int? maxLongSide,
  }) grabFrameFn;

  /// Draws the cover PNG (the export's own renderer).
  final TitlePngRenderer renderer;

  /// The Gallery saver the finished cover goes through.
  final MediaSaver saver;

  /// The files-folder answer, injected by tests (null =
  /// ask the platform).
  final Future<String?> Function()? _filesDirOverride;

  AppCoverService({
    required Future<String> Function({
      required String videoPath,
      required Duration at,
      int? maxLongSide,
    }) grabFrame,
    TitlePngRenderer? renderer,
    required this.saver,
    Future<String?> Function()? filesDirPath,
  })  : grabFrameFn = grabFrame,
        renderer = renderer ?? TitlePngRenderer(),
        _filesDirOverride = filesDirPath;

  /// The app's private files folder, asked from the
  /// platform (the Direct Clips service's own route —
  /// a platform that cannot answer answers null, and
  /// the compose then refuses plainly rather than
  /// writing into a guessed folder).
  Future<String?> _filesDir() async {
    if (_filesDirOverride != null) return _filesDirOverride();
    try {
      return await _channel.invokeMethod<String>('filesDirPath');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
    int? maxLongSide,
  }) =>
      grabFrameFn(videoPath: videoPath, at: at, maxLongSide: maxLongSide);

  @override
  Future<String> composeCover({
    required String videoPath,
    required Duration at,
    required String title,
    required int accentArgb,
    BrandKit? brandKit,
  }) async {
    // The cover's home: the files folder's direct_clips
    // subfolder, with the clips themselves.
    final files = await _filesDir();
    if (files == null) {
      throw const CoverException(
        'There is no room on this phone to keep the cover.',
      );
    }
    final folder = Directory('$files/direct_clips');
    await folder.create(recursive: true);
    // The frame, grabbed at the cover's own league:
    // its long side capped at the canvas's long side —
    // big enough to fill 1080x1920, never the source's
    // full weight when the source is huge.
    final String framePath;
    try {
      framePath = await grabFrameFn(
        videoPath: videoPath,
        at: at,
        maxLongSide: layoutOutHeight,
      );
    } catch (e) {
      // The grabber's own words (the service's named
      // failure), carried as the cover's.
      throw CoverException('$e');
    }
    // The kit's logo, when the kit holds one and its
    // file is still on the phone (a vanished file skips
    // the logo, never the cover — the render's own
    // brand rule).
    final kitLogoPath = brandKit?.logoPath;
    final logoStands =
        kitLogoPath != null && File(kitLogoPath).existsSync();
    // The composed PNG: stamped, so two covers never
    // overwrite each other.
    final outputPath = '${folder.path}/cover_'
        '${DateTime.now().millisecondsSinceEpoch}.png';
    try {
      return await renderer.renderCover(
        framePath: framePath,
        title: title,
        width: layoutOutWidth,
        height: layoutOutHeight,
        outputPath: outputPath,
        accentArgb: accentArgb,
        logoPath: logoStands ? kitLogoPath : null,
        logoPosition: brandKit?.logoPosition ?? LogoPosition.bottomRight,
        logoSizePercent: brandKit?.logoSizePercent ?? 18,
        logoOpacity: brandKit?.logoOpacity ?? 100,
      );
    } catch (e) {
      throw CoverException('The cover could not be drawn: $e');
    } finally {
      // The grabbed frame is spent either way.
      try {
        await File(framePath).delete();
      } catch (_) {
        // Already gone: nothing to clean.
      }
    }
  }

  @override
  Future<String> saveCover(String pngPath) {
    // The image route into the Gallery, under the
    // cover's dated name (media_saver.dart).
    return saver.saveImageToGallery(
      pngPath,
      coverDisplayName(DateTime.now()),
    );
  }

  @override
  Future<void> shareCover(String pngPath) => saver.shareImage(pngPath);
}

/// The frame choices a cover offers, as positions
/// inside a video of [duration]: four frames spread
/// across it (a tenth in, a third, three fifths, and
/// near the end), each pinned inside the video and at
/// least a breath apart — on a very short video the
/// spread collapses to the distinct positions that
/// exist. Pure: the editor offers exactly these, and
/// the slider beside them reaches every other second.
List<Duration> coverFrameChoices(Duration duration) {
  // A video with no length offers only its start.
  if (duration <= Duration.zero) return const [Duration.zero];
  // The spread's fractions of the length.
  const fractions = [0.1, 0.35, 0.6, 0.85];
  // The choices, in order, duplicates folded away (a
  // short video's fractions can land on the same
  // millisecond).
  final choices = <Duration>[];
  for (final fraction in fractions) {
    // This fraction's position, pinned a breath inside
    // the video's end (a grab at the very end can find
    // no frame at all).
    var at = Duration(
      microseconds: (duration.inMicroseconds * fraction).round(),
    );
    final lastSafe = duration - const Duration(milliseconds: 120);
    if (lastSafe > Duration.zero && at > lastSafe) at = lastSafe;
    if (choices.isEmpty || at > choices.last) choices.add(at);
  }
  return choices;
}

/// The cover title's default: the MOMENT's own title
/// when the clip wears one (the user's edited words
/// included), otherwise the VIDEO's own title. The
/// editor's field starts with exactly this; the user
/// edits from there. Nothing is ever invented.
String coverDefaultTitle({
  required String momentTitle,
  required String videoTitle,
}) {
  return momentTitle.trim().isNotEmpty ? momentTitle : videoTitle;
}

/// The accent a cover wears: the brand kit's own
/// colour when a kit stands (the user's colour beats
/// any preset — the render's standing rule), else the
/// picked style's, else the renderer's standing
/// yellow.
int coverAccentArgb({BrandKit? brandKit, ClipStyle? style}) {
  return brandKit?.accent?.argb ?? style?.accentArgb ?? clipperAccentArgb;
}
