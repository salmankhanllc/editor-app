// video_music_smoke_test.dart — WAVE 54 engine proof with the
// real ffmpeg: a VIDEO in the music slot gives the export its
// SOUND only, and loops like an audio file.
//
// The project is one 5-second RED clip with silent sound. The
// "music" is a 2-second BLUE video carrying an 880 Hz beep in
// its first second only. Exported through the real builder,
// the finished video must:
//   * show RED throughout (the music video's blue picture
//     never enters the graph — the music input is read through
//     its audio stream only),
//   * carry the beep at 0–1 s (the music's first play),
//   * be quiet at 1–2 s and again at 3–4 s (the music's quiet
//     second, first and second time around),
//   * carry the beep AGAIN at 4–5 s — the 2-second music has
//     looped twice by then, which only happens if the looped
//     input works for a video file exactly as for audio.
// Levels are measured with volumedetect per window (the
// wave-25 measure). Hand-measured before the test was written,
// through a builder-shaped chain run by hand: beep windows
// −29.9 dB, quiet windows −91 dB; the bars below keep wide
// slack for the AAC / H.264 round-trip.
//
// Requires ffmpeg + ffprobe at /usr/bin (present on this VM).
// Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // The project's own clip: 5 seconds of solid red with a
  // silent stereo track, 320x180.
  Future<String> makeMainClip(Directory dir) async {
    final path = '${dir.path}/main.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=red:size=320x180:duration=5:rate=30',
      '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac',
      '-t', '5',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'main clip generation failed: ${gen.stderr}');
    return path;
  }

  // The music video: 2 seconds of solid BLUE whose sound is a
  // beep for the first second and silence for the second.
  Future<String> makeMusicVideo(Directory dir) async {
    final path = '${dir.path}/musicvid.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=blue:size=320x180:duration=2:rate=30',
      '-f', 'lavfi', '-i', 'sine=frequency=880:duration=1',
      '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
      '-filter_complex', '[1:a][2:a]concat=n=2:v=0:a=1[a]',
      '-map', '0:v',
      '-map', '[a]',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac',
      '-t', '2',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'music video generation failed: ${gen.stderr}');
    return path;
  }

  // The centre pixel of the frame at [t] seconds (the wave-53
  // probe: crop a patch, shrink to one pixel, read raw RGB).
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
  Future<double> windowMeanDb(
      String path, double start, double length) async {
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

  test('a video in the music slot: its sound plays and loops, '
      'its picture never appears', () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_vmusic_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final mainClip = await makeMainClip(dir);
    final musicVideo = await makeMusicVideo(dir);

    // The project: the red clip, with the blue video as its
    // music at full volume (the measurement's simplest shape).
    final project = Project(
      canvas: CanvasPreset.landscape169,
      quality: ExportQuality.p720,
      clips: [
        Clip(
          id: 'a',
          sourcePath: mainClip,
          fileName: 'main.mp4',
          sourceDuration: const Duration(seconds: 5),
          trimStart: Duration.zero,
          trimEnd: const Duration(seconds: 5),
          sourceWidth: 320,
          sourceHeight: 180,
        ),
      ],
      audio: AudioSettings(
        musicPath: musicVideo,
        musicName: 'musicvid.mp4',
        musicFromVideo: true,
        musicVolume: 1.0,
      ),
    );
    final outPath = '${dir.path}/export.mp4';
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: outPath,
    );
    final run = await Process.run(ffmpeg, args);
    expect(run.exitCode, 0, reason: 'export failed: ${run.stderr}');

    // The finished video is the project's length, not the
    // music video's.
    final duration = await durationOf(outPath);
    expect(duration, closeTo(5.0, 0.2), reason: 'duration: $duration');

    // The picture is the project's own clip — red in the
    // middle and near the end, never the music video's blue.
    for (final t in [2.5, 4.5]) {
      final pixel = await centrePixelAt(dir, outPath, t);
      expect(pixel.$1, greaterThan(180), reason: 't=$t: $pixel');
      expect(pixel.$3, lessThan(110), reason: 't=$t: $pixel');
    }

    // The sound: the beep in the music's first second…
    final firstBeep = await windowMeanDb(outPath, 0.25, 0.5);
    expect(firstBeep, greaterThan(-45),
        reason: 'first beep: $firstBeep dB');
    // …quiet in its second second…
    final firstQuiet = await windowMeanDb(outPath, 1.25, 0.5);
    expect(firstQuiet, lessThan(-60),
        reason: 'first quiet: $firstQuiet dB');
    // …quiet again in the loop's second second (3–4 s)…
    final loopQuiet = await windowMeanDb(outPath, 3.25, 0.5);
    expect(loopQuiet, lessThan(-60),
        reason: 'loop quiet: $loopQuiet dB');
    // …and the beep back at 4–5 s: the 2-second music video
    // has looped twice — the loop works for a video file
    // exactly as it does for an audio file.
    final loopBeep = await windowMeanDb(outPath, 4.25, 0.5);
    expect(loopBeep, greaterThan(-45),
        reason: 'looped beep: $loopBeep dB');
  });
}
