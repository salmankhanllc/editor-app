// scene_smoke_test.dart — WAVE 79 engine proof with
// the real ffmpeg: the whole 3D Photo Scene pipeline
// (the person probe over a stand-in segmenter, the
// person layer's alphamerge prep, the one render) run
// by the real AppPhotoSceneService over the process
// runner, on a synthetic photo whose "person" is a
// white box and whose background carries a red marker.
//
// The finished file is measured, not eyeballed: the
// white box's left edge and the red marker's right edge
// are both 60 px from the frame's centre in the photo,
// so each layer's travel rate reads straight off the
// rendered frames — (edge displacement / 60) must equal
// (that layer's zoom − 1). The person rides the camera
// (a full-strength Slow Push: zoom − 1 ≈ 0.6 by the
// end); the background rides it at the Depth rate
// (0.45 at full depth: zoom − 1 ≈ 0.27). Equal starting
// distances make the ratio of the two displacements the
// rate itself — the parallax, proven in pixels.
//
// The segmenter is the cutout smoke's stand-in: bright
// = person, a REAL mask PNG per ask from the real
// ffmpeg — everything except ML Kit's judgement is the
// production path.
//
// Requires ffmpeg + ffprobe at /usr/bin (present on
// this VM). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/person_segmenter.dart';
import 'package:editor/engine/scene_light.dart';
import 'package:editor/engine/scene_service.dart';
import 'package:editor/models/scene_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // The photo's geometry (see the header): 320x180; the
  // white "person" box x 100..160, y 40..140 (its left
  // edge 60 px left of centre); the red marker x
  // 190..220, y 75..105 (its right edge 60 px right of
  // centre); the field a dark green.
  const width = 320;
  const rowY = 90;

  // Builds the synthetic photo in [dir]: the green field
  // and the red marker always; the white person box only
  // when [withPerson] (the flat test's photo has none).
  Future<String> makePhoto(Directory dir, {required bool withPerson}) async {
    final path = '${dir.path}/photo.png';
    // The draw chain: the marker, then the person over
    // the field (draw order never overlaps here).
    final draws = StringBuffer(
      'drawbox=x=190:y=75:w=30:h=30:color=red:t=fill',
    );
    if (withPerson) {
      draws.write(
        ',drawbox=x=100:y=40:w=60:h=100:color=white:t=fill',
      );
    }
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=0x2E7D32:size=${width}x180',
      '-vf', draws.toString(),
      '-frames:v', '1',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'photo generation failed: ${gen.stderr}');
    return path;
  }

  // One frame of the video at [path], [seconds] in, as
  // raw RGB bytes (the cutout smoke's dump).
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

  // One pixel as an (r, g, b) triple.
  (int, int, int) pixel(List<int> bytes, int x, int y) {
    final at = (y * width + x) * 3;
    return (bytes[at], bytes[at + 1], bytes[at + 2]);
  }

  // The white person's left edge on the scan row: the
  // first near-white pixel from the left.
  int personLeft(List<int> bytes) {
    for (var x = 0; x < width; x++) {
      final p = pixel(bytes, x, rowY);
      if (p.$1 > 200 && p.$2 > 200 && p.$3 > 200) return x;
    }
    return -1;
  }

  // The red marker's right edge on the scan row: the
  // last red-ish pixel, searched over the frame's right
  // portion (the marker's neighbourhood).
  int markerRight(List<int> bytes) {
    for (var x = width - 1; x >= 150; x--) {
      final p = pixel(bytes, x, rowY);
      if (p.$1 > 150 && p.$2 < 110 && p.$3 < 110) return x;
    }
    return -1;
  }

  // The real service over the real runner and probe,
  // its files folder the scratch dir, the threshold
  // segmenter standing in for the person reader.
  AppPhotoSceneService service(Directory dir) {
    return AppPhotoSceneService(
      runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
      probe: const FfprobeMediaProbe(ffprobePath: ffprobe),
      segmenter: _ThresholdSegmenter(ffmpeg),
      lightRenderer: createDefaultSceneLightRenderer(),
      filesDirPath: () async => dir.path,
    );
  }

  test('a layered scene: the camera moves, and the person '
      'travels faster than the scene behind them', () async {
    // Skip on a machine without the tools.
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      markTestSkipped('ffmpeg/ffprobe not present');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('scene_smoke_');
    try {
      final photo = await makePhoto(dir, withPerson: true);
      final s = service(dir);
      // The probe: the white box is found as the person.
      final probe = await s.probePerson(
        imagePath: photo,
        imageWidth: width,
        imageHeight: 180,
      );
      expect(probe.found, isTrue,
          reason: 'the white box should read as a person');
      // The bake: a full-strength Slow Push (zoom 1 →
      // 1.6) at full Depth (background rate 0.45), 2 s.
      final result = await s.renderScene(
        photoPath: photo,
        photoWidth: width,
        photoHeight: 180,
        maskPath: probe.maskPath,
        settings: const SceneSettings(
          cameraPreset: SceneCameraPreset.slowPush,
          strength: 1,
          depth: 1,
        ),
        duration: const Duration(seconds: 2),
        canvasWidth: width,
        canvasHeight: 180,
        token: SceneCancelToken(),
        onProgress: (_, _) {},
      );
      // The facts: the canvas size, about 2 s, layered.
      expect(result.width, width);
      expect(result.height, 180);
      expect(
        result.duration.inMilliseconds,
        inInclusiveRange(1800, 2200),
      );
      expect(result.layered, isTrue);
      expect(result.hasAudio, isTrue);

      // The frames: near the start the edges stand where
      // the photo put them (the camera is at zoom ~1).
      final early = await frameBytes(result.filePath, 0.1);
      final p0 = personLeft(early);
      final m0 = markerRight(early);
      expect(p0, inInclusiveRange(96, 104),
          reason: 'person edge at rest: $p0');
      expect(m0, inInclusiveRange(214, 224),
          reason: 'marker edge at rest: $m0');
      // Near the end the camera has pushed in: both
      // edges have travelled outward from the centre.
      final late = await frameBytes(result.filePath, 1.9);
      final p1 = personLeft(late);
      final m1 = markerRight(late);
      expect(p1, greaterThanOrEqualTo(0));
      expect(m1, greaterThanOrEqualTo(0));
      // Each layer's rate, read off its edge (see the
      // header): the person at the camera's own rate
      // (~0.6), the background at the Depth rate (~0.27).
      final personRate = (p0 - p1) / 60;
      final bgRate = (m1 - m0) / 60;
      expect(personRate, inInclusiveRange(0.5, 0.7),
          reason: 'person travel rate: $personRate '
              '(edges $p0 -> $p1)');
      expect(bgRate, inInclusiveRange(0.17, 0.37),
          reason: 'background travel rate: $bgRate '
              '(edges $m0 -> $m1)');
      // The parallax itself: the background travelled
      // slower — about the Depth rate (0.45) of the
      // person's travel, and strictly less of it.
      expect(bgRate, lessThan(personRate));
      expect(bgRate / personRate, inInclusiveRange(0.3, 0.62),
          reason: 'rate ratio: ${bgRate / personRate}');
    } finally {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
  });

  test('a flat scene travels at the camera rate whole', () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      markTestSkipped('ffmpeg/ffprobe not present');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('scene_smoke_');
    try {
      // No person box: the bake is asked with no mask,
      // so the photo moves as one picture at the full
      // camera rate.
      final photo = await makePhoto(dir, withPerson: false);
      final result = await service(dir).renderScene(
        photoPath: photo,
        photoWidth: width,
        photoHeight: 180,
        maskPath: null,
        settings: const SceneSettings(
          cameraPreset: SceneCameraPreset.slowPush,
          strength: 1,
        ),
        duration: const Duration(seconds: 2),
        canvasWidth: width,
        canvasHeight: 180,
        token: SceneCancelToken(),
        onProgress: (_, _) {},
      );
      expect(result.layered, isFalse);
      final early = await frameBytes(result.filePath, 0.1);
      final late = await frameBytes(result.filePath, 1.9);
      final m0 = markerRight(early);
      final m1 = markerRight(late);
      // The one picture travels at the camera's rate.
      final rate = (m1 - m0) / 60;
      expect(rate, inInclusiveRange(0.5, 0.7),
          reason: 'flat travel rate: $rate (edges $m0 -> $m1)');
    } finally {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
  });
}

// The threshold segmenter (the cutout smoke's stand-in):
// a real mask per ask, derived from the image's own
// brightness by the real ffmpeg — white where the image
// is bright (the box), black where it is not. The share
// it reports is the box's true share of the frame when
// the box stands (its area over the frame's), else 0 —
// read off the mask it just wrote, by counting its
// bright pixels in a raw dump.
class _ThresholdSegmenter implements PersonSegmenter {
  _ThresholdSegmenter(this.ffmpegPath);

  // The ffmpeg binary the masks are made with.
  final String ffmpegPath;

  @override
  Future<SegmentMaskInfo> segment({
    required String imagePath,
    required String maskPath,
  }) async {
    // The mask: the image greyed, then every pixel
    // pushed to white at over 200 luma and black below.
    final made = await Process.run(ffmpegPath, [
      '-y',
      '-i', imagePath,
      '-vf', "format=gray,lut=y='if(gt(val,200),255,0)'",
      '-frames:v', '1',
      maskPath,
    ]);
    if (made.exitCode != 0) {
      throw SegmenterException('segmenterFailed', '${made.stderr}');
    }
    // The share: dump the mask raw and count its bright
    // bytes (a grey dump is one byte per pixel).
    final dump = await Process.run(
      ffmpegPath,
      ['-i', maskPath, '-f', 'rawvideo', '-pix_fmt', 'gray', '-'],
      stdoutEncoding: null,
    );
    if (dump.exitCode != 0) {
      throw SegmenterException('segmenterFailed', '${dump.stderr}');
    }
    final bytes = dump.stdout as List<int>;
    if (bytes.isEmpty) {
      throw const SegmenterException(
        'segmenterFailed',
        'The person reader produced an empty mask.',
      );
    }
    // The bright pixels over the whole mask.
    var bright = 0;
    for (final b in bytes) {
      if (b > 200) bright++;
    }
    return SegmentMaskInfo(
      width: 320,
      height: 180,
      personFraction: bright / bytes.length,
    );
  }
}
