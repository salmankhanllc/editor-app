// zoom_centre_smoke_test.dart — the zoom-centring proof
// with the real ffmpeg: both shipped Slow Zoom paths (the
// Photo to Video door's Zoom in and the export builder's
// clip Slow Zoom effect) render a picture whose marker
// stands at the EXACT centre, and the marker's centre is
// measured early and late in the zoom. A centred zoom
// keeps the marker at the frame's centre while the marker
// itself grows; the frozen-corner spelling these paths
// used before (an animated scale followed by a crop left
// to its defaults — crop reads its iw/ih once at setup,
// so the corner froze at the first frame's geometry) let
// the marker drift toward the bottom-right instead:
// measured on this binary with the old chain, a centre
// marker on a 320x180 render wandered +46/+26 px by the
// end of a 30% zoom (at 1080x1920 that drift would be
// about +154/+274 px). The bounds below sit far inside
// that failure, so this test fails loudly if the frozen
// corner ever comes back.
//
// Requires ffmpeg + ffprobe on the machine (present on
// this VM at /usr/bin). Skips itself on machines without
// them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/photo_video_builder.dart';
import 'package:editor/engine/photo_video_service.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // True when this machine has the tools the test needs.
  bool toolsPresent() =>
      File(ffmpeg).existsSync() && File(ffprobe).existsSync();

  // One frame of the video at [path], [seconds] in, as
  // raw RGB bytes (the scene smoke's dump).
  Future<List<int>> frameBytes(String path, double seconds) async {
    final result = await Process.run(
      ffmpeg,
      [
        '-ss', '$seconds',
        '-i', path,
        '-frames:v', '1',
        '-f', 'rawvideo',
        '-pix_fmt', 'rgb24',
        '-',
      ],
      stdoutEncoding: null,
    );
    expect(result.exitCode, 0,
        reason: 'frame dump failed: ${result.stderr}');
    return result.stdout as List<int>;
  }

  // Measures the marker in one RGB frame: the centroid
  // (mean x, mean y) of every pixel [isMarker] accepts,
  // and the marker's width (right edge - left edge + 1).
  (double, double, int) measureMarker(
    List<int> bytes,
    int width,
    int height,
    bool Function(int r, int g, int b) isMarker,
  ) {
    // The running sums and the horizontal extent.
    var sumX = 0;
    var sumY = 0;
    var count = 0;
    var minX = width;
    var maxX = -1;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final at = (y * width + x) * 3;
        if (isMarker(bytes[at], bytes[at + 1], bytes[at + 2])) {
          sumX += x;
          sumY += y;
          count++;
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
        }
      }
    }
    expect(count, greaterThan(0), reason: 'no marker pixels found');
    return (sumX / count, sumY / count, maxX - minX + 1);
  }

  // The red rule (the scene smoke's): a strongly red pixel.
  bool isRed(int r, int g, int b) => r > 150 && g < 110 && b < 110;

  // The white rule: a near-white pixel on every channel.
  bool isWhite(int r, int g, int b) => r > 200 && g > 200 && b > 200;

  test(
    'photo-to-video Zoom in keeps the centre marker centred '
    'while it grows',
    () async {
      if (!toolsPresent()) return;
      final dir =
          await Directory.systemTemp.createTemp('editor_zoomctr_pv_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      // The photo: exactly the portrait canvas (1080x1920,
      // so the door's fit is 1:1 and the geometry reads
      // straight off the frame), white, with a red 40x40
      // marker at the exact centre — pixels x 520..559,
      // y 940..979, centroid (539.5, 959.5) against the
      // frame centre (540, 960).
      final photoPath = '${dir.path}/centred.png';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'color=c=white:size=1080x1920',
        '-vf', 'drawbox=x=520:y=940:w=40:h=40:color=red:t=fill',
        '-frames:v', '1',
        photoPath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'photo generation failed: ${gen.stderr}');
      // The real door service, the way the smoke tests
      // before this one wired it.
      final service = AppPhotoToVideoService(
        runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
        probe: const FfprobeMediaProbe(ffprobePath: ffprobe),
        filesDirPath: () async => dir.path,
      );
      // Render: 4 seconds of Zoom in (the growth reaches
      // about 128% by the last sampled frame).
      final result = await service.render(
        photoPath: photoPath,
        photoWidth: 1080,
        photoHeight: 1920,
        length: const Duration(seconds: 4),
        movement: PhotoVideoMovement.slowZoom,
      );
      // The marker, early and late.
      final early = measureMarker(
          await frameBytes(result.filePath, 0.2), 1080, 1920, isRed);
      final late = measureMarker(
          await frameBytes(result.filePath, 3.8), 1080, 1920, isRed);
      // At rest the marker stands at the frame's centre.
      expect(early.$1, closeTo(540, 5),
          reason: 'early centre x: ${early.$1}');
      expect(early.$2, closeTo(960, 5),
          reason: 'early centre y: ${early.$2}');
      // Late in the zoom it is STILL at the centre — the
      // frozen corner would have carried it roughly
      // +154/+274 px toward the bottom-right by now.
      expect(late.$1, closeTo(540, 6),
          reason: 'late centre x: ${late.$1} (early ${early.$1})');
      expect(late.$2, closeTo(960, 6),
          reason: 'late centre y: ${late.$2} (early ${early.$2})');
      expect((late.$1 - early.$1).abs(), lessThan(8),
          reason: 'horizontal drift: ${early.$1} -> ${late.$1}');
      expect((late.$2 - early.$2).abs(), lessThan(8),
          reason: 'vertical drift: ${early.$2} -> ${late.$2}');
      // And the picture genuinely grew around that centre:
      // the marker is about 28% wider late than early.
      expect(late.$3, greaterThan(early.$3 * 1.2),
          reason: 'marker width grew ${early.$3} -> ${late.$3}');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'export Slow Zoom keeps the centre marker centred '
    'while it grows',
    () async {
      if (!toolsPresent()) return;
      final dir =
          await Directory.systemTemp.createTemp('editor_zoomctr_fx_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      // The pattern clip (the dose test's pattern, marked
      // at the centre): 320x240 black, 3 seconds, with a
      // white 40x40 box at the exact centre — pixels
      // x 140..179, y 100..139, centroid (159.5, 119.5)
      // against the frame centre (160, 120).
      final patternPath = '${dir.path}/pattern.mp4';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi',
        '-i',
        'color=c=black:size=320x240:duration=3:rate=30,'
            'drawbox=x=140:y=100:w=40:h=40:color=white:t=fill',
        '-an', '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        patternPath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'pattern generation failed: ${gen.stderr}');
      // The clip carrying the Slow Zoom effect at full
      // dose, alone on the original canvas.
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
        effectAmount: 100,
      );
      final project = Project(
        canvas: CanvasPreset.original,
        clips: [clip],
      );
      // The export through the app's builder + runner (the
      // engine smoke's exportOk pattern).
      final outputPath = '${dir.path}/export.mp4';
      final args = FfmpegCommandBuilder().build(
        project: project,
        outputPath: outputPath,
      );
      final run = await const ProcessFfmpegRunner(ffmpegPath: ffmpeg)
          .run(args,
              outputPath: outputPath,
              totalDuration: project.totalDuration);
      expect(run.success, isTrue,
          reason: 'export failed: ${run.errorMessage}');
      // The marker, early and late (the growth reaches
      // about 129% by the last sampled frame).
      final early = measureMarker(
          await frameBytes(outputPath, 0.1), 320, 240, isWhite);
      final late = measureMarker(
          await frameBytes(outputPath, 2.9), 320, 240, isWhite);
      // Centred at rest, centred late, no drift — the
      // frozen corner would have carried the marker about
      // +46/+35 px toward the bottom-right by now.
      expect(early.$1, closeTo(160, 4),
          reason: 'early centre x: ${early.$1}');
      expect(early.$2, closeTo(120, 4),
          reason: 'early centre y: ${early.$2}');
      expect(late.$1, closeTo(160, 5),
          reason: 'late centre x: ${late.$1} (early ${early.$1})');
      expect(late.$2, closeTo(120, 5),
          reason: 'late centre y: ${late.$2} (early ${early.$2})');
      expect((late.$1 - early.$1).abs(), lessThan(5),
          reason: 'horizontal drift: ${early.$1} -> ${late.$1}');
      expect((late.$2 - early.$2).abs(), lessThan(5),
          reason: 'vertical drift: ${early.$2} -> ${late.$2}');
      // And the picture genuinely grew around that centre.
      expect(late.$3, greaterThan(early.$3 * 1.2),
          reason: 'marker width grew ${early.$3} -> ${late.$3}');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
