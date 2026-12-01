// frame_save_smoke_test.dart — WAVE 58 engine proof with
// the real ffmpeg: Save this frame as a photo, measured on
// the saved file.
//
// The source is one solid colour, (200, 100, 50), so the
// grade's work cannot be confused with anything else:
//   * the RAW frame's channels stand far apart (red nearly
//     150 above blue);
//   * saved under Black & White at full intensity, the
//     photo's centre is GREY — channels together — at the
//     colour's own brightness (its luma, ~123);
//   * saved at half intensity, the centre sits HALFWAY
//     there — the saved photo takes the export's intensity
//     reading, not the compare strip's full-strength one;
//   * both photos measure exactly the project's canvas
//     size (1280x720), not the source's 320x240 and not a
//     preview's thumbnail size;
//   * and the delivery half of the flow — MediaSaver under
//     the dated image name, the photo editor's own road —
//     hands the Gallery channel THIS file (the platform
//     side is mocked; everything up to it is real).
//
// Hand-measured on this ffmpeg before the test was written
// (the service's exact graph run by hand on a red/blue
// source): full-intensity Black & White (76, 76, 76); the
// blend at 0.5 (164, 39, 37) — halfway between the raw red
// and its grey; the blurred-copy fit standing at canvas
// size. The bars below keep wide slack for the H.264 /
// JPEG round-trips.
//
// Requires ffmpeg + ffprobe at /usr/bin (present on this
// VM). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/frame_save_service.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/media_saver.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // A test binding, for the delivery half's mock channel.
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('editor/media');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    // Remove the mock so no handler leaks into the next test.
    messenger.setMockMethodCallHandler(channel, null);
  });

  // Builds the solid-colour source in [dir] and returns its
  // path: 4 s of (200, 100, 50) at 320x240.
  Future<String> makeSource(Directory dir) async {
    final path = '${dir.path}/source.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=0xC86432:size=320x240:duration=4:rate=30',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'source generation failed: ${gen.stderr}');
    return path;
  }

  // The centre pixel of the STILL at [path] (crop a patch,
  // shrink to one pixel, read raw RGB — the freeze smoke
  // test's probe, at this file's own centre).
  Future<(int, int, int)> centrePixel(
    Directory dir,
    String path,
    int width,
    int height,
  ) async {
    final probePath =
        '${dir.path}/px_${path.split('/').last}_$width.bin';
    final probe = await Process.run(ffmpeg, [
      '-y',
      '-i', path,
      '-vf',
      'crop=16:16:${(width - 16) ~/ 2}:${(height - 16) ~/ 2},scale=1:1',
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

  // The pixel size of the still at [path], via ffprobe.
  Future<(int, int)> sizeOf(String path) async {
    final probe = await Process.run(ffprobe, [
      '-v', 'error',
      '-select_streams', 'v:0',
      '-show_entries', 'stream=width,height',
      '-of', 'csv=p=0',
      path,
    ]);
    expect(probe.exitCode, 0, reason: 'ffprobe failed: ${probe.stderr}');
    final parts = (probe.stdout as String).trim().split(',');
    return (int.parse(parts[0]), int.parse(parts[1]));
  }

  // The clip over the whole source.
  Clip clipOf(String path) {
    return Clip(
      id: 'clip-1',
      sourcePath: path,
      fileName: 'source.mp4',
      sourceDuration: const Duration(seconds: 4),
      trimStart: Duration.zero,
      trimEnd: const Duration(seconds: 4),
      sourceWidth: 320,
      sourceHeight: 240,
      hasAudio: false,
    );
  }

  // A 720p landscape project over [clip] with the Black &
  // White look at [intensity].
  Project projectOf(Clip clip, double intensity) {
    return Project(
      canvas: CanvasPreset.landscape169,
      quality: ExportQuality.p720,
      clips: [clip],
      filter: FilterSettings(
        preset: VideoFilterPreset.blackAndWhite,
        intensity: intensity,
      ),
    );
  }

  test('the saved photo carries the grade at canvas size, '
      'at the export\u2019s intensity', () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('editor_frm_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final source = await makeSource(dir);
    final clip = clipOf(source);
    final service = FfmpegFrameSaveService(
      runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
    );

    // The raw frame, for the control: channels far apart.
    final raw = await centrePixel(dir, source, 320, 240);
    expect(raw.$1 - raw.$3, greaterThan(100),
        reason: 'raw spread: $raw');

    // Full intensity: the photo is grey, at the colour's
    // own brightness, and exactly canvas-sized.
    final fullPath = '${dir.path}/frame_full.jpg';
    final full = await service.saveFrame(
      project: projectOf(clip, 1),
      clip: clip,
      outputOffset: const Duration(seconds: 1),
      outputPath: fullPath,
    );
    expect(await sizeOf(full.path), (1280, 720));
    final fullPx = await centrePixel(dir, full.path, 1280, 720);
    expect((fullPx.$1 - fullPx.$2).abs(), lessThanOrEqualTo(10),
        reason: 'full-intensity grey: $fullPx');
    expect((fullPx.$2 - fullPx.$3).abs(), lessThanOrEqualTo(10),
        reason: 'full-intensity grey: $fullPx');
    expect(fullPx.$1, closeTo(123, 20),
        reason: 'full-intensity brightness: $fullPx');

    // Half intensity: the photo sits halfway between the
    // raw colour and its grey — the export's reading.
    final halfPath = '${dir.path}/frame_half.jpg';
    final half = await service.saveFrame(
      project: projectOf(clip, 0.5),
      clip: clip,
      outputOffset: const Duration(seconds: 1),
      outputPath: halfPath,
    );
    expect(await sizeOf(half.path), (1280, 720));
    final halfPx = await centrePixel(dir, half.path, 1280, 720);
    expect(halfPx.$1, closeTo((raw.$1 + fullPx.$1) / 2, 24),
        reason: 'half-intensity red: $halfPx vs raw $raw, full $fullPx');
    expect(halfPx.$1 - halfPx.$2,
        closeTo((raw.$1 - raw.$2) / 2, 24),
        reason: 'half-intensity spread: $halfPx vs raw $raw');

    // The delivery: the Gallery channel is handed THIS
    // file under the dated image name, and answers its
    // Pictures/Editor location (the mock platform side is
    // the only fake in this half — the saver, the name and
    // the file are the real ones the panel flow uses).
    MethodCall? seenCall;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seenCall = call;
      return 'Pictures/Editor/${call.arguments['name']}';
    });
    final name = imageDisplayName(DateTime.now());
    final location =
        await MediaSaver().saveImageToGallery(full.path, name);
    expect(location, 'Pictures/Editor/$name');
    expect(seenCall?.method, 'saveImageToGallery');
    expect(seenCall?.arguments['path'], full.path);
    expect(seenCall?.arguments['name'], name);
    expect(name, matches(RegExp(r'^Editor_\d{8}_\d{6}\.jpg$')));
  });
}
