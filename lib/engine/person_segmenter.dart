// person_segmenter.dart — Person Cutout's eyes (wave 73):
// reads ONE still frame and answers where the person is,
// as a mask file plus the share of the frame the person
// covers.
//
// The route, and its honesty rules:
//   * The reading is GOOGLE ML KIT's Selfie Segmentation,
//     running ON THE PHONE (see PersonSegmenter.kt) through
//     the "editor/cutout" platform channel. The model ships
//     inside the app; no frame is ever uploaded, no account
//     or API key exists, and nothing is downloaded. When the
//     platform has no segmenter (a desktop build, an old
//     phone), the ask fails with a NAMED error — never a
//     silent empty mask (LESSONS.md rule 3).
//   * The mask is an ordinary grayscale PNG written next to
//     the frame: white where the person is, black where
//     they are not, grey at the soft edges — exactly the
//     shape ffmpeg's alphamerge reads (engine/
//     cutout_command.dart), so the composite never needs to
//     know ML Kit exists.
//   * The person's share of the frame (personFraction)
//     rides along: the bake's "is anyone in this frame at
//     all" decision (models/cutout_settings.dart) is made
//     from it, in Dart, where it is unit-tested.
//
// Segmenting sits behind an interface, like every service
// in this app (CaptionRecognizer, MomentFinder): the
// platform implementation below, and a fake in the tests
// (test/fakes.dart), so the bake's flow is exercised
// without a phone.

import 'package:flutter/services.dart';

/// A person-segmentation failure with its real reason in
/// [message]. [code] names the kind for the bake's one
/// special case: 'unavailable' (no segmenter on this
/// platform at all) aborts a bake on its FIRST frame —
/// grinding through hundreds of frames that will all fail
/// the same way would waste the user's time; every other
/// code is a per-frame failure the bake absorbs by keeping
/// that frame's original picture.
class SegmenterException implements Exception {
  /// The failure's kind ('unavailable', 'imageFailed',
  /// 'segmenterFailed', or the platform's own code).
  final String code;

  /// The real reason, in plain words.
  final String message;

  const SegmenterException(this.code, this.message);

  @override
  String toString() => message;
}

/// What one frame's reading answers: the mask's size and
/// the share of the frame the person covers. The mask
/// itself is a FILE (at the path the caller asked for),
/// never bytes through the channel — a video bake reads
/// hundreds of frames, and files are the honest medium.
class SegmentMaskInfo {
  /// The mask's pixel size (the frame's size as read).
  final int width;
  final int height;

  /// The share of the frame's pixels that read as person,
  /// 0.0–1.0 (the native side counts pixels at or over
  /// half confidence).
  final double personFraction;

  const SegmentMaskInfo({
    required this.width,
    required this.height,
    required this.personFraction,
  });
}

/// What every person segmenter must be able to do.
abstract class PersonSegmenter {
  /// Reads the still frame at [imagePath], writes its
  /// person mask as a grayscale PNG at [maskPath], and
  /// answers the mask's facts. Throws a SegmenterException
  /// with the real reason when the reading cannot be made.
  Future<SegmentMaskInfo> segment({
    required String imagePath,
    required String maskPath,
  });
}

/// Picks the platform's segmenter: the ML Kit channel
/// implementation. (There is no desktop segmenter — the
/// channel simply never answers there, and the ask fails
/// 'unavailable', in words.)
PersonSegmenter createDefaultPersonSegmenter() => AppPersonSegmenter();

/// The production segmenter: ML Kit on the phone, reached
/// through the "editor/cutout" channel (PersonSegmenter.kt
/// in MainActivity.kt's family).
class AppPersonSegmenter implements PersonSegmenter {
  /// The platform channel. The name must match
  /// MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/cutout');

  /// Creates the segmenter. [channel] is injectable so a
  /// test can drive this class over a mock channel instead
  /// of a phone.
  AppPersonSegmenter({MethodChannel? channel})
      : _channelOverride = channel;

  /// The injected channel, when a test supplied one.
  final MethodChannel? _channelOverride;

  /// The channel in force.
  MethodChannel get _effectiveChannel => _channelOverride ?? _channel;

  @override
  Future<SegmentMaskInfo> segment({
    required String imagePath,
    required String maskPath,
  }) async {
    // The ask itself, translated below on every way out.
    final Map<dynamic, dynamic> answer;
    try {
      // The native side reads the frame, runs the model
      // and writes the mask file; the answer is the facts.
      final raw = await _effectiveChannel.invokeMethod<Map<dynamic, dynamic>>(
        'segment',
        {'imagePath': imagePath, 'maskPath': maskPath},
      );
      // A channel that answers nothing answered wrongly.
      if (raw == null) {
        throw const SegmenterException(
          'segmenterFailed',
          'The person reader gave no answer.',
        );
      }
      answer = raw;
    } on SegmenterException {
      // Our own refusal above: straight through.
      rethrow;
    } on MissingPluginException {
      // No native side at all (a desktop build, or an APK
      // from before this channel existed): named plainly.
      throw const SegmenterException(
        'unavailable',
        'Person cutout is not available on this device.',
      );
    } on PlatformException catch (e) {
      // The native side's named refusal: its code and its
      // real words ride through.
      throw SegmenterException(
        e.code,
        e.message ?? 'The person reader failed.',
      );
    }
    // The facts, read leniently (a missing number is a
    // broken answer, named as such rather than guessed).
    final width = (answer['width'] as num?)?.toInt();
    final height = (answer['height'] as num?)?.toInt();
    final fraction = (answer['personFraction'] as num?)?.toDouble();
    if (width == null || height == null || fraction == null) {
      throw const SegmenterException(
        'segmenterFailed',
        'The person reader gave an incomplete answer.',
      );
    }
    return SegmentMaskInfo(
      width: width,
      height: height,
      personFraction: fraction,
    );
  }
}
