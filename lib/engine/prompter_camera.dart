// prompter_camera.dart — the Teleprompter's camera
// (wave 72): the one seam between the record screen and
// the phone's camera, in the house shape (MomentFinder,
// ClipperSource): an interface the screen speaks to, the
// platform implementation below it, and a fake in the
// tests (test/fakes.dart), so the whole record flow is
// exercised without a phone.
//
// WHY A PLUGIN, AND WHY THIS SHAPE. The app had no camera
// of its own before this wave — videos arrived by import
// and by download. The camera arrives through the
// `camera` plugin (the platform's own CameraX/Camera2
// stack under it), and everything the plugin knows stays
// inside PluginPrompterCamera: the screen sees open /
// preview / flip / start / stop / close and named,
// plain-English failures (PrompterCameraException) —
// never a plugin type. Where the platform offers the app
// no camera at all (the Windows build), open() fails with
// that named reason and the screen says it plainly; the
// script library and editor still work there.
//
// THE RECORDING'S HOME. The plugin records into the
// system cache, which the phone may clean — and a project
// clip must outlive that. So stopRecording copies the
// finished file into the app's own files folder (a
// `prompter` corner of it, asked through the same
// "editor/storage" channel every service here uses)
// before answering its path. If the copy itself fails,
// the cache path is answered instead — a recording is
// never lost over a filing failure.
//
// RESOLUTION. The controller asks for the plugin's
// ultraHigh preset — up to 2160p where the phone offers
// it, the best below that where it does not. The app's
// fence stands: resolution is never capped by tier, plan
// or price; the phone's own best is the only ceiling.

import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// A NAMED Teleprompter camera failure: a plain-English
// [message] the record screen shows word for word.
// Recording that cannot happen must say why — never a
// generic "failed" (LESSONS.md rule 3).
class PrompterCameraException implements Exception {
  // The failure in plain English, fit to show the user.
  final String message;

  const PrompterCameraException(this.message);

  // The exception reads as its message (the house habit —
  // a snackbar printing the exception prints the reason).
  @override
  String toString() => message;
}

// What every Teleprompter camera must be able to do.
// One instance serves one visit to the record screen:
// open once, record (perhaps in several takes of
// start/stop), close on the way out.
abstract class PrompterCamera {
  // Prepares the camera: finds one, asks permission by
  // opening it, and stands ready to preview and record.
  // Throws a PrompterCameraException with the named
  // reason when the camera cannot be had (none fitted,
  // permission refused, the platform offers none).
  Future<void> open();

  // The live preview widget, valid after open() lands.
  // The screen lays it out at [aspectRatio] and covers
  // its record view with it.
  Widget buildPreview();

  // The preview's display aspect ratio (width / height)
  // after open(): the frame as the user holds the phone.
  double get aspectRatio;

  // Whether a second camera stands the other way (front
  // vs back) to flip to. False on a one-camera device —
  // the screen hides its flip button on this word alone.
  bool get canFlip;

  // Switches to the camera facing the other way. The
  // preview rebuilds behind the same seam; a recording
  // is never in flight when this is called (the screen
  // only offers it standing still).
  Future<void> flip();

  // Starts recording the video (with its sound — a
  // talking video without the voice is no recording).
  // Throws a PrompterCameraException when the camera
  // refuses.
  Future<void> startRecording();

  // Stops the recording and answers the finished file's
  // path — in the app's own files folder, per the header
  // (the plugin's cache path only when the copy failed).
  Future<String> stopRecording();

  // Lets the camera go. Safe to call more than once, and
  // safe after a failed open().
  Future<void> close();
}

// The factory the shell uses: the plugin camera on the
// platforms that have one. (The implementation itself
// names the no-camera case inside open(), so this stays
// a plain construction.)
PrompterCamera createDefaultPrompterCamera() => PluginPrompterCamera();

// The production camera: the `camera` plugin, held
// entirely inside this class.
class PluginPrompterCamera implements PrompterCamera {
  // Every camera the platform listed at open(), in the
  // plugin's order. Kept so flip() can find the one
  // facing the other way.
  List<CameraDescription> _cameras = const [];

  // The standing controller, once open() lands. Null
  // before open and after close.
  CameraController? _controller;

  // Which of [_cameras] the controller is driving.
  int _cameraIndex = 0;

  @override
  Future<void> open() async {
    // The platforms this app ships with a camera route:
    // the phone builds. The Windows build has no camera
    // plugin implementation at all — name that plainly
    // instead of letting a missing-plugin error speak.
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      throw const PrompterCameraException(
        'Recording is not available on this device — the '
        'Teleprompter records on a phone. Your scripts are '
        'still saved here to read and edit.',
      );
    }
    // The cameras the phone offers.
    final List<CameraDescription> found;
    try {
      found = await availableCameras();
    } on CameraException catch (e) {
      throw PrompterCameraException(_reasonFor(e));
    } catch (_) {
      throw const PrompterCameraException(
        'The camera could not be reached. Try again in a '
        'moment.',
      );
    }
    if (found.isEmpty) {
      throw const PrompterCameraException(
        'No camera was found on this device.',
      );
    }
    _cameras = found;
    // Start on the FRONT camera when the phone has one:
    // a prompter is read by the person facing the phone.
    // A phone with only a back camera starts there.
    final front = found.indexWhere(
      (camera) => camera.lensDirection == CameraLensDirection.front,
    );
    _cameraIndex = front >= 0 ? front : 0;
    // Stand the chosen camera up.
    await _standUp(_cameraIndex);
  }

  // Builds and initialises the controller for the camera
  // at [index], letting go of any standing controller
  // first. Shared by open() and flip().
  Future<void> _standUp(int index) async {
    // The old controller goes first: two live controllers
    // on one camera is the classic flip crash.
    await _controller?.dispose();
    _controller = null;
    // ultraHigh: up to 2160p where offered, the best
    // below it where not (see the header's fence note).
    // Sound on: the voice is the point of the recording.
    final controller = CameraController(
      _cameras[index],
      ResolutionPreset.ultraHigh,
      enableAudio: true,
    );
    try {
      await controller.initialize();
    } on CameraException catch (e) {
      // A camera that would not stand up is disposed, not
      // leaked, before the named reason travels.
      await controller.dispose();
      throw PrompterCameraException(_reasonFor(e));
    }
    _controller = controller;
    _cameraIndex = index;
  }

  // Turns a plugin camera error into the plain-English
  // reason the screen shows. Permission refusals get
  // their own words (the fix is the user's to make, in
  // the phone's settings); everything else quotes the
  // plugin's own description, named as a camera problem.
  String _reasonFor(CameraException e) {
    // The permission family: the plugin's denial code,
    // and the platform's wording of it.
    if (e.code == 'CameraAccessDenied' ||
        e.code == 'CameraAccessDeniedWithoutPrompt' ||
        e.code == 'CameraAccessRestricted') {
      return 'Camera permission was not given. Allow '
          'camera access for Cutroom in the phone\'s '
          'settings, then try again.';
    }
    // Another app holds the camera.
    if (e.code == 'cameraInUse') {
      return 'The camera is busy in another app. Close '
          'that app, then try again.';
    }
    // Anything else: the plugin's own words, when it
    // offered any, under a plain heading.
    final detail = (e.description ?? '').trim();
    return detail.isEmpty
        ? 'The camera could not be opened. Try again in a '
            'moment.'
        : 'The camera could not be opened: $detail';
  }

  @override
  Widget buildPreview() {
    // Valid only after open(); the screen's flow stands
    // the preview up only then. A missing controller
    // answers an empty box rather than crashing a frame.
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return CameraPreview(controller);
  }

  @override
  double get aspectRatio {
    // The controller's own display ratio once it stands
    // (it accounts for how the phone is held). Before
    // open() lands, a portrait phone shape stands in.
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return 9 / 16;
    }
    return controller.value.aspectRatio;
  }

  @override
  bool get canFlip => _cameras.length > 1;

  @override
  Future<void> flip() async {
    // Nothing to flip to: the screen hides the button on
    // canFlip, so arriving here is a no-op, not an error.
    if (!canFlip) return;
    // The camera facing the other way from the standing
    // one (the first listed that differs).
    final standing = _cameras[_cameraIndex].lensDirection;
    final next = _cameras.indexWhere(
      (camera) => camera.lensDirection != standing,
    );
    if (next < 0) return;
    await _standUp(next);
  }

  @override
  Future<void> startRecording() async {
    // No standing camera: a named refusal, never a null
    // crash (the screen's flow cannot reach this, but the
    // seam keeps its own house).
    final controller = _controller;
    if (controller == null) {
      throw const PrompterCameraException(
        'The camera is not open yet.',
      );
    }
    try {
      await controller.startVideoRecording();
    } on CameraException catch (e) {
      throw PrompterCameraException(_reasonFor(e));
    }
  }

  @override
  Future<String> stopRecording() async {
    // As in startRecording: a named refusal when the
    // camera is not standing.
    final controller = _controller;
    if (controller == null) {
      throw const PrompterCameraException(
        'The camera is not open yet.',
      );
    }
    // The finished recording, from the plugin.
    final XFile file;
    try {
      file = await controller.stopVideoRecording();
    } on CameraException catch (e) {
      throw PrompterCameraException(_reasonFor(e));
    }
    // File it in the app's own folder (see the header);
    // the cache path stands when the filing fails.
    return _fileAway(file.path);
  }

  // Copies the recording at [cachePath] into the app's
  // files folder, in its `prompter` corner, under a
  // stamp-named file, and answers the copy's path. Any
  // failure along the way answers [cachePath] itself —
  // the recording is never lost over a filing failure.
  Future<String> _fileAway(String cachePath) async {
    try {
      // The app's files folder, through the storage
      // channel every service here uses (the captions
      // recogniser's route).
      final base = await const MethodChannel('editor/storage')
          .invokeMethod<String>('filesDirPath');
      if (base == null) return cachePath;
      // The prompter corner of it, made if absent.
      final dir = Directory('$base/prompter');
      if (!await dir.exists()) await dir.create(recursive: true);
      // The copy's name: the save moment, with the
      // recording's own extension (mp4 on Android).
      final extension = cachePath.contains('.')
          ? cachePath.substring(cachePath.lastIndexOf('.'))
          : '.mp4';
      final target =
          '${dir.path}/recording-${DateTime.now().millisecondsSinceEpoch}'
          '$extension';
      await File(cachePath).copy(target);
      return target;
    } catch (_) {
      // Filing failed: the cache path stands.
      return cachePath;
    }
  }

  @override
  Future<void> close() async {
    // Dispose what stands; a second close finds nothing
    // and does nothing.
    await _controller?.dispose();
    _controller = null;
  }
}
