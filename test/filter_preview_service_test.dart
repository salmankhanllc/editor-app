// filter_preview_service_test.dart — the Filters panel's visual
// library renderer against the REAL system ffmpeg.
//
// It generates a real sample video (the thumbnail test's recipe),
// takes the clip's first filmstrip frame through
// FfmpegThumbnailService, then renders presets onto it through
// FfmpegFilterPreviewService — the exact code the app runs — and
// proves: a graded preview is a real JPEG that differs from the
// plain frame, the None preset returns the frame itself, a second
// ask is served from the disk cache without re-rendering, and a
// clip with no frames yields null instead of an error.
//
// Requires ffmpeg + ffprobe on the machine (present on this VM at
// /usr/bin). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/filter_preview_service.dart';
import 'package:editor/engine/thumbnail_service.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

// A runner that always fails: if a service using it still answers,
// the answer came from the disk cache, not from a render.
class FailingRunner implements FfmpegRunner {
  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    throw StateError('this runner never renders');
  }
}

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // Generates a 6-second 640x360 sample video in [dir].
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

  test('renders a graded preview, caches it, and handles the edges',
      () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('ffmpeg/ffprobe not found — filter preview test skipped');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_fprev_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final sample = await makeSample(dir);
    final clip = sampleClip(sample);
    // The production-shaped services over the process runner.
    final runner = ProcessFfmpegRunner(ffmpegPath: ffmpeg);
    final thumbnails = FfmpegThumbnailService(
      runner: runner,
      cacheDirOverride: dir,
    );
    final previews = FfmpegFilterPreviewService(
      runner: runner,
      thumbnails: thumbnails,
      cacheDirOverride: dir,
    );

    // The graded preview: a real JPEG file that is NOT the plain
    // frame (the vivid grade visibly changes the pixels).
    final graded =
        await previews.previewFor(clip, VideoFilterPreset.vivid);
    expect(graded, isNotNull);
    final gradedBytes = await graded!.readAsBytes();
    expect(gradedBytes.length, greaterThan(1000));
    // JPEG magic bytes.
    expect(gradedBytes.sublist(0, 2), [0xFF, 0xD8]);
    final frames = await thumbnails.thumbnailsFor(clip);
    expect(frames, isNotEmpty);
    final frameBytes = await frames.first.readAsBytes();
    expect(gradedBytes, isNot(frameBytes));

    // A second ask is served from the disk cache: a twin service
    // whose runner ALWAYS fails still answers with the same file,
    // which is only possible if nothing re-rendered.
    final cachedOnly = FfmpegFilterPreviewService(
      runner: FailingRunner(),
      thumbnails: thumbnails,
      cacheDirOverride: dir,
    );
    final again =
        await cachedOnly.previewFor(clip, VideoFilterPreset.vivid);
    expect(again, isNotNull);
    expect(again!.path, graded.path);

    // The None preset returns the plain frame itself.
    final none =
        await previews.previewFor(clip, VideoFilterPreset.none);
    expect(none!.path, frames.first.path);

    // A clip whose file is gone has no frames, hence no preview —
    // null, never a throw.
    final gone = sampleClip('${dir.path}/deleted.mp4');
    expect(await previews.previewFor(gone, VideoFilterPreset.vivid),
        isNull);
  });

  test('renders a LUT preview through previewForChain, then caches it',
      () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('ffmpeg/ffprobe not found — LUT preview test skipped');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_lutprev_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final sample = await makeSample(dir);
    final clip = sampleClip(sample);
    final runner = ProcessFfmpegRunner(ffmpegPath: ffmpeg);
    final thumbnails = FfmpegThumbnailService(
      runner: runner,
      cacheDirOverride: dir,
    );
    final previews = FfmpegFilterPreviewService(
      runner: runner,
      thumbnails: thumbnails,
      cacheDirOverride: dir,
    );

    // A LUT file at a deliberately hostile path — spaces and
    // brackets in the folder name, an apostrophe and a space in
    // the file name. The MODEL's own escaping must carry it
    // through the real ffmpeg: if the chain were mis-escaped,
    // ffmpeg would fail and this preview would come back null.
    final lutDir = Directory('${dir.path}/my [lut] dir')..createSync();
    final cube = File("${lutDir.path}/sal's warm.cube")
      ..writeAsStringSync(_sampleCube());
    final look = FilterSettings(
      lutPath: cube.path,
      lutName: "sal's warm.cube",
    );

    // The render: a real JPEG whose bytes differ from the plain
    // frame's — the LUT's strong warm shift actually landed.
    final preview =
        await previews.previewForChain(clip, look.lutChain!, 'warm');
    expect(preview, isNotNull, reason: 'the LUT preview rendered');
    final bytes = await preview!.readAsBytes();
    expect(bytes.sublist(0, 2), [0xFF, 0xD8]);
    final frames = await thumbnails.thumbnailsFor(clip);
    expect(frames, isNotEmpty);
    final frameBytes = await frames.first.readAsBytes();
    expect(bytes, isNot(frameBytes));

    // The cache: a twin whose runner always fails is served the
    // same file from disk, so the ask touched no ffmpeg at all.
    final cachedOnly = FfmpegFilterPreviewService(
      runner: FailingRunner(),
      thumbnails: thumbnails,
      cacheDirOverride: dir,
    );
    final cached =
        await cachedOnly.previewForChain(clip, look.lutChain!, 'warm');
    expect(cached, isNotNull);
    expect(cached!.path, preview.path);
  });
}

// A tiny valid .cube LUT (size 4) with a strong warm shift — red
// passes through, green is cut to 60%, blue to 35% — so a graded
// frame is unmistakably different from the plain one. Entries are
// written red-fastest, as the .cube format orders them.
String _sampleCube() {
  // The header lines.
  final out = StringBuffer()
    ..writeln('TITLE "editor test warm"')
    ..writeln('LUT_3D_SIZE 4');
  // The 64 entries: blue slowest, then green, red fastest.
  for (var b = 0; b < 4; b++) {
    for (var g = 0; g < 4; g++) {
      for (var r = 0; r < 4; r++) {
        out.writeln(
          '${(r / 3).toStringAsFixed(4)} '
          '${(g / 3 * 0.6).toStringAsFixed(4)} '
          '${(b / 3 * 0.35).toStringAsFixed(4)}',
        );
      }
    }
  }
  return out.toString();
}
