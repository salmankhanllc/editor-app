// wave91_follow_proof_test.dart — WAVE 91's
// Follow-Face proof with the REAL ffmpeg and the
// REAL render pipeline (the face reader is a
// pixel-reading fake — this machine has no ML Kit;
// it finds the fixture's bright disc in each
// grabbed frame and answers its box, exactly the
// contract the real reader answers to).
//
// The fixture: a bright disc travelling left to
// right across a dark landscape frame over 12 s.
//   * Rendered with Follow face: frames at the
//     start, middle and end must each show the
//     disc inside the output's CENTRE THIRD — the
//     window travelled with it.
//   * Rendered with a STATIC centre "face" (the
//     reader always answers the frame's centre, so
//     the follow window never moves): by the end
//     the disc has LEFT the frame — the contrast
//     is the proof that the first render's window
//     really moved.
//
// Requires ffmpeg + ffprobe on the machine
// (present on this VM at /usr/bin). Skips itself
// on machines without them.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/face_finder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const ffmpeg = '/usr/bin/ffmpeg';
const ffprobe = '/usr/bin/ffprobe';

// Builds the travelling-disc source in [dir] and
// answers its path: 12 s, 1280x720, near-black,
// with a white disc (160 px across) whose centre
// travels from x=80 to x=1200 across the 12 s,
// centred vertically. Silent stereo sound rides
// along so the file is an ordinary video.
Future<String> makeDiscSource(Directory dir) async {
  // The disc itself: a white filled circle on
  // transparency, drawn by geq over a white tile.
  final discPath = '${dir.path}/disc.png';
  final disc = await Process.run(ffmpeg, [
    '-y',
    '-f', 'lavfi', '-i', 'color=c=white:size=160x160:duration=1:rate=1',
    '-vf',
    "format=rgba,geq=r='255':g='255':b='255'"
        ":a='if(lte(hypot(X-80,Y-80),78),255,0)'",
    '-frames:v', '1',
    discPath,
  ]);
  expect(disc.exitCode, 0, reason: 'disc failed: ${disc.stderr}');
  // The journey: the disc overlaid on the dark
  // frame, its left edge sweeping (1280-160) px
  // across the 12 s.
  final sourcePath = '${dir.path}/disc_source.mp4';
  final gen = await Process.run(ffmpeg, [
    '-y',
    '-f', 'lavfi', '-i',
    'color=c=0x101018:size=1280x720:duration=12:rate=24',
    '-loop', '1', '-i', discPath,
    '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
    '-filter_complex',
    "[1:v]format=rgba[disc];"
        "[0:v][disc]overlay=x='(W-w)*t/12':y='(H-h)/2'"
        ':shortest=1,format=yuv420p[v]',
    '-map', '[v]', '-map', '2:a',
    '-t', '12',
    '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
    '-c:a', 'aac',
    sourcePath,
  ]);
  expect(gen.exitCode, 0, reason: 'source failed: ${gen.stderr}');
  return sourcePath;
}

// Decodes one image file and answers its raw RGBA
// bytes and size.
Future<({ByteData bytes, int width, int height})> decodeImage(
  String path,
) async {
  final bytes = await File(path).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final raw = await frame.image.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  );
  expect(raw, isNotNull);
  return (bytes: raw!, width: frame.image.width, height: frame.image.height);
}

// The bright-disc reading of one decoded frame:
// how many disc pixels stand in the vertical
// middle band, and their centroid's x (null when
// the band holds no disc). The band restriction
// keeps the clip's title (bright type at the top)
// out of the measurement.
({int count, double? centroidX}) discInBand(
  ByteData raw,
  int width,
  int height,
) {
  final y0 = (height * 0.42).round();
  final y1 = (height * 0.58).round();
  var count = 0;
  var sumX = 0.0;
  for (var y = y0; y < y1; y++) {
    for (var x = 0; x < width; x++) {
      final at = (y * width + x) * 4;
      if (raw.getUint8(at) > 200 &&
          raw.getUint8(at + 1) > 200 &&
          raw.getUint8(at + 2) > 200) {
        count++;
        sumX += x;
      }
    }
  }
  return (count: count, centroidX: count == 0 ? null : sumX / count);
}

// A face reader that finds the fixture's disc in
// the grabbed frame by its bright pixels and
// answers the disc's box — the real reader's
// contract (the largest bright "face"), with no
// ML Kit anywhere near it.
class DiscFaceFinder implements FaceFinder {
  // Every frame path asked about, in order.
  final List<String> asks = [];

  @override
  Future<FaceBox?> findFace({required String imagePath}) async {
    asks.add(imagePath);
    final image = await decodeImage(imagePath);
    // The disc's bounds among ALL bright pixels
    // (a grabbed frame holds nothing else bright).
    var minX = image.width;
    var maxX = -1;
    var minY = image.height;
    var maxY = -1;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final at = (y * image.width + x) * 4;
        if (image.bytes.getUint8(at) > 200 &&
            image.bytes.getUint8(at + 1) > 200 &&
            image.bytes.getUint8(at + 2) > 200) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }
    if (maxX < 0) return null;
    return FaceBox(
      x: minX / image.width,
      y: minY / image.height,
      w: (maxX - minX + 1) / image.width,
      h: (maxY - minY + 1) / image.height,
    );
  }
}

// A face reader that always answers the frame's
// dead centre: the follow window it produces never
// moves — the static-crop contrast.
class StaticCentreFaceFinder implements FaceFinder {
  @override
  Future<FaceBox?> findFace({required String imagePath}) async {
    return const FaceBox(x: 0.4, y: 0.35, w: 0.2, h: 0.3);
  }
}

// One frame of [video] at [seconds], as a PNG in
// [dir] — answered as a path.
Future<String> grabPng(
  String video,
  double seconds,
  Directory dir,
  String name,
) async {
  final out = '${dir.path}/$name';
  final grab = await Process.run(ffmpeg, [
    '-y',
    '-ss', '$seconds',
    '-i', video,
    '-frames:v', '1',
    out,
  ]);
  expect(grab.exitCode, 0, reason: 'grab failed: ${grab.stderr}');
  return out;
}

// The whole 12 s moment the proof renders.
const discMoment = ClipMoment(
  start: Duration.zero,
  end: Duration(seconds: 12),
  peakAt: Duration(seconds: 6),
  peakDb: -10,
  louderDb: 20,
  score: 65,
  segments: [],
  title: '',
);

// Renders the disc source through the real
// pipeline with [faceFinder] under the Follow
// choice, and answers the made clip. A plain
// future: the caller runs it inside its own
// runAsync (runAsync cannot nest). Shared with
// the wave 91 shots, which frame-grab the same
// render.
Future<MadeClip> renderFollow(
  Directory dir,
  String sourcePath,
  FaceFinder faceFinder,
) async {
  final service = AppDirectClipService(
    runner: createDefaultRunner(),
    probe: createDefaultProbe(),
    momentFinder: createDefaultMomentFinder(),
    recognizer: FakeCaptionRecognizer(),
    faceFinder: faceFinder,
    layoutService: FakeClipLayoutService(dir),
    filesDirPath: () async => dir.path,
  );
  return service.render(
    sourcePath: sourcePath,
    sourceWidth: 1280,
    sourceHeight: 720,
    sourceDuration: const Duration(seconds: 12),
    moment: discMoment,
    title: 'Disc test',
    token: DirectClipToken(),
    onProgress: (_, _) {},
    style: ClipStyle.classic,
    layoutChoice: DirectClipLayoutChoice.followFace,
  );
}

void main() {
  testWidgets('follow: the disc stays in the centre third, start to end',
      (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final outcome = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave91_proof_');
      final sourcePath = await makeDiscSource(dir);
      final finder = DiscFaceFinder();
      final made = await renderFollow(dir, sourcePath, finder);
      // The disc's standing at three times, read off
      // the finished clip's own frames.
      final readings = <double, ({int count, double? centroidX})>{};
      for (final t in [1.0, 6.0, 11.0]) {
        final png = await grabPng(made.filePath, t, dir, 'f_$t.png');
        final image = await decodeImage(png);
        readings[t] = discInBand(image.bytes, image.width, image.height);
      }
      return (
        made: made,
        asks: finder.asks.length,
        readings: readings,
      );
    });
    final made = outcome!.made;
    // The clip stands follow-framed, tall, and the
    // sampling really happened (24 half-seconds).
    expect(made.followFramed, isTrue);
    expect(made.width, 1080);
    expect(made.height, 1920);
    expect(outcome.asks, 24);
    // The disc stands inside the centre third
    // (360–720 of 1080) at every probed time.
    for (final t in [1.0, 6.0, 11.0]) {
      final reading = outcome.readings[t]!;
      // ignore: avoid_print
      print('follow t=$t: disc pixels ${reading.count}, '
          'centroid ${reading.centroidX}');
      expect(reading.count, greaterThan(500), reason: 'disc at $t');
      expect(reading.centroidX, isNotNull);
      expect(
        reading.centroidX!,
        inInclusiveRange(360, 720),
        reason: 'disc centroid at $t: ${reading.centroidX}',
      );
    }
  });

  testWidgets('contrast: a static centre crop loses the disc by the end',
      (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final outcome = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave91_static_');
      final sourcePath = await makeDiscSource(dir);
      final made = await renderFollow(
        dir,
        sourcePath,
        StaticCentreFaceFinder(),
      );
      // The disc's standing mid-journey and late:
      // at 6 s the disc crosses the frame's centre,
      // where the static window holds it; at 11 s it
      // has travelled far past the window's edge.
      final early = await grabPng(made.filePath, 6.0, dir, 'early.png');
      final late = await grabPng(made.filePath, 11.0, dir, 'late.png');
      final earlyImage = await decodeImage(early);
      final lateImage = await decodeImage(late);
      return (
        made: made,
        early: discInBand(earlyImage.bytes, earlyImage.width, earlyImage.height),
        late: discInBand(lateImage.bytes, lateImage.width, lateImage.height),
      );
    });
    // The static window DID hold the disc at the
    // journey's middle (the disc crosses the centre
    // there)…
    // ignore: avoid_print
    print('static mid: ${outcome!.early.count} px, '
        'late: ${outcome.late.count} px');
    expect(outcome.early.count, greaterThan(500));
    // …and by the end the disc has left the cropped
    // frame entirely: no disc pixels in the band.
    expect(outcome.late.count, lessThan(50));
  });
}
