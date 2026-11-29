// thumbnail_service_test.dart — the timeline filmstrip extractor
// (Wave R1) against the REAL system ffmpeg.
//
// It generates a real sample video (the engine smoke test's
// testsrc2 recipe), extracts a clip's frames through
// FfmpegThumbnailService + ProcessFfmpegRunner — the exact code the
// app runs — and proves the frames are real JPEGs of the promised
// size, that a second ask is served from the disk cache without
// re-extracting, and that a missing source file yields an empty
// list instead of an error.
//
// Requires ffmpeg + ffprobe on the machine (present on this VM at
// /usr/bin). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/thumbnail_service.dart';
import 'package:editor/models/clip.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // Generates a 6-second 640x360 sample video in [dir] and returns
  // its path (the engine smoke test's recipe, one clip long).
  Future<String> makeSample(Directory dir) async {
    final samplePath = '${dir.path}/sample.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i', 'testsrc2=duration=6:size=640x360:rate=30',
      '-f', 'lavfi', '-i', 'sine=frequency=440:duration=6',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      samplePath,
    ]);
    expect(gen.exitCode, 0,
        reason: 'sample generation failed: ${gen.stderr}');
    return samplePath;
  }

  // Builds a clip over [path] using the 1s–5s window.
  Clip sampleClip(String path) {
    return Clip(
      id: 'one',
      sourcePath: path,
      fileName: 'sample.mp4',
      sourceDuration: const Duration(seconds: 6),
      trimStart: const Duration(seconds: 1),
      trimEnd: const Duration(seconds: 5),
      sourceWidth: 640,
      sourceHeight: 360,
    );
  }

  test('extracts four real JPEG frames spread across the trim window',
      () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_thumbs_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final samplePath = await makeSample(dir);
    final cacheDir = Directory('${dir.path}/cache');

    final service = FfmpegThumbnailService(
      runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
      cacheDirOverride: cacheDir,
    );
    final frames = await service.thumbnailsFor(sampleClip(samplePath));

    // All four slots produced a file…
    expect(frames, hasLength(4));
    for (final frame in frames) {
      // …each one a real, non-empty JPEG (the FF D8 magic bytes)…
      expect(await frame.exists(), isTrue);
      final bytes = await frame.readAsBytes();
      expect(bytes.length, greaterThan(0));
      expect(bytes[0], 0xFF);
      expect(bytes[1], 0xD8);
      // …living in the cache folder the service was given.
      expect(frame.path, startsWith(cacheDir.path));
    }

    // The first frame's size is the promised strip size: the
    // 640x360 source scaled to width 240 keeps its shape — height
    // 135 on paper, but scale's -2 asks for a multiple of two, so
    // ffmpeg rounds it to 240x136.
    final probeRun = await Process.run(ffprobe, [
      '-v', 'error',
      '-select_streams', 'v:0',
      '-show_entries', 'stream=width,height',
      '-of', 'csv=p=0',
      frames.first.path,
    ]);
    expect(probeRun.exitCode, 0,
        reason: 'ffprobe of a frame failed: ${probeRun.stderr}');
    expect((probeRun.stdout as String).trim(), '240,136');
  });

  test('a second ask for the same clip is served from the cache',
      () async {
    if (!File(ffmpeg).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_thumbs_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final samplePath = await makeSample(dir);
    final service = FfmpegThumbnailService(
      runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
      cacheDirOverride: Directory('${dir.path}/cache'),
    );
    final clip = sampleClip(samplePath);

    // First ask: the frames are extracted.
    final first = await service.thumbnailsFor(clip);
    expect(first, hasLength(4));
    // Remember each file's path and last-modified time.
    final firstPaths = first.map((f) => f.path).toList();
    final firstTimes =
        first.map((f) => f.statSync().modified).toList();

    // A breath, so a re-extraction would visibly move the mtimes.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // Second ask: same files, untouched — the cache answered, no
    // ffmpeg run rewrote them.
    final second = await service.thumbnailsFor(clip);
    expect(second.map((f) => f.path).toList(), firstPaths);
    expect(second.map((f) => f.statSync().modified).toList(), firstTimes);
  });

  test('a missing source file yields an empty list, never an error',
      () async {
    if (!File(ffmpeg).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_thumbs_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final service = FfmpegThumbnailService(
      runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
      cacheDirOverride: Directory('${dir.path}/cache'),
    );

    // The clip points at a file that does not exist: the answer is
    // an empty list (the card keeps its icon look), not a throw.
    final frames =
        await service.thumbnailsFor(sampleClip('${dir.path}/nope.mp4'));
    expect(frames, isEmpty);
  });
}
