// sfx_preview.dart — plays ONE loose sound file for the
// sound-effects library's preview buttons (wave 70).
//
// The editor's own preview player belongs to the timeline's
// clips; a library row needs something much smaller: play
// this file, stop it when it ends or when another starts.
// That sits behind this interface — the sheet talks to the
// interface, the app plays through a video_player controller
// (VideoSfxPreviewPlayer; the player package plays audio
// files as happily as video), and tests hand the sheet a fake
// that only records the asks, so no widget test ever makes a
// sound.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

// What every library preview player must be able to do.
abstract class SfxPreviewPlayer {
  // The path currently playing, or null when quiet. The
  // library rows listen to this to draw their play/stop
  // faces.
  ValueListenable<String?> get playingPath;

  // Plays [path] from the start, stopping whatever is
  // playing now. Toggling the playing file stops it (the
  // sheet calls [stop] for that — see below).
  Future<void> play(String path);

  // Stops the current sound, if any.
  Future<void> stop();

  // Releases the player for good (the sheet's dispose).
  void dispose();
}

// The production player: one video_player controller at a
// time, created per sound and released when it finishes or
// is replaced.
class VideoSfxPreviewPlayer implements SfxPreviewPlayer {
  // The controller playing the current sound (null = quiet).
  VideoPlayerController? _controller;

  // The playing path's notifier (this class's public face).
  final ValueNotifier<String?> _playing = ValueNotifier<String?>(null);

  // True once disposed: late completions must not resurrect
  // a player the sheet has already let go of.
  bool _disposed = false;

  @override
  ValueListenable<String?> get playingPath => _playing;

  // The current sound reached its end: go quiet and release
  // the controller.
  void _onControllerUpdate() {
    // The controller this listener is attached to.
    final controller = _controller;
    if (controller == null) return;
    // Finished (or failed): either way the preview is over.
    final value = controller.value;
    if (value.isInitialized &&
        !value.isPlaying &&
        value.position >= value.duration) {
      unawaited(stop());
    }
  }

  @override
  Future<void> play(String path) async {
    // One sound at a time: whatever is playing stops first.
    await stop();
    if (_disposed) return;
    // The controller for this file.
    final controller = VideoPlayerController.file(File(path));
    _controller = controller;
    controller.addListener(_onControllerUpdate);
    try {
      // Prepare and start; the path is announced only once
      // the sound is really playing, so the row's stop face
      // never claims a sound that failed to start.
      await controller.initialize();
      if (_disposed || _controller != controller) return;
      await controller.play();
      _playing.value = path;
    } catch (_) {
      // A file that cannot be played simply stays quiet —
      // the library row keeps its play face and the user can
      // still Add the sound (the export reads it with
      // ffmpeg, not with this player).
      if (_controller == controller) _controller = null;
      await controller.dispose();
    }
  }

  @override
  Future<void> stop() async {
    // The controller to release (null when already quiet).
    final controller = _controller;
    _controller = null;
    _playing.value = null;
    if (controller != null) {
      controller.removeListener(_onControllerUpdate);
      await controller.dispose();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    // Release whatever is playing; dispose() cannot await,
    // so the stop runs unawaited (its body is synchronous up
    // to the controller's own dispose).
    unawaited(stop());
    _playing.dispose();
  }
}
