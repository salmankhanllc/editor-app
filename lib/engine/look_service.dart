// look_service.dart — WAVE 89: Match a Look's
// working half (the pure measurement lives in
// engine/look_matcher.dart). Three seams:
//
//   * LookService.measure — reads a reference video's
//     look: grabs its sampled frames through the
//     handed-in frame grabber (the Direct Clips
//     service's own grab — the same machinery that
//     grabs the moment rows' thumbnails), decodes
//     them small, and hands their pixels to the pure
//     measurement. A frame that cannot be grabbed is
//     skipped; a video no frame can be read from
//     fails with the real reason.
//   * LookReferenceFetcher.downloadLink — brings a
//     pasted YouTube link's video onto the phone as a
//     reference: the existing clipper engine, its
//     SMALLEST quality option (a reference is read
//     for its colour, not watched — the honest small
//     download), and the finished file is an ordinary
//     download in the app's own home, exactly like
//     any other the door makes.
//   * decodeFramePixels — one frame file decoded to
//     raw pixels at a small size, the measurement's
//     input shape.
//
// Everything runs on the phone: no upload, no
// account, no AI — the measurement is arithmetic
// over the reference's own pixels.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../clipper/clipper_source.dart';
import 'look_matcher.dart';

/// A Match a Look failure with the real reason in
/// [message] (a refused link's plain words, the
/// download's own, or the reader's).
class LookException implements Exception {
  /// The real reason, exactly as it was reported.
  final String message;

  const LookException(this.message);

  @override
  String toString() => message;
}

/// One reference video, ready to be read: the file
/// on this phone, the title its look will be named
/// for, and its length (the frame spread is computed
/// from it).
class LookReference {
  /// The reference file's path on this phone.
  final String filePath;

  /// The reference's title (a video's own title, or
  /// a picked file's name).
  final String title;

  /// The reference's length (zero when unknown —
  /// the frames then all come from its start).
  final Duration duration;

  const LookReference({
    required this.filePath,
    required this.title,
    required this.duration,
  });
}

/// What every look service must be able to do.
abstract class LookService {
  /// Reads the look of the video at [filePath]
  /// ([duration] long) and answers its measurement.
  /// Throws a LookException with the real reason
  /// when no frame of the video can be read.
  Future<LookMeasurement> measure({
    required String filePath,
    required Duration duration,
  });
}

/// The production look service: the seams above over
/// the handed-in frame grabber and the pure
/// measurement.
class AppLookService implements LookService {
  /// The frame grabber: the Direct Clips service's
  /// own grabFrame, handed in by the home that
  /// opened the match (its signature is the seam's
  /// own).
  final Future<String> Function({
    required String videoPath,
    required Duration at,
    int? maxLongSide,
  }) grabFrameFn;

  AppLookService({
    required Future<String> Function({
      required String videoPath,
      required Duration at,
      int? maxLongSide,
    }) grabFrame,
  }) : grabFrameFn = grabFrame;

  @override
  Future<LookMeasurement> measure({
    required String filePath,
    required Duration duration,
  }) async {
    // The frames, spread across the reference (the
    // pure spread): each grabbed small — a colour
    // reading needs a postcard, not the full frame —
    // decoded smaller still, and deleted once read.
    // A grab that fails skips its frame: the look is
    // read from the frames that stand.
    final frames = <FramePixels>[];
    for (final at in lookFramePositions(duration)) {
      String? framePath;
      try {
        framePath = await grabFrameFn(
          videoPath: filePath,
          at: at,
          maxLongSide: 320,
        );
        final pixels = await decodeFramePixels(framePath);
        if (pixels != null) frames.add(pixels);
      } catch (_) {
        // This frame could not be read: the rest
        // still stand (see the header).
      } finally {
        // The grabbed frame is spent either way.
        if (framePath != null) {
          try {
            await File(framePath).delete();
          } catch (_) {
            // Already gone: nothing to clean.
          }
        }
      }
    }
    // No frame at all could be read: the reference
    // cannot be matched, said plainly — never a
    // guessed look.
    if (frames.isEmpty) {
      throw const LookException(
        'No picture could be read from that video, '
        'so its look cannot be matched.',
      );
    }
    // The measurement itself: pure arithmetic over
    // the frames' pixels.
    return measureLook(frames);
  }
}

/// Decodes one frame file (a grabbed JPEG or PNG)
/// into raw pixels at most [targetWidth] wide — the
/// measurement's input. Null when the file cannot be
/// decoded as a picture at all.
Future<FramePixels?> decodeFramePixels(
  String path, {
  int targetWidth = 96,
}) async {
  try {
    // The file's bytes and their decoded frame,
    // scaled down by the codec itself (the cheapest
    // resize there is — the full picture is never
    // rasterised).
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: targetWidth,
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      // The raw RGBA bytes the measurement reads.
      final raw = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (raw == null) return null;
      return FramePixels(
        width: image.width,
        height: image.height,
        rgba: Uint8List.view(
          raw.buffer,
          raw.offsetInBytes,
          raw.lengthInBytes,
        ),
      );
    } finally {
      image.dispose();
    }
  } catch (_) {
    // Not a readable picture: an answer, like a
    // wrong shape.
    return null;
  }
}

/// What every reference fetcher must be able to do:
/// bring a pasted link's video onto the phone as a
/// reference.
abstract class LookReferenceFetcher {
  /// Downloads the video [url] names (its smallest
  /// quality — see the file header) and answers the
  /// reference it makes. Throws a LookException with
  /// the real reason when the link names no video or
  /// the download cannot be made.
  Future<LookReference> downloadLink(String url);
}

/// The production fetcher: the clipper door's own
/// source (clipper/clipper_source.dart) — the fetch
/// that reads the video's facts, then the download
/// that lands it. The downloaded file is an ordinary
/// download (the source's own permanent home): the
/// reference stays on the phone like any other, and
/// the user can clip it too.
class ClipperLookReferenceFetcher implements LookReferenceFetcher {
  /// The clipper source the door works through.
  final ClipperSource source;

  ClipperLookReferenceFetcher(this.source);

  @override
  Future<LookReference> downloadLink(String url) async {
    // The video the link names (null = not a YouTube
    // video link — a channel link names no single
    // video to read a look from).
    final videoId = extractYouTubeVideoId(url);
    if (videoId == null) {
      throw const LookException(
        'That is not a YouTube video link. Paste a '
        'link like https://www.youtube.com/watch?v=…',
      );
    }
    try {
      // The video's facts and its quality options.
      final info = await source.fetchInfo(videoId);
      // The smallest option: the least tall frame,
      // then the least heavy file — a reference is
      // read for its colour, so the small download is
      // the honest one (the brief's own words:
      // best-effort small). The options stand
      // tallest-first, so the smallest is the last —
      // chosen by measurement here, not by position,
      // so the rule survives a reordered list.
      var smallest = info.options.first;
      for (final option in info.options) {
        if (option.height < smallest.height ||
            (option.height == smallest.height &&
                option.sizeBytes > 0 &&
                (smallest.sizeBytes == 0 ||
                    option.sizeBytes < smallest.sizeBytes))) {
          smallest = option;
        }
      }
      // The download itself, awaited whole.
      final download = source.startDownload(info, smallest);
      final file = await download.result;
      return LookReference(
        filePath: file.path,
        title: info.title,
        duration: info.duration,
      );
    } on ClipperException catch (e) {
      // The engine's own words (unavailable, no
      // connection, …), carried as the match's.
      throw LookException(e.message);
    } catch (e) {
      // Anything else: still named, never silent.
      throw LookException('$e');
    }
  }
}
