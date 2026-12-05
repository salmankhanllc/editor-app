// scene_service.dart — the 3D Photo Scene bake (wave
// 79): turns one photo into a NEW silent clip where a
// camera move films it — layered with parallax when the
// phone's person reader finds someone in it — and hands
// back the new file's probed facts.
//
// The pipeline, end to end:
//   1. the person probe (probePerson): the photo is read
//      at the cutout's reading size by the on-device
//      person segmenter (engine/person_segmenter.dart —
//      ML Kit on the phone, nothing uploaded), which
//      writes ONE mask. The probe's answer — found or
//      not, and the mask's path when found — steers both
//      the sheet (Depth and Focus stand only when a
//      person stands) and the bake. A probe whose reader
//      is unavailable answers "not found" WITH the
//      reason in its note, never a silent empty mask:
//      the scene then honestly moves as one picture.
//   2. the layer preparation (inside renderScene): the
//      person layer PNG (the photo wearing the mask as
//      alpha — engine/scene_command.dart) and the light
//      picture (engine/scene_light.dart) are made in a
//      work folder;
//   3. ONE render command films the scene (the camera
//      expressions, the parallax layers, the light, the
//      colour look — scene_command.dart's header tells
//      the whole shape), with the silent track the
//      photo-to-video clips carry;
//   4. the finished file is probed, and the caller adds
//      it as a NEW clip (the editor's flow) or opens a
//      new project on it (the Photo to Video door's
//      flow). The photo itself is never touched.
//
// The working files live in a work folder under the
// app's files folder and are DELETED when the bake ends,
// however it ends; only the finished scene is kept, in
// the same files folder (a project source must never
// live in a temp or cache folder — the cutout bake's
// rule). A probe's mask is the one scratch file that
// outlives its call — the sheet holds it between the
// probe and the bake — and the bake CONSUMES it (its
// folder is deleted when the bake ends); a probe the
// user walks away from is discarded through
// discardProbe. Progress is reported as it truly
// happens, and a cancel is honoured between stages and —
// on Android — inside the running render.
//
// Every refusal is named in plain words and thrown as a
// SceneException: an unknown size, a scene past the
// spoken limit, the reader's failure at bake time,
// ffmpeg's own failure words. A cancel is a
// SceneCancelled. No silent fallbacks, ever.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/cutout_settings.dart';
import '../models/scene_settings.dart';
import 'cutout_command.dart';
import 'ffmpeg_kit_runner.dart';
import 'ffmpeg_runner.dart';
import 'media_probe.dart';
import 'person_segmenter.dart';
import 'scene_command.dart';
import 'scene_light.dart';

/// A scene bake failure with the real reason in
/// [message] (a named refusal, or ffmpeg's own words).
class SceneException implements Exception {
  /// The real reason, exactly as reported.
  final String message;

  const SceneException(this.message);

  @override
  String toString() => message;
}

/// The bake was cancelled by the user: not a failure,
/// and reported as its own kind so the UI can say
/// "cancelled" instead of showing an error.
class SceneCancelled implements Exception {
  const SceneCancelled();

  @override
  String toString() => 'Cancelled.';
}

/// The user's hand on the bake's brake: the sheet
/// creates one per bake, its Cancel button calls
/// [cancel], and the bake reads [isCancelled] at every
/// checkpoint (the cutout token's twin).
class SceneCancelToken {
  bool _cancelled = false;

  /// True once [cancel] has been called.
  bool get isCancelled => _cancelled;

  /// Asks the bake to stop at its next checkpoint.
  void cancel() => _cancelled = true;
}

/// Progress as the bake reports it: a 0.0–1.0 fraction
/// of the whole bake, and the stage's plain-words name.
typedef SceneProgress = void Function(double fraction, String stage);

/// What a person probe answers: whether someone stands
/// in the photo, the share of it they cover, the mask
/// the bake will use when someone does, and — when the
/// reader itself could not answer — the plain-words
/// note saying why (the scene then moves as one
/// picture, and the sheet prints the note).
class ScenePersonProbe {
  /// True when a person was found (the mask stands).
  final bool found;

  /// The share of the photo the person covers, 0.0–1.0
  /// (0 when the reader could not answer).
  final double personFraction;

  /// The mask PNG's path when [found] — the bake
  /// consumes it (see the header); null otherwise.
  final String? maskPath;

  /// Why the reader could not answer, in plain words,
  /// when that is what happened; null when it answered.
  final String? note;

  const ScenePersonProbe({
    required this.found,
    required this.personFraction,
    required this.maskPath,
    required this.note,
  });
}

/// What a finished bake hands back: the new file and
/// its probed facts.
class SceneResult {
  /// The scene MP4's full path (in the app's files folder).
  final String filePath;

  /// The finished frame's true size, from the probe.
  final int width;
  final int height;

  /// The finished video's true length, from the probe.
  final Duration duration;

  /// True when the finished file carries sound (the
  /// scene's silent track — always true for a bake that
  /// landed, stated so the caller's Clip is honest).
  final bool hasAudio;

  /// True when the scene was filmed in layers (a person
  /// was probed and the mask stood at bake time).
  final bool layered;

  const SceneResult({
    required this.filePath,
    required this.width,
    required this.height,
    required this.duration,
    required this.hasAudio,
    required this.layered,
  });
}

/// What every 3D Photo Scene baker must be able to do.
abstract class PhotoSceneService {
  /// Reads the photo at [imagePath] (a
  /// [imageWidth]x[imageHeight] frame) for a person and
  /// answers the probe (see the header): found + the
  /// mask's path, or not found — with the reader's own
  /// words in the note when the reader could not answer.
  /// A probe never throws for the reader's failures; it
  /// throws a SceneException only when the bake's own
  /// house (the files folder) is missing.
  Future<ScenePersonProbe> probePerson({
    required String imagePath,
    required int imageWidth,
    required int imageHeight,
  });

  /// Throws a probe's mask away (the sheet closed
  /// without a bake): deletes the mask and its folder.
  /// A null or already-gone path is a quiet no-op.
  Future<void> discardProbe(String? maskPath);

  /// Grabs one frame of the video at [videoPath], at
  /// [at] into it, as a JPEG in the scene folder, and
  /// answers its path — the picture the editor's flow
  /// builds a scene from. The caller owns the file and
  /// deletes it when the flow is done. Throws a
  /// SceneException with the real reason when the frame
  /// cannot be grabbed.
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
  });

  /// Films the photo at [photoPath] (a
  /// [photoWidth]x[photoHeight] frame) into a scene of
  /// [duration] on the [canvasWidth]x[canvasHeight]
  /// canvas, with [settings] — layered when [maskPath]
  /// stands (a probe's mask, CONSUMED by the bake: its
  /// folder is deleted when the bake ends, however it
  /// ends). Reports progress through [onProgress]; stops
  /// with a SceneCancelled when [token] is cancelled;
  /// throws a SceneException with the real reason when
  /// the bake cannot be made.
  Future<SceneResult> renderScene({
    required String photoPath,
    required int photoWidth,
    required int photoHeight,
    required String? maskPath,
    required SceneSettings settings,
    required Duration duration,
    required int canvasWidth,
    required int canvasHeight,
    required SceneCancelToken token,
    required SceneProgress onProgress,
  });

  /// Stops a running ffmpeg stage NOW (the token alone
  /// only stops the bake BETWEEN stages). On Android
  /// this cancels the ffmpeg-kit session; elsewhere it
  /// is a no-op and the token's checkpoints do the
  /// stopping.
  void cancelCurrentRun();
}

/// Picks the platform's service, mirroring the other
/// createDefault* factories: the real runner, probe,
/// segmenter and light painter for the platform, the
/// platform's files folder. A screen that already owns a
/// runner and a probe hands them in, so the bake runs
/// through the screen's own seams (the cutout baker's
/// habit).
PhotoSceneService createDefaultSceneService({
  FfmpegRunner? runner,
  MediaProbe? probe,
}) {
  return AppPhotoSceneService(
    runner: runner ?? createDefaultRunner(),
    probe: probe ?? createDefaultProbe(),
    segmenter: createDefaultPersonSegmenter(),
    lightRenderer: createDefaultSceneLightRenderer(),
    runCanceller:
        (!kIsWeb && Platform.isAndroid) ? cancelAllFfmpegKitSessions : null,
  );
}

/// The production service: runs the pipeline in the file
/// header through the platform seams.
class AppPhotoSceneService implements PhotoSceneService {
  /// The platform channel that answers the app's folders.
  /// The name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  /// The executor every ffmpeg stage runs through.
  final FfmpegRunner runner;

  /// The prober the finished file's facts are read with.
  final MediaProbe probe;

  /// The person reader (ML Kit on the phone).
  final PersonSegmenter segmenter;

  /// The light painter (the app's own dart:ui drawings).
  final SceneLightRenderer lightRenderer;

  /// The scene command builder.
  final SceneCommandBuilder builder;

  /// The cutout builder, borrowed for its still reading
  /// copy (the probe reads the photo exactly the way a
  /// cutout still does — one reading size, one JPEG).
  final CutoutCommandBuilder _cutoutBuilder;

  /// Stops a running ffmpeg stage, injected by the
  /// factory (the ffmpeg-kit cancel on Android); null
  /// where the platform has none.
  final void Function()? _runCancellerOverride;

  /// The files-folder answer, injected by tests (null =
  /// ask the platform).
  final Future<String?> Function()? _filesDirOverride;

  AppPhotoSceneService({
    required this.runner,
    required this.probe,
    required this.segmenter,
    required this.lightRenderer,
    this.builder = const SceneCommandBuilder(),
    this._cutoutBuilder = const CutoutCommandBuilder(),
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
  /// platform (the cutout service's own route, for the
  /// same reason: a project source written into a
  /// guessed folder would silently break the project).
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

  /// The scene folder inside the files folder, created
  /// on the way in — or the named refusal when there is
  /// no files folder to keep a project source in.
  Future<Directory> _sceneDir() async {
    final files = await _filesDir();
    if (files == null) {
      throw const SceneException(
        'There is no room on this phone to keep the video.',
      );
    }
    final dir = Directory('$files/scene');
    await dir.create(recursive: true);
    return dir;
  }

  /// The cancel checkpoint every stage boundary passes
  /// through.
  void _throwIfCancelled(SceneCancelToken token) {
    if (token.isCancelled) throw const SceneCancelled();
  }

  @override
  Future<ScenePersonProbe> probePerson({
    required String imagePath,
    required int imageWidth,
    required int imageHeight,
  }) async {
    // An unknown size cannot be read honestly (the
    // reading copy is scaled from it): the probe answers
    // not found, with the reason — the scene then moves
    // as one picture rather than guessing.
    if (imageWidth <= 0 || imageHeight <= 0) {
      return const ScenePersonProbe(
        found: false,
        personFraction: 0,
        maskPath: null,
        note: 'This photo\u2019s size is not known, so the '
            'person reader could not look at it.',
      );
    }
    // The probe's own folder inside the scene folder:
    // the reading copy (deleted when the probe lands)
    // and the mask (kept for the bake, when one stands).
    final sceneDir = await _sceneDir();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final dir = Directory('${sceneDir.path}/probe-$stamp');
    await dir.create(recursive: true);
    final readPath = '${dir.path}/read.jpg';
    final maskPath = '${dir.path}/mask.png';
    // Whether the mask stays for a bake: set only on the
    // found path below; the cleanup reads it.
    var keepMask = false;
    try {
      // The reading copy at the cutout's reading size
      // (the mask is stretched back by the layer prep).
      final read = cutoutReadSize(imageWidth, imageHeight);
      final copied = await runner.run(
        _cutoutBuilder.buildStillReadCopy(
          photoPath: imagePath,
          readWidth: read.width,
          readHeight: read.height,
          outputPath: readPath,
        ),
        outputPath: readPath,
      );
      if (!copied.success) {
        throw SceneException(copied.errorMessage);
      }
      // The one reading.
      final SegmentMaskInfo info;
      try {
        info = await segmenter.segment(
          imagePath: readPath,
          maskPath: maskPath,
        );
      } on SegmenterException catch (e) {
        // The reader could not answer (absent on this
        // device, or it failed): the probe says so in
        // words and the scene moves as one picture —
        // never a silent empty mask (see the header).
        return ScenePersonProbe(
          found: false,
          personFraction: 0,
          maskPath: null,
          note: e.message,
        );
      }
      // The cutout's own decision: does this share of
      // the frame count as a person standing in it?
      if (!maskCountsAsPerson(info.personFraction)) {
        return ScenePersonProbe(
          found: false,
          personFraction: info.personFraction,
          maskPath: null,
          note: null,
        );
      }
      // A person stands: the mask stays for the bake.
      keepMask = true;
      return ScenePersonProbe(
        found: true,
        personFraction: info.personFraction,
        maskPath: maskPath,
        note: null,
      );
    } finally {
      // The reading copy is scratch either way.
      try {
        await File(readPath).delete();
      } catch (_) {
        // It may never have been made.
      }
      // A probe that found nobody keeps nothing: its
      // whole folder (any partial mask included) goes
      // now. A found probe's folder stays — the bake
      // consumes it (see the header).
      if (!keepMask) {
        try {
          await dir.delete(recursive: true);
        } catch (_) {
          // Already gone: nothing to clean.
        }
      }
    }
  }

  @override
  Future<void> discardProbe(String? maskPath) async {
    // Nothing handed in: nothing to discard.
    if (maskPath == null) return;
    // The mask's folder is the probe's own (see
    // probePerson): deleting the folder throws the whole
    // probe away.
    try {
      await Directory(File(maskPath).parent.path).delete(recursive: true);
    } catch (_) {
      // Already gone: the discard is done either way.
    }
  }

  @override
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
  }) async {
    // The frame's home: the scene folder (the caller
    // deletes the file when its flow is done).
    final sceneDir = await _sceneDir();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final outputPath = '${sceneDir.path}/frame-$stamp.jpg';
    // The grab itself: one frame at the asked moment.
    final grabbed = await runner.run(
      builder.buildFrameGrab(
        videoPath: videoPath,
        at: at,
        outputPath: outputPath,
      ),
      outputPath: outputPath,
    );
    if (!grabbed.success) {
      throw SceneException(grabbed.errorMessage);
    }
    return outputPath;
  }

  @override
  Future<SceneResult> renderScene({
    required String photoPath,
    required int photoWidth,
    required int photoHeight,
    required String? maskPath,
    required SceneSettings settings,
    required Duration duration,
    required int canvasWidth,
    required int canvasHeight,
    required SceneCancelToken token,
    required SceneProgress onProgress,
  }) async {
    // The mask's folder is consumed by this bake however
    // it ends (see the header): its deletion is armed
    // here, before any refusal can skip it.
    final maskDir = maskPath == null ? null : File(maskPath).parent;
    try {
      return await _renderSceneInner(
        photoPath: photoPath,
        photoWidth: photoWidth,
        photoHeight: photoHeight,
        maskPath: maskPath,
        settings: settings,
        duration: duration,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        token: token,
        onProgress: onProgress,
      );
    } finally {
      // The consumed probe goes, success or failure.
      if (maskDir != null) {
        try {
          await maskDir.delete(recursive: true);
        } catch (_) {
          // Already gone: the consumption is done.
        }
      }
    }
  }

  // The bake itself, under renderScene's mask-keeping.
  Future<SceneResult> _renderSceneInner({
    required String photoPath,
    required int photoWidth,
    required int photoHeight,
    required String? maskPath,
    required SceneSettings settings,
    required Duration duration,
    required int canvasWidth,
    required int canvasHeight,
    required SceneCancelToken token,
    required SceneProgress onProgress,
  }) async {
    // Refusal one: a size is not known — the render's
    // geometry has nothing honest to work from.
    if (photoWidth <= 0 || photoHeight <= 0) {
      throw const SceneException(
        'This photo\u2019s size is not known, so the scene '
        'cannot be made.',
      );
    }
    if (canvasWidth <= 0 || canvasHeight <= 0) {
      throw const SceneException(
        'The scene\u2019s frame size is not known, so the '
        'scene cannot be made.',
      );
    }
    // Refusal two: a scene past the spoken limit (see
    // scene_settings.dart's header) — refused BEFORE any
    // work, in the words the sheet printed.
    if (!sceneDurationAllowed(duration)) {
      throw const SceneException(
        'A 3D scene runs up to a minute at a time. Use a '
        'shorter part of the clip first.',
      );
    }
    // The camera track the bake films: the recorded
    // track when one stands, else the preset's — clamped
    // either way (the model's own resolution).
    final cameraTrack =
        sceneCameraTrack(settings, duration.inMilliseconds / 1000);
    // The permanent home and this bake's work folder.
    final sceneDir = await _sceneDir();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final work = Directory('${sceneDir.path}/work-$stamp');
    final outputPath = '${sceneDir.path}/scene-$stamp.mp4';
    await work.create(recursive: true);
    try {
      _throwIfCancelled(token);
      // Stage 1: the layers — the person layer from the
      // probe's mask, and the light picture, each made
      // once in the work folder.
      onProgress(0, 'Preparing the layers');
      String? personPath;
      if (maskPath != null) {
        personPath = '${work.path}/person.png';
        final prepped = await runner.run(
          builder.buildPersonLayer(
            photoPath: photoPath,
            maskPath: maskPath,
            photoWidth: photoWidth,
            photoHeight: photoHeight,
            outputPath: personPath,
          ),
          outputPath: personPath,
        );
        _throwIfCancelled(token);
        if (!prepped.success) {
          throw SceneException(prepped.errorMessage);
        }
      }
      String? lightPath;
      if (settings.light != SceneLightKind.none) {
        lightPath = '${work.path}/light.png';
        // The sweep's picture is drawn twice the canvas
        // wide (its band crosses the frame by travel);
        // the glow's at the canvas's own size.
        final lightWidth = settings.light == SceneLightKind.goldenSweep
            ? canvasWidth * 2
            : canvasWidth;
        await lightRenderer.render(
          kind: settings.light,
          width: lightWidth,
          height: canvasHeight,
          outputPath: lightPath,
        );
        _throwIfCancelled(token);
      }
      onProgress(0.15, 'Filming the scene');
      // Stage 2: the ONE render — camera, layers, light
      // and look in a single command.
      final args = builder.buildScene(
        photoPath: photoPath,
        personPath: personPath,
        lightPath: lightPath,
        settings: settings,
        cameraTrack: cameraTrack,
        duration: duration,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        outputPath: outputPath,
      );
      final rendered = await runner.run(
        args,
        outputPath: outputPath,
        totalDuration: duration,
        onProgress: (p) => onProgress(0.15 + p * 0.85, 'Filming the scene'),
      );
      // A cancel that landed during the render wins over
      // its result, whatever the result was.
      _throwIfCancelled(token);
      if (!rendered.success) {
        throw SceneException(rendered.errorMessage);
      }
      // The finished file's true facts, for the new clip.
      final MediaInfo info;
      try {
        info = await probe.probe(outputPath);
      } catch (e) {
        throw SceneException('The scene was made but could not '
            'be read back: $e');
      }
      onProgress(1, 'Done');
      return SceneResult(
        filePath: outputPath,
        width: info.width,
        height: info.height,
        duration: info.duration,
        hasAudio: info.hasAudio,
        layered: personPath != null,
      );
    } catch (_) {
      // A failed or cancelled bake keeps nothing: a
      // half-made scene must never surface as a clip.
      try {
        await File(outputPath).delete();
      } catch (_) {
        // It may never have been made: nothing to delete.
      }
      rethrow;
    } finally {
      // The work folder (layer pictures) goes either
      // way: it is scratch.
      try {
        await work.delete(recursive: true);
      } catch (_) {
        // A work folder that will not delete is litter,
        // not a failure of the bake.
      }
    }
  }
}
