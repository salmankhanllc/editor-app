// photo_video_service.dart — renders a photo into the silent
// MP4 the Photo to Video door starts a new project with (the
// command itself is engine/photo_video_builder.dart's).
//
// The rendered file is a PROJECT SOURCE, not an export: it must
// live somewhere permanent — the app's private files folder,
// in a photo_videos subfolder — never in a temp or cache folder
// that could be cleared from under the project. The folder
// comes from the platform side through the "editor/storage"
// channel, the LutStore/project-package pattern; tests inject
// their own folder answer instead.
//
// After the render, the file is probed for its true facts
// (duration, frame size) — the Clip the shell creates is built
// from the probe's answers, not from what was asked for, so the
// timeline always describes the file that actually exists.

import 'dart:io';

import 'package:flutter/services.dart';

import '../models/project.dart';
import 'ffmpeg_runner.dart';
import 'media_probe.dart';
import 'photo_video_builder.dart';

// A photo-to-video failure with the real reason in [message]
// (ffmpeg's own words, or the folder's refusal). toString()
// returns just the message, like MediaSaveException.
class PhotoToVideoException implements Exception {
  // The real reason, exactly as it was reported.
  final String message;

  const PhotoToVideoException(this.message);

  @override
  String toString() => message;
}

// What a finished photo-to-video render hands back: the file,
// the canvas it was bucketed to, and the probed facts about it.
class PhotoVideoResult {
  // The rendered MP4's full path (in the app's files folder).
  final String filePath;

  // The canvas the photo was bucketed to — the new project's
  // canvas, so the clip fills its frame exactly.
  final CanvasPreset canvas;

  // The rendered frame's true size, from the probe.
  final int width;
  final int height;

  // The rendered video's true length, from the probe.
  final Duration duration;

  const PhotoVideoResult({
    required this.filePath,
    required this.canvas,
    required this.width,
    required this.height,
    required this.duration,
  });
}

// What every photo-to-video renderer must be able to do.
abstract class PhotoToVideoService {
  // Renders the photo at [photoPath] (whose displayed size is
  // [photoWidth]×[photoHeight], 0 when unknown) into a silent
  // MP4 of [length] with [movement], and answers the result.
  // Throws a PhotoToVideoException with the real reason when
  // the render cannot be made.
  Future<PhotoVideoResult> render({
    required String photoPath,
    required int photoWidth,
    required int photoHeight,
    required Duration length,
    required PhotoVideoMovement movement,
  });
}

// Picks the platform's service, mirroring the other
// createDefault* factories: the real runner and probe for the
// platform, the platform's files folder.
PhotoToVideoService createDefaultPhotoToVideoService() {
  return AppPhotoToVideoService(
    runner: createDefaultRunner(),
    probe: createDefaultProbe(),
  );
}

// The display name a photo-to-video takes from its photo: the
// photo's file name without its extension, made filename- and
// title-safe (anything that is not a letter, digit, space,
// dash or underscore becomes an underscore). An empty answer
// (a photo named only symbols) falls back to 'Photo'. The
// rendered file and the new project are both named from this,
// so the user recognises their photo in both places.
String photoVideoBaseName(String photoPath) {
  // The file name alone (the path's last segment).
  final fileName = photoPath.split('/').last;
  // Without its extension (the last dot's tail), when it has one.
  final dot = fileName.lastIndexOf('.');
  final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
  // Made safe, character by character.
  final safe = stem.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '_').trim();
  // Nothing readable left: the plain fallback.
  return safe.isEmpty ? 'Photo' : safe;
}

// The production service: renders through the platform runner
// into the app's files folder and probes the result.
class AppPhotoToVideoService implements PhotoToVideoService {
  // The platform channel that answers the app's folders. The
  // name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The executor the render runs through.
  final FfmpegRunner runner;

  // The prober the finished file's facts are read with.
  final MediaProbe probe;

  // The command builder.
  final PhotoVideoCommandBuilder builder;

  // The files-folder answer, injected by tests (null = ask the
  // platform).
  final Future<String?> Function()? _filesDirOverride;

  AppPhotoToVideoService({
    required this.runner,
    required this.probe,
    this.builder = const PhotoVideoCommandBuilder(),
    Future<String?> Function()? filesDirPath,
  }) : _filesDirOverride = filesDirPath;

  // The app's private files folder, asked from the platform. A
  // platform that cannot answer answers null — the render then
  // refuses plainly: a project source written into a guessed
  // folder (Dart's systemTemp is the app's code cache on
  // Android, which the system may clear) would silently break
  // the project later, which is worse than not rendering.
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

  @override
  Future<PhotoVideoResult> render({
    required String photoPath,
    required int photoWidth,
    required int photoHeight,
    required Duration length,
    required PhotoVideoMovement movement,
  }) async {
    // The bucketed canvas and its exact frame size.
    final canvas = photoVideoCanvasFor(photoWidth, photoHeight);
    final size = photoVideoCanvasSize(canvas);
    // The permanent home: the files folder's photo_videos
    // subfolder.
    final files = await _filesDir();
    if (files == null) {
      throw const PhotoToVideoException(
        'There is no room on this phone to keep the video.',
      );
    }
    final folder = Directory('$files/photo_videos');
    await folder.create(recursive: true);
    // The rendered file's name: from the photo (so the user
    // recognises it), with a timestamp so two videos from the
    // same photo never overwrite each other.
    final outputPath = '${folder.path}/${photoVideoBaseName(photoPath)}'
        '_${DateTime.now().millisecondsSinceEpoch}.mp4';
    // Build and run the ONE render command.
    final args = builder.build(
      photoPath: photoPath,
      length: length,
      movement: movement,
      canvasSize: size,
      outputPath: outputPath,
    );
    final result = await runner.run(
      args,
      outputPath: outputPath,
      totalDuration: length,
    );
    // The render failed: ffmpeg's real words.
    if (!result.success) {
      throw PhotoToVideoException(result.errorMessage);
    }
    // The finished file's true facts, for the Clip.
    final MediaInfo info;
    try {
      info = await probe.probe(outputPath);
    } catch (e) {
      // The file rendered but cannot be read back: say so with
      // the prober's own words rather than guessing its facts.
      throw PhotoToVideoException('The video was made but could not '
          'be read back: $e');
    }
    return PhotoVideoResult(
      filePath: outputPath,
      canvas: canvas,
      width: info.width,
      height: info.height,
      duration: info.duration,
    );
  }
}
