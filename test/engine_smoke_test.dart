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
import 'dart:math';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/engine/title_png.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/engine/sound_analyser.dart';
import 'package:editor/models/audio_fix.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/motion_track.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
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

  test(
    'export of a 2x-speed clip lasts about half as long',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }

      final dir = await Directory.systemTemp.createTemp('editor_speed_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = '${dir.path}/sample.mp4';
      final outputPath = '${dir.path}/export.mp4';

      // 1. Generate the same 4-second sample as the test above.
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'testsrc2=duration=4:size=640x360:rate=30',
        '-f', 'lavfi', '-i', 'sine=frequency=440:duration=4',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-shortest',
        samplePath,
      ]);
      expect(gen.exitCode, 0, reason: 'sample generation failed: ${gen.stderr}');

      // 2. One clip using the whole 4 seconds at 2x speed: it must
      //    occupy about 2 seconds of the exported video.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [
          Clip(
            id: 'fast',
            sourcePath: samplePath,
            fileName: 'sample.mp4',
            sourceDuration: const Duration(seconds: 4),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 4),
            sourceWidth: 640,
            sourceHeight: 360,
            speed: 2.0,
          ),
        ],
      );
      // The used duration the UI would show: half the trim length.
      expect(project.totalDuration, const Duration(seconds: 2));

      // 3. Run the export through the app's own builder + runner.
      final args = FfmpegCommandBuilder()
          .build(project: project, outputPath: outputPath);
      final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg).run(
        args,
        outputPath: outputPath,
        totalDuration: project.totalDuration,
      );
      expect(result.success, isTrue,
          reason: 'export failed: ${result.errorMessage}');

      // 4. ffprobe the result: about 2 seconds, not 4.
      final probeRun = await Process.run(ffprobe, [
        '-v', 'error',
        '-show_entries', 'format=duration',
        '-of', 'json',
        outputPath,
      ]);
      expect(probeRun.exitCode, 0);
      final json =
          jsonDecode(probeRun.stdout as String) as Map<String, dynamic>;
      final duration =
          double.parse((json['format'] as Map<String, dynamic>)['duration']);
      expect(duration, closeTo(2.0, 0.5));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // Generates the standard 4-second sample (test pattern + tone) in
  // [dir] and returns its path. Shared by the transition/title tests
  // below; the two original tests above keep their inline copies.
  Future<String> makeSample(String ffmpeg, Directory dir) async {
    final samplePath = '${dir.path}/sample.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i', 'testsrc2=duration=4:size=640x360:rate=30',
      '-f', 'lavfi', '-i', 'sine=frequency=440:duration=4',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      samplePath,
    ]);
    expect(gen.exitCode, 0,
        reason: 'sample generation failed: ${gen.stderr}');
    return samplePath;
  }

  // One clip using [start]–[end] seconds of the sample at [path].
  Clip sampleClip(String id, String path, int start, int end) {
    return Clip(
      id: id,
      sourcePath: path,
      fileName: 'sample.mp4',
      sourceDuration: const Duration(seconds: 4),
      trimStart: Duration(seconds: start),
      trimEnd: Duration(seconds: end),
      sourceWidth: 640,
      sourceHeight: 360,
    );
  }

  // Runs the export of [project] through the app's own builder +
  // runner and returns the output's ffprobed duration in seconds.
  Future<double> exportDuration(
    String ffmpeg,
    String ffprobe,
    Project project,
    String outputPath, {
    TitleOverlay? title,
  }) async {
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: outputPath,
      title: title,
    );
    final result = await ProcessFfmpegRunner(ffmpegPath: ffmpeg).run(
      args,
      outputPath: outputPath,
      totalDuration: project.totalDuration,
    );
    expect(result.success, isTrue,
        reason: 'export failed: ${result.errorMessage}');
    final probeRun = await Process.run(ffprobe, [
      '-v', 'error',
      '-show_entries', 'format=duration',
      '-of', 'json',
      outputPath,
    ]);
    expect(probeRun.exitCode, 0);
    final json =
        jsonDecode(probeRun.stdout as String) as Map<String, dynamic>;
    return double.parse(
        (json['format'] as Map<String, dynamic>)['duration']);
  }

  test(
    '3-clip dissolve export lasts sum minus two transition lengths',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_xfade_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // Three 2-second clips with Dissolve: the two joins each blend
      // 0.5s away, so 6 seconds of clips must export as about 5.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        transition: TransitionKind.dissolve,
        clips: [
          sampleClip('one', samplePath, 0, 2),
          sampleClip('two', samplePath, 1, 3),
          sampleClip('three', samplePath, 0, 2),
        ],
      );
      final duration = await exportDuration(
        ffmpeg,
        ffprobe,
        project,
        '${dir.path}/export.mp4',
      );
      expect(duration, closeTo(5.0, 0.3));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'slide left export of 2 clips lasts sum minus one transition',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_slide_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // Two 2-second clips with Slide Left: one 0.5s blend, so about
      // 3.5 seconds come out.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        transition: TransitionKind.slideLeft,
        clips: [
          sampleClip('one', samplePath, 0, 2),
          sampleClip('two', samplePath, 1, 3),
        ],
      );
      final duration = await exportDuration(
        ffmpeg,
        ffprobe,
        project,
        '${dir.path}/export.mp4',
      );
      expect(duration, closeTo(3.5, 0.3));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'title overlay export succeeds and keeps the clip duration',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      // The title drawer needs the test binding for dart:ui.
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_title_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // Draw a real title PNG the way the export flow does.
      final pngPath = await TitlePngRenderer().render(
        settings: const TitleSettings(text: 'Hello'),
        exportWidth: 720,
        outputPath: '${dir.path}/title.png',
      );

      // One 2-second clip, title over the whole video (plain concat
      // graph + overlay): about 2 seconds must come out.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [sampleClip('one', samplePath, 0, 2)],
      );
      final duration = await exportDuration(
        ffmpeg,
        ffprobe,
        project,
        '${dir.path}/export.mp4',
        title: TitleOverlay(
          pngPath: pngPath,
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
        ),
      );
      expect(duration, closeTo(2.0, 0.5));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'title over a dissolve export succeeds with the blended duration',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      // The title drawer needs the test binding for dart:ui.
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_both_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // Draw a real title PNG the way the export flow does.
      final pngPath = await TitlePngRenderer().render(
        settings: const TitleSettings(text: 'Hello'),
        exportWidth: 720,
        outputPath: '${dir.path}/title.png',
      );

      // Two 2-second clips with Dissolve and a first-3s title (xfade
      // graph + overlay together): about 3.5 seconds must come out.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        transition: TransitionKind.dissolve,
        clips: [
          sampleClip('one', samplePath, 0, 2),
          sampleClip('two', samplePath, 1, 3),
        ],
      );
      final duration = await exportDuration(
        ffmpeg,
        ffprobe,
        project,
        '${dir.path}/export.mp4',
        title: TitleOverlay(
          pngPath: pngPath,
          position: TitlePosition.bottom,
          timing: TitleTiming.first3s,
        ),
      );
      expect(duration, closeTo(3.5, 0.3));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'every filter preset chain runs on the real ffmpeg',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      if (!File(ffmpeg).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg not found at /usr/bin.');
        return;
      }
      // Every preset's chain, exactly as the model stores it, must
      // be accepted by the real binary on a test pattern — the same
      // check the chains were verified with by hand, kept as a test
      // so a future edit can never sneak in a chain ffmpeg rejects.
      for (final preset in VideoFilterPreset.values) {
        if (preset.chain.isEmpty) continue;
        final run = await Process.run(ffmpeg, [
          '-v', 'error',
          '-f', 'lavfi', '-i', 'testsrc2=duration=1:size=320x240:rate=10',
          '-vf', preset.chain,
          '-f', 'null', '-',
        ]);
        expect(run.exitCode, 0,
            reason: 'preset $preset chain rejected: ${run.stderr}');
      }
      // And one preset + slider combination, in the exact combined
      // form the builder emits (preset chain, then one eq appended).
      const combined = FilterSettings(
        preset: VideoFilterPreset.filmGrain,
        brightness: 0.1,
      );
      final run = await Process.run(ffmpeg, [
        '-v', 'error',
        '-f', 'lavfi', '-i', 'testsrc2=duration=1:size=320x240:rate=10',
        '-vf', combined.ffmpegChain!,
        '-f', 'null', '-',
      ]);
      expect(run.exitCode, 0,
          reason: 'combined chain rejected: ${run.stderr}');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'circle open export of 2 clips lasts sum minus one transition',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_circle_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // Two 2-second clips with Circle Open: one 0.5s blend, so
      // about 3.5 seconds come out.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        transition: TransitionKind.circleOpen,
        clips: [
          sampleClip('one', samplePath, 0, 2),
          sampleClip('two', samplePath, 1, 3),
        ],
      );
      final duration = await exportDuration(
        ffmpeg,
        ffprobe,
        project,
        '${dir.path}/export.mp4',
      );
      expect(duration, closeTo(3.5, 0.3));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'pixelize export of 2 clips lasts sum minus one transition',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_pixel_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // Two 2-second clips with Pixelize: one 0.5s blend, so about
      // 3.5 seconds come out.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        transition: TransitionKind.pixelize,
        clips: [
          sampleClip('one', samplePath, 0, 2),
          sampleClip('two', samplePath, 1, 3),
        ],
      );
      final duration = await exportDuration(
        ffmpeg,
        ffprobe,
        project,
        '${dir.path}/export.mp4',
      );
      expect(duration, closeTo(3.5, 0.3));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // ffprobes [path] and returns its stream codec types in order,
  // e.g. ['video', 'audio'] — used to prove an export HAS an audio
  // stream (a silent one counts; a missing one does not).
  Future<List<String>> streamTypes(String ffprobe, String path) async {
    final probeRun = await Process.run(ffprobe, [
      '-v', 'error',
      '-show_entries', 'stream=codec_type',
      '-of', 'json',
      path,
    ]);
    expect(probeRun.exitCode, 0);
    final json =
        jsonDecode(probeRun.stdout as String) as Map<String, dynamic>;
    return [
      for (final stream in json['streams'] as List<dynamic>)
        (stream as Map<String, dynamic>)['codec_type'] as String,
    ];
  }

  // Measures the mean volume of [path]'s audio in dB with ffmpeg's
  // volumedetect filter. Digital silence reads as -inf there, which
  // comes back here as double.negativeInfinity.
  Future<double> meanVolumeDb(String ffmpeg, String path) async {
    final run = await Process.run(ffmpeg, [
      '-i', path,
      '-af', 'volumedetect',
      '-f', 'null', '-',
    ]);
    // volumedetect reports on stderr, among the encoding stats.
    final stderr = run.stderr as String;
    final match =
        RegExp(r'mean_volume:\s*(-inf|[-\d.]+)').firstMatch(stderr);
    expect(match, isNotNull,
        reason: 'volumedetect gave no mean_volume line: $stderr');
    final text = match!.group(1)!;
    return text == '-inf' ? double.negativeInfinity : double.parse(text);
  }

  test(
    'export with background music keeps duration and has real audio',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_music_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // The "music": a 2-second 880 Hz tone in a plain wav file —
      // deliberately a different pitch than the sample's 440 Hz, so
      // the mix provably carries a second sound.
      final musicPath = '${dir.path}/music.wav';
      final genMusic = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'sine=frequency=880:duration=2',
        '-c:a', 'pcm_s16le',
        musicPath,
      ]);
      expect(genMusic.exitCode, 0,
          reason: 'music generation failed: ${genMusic.stderr}');

      // One 2-second clip plus the music at half volume.
      final outputPath = '${dir.path}/export.mp4';
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        audio: AudioSettings(
          musicPath: musicPath,
          musicName: 'music.wav',
          musicVolume: 0.5,
        ),
        clips: [sampleClip('one', samplePath, 0, 2)],
      );
      final args = FfmpegCommandBuilder()
          .build(project: project, outputPath: outputPath);
      final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
          .run(
        args,
        outputPath: outputPath,
        totalDuration: project.totalDuration,
      );
      expect(result.success, isTrue,
          reason: 'export failed: ${result.errorMessage}');

      // The export lasts about the clip's 2 seconds (the looped
      // music must not stretch it)...
      final probeRun = await Process.run(ffprobe, [
        '-v', 'error',
        '-show_entries', 'format=duration',
        '-of', 'json',
        outputPath,
      ]);
      expect(probeRun.exitCode, 0);
      final json =
          jsonDecode(probeRun.stdout as String) as Map<String, dynamic>;
      final duration =
          double.parse((json['format'] as Map<String, dynamic>)['duration']);
      expect(duration, closeTo(2.0, 0.5));
      // ...it HAS an audio stream...
      expect(await streamTypes(ffprobe, outputPath), contains('audio'));
      // ...and that stream is genuinely audible, not silence.
      expect(await meanVolumeDb(ffmpeg, outputPath), greaterThan(-40));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'muted export keeps an audio stream but it is silent',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_muted_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // One 2-second clip (its 440 Hz tone is loud) with the video
      // sound muted and NO music: the export must still carry an
      // audio track — a silent one.
      final outputPath = '${dir.path}/export.mp4';
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        audio: const AudioSettings(originalMuted: true),
        clips: [sampleClip('one', samplePath, 0, 2)],
      );
      final args = FfmpegCommandBuilder()
          .build(project: project, outputPath: outputPath);
      final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
          .run(
        args,
        outputPath: outputPath,
        totalDuration: project.totalDuration,
      );
      expect(result.success, isTrue,
          reason: 'export failed: ${result.errorMessage}');

      // The audio stream is present...
      expect(await streamTypes(ffprobe, outputPath), contains('audio'));
      // ...and measures as (near-)silence: digital silence reads
      // -inf, and anything under -50 dB is inaudible either way.
      final mean = await meanVolumeDb(ffmpeg, outputPath);
      expect(mean, lessThan(-50), reason: 'mean volume was $mean dB');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // ── Library wave (filters intensity, effects, sticker, fades) ──

  // Exports [project] through the app's builder + runner (with
  // optional title/sticker overlays) and expects success.
  Future<void> exportOk(
    String ffmpeg,
    Project project,
    String outputPath, {
    TitleOverlay? title,
    StickerOverlay? sticker,
  }) async {
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: outputPath,
      title: title,
      sticker: sticker,
    );
    final result = await ProcessFfmpegRunner(ffmpegPath: ffmpeg).run(
      args,
      outputPath: outputPath,
      totalDuration: project.totalDuration,
    );
    expect(result.success, isTrue,
        reason: 'export failed: ${result.errorMessage}');
  }

  // ffprobes [path] for (width, height, durationSeconds).
  Future<(int, int, double)> probeDims(
      String ffprobe, String path) async {
    final run = await Process.run(ffprobe, [
      '-v', 'error',
      '-select_streams', 'v:0',
      '-show_entries', 'stream=width,height',
      '-show_entries', 'format=duration',
      '-of', 'json',
      path,
    ]);
    expect(run.exitCode, 0);
    final json =
        jsonDecode(run.stdout as String) as Map<String, dynamic>;
    final stream =
        (json['streams'] as List).first as Map<String, dynamic>;
    final duration = double.parse(
        (json['format'] as Map<String, dynamic>)['duration']);
    return (
      stream['width'] as int,
      stream['height'] as int,
      duration,
    );
  }

  test(
    'library: filter intensity 0.5 export probes right',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_int_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);
      // One 2s clip, the vivid preset at HALF intensity — the
      // split/blend graph must run on the real ffmpeg and produce
      // the usual 720x1280, ~2s export.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        filter: const FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: 0.5,
        ),
        clips: [sampleClip('one', samplePath, 0, 2)],
      );
      final outputPath = '${dir.path}/export.mp4';
      await exportOk(ffmpeg, project, outputPath);
      final (w, h, duration) = await probeDims(ffprobe, outputPath);
      expect((w, h), (720, 1280));
      expect(duration, closeTo(2.0, 0.3));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'library: every static effect exports at the right size',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_fx_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);
      // Each effect the panel offers (Slow Zoom has its own test
      // below) on a 1s clip: the export must succeed and keep the
      // canvas size.
      for (final effect in ClipEffect.values) {
        if (effect == ClipEffect.none ||
            effect == ClipEffect.slowZoom) {
          continue;
        }
        final project = Project(
          canvas: CanvasPreset.portrait916,
          quality: ExportQuality.p720,
          clips: [
            sampleClip('one', samplePath, 0, 1)
                .copyWith(effect: effect),
          ],
        );
        final outputPath = '${dir.path}/export_${effect.name}.mp4';
        await exportOk(ffmpeg, project, outputPath);
        final (w, h, duration) = await probeDims(ffprobe, outputPath);
        expect((w, h), (720, 1280), reason: 'effect: $effect');
        expect(duration, closeTo(1.0, 0.3), reason: 'effect: $effect');
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'library: slow zoom keeps its frame size and visibly zooms',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_zoom_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      // A static pattern: a white 80x80 square centred on black,
      // 320x240. Zooming must GROW the square while the frame
      // itself never changes size.
      final patternPath = '${dir.path}/pattern.mp4';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi',
        '-i',
        'color=c=black:size=320x240:duration=3:rate=30,'
            'drawbox=x=120:y=80:w=80:h=80:color=white:t=fill',
        '-an', '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        patternPath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'pattern generation failed: ${gen.stderr}');
      final clip = Clip(
        id: 'one',
        sourcePath: patternPath,
        fileName: 'pattern.mp4',
        sourceDuration: const Duration(seconds: 3),
        trimStart: Duration.zero,
        trimEnd: const Duration(seconds: 3),
        sourceWidth: 320,
        sourceHeight: 240,
        // The pattern was generated silent (-an): say so, or the
        // builder would look for an audio stream that is not there.
        hasAudio: false,
        effect: ClipEffect.slowZoom,
      );
      final project = Project(
        canvas: CanvasPreset.original,
        clips: [clip],
      );
      final outputPath = '${dir.path}/export.mp4';
      await exportOk(ffmpeg, project, outputPath);
      final (w, h, duration) = await probeDims(ffprobe, outputPath);
      expect((w, h), (320, 240));
      expect(duration, closeTo(3.0, 0.3));

      // Measures the white square's width on the middle row of the
      // frame at [seconds]: extract one raw greyscale frame and
      // count the bright run through the centre.
      Future<int> squareWidthAt(double seconds) async {
        final run = await Process.run(
          ffmpeg,
          [
            '-i', outputPath,
            '-ss', '$seconds',
            '-frames:v', '1',
            '-f', 'rawvideo', '-pix_fmt', 'gray',
            '-',
          ],
          stdoutEncoding: null,
        );
        final bytes = run.stdout as List<int>;
        // A full 320x240 greyscale frame — the size never jittered.
        expect(bytes.length, 320 * 240);
        final row = 120 * 320;
        var first = -1;
        var last = -1;
        for (var x = 0; x < 320; x++) {
          if (bytes[row + x] > 200) {
            if (first < 0) first = x;
            last = x;
          }
        }
        expect(first, greaterThanOrEqualTo(0),
            reason: 'no white square at t=$seconds');
        return last - first + 1;
      }

      final start = await squareWidthAt(0);
      final mid = await squareWidthAt(1.5);
      final end = await squareWidthAt(2.9);
      // The square starts at 80px and must clearly grow, twice.
      expect(start, closeTo(80, 3));
      expect(mid, greaterThan(start + 4),
          reason: 'widths: $start -> $mid -> $end');
      expect(end, greaterThan(mid + 4),
          reason: 'widths: $start -> $mid -> $end');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'effect amount: vignette corners darken with the dose, and '
    'dose 0 is the control frame',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_fxamt_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      // A flat mid-grey clip: any corner darkening in the
      // exports can only be the vignette's doing.
      final flatPath = '${dir.path}/flat.mp4';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi',
        '-i', 'color=c=0x808080:size=320x240:duration=2:rate=30',
        '-an', '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        flatPath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'flat sample generation failed: ${gen.stderr}');

      // One export per dose (plus the no-effect control), all
      // through the app's own builder + runner.
      Future<List<int>> exportFrame(String name, Clip clip) async {
        final project = Project(
          canvas: CanvasPreset.original,
          clips: [clip],
        );
        final outputPath = '${dir.path}/$name.mp4';
        await exportOk(ffmpeg, project, outputPath);
        // One raw greyscale frame from the middle of the clip.
        final run = await Process.run(
          ffmpeg,
          [
            '-i', outputPath,
            '-ss', '1',
            '-frames:v', '1',
            '-f', 'rawvideo', '-pix_fmt', 'gray',
            '-',
          ],
          stdoutEncoding: null,
        );
        final bytes = run.stdout as List<int>;
        expect(bytes.length, 320 * 240);
        return bytes;
      }

      // The clip at each dose (the pattern clip shape: silent,
      // sized, the whole 2 seconds used).
      Clip dosed(ClipEffect effect, int amount) => Clip(
            id: 'one',
            sourcePath: flatPath,
            fileName: 'flat.mp4',
            sourceDuration: const Duration(seconds: 2),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 2),
            sourceWidth: 320,
            sourceHeight: 240,
            hasAudio: false,
            effect: effect,
            effectAmount: amount,
          );

      final control = await exportFrame('control', dosed(ClipEffect.none, 100));
      final zero = await exportFrame('zero', dosed(ClipEffect.vignette, 0));
      final fifty = await exportFrame('fifty', dosed(ClipEffect.vignette, 50));
      final full = await exportFrame('full', dosed(ClipEffect.vignette, 100));

      // The corner darkness: the average of the top-left 16x16
      // block (a block, not one pixel, so encoder noise cannot
      // swing the measure).
      double cornerOf(List<int> frame) {
        var sum = 0;
        for (var y = 0; y < 16; y++) {
          for (var x = 0; x < 16; x++) {
            sum += frame[y * 320 + x];
          }
        }
        return sum / (16 * 16);
      }

      // Dose 0 omits the effect from the graph entirely, so its
      // export is the control's frame, pixel for pixel.
      expect(zero, control);
      // The corners darken strictly with the dose...
      expect(cornerOf(fifty), lessThan(cornerOf(control)),
          reason: 'corners: control ${cornerOf(control)}, '
              '50 ${cornerOf(fifty)}, 100 ${cornerOf(full)}');
      expect(cornerOf(full), lessThan(cornerOf(fifty)),
          reason: 'corners: control ${cornerOf(control)}, '
              '50 ${cornerOf(fifty)}, 100 ${cornerOf(full)}');
      // ...while the centre stays the flat grey at every dose
      // (the vignette pulls the corners, not the middle).
      final centre = 120 * 320 + 160;
      expect(full[centre], closeTo(control[centre], 4));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'effect amount: soft blur softens the edge halfway at dose 50',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_fxamt_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      // A hard vertical edge: black left half, white right half.
      // Blur can only spread that step; the spread IS the dose's
      // measure.
      final edgePath = '${dir.path}/edge.mp4';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi',
        '-i',
        'color=c=black:size=640x480:duration=2:rate=30,'
            'drawbox=x=320:y=0:w=320:h=480:color=white:t=fill',
        '-an', '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        edgePath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'edge sample generation failed: ${gen.stderr}');

      // The sharpest single-pixel step across the middle row of
      // one frame of the export: a hard edge steps the full
      // 0->255 at once; blur spreads the same rise over several
      // pixels, so the biggest one-pixel step falls.
      Future<int> edgeStep(String name, Clip clip) async {
        final project = Project(
          canvas: CanvasPreset.original,
          clips: [clip],
        );
        final outputPath = '${dir.path}/$name.mp4';
        await exportOk(ffmpeg, project, outputPath);
        final run = await Process.run(
          ffmpeg,
          [
            '-i', outputPath,
            '-ss', '1',
            '-frames:v', '1',
            '-f', 'rawvideo', '-pix_fmt', 'gray',
            '-',
          ],
          stdoutEncoding: null,
        );
        final bytes = run.stdout as List<int>;
        expect(bytes.length, 640 * 480);
        final row = 240 * 640;
        var sharpest = 0;
        for (var x = 0; x < 639; x++) {
          final step = (bytes[row + x + 1] - bytes[row + x]).abs();
          if (step > sharpest) sharpest = step;
        }
        return sharpest;
      }

      // The clip at each dose.
      Clip dosed(ClipEffect effect, int amount) => Clip(
            id: 'one',
            sourcePath: edgePath,
            fileName: 'edge.mp4',
            sourceDuration: const Duration(seconds: 2),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 2),
            sourceWidth: 640,
            sourceHeight: 480,
            hasAudio: false,
            effect: effect,
            effectAmount: amount,
          );

      final control = await edgeStep('control', dosed(ClipEffect.none, 100));
      final fifty = await edgeStep('fifty', dosed(ClipEffect.softBlur, 50));
      final full = await edgeStep('full', dosed(ClipEffect.softBlur, 100));
      // Half dose: measurably softer than the control's edge,
      // measurably sharper than the full dose's.
      expect(fifty, lessThan(control),
          reason: 'edge steps: control $control, 50 $fifty, 100 $full');
      expect(full, lessThan(fifty),
          reason: 'edge steps: control $control, 50 $fifty, 100 $full');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'effect amount: slow zoom at dose 50 grows the picture half '
    'as far as dose 100',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_fxamt_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      // The Slow Zoom test's pattern: a white 80x80 square
      // centred on black, 320x240, 3 seconds. Zooming grows
      // the square; the dose sets how far.
      final patternPath = '${dir.path}/pattern.mp4';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi',
        '-i',
        'color=c=black:size=320x240:duration=3:rate=30,'
            'drawbox=x=120:y=80:w=80:h=80:color=white:t=fill',
        '-an', '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        patternPath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'pattern generation failed: ${gen.stderr}');

      // Exports the pattern at one dose and returns the
      // output's path.
      Future<String> exportZoom(String name, int amount) async {
        final clip = Clip(
          id: 'one',
          sourcePath: patternPath,
          fileName: 'pattern.mp4',
          sourceDuration: const Duration(seconds: 3),
          trimStart: Duration.zero,
          trimEnd: const Duration(seconds: 3),
          sourceWidth: 320,
          sourceHeight: 240,
          hasAudio: false,
          effect: ClipEffect.slowZoom,
          effectAmount: amount,
        );
        final project = Project(
          canvas: CanvasPreset.original,
          clips: [clip],
        );
        final outputPath = '${dir.path}/$name.mp4';
        await exportOk(ffmpeg, project, outputPath);
        return outputPath;
      }

      // The white square's width on the middle row of the
      // frame at [seconds] in the export at [outputPath] (the
      // existing Slow Zoom test's measure, reused).
      Future<int> squareWidthAt(String outputPath, double seconds) async {
        final run = await Process.run(
          ffmpeg,
          [
            '-i', outputPath,
            '-ss', '$seconds',
            '-frames:v', '1',
            '-f', 'rawvideo', '-pix_fmt', 'gray',
            '-',
          ],
          stdoutEncoding: null,
        );
        final bytes = run.stdout as List<int>;
        expect(bytes.length, 320 * 240);
        final row = 120 * 320;
        var first = -1;
        var last = -1;
        for (var x = 0; x < 320; x++) {
          if (bytes[row + x] > 200) {
            if (first < 0) first = x;
            last = x;
          }
        }
        expect(first, greaterThanOrEqualTo(0),
            reason: 'no white square in $outputPath at t=$seconds');
        return last - first + 1;
      }

      // Dose 50 grows from 80px to about 92 by the end (15%
      // growth); dose 100 reaches about 104 (30%).
      final zoom50 = await exportZoom('z50', 50);
      final zoom100 = await exportZoom('z100', 100);
      final start50 = await squareWidthAt(zoom50, 0);
      final end50 = await squareWidthAt(zoom50, 2.9);
      final end100 = await squareWidthAt(zoom100, 2.9);
      expect(start50, closeTo(80, 3));
      expect(end50, greaterThan(start50 + 6),
          reason: 'widths: start $start50, end50 $end50, '
              'end100 $end100');
      expect(end100, greaterThan(end50 + 6),
          reason: 'widths: start $start50, end50 $end50, '
              'end100 $end100');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'library: badge sticker overlay lands its pixels on the video',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_stk_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);
      // The REAL badge PNG through the app's own renderer (the red
      // SUBSCRIBE pill — vector-drawn, so its colours are real in
      // every environment, unlike emoji glyphs).
      final badgePath = await TitlePngRenderer().renderBadge(
        badge: StickerBadge.subscribe,
        size: TitleSize.medium,
        exportWidth: 720,
        outputPath: '${dir.path}/badge.png',
      );
      Project project() => Project(
            canvas: CanvasPreset.portrait916,
            quality: ExportQuality.p720,
            clips: [sampleClip('one', samplePath, 0, 2)],
          );
      // Counts red pixels in the bottom 200 rows of the frame at
      // t=1 of [video] — where a bottom sticker sits.
      Future<int> bottomReds(String video) async {
        final run = await Process.run(
          ffmpeg,
          [
            '-i', video,
            '-ss', '1',
            '-frames:v', '1',
            '-f', 'rawvideo', '-pix_fmt', 'rgb24',
            '-',
          ],
          stdoutEncoding: null,
        );
        final bytes = run.stdout as List<int>;
        expect(bytes.length, 720 * 1280 * 3);
        var reds = 0;
        for (var y = 1080; y < 1280; y++) {
          for (var x = 0; x < 720; x++) {
            final at = (y * 720 + x) * 3;
            if (bytes[at] > 180 &&
                bytes[at + 1] < 110 &&
                bytes[at + 2] < 110) {
              reds++;
            }
          }
        }
        return reds;
      }

      // Control: the plain export's bottom band.
      final plainPath = '${dir.path}/plain.mp4';
      await exportOk(ffmpeg, project(), plainPath);
      final plainReds = await bottomReds(plainPath);
      // The sticker export: the red pill must add thousands of red
      // pixels to that band.
      final stuckPath = '${dir.path}/stuck.mp4';
      await exportOk(
        ffmpeg,
        project(),
        stuckPath,
        sticker: StickerOverlay(
          pngPath: badgePath,
          position: TitlePosition.bottom,
          timing: TitleTiming.wholeVideo,
        ),
      );
      final stuckReds = await bottomReds(stuckPath);
      expect(stuckReds, greaterThan(plainReds + 1000),
          reason: 'plain reds $plainReds vs sticker reds $stuckReds');
      final (_, _, duration) = await probeDims(ffprobe, stuckPath);
      expect(duration, closeTo(2.0, 0.3));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'library: title and sticker together export at full length',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_both_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);
      // Both PNGs through the app's own renderers: a title on top,
      // a badge sticker at the bottom — the chained two-overlay
      // graph must run and keep the length.
      final titlePath = await TitlePngRenderer().render(
        settings: const TitleSettings(text: 'Hello'),
        exportWidth: 720,
        outputPath: '${dir.path}/title.png',
      );
      final badgePath = await TitlePngRenderer().renderBadge(
        badge: StickerBadge.like,
        size: TitleSize.medium,
        exportWidth: 720,
        outputPath: '${dir.path}/badge.png',
      );
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [sampleClip('one', samplePath, 0, 2)],
      );
      final outputPath = '${dir.path}/export.mp4';
      await exportOk(
        ffmpeg,
        project,
        outputPath,
        title: TitleOverlay(
          pngPath: titlePath,
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
        ),
        sticker: StickerOverlay(
          pngPath: badgePath,
          position: TitlePosition.bottom,
          timing: TitleTiming.wholeVideo,
        ),
      );
      final (w, h, duration) = await probeDims(ffprobe, outputPath);
      expect((w, h), (720, 1280));
      expect(duration, closeTo(2.0, 0.3));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'library: music fades make the ends quieter than the middle',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_fade_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);
      // A loud, steady music file (a 1 kHz tone in a WAV).
      final musicPath = '${dir.path}/music.wav';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'sine=frequency=1000:duration=4',
        '-c:a', 'pcm_s16le',
        musicPath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'music generation failed: ${gen.stderr}');
      // 3s of video, its own sound muted, music with BOTH fades.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        audio: AudioSettings(
          musicPath: musicPath,
          musicName: 'music.wav',
          originalMuted: true,
          musicFadeIn: true,
          musicFadeOut: true,
        ),
        clips: [sampleClip('one', samplePath, 0, 3)],
      );
      final outputPath = '${dir.path}/export.mp4';
      await exportOk(ffmpeg, project, outputPath);

      // The mean volume of a 0.4s window starting at [start].
      Future<double> windowDb(double start) async {
        final run = await Process.run(ffmpeg, [
          '-ss', '$start',
          '-t', '0.4',
          '-i', outputPath,
          '-af', 'volumedetect',
          '-f', 'null', '-',
        ]);
        final stderr = run.stderr as String;
        final match =
            RegExp(r'mean_volume:\s*(-inf|[-\d.]+)').firstMatch(stderr);
        expect(match, isNotNull,
            reason: 'no mean_volume for window $start: $stderr');
        final text = match!.group(1)!;
        return text == '-inf'
            ? double.negativeInfinity
            : double.parse(text);
      }

      final startDb = await windowDb(0);
      final middleDb = await windowDb(1.3);
      final endDb = await windowDb(2.6);
      // The fade-in window and the fade-out window must both sit
      // clearly below the steady middle.
      expect(startDb, lessThan(middleDb - 4),
          reason: 'start $startDb vs middle $middleDb');
      expect(endDb, lessThan(middleDb - 4),
          reason: 'end $endDb vs middle $middleDb');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // ── Wave 4 (background fill, title animations) ──────────────────

  // Generates a 2-second 640x360 clip whose left half is pure red
  // and right half pure blue (plus a tone), in [dir]. The two hard
  // colours make fill behaviour measurable: a blurred surround
  // BLENDS them, a fitted foreground keeps them separate.
  Future<String> makeHalves(String ffmpeg, Directory dir) async {
    final halvesPath = '${dir.path}/halves.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i', 'color=c=red:size=320x360:duration=2:rate=30',
      '-f', 'lavfi', '-i', 'color=c=blue:size=320x360:duration=2:rate=30',
      '-f', 'lavfi', '-i', 'sine=frequency=440:duration=2',
      '-filter_complex', '[0][1]hstack[v]',
      '-map', '[v]', '-map', '2:a',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      halvesPath,
    ]);
    expect(gen.exitCode, 0,
        reason: 'halves generation failed: ${gen.stderr}');
    return halvesPath;
  }

  // Generates a 3-second plain black 640x360 clip (plus a tone) —
  // the dark stage the title-animation proofs perform on.
  Future<String> makeBlack(String ffmpeg, Directory dir) async {
    final blackPath = '${dir.path}/black.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i', 'color=c=black:size=640x360:duration=3:rate=30',
      '-f', 'lavfi', '-i', 'sine=frequency=440:duration=3',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      blackPath,
    ]);
    expect(gen.exitCode, 0,
        reason: 'black generation failed: ${gen.stderr}');
    return blackPath;
  }

  // One clip over the first [seconds] of the file at [path]
  // (640x360, with audio — the wave-4 sample shape).
  Clip wave4Clip(String id, String path, int seconds) {
    return Clip(
      id: id,
      sourcePath: path,
      fileName: 'sample.mp4',
      sourceDuration: Duration(seconds: seconds),
      trimStart: Duration.zero,
      trimEnd: Duration(seconds: seconds),
      sourceWidth: 640,
      sourceHeight: 360,
    );
  }

  // Extracts the frame of [video] at [t] seconds as raw RGB bytes
  // (720x1280 — every wave-4 export here is 720p portrait).
  Future<List<int>> frameAt(String ffmpeg, String video, double t) async {
    final run = await Process.run(
      ffmpeg,
      [
        '-i', video,
        '-ss', '$t',
        '-frames:v', '1',
        '-f', 'rawvideo', '-pix_fmt', 'rgb24',
        '-',
      ],
      stdoutEncoding: null,
    );
    final bytes = run.stdout as List<int>;
    expect(bytes.length, 720 * 1280 * 3);
    return bytes;
  }

  // The (red, green, blue) of one pixel in a 720-wide raw frame.
  (int, int, int) pixelAt(List<int> bytes, int x, int y) {
    final at = (y * 720 + x) * 3;
    return (bytes[at], bytes[at + 1], bytes[at + 2]);
  }

  test(
    'wave 4: blur background blends the surround, foreground stays sharp',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_w4blur_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final halvesPath = await makeHalves(ffmpeg, dir);

      // The landscape halves clip on the tall 720x1280 canvas,
      // with the blur background.
      Project project(BackgroundSettings background) => Project(
            canvas: CanvasPreset.portrait916,
            quality: ExportQuality.p720,
            background: background,
            clips: [wave4Clip('one', halvesPath, 2)],
          );
      final blurPath = '${dir.path}/blur.mp4';
      await exportOk(
        ffmpeg,
        project(const BackgroundSettings(fill: BackgroundFill.blur)),
        blurPath,
      );
      // Canvas-sized, full length.
      final (w, h, duration) = await probeDims(ffprobe, blurPath);
      expect((w, h), (720, 1280));
      expect(duration, closeTo(2.0, 0.3));

      final frame = await frameAt(ffmpeg, blurPath, 1.0);
      // The surround's centre (above the fitted picture) is a
      // true red-blue BLEND — both channels clearly present.
      final (bgR, _, bgB) = pixelAt(frame, 360, 100);
      expect(bgR, greaterThan(60),
          reason: 'surround centre red was $bgR');
      expect(bgB, greaterThan(60),
          reason: 'surround centre blue was $bgB');
      // The surround's left is still red-dominant (the blur fades
      // across the boundary, it does not average the whole frame).
      final (leftR, _, leftB) = pixelAt(frame, 60, 100);
      expect(leftR, greaterThan(200));
      expect(leftB, lessThan(60));
      // The fitted foreground is SHARP: its halves are pure, and
      // the boundary between them is abrupt (one step, not a fade).
      final (fgLR, _, fgLB) = pixelAt(frame, 100, 640);
      expect(fgLR, greaterThan(200));
      expect(fgLB, lessThan(60));
      final (fgRR, _, fgRB) = pixelAt(frame, 620, 640);
      expect(fgRB, greaterThan(200));
      expect(fgRR, lessThan(60));
      final (justLeftR, _, justLeftB) = pixelAt(frame, 350, 640);
      final (justRightR, _, justRightB) = pixelAt(frame, 370, 640);
      expect(justLeftR, greaterThan(200));
      expect(justLeftB, lessThan(60));
      expect(justRightB, greaterThan(200));
      expect(justRightR, lessThan(60));

      // Control: the SAME project with the black background has a
      // near-black surround centre — the blend above is the blur
      // fill's doing, not the source's.
      final blackPath = '${dir.path}/blackbg.mp4';
      await exportOk(
        ffmpeg,
        project(const BackgroundSettings()),
        blackPath,
      );
      final blackFrame = await frameAt(ffmpeg, blackPath, 1.0);
      final (kbR, _, kbB) = pixelAt(blackFrame, 360, 100);
      expect(kbR, lessThan(30));
      expect(kbB, lessThan(30));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'wave 4: colour background pads with the swatch colour',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_w4col_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final halvesPath = await makeHalves(ffmpeg, dir);
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        background: const BackgroundSettings(
          fill: BackgroundFill.colour,
          colour: BackgroundColour.yellow,
        ),
        clips: [wave4Clip('one', halvesPath, 2)],
      );
      final outputPath = '${dir.path}/colour.mp4';
      await exportOk(ffmpeg, project, outputPath);
      final (w, h, _) = await probeDims(ffprobe, outputPath);
      expect((w, h), (720, 1280));
      // A pad pixel above the fitted picture reads as the yellow
      // swatch (255, 235, 59), within codec tolerance.
      final frame = await frameAt(ffmpeg, outputPath, 1.0);
      final (r, g, b) = pixelAt(frame, 360, 100);
      expect(r, greaterThan(230), reason: 'pad red was $r');
      expect(g, greaterThan(200), reason: 'pad green was $g');
      expect(b, lessThan(110), reason: 'pad blue was $b');
      // And the fitted picture itself is untouched by the fill.
      final (fgR, _, fgB) = pixelAt(frame, 100, 640);
      expect(fgR, greaterThan(200));
      expect(fgB, lessThan(60));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'wave 4: fade title ramps in over the entrance, then stays full',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_w4fade_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final blackPath = await makeBlack(ffmpeg, dir);
      // A white title through the app's own renderer.
      final titlePath = await TitlePngRenderer().render(
        settings: const TitleSettings(text: 'HELLO'),
        exportWidth: 720,
        outputPath: '${dir.path}/title.png',
      );
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [wave4Clip('one', blackPath, 3)],
      );
      final outputPath = '${dir.path}/fade.mp4';
      await exportOk(
        ffmpeg,
        project,
        outputPath,
        title: TitleOverlay(
          pngPath: titlePath,
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          animation: TitleAnimation.fade,
        ),
      );

      // The brightest pixel in the title band (the rows the top
      // title occupies) at [t]: the title's white, scaled by the
      // fade's alpha at that moment.
      Future<int> bandMax(double t) async {
        final frame = await frameAt(ffmpeg, outputPath, t);
        var max = 0;
        for (var y = 40; y < 220; y++) {
          for (var x = 0; x < 720; x++) {
            final v = frame[(y * 720 + x) * 3];
            if (v > max) max = v;
          }
        }
        return max;
      }

      // Early in the 0.6s entrance the title is a ghost (alpha
      // ~0.25 at 0.15s → white at ~64); halfway it is mid-fade;
      // after the entrance it is full white.
      final early = await bandMax(0.15);
      final mid = await bandMax(0.3);
      final full = await bandMax(1.0);
      expect(early, lessThan(110), reason: 'band max at 0.15s was $early');
      expect(mid, inInclusiveRange(90, 190),
          reason: 'band max at 0.3s was $mid');
      expect(full, greaterThan(200),
          reason: 'band max at 1.0s was $full');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'wave 4: rise title starts below its place and lands on it',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_w4rise_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final blackPath = await makeBlack(ffmpeg, dir);
      final titlePath = await TitlePngRenderer().render(
        settings: const TitleSettings(text: 'HELLO'),
        exportWidth: 720,
        outputPath: '${dir.path}/title.png',
      );
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [wave4Clip('one', blackPath, 3)],
      );
      final outputPath = '${dir.path}/rise.mp4';
      await exportOk(
        ffmpeg,
        project,
        outputPath,
        title: TitleOverlay(
          pngPath: titlePath,
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          animation: TitleAnimation.rise,
        ),
      );

      // Counts clearly-lit pixels in rows [y0]–[y1] at [t]. The
      // resting band is where the top title ends up (top ≈ 77);
      // the start band sits ~100px lower, where the rise begins.
      Future<int> litIn(double t, int y0, int y1, int threshold) async {
        final frame = await frameAt(ffmpeg, outputPath, t);
        var lit = 0;
        for (var y = y0; y < y1; y++) {
          for (var x = 0; x < 720; x++) {
            if (frame[(y * 720 + x) * 3] > threshold) lit++;
          }
        }
        return lit;
      }

      // At 0.1s the title is still travelling (and faint — the
      // rise fades in too): lit pixels live in the START band,
      // none in the resting band. (A low threshold: at 0.1s the
      // fade has only reached ~1/6 strength.)
      expect(await litIn(0.1, 190, 280, 25), greaterThan(150));
      expect(await litIn(0.1, 70, 150, 25), 0);
      // At 1s the title rests, fully lit, in the resting band —
      // and the start band is empty again.
      expect(await litIn(1.0, 70, 150, 200), greaterThan(200));
      expect(await litIn(1.0, 190, 280, 25), 0);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'wave 4: typewriter title grows character by character',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_w4tw_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final blackPath = await makeBlack(ffmpeg, dir);
      // The title and its prefix PNGs, drawn exactly the way the
      // export flow draws them: one render per growing prefix.
      const settings = TitleSettings(text: 'ABCD');
      final prefixes = settings.typewriterPrefixes;
      expect(prefixes, ['A', 'AB', 'ABC', 'ABCD']);
      final paths = <String>[];
      for (var k = 0; k < prefixes.length; k++) {
        paths.add(await TitlePngRenderer().render(
          settings: settings.copyWith(text: prefixes[k]),
          exportWidth: 720,
          outputPath: '${dir.path}/tw$k.png',
        ));
      }
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [wave4Clip('one', blackPath, 3)],
      );
      final outputPath = '${dir.path}/typewriter.mp4';
      await exportOk(
        ffmpeg,
        project,
        outputPath,
        title: TitleOverlay(
          pngPath: paths.last,
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          animation: TitleAnimation.typewriter,
          prefixPngPaths: paths,
          typewriterStep: settings.typewriterStep,
        ),
      );

      // Lit pixels in the title band at [t]: the visible title's
      // ink. Each step (90ms) adds a character, so the count must
      // grow step by step and settle at the full title.
      Future<int> bandInk(double t) async {
        final frame = await frameAt(ffmpeg, outputPath, t);
        var lit = 0;
        for (var y = 40; y < 220; y++) {
          for (var x = 0; x < 720; x++) {
            if (frame[(y * 720 + x) * 3] > 100) lit++;
          }
        }
        return lit;
      }

      final firstChar = await bandInk(0.05); // only 'A' (step 1)
      final threeChars = await bandInk(0.22); // 'ABC' (step 3)
      final fullTitle = await bandInk(1.0); // 'ABCD', settled
      expect(firstChar, greaterThan(50),
          reason: 'first character ink was $firstChar');
      expect(threeChars, greaterThan(firstChar + 50),
          reason: 'three chars $threeChars vs one $firstChar');
      expect(fullTitle, greaterThan(threeChars + 50),
          reason: 'full $fullTitle vs three $threeChars');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // ── Wave 5 (ducking, envelope, loudness) ───────────────────────

  // The mean volume (dB) of the window of [path] starting at
  // [start] for [length] seconds, optionally through a bandpass at
  // [bandHz] first — the bandpass isolates one tone of a mix, so a
  // proof can measure the MUSIC inside a finished export while the
  // clips' own tone is also playing.
  Future<double> windowMeanDb(
    String ffmpeg,
    String path,
    double start,
    double length, {
    int? bandHz,
  }) async {
    final band =
        bandHz == null ? '' : 'bandpass=f=$bandHz:width_type=h:w=400,';
    final run = await Process.run(ffmpeg, [
      '-ss', '$start',
      '-t', '$length',
      '-i', path,
      '-af', '${band}volumedetect',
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

  // The integrated loudness (LUFS) of [path], measured by
  // loudnorm's own analysis printout — the same instrument the
  // export's loudnorm statement is aimed with.
  Future<double> integratedLufs(String ffmpeg, String path) async {
    final run = await Process.run(ffmpeg, [
      '-i', path,
      '-af', 'loudnorm=print_format=json',
      '-f', 'null', '-',
    ]);
    final stderr = run.stderr as String;
    final match = RegExp(r'"input_i"\s*:\s*"([-\d.]+)"').firstMatch(stderr);
    expect(match, isNotNull,
        reason: 'no input_i for $path: $stderr');
    return double.parse(match!.group(1)!);
  }

  // Generates an 8-second 320x240 clip whose sound is a "voice":
  // silence for 2s, a loud 300 Hz tone for 3s, silence for 3s.
  Future<String> makeVoiceClip(String ffmpeg, Directory dir) async {
    // The voice track first (three concatenated spans).
    final voiceWav = '${dir.path}/voice.wav';
    final genWav = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i', 'aevalsrc=0:d=2:s=48000',
      '-f', 'lavfi', '-i', 'sine=frequency=300:duration=3:sample_rate=48000',
      '-f', 'lavfi', '-i', 'aevalsrc=0:d=3:s=48000',
      '-filter_complex',
      '[1:a]volume=0.8[t];[0:a][t][2:a]concat=n=3:v=0:a=1[voice]',
      '-map', '[voice]',
      '-c:a', 'pcm_s16le',
      voiceWav,
    ]);
    expect(genWav.exitCode, 0,
        reason: 'voice wav failed: ${genWav.stderr}');
    // Then the video file carrying it.
    final voicePath = '${dir.path}/voice.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i', 'testsrc2=duration=8:size=320x240:rate=30',
      '-i', voiceWav,
      '-map', '0:v', '-map', '1:a',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      voicePath,
    ]);
    expect(gen.exitCode, 0,
        reason: 'voice clip failed: ${gen.stderr}');
    return voicePath;
  }

  // One clip over the whole 8 seconds of the voice file.
  Clip voiceClip(String path) {
    return Clip(
      id: 'voice',
      sourcePath: path,
      fileName: 'voice.mp4',
      sourceDuration: const Duration(seconds: 8),
      trimStart: Duration.zero,
      trimEnd: const Duration(seconds: 8),
      sourceWidth: 320,
      sourceHeight: 240,
    );
  }

  test(
    'wave 5: ducking dips the music under the voice, then recovers',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_w5duck_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final voicePath = await makeVoiceClip(ffmpeg, dir);
      // The music: a steady 2000 Hz tone — far from the voice's
      // 300 Hz, so the bandpass can measure the music alone inside
      // the finished mix.
      final musicPath = '${dir.path}/music.wav';
      final genMusic = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'sine=frequency=2000:duration=8',
        '-c:a', 'pcm_s16le',
        musicPath,
      ]);
      expect(genMusic.exitCode, 0,
          reason: 'music generation failed: ${genMusic.stderr}');

      Project project(DuckingStrength ducking) => Project(
            canvas: CanvasPreset.original,
            quality: ExportQuality.p720,
            audio: AudioSettings(
              musicPath: musicPath,
              musicName: 'music.wav',
              musicVolume: 1,
              ducking: ducking,
            ),
            clips: [voiceClip(voicePath)],
          );

      // Control export, ducking off: the music (bandpassed at
      // 2000 Hz) must hold the SAME level under the voice as in
      // the silent span.
      final offPath = '${dir.path}/off.mp4';
      await exportOk(ffmpeg, project(DuckingStrength.off), offPath);
      final offSilence = await windowMeanDb(ffmpeg, offPath, 0.5, 1,
          bandHz: 2000);
      final offVoice = await windowMeanDb(ffmpeg, offPath, 3, 1,
          bandHz: 2000);
      expect(offVoice, closeTo(offSilence, 1.5),
          reason: 'unducked music moved: $offSilence -> $offVoice');

      // Ducking medium: under the voice the music must sit clearly
      // BELOW its silent-span level (the hand proof measured about
      // 14.5 dB for these parameters; AAC + the mix cost a little,
      // so the bar is 6 dB), and after the voice it must be back.
      final onPath = '${dir.path}/on.mp4';
      await exportOk(ffmpeg, project(DuckingStrength.medium), onPath);
      final onSilence = await windowMeanDb(ffmpeg, onPath, 0.5, 1,
          bandHz: 2000);
      final onVoice = await windowMeanDb(ffmpeg, onPath, 3, 1,
          bandHz: 2000);
      final onAfter = await windowMeanDb(ffmpeg, onPath, 6.5, 1,
          bandHz: 2000);
      expect(onVoice, lessThan(onSilence - 6),
          reason: 'ducked music: silence $onSilence, voice $onVoice');
      expect(onAfter, closeTo(onSilence, 2),
          reason: 'music did not recover: $onSilence -> $onAfter');
      // And the dip is the compressor's doing, not the export's:
      // the unducked voice window sits well above the ducked one.
      expect(onVoice, lessThan(offVoice - 4),
          reason: 'ducked $onVoice vs unducked $offVoice');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'wave 5: envelope moves the music level through its points',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_w5env_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final voicePath = await makeVoiceClip(ffmpeg, dir);
      // A steady music tone; the clip's own sound is MUTED, so the
      // export's audio is the music alone and its level can be
      // measured directly.
      final musicPath = '${dir.path}/music.wav';
      final genMusic = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'sine=frequency=1000:duration=8',
        '-c:a', 'pcm_s16le',
        musicPath,
      ]);
      expect(genMusic.exitCode, 0,
          reason: 'music generation failed: ${genMusic.stderr}');

      // Points: full at 0s, dipped to a quarter at 3s, full again
      // at 6s (the shape the hand proof measured).
      final project = Project(
        canvas: CanvasPreset.original,
        quality: ExportQuality.p720,
        audio: AudioSettings(
          musicPath: musicPath,
          musicName: 'music.wav',
          originalMuted: true,
          envelope: const [
            EnvelopePoint(at: Duration.zero, level: 1),
            EnvelopePoint(at: Duration(seconds: 3), level: 0.25),
            EnvelopePoint(at: Duration(seconds: 6), level: 1),
          ],
        ),
        clips: [voiceClip(voicePath)],
      );
      final outputPath = '${dir.path}/export.mp4';
      await exportOk(ffmpeg, project, outputPath);

      final startDb = await windowMeanDb(ffmpeg, outputPath, 0.25, 0.5);
      final dipDb = await windowMeanDb(ffmpeg, outputPath, 2.75, 0.5);
      final midDb = await windowMeanDb(ffmpeg, outputPath, 4.5, 0.5);
      final endDb = await windowMeanDb(ffmpeg, outputPath, 7, 0.5);
      // The dip window straddles the 0.25 point: about -11 dB
      // against the start in the hand proof; the bar is 8.
      expect(dipDb, lessThan(startDb - 8),
          reason: 'envelope dip: start $startDb, dip $dipDb');
      // Halfway back up the line (level ~0.69): clearly above the
      // dip, clearly below the start.
      expect(midDb, greaterThan(dipDb + 3),
          reason: 'envelope middle: dip $dipDb, mid $midDb');
      expect(midDb, lessThan(startDb - 1.5),
          reason: 'envelope middle: start $startDb, mid $midDb');
      // After the last point the level is back at the start's.
      expect(endDb, closeTo(startDb, 1.5),
          reason: 'envelope recovery: start $startDb, end $endDb');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'wave 5: loudness even-out lands quiet and loud exports at -14',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_w5loud_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      // A 6-second clip whose tone sits at the given volume.
      Future<String> toneClip(String name, double volume) async {
        final path = '${dir.path}/$name.mp4';
        final gen = await Process.run(ffmpeg, [
          '-y',
          '-f', 'lavfi', '-i', 'testsrc2=duration=6:size=320x240:rate=30',
          '-f', 'lavfi', '-i', 'sine=frequency=440:duration=6',
          '-filter_complex', '[1:a]volume=$volume[a]',
          '-map', '0:v', '-map', '[a]',
          '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
          '-c:a', 'aac', '-shortest',
          path,
        ]);
        expect(gen.exitCode, 0,
            reason: 'tone clip $name failed: ${gen.stderr}');
        return path;
      }

      Project project(String path, {required bool loud}) => Project(
            canvas: CanvasPreset.original,
            quality: ExportQuality.p720,
            evenOutLoudness: loud,
            clips: [
              Clip(
                id: 'tone',
                sourcePath: path,
                fileName: 'tone.mp4',
                sourceDuration: const Duration(seconds: 6),
                trimStart: Duration.zero,
                trimEnd: const Duration(seconds: 6),
                sourceWidth: 320,
                sourceHeight: 240,
              ),
            ],
          );

      final quietPath = await toneClip('quiet', 0.02);
      final loudPath = await toneClip('loud', 0.9);

      // Control: the quiet clip exported WITHOUT the even-out
      // stays quiet (well under the target) — the loudnorm
      // statement is what does the lifting below.
      final controlPath = '${dir.path}/control.mp4';
      await exportOk(ffmpeg, project(quietPath, loud: false), controlPath);
      final controlLufs = await integratedLufs(ffmpeg, controlPath);
      expect(controlLufs, lessThan(-30),
          reason: 'control loudness was $controlLufs LUFS');

      // Both extremes, evened out: each lands near -14 LUFS (the
      // hand proof put both within 0.1 LU; AAC costs a little, so
      // the bar is 1.5 LU).
      final quietOut = '${dir.path}/quiet_out.mp4';
      await exportOk(ffmpeg, project(quietPath, loud: true), quietOut);
      final quietLufs = await integratedLufs(ffmpeg, quietOut);
      expect(quietLufs, closeTo(-14, 1.5),
          reason: 'quiet export landed at $quietLufs LUFS');

      final loudOut = '${dir.path}/loud_out.mp4';
      await exportOk(ffmpeg, project(loudPath, loud: true), loudOut);
      final loudLufs = await integratedLufs(ffmpeg, loudOut);
      expect(loudLufs, closeTo(-14, 1.5),
          reason: 'loud export landed at $loudLufs LUFS');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'character lifts the black point and adds grain, dose by dose',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }

      final dir = await Directory.systemTemp.createTemp('editor_char_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      // The test picture: a 1280x720 frame, left half pure black,
      // right half flat mid-grey — the frame the Character mapping
      // was designed against.
      final framePath = '${dir.path}/frame.png';
      final genFrame = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'color=c=black:size=640x720',
        '-f', 'lavfi', '-i', 'color=c=0x808080:size=640x720',
        '-filter_complex', 'hstack=inputs=2',
        '-frames:v', '1',
        framePath,
      ]);
      expect(genFrame.exitCode, 0,
          reason: 'frame generation failed: ${genFrame.stderr}');
      // A one-second silent video of that frame.
      final srcPath = '${dir.path}/src.mp4';
      final genSrc = await Process.run(ffmpeg, [
        '-y', '-loop', '1', '-t', '1', '-i', framePath,
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        srcPath,
      ]);
      expect(genSrc.exitCode, 0,
          reason: 'source generation failed: ${genSrc.stderr}');

      // Exports the still at one Character dose and reads back a
      // frame as raw RGB.
      Future<List<int>> exportFrame(double dose) async {
        final outPath = '${dir.path}/out_$dose.mp4';
        final project = Project(
          canvas: CanvasPreset.landscape169,
          quality: ExportQuality.p720,
          clips: [
            Clip(
              id: 'still',
              sourcePath: srcPath,
              fileName: 'src.mp4',
              sourceDuration: const Duration(seconds: 1),
              trimStart: Duration.zero,
              trimEnd: const Duration(seconds: 1),
              sourceWidth: 1280,
              sourceHeight: 720,
              hasAudio: false,
            ),
          ],
          filter: FilterSettings(character: dose),
        );
        final args = FfmpegCommandBuilder()
            .build(project: project, outputPath: outPath);
        final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
            .run(args, outputPath: outPath);
        expect(result.success, isTrue,
            reason: 'export at dose $dose failed: ${result.errorMessage}');
        final run = await Process.run(
          ffmpeg,
          [
            '-v', 'error', '-ss', '0.5', '-i', outPath,
            '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-',
          ],
          stdoutEncoding: null,
        );
        final bytes = run.stdout as List<int>;
        expect(bytes.length, 1280 * 720 * 3);
        return bytes;
      }

      // The mean red over a rectangle (the frame is grey, so any
      // channel tells the same story).
      double rectMean(List<int> bytes, int x0, int x1, int y0, int y1) {
        var total = 0, count = 0;
        for (var y = y0; y < y1; y += 3) {
          for (var x = x0; x < x1; x += 3) {
            total += bytes[(y * 1280 + x) * 3];
            count++;
          }
        }
        return total / count;
      }

      // The spread (standard deviation) of red over a rectangle:
      // flat at 0 on a flat patch, growing with the grain.
      double rectStd(List<int> bytes, int x0, int x1, int y0, int y1) {
        final mean = rectMean(bytes, x0, x1, y0, y1);
        var total = 0.0, count = 0;
        for (var y = y0; y < y1; y += 3) {
          for (var x = x0; x < x1; x += 3) {
            final d = bytes[(y * 1280 + x) * 3] - mean;
            total += d * d;
            count++;
          }
        }
        return sqrt(total / count);
      }

      final f0 = await exportFrame(0);
      final fHalf = await exportFrame(0.5);
      final fFull = await exportFrame(1);

      // The black half (x 100–540) rises with the dose: ~0 at 0,
      // ~13 at half, ~31 at full (the design measurements).
      final black0 = rectMean(f0, 100, 540, 100, 620);
      final blackHalf = rectMean(fHalf, 100, 540, 100, 620);
      final blackFull = rectMean(fFull, 100, 540, 100, 620);
      expect(black0, lessThan(3), reason: 'dose 0 black: $black0');
      expect(blackHalf, inInclusiveRange(7, 22),
          reason: 'dose 0.5 black: $blackHalf');
      expect(blackFull, inInclusiveRange(22, 42),
          reason: 'dose 1 black: $blackFull');
      expect(blackFull, greaterThan(blackHalf));

      // The grey half (x 740–1180) is FLAT at dose 0 and grainy
      // at full dose: its pixel spread grows from ~0 to ~13.
      final grain0 = rectStd(f0, 740, 1180, 100, 620);
      final grainHalf = rectStd(fHalf, 740, 1180, 100, 620);
      final grainFull = rectStd(fFull, 740, 1180, 100, 620);
      expect(grain0, lessThan(2), reason: 'dose 0 grain: $grain0');
      expect(grainHalf, greaterThan(1.5),
          reason: 'dose 0.5 grain: $grainHalf');
      expect(grainFull, greaterThan(6),
          reason: 'dose 1 grain: $grainFull');
      expect(grainFull, greaterThan(grainHalf));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'hero time export: exact length and the piecewise marker map',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }

      final dir = await Directory.systemTemp.createTemp('editor_hero_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      // The moving-marker source: a wide black field with white
      // bars 30px wide, centres at 1005 + 200k, slid past a
      // 1280-wide window at 45 px/s — so a bar's centre in the
      // window at source time t is 1005 + 200k − 45t, and the
      // piecewise speed map can be checked exactly. The bars
      // must cover the whole stretch the window slides over —
      // including the image's left edge (negative k: centres
      // 5–805), or the early window positions the map predicts
      // bars at would simply be empty field.
      final boxes = [
        for (var k = -5; k < 20; k++)
          'drawbox=x=${990 + 200 * k}:y=0:w=30:h=720'
              ':color=white:t=fill',
      ].join(',');
      final stripesPath = '${dir.path}/stripes.png';
      final genStripes = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'color=c=black:size=4880x720',
        '-vf', boxes,
        '-frames:v', '1',
        stripesPath,
      ]);
      expect(genStripes.exitCode, 0,
          reason: 'stripes failed: ${genStripes.stderr}');
      final srcPath = '${dir.path}/src.mp4';
      final genSrc = await Process.run(ffmpeg, [
        '-y', '-framerate', '30', '-loop', '1', '-t', '6.5',
        '-i', stripesPath,
        '-f', 'lavfi', '-i', 'sine=frequency=440:duration=6.5',
        '-vf', "crop=1280:720:x='45*t':y=0",
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac',
        srcPath,
      ]);
      expect(genSrc.exitCode, 0,
          reason: 'source failed: ${genSrc.stderr}');
      final info = await const FfprobeMediaProbe(ffprobePath: ffprobe)
          .probe(srcPath);
      expect(info.width, 1280);
      expect(info.hasAudio, isTrue);

      // The finished file's length in seconds.
      Future<double> durationOf(String path) async {
        final run = await Process.run(ffprobe, [
          '-v', 'error',
          '-show_entries', 'format=duration',
          '-of', 'csv=p=0',
          path,
        ]);
        return double.parse((run.stdout as String).trim());
      }

      // Exports one curve over the source's first 6 seconds.
      Future<String> exportCurve(
          SpeedCurve curve, bool hasAudio, String name) async {
        final outPath = '${dir.path}/$name.mp4';
        final project = Project(
          canvas: CanvasPreset.portrait916,
          quality: ExportQuality.p720,
          clips: [
            Clip(
              id: 'c',
              sourcePath: srcPath,
              fileName: 'src.mp4',
              sourceDuration: info.duration,
              trimStart: Duration.zero,
              trimEnd: const Duration(seconds: 6),
              sourceWidth: 1280,
              sourceHeight: 720,
              hasAudio: hasAudio,
              speedCurve: curve,
            ),
          ],
        );
        final args = FfmpegCommandBuilder()
            .build(project: project, outputPath: outPath);
        final result = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
            .run(args, outputPath: outPath);
        expect(result.success, isTrue,
            reason: '$name export failed: ${result.errorMessage}');
        return outPath;
      }

      // The white bars' centres in one exported frame, mapped
      // back into source-window coordinates. The export is
      // 720x1280 with the picture band at y 437–842; columns are
      // scanned over y 480–800, and export x scales to window x
      // by 1280/720.
      Future<List<double>> barCentres(String video, double t) async {
        final run = await Process.run(
          ffmpeg,
          [
            '-v', 'error', '-ss', '$t', '-i', video,
            '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-',
          ],
          stdoutEncoding: null,
        );
        final bytes = run.stdout as List<int>;
        expect(bytes.length, 720 * 1280 * 3);
        // Column brightness: mean red over the sampled rows.
        final bright = List<bool>.filled(720, false);
        for (var x = 0; x < 720; x++) {
          var total = 0, count = 0;
          for (var y = 480; y < 800; y += 8) {
            total += bytes[(y * 720 + x) * 3];
            count++;
          }
          bright[x] = total / count > 100;
        }
        // Consecutive bright columns form one bar; its centre,
        // mapped back to window coordinates.
        final centres = <double>[];
        var x = 0;
        while (x < 720) {
          if (!bright[x]) {
            x++;
            continue;
          }
          final start = x;
          while (x < 720 && bright[x]) {
            x++;
          }
          centres.add((start + x - 1) / 2 * 1280 / 720);
        }
        return centres;
      }

      // ── Hero Time (with audio): 2x / 0.5x / 2x thirds ──
      final heroPath = await exportCurve(SpeedCurve.heroTime, true, 'hero');
      // The pieces sum to the window: the export is 6s long.
      expect(await durationOf(heroPath), closeTo(6.0, 0.25));
      // The marker map: output 0.5s is source 1.0s, output 3.0s
      // is source 3.0s, output 5.5s is source 5.0s — the fast /
      // slow / fast shape, NOT any constant speed (a constant 1x
      // would put the first frame's bars 22px further right, a
      // constant 2x the middle frame's bars somewhere else
      // entirely).
      final expected = <double, List<double>>{
        0.5: [160, 360, 560, 760, 960, 1160],
        3.0: [70, 270, 470, 670, 870, 1070, 1270],
        5.5: [180, 380, 580, 780, 980, 1180],
      };
      for (final entry in expected.entries) {
        final measured = await barCentres(heroPath, entry.key);
        expect(measured.length, entry.value.length,
            reason: 'bars at ${entry.key}s: $measured');
        for (final want in entry.value) {
          expect(
            measured.any((m) => (m - want).abs() <= 16),
            isTrue,
            reason: 'no bar near $want at ${entry.key}s: $measured',
          );
        }
      }

      // ── Fast In (silent): the pieces sum to 4.333s ──
      final fastInPath =
          await exportCurve(SpeedCurve.fastIn, false, 'fastin');
      expect(await durationOf(fastInPath), closeTo(4.333, 0.25));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'cut silences end to end: find, cut, export — the gap is gone',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }

      final dir = await Directory.systemTemp.createTemp('editor_silence_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = '${dir.path}/gappy.mp4';
      final outputPath = '${dir.path}/export.mp4';

      // 1. Generate the fixture: 6s of test pattern with a tone
      //    that falls silent from 2.0s to 3.5s (a 1.5s gap).
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'testsrc2=duration=6:size=640x360:rate=30',
        '-f', 'lavfi', '-i', 'sine=frequency=440:duration=6',
        '-af', "volume=0:enable='between(t,2,3.5)'",
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-shortest',
        samplePath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'sample generation failed: ${gen.stderr}');

      // 2. Probe it the way the import flow does.
      final info = await const FfprobeMediaProbe(ffprobePath: ffprobe)
          .probe(samplePath);
      expect(info.hasAudio, isTrue);
      expect(info.duration.inSeconds, closeTo(6, 1));

      // 3. One clip over the whole file, held by a real EditorState.
      final state = EditorState();
      final clip = state.makeClip(
        sourcePath: samplePath,
        fileName: 'gappy.mp4',
        sourceDuration: info.duration,
        sourceWidth: info.width,
        sourceHeight: info.height,
        hasAudio: info.hasAudio,
      );
      state.addClips([clip]);

      // 4. FIND: the real finder must report exactly the one gap.
      //    (AAC smears the edges by ~20 ms; the tolerances allow
      //    for it.)
      final found = await const FfmpegSilenceFinder(ffmpegPath: ffmpeg)
          .find(samplePath, start: Duration.zero, duration: info.duration);
      expect(found.length, 1, reason: 'finder reported: $found');
      expect(found.single.start.inMilliseconds / 1000, closeTo(2.0, 0.15));
      expect(found.single.end.inMilliseconds / 1000, closeTo(3.5, 0.15));

      // 5. CUT: three pieces, the middle one ignored, and the
      //    project's total is the file minus the gap.
      final cut = state.cutSilences(clip.id, found);
      expect(cut.cut, 1);
      expect(cut.tooSmall, 0);
      expect(state.project.clips.length, 3);
      expect(state.project.clips[1].ignored, isTrue);
      expect(state.project.totalDuration.inMilliseconds / 1000,
          closeTo(4.5, 0.15));

      // 6. EXPORT through the app's own builder + runner: the
      //    ignored piece must simply not be in the film.
      final args = FfmpegCommandBuilder()
          .build(project: state.project, outputPath: outputPath);
      final runResult = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
          .run(
        args,
        outputPath: outputPath,
        totalDuration: state.project.totalDuration,
      );
      expect(runResult.success, isTrue,
          reason: 'export failed: ${runResult.errorMessage}');

      // 7. The exported file is ~4.5s long, and the finder —
      //    pointed at the EXPORT — finds no silence of 0.5s or
      //    more left in it.
      final outInfo = await const FfprobeMediaProbe(ffprobePath: ffprobe)
          .probe(outputPath);
      expect(outInfo.duration.inMilliseconds / 1000, closeTo(4.5, 0.3));
      final leftovers = await const FfmpegSilenceFinder(ffmpegPath: ffmpeg)
          .find(outputPath,
              start: Duration.zero, duration: outInfo.duration);
      expect(leftovers, isEmpty,
          reason: 'the export still holds a silence: $leftovers');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'loud moments end to end: measure, pick — the burst is '
    'the moment',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }

      final dir = await Directory.systemTemp.createTemp('editor_moments_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = '${dir.path}/bursty.mp4';

      // 1. Generate the fixture: 12s of test pattern with a
      //    quiet tone throughout (volume 0.01) that jumps forty
      //    times louder between 5s and 7s — one clear burst.
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'testsrc2=duration=12:size=640x360:rate=30',
        '-f', 'lavfi', '-i', 'sine=frequency=440:duration=12',
        '-af', "volume=0.01,volume=40:enable='between(t,5,7)'",
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-shortest',
        samplePath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'sample generation failed: ${gen.stderr}');

      // 2. MEASURE: the real finder hears one value per second
      //    — twelve of them — and the burst's seconds stand far
      //    above the quiet baseline. (AAC smears the burst's
      //    edges into the neighbouring second, so the jump is
      //    asserted at the burst's own seconds, not its edge.)
      final series = await const FfmpegMomentFinder(ffmpegPath: ffmpeg)
          .measure(
        samplePath,
        start: Duration.zero,
        duration: const Duration(seconds: 12),
      );
      expect(series.length, 12, reason: 'series: $series');
      expect(series[5], greaterThan(series[0] + 20),
          reason: 'no burst at second 5: $series');
      expect(series[6], greaterThan(series[0] + 20),
          reason: 'no burst at second 6: $series');

      // 3. PICK: exactly one moment, wrapped around the burst
      //    (its peak is second 5 or 6 — the two burst seconds
      //    measure within a hair of each other), clamped to
      //    the window's end, and far above the usual loudness.
      final moments = findLoudMoments(
        series,
        window: const Duration(seconds: 12),
      );
      expect(moments.length, 1, reason: 'moments: $moments');
      expect(moments.single.start.inSeconds, inInclusiveRange(2, 3));
      expect(moments.single.end, const Duration(seconds: 12));
      expect(moments.single.louderDb, greaterThan(20));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'voice fix Master: a loud peak is capped at the −1 dB '
    'ceiling',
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
      final runner = ProcessFfmpegRunner(ffmpegPath: ffmpeg);
      final builder = FfmpegCommandBuilder();
      // The desktop sound measurer (the sound check's own
      // analyser) reads the exports below.
      const analyser = FfmpegSoundAnalyser(ffmpegPath: ffmpeg);

      // 1. The fixture: a 300 Hz tone that swells smoothly from
      //    voice level (0.1 = −20 dB) over the first half to
      //    near full scale (0.99 = −0.09 dB) for the second — a
      //    quiet voice with one loud peak, the exact shape the
      //    Master preset exists for. The swell is a tanh ramp,
      //    not a step: real voices swell, and a digital step is
      //    a fixture artifact (it also breaks the lavfi graph
      //    parser — an if() expression's commas are graph
      //    syntax). Three more fixture choices, each measured
      //    the hard way: aevalsrc spells the amplitudes exactly
      //    (this ffmpeg's lavfi sine peaks at −18 dB, which
      //    would fake them); the audio is stored as PCM, because
      //    an AAC fixture stage's reconstruction overshoot
      //    (measured +3.4 dB of true peak on a stepped tone)
      //    would make the fixture lie about its own levels; and
      //    the tone is stereo, because a mono source drops 3 dB
      //    in the export chain's stereo upmix (the app's
      //    standing behaviour for mono clips).
      final srcPath = '${dir.path}/loudpeak.mov';
      final fixture = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'testsrc2=size=320x240:rate=10:duration=4',
        '-f', 'lavfi',
        '-i',
        'aevalsrc=(0.1+0.89*(0.5+0.5*tanh((t-2)*6)))*'
            'sin(2*PI*300*t):s=48000:d=4:channel_layout=stereo',
        '-shortest',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'pcm_s16le',
        srcPath,
      ]);
      expect(fixture.exitCode, 0,
          reason: 'fixture failed: ${fixture.stderr}');

      // The one-clip project around the fixture, with a fix.
      Project projectWith(AudioFix fix) => Project(clips: [
            Clip(
              id: 'x',
              sourcePath: srcPath,
              fileName: 'loudpeak.mov',
              sourceDuration: const Duration(seconds: 4),
              trimStart: Duration.zero,
              trimEnd: const Duration(seconds: 4),
              hasAudio: true,
              audioFix: fix,
            ),
          ]);

      // 2. The control: unfixed, the export keeps its hot peak
      //    (measured −0.24 dB true peak when this was written —
      //    the AAC encode even overshoots the fixture's −0.09).
      final plainPath = '${dir.path}/plain.mp4';
      final plainRun = await runner.run(
        builder.build(
          project: projectWith(const AudioFix()),
          outputPath: plainPath,
        ),
        outputPath: plainPath,
      );
      expect(plainRun.success, isTrue,
          reason: 'plain export failed: ${plainRun.errorMessage}');
      final plainLevels = await analyser.analyse(plainPath);
      expect(plainLevels.truePeakDb, greaterThan(-0.7),
          reason: 'the control export should keep its hot peak, '
              'got ${plainLevels.truePeakDb}');

      // 3. With the Master preset, the ceiling itself is exact
      //    — proven on the sound the fix produces, measured
      //    losslessly through the app's own sound-check path
      //    (the measure render is PCM: no codec stands between
      //    the limiter and the measurement). Measured −1.01 dB:
      //    at the ceiling, not crushed under it.
      final masterProject = projectWith(AudioFix.master);
      final measurePath = '${dir.path}/master-measure.wav';
      final measureRun = await runner.run(
        builder.buildAudioMeasure(
          project: masterProject,
          outputPath: measurePath,
        ),
        outputPath: measurePath,
        totalDuration: masterProject.totalDuration,
      );
      expect(measureRun.success, isTrue,
          reason: 'measure render failed: ${measureRun.errorMessage}');
      final cappedLevels = await analyser.analyse(measurePath);
      expect(cappedLevels.truePeakDb, lessThanOrEqualTo(-0.95),
          reason: 'the limiter must cap the peak at its −1 dB '
              'ceiling, got ${cappedLevels.truePeakDb}');
      expect(cappedLevels.truePeakDb, greaterThan(-1.5),
          reason: 'the peak should sit AT the ceiling, not be '
              'crushed far under it, got ${cappedLevels.truePeakDb}');

      // 4. The delivered MP4 tells the same story through its
      //    codec: the AAC encode's reconstruction overshoot
      //    (the same one that pushed the control UP to −0.24)
      //    adds ~0.2 dB back on top of the capped sound —
      //    measured −0.77 dB here. That overshoot is a property
      //    of the delivery codec, not of the fix; the ceiling
      //    above is the fix's own number, and it is exact.
      final masterPath = '${dir.path}/master.mp4';
      final masterRun = await runner.run(
        builder.build(
          project: masterProject,
          outputPath: masterPath,
        ),
        outputPath: masterPath,
      );
      expect(masterRun.success, isTrue,
          reason: 'master export failed: ${masterRun.errorMessage}');
      final masterLevels = await analyser.analyse(masterPath);
      expect(masterLevels.truePeakDb, lessThanOrEqualTo(-0.65),
          reason: 'the exported peak must land under the '
              'ceiling plus the codec\u2019s known overshoot, got '
              '${masterLevels.truePeakDb}');
      expect(masterLevels.truePeakDb, greaterThan(-1.5),
          reason: 'the export should stay near the ceiling, '
              'not be crushed far under it, got '
              '${masterLevels.truePeakDb}');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'measure: a known-level project measures within 2 dB of '
    'its level',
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
      final runner = ProcessFfmpegRunner(ffmpegPath: ffmpeg);
      final builder = FfmpegCommandBuilder();
      const analyser = FfmpegSoundAnalyser(ffmpegPath: ffmpeg);

      // 1. The fixture: a steady 440 Hz tone at amplitude 0.25
      //    in both channels, stored as PCM (the Master test
      //    above tells why: an AAC fixture stage and a mono
      //    source would both move the levels before the check
      //    ever sees them). Its known levels, confirmed on the
      //    raw fixture: peak −12.04 dB; per-channel RMS −15.05
      //    dB; loudness −12.75 LUFS (the two identical channels
      //    sum +3 dB in the loudness measure, and a pure tone
      //    reads ≈0.7 dB under its RMS).
      final srcPath = '${dir.path}/tone440.mov';
      final fixture = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'testsrc2=size=320x240:rate=10:duration=4',
        '-f', 'lavfi',
        '-i',
        'aevalsrc=0.25*sin(2*PI*440*t):s=48000:d=4:'
            'channel_layout=stereo',
        '-shortest',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'pcm_s16le',
        srcPath,
      ]);
      expect(fixture.exitCode, 0,
          reason: 'fixture failed: ${fixture.stderr}');

      // 2. The measure render: the builder's measure command,
      //    run like the panel runs it.
      final project = Project(clips: [
        Clip(
          id: 'x',
          sourcePath: srcPath,
          fileName: 'tone440.mov',
          sourceDuration: const Duration(seconds: 4),
          trimStart: Duration.zero,
          trimEnd: const Duration(seconds: 4),
          hasAudio: true,
        ),
      ]);
      final wavPath = '${dir.path}/measure.wav';
      final measureRun = await runner.run(
        builder.buildAudioMeasure(
          project: project,
          outputPath: wavPath,
        ),
        outputPath: wavPath,
        totalDuration: project.totalDuration,
      );
      expect(measureRun.success, isTrue,
          reason: 'measure render failed: ${measureRun.errorMessage}');

      // 3. The analyser reads the render: loudness within 2 dB
      //    of the fixture's known level, the peak at the tone's
      //    own, and a steady tone's quietest window near its
      //    RMS (windowed troughs read a couple of dB under a
      //    sine's RMS — measured −17.06 through this graph).
      final levels = await analyser.analyse(wavPath);
      expect(levels.integratedLufs, closeTo(-12.75, 2.0),
          reason: 'loudness should land near the tone\u2019s '
              'known level, got ${levels.integratedLufs}');
      expect(levels.truePeakDb, closeTo(-12.04, 1.0),
          reason: 'the peak should be the tone\u2019s own, got '
              '${levels.truePeakDb}');
      expect(levels.quietestDb, closeTo(-15.05, 3.0),
          reason: 'a steady tone\u2019s quietest window sits '
              'near its RMS, got ${levels.quietestDb}');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // ── Wave 10 (bent titles) ─────────────────────────────────────

  test(
    'wave 10: a bent-up title exports with its middle riding '
    'highest',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_w10bend_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final blackPath = await makeBlack(ffmpeg, dir);

      // Exports the black clip with a title drawn at [bend] by
      // the app's own renderer, and returns the output path.
      Future<String> exportWithBend(int bend, String name) async {
        final titlePath = await TitlePngRenderer().render(
          settings: TitleSettings(
            text: 'HELLO',
            size: TitleSize.large,
            bend: bend,
          ),
          exportWidth: 720,
          outputPath: '${dir.path}/title_$name.png',
        );
        final project = Project(
          canvas: CanvasPreset.portrait916,
          quality: ExportQuality.p720,
          clips: [wave4Clip('one', blackPath, 3)],
        );
        final outputPath = '${dir.path}/$name.mp4';
        await exportOk(
          ffmpeg,
          project,
          outputPath,
          title: TitleOverlay(
            pngPath: titlePath,
            position: TitlePosition.top,
            timing: TitleTiming.wholeVideo,
          ),
        );
        return outputPath;
      }

      // The topmost lit row of [video]'s settled frame within
      // the column range [x0, x1): the white title's first ink
      // on the black stage (the band scanned generously — the
      // title rests near the top, its arc inside these rows).
      Future<int> topInk(String video, int x0, int x1) async {
        final frame = await frameAt(ffmpeg, video, 1.0);
        for (var y = 0; y < 500; y++) {
          for (var x = x0; x < x1; x++) {
            if (frame[(y * 720 + x) * 3] > 100) return y;
          }
        }
        return -1;
      }

      // The bent export: the middle third's ink starts HIGHER
      // (a smaller row) than either end's — the rainbow's crown
      // survives the whole export pipeline.
      final bentPath = await exportWithBend(100, 'bent');
      final bentLeft = await topInk(bentPath, 0, 240);
      final bentMid = await topInk(bentPath, 240, 480);
      final bentRight = await topInk(bentPath, 480, 720);
      expect(bentMid, greaterThanOrEqualTo(0),
          reason: 'the bent title carries ink in the middle');
      expect(bentMid, lessThan(bentLeft - 5),
          reason: 'bent middle top $bentMid vs left top $bentLeft');
      expect(bentMid, lessThan(bentRight - 5),
          reason: 'bent middle top $bentMid vs right top $bentRight');

      // Control: the SAME title straight — all three thirds
      // start on the same row (one flat line of letters), so the
      // arc above is the bend's doing, not the stage's.
      final flatPath = await exportWithBend(0, 'flat');
      final flatLeft = await topInk(flatPath, 0, 240);
      final flatMid = await topInk(flatPath, 240, 480);
      final flatRight = await topInk(flatPath, 480, 720);
      expect((flatMid - flatLeft).abs(), lessThanOrEqualTo(3),
          reason: 'flat middle top $flatMid vs left top $flatLeft');
      expect((flatMid - flatRight).abs(), lessThanOrEqualTo(3),
          reason: 'flat middle top $flatMid vs right top $flatRight');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // ── Wave 11 (keyframe motion — named Moves, baked) ────────────

  test(
    'wave 11: a Slide In title travels from the left and settles '
    'centred',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_w11slide_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final blackPath = await makeBlack(ffmpeg, dir);

      // The title with the Slide In move on it, authored the way
      // the Text panel authors it (against the top position and
      // the 3-second whole-video window).
      final track = titleMoveTrack(
        TitleMove.slideInLeft,
        position: TitlePosition.top,
        windowSeconds: 3,
      )!;
      final settings = TitleSettings(
        text: 'HELLO',
        size: TitleSize.large,
        motion: track,
      );
      // Bake the frames exactly the way the export flow bakes
      // them: one render per sampled moment, at its scale.
      final step = motionSampleStep(3);
      final count = motionSampleCount(3);
      final frames = <OverlayMotionFrame>[];
      for (var k = 0; k < count; k++) {
        final sample = track.sample(k * step);
        final path = await TitlePngRenderer().render(
          settings: settings,
          exportWidth: 720,
          outputPath: '${dir.path}/mo$k.png',
          scale: sample.scale,
        );
        frames.add(OverlayMotionFrame(
          pngPath: path,
          centerX: sample.x,
          centerY: sample.y,
        ));
      }
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [wave4Clip('one', blackPath, 3)],
      );
      final outputPath = '${dir.path}/slidein.mp4';
      await exportOk(
        ffmpeg,
        project,
        outputPath,
        title: TitleOverlay(
          pngPath: frames.first.pngPath,
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          motionFrames: frames,
          motionStep: const Duration(milliseconds: 100),
        ),
      );

      // The ink centroid's x over the whole frame at [t]: the
      // stage is pure black, so every lit pixel is the title's.
      Future<double> inkCentroidX(double t) async {
        final frame = await frameAt(ffmpeg, outputPath, t);
        var weighted = 0.0;
        var lit = 0;
        for (var y = 0; y < 1280; y++) {
          for (var x = 0; x < 720; x++) {
            if (frame[(y * 720 + x) * 3] > 100) {
              weighted += x;
              lit++;
            }
          }
        }
        expect(lit, greaterThan(50),
            reason: 'the title carries ink at $t');
        return weighted / lit;
      }

      // Mid-slide (0.35s: the easeOut has covered three quarters
      // of the way from off-canvas) the ink sits well LEFT of
      // centre; settled (2s) it sits at the centre.
      final early = await inkCentroidX(0.35);
      final late = await inkCentroidX(2.0);
      expect(early, lessThan(280),
          reason: 'mid-slide centroid was $early');
      expect(late, closeTo(360, 40),
          reason: 'settled centroid was $late');
      expect(late - early, greaterThan(100),
          reason: 'the title travelled: $early → $late');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'wave 11: a Pop In badge grows from small to full size',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_w11pop_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final blackPath = await makeBlack(ffmpeg, dir);

      // The SUBSCRIBE badge with the Pop In move (a badge, not an
      // emoji — the VM's test engine cannot draw colour emoji;
      // the badge proves the same bake).
      final track = stickerMoveTrack(
        StickerMove.popIn,
        position: TitlePosition.bottom,
        windowSeconds: 3,
      )!;
      const sticker = StickerSettings(badge: StickerBadge.subscribe);
      // Bake the frames the export flow's way.
      final step = motionSampleStep(3);
      final count = motionSampleCount(3);
      final frames = <OverlayMotionFrame>[];
      for (var k = 0; k < count; k++) {
        final sample = track.sample(k * step);
        final path = await TitlePngRenderer().renderBadge(
          badge: sticker.badge!,
          size: sticker.size,
          exportWidth: 720,
          outputPath: '${dir.path}/st$k.png',
          scale: sample.scale,
        );
        frames.add(OverlayMotionFrame(
          pngPath: path,
          centerX: sample.x,
          centerY: sample.y,
        ));
      }
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [wave4Clip('one', blackPath, 3)],
      );
      final outputPath = '${dir.path}/popin.mp4';
      await exportOk(
        ffmpeg,
        project,
        outputPath,
        sticker: StickerOverlay(
          pngPath: frames.first.pngPath,
          position: TitlePosition.bottom,
          timing: TitleTiming.wholeVideo,
          motionFrames: frames,
          motionStep: const Duration(milliseconds: 100),
        ),
      );

      // Lit pixels in the whole frame at [t]: the stage is pure
      // black, so every lit pixel is the badge's (its red pill
      // and white words).
      Future<int> inkArea(double t) async {
        final frame = await frameAt(ffmpeg, outputPath, t);
        var lit = 0;
        for (var i = 0; i < frame.length; i += 3) {
          if (frame[i] > 60 || frame[i + 1] > 60 || frame[i + 2] > 60) {
            lit++;
          }
        }
        return lit;
      }

      // The first sample is drawn at scale 0.3 (about a tenth of
      // the settled area); by 1s the badge sits at full size.
      final early = await inkArea(0.05);
      final late = await inkArea(1.0);
      expect(early, greaterThan(100),
          reason: 'the small badge still carries ink: $early');
      expect(late, greaterThan(early * 3),
          reason: 'the badge grew: $early → $late');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // ── Export shelf wave (draft, GIF, audio-only, single clip) ──

  // Runs an already-built argument list through the app's runner
  // and expects success (the shelf builders' twin of exportOk,
  // which only knows build()).
  Future<void> runShelfArgs(
    String ffmpeg,
    List<String> args,
    String outputPath,
    Duration totalDuration,
  ) async {
    final result = await ProcessFfmpegRunner(ffmpegPath: ffmpeg).run(
      args,
      outputPath: outputPath,
      totalDuration: totalDuration,
    );
    expect(result.success, isTrue,
        reason: 'render failed: ${result.errorMessage}');
  }

  test(
    'shelf: draft export measures half the canvas, same length',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_draft_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // Two 2-second clips on the 720p portrait canvas (720x1280):
      // the draft must come out at exactly half — 360x640 — and
      // still last the project's full 4 seconds.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [
          sampleClip('one', samplePath, 0, 2),
          sampleClip('two', samplePath, 1, 3),
        ],
      );
      final outputPath = '${dir.path}/draft.mp4';
      await runShelfArgs(
        ffmpeg,
        FfmpegCommandBuilder().buildDraft(
          project: project,
          outputPath: outputPath,
        ),
        outputPath,
        project.totalDuration,
      );
      final (width, height, duration) = await probeDims(ffprobe, outputPath);
      expect(width, 360);
      expect(height, 640);
      expect(duration, closeTo(4.0, 0.6));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'shelf: GIF export is a real animated GIF with many frames',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_gif_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // One 2-second clip: at 12 fps the GIF must hold about 24
      // frames — an animation, not a poster.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [sampleClip('one', samplePath, 0, 2)],
      );
      final outputPath = '${dir.path}/anim.gif';
      await runShelfArgs(
        ffmpeg,
        FfmpegCommandBuilder().buildGif(
          project: project,
          outputPath: outputPath,
        ),
        outputPath,
        project.totalDuration,
      );

      // The file exists and opens with the GIF signature.
      final file = File(outputPath);
      expect(await file.exists(), isTrue);
      final head = await file.openRead(0, 6).first;
      expect(String.fromCharCodes(head), 'GIF89a');

      // ffprobe counts the frames and reads the GIF's width.
      final probeRun = await Process.run(ffprobe, [
        '-v', 'error',
        '-select_streams', 'v:0',
        '-count_frames',
        '-show_entries', 'stream=width,nb_read_frames',
        '-of', 'json',
        outputPath,
      ]);
      expect(probeRun.exitCode, 0);
      final json =
          jsonDecode(probeRun.stdout as String) as Map<String, dynamic>;
      final stream =
          (json['streams'] as List<dynamic>).first as Map<String, dynamic>;
      // 480 wide, as the GIF stage promises.
      expect(stream['width'], 480);
      // Many frames: 2 seconds at 12 fps is 24 (a couple either
      // way for container rounding) — never a single still.
      final frames = int.parse(stream['nb_read_frames'] as String);
      expect(frames, greaterThan(10),
          reason: 'expected an animation, got $frames frame(s)');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'shelf: audio-only export has sound and NO picture',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_audonly_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // The standard two-clip project (4 seconds of sound): the
      // audio-only file must carry exactly one stream — audio —
      // and last the project's length.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [
          sampleClip('one', samplePath, 0, 2),
          sampleClip('two', samplePath, 1, 3),
        ],
      );
      final outputPath = '${dir.path}/sound.m4a';
      await runShelfArgs(
        ffmpeg,
        FfmpegCommandBuilder().buildAudioOnly(
          project: project,
          outputPath: outputPath,
        ),
        outputPath,
        project.totalDuration,
      );
      // Exactly one stream, and it is audio — no video stream.
      expect(await streamTypes(ffprobe, outputPath), ['audio']);
      // The length is the project's (the sound check's probe
      // shape: the format duration).
      final probeRun = await Process.run(ffprobe, [
        '-v', 'error',
        '-show_entries', 'format=duration',
        '-of', 'json',
        outputPath,
      ]);
      expect(probeRun.exitCode, 0);
      final json =
          jsonDecode(probeRun.stdout as String) as Map<String, dynamic>;
      final duration =
          double.parse((json['format'] as Map<String, dynamic>)['duration']);
      expect(duration, closeTo(4.0, 0.6));
      // And the sound is really there (the sample's tone), not a
      // silent placeholder.
      expect(await meanVolumeDb(ffmpeg, outputPath), greaterThan(-60));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'shelf: single-clip export lasts the clip\u2019s own length',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_oneclip_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final samplePath = await makeSample(ffmpeg, dir);

      // A two-clip project (4 seconds in all); exporting clip
      // "two" alone (1–3s of the sample) must produce a 2-second
      // video on the project's canvas — not the project's 4.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: [
          sampleClip('one', samplePath, 0, 2),
          sampleClip('two', samplePath, 1, 3),
        ],
      );
      final outputPath = '${dir.path}/clip.mp4';
      await runShelfArgs(
        ffmpeg,
        FfmpegCommandBuilder().buildSingleClip(
          project: project,
          clip: project.clips[1],
          outputPath: outputPath,
        ),
        outputPath,
        project.clips[1].effectiveDuration,
      );
      final (width, height, duration) = await probeDims(ffprobe, outputPath);
      expect(width, 720);
      expect(height, 1280);
      expect(duration, closeTo(2.0, 0.4));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // ── Wave 16 (title effects) ─────────────────────────────────

  test(
    'wave 16: a Glow title exports with a halo around the letters',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('editor_w16glow_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final blackPath = await makeBlack(ffmpeg, dir);

      // Exports the black clip with a white title drawn at
      // [effect] by the app's own renderer, and returns the
      // output path.
      Future<String> exportWithEffect(
          TitleEffect effect, String name) async {
        final titlePath = await TitlePngRenderer().render(
          settings: TitleSettings(
            text: 'HELLO',
            size: TitleSize.large,
            effect: effect,
          ),
          exportWidth: 720,
          outputPath: '${dir.path}/title_$name.png',
        );
        final project = Project(
          canvas: CanvasPreset.portrait916,
          quality: ExportQuality.p720,
          clips: [wave4Clip('one', blackPath, 3)],
        );
        final outputPath = '${dir.path}/$name.mp4';
        await exportOk(
          ffmpeg,
          project,
          outputPath,
          title: TitleOverlay(
            pngPath: titlePath,
            position: TitlePosition.top,
            timing: TitleTiming.wholeVideo,
          ),
        );
        return outputPath;
      }

      // Counts [video]'s halo pixels: in the rows just above
      // the title's bright ink (3–6 px over its top edge,
      // across its width), the pixels lit DIMLY — brighter
      // than the black stage, far dimmer than the letters. A
      // glow lays a soft band of them there; a plain title's
      // hard edge leaves the rows black (compression haze
      // aside, which the control below measures).
      Future<int> haloCount(String video) async {
        final frame = await frameAt(ffmpeg, video, 1.0);
        // The bright ink's box: any pixel over 100 in a channel.
        var minX = 720, minY = 1280, maxX = -1;
        for (var y = 0; y < 1280; y++) {
          for (var x = 0; x < 720; x++) {
            final at = (y * 720 + x) * 3;
            if (frame[at] > 100 ||
                frame[at + 1] > 100 ||
                frame[at + 2] > 100) {
              if (x < minX) minX = x;
              if (x > maxX) maxX = x;
              if (y < minY) minY = y;
            }
          }
        }
        expect(maxX, greaterThanOrEqualTo(0),
            reason: 'the title carries ink');
        var count = 0;
        for (var y = minY - 6; y <= minY - 3; y++) {
          for (var x = minX; x <= maxX; x++) {
            final at = (y * 720 + x) * 3;
            // The pixel's brightest channel.
            final brightest = max(
              max(frame[at], frame[at + 1]),
              frame[at + 2],
            );
            if (brightest >= 20 && brightest <= 170) count++;
          }
        }
        return count;
      }

      // The glow export wears its halo through the whole
      // pipeline; the same title with no effect does not.
      final glowHalo = await haloCount(
          await exportWithEffect(TitleEffect.glow, 'glow'));
      final plainHalo = await haloCount(
          await exportWithEffect(TitleEffect.none, 'plain'));
      expect(glowHalo, greaterThan(80),
          reason: 'the halo must surround the exported title');
      expect(plainHalo, lessThan(30),
          reason: 'the plain title has no halo (got $plainHalo)');
      expect(glowHalo, greaterThan(plainHalo * 3),
          reason: 'glow $glowHalo vs plain $plainHalo');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
  test(
    'wave 18: the fix shelf measurably cleans real exports',
    () async {
      const ffmpeg = '/usr/bin/ffmpeg';
      const ffprobe = '/usr/bin/ffprobe';
      if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
        // Nothing to test with on this machine — say so and pass.
        // ignore: avoid_print
        print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('editor_w18fix_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      // Generates one fixture clip (lossless, so the noise and
      // the flicker survive into the exports untouched).
      Future<String> gen(String name, List<String> args) async {
        final path = '${dir.path}/$name';
        final run = await Process.run(ffmpeg, ['-y', ...args, path]);
        expect(run.exitCode, 0,
            reason: '$name generation failed: ${run.stderr}');
        return path;
      }

      // 1. A noisy clip: flat grey + strength-25 temporal noise.
      final noisyPath = await gen('noisy.mp4', [
        '-f', 'lavfi', '-i', 'color=c=gray:s=320x240:r=30:d=3',
        '-vf', 'noise=alls=25:allf=t',
        '-c:v', 'libx264', '-qp', '0', '-pix_fmt', 'yuv420p',
      ]);
      // 2. A dark, flat clip: the tones 30 and 70 only (mean 50).
      final darkPath = await gen('dark.mp4', [
        '-f', 'lavfi', '-i', 'color=c=0x1E1E1E:s=320x240:r=30:d=3',
        '-vf', 'drawbox=x=160:w=160:h=240:color=0x464646:t=fill',
        '-c:v', 'libx264', '-qp', '0', '-pix_fmt', 'yuv420p',
      ]);
      // 3. A flickering clip: frames alternate luma 60 and 180.
      final flickerPath = await gen('flicker.mp4', [
        '-f', 'lavfi', '-i',
        "nullsrc=s=320x240:r=30:d=3,"
            "geq=lum='if(eq(mod(N,2),0),60,180)':cb=128:cr=128",
        '-c:v', 'libx264', '-qp', '0', '-pix_fmt', 'yuv420p',
      ]);

      // One 3-second clip of [path] on the square 720p canvas,
      // carrying [fix] — the exports below differ ONLY in the fix.
      Project oneClip(String path, FixSettings fix) => Project(
            canvas: CanvasPreset.square11,
            quality: ExportQuality.p720,
            fix: fix,
            clips: [
              Clip(
                id: 'one',
                sourcePath: path,
                fileName: path.split('/').last,
                sourceDuration: const Duration(seconds: 3),
                trimStart: Duration.zero,
                trimEnd: const Duration(seconds: 3),
                sourceWidth: 320,
                sourceHeight: 240,
                hasAudio: false,
              ),
            ],
          );

      // Extracts [count] frames of [video] from [t] as raw grey
      // bytes (720x720 — the square canvas), decoded THROUGH the
      // stream (output-side seek): an input-side seek would
      // starve the temporal filters of their history and the
      // measurement would see nothing.
      Future<List<int>> framesGray(
          String video, double t, int count) async {
        final run = await Process.run(
          ffmpeg,
          [
            '-v', 'error',
            '-i', video,
            '-ss', '$t',
            '-frames:v', '$count',
            '-f', 'rawvideo', '-pix_fmt', 'gray',
            '-',
          ],
          stdoutEncoding: null,
        );
        expect(run.exitCode, 0);
        final bytes = run.stdout as List<int>;
        expect(bytes.length, count * 720 * 720);
        return bytes;
      }

      // The mean of one 720x720 grey frame.
      double frameMean(List<int> frame) {
        var total = 0;
        for (final v in frame) {
          total += v;
        }
        return total / frame.length;
      }

      // The mean absolute difference between horizontally
      // neighbouring pixels of one frame: flat picture ~0, noise
      // high — the noise yardstick.
      double neighbourDiff(List<int> frame) {
        var total = 0;
        for (var y = 0; y < 720; y++) {
          final row = y * 720;
          for (var x = 0; x < 719; x++) {
            total += (frame[row + x] - frame[row + x + 1]).abs();
          }
        }
        return total / (720 * 719);
      }

      // — Denoise: a mid-stream frame's neighbour difference must
      // fall clearly at dose 100 vs no fix.
      final noisyRawPath = '${dir.path}/noisy_raw.mp4';
      await exportOk(
          ffmpeg, oneClip(noisyPath, const FixSettings()), noisyRawPath);
      final noisyFixedPath = '${dir.path}/noisy_fixed.mp4';
      await exportOk(ffmpeg, oneClip(noisyPath, const FixSettings(denoise: 100)),
          noisyFixedPath);
      final rawDiff =
          neighbourDiff(await framesGray(noisyRawPath, 1.5, 1));
      final fixedDiff =
          neighbourDiff(await framesGray(noisyFixedPath, 1.5, 1));
      expect(
        fixedDiff,
        lessThan(rawDiff * 0.8),
        reason: 'denoise 100 must visibly smooth the noise: '
            'raw $rawDiff vs fixed $fixedDiff',
      );

      // — Auto light: the dark clip's frame mean must rise from
      // its dark floor toward mid.
      final darkRawPath = '${dir.path}/dark_raw.mp4';
      await exportOk(
          ffmpeg, oneClip(darkPath, const FixSettings()), darkRawPath);
      final darkLitPath = '${dir.path}/dark_lit.mp4';
      await exportOk(
          ffmpeg,
          oneClip(darkPath, const FixSettings(autoLight: true)),
          darkLitPath);
      final rawMean = frameMean(await framesGray(darkRawPath, 1.5, 1));
      final litMean = frameMean(await framesGray(darkLitPath, 1.5, 1));
      expect(rawMean, lessThan(70),
          reason: 'the dark fixture starts dark (got $rawMean)');
      expect(
        litMean,
        greaterThan(95),
        reason: 'auto light must lift the dark clip toward mid '
            '(got $litMean from $rawMean)',
      );

      // — Flicker: the spread of per-frame means across twelve
      // consecutive frames must fall clearly with the fix on.
      Future<double> meanSpread(String video) async {
        final bytes = await framesGray(video, 1.0, 12);
        final means = <double>[
          for (var f = 0; f < 12; f++)
            frameMean(bytes.sublist(f * 720 * 720, (f + 1) * 720 * 720)),
        ];
        final avg = means.reduce((a, b) => a + b) / means.length;
        var squares = 0.0;
        for (final m in means) {
          squares += (m - avg) * (m - avg);
        }
        return sqrt(squares / means.length);
      }

      final flickRawPath = '${dir.path}/flick_raw.mp4';
      await exportOk(
          ffmpeg, oneClip(flickerPath, const FixSettings()), flickRawPath);
      final flickFixedPath = '${dir.path}/flick_fixed.mp4';
      await exportOk(
          ffmpeg,
          oneClip(flickerPath, const FixSettings(fixFlicker: true)),
          flickFixedPath);
      final rawSpread = await meanSpread(flickRawPath);
      final fixedSpread = await meanSpread(flickFixedPath);
      expect(
        fixedSpread,
        lessThan(rawSpread * 0.5),
        reason: 'deflicker must steady the alternating brightness: '
            'raw spread $rawSpread vs fixed $fixedSpread',
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
