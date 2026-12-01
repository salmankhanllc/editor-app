// photo_video_smoke_test.dart — END-TO-END photo-to-video
// test with the real ffmpeg: a real photo runs through
// AppPhotoToVideoService (the exact code the Photo to Video
// door uses — builder, ProcessFfmpegRunner, ffprobe facts) and
// the outputs are probed and pixel-checked: the Still's length
// and size are the chosen ones, the sound is a real (silent)
// audio track, and the Slow Zoom's picture genuinely grows —
// the dark square drawn on the photo fills more of the frame
// at the end than at the start. Wave 45 adds the same proof
// for the new camera moves: Zoom out's square shrinks back,
// and each pan's square travels the way its name promises
// (the camera's travel — content slides the opposite way).
//
// Requires ffmpeg + ffprobe on the machine (present on this VM
// at /usr/bin). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/photo_video_builder.dart';
import 'package:editor/engine/photo_video_service.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // True when this machine has the tools the test needs.
  bool toolsPresent() =>
      File(ffmpeg).existsSync() && File(ffprobe).existsSync();

  // Generates the test photo in [dir]: white, 700×1000 (a
  // portrait shape — it buckets to the 9:16 canvas), with a
  // filled black square over its middle (x 175..525,
  // y 250..750 — the middle half on both axes), so a zoom is
  // measurable as the square's growth. Returns its path.
  Future<String> makePhoto(Directory dir) async {
    // The photo's path.
    final path = '${dir.path}/square.png';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i', 'color=c=0xFFFFFF:s=700x1000:duration=1:rate=1',
      '-vf', 'drawbox=x=175:y=250:w=350:h=500:color=0x000000:t=fill',
      '-frames:v', '1',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'photo generation failed: ${gen.stderr}');
    return path;
  }

  // Extracts the frame at [seconds] of [video] as raw RGB and
  // returns the dark ink's bounding box (minX, maxX) — the
  // black square's horizontal extent in the frame.
  Future<(int, int)> darkInkSpan(
    Directory dir,
    String video,
    double seconds,
    int width,
    int height,
  ) async {
    // The frame, decoded to raw RGB.
    final rawPath = '${dir.path}/frame_$seconds.raw';
    final run = await Process.run(ffmpeg, [
      '-y', '-v', 'error',
      '-ss', '$seconds',
      '-i', video,
      '-frames:v', '1',
      '-f', 'rawvideo', '-pix_fmt', 'rgb24',
      rawPath,
    ]);
    expect(run.exitCode, 0);
    final bytes = await File(rawPath).readAsBytes();
    // Walk the middle row band for dark pixels (the square
    // crosses the frame's vertical middle at every zoom).
    var minX = width;
    var maxX = -1;
    final y = height ~/ 2;
    for (var x = 0; x < width; x++) {
      // This pixel's brightness (its red channel is enough —
      // the picture is black on white).
      final i = (y * width + x) * 3;
      if (bytes[i] < 80) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
      }
    }
    expect(maxX, greaterThan(minX), reason: 'no dark ink found');
    return (minX, maxX);
  }

  // Extracts the frame at [seconds] of [video] as raw RGB and
  // returns the dark ink's bounding box (minY, maxY) down the
  // frame's middle column — the black square's vertical
  // extent, for the up/down pans (the horizontal helper's
  // twin).
  Future<(int, int)> darkInkVerticalSpan(
    Directory dir,
    String video,
    double seconds,
    int width,
    int height,
  ) async {
    // The frame, decoded to raw RGB (its own file name, so a
    // test can sample rows and columns of the same moment
    // without the two extractions overwriting each other).
    final rawPath = '${dir.path}/vframe_$seconds.raw';
    final run = await Process.run(ffmpeg, [
      '-y', '-v', 'error',
      '-ss', '$seconds',
      '-i', video,
      '-frames:v', '1',
      '-f', 'rawvideo', '-pix_fmt', 'rgb24',
      rawPath,
    ]);
    expect(run.exitCode, 0);
    final bytes = await File(rawPath).readAsBytes();
    // Walk the middle column for dark pixels (the square
    // crosses the frame's horizontal middle at every pan).
    var minY = height;
    var maxY = -1;
    final x = width ~/ 2;
    for (var y = 0; y < height; y++) {
      // This pixel's brightness (red channel, as above).
      final i = (y * width + x) * 3;
      if (bytes[i] < 80) {
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
    expect(maxY, greaterThan(minY), reason: 'no dark ink found');
    return (minY, maxY);
  }

  // A scratch folder for one test, removed when it ends.
  Directory scratch(String label) {
    final dir =
        Directory.systemTemp.createTempSync('editor_pvsmoke_${label}_');
    addTearDown(() => dir.deleteSync(recursive: true));
    return dir;
  }

  // The real service over a temp files folder.
  AppPhotoToVideoService serviceFor(Directory filesDir) {
    return AppPhotoToVideoService(
      runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
      probe: const FfprobeMediaProbe(ffprobePath: ffprobe),
      filesDirPath: () async => filesDir.path,
    );
  }

  test('a Still render has the chosen length, size and silent sound',
      () async {
    if (!toolsPresent()) return;
    // The photo and the service.
    final dir = scratch('still');
    final photo = await makePhoto(dir);
    final service = serviceFor(dir);
    // Render: 3 seconds, Still.
    final result = await service.render(
      photoPath: photo,
      photoWidth: 700,
      photoHeight: 1000,
      length: const Duration(seconds: 3),
      movement: PhotoVideoMovement.still,
    );
    // The photo bucketed to portrait; the file is at the
    // canvas's 1080p size, named from the photo.
    expect(result.canvas, CanvasPreset.portrait916);
    expect(result.width, 1080);
    expect(result.height, 1920);
    expect(result.filePath, contains('square_'));
    expect(result.filePath, endsWith('.mp4'));
    // The length is the chosen 3 seconds (a few frames of
    // container wobble either way).
    expect(result.duration.inMilliseconds,
        inInclusiveRange(2800, 3300));
    // The sound is a real audio track (the silent one the
    // render carries), probed independently here.
    final info = await const FfprobeMediaProbe(ffprobePath: ffprobe)
        .probe(result.filePath);
    expect(info.hasAudio, isTrue);
  });

  test('a Slow Zoom render genuinely grows the picture', () async {
    if (!toolsPresent()) return;
    // The photo and the service.
    final dir = scratch('zoom');
    final photo = await makePhoto(dir);
    final service = serviceFor(dir);
    // Render: 5 seconds, Slow Zoom.
    final result = await service.render(
      photoPath: photo,
      photoWidth: 700,
      photoHeight: 1000,
      length: const Duration(seconds: 5),
      movement: PhotoVideoMovement.slowZoom,
    );
    expect(result.duration.inMilliseconds,
        inInclusiveRange(4800, 5300));
    // The dark square's span early and late: fitted onto the
    // canvas (the height binds: the 700×1000 photo scales by
    // 1.92 and centre-crops), the square starts around
    // x 204..876; by the end the ~30% growth must have widened
    // it clearly.
    final early = await darkInkSpan(dir, result.filePath, 0.2, 1080, 1920);
    final late = await darkInkSpan(dir, result.filePath, 4.8, 1080, 1920);
    final earlyWidth = early.$2 - early.$1;
    final lateWidth = late.$2 - late.$1;
    expect(lateWidth, greaterThan(earlyWidth * 1.15),
        reason: 'the square grew from $earlyWidth to $lateWidth px');
  });

  test('a Zoom out render genuinely shrinks the picture back', () async {
    if (!toolsPresent()) return;
    // The photo and the service.
    final dir = scratch('zoomout');
    final photo = await makePhoto(dir);
    final service = serviceFor(dir);
    // Render: 5 seconds, Zoom out.
    final result = await service.render(
      photoPath: photo,
      photoWidth: 700,
      photoHeight: 1000,
      length: const Duration(seconds: 5),
      movement: PhotoVideoMovement.zoomOut,
    );
    expect(result.duration.inMilliseconds,
        inInclusiveRange(4800, 5300));
    // The square starts grown (the ~130% start) and settles
    // to its fitted span (~672 px, x 204..876): the late span
    // must be clearly NARROWER than the early one — Zoom in's
    // proof, mirrored.
    final early = await darkInkSpan(dir, result.filePath, 0.2, 1080, 1920);
    final late = await darkInkSpan(dir, result.filePath, 4.8, 1080, 1920);
    final earlyWidth = early.$2 - early.$1;
    final lateWidth = late.$2 - late.$1;
    expect(lateWidth, lessThan(earlyWidth * 0.85),
        reason: 'the square shrank from $earlyWidth to $lateWidth px');
    expect(lateWidth, greaterThan(500),
        reason: 'the settled square is its fitted size, not a speck');
  });

  test('a Pan right render travels right across the photo', () async {
    if (!toolsPresent()) return;
    // The photo and the service.
    final dir = scratch('panright');
    final photo = await makePhoto(dir);
    final service = serviceFor(dir);
    // Render: 5 seconds, Pan right.
    final result = await service.render(
      photoPath: photo,
      photoWidth: 700,
      photoHeight: 1000,
      length: const Duration(seconds: 5),
      movement: PhotoVideoMovement.panRight,
    );
    // On the 130% still the square sits at x ~265..1139 of
    // 1404. The window travels 0 → 324, so in frame terms the
    // square slides LEFT by that travel: both its edges end
    // clearly left of where they started (its right edge
    // leaves the frame's right edge behind).
    final early = await darkInkSpan(dir, result.filePath, 0.2, 1080, 1920);
    final late = await darkInkSpan(dir, result.filePath, 4.8, 1080, 1920);
    expect(late.$1, lessThan(early.$1 - 150),
        reason: 'left edge moved ${early.$1} → ${late.$1}');
    expect(late.$2, lessThan(early.$2 - 150),
        reason: 'right edge moved ${early.$2} → ${late.$2}');
  });

  test('a Pan left render travels left across the photo', () async {
    if (!toolsPresent()) return;
    // The photo and the service.
    final dir = scratch('panleft');
    final photo = await makePhoto(dir);
    final service = serviceFor(dir);
    // Render: 5 seconds, Pan left.
    final result = await service.render(
      photoPath: photo,
      photoWidth: 700,
      photoHeight: 1000,
      length: const Duration(seconds: 5),
      movement: PhotoVideoMovement.panLeft,
    );
    // The window travels 324 → 0, so the square slides RIGHT
    // in frame terms — Pan right's proof, mirrored.
    final early = await darkInkSpan(dir, result.filePath, 0.2, 1080, 1920);
    final late = await darkInkSpan(dir, result.filePath, 4.8, 1080, 1920);
    expect(late.$1, greaterThan(early.$1 + 150),
        reason: 'left edge moved ${early.$1} → ${late.$1}');
    expect(late.$2, greaterThan(early.$2 + 150),
        reason: 'right edge moved ${early.$2} → ${late.$2}');
  });

  test('a Pan down render travels down the photo', () async {
    if (!toolsPresent()) return;
    // The photo and the service.
    final dir = scratch('pandown');
    final photo = await makePhoto(dir);
    final service = serviceFor(dir);
    // Render: 5 seconds, Pan down.
    final result = await service.render(
      photoPath: photo,
      photoWidth: 700,
      photoHeight: 1000,
      length: const Duration(seconds: 5),
      movement: PhotoVideoMovement.panDown,
    );
    // On the 130% still the square sits at y ~624..1872 of
    // 2496. The window travels 0 → 576 down, so in frame
    // terms the square slides UP by that travel: both its
    // edges end clearly above where they started.
    final early =
        await darkInkVerticalSpan(dir, result.filePath, 0.2, 1080, 1920);
    final late =
        await darkInkVerticalSpan(dir, result.filePath, 4.8, 1080, 1920);
    expect(late.$1, lessThan(early.$1 - 300),
        reason: 'top edge moved ${early.$1} → ${late.$1}');
    expect(late.$2, lessThan(early.$2 - 300),
        reason: 'bottom edge moved ${early.$2} → ${late.$2}');
  });

  test('a Pan up render travels up the photo', () async {
    if (!toolsPresent()) return;
    // The photo and the service.
    final dir = scratch('panup');
    final photo = await makePhoto(dir);
    final service = serviceFor(dir);
    // Render: 5 seconds, Pan up.
    final result = await service.render(
      photoPath: photo,
      photoWidth: 700,
      photoHeight: 1000,
      length: const Duration(seconds: 5),
      movement: PhotoVideoMovement.panUp,
    );
    // The window travels 576 → 0 up, so the square slides
    // DOWN in frame terms — Pan down's proof, mirrored.
    final early =
        await darkInkVerticalSpan(dir, result.filePath, 0.2, 1080, 1920);
    final late =
        await darkInkVerticalSpan(dir, result.filePath, 4.8, 1080, 1920);
    expect(late.$1, greaterThan(early.$1 + 300),
        reason: 'top edge moved ${early.$1} → ${late.$1}');
    expect(late.$2, greaterThan(early.$2 + 300),
        reason: 'bottom edge moved ${early.$2} → ${late.$2}');
  });
}
