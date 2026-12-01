// sfx_service.dart — renders the built-in sound effects on
// demand and keeps them, plus the copies projects actually
// use, inside the app's private files folder (wave 70).
//
// Rendering sits behind an interface, like every other engine
// service here: the app renders through the platform ffmpeg
// runner (AppSfxService), and tests hand the library a fake
// (test/fakes.dart's FakeSfxService) so no widget test ever
// synthesises a sound.
//
// The folder discipline (the Layout bake's, for the same
// reason): renders and placed copies are PROJECT material —
// a placed sound's file must outlive the session — so they
// live in <filesDir>/sfx/, never in a temp or cache folder
// the system could clear from under a project. The folder
// comes from the platform side through the "editor/storage"
// channel; tests inject their own folder answer instead. A
// platform that cannot name its files folder gets a plain
// refusal, never a guessed location.
//
// Two habits keep the folder honest:
//   * a built-in effect renders ONCE, into sfx/<id>.wav; the
//     cache check is the file's existence, so a second tap —
//     or a second project — never re-renders it;
//   * a sound placed on a project never points at the
//     library's own file: Add copies it into sfx/placed/
//     first, so removing a My Sounds entry (or any future
//     library change) can never touch a project that already
//     uses the sound.

import 'dart:io';

import 'package:flutter/services.dart';

import 'ffmpeg_runner.dart';
import 'sfx_catalogue.dart';

// A sound-effects failure with the real reason in [message]
// (ffmpeg's own words for a failed render, a plain refusal
// when there is nowhere to keep the file). toString()
// returns just the message, like LayoutException.
class SfxException implements Exception {
  // The real reason, exactly as it was reported.
  final String message;

  const SfxException(this.message);

  @override
  String toString() => message;
}

// What every sound-effects service must be able to do.
abstract class SfxService {
  // Answers the rendered file for [effect], synthesising it
  // first when it has never been rendered (or its render is
  // gone). Throws an SfxException with the real reason when
  // the render cannot be made.
  Future<String> ensureRendered(SfxEffect effect);

  // Copies the sound file at [sourcePath] into the placed
  // folder and answers the COPY's path — the path a project
  // keeps (see the header: a placement owns its copy). Throws
  // an SfxException with the real reason when the copy cannot
  // be made.
  Future<String> copyForProject(String sourcePath);
}

// Picks the platform's service, mirroring the other
// createDefault* factories: the screen's own runner does the
// rendering (one screen never runs two engines).
SfxService createDefaultSfxService({required FfmpegRunner runner}) {
  return AppSfxService(runner: runner);
}

// The production service: renders through the platform
// runner into the app's files folder.
class AppSfxService implements SfxService {
  // The platform channel that answers the app's folders. The
  // name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The executor renders run through.
  final FfmpegRunner runner;

  // The files-folder answer, injected by tests (null = ask
  // the platform).
  final Future<String?> Function()? _filesDirOverride;

  AppSfxService({
    required this.runner,
    Future<String?> Function()? filesDirPath,
  }) : _filesDirOverride = filesDirPath;

  // The app's private files folder, asked from the platform.
  // A platform that cannot answer answers null — the caller
  // then refuses plainly (the Layout bake's rule): a project
  // sound written into a guessed folder (Dart's systemTemp is
  // the app's code cache on Android, which the system may
  // clear) would silently break the project later, which is
  // worse than not placing the sound.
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

  // The sfx folder inside the files folder (created when
  // missing). Throws the plain refusal when the phone cannot
  // name its files folder.
  Future<Directory> _sfxFolder() async {
    // The permanent home: the files folder's sfx subfolder.
    final files = await _filesDir();
    if (files == null) {
      throw const SfxException(
        'There is no room on this phone to keep the sound.',
      );
    }
    // The folder itself, made on first use.
    final folder = Directory('$files/sfx');
    await folder.create(recursive: true);
    return folder;
  }

  @override
  Future<String> ensureRendered(SfxEffect effect) async {
    // Where this effect's render lives.
    final folder = await _sfxFolder();
    final output = File('${folder.path}/${effect.id}.wav');
    // The cache: a render that already stands is the render —
    // synthesising it again would produce the same samples
    // and waste the user's time (the second-tap rule).
    if (await output.exists()) return output.path;
    // Build and run the ONE render command.
    final result = await runner.run(
      buildSfxArgs(effect, output.path),
      outputPath: output.path,
      totalDuration: effect.duration,
    );
    // The render failed: ffmpeg's real words, and no partial
    // file left behind to be mistaken for a cached render.
    if (!result.success) {
      try {
        if (await output.exists()) await output.delete();
      } catch (_) {
        // Best-effort tidy-up only; the failure below is the
        // one the user hears about.
      }
      throw SfxException(result.errorMessage);
    }
    // The runner claims success but no file stands: say so
    // rather than handing back a path to nothing.
    if (!await output.exists()) {
      throw const SfxException(
        'The sound was made but could not be kept.',
      );
    }
    return output.path;
  }

  @override
  Future<String> copyForProject(String sourcePath) async {
    // The placed folder inside the sfx folder.
    final folder = await _sfxFolder();
    final placed = Directory('${folder.path}/placed');
    await placed.create(recursive: true);
    // The copy's name: the source's own name (pinned to
    // characters safe in every path — the My Stickers
    // importer's rule) behind a millisecond stamp, so two
    // placements of the same-named sound never overwrite each
    // other (an earlier placement may still be an undo step's
    // sound).
    final sourceName = sourcePath.split('/').last;
    final safe = sourceName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    // The first free name in the stamp's family.
    var copy = File('${placed.path}/placed_${stamp}_$safe');
    var attempt = 2;
    while (await copy.exists()) {
      copy = File('${placed.path}/placed_${stamp}_${attempt}_$safe');
      attempt++;
    }
    try {
      // The copy itself: bytes only — the library's file
      // stays exactly as it was.
      await File(sourcePath).copy(copy.path);
    } catch (e) {
      // The copy could not be made: the real reason travels.
      throw SfxException('Could not keep a copy of the sound: $e');
    }
    return copy.path;
  }
}
