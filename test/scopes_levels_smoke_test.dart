// scopes_levels_smoke_test.dart — wave 22 against the REAL
// ffmpeg: the scope service renders all three scopes from a real
// clip's frame (graded and plain), and the Levels chains move a
// real grey ramp the way the tool promises.
//
// The scope proofs: each scope is a real PNG of the dimensions
// the verified scope filters produce from the thumbnail service's
// 240px frame (histogram parade 768x212, waveform column
// 240x256, vectorscope color 256x256 — all measured on the real
// binary before being pinned here); the graded scope differs
// from the plain one; a second ask is served from the disk cache
// (a failing runner still answers); and measuring never touches
// the export — the command builder's argument list for the same
// project is byte-identical before and after the scopes run.
//
// The levels proofs run the model's own chains over a synthetic
// 0-255 grey ramp and read the ramp back as raw grey bytes: black
// point +100 lifts the near-black while the near-white barely
// moves, white point -100 pulls the near-white down, midtones
// +100 lifts the mid-grey. (The exact values measured on this
// binary while the mapping was verified: 10 -> 59 / 245 -> 247,
// 245 -> 196, 128 -> 180; the assertions keep a margin around
// them for codec-free PNG round-trips.)
//
// Requires ffmpeg + ffprobe on the machine (present on this VM
// at /usr/bin). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/scope_service.dart';
import 'package:editor/engine/thumbnail_service.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

// A runner that always fails: if a service using it still
// answers, the answer came from the disk cache, not a render
// (the filter preview test's standing double).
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

  // True when the real tools exist on this machine.
  bool toolsPresent() =>
      File(ffmpeg).existsSync() && File(ffprobe).existsSync();

  // Generates a 6-second 640x360 sample video in [dir] (the
  // thumbnail test's recipe).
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

  // Reads one PNG's (width, height) through ffprobe.
  Future<(int, int)> pngSize(String path) async {
    final probe = await Process.run(ffprobe, [
      '-v', 'error',
      '-select_streams', 'v',
      '-show_entries', 'stream=width,height',
      '-of', 'csv=p=0',
      path,
    ]);
    final parts = (probe.stdout as String).trim().split(',');
    return (int.parse(parts[0]), int.parse(parts[1]));
  }

  test('scopes render from a real frame, graded and plain, and '
      'never touch the export', () async {
    if (!toolsPresent()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_scopes_');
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
    final scopes = FfmpegScopeService(
      runner: runner,
      thumbnails: thumbnails,
      cacheDirOverride: dir,
    );

    // The export argument list for a graded project, BEFORE any
    // scope is measured — the byte-identical baseline.
    final project = Project(
      clips: [clip],
      filter: const FilterSettings(preset: VideoFilterPreset.vivid),
    );
    final builder = FfmpegCommandBuilder();
    final argsBefore = builder.build(
      project: project,
      outputPath: '${dir.path}/export.mp4',
    );

    // All three scopes render, each a real PNG of the exact size
    // its verified filter produces from the 240px base frame.
    final histogram = await scopes.scopeFor(clip, ScopeKind.histogram);
    expect(histogram, isNotNull);
    expect(await pngSize(histogram!.path), (768, 212));

    final waveform = await scopes.scopeFor(clip, ScopeKind.waveform);
    expect(waveform, isNotNull);
    expect(await pngSize(waveform!.path), (240, 256));

    final vectorscope =
        await scopes.scopeFor(clip, ScopeKind.vectorscope);
    expect(vectorscope, isNotNull);
    expect(await pngSize(vectorscope!.path), (256, 256));

    // The GRADED scope is a different file from the plain one and
    // its picture differs: the grade really ran before the scope.
    const vividChain = 'eq=contrast=1.15:saturation=1.45';
    final graded = await scopes.scopeFor(
      clip,
      ScopeKind.histogram,
      gradeChain: vividChain,
    );
    expect(graded, isNotNull);
    expect(graded!.path, isNot(histogram.path));
    expect(
      await graded.readAsBytes(),
      isNot(await histogram.readAsBytes()),
    );

    // A second ask for the same scope is a cache hit: a service
    // whose runner always fails still answers with the same file.
    final cachedScopes = FfmpegScopeService(
      runner: FailingRunner(),
      thumbnails: thumbnails,
      cacheDirOverride: dir,
    );
    final again = await cachedScopes.scopeFor(clip, ScopeKind.histogram);
    expect(again?.path, histogram.path);

    // With no cache and a failing runner, the answer is null —
    // never an error into the UI.
    final emptyDir =
        await Directory.systemTemp.createTemp('editor_scopes_empty_');
    addTearDown(() async {
      if (await emptyDir.exists()) await emptyDir.delete(recursive: true);
    });
    final deadScopes = FfmpegScopeService(
      runner: FailingRunner(),
      thumbnails: FfmpegThumbnailService(
        runner: FailingRunner(),
        cacheDirOverride: emptyDir,
      ),
      cacheDirOverride: emptyDir,
    );
    expect(await deadScopes.scopeFor(clip, ScopeKind.waveform), isNull);

    // The byte-identical pin: after all that measuring, the
    // export argument list for the same project is EXACTLY what
    // it was before — scopes touched no state the builder reads.
    final argsAfter = builder.build(
      project: project,
      outputPath: '${dir.path}/export.mp4',
    );
    expect(argsAfter, argsBefore);
  });

  test('levels chains move a real grey ramp the way the tool '
      'promises', () async {
    if (!toolsPresent()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_levels_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    // The ramp: one row of pixels running 0, 1, 2, ... 255
    // (geq paints the x coordinate as the tone), as a PNG.
    final rampPath = '${dir.path}/ramp.png';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi',
      '-i', "nullsrc=s=256x16,geq=r='X*255/255':g='X*255/255'"
          ":b='X*255/255',format=rgb24",
      '-frames:v', '1',
      rampPath,
    ]);
    expect(gen.exitCode, 0,
        reason: 'ramp generation failed: ${gen.stderr}');

    // Applies [chain] (null = no chain) to the ramp and reads the
    // result back as raw grey bytes, one per x position.
    Future<List<int>> rampThrough(String? chain) async {
      final outPath = '${dir.path}/ramp_out.png';
      final args = <String>[
        '-y', '-i', rampPath,
        if (chain != null) ...['-vf', chain],
        '-frames:v', '1', outPath,
      ];
      final run = await Process.run(ffmpeg, args);
      expect(run.exitCode, 0,
          reason: 'chain failed: $chain — ${run.stderr}');
      // No stdout encoding: the answer is raw bytes, and a text
      // decode would mangle every tone above 127.
      final raw = await Process.run(
        ffmpeg,
        [
          '-i', outPath,
          '-f', 'rawvideo', '-pix_fmt', 'gray', '-',
        ],
        stdoutEncoding: null,
      );
      expect(raw.exitCode, 0);
      return raw.stdout as List<int>;
    }

    // The plain ramp reads back as itself.
    final plain = await rampThrough(null);
    expect(plain[10], closeTo(10, 1));
    expect(plain[128], closeTo(128, 1));
    expect(plain[245], closeTo(245, 1));

    // Black point +100: the near-black LIFTS a long way (measured
    // 10 -> 59) while the near-white barely moves (245 -> 247).
    final lifted = await rampThrough(
      const FilterSettings(blackPoint: 100).ffmpegChain,
    );
    expect(lifted[10], greaterThan(45), reason: 'black lift');
    expect(lifted[245], closeTo(245, 8), reason: 'white stays');

    // White point -100: the near-white is pulled DOWN (measured
    // 245 -> 196) while the near-black stays near itself (10 -> 8).
    final pulled = await rampThrough(
      const FilterSettings(whitePoint: -100).ffmpegChain,
    );
    expect(pulled[245], lessThan(215), reason: 'white pulled down');
    expect(pulled[10], closeTo(10, 8), reason: 'black stays');

    // Midtones +100: the mid-grey LIFTS (measured 128 -> 180)
    // while both ends stay pinned (0 -> 0, 255 -> 255).
    final mids = await rampThrough(
      const FilterSettings(midtones: 100).ffmpegChain,
    );
    expect(mids[128], greaterThan(165), reason: 'mid-grey lifts');
    expect(mids[0], closeTo(0, 2), reason: 'black end pinned');
    expect(mids[255], closeTo(255, 2), reason: 'white end pinned');
  });
}
