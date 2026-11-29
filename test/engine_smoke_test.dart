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
import 'package:editor/engine/title_png.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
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
}
