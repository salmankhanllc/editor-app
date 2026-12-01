// clip_fades_smoke_test.dart — WAVE 60 engine proof with
// the real ffmpeg: Clip Sound Fades, measured on the
// exported file.
//
// The source is a 4-second clip whose sound is a CONSTANT
// 880 Hz beep from end to end — any quiet at either end of
// the export can only be the fade. Exported through the
// real builder with a 1-second fade in and a 1-second fade
// out, the export must measure near-silent over its first
// quarter-second, loud in its middle, and near-silent over
// its last quarter-second (volumedetect per window). The
// no-fade export of the same project is the control: loud
// at both ends.
//
// Hand-measured on this ffmpeg before the test was written
// (the builder's exact afade stages run by hand on a
// constant tone): faded ends −37.9 dB, middle −21.1 dB,
// control ends −21.1 dB. The bars below keep wide slack
// for the AAC round-trip.
//
// Requires ffmpeg + ffprobe at /usr/bin (present on this
// VM). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // Builds the constant-beep source clip in [dir] and
  // returns its path: 4 s of plain colour with an 880 Hz
  // tone at one level throughout, 320x180.
  Future<String> makeSource(Directory dir) async {
    final path = '${dir.path}/source.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=blue:size=320x180:duration=4:rate=30',
      '-f', 'lavfi', '-i', 'sine=frequency=880:duration=4',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'source generation failed: ${gen.stderr}');
    return path;
  }

  // One clip on the 720p landscape canvas: [path]'s whole
  // 4 seconds, with the given fades.
  Clip clipOf(String path, {required Duration fadeIn,
      required Duration fadeOut}) {
    return Clip(
      id: path,
      sourcePath: path,
      fileName: path.split('/').last,
      sourceDuration: const Duration(seconds: 4),
      trimStart: Duration.zero,
      trimEnd: const Duration(seconds: 4),
      sourceWidth: 320,
      sourceHeight: 180,
      fadeInDuration: fadeIn,
      fadeOutDuration: fadeOut,
    );
  }

  // A project holding [clip] on the 720p landscape canvas.
  Project projectOf(Clip clip) {
    return Project(
      canvas: CanvasPreset.landscape169,
      quality: ExportQuality.p720,
      clips: [clip],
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

  // The mean volume (dB) of the window of [path] starting
  // at [start] for [length] seconds (the wave-25 measure).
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

  test('a faded export rises from quiet and settles back; '
      'the unfaded control stays loud at both ends', () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_fade_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final source = await makeSource(dir);

    // The control: no fades — the constant beep, loud from
    // the first sample to the last.
    final plainPath = '${dir.path}/plain.mp4';
    await exportOk(
      projectOf(clipOf(source,
          fadeIn: Duration.zero, fadeOut: Duration.zero)),
      plainPath,
    );
    final plainFirst = await windowMeanDb(plainPath, 0, 0.25);
    final plainLast = await windowMeanDb(plainPath, 3.75, 0.25);
    expect(plainFirst, greaterThan(-26),
        reason: 'control first window: $plainFirst dB');
    expect(plainLast, greaterThan(-26),
        reason: 'control last window: $plainLast dB');

    // Faded 1 s at both ends: the same 4 seconds long (a
    // fade changes levels, never lengths), quiet at both
    // ends, loud in the middle.
    final fadedPath = '${dir.path}/faded.mp4';
    await exportOk(
      projectOf(clipOf(source,
          fadeIn: const Duration(seconds: 1),
          fadeOut: const Duration(seconds: 1))),
      fadedPath,
    );
    final duration = await durationOf(fadedPath);
    expect(duration, closeTo(4.0, 0.15),
        reason: 'faded duration: $duration');

    final first = await windowMeanDb(fadedPath, 0, 0.25);
    expect(first, lessThan(-32),
        reason: 'the fade in must open near silence: $first dB');
    expect(first, lessThan(plainFirst - 8),
        reason: 'faded start $first dB vs control $plainFirst dB');
    final middle = await windowMeanDb(fadedPath, 1.75, 0.5);
    expect(middle, greaterThan(-26),
        reason: 'the middle must stay loud: $middle dB');
    final last = await windowMeanDb(fadedPath, 3.75, 0.25);
    expect(last, lessThan(-32),
        reason: 'the fade out must close near silence: $last dB');
    expect(last, lessThan(plainLast - 8),
        reason: 'faded end $last dB vs control $plainLast dB');
  });
}
