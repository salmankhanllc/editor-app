// face_finder.dart — Direct Clips' eyes (wave 80):
// reads ONE still frame and answers where the biggest
// face in it sits, as fractions of the frame — the box
// the Clipper Layout bake (wave 67) then stacks on top
// of the tall frame.
//
// The route, and its honesty rules (PersonSegmenter's,
// restated for faces):
//   * The reading is GOOGLE ML KIT's Face Detection,
//     running ON THE PHONE (see FaceFinder.kt) through
//     the "editor/faces" platform channel. The model
//     ships inside the app; no frame is ever uploaded,
//     no account or API key exists, and nothing is
//     downloaded. When the platform has no detector (a
//     desktop build, an old phone), the ask fails with
//     a NAMED error — and the Direct Clips render then
//     honestly falls back to the full-frame layout,
//     never a guessed face box.
//   * No face in the frame is a plain answer (null),
//     not a failure: most frames of most videos hold no
//     face, and the clip then takes the blurred-fill
//     framing instead.
//
// Finding sits behind an interface, like every service
// in this app (PersonSegmenter, CaptionRecognizer): the
// platform implementation below, and a fake in the
// tests (test/fakes.dart).

import 'package:flutter/services.dart';

import '../models/facecam_box.dart';

/// A face-detection failure with its real reason in
/// [message]. [code] names the kind ('unavailable' —
/// no detector on this platform at all — is the one
/// the render branches on: the clip is then framed
/// full-frame, and no retry would change the answer).
class FaceFinderException implements Exception {
  /// The failure's kind ('unavailable', 'imageFailed',
  /// 'detectorFailed', or the platform's own code).
  final String code;

  /// The real reason, in plain words.
  final String message;

  const FaceFinderException(this.code, this.message);

  @override
  String toString() => message;
}

/// One found face: its rectangle as fractions of the
/// frame (x and w of the frame's width, y and h of its
/// height — FacecamBox's own measure, so the box the
/// layout reads is built from this without translation).
class FaceBox {
  // The face's left edge, as a fraction of the width.
  final double x;

  // The face's top edge, as a fraction of the height.
  final double y;

  // The face's width, as a fraction of the width.
  final double w;

  // The face's height, as a fraction of the height.
  final double h;

  const FaceBox({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  // The facecam crop this face asks for: the detector's
  // box is TIGHT around the face, and a facecam wants
  // headroom — the box grown by half in each dimension
  // around its own centre, then pinned inside the
  // frame by FacecamBox.clamped (which also enforces
  // the layout's minimum size).
  FacecamBox toFacecamBox() {
    // The grown size: half again in each dimension.
    final grownW = w * 1.5;
    final grownH = h * 1.5;
    // The centre stays the face's own.
    final centreX = x + w / 2;
    final centreY = y + h / 2;
    return FacecamBox(
      x: centreX - grownW / 2,
      y: centreY - grownH / 2,
      w: grownW,
      h: grownH,
    ).clamped();
  }

  // Two boxes are equal when every fraction matches.
  @override
  bool operator ==(Object other) =>
      other is FaceBox &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h;

  @override
  int get hashCode => Object.hash(x, y, w, h);
}

/// What every face finder must be able to do.
abstract class FaceFinder {
  /// Reads the still frame at [imagePath] and answers
  /// the biggest face's box, or null when the frame
  /// holds no face. Throws a FaceFinderException with
  /// the real reason when the reading itself cannot
  /// be made.
  Future<FaceBox?> findFace({required String imagePath});
}

/// Picks the platform's finder: the ML Kit channel
/// implementation. (There is no desktop detector — the
/// channel simply never answers there, and the ask
/// fails 'unavailable', in words.)
FaceFinder createDefaultFaceFinder() => AppFaceFinder();

/// The production finder: ML Kit on the phone, reached
/// through the "editor/faces" channel (FaceFinder.kt).
class AppFaceFinder implements FaceFinder {
  /// The platform channel. The name must match
  /// MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/faces');

  /// Creates the finder. [channel] is injectable so a
  /// test can drive this class over a mock channel
  /// instead of a phone.
  AppFaceFinder({MethodChannel? channel}) : _channelOverride = channel;

  /// The injected channel, when a test supplied one.
  final MethodChannel? _channelOverride;

  /// The channel in force.
  MethodChannel get _effectiveChannel => _channelOverride ?? _channel;

  @override
  Future<FaceBox?> findFace({required String imagePath}) async {
    // The whole reading sits inside one guard (wave
    // 82): whatever goes wrong — a channel surprise, a
    // malformed answer, a cast that does not hold —
    // leaves as a NAMED FaceFinderException, so the
    // render's fallback always gets its chance. Before
    // this guard, an unexpected throw escaped the
    // render's catches entirely and failed the clip it
    // was framing.
    try {
      return await _findFaceGuarded(imagePath);
    } on FaceFinderException {
      // Already named: straight through.
      rethrow;
    } catch (e) {
      // Anything else, named after the fact.
      throw FaceFinderException(
        'detectorFailed',
        'The face reader failed: $e',
      );
    }
  }

  // The reading itself, translated on every way out
  // (see findFace for the guard around it).
  Future<FaceBox?> _findFaceGuarded(String imagePath) async {
    // The ask itself, translated below on every way out.
    final Map<dynamic, dynamic> answer;
    try {
      // The native side reads the frame, runs the
      // detector and answers the biggest face's facts.
      final raw = await _effectiveChannel.invokeMethod<Map<dynamic, dynamic>>(
        'findFace',
        {'imagePath': imagePath},
      );
      // A channel that answers nothing answered wrongly.
      if (raw == null) {
        throw const FaceFinderException(
          'detectorFailed',
          'The face reader gave no answer.',
        );
      }
      answer = raw;
    } on FaceFinderException {
      // Our own refusal above: straight through.
      rethrow;
    } on MissingPluginException {
      // No native side at all (a desktop build, or an
      // APK from before this channel existed): named
      // plainly.
      throw const FaceFinderException(
        'unavailable',
        'Face finding is not available on this device.',
      );
    } on PlatformException catch (e) {
      // The native side's named refusal: its code and
      // its real words ride through.
      throw FaceFinderException(
        e.code,
        e.message ?? 'The face reader failed.',
      );
    }
    // No face in the frame: the plain null answer.
    if (answer['found'] != true) return null;
    // The box's fractions, read leniently (a missing
    // number is a broken answer, named as such rather
    // than guessed).
    final x = (answer['x'] as num?)?.toDouble();
    final y = (answer['y'] as num?)?.toDouble();
    final w = (answer['w'] as num?)?.toDouble();
    final h = (answer['h'] as num?)?.toDouble();
    if (x == null || y == null || w == null || h == null) {
      throw const FaceFinderException(
        'detectorFailed',
        'The face reader gave an incomplete answer.',
      );
    }
    // A box that cannot be a box (not finite, or no
    // size at all) is a broken answer too — the layout
    // maths downstream trusts these fractions.
    if (!x.isFinite || !y.isFinite || !w.isFinite || !h.isFinite ||
        w <= 0 || h <= 0) {
      throw const FaceFinderException(
        'detectorFailed',
        'The face reader gave an impossible answer.',
      );
    }
    return FaceBox(x: x, y: y, w: w, h: h);
  }
}
