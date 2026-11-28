// engine_smoke_test.dart — END-TO-END engine test with the real ffmpeg.
//
// It generates a real 4-second sample video with the system ffmpeg, runs
// a 2-clip project through FfmpegCommandBuilder + ProcessFfmpegRunner
// (the exact code the app uses on desktop), and then ffprobes the output
// to prove the export is right: dimensions equal the chosen canvas and
// the duration equals the sum of the trimmed parts.
//
// Clip 2 is deliberately marked hasAudio: false so the generated-silence
// branch of the filter graph is exercised too.
//
// Requires ffmpeg + ffprobe on the machine (present on this VM at
// /usr/bin). Skips itself on machines without them.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'export of a 2-clip project produces the right size and duration',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }

      final dir = await Directory.systemTemp.createTemp('editor_smoke_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = '${dir.path}/sample.mp4';
      final outputPath = '${dir.path}/export.mp4';

      // 1. Generate the sample: 4s of test pattern + a 440 Hz tone.
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'testsrc2=duration=4:size=640x360:rate=30',
        '-f', 'lavfi', '-i', 'sine=frequency=440:duration=4',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-shortest',
        samplePath,
      ]);
      expect(gen.exitCode, 0, reason: 'sample generation failed: ${gen.stderr}');

      // 2. The probe (same one the import flow uses) must read it right.
      final info = await const FfprobeMediaProbe(ffprobePath: ffprobe)
          .probe(samplePath);
      expect(info.width, 640);
      expect(info.height, 360);
      expect(info.hasAudio, isTrue);
      expect(info.duration.inSeconds, closeTo(4, 1));

      // 3. Build the project: clip 1 uses 0–2s (with audio), clip 2 uses
      //    1–3s (treated as silent). Canvas 9:16 at 720p -> 720x1280.
      //    Expected export duration: 2 + 2 = 4 seconds.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [
          Clip(
            id: 'one',
            sourcePath: samplePath,
            fileName: 'sample.mp4',
            sourceDuration: info.duration,
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 2),
            sourceWidth: info.width,
            sourceHeight: info.height,
          ),
          Clip(
            id: 'two',
            sourcePath: samplePath,
            fileName: 'sample.mp4',
            sourceDuration: info.duration,
            trimStart: const Duration(seconds: 1),
            trimEnd: const Duration(seconds: 3),
            sourceWidth: info.width,
            sourceHeight: info.height,
            hasAudio: false,
          ),
        ],
      );
      expect(project.totalDuration, const Duration(seconds: 4));

      // 4. Run the export through the app's own builder + runner.
      final args = FfmpegCommandBuilder()
          .build(project: project, outputPath: outputPath);
      final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg).run(
        args,
        outputPath: outputPath,
        totalDuration: project.totalDuration,
      );
      expect(result.success, isTrue,
          reason: 'export failed: ${result.errorMessage}');
      expect(File(outputPath).existsSync(), isTrue);

      // 5. ffprobe the result: canvas size and duration must match.
      final probeRun = await Process.run(ffprobe, [
        '-v', 'error',
        '-select_streams', 'v:0',
        '-show_entries', 'stream=width,height',
        '-show_entries', 'format=duration',
        '-of', 'json',
        outputPath,
      ]);
      expect(probeRun.exitCode, 0);
      final json =
          jsonDecode(probeRun.stdout as String) as Map<String, dynamic>;
      final stream =
          (json['streams'] as List<dynamic>).first as Map<String, dynamic>;
      expect(stream['width'], 720);
      expect(stream['height'], 1280);
      final duration =
          double.parse((json['format'] as Map<String, dynamic>)['duration']);
      expect(duration, closeTo(4.0, 0.6));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
