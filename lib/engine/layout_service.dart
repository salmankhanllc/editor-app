// layout_service.dart — bakes a clip's source file into the
// Clipper Layout (wave 67): a NEW tall 1080x1920 file with
// the facecam on top and the gameplay below (the geometry is
// engine/layout_geometry.dart's, the command engine/
// layout_command.dart's).
//
// The baked file is a PROJECT SOURCE, not an export: it must
// live somewhere permanent — the app's private files folder,
// in a layouts subfolder — never in a temp or cache folder
// that could be cleared from under the project. The folder
// comes from the platform side through the "editor/storage"
// channel, the photo-video pattern; tests inject their own
// folder answer instead.
//
// After the bake, the file is probed for its true facts —
// the caller swaps the clip onto the probe's answers, not
// what was asked for, so the timeline always describes the
// file that actually exists. Every refusal is named in plain
// words and thrown as a LayoutException: an already-tall
// clip, an unknown frame size, no room, ffmpeg's own failure
// words, a file that cannot be read back. No silent
// fallbacks, ever.

import 'dart:io';

import 'package:flutter/services.dart';

import '../models/facecam_box.dart';
import 'ffmpeg_runner.dart';
import 'layout_command.dart';
import 'layout_geometry.dart';
import 'media_probe.dart';

// A Layout bake failure with the real reason in [message]
// (the refusal's plain words, or ffmpeg's own). toString()
// returns just the message, like PhotoToVideoException.
class LayoutException implements Exception {
  // The real reason, exactly as it was reported.
  final String message;

  const LayoutException(this.message);

  @override
  String toString() => message;
}

// What a finished Layout bake hands back: the file and the
// probed facts about it.
class LayoutResult {
  // The baked MP4's full path (in the app's files folder).
  final String filePath;

  // The baked frame's true size, from the probe.
  final int width;
  final int height;

  // The baked video's true length, from the probe.
  final Duration duration;

  // True when the baked file carries sound (the source's,
  // copied) — the clip swap needs the fact, like any source.
  final bool hasAudio;

  const LayoutResult({
    required this.filePath,
    required this.width,
    required this.height,
    required this.duration,
    required this.hasAudio,
  });
}

// What every Layout baker must be able to do.
abstract class ClipLayoutService {
  // Bakes the file at [sourcePath] (a [sourceWidth] x
  // [sourceHeight] frame, [sourceDuration] long) into the
  // tall layout steered by [box], and answers the result.
  // Throws a LayoutException with the real reason when the
  // bake cannot be made.
  Future<LayoutResult> bake({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration sourceDuration,
    required FacecamBox box,
  });
}

// Picks the platform's service, mirroring the other
// createDefault* factories: the real runner and probe for
// the platform, the platform's files folder.
ClipLayoutService createDefaultClipLayoutService() {
  return AppClipLayoutService(
    runner: createDefaultRunner(),
    probe: createDefaultProbe(),
  );
}

// The production service: bakes through the platform runner
// into the app's files folder and probes the result.
class AppClipLayoutService implements ClipLayoutService {
  // The platform channel that answers the app's folders. The
  // name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The executor the bake runs through.
  final FfmpegRunner runner;

  // The prober the finished file's facts are read with.
  final MediaProbe probe;

  // The command builder.
  final LayoutCommandBuilder builder;

  // The files-folder answer, injected by tests (null = ask
  // the platform).
  final Future<String?> Function()? _filesDirOverride;

  AppClipLayoutService({
    required this.runner,
    required this.probe,
    this.builder = const LayoutCommandBuilder(),
    Future<String?> Function()? filesDirPath,
  }) : _filesDirOverride = filesDirPath;

  // The app's private files folder, asked from the platform.
  // A platform that cannot answer answers null — the bake
  // then refuses plainly: a project source written into a
  // guessed folder (Dart's systemTemp is the app's code cache
  // on Android, which the system may clear) would silently
  // break the project later, which is worse than not baking.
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
  Future<LayoutResult> bake({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration sourceDuration,
    required FacecamBox box,
  }) async {
    // Refusal one: the frame's size is not known (a clip
    // whose probe never landed) — the geometry has nothing
    // honest to work from.
    if (sourceWidth <= 0 || sourceHeight <= 0) {
      throw const LayoutException(
        'This clip\u2019s frame size is not known, so the '
        'layout cannot be made.',
      );
    }
    // Refusal two: the clip is already the tall shape — a
    // layout would only re-stack a stacked frame.
    if (layoutIsAlreadyTall(sourceWidth, sourceHeight)) {
      throw const LayoutException(
        'This clip is already tall \u2014 no layout needed.',
      );
    }
    // The permanent home: the files folder's layouts
    // subfolder.
    final files = await _filesDir();
    if (files == null) {
      throw const LayoutException(
        'There is no room on this phone to keep the video.',
      );
    }
    final folder = Directory('$files/layouts');
    await folder.create(recursive: true);
    // The baked file's name: plainly a layout, with a
    // timestamp so two bakes of the same clip never
    // overwrite each other (the earlier bake may still be
    // an undo step's clip source).
    final outputPath = '${folder.path}/layout_'
        '${DateTime.now().millisecondsSinceEpoch}.mp4';
    // The geometry: every rectangle and height, worked out
    // purely from the frame size and the box.
    final geometry = computeLayoutGeometry(
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      box: box,
    );
    // Build and run the ONE bake command.
    final args = builder.build(
      sourcePath: sourcePath,
      geometry: geometry,
      outputPath: outputPath,
    );
    final result = await runner.run(
      args,
      outputPath: outputPath,
      totalDuration: sourceDuration,
    );
    // The bake failed: ffmpeg's real words.
    if (!result.success) {
      throw LayoutException(result.errorMessage);
    }
    // The finished file's true facts, for the clip swap.
    final MediaInfo info;
    try {
      info = await probe.probe(outputPath);
    } catch (e) {
      // The file baked but cannot be read back: say so with
      // the prober's own words rather than guessing its facts.
      throw LayoutException('The video was made but could not '
          'be read back: $e');
    }
    return LayoutResult(
      filePath: outputPath,
      width: info.width,
      height: info.height,
      duration: info.duration,
      hasAudio: info.hasAudio,
    );
  }
}
