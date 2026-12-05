// cutout_service.dart — the Person Cutout bake (wave 73):
// turns one clip's used window (or one photo) into a NEW
// file where the person is kept and the background is
// replaced, and hands back the new file's probed facts.
//
// The pipeline for a video, end to end:
//   1. the used window's frames are extracted as JPEGs at
//      the reading rate and size (models/cutout_settings
//      .dart decided both; engine/cutout_command.dart built
//      the command);
//   2. each frame is read by the on-device person
//      segmenter (engine/person_segmenter.dart — ML Kit on
//      the phone, nothing uploaded), which writes a mask
//      PNG per frame. A frame with NO person in it (or a
//      reading that failed) gets an all-white mask copied
//      in instead, so the composite keeps that frame's
//      original picture — never a hole, never a smear;
//   3. ONE composite command (alphamerge + overlay, see
//      cutout_command.dart) puts the person over the
//      chosen background at the source's full size, with
//      the window's sound re-encoded;
//   4. the finished file is probed, and the caller adds it
//      as a NEW clip (the original is untouched — the
//      editor state's addClips, one undo step).
//
// The working files (frames, masks) live in a work folder
// under the app's files folder and are DELETED when the
// bake ends, however it ends; only the finished cutout is
// kept, in the same files folder (a project source must
// never live in a temp or cache folder — the Layout
// bake's rule). Progress is reported as it truly happens
// (frames extracted, frames read, the composite's own
// progress), and a cancel is honoured between frames,
// between stages, and — on Android — inside a running
// ffmpeg stage (see cancelCurrentRun).
//
// Every refusal is named in plain words and thrown as a
// CutoutException: an unknown frame size, a window past
// the spoken limit, no frames readable, no person found
// anywhere, the segmenter unavailable, ffmpeg's own
// failure words. A cancel is a CutoutCancelled. No silent
// fallbacks, ever.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/cutout_settings.dart';
import 'cutout_command.dart';
import 'ffmpeg_kit_runner.dart';
import 'ffmpeg_runner.dart';
import 'media_probe.dart';
import 'person_segmenter.dart';

/// A cutout bake failure with the real reason in
/// [message] (a named refusal, or ffmpeg's own words).
class CutoutException implements Exception {
  /// The real reason, exactly as reported.
  final String message;

  const CutoutException(this.message);

  @override
  String toString() => message;
}

/// The bake was cancelled by the user: not a failure, and
/// reported as its own kind so the UI can say "cancelled"
/// instead of showing an error.
class CutoutCancelled implements Exception {
  const CutoutCancelled();

  @override
  String toString() => 'Cancelled.';
}

/// The user's hand on the bake's brake: the sheet creates
/// one per bake, its Cancel button calls [cancel], and the
/// bake reads [isCancelled] at every checkpoint.
class CutoutCancelToken {
  bool _cancelled = false;

  /// True once [cancel] has been called.
  bool get isCancelled => _cancelled;

  /// Asks the bake to stop at its next checkpoint.
  void cancel() => _cancelled = true;
}

/// Progress as the bake reports it: a 0.0–1.0 fraction of
/// the whole bake, and the stage's plain-words name.
typedef CutoutProgress = void Function(double fraction, String stage);

/// What a finished video bake hands back: the new file and
/// its probed facts, plus the frame counts the outcome
/// line is built from (see cutoutOutcomeNote).
class CutoutResult {
  /// The cutout MP4's full path (in the app's files folder).
  final String filePath;

  /// The finished frame's true size, from the probe.
  final int width;
  final int height;

  /// The finished video's true length, from the probe.
  final Duration duration;

  /// True when the finished file carries sound.
  final bool hasAudio;

  /// How many frames were read for their outlines.
  final int framesTotal;

  /// In how many of them a person was found and cut out.
  final int framesWithPerson;

  /// In how many the original picture was kept because no
  /// person was seen.
  final int framesKeptOriginal;

  /// In how many the original picture was kept because
  /// the reading itself failed. (Kept apart from
  /// [framesKeptOriginal] in the result; the outcome line
  /// speaks their sum — see cutoutOutcomeNote.)
  final int framesFailed;

  const CutoutResult({
    required this.filePath,
    required this.width,
    required this.height,
    required this.duration,
    required this.hasAudio,
    required this.framesTotal,
    required this.framesWithPerson,
    required this.framesKeptOriginal,
    required this.framesFailed,
  });
}

/// What a finished still bake hands back: the new photo's
/// path and its true size.
class CutoutStillResult {
  /// The cutout PNG's full path (in the app's files folder).
  final String filePath;

  /// The finished photo's true size.
  final int width;
  final int height;

  const CutoutStillResult({
    required this.filePath,
    required this.width,
    required this.height,
  });
}

/// What every Person Cutout baker must be able to do.
abstract class PersonCutoutService {
  /// Bakes the used window ([trimStart]..[trimEnd]) of the
  /// clip whose source is [sourcePath] (a
  /// [sourceWidth] x [sourceHeight] frame) into a person
  /// cutout over the [settings]' background. Reports
  /// progress through [onProgress]; stops with a
  /// CutoutCancelled when [token] is cancelled; throws a
  /// CutoutException with the real reason when the bake
  /// cannot be made.
  Future<CutoutResult> cutoutVideo({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration trimStart,
    required Duration trimEnd,
    required CutoutSettings settings,
    required CutoutCancelToken token,
    required CutoutProgress onProgress,
  });

  /// Cuts the person out of the one photo at [photoPath]
  /// (a [photoWidth] x [photoHeight] frame) onto the
  /// [settings]' background, as a new PNG. Progress is
  /// coarse and honest (three stages — a still has no
  /// per-frame counts to report). Throws a
  /// CutoutException with the real reason when it cannot
  /// be made — including "no person in this photo".
  Future<CutoutStillResult> cutoutStill({
    required String photoPath,
    required int photoWidth,
    required int photoHeight,
    required CutoutSettings settings,
    required CutoutCancelToken token,
    required CutoutProgress onProgress,
  });

  /// Stops a running ffmpeg stage NOW (the token alone
  /// only stops the bake BETWEEN stages). On Android this
  /// cancels the ffmpeg-kit session; elsewhere it is a
  /// no-op and the token's checkpoints do the stopping.
  void cancelCurrentRun();
}

/// Picks the platform's service, mirroring the other
/// createDefault* factories: the real runner, probe and
/// segmenter for the platform, the platform's files folder.
/// On Android the run-stopper is the ffmpeg-kit global
/// cancel (see ffmpeg_kit_runner.dart); elsewhere a running
/// stage is left to finish and the token stops the bake at
/// its next checkpoint. A screen that already owns a runner
/// and a probe hands them in, so the bake runs through the
/// screen's own seams (the Layout baker's habit).
PersonCutoutService createDefaultCutoutService({
  FfmpegRunner? runner,
  MediaProbe? probe,
}) {
  return AppPersonCutoutService(
    runner: runner ?? createDefaultRunner(),
    probe: probe ?? createDefaultProbe(),
    segmenter: createDefaultPersonSegmenter(),
    runCanceller:
        (!kIsWeb && Platform.isAndroid) ? cancelAllFfmpegKitSessions : null,
  );
}

/// The production service: runs the pipeline in the file
/// header through the platform seams.
class AppPersonCutoutService implements PersonCutoutService {
  /// The platform channel that answers the app's folders.
  /// The name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  /// The executor every ffmpeg stage runs through.
  final FfmpegRunner runner;

  /// The prober the finished file's facts are read with.
  final MediaProbe probe;

  /// The person reader (ML Kit on the phone).
  final PersonSegmenter segmenter;

  /// The command builder.
  final CutoutCommandBuilder builder;

  /// Stops a running ffmpeg stage, injected by the factory
  /// (the ffmpeg-kit cancel on Android); null where the
  /// platform has none.
  final void Function()? _runCancellerOverride;

  /// The files-folder answer, injected by tests (null = ask
  /// the platform).
  final Future<String?> Function()? _filesDirOverride;

  AppPersonCutoutService({
    required this.runner,
    required this.probe,
    required this.segmenter,
    this.builder = const CutoutCommandBuilder(),
    void Function()? runCanceller,
    Future<String?> Function()? filesDirPath,
  })  : _runCancellerOverride = runCanceller,
        _filesDirOverride = filesDirPath;

  @override
  void cancelCurrentRun() {
    // The injected platform stop, when there is one; a
    // failure inside it must never reach the user as a
    // crash — the token's checkpoints still stop the bake.
    try {
      _runCancellerOverride?.call();
    } catch (_) {
      // See above.
    }
  }

  /// The app's private files folder, asked from the
  /// platform (the Layout service's own route, for the
  /// same reason: a project source written into a guessed
  /// folder would silently break the project later).
  Future<String?> _filesDir() async {
    // The injected answer wins (tests).
    if (_filesDirOverride != null) return _filesDirOverride();
    try {
      return await _channel.invokeMethod<String>('filesDirPath');
    } catch (_) {
      // No answer is an answer: the folder is unknown.
      return null;
    }
  }

  /// The cutout folder inside the files folder, created on
  /// the way in — or the named refusal when there is no
  /// files folder to keep a project source in.
  Future<Directory> _cutoutDir() async {
    final files = await _filesDir();
    if (files == null) {
      throw const CutoutException(
        'There is no room on this phone to keep the video.',
      );
    }
    final dir = Directory('$files/cutout');
    await dir.create(recursive: true);
    return dir;
  }

  /// The cancel checkpoint every stage boundary and every
  /// frame passes through.
  void _throwIfCancelled(CutoutCancelToken token) {
    if (token.isCancelled) throw const CutoutCancelled();
  }

  @override
  Future<CutoutResult> cutoutVideo({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration trimStart,
    required Duration trimEnd,
    required CutoutSettings settings,
    required CutoutCancelToken token,
    required CutoutProgress onProgress,
  }) async {
    // Refusal one: the frame's size is not known — the
    // composite's geometry has nothing honest to work from.
    if (sourceWidth <= 0 || sourceHeight <= 0) {
      throw const CutoutException(
        'This clip\u2019s frame size is not known, so the '
        'cutout cannot be made.',
      );
    }
    // The used window, and refusal two: a window past the
    // spoken limit (see cutout_settings.dart's header) —
    // refused BEFORE any work, in words the sheet printed.
    final window = trimEnd - trimStart;
    if (window <= Duration.zero) {
      throw const CutoutException(
        'This clip has no used part to cut out.',
      );
    }
    if (!cutoutWindowAllowed(window)) {
      throw const CutoutException(
        'Person cutout works on up to 3 minutes at a time. '
        'Trim this clip to the part you want first.',
      );
    }
    // Refusal three: an image background with no photo
    // picked (the sheet prevents this; the bake refuses
    // too, so no caller can slip it past).
    if (!settings.isComplete) {
      throw const CutoutException(
        'Choose the photo to put behind the person first.',
      );
    }
    // The reading facts (cutout_settings.dart's decisions).
    final frameRate = cutoutFrameRateFor(window);
    final read = cutoutReadSize(sourceWidth, sourceHeight);
    // The permanent home and this bake's work folder.
    final cutoutDir = await _cutoutDir();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final work = Directory('${cutoutDir.path}/work-$stamp');
    final outputPath = '${cutoutDir.path}/cutout-$stamp.mp4';
    await work.create(recursive: true);
    try {
      _throwIfCancelled(token);
      // Stage 1: extract the window's frames for reading.
      onProgress(0, 'Reading frames');
      final framesDir = Directory('${work.path}/frames');
      final masksDir = Directory('${work.path}/masks');
      await framesDir.create();
      await masksDir.create();
      final extractArgs = builder.buildFrameExtraction(
        sourcePath: sourcePath,
        windowStart: trimStart,
        windowLength: window,
        frameRate: frameRate,
        readWidth: read.width,
        readHeight: read.height,
        framesPattern: '${framesDir.path}/f%04d.jpg',
      );
      final extracted = await runner.run(
        extractArgs,
        outputPath: '${framesDir.path}/f%04d.jpg',
        totalDuration: window,
        onProgress: (p) => onProgress(p * 0.1, 'Reading frames'),
      );
      _throwIfCancelled(token);
      if (!extracted.success) {
        throw CutoutException(extracted.errorMessage);
      }
      // The frames that actually landed, in order.
      final frames = framesDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.jpg'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      if (frames.isEmpty) {
        throw const CutoutException(
          'No frames could be read from this clip.',
        );
      }
      // The all-person mask the no-person moments fall
      // back to (see the header).
      final whitePath = '${work.path}/white.png';
      final white = await runner.run(
        builder.buildWhiteMask(
          width: read.width,
          height: read.height,
          outputPath: whitePath,
        ),
        outputPath: whitePath,
      );
      if (!white.success) {
        throw CutoutException(white.errorMessage);
      }
      // Stage 2: read every frame's outline. One frame at
      // a time — the segmenter is a phone model, and the
      // loop is where cancel lives (checked per frame).
      var withPerson = 0;
      var keptOriginal = 0;
      var failed = 0;
      for (var i = 0; i < frames.length; i++) {
        _throwIfCancelled(token);
        // This frame's mask slot (the composite reads the
        // sequence by these names).
        final maskFile = File(
            '${masksDir.path}/m${(i + 1).toString().padLeft(4, '0')}.png');
        // The reading, and what becomes of it.
        try {
          final info = await segmenter.segment(
            imagePath: frames[i].path,
            maskPath: maskFile.path,
          );
          if (cutoutFrameAction(info.personFraction) ==
              CutoutFrameAction.useMask) {
            // A person: their own mask steers the composite.
            withPerson++;
          } else {
            // Nobody there: the original frame is kept —
            // the all-person mask stands in for this frame.
            await File(whitePath).copy(maskFile.path);
            keptOriginal++;
          }
        } on SegmenterException catch (e) {
          // The segmenter itself is absent: abort on the
          // FIRST frame with its named words rather than
          // grinding through the whole clip (see
          // person_segmenter.dart).
          if (i == 0 && e.code == 'unavailable') {
            throw CutoutException(e.message);
          }
          // Any other reading failure: this frame keeps its
          // original picture, counted apart (the outcome
          // line speaks kept + failed together).
          await File(whitePath).copy(maskFile.path);
          failed++;
        }
        onProgress(
          0.1 + 0.65 * (i + 1) / frames.length,
          'Finding the person',
        );
      }
      _throwIfCancelled(token);
      // Refusal four: nobody was found in ANY frame — a
      // cutout of an empty scene is not a cutout, and the
      // user is told so instead of being handed back their
      // own clip as if something had happened.
      if (withPerson == 0) {
        throw const CutoutException(
          'No person was found in the used part of this '
          'clip, so there is nothing to cut out.',
        );
      }
      // Stage 3: the composite — one command, the person
      // over the chosen background at full size.
      onProgress(0.75, 'Putting it together');
      final compositeArgs = builder.buildComposite(
        sourcePath: sourcePath,
        windowStart: trimStart,
        windowLength: window,
        maskPattern: '${masksDir.path}/m%04d.png',
        frameRate: frameRate,
        sourceWidth: sourceWidth,
        sourceHeight: sourceHeight,
        settings: settings,
        outputPath: outputPath,
      );
      final composed = await runner.run(
        compositeArgs,
        outputPath: outputPath,
        totalDuration: window,
        onProgress: (p) =>
            onProgress(0.75 + p * 0.25, 'Putting it together'),
      );
      // A cancel that landed during the composite wins
      // over its result, whatever the result was (a killed
      // session reports failure; a finished one is moot).
      _throwIfCancelled(token);
      if (!composed.success) {
        throw CutoutException(composed.errorMessage);
      }
      // The finished file's true facts, for the new clip.
      final MediaInfo info;
      try {
        info = await probe.probe(outputPath);
      } catch (e) {
        throw CutoutException('The video was made but could not '
            'be read back: $e');
      }
      onProgress(1, 'Done');
      return CutoutResult(
        filePath: outputPath,
        width: info.width,
        height: info.height,
        duration: info.duration,
        hasAudio: info.hasAudio,
        framesTotal: frames.length,
        framesWithPerson: withPerson,
        framesKeptOriginal: keptOriginal,
        framesFailed: failed,
      );
    } catch (_) {
      // A failed or cancelled bake keeps nothing: a
      // half-made cutout must never surface as a clip.
      try {
        await File(outputPath).delete();
      } catch (_) {
        // It may never have been made: nothing to delete.
      }
      rethrow;
    } finally {
      // The work folder (frames, masks) goes either way:
      // it is scratch, and hundreds of frames per bake
      // would fill the phone if they stayed.
      try {
        await work.delete(recursive: true);
      } catch (_) {
        // A work folder that will not delete is litter,
        // not a failure of the bake.
      }
    }
  }

  @override
  Future<CutoutStillResult> cutoutStill({
    required String photoPath,
    required int photoWidth,
    required int photoHeight,
    required CutoutSettings settings,
    required CutoutCancelToken token,
    required CutoutProgress onProgress,
  }) async {
    // Refusal one: the photo's size is not known.
    if (photoWidth <= 0 || photoHeight <= 0) {
      throw const CutoutException(
        'This photo\u2019s size is not known, so the cutout '
        'cannot be made.',
      );
    }
    // Refusal two: an image background with no photo picked.
    if (!settings.isComplete) {
      throw const CutoutException(
        'Choose the photo to put behind the person first.',
      );
    }
    _throwIfCancelled(token);
    // The permanent home and this bake's scratch (the
    // reading copy and the mask are deleted at the end;
    // only the finished photo is kept).
    final cutoutDir = await _cutoutDir();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final readPath = '${cutoutDir.path}/still-read-$stamp.jpg';
    final maskPath = '${cutoutDir.path}/still-mask-$stamp.png';
    final outputPath = '${cutoutDir.path}/cutout-still-$stamp.png';
    try {
      // Stage 1: the reading copy at the read size (a
      // photo can be far bigger than the outline needs —
      // the mask is stretched back by the composite).
      onProgress(0, 'Reading the photo');
      final read = cutoutReadSize(photoWidth, photoHeight);
      final copied = await runner.run(
        builder.buildStillReadCopy(
          photoPath: photoPath,
          readWidth: read.width,
          readHeight: read.height,
          outputPath: readPath,
        ),
        outputPath: readPath,
      );
      _throwIfCancelled(token);
      if (!copied.success) {
        throw CutoutException(copied.errorMessage);
      }
      // Stage 2: the one reading — the copy's mask.
      onProgress(0.3, 'Finding the person');
      final SegmentMaskInfo info;
      try {
        info = await segmenter.segment(
          imagePath: readPath,
          maskPath: maskPath,
        );
      } on SegmenterException catch (e) {
        // The reader's named words are the bake's refusal.
        throw CutoutException(e.message);
      }
      // Refusal three: nobody in the photo.
      if (cutoutFrameAction(info.personFraction) ==
          CutoutFrameAction.keepOriginal) {
        throw const CutoutException(
          'No person was found in this photo, so there is '
          'nothing to cut out.',
        );
      }
      _throwIfCancelled(token);
      // Stage 3: the composite — one frame of the video
      // graph, at the photo's full size.
      onProgress(0.8, 'Putting it together');
      final composed = await runner.run(
        builder.buildStillComposite(
          photoPath: photoPath,
          maskPath: maskPath,
          width: photoWidth,
          height: photoHeight,
          settings: settings,
          outputPath: outputPath,
        ),
        outputPath: outputPath,
      );
      _throwIfCancelled(token);
      if (!composed.success) {
        throw CutoutException(composed.errorMessage);
      }
      onProgress(1, 'Done');
      return CutoutStillResult(
        filePath: outputPath,
        width: photoWidth,
        height: photoHeight,
      );
    } catch (_) {
      // A failed or cancelled bake keeps nothing.
      try {
        await File(outputPath).delete();
      } catch (_) {
        // It may never have been made.
      }
      rethrow;
    } finally {
      // The reading copy and the mask are scratch either way.
      for (final scratch in [readPath, maskPath]) {
        try {
          await File(scratch).delete();
        } catch (_) {
          // It may never have been made.
        }
      }
    }
  }
}
