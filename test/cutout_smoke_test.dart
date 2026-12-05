// cutout_smoke_test.dart — WAVE 73 engine proof with the
// real ffmpeg: Person Cutout's whole pipeline (frame
// extraction, mask files, the alphamerge composite) run
// by the real AppPersonCutoutService over the process
// runner, on a synthetic clip whose "person" is a white
// box on a green field.
//
// The segmenter is a stand-in with real eyes of a simpler
// kind: it derives the mask from the frame itself with
// ffmpeg (bright = person), writing a REAL mask PNG per
// frame — so everything except ML Kit's judgement is the
// production path: the service, the command builder, the
// runner, the probe. The finished file is then measured,
// not eyeballed: a frame's left side must still be the
// white "person", and its right side must be the chosen
// background colour — proof the person was kept and the
// background really was replaced. The blur background is
// run too: it must land and probe as the same length.
//
// Requires ffmpeg + ffprobe at /usr/bin (present on this
// VM). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/cutout_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/person_segmenter.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/cutout_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // The stand-in segmenter: bright pixels are the person.
  // It writes a REAL mask PNG per frame (a luma threshold
  // over the frame itself) and reports the person's share
  // as one half — the white box is half the frame.
  PersonSegmenter thresholdSegmenter() {
    return _ThresholdSegmenter(ffmpeg);
  }

  // Builds the synthetic source in [dir]: 2 s of green
  // with a white box filling the left half (the "person"),
  // 320x180 at 30 fps, no sound.
  Future<String> makeSource(Directory dir) async {
    final path = '${dir.path}/source.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=green:size=320x180:duration=2:rate=30',
      '-vf', 'drawbox=x=0:y=0:w=160:h=180:color=white:t=fill',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'source generation failed: ${gen.stderr}');
    return path;
  }

  // One pixel of the video at [path], [seconds] in, as an
  // (r, g, b) triple: the frame is dumped as raw RGB and
  // the byte is read straight out of it.
  Future<(int, int, int)> pixelAt(
    String path,
    double seconds,
    int x,
    int y,
    int width,
  ) async {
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
    final bytes = result.stdout as List<int>;
    final at = (y * width + x) * 3;
    return (bytes[at], bytes[at + 1], bytes[at + 2]);
  }

  test('the colour cutout keeps the person and replaces '
      'the background, measured on the real file', () async {
    // Skip on a machine without the tools.
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      markTestSkipped('ffmpeg/ffprobe not present');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('cutout_smoke_');
    try {
      final source = await makeSource(dir);
      // The real service over the real runner and probe,
      // its files folder the scratch dir.
      final service = AppPersonCutoutService(
        runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
        probe: const FfprobeMediaProbe(ffprobePath: ffprobe),
        segmenter: thresholdSegmenter(),
        filesDirPath: () async => dir.path,
      );
      // The bake: the whole 2 s, over the blue swatch.
      final result = await service.cutoutVideo(
        sourcePath: source,
        sourceWidth: 320,
        sourceHeight: 180,
        trimStart: Duration.zero,
        trimEnd: const Duration(seconds: 2),
        settings: const CutoutSettings(
          kind: CutoutBackgroundKind.colour,
          colour: BackgroundColour.blue,
        ),
        token: CutoutCancelToken(),
        onProgress: (_, _) {},
      );
      // The facts: the full frame, about the window long,
      // every frame read with a person found (20 reads at
      // 10 fps over 2 s).
      expect(result.width, 320);
      expect(result.height, 180);
      expect(
        result.duration.inMilliseconds,
        inInclusiveRange(1800, 2200),
      );
      expect(result.framesTotal, inInclusiveRange(18, 22));
      expect(result.framesWithPerson, result.framesTotal);
      expect(result.framesKeptOriginal, 0);
      // The measured proof: at half a second in, the left
      // side is still the white person, and the right side
      // is the blue background (30, 136, 229) — not the
      // green it started as.
      final left = await pixelAt(result.filePath, 0.5, 80, 90, 320);
      expect(left.$1, greaterThan(200), reason: 'person red: $left');
      expect(left.$2, greaterThan(200), reason: 'person green: $left');
      expect(left.$3, greaterThan(200), reason: 'person blue: $left');
      final right = await pixelAt(result.filePath, 0.5, 240, 90, 320);
      expect(right.$1, inInclusiveRange(0, 70),
          reason: 'background red: $right');
      expect(right.$2, inInclusiveRange(100, 175),
          reason: 'background green: $right');
      expect(right.$3, greaterThan(190),
          reason: 'background blue: $right');
    } finally {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
  });

  test('the blur cutout lands and probes at the window length',
      () async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      markTestSkipped('ffmpeg/ffprobe not present');
      return;
    }
    final dir = await Directory.systemTemp.createTemp('cutout_smoke_');
    try {
      final source = await makeSource(dir);
      final service = AppPersonCutoutService(
        runner: const ProcessFfmpegRunner(ffmpegPath: ffmpeg),
        probe: const FfprobeMediaProbe(ffprobePath: ffprobe),
        segmenter: thresholdSegmenter(),
        filesDirPath: () async => dir.path,
      );
      // The bake over the blurred scene (the default).
      final result = await service.cutoutVideo(
        sourcePath: source,
        sourceWidth: 320,
        sourceHeight: 180,
        trimStart: Duration.zero,
        trimEnd: const Duration(seconds: 2),
        settings: const CutoutSettings(),
        token: CutoutCancelToken(),
        onProgress: (_, _) {},
      );
      expect(result.width, 320);
      expect(
        result.duration.inMilliseconds,
        inInclusiveRange(1800, 2200),
      );
      // The person is still the white box on the left; the
      // right side is the scene blurred — green-dominant,
      // NOT the flat blue of the colour test.
      final left = await pixelAt(result.filePath, 0.5, 80, 90, 320);
      expect(left.$1, greaterThan(200), reason: 'person red: $left');
      final right = await pixelAt(result.filePath, 0.5, 240, 90, 320);
      expect(right.$2, greaterThan(right.$3),
          reason: 'blurred scene should stay greenish: $right');
    } finally {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
  });
}

// The threshold segmenter (see the header): a real mask
// per frame, derived from the frame's own brightness by
// the real ffmpeg — white where the frame is bright (the
// box), black where it is not (the field).
class _ThresholdSegmenter implements PersonSegmenter {
  _ThresholdSegmenter(this.ffmpegPath);

  // The ffmpeg binary the masks are made with.
  final String ffmpegPath;

  @override
  Future<SegmentMaskInfo> segment({
    required String imagePath,
    required String maskPath,
  }) async {
    // The mask: the frame greyed, then every pixel pushed
    // to white at over 200 luma and black below it.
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
    // The box is half the frame: the share is one half.
    return const SegmentMaskInfo(
      width: 320,
      height: 180,
      personFraction: 0.5,
    );
  }
}
