// freeze_smoke_test.dart — WAVE 55 engine proof with the real
// ffmpeg: Freeze the ending, measured on the exported file.
//
// The source clip is built so its halves cannot be confused:
// the first second is RED with silence, the second is BLUE
// with an 880 Hz beep. Exported with a 2-second freeze
// through the real builder, the export must run 4 seconds:
// blue at 1.5 s (the moving part's end), blue STILL at 3.5 s
// (the held frame), the beep in the moving part and silence
// in the hold (measured with volumedetect per window). A
// no-freeze export of the same project is the control:
// exactly 2 seconds. A two-clip project (the frozen clip,
// then a plain 3-second green clip) pins the concat: the
// total is the sum INCLUDING the freeze, and the second clip
// starts only after the hold ends.
//
// Hand-measured on this ffmpeg before the test was written
// (the builder's exact chains run by hand): frozen export
// 4.000 s; t=3.5 pixel (0,0,255) blue; audio windows −91 dB
// (silence), −24 dB (beep), −91 dB (the hold); two-clip
// export 7.000 s with the green clip standing at 5.5 s. The
// bars below keep wide slack for the AAC / H.264 round-trip.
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
  // path: 1 s red + silence, then 1 s blue + beep, 320x180.
  // (The silence is bounded inside the graph with atrim: an
  // unbounded anullsrc feeding a concat never ends, so the
  // beep half would never be reached — measured by hand.)
  Future<String> makeSource(Directory dir) async {
    final path = '${dir.path}/source.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=red:size=320x180:duration=1:rate=30',
      '-f', 'lavfi', '-i',
      'color=c=blue:size=320x180:duration=1:rate=30',
      '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
      '-f', 'lavfi', '-i', 'sine=frequency=880:duration=1',
      '-filter_complex',
      '[0:v][1:v]concat=n=2:v=1:a=0[v];'
          '[2:a]atrim=0:1,asetpts=PTS-STARTPTS[sil];'
          '[3:a]aformat=sample_fmts=fltp:channel_layouts=stereo[bp];'
          '[sil][bp]concat=n=2:v=0:a=1[a]',
      '-map', '[v]',
      '-map', '[a]',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac',
      '-t', '2',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'source generation failed: ${gen.stderr}');
    return path;
  }

  // Builds a plain 3-second GREEN clip with a tone, the
  // second clip of the two-clip project.
  Future<String> makeGreenSource(Directory dir) async {
    final path = '${dir.path}/green.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=green:size=320x180:duration=3:rate=30',
      '-f', 'lavfi', '-i', 'sine=frequency=440:duration=3',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'green source generation failed: ${gen.stderr}');
    return path;
  }

  // One clip on the 720p landscape canvas: [path]'s window of
  // [seconds], with [freeze] of hold at its end.
  Clip clipOf(String path, int seconds, Duration freeze) {
    return Clip(
      id: path,
      sourcePath: path,
      fileName: path.split('/').last,
      sourceDuration: Duration(seconds: seconds),
      trimStart: Duration.zero,
      trimEnd: Duration(seconds: seconds),
      sourceWidth: 320,
      sourceHeight: 180,
      freezeDuration: freeze,
    );
  }

  // A project holding [clips] on the 720p landscape canvas.
  Project projectOf(List<Clip> clips) {
    return Project(
      canvas: CanvasPreset.landscape169,
      quality: ExportQuality.p720,
      clips: clips,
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

  test('a frozen export holds the last frame, silent, for '
      'the hold', () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_frz_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final source = await makeSource(dir);

    // The control: no freeze, exactly the 2 moving seconds.
    final plainPath = '${dir.path}/plain.mp4';
    await exportOk(
      projectOf([clipOf(source, 2, Duration.zero)]),
      plainPath,
    );
    final plainDuration = await durationOf(plainPath);
    expect(plainDuration, closeTo(2.0, 0.15),
        reason: 'control duration: $plainDuration');

    // Frozen for 2 s: 2 moving + 2 held = 4 s.
    final frozenPath = '${dir.path}/frozen.mp4';
    await exportOk(
      projectOf([clipOf(source, 2, const Duration(seconds: 2))]),
      frozenPath,
    );
    final duration = await durationOf(frozenPath);
    expect(duration, closeTo(4.0, 0.15),
        reason: 'frozen duration: $duration');

    // Picture: red in the first second, blue at the moving
    // part's end, and blue STILL standing in the hold.
    final early = await centrePixelAt(dir, frozenPath, 0.5);
    expect(early.$1, greaterThan(180), reason: 't=0.5 red: $early');
    expect(early.$3, lessThan(110), reason: 't=0.5 red: $early');
    final moving = await centrePixelAt(dir, frozenPath, 1.5);
    expect(moving.$3, greaterThan(180), reason: 't=1.5 blue: $moving');
    expect(moving.$1, lessThan(110), reason: 't=1.5 blue: $moving');
    final held = await centrePixelAt(dir, frozenPath, 3.5);
    expect(held.$3, greaterThan(180),
        reason: 't=3.5 should still be blue (held): $held');
    expect(held.$1, lessThan(110),
        reason: 't=3.5 should still be blue (held): $held');

    // Sound: silence, then the beep, then silence again for
    // the whole hold (hand-measured −91 / −24 / −91 dB).
    final quietStart = await windowMeanDb(frozenPath, 0.2, 0.6);
    expect(quietStart, lessThan(-60),
        reason: 'first window: $quietStart dB');
    final beep = await windowMeanDb(frozenPath, 1.2, 0.6);
    expect(beep, greaterThan(-30), reason: 'beep window: $beep dB');
    final heldQuiet = await windowMeanDb(frozenPath, 3.2, 0.6);
    expect(heldQuiet, lessThan(-60),
        reason: 'the hold must be silent: $heldQuiet dB');
  });

  test('two clips: the concat total is the sum including '
      'the freeze', () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_frz2_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final source = await makeSource(dir);
    final green = await makeGreenSource(dir);
    final outPath = '${dir.path}/two.mp4';
    await exportOk(
      projectOf([
        clipOf(source, 2, const Duration(seconds: 2)),
        clipOf(green, 3, Duration.zero),
      ]),
      outPath,
    );
    // 2 moving + 2 held + 3 plain = 7 s, seamless.
    final duration = await durationOf(outPath);
    expect(duration, closeTo(7.0, 0.15),
        reason: 'two-clip duration: $duration');
    // At 3.5 s the first clip is still holding its blue...
    final held = await centrePixelAt(dir, outPath, 3.5);
    expect(held.$3, greaterThan(180), reason: 't=3.5 blue: $held');
    // ...and at 5.5 s the green clip is playing.
    final second = await centrePixelAt(dir, outPath, 5.5);
    expect(second.$2, greaterThan(90), reason: 't=5.5 green: $second');
    expect(second.$1, lessThan(60), reason: 't=5.5 green: $second');
    expect(second.$3, lessThan(60), reason: 't=5.5 green: $second');
  });
}
