// reverse_smoke_test.dart — WAVE 53 engine proof with the real
// ffmpeg: Play backwards, measured on the exported file.
//
// The source clip is built so its two halves cannot be
// confused: the first 2 seconds are RED with an 880 Hz beep,
// the second 2 seconds are BLUE with silence. Exported
// BACKWARDS through the real builder, the export must show
// blue first and red second, and the beep must land in the
// second half (measured with volumedetect per window — the
// wave-25 harness's measure). A forwards export of the same
// project is the control: red first, beep first. A backwards
// export at 2x pins the chain order (reverse first, speed
// after): exactly half as long, halves still swapped.
//
// Hand-measured on this ffmpeg before the test was written
// (the same chains run by hand): reversed 1x — t=1 pixel
// (1,0,255) blue, t=3 (254,0,0) red; audio halves −83 dB
// (silent) then −24 dB (beep); reversed 2x — 2.000 s, blue at
// 0.5, red at 1.5. The bars below keep wide slack for the
// AAC / H.264 round-trip.
//
// Requires ffmpeg + ffprobe at /usr/bin (present on this VM).
// Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // Builds the two-tone source clip in [dir] and returns its
  // path: 2 s red + beep, then 2 s blue + silence, 320x180.
  Future<String> makeSource(Directory dir) async {
    final path = '${dir.path}/source.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=red:size=320x180:duration=2:rate=30',
      '-f', 'lavfi', '-i',
      'color=c=blue:size=320x180:duration=2:rate=30',
      '-f', 'lavfi', '-i', 'sine=frequency=880:duration=2',
      '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
      '-filter_complex',
      '[0:v][1:v]concat=n=2:v=1:a=0[v];'
          '[2:a][3:a]concat=n=2:v=0:a=1[a]',
      '-map', '[v]',
      '-map', '[a]',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac',
      '-t', '4',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'source generation failed: ${gen.stderr}');
    return path;
  }

  // The project: the source's whole 4 seconds on the 720p
  // landscape canvas, forwards or backwards, at [speed].
  Project projectOf(String sourcePath,
      {required bool reversed, double speed = 1.0}) {
    return Project(
      canvas: CanvasPreset.landscape169,
      quality: ExportQuality.p720,
      clips: [
        Clip(
          id: 'a',
          sourcePath: sourcePath,
          fileName: 'source.mp4',
          sourceDuration: const Duration(seconds: 4),
          trimStart: Duration.zero,
          trimEnd: const Duration(seconds: 4),
          sourceWidth: 320,
          sourceHeight: 180,
          speed: speed,
          reversed: reversed,
        ),
      ],
    );
  }

  // Exports [project] through the real builder + binary.
  Future<void> exportOk(Project project, String outputPath) async {
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: outputPath,
    );
    final run = await Process.run(ffmpeg, args);
    expect(run.exitCode, 0, reason: 'export failed: ${run.stderr}');
    expect(File(outputPath).existsSync(), isTrue);
  }

  // The centre pixel of the frame at [t] seconds (the logo
  // smoke test's probe: crop a patch, shrink to one pixel,
  // read raw RGB).
  Future<(int, int, int)> centrePixelAt(
    Directory dir,
    String path,
    double t,
  ) async {
    final probePath = '${dir.path}/px_$t.bin';
    final probe = await Process.run(ffmpeg, [
      '-y',
      '-ss', '$t',
      '-i', path,
      '-vf', 'crop=16:16:632:352,scale=1:1',
      '-frames:v', '1',
      '-f', 'rawvideo',
      '-pix_fmt', 'rgb24',
      probePath,
    ]);
    expect(probe.exitCode, 0,
        reason: 'pixel probe failed: ${probe.stderr}');
    final bytes = await File(probePath).readAsBytes();
    return (bytes[0], bytes[1], bytes[2]);
  }

  // The mean volume (dB) of the window of [path] starting at
  // [start] for [length] seconds (the wave-25 measure).
  Future<double> windowMeanDb(String path, double start, double length) async {
    final run = await Process.run(ffmpeg, [
      '-ss', '$start',
      '-t', '$length',
      '-i', path,
      '-af', 'volumedetect',
      '-f', 'null', '-',
    ]);
    final stderr = run.stderr as String;
    final match =
        RegExp(r'mean_volume:\s*(-inf|[-\d.]+)').firstMatch(stderr);
    expect(match, isNotNull,
        reason: 'no mean_volume for $path at $start: $stderr');
    final text = match!.group(1)!;
    return text == '-inf' ? double.negativeInfinity : double.parse(text);
  }

  // The file's duration in seconds, via ffprobe.
  Future<double> durationOf(String path) async {
    final probe = await Process.run(ffprobe, [
      '-v', 'error',
      '-show_entries', 'format=duration',
      '-of', 'csv=p=0',
      path,
    ]);
    expect(probe.exitCode, 0, reason: 'ffprobe failed: ${probe.stderr}');
    return double.parse((probe.stdout as String).trim());
  }

  test('a backwards export swaps the halves — picture and sound',
      () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_rev_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final source = await makeSource(dir);

    // The control: forwards, red first with the beep.
    final fwdPath = '${dir.path}/fwd.mp4';
    await exportOk(projectOf(source, reversed: false), fwdPath);
    final fwdEarly = await centrePixelAt(dir, fwdPath, 1);
    expect(fwdEarly.$1, greaterThan(180), reason: 'fwd t=1: $fwdEarly');
    expect(fwdEarly.$3, lessThan(110), reason: 'fwd t=1: $fwdEarly');
    final fwdLate = await centrePixelAt(dir, fwdPath, 3);
    expect(fwdLate.$3, greaterThan(180), reason: 'fwd t=3: $fwdLate');
    expect(fwdLate.$1, lessThan(110), reason: 'fwd t=3: $fwdLate');

    // Backwards: blue first, red second.
    final revPath = '${dir.path}/rev.mp4';
    await exportOk(projectOf(source, reversed: true), revPath);
    final revEarly = await centrePixelAt(dir, revPath, 1);
    expect(revEarly.$3, greaterThan(180),
        reason: 'rev t=1 should be blue: $revEarly');
    expect(revEarly.$1, lessThan(110),
        reason: 'rev t=1 should be blue: $revEarly');
    final revLate = await centrePixelAt(dir, revPath, 3);
    expect(revLate.$1, greaterThan(180),
        reason: 'rev t=3 should be red: $revLate');
    expect(revLate.$3, lessThan(110),
        reason: 'rev t=3 should be red: $revLate');

    // Sound: the beep moved to the second half. The windows
    // sit inside each half, clear of the join and the AAC
    // edges: hand-measured −83 dB (silent) and −24 dB (beep).
    final quiet = await windowMeanDb(revPath, 0.2, 1.6);
    final beep = await windowMeanDb(revPath, 2.2, 1.6);
    expect(quiet, lessThan(-60), reason: 'first half: $quiet dB');
    expect(beep, greaterThan(-30), reason: 'second half: $beep dB');
    // And the control's beep stayed in its first half.
    final fwdBeep = await windowMeanDb(fwdPath, 0.2, 1.6);
    expect(fwdBeep, greaterThan(-30), reason: 'fwd first: $fwdBeep dB');
  });

  test('backwards at 2x: half as long, halves still swapped',
      () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_rev2x_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final source = await makeSource(dir);
    final outPath = '${dir.path}/rev2x.mp4';
    await exportOk(
      projectOf(source, reversed: true, speed: 2.0),
      outPath,
    );
    // The speed applied to the reversed piece: 4 s in, 2 s out.
    final duration = await durationOf(outPath);
    expect(duration, closeTo(2.0, 0.15), reason: 'duration: $duration');
    // Blue (the source's second half) plays first.
    final early = await centrePixelAt(dir, outPath, 0.5);
    expect(early.$3, greaterThan(180), reason: 't=0.5: $early');
    expect(early.$1, lessThan(110), reason: 't=0.5: $early');
    // Red (the source's first half) plays second.
    final late = await centrePixelAt(dir, outPath, 1.5);
    expect(late.$1, greaterThan(180), reason: 't=1.5: $late');
    expect(late.$3, lessThan(110), reason: 't=1.5: $late');
  });
}
