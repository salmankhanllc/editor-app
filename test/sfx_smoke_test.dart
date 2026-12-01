// sfx_smoke_test.dart — WAVE 70: REAL-ffmpeg smoke tests
// for the sound-effects library. Two proofs:
//
//  1. Every built-in effect in the catalogue SYNTHESISES:
//     rendered through the real service (AppSfxService over
//     ProcessFfmpegRunner — the exact code the library's Add
//     and preview run), each file probes at its catalogue
//     duration (±20%), at 48 kHz stereo, and measures
//     non-silent. This is the machine-checked answer to "do
//     the recipes work on the real engine" — the same
//     question the phone's ffmpeg-kit build will answer with
//     the same recipes.
//
//  2. A project with placed sounds EXPORTS with the sounds
//     in it: a silent 3-second clip, the rendered Pop placed
//     at 1s and a custom mono file placed at 2s, exported
//     through the real command builder — the three measured
//     windows come back quiet, loud, loud.
//
// Requires ffmpeg + ffprobe on the machine (present on this
// VM at /usr/bin). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/noise_floor.dart';
import 'package:editor/engine/sfx_catalogue.dart';
import 'package:editor/engine/sfx_service.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/placed_sound.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // True when this machine has the tools the test needs.
  bool toolsPresent() =>
      File(ffmpeg).existsSync() && File(ffprobe).existsSync();

  // Probes one audio file's facts: (durationSeconds,
  // sampleRate, channels) from ffprobe's stream record,
  // read as key=value lines (ffprobe's csv field order is
  // its own, not the ask's).
  Future<(double, int, int)> probeAudio(String path) async {
    // ffprobe's answer for the file's one audio stream.
    final result = await Process.run(ffprobe, [
      '-v', 'error',
      '-select_streams', 'a:0',
      '-show_entries', 'stream=sample_rate,channels,duration',
      '-of', 'default=noprint_wrappers=1',
      path,
    ]);
    expect(result.exitCode, 0,
        reason: 'ffprobe failed on $path: ${result.stderr}');
    // The key=value pairs, mapped.
    final facts = <String, String>{
      for (final line in (result.stdout as String).split('\n'))
        if (line.contains('='))
          line.split('=').first.trim(): line.split('=').last.trim(),
    };
    return (
      double.parse(facts['duration']!),
      int.parse(facts['sample_rate']!),
      int.parse(facts['channels']!),
    );
  }

  // One file's overall loudness in dB (ffmpeg's astats RMS —
  // the noise-floor parser reads it): null when the file is
  // pure silence (astats reports -inf, which parses to null).
  Future<double?> rmsOf(String path, {double? from, double? to}) async {
    // The measurement filters: the window, when one is asked
    // for, then astats.
    final filters = <String>[
      if (from != null) 'atrim=start=$from:end=$to',
      if (from != null) 'asetpts=PTS-STARTPTS',
      'astats=metadata=1',
    ].join(',');
    // ffmpeg's measurement run (its log is the reading).
    final result = await Process.run(ffmpeg, [
      '-v', 'info',
      '-i', path,
      '-af', filters,
      '-f', 'null', '-',
    ]);
    return parseOverallRmsDb(result.stderr as String);
  }

  group('every built-in effect really synthesises', () {
    test('all 25 render at their duration, 48 kHz stereo, '
        'non-silent', () async {
      // No tools, no test (the layout smoke's rule).
      if (!toolsPresent()) {
        markTestSkipped('ffmpeg/ffprobe not present');
        return;
      }
      // A temp root for the renders.
      final dir =
          await Directory.systemTemp.createTemp('sfx_smoke_');
      addTearDown(() => dir.delete(recursive: true));
      // The real service over the real runner, rooted there.
      final service = AppSfxService(
        runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
        filesDirPath: () async => dir.path,
      );
      for (final effect in sfxCatalogue) {
        // Render it the way the library does.
        final path = await service.ensureRendered(effect);
        // The facts: duration within ±20% of the catalogue's
        // word, 48 kHz, stereo.
        final (seconds, rate, channels) = await probeAudio(path);
        final wanted = effect.duration.inMilliseconds / 1000;
        expect(
          (seconds - wanted).abs(),
          lessThanOrEqualTo(wanted * 0.2),
          reason: '${effect.id}: rendered ${seconds}s, '
              'catalogue says ${wanted}s',
        );
        expect(rate, 48000, reason: effect.id);
        expect(channels, 2, reason: effect.id);
        // Non-silent: an RMS reading exists and is well above
        // the floor.
        final rms = await rmsOf(path);
        expect(rms, isNotNull, reason: '${effect.id} is silent');
        expect(rms!, greaterThan(-50),
            reason: '${effect.id} is too quiet: $rms dB');
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  });

  group('a project with placed sounds exports them', () {
    test('silent clip + Pop at 1s + custom mono at 2s '
        'measures quiet, loud, loud', () async {
      // No tools, no test.
      if (!toolsPresent()) {
        markTestSkipped('ffmpeg/ffprobe not present');
        return;
      }
      // A temp root for the whole exercise.
      final dir =
          await Directory.systemTemp.createTemp('sfx_export_');
      addTearDown(() => dir.delete(recursive: true));

      // The clip: 3 seconds of dark colour, NO audio track —
      // its export track starts as generated silence.
      final clipPath = '${dir.path}/clip.mp4';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=0x203010:s=320x240:duration=3:rate=15',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        clipPath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'clip generation failed: ${gen.stderr}');

      // The built-in: Pop, rendered by the real service.
      final service = AppSfxService(
        runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
        filesDirPath: () async => dir.path,
      );
      final pop = sfxCatalogue.firstWhere((e) => e.id == 'pop');
      final popPath = await service.ensureRendered(pop);

      // The custom sound: a mono 44.1 kHz tone file, the way
      // a user's own file might arrive — the mix must take it
      // as it comes.
      final customPath = '${dir.path}/custom.wav';
      final custom = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'sine=frequency=880:duration=0.4:sample_rate=44100',
        '-ac', '1',
        customPath,
      ]);
      expect(custom.exitCode, 0,
          reason: 'custom sound failed: ${custom.stderr}');

      // The project: the clip, Pop at 1s, the custom tone at
      // 2s.
      final project = Project(
        canvas: CanvasPreset.square11,
        quality: ExportQuality.p720,
        clips: [
          Clip(
            id: 'a',
            sourcePath: clipPath,
            fileName: 'clip.mp4',
            sourceDuration: const Duration(seconds: 3),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 3),
            sourceWidth: 320,
            sourceHeight: 240,
            hasAudio: false,
          ),
        ],
        sounds: [
          PlacedSound(
            id: 'sound-1',
            path: popPath,
            name: 'Pop',
            at: const Duration(seconds: 1),
            duration: pop.duration,
          ),
          PlacedSound(
            id: 'sound-2',
            path: customPath,
            name: 'custom.wav',
            at: const Duration(seconds: 2),
            duration: const Duration(milliseconds: 400),
          ),
        ],
      );

      // Build and run the export through the real engine.
      final outputPath = '${dir.path}/out.mp4';
      final args = FfmpegCommandBuilder().build(
        project: project,
        outputPath: outputPath,
      );
      final result = await const ProcessFfmpegRunner(
        ffmpegPath: ffmpeg,
      ).run(args, outputPath: outputPath);
      expect(result.success, isTrue,
          reason: 'export failed: ${result.errorMessage}');

      // The three windows: before the Pop (quiet), the Pop
      // (loud), the custom tone (loud).
      final before = await rmsOf(outputPath, from: 0.2, to: 0.8);
      final popWindow = await rmsOf(outputPath, from: 1.0, to: 1.4);
      final customWindow = await rmsOf(outputPath, from: 2.0, to: 2.4);
      // Quiet: silence parses to null, or measures very low.
      expect(before == null || before < -50, isTrue,
          reason: 'before the Pop should be quiet, was $before');
      // The Pop lands at its moment, clearly audible.
      expect(popWindow, isNotNull);
      expect(popWindow!, greaterThan(-30),
          reason: 'the Pop window should be loud, was $popWindow');
      // The custom mono file lands at its moment too.
      expect(customWindow, isNotNull);
      expect(customWindow!, greaterThan(-30),
          reason: 'the custom window should be loud, '
              'was $customWindow');
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
