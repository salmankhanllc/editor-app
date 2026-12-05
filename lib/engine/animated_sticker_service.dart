// animated_sticker_service.dart — renders the animated
// stickers on demand and keeps them, plus the copies
// projects actually use, inside the app's private files
// folder (wave 78).
//
// Rendering sits behind an interface, like every other
// engine service here: the app renders through dart:ui
// (the frames) and the platform ffmpeg runner (the APNG
// encode), and tests hand the sheet a fake
// (test/fakes.dart's FakeAnimatedStickerService) so no
// widget test ever draws a frame.
//
// The folder discipline is the sound library's (wave 70,
// the same reasons): renders and placed copies are
// PROJECT material — a placed sticker's file must outlive
// the session — so they live in <filesDir>/stickers/,
// never in a temp or cache folder the system could clear
// from under a project. The folder comes from the
// platform side through the "editor/storage" channel;
// tests inject their own folder answer instead. A platform
// that cannot name its files folder gets a plain refusal,
// never a guessed location.
//
// Two habits keep the folder honest (the sound library's
// two habits, restated for pictures):
//   * a spec renders ONCE, into stickers/<cacheKey>.apng;
//     the cache check is the file's existence, so a second
//     placement of the same words in the same style — or
//     the same sticker in a second project — never
//     re-renders it;
//   * a sticker placed on a project never points at the
//     library's own render: Add copies it into
//     stickers/placed/ first, so clearing the render cache
//     (or any future library change) can never touch a
//     project that already uses the sticker.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../models/placed_sticker.dart';
import 'ffmpeg_runner.dart';
import 'sticker_command.dart';
import 'sticker_painter.dart';

// An animated-sticker failure with the real reason in
// [message] (ffmpeg's own words for a failed encode, a
// plain refusal when there is nowhere to keep the file).
// toString() returns just the message, like SfxException.
class AnimatedStickerException implements Exception {
  // The real reason, exactly as it was reported.
  final String message;

  const AnimatedStickerException(this.message);

  @override
  String toString() => message;
}

// What every animated-sticker service must be able to do.
abstract class AnimatedStickerService {
  // Answers the rendered animated file for [spec],
  // drawing and encoding it first when it has never been
  // rendered (or its render is gone). Throws an
  // AnimatedStickerException with the real reason when
  // the render cannot be made.
  Future<String> ensureRendered(AnimatedStickerSpec spec);

  // Copies the animated file at [sourcePath] into the
  // placed folder and answers the COPY's path — the path
  // a project keeps (see the header: a placement owns its
  // copy). Throws an AnimatedStickerException with the
  // real reason when the copy cannot be made.
  Future<String> copyForProject(String sourcePath);
}

// Picks the platform's service, mirroring the other
// createDefault* factories: the screen's own runner does
// the encoding (one screen never runs two engines).
AnimatedStickerService createDefaultAnimatedStickerService({
  required FfmpegRunner runner,
}) {
  return AppAnimatedStickerService(runner: runner);
}

// The production service: draws the loop's frames with
// dart:ui and encodes them through the platform runner,
// into the app's files folder.
class AppAnimatedStickerService implements AnimatedStickerService {
  // The platform channel that answers the app's folders.
  // The name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The width every render is drawn at, in pixels. The
  // export scales the render to the placement's size (a
  // share of the frame), so one render serves every size:
  // 480 wide is crisp at the largest placement (60% of a
  // 1080 frame = 648 — a whisper of upscale) and small on
  // disk. It is a RENDER fact, not a placement fact, so it
  // lives here and nowhere else.
  static const int renderWidth = 480;

  // The executor the encode runs through.
  final FfmpegRunner runner;

  // The files-folder answer, injected by tests (null = ask
  // the platform).
  final Future<String?> Function()? _filesDirOverride;

  AppAnimatedStickerService({
    required this.runner,
    Future<String?> Function()? filesDirPath,
  }) : _filesDirOverride = filesDirPath;

  // The app's private files folder, asked from the
  // platform. A platform that cannot answer answers null —
  // the caller then refuses plainly (the sound library's
  // rule): a project sticker written into a guessed folder
  // (Dart's systemTemp is the app's code cache on Android,
  // which the system may clear) would silently break the
  // project later, which is worse than not placing it.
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

  // The stickers folder inside the files folder (created
  // when missing). Throws the plain refusal when the phone
  // cannot name its files folder.
  Future<Directory> _stickersFolder() async {
    // The permanent home: the files folder's stickers
    // subfolder.
    final files = await _filesDir();
    if (files == null) {
      throw const AnimatedStickerException(
        'There is no room on this phone to keep the sticker.',
      );
    }
    // The folder itself, made on first use.
    final folder = Directory('$files/stickers');
    await folder.create(recursive: true);
    return folder;
  }

  @override
  Future<String> ensureRendered(AnimatedStickerSpec spec) async {
    // Where this spec's render lives.
    final folder = await _stickersFolder();
    final output = File('${folder.path}/${spec.cacheKey}.apng');
    // The cache: a render that already stands is the
    // render — drawing it again would produce the same
    // frames and waste the user's time (the second-tap
    // rule).
    if (await output.exists()) return output.path;
    // The work folder for this render's frames: inside the
    // stickers folder (the same storage promise as the
    // render itself), stamped so two renders racing can
    // never share a frame.
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final work = Directory('${folder.path}/work-$stamp');
    await work.create(recursive: true);
    try {
      // Draw the loop's frames: one PNG per moment, named
      // the way the encode's pattern reads them.
      final frames = StickerPainter.loopFrames(spec);
      final size = StickerPainter.measure(spec, renderWidth.toDouble());
      for (var k = 0; k < frames; k++) {
        // This frame's moment in the loop (frame k of N
        // stands at k/N — the loop's last frame is the
        // fade's end, and the loop restarts at the first).
        final t = k / frames;
        // Record the moment.
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(
          recorder,
          Rect.fromLTWH(0, 0, size.width, size.height),
        );
        StickerPainter.paint(canvas, spec, size, t);
        final picture = recorder.endRecording();
        // Rasterise it and write its PNG bytes.
        final image = await picture.toImage(
          size.width.ceil(),
          size.height.ceil(),
        );
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        picture.dispose();
        image.dispose();
        if (bytes == null) {
          throw const AnimatedStickerException(
            'A sticker frame could not be drawn.',
          );
        }
        // The frame's file (the pattern's %03d shape).
        final name = 'frame_${k.toString().padLeft(3, '0')}.png';
        await File('${work.path}/$name')
            .writeAsBytes(bytes.buffer.asUint8List());
      }
      // Encode the frames into the one animated file.
      final result = await runner.run(
        const StickerCommandBuilder().buildEncode(
          framesPattern: '${work.path}/frame_%03d.png',
          outputPath: output.path,
        ),
        outputPath: output.path,
        totalDuration: StickerPainter.loopDuration(spec),
      );
      // The encode failed: ffmpeg's real words, and no
      // partial file left behind to be mistaken for a
      // cached render.
      if (!result.success) {
        try {
          if (await output.exists()) await output.delete();
        } catch (_) {
          // Best-effort tidy-up only; the failure below is
          // the one the user hears about.
        }
        throw AnimatedStickerException(result.errorMessage);
      }
      // The runner claims success but no file stands: say
      // so rather than handing back a path to nothing.
      if (!await output.exists()) {
        throw const AnimatedStickerException(
          'The sticker was made but could not be kept.',
        );
      }
      return output.path;
    } finally {
      // The frames were a means to an end: the work folder
      // goes away whichever way the render ended.
      try {
        if (await work.exists()) await work.delete(recursive: true);
      } catch (_) {
        // Best-effort tidy-up only.
      }
    }
  }

  @override
  Future<String> copyForProject(String sourcePath) async {
    // The placed folder inside the stickers folder.
    final folder = await _stickersFolder();
    final placed = Directory('${folder.path}/placed');
    await placed.create(recursive: true);
    // The copy's name: the source's own name behind a
    // millisecond stamp, so two placements of the same
    // sticker never overwrite each other (an earlier
    // placement may still be an undo step's sticker).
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
      // The copy itself: bytes only — the library's render
      // stays exactly as it was.
      await File(sourcePath).copy(copy.path);
    } catch (e) {
      // The copy could not be made: the real reason
      // travels.
      throw AnimatedStickerException(
        'Could not keep a copy of the sticker: $e',
      );
    }
    return copy.path;
  }
}
