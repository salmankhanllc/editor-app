// wave89_look_smoke_test.dart — WAVE 89's Match a
// Look REAL-FRAME proof: a synthetic reference video
// in a known strong teal (0x008080, hue 180) is read
// by the production look service — its frames grabbed
// by the Direct Clips service's own grabber, decoded
// and measured by the pure matcher — and the produced
// measurement's accent must land teal. This is the
// full flow the match screen runs, against a real
// file, with no part faked except the face reader
// and recogniser the service's constructor asks for
// (neither touches the grabber).
//
// Requires ffmpeg on the machine (present on this VM
// at /usr/bin). Skips itself on machines without it.

import 'dart:io';

import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/look_matcher.dart';
import 'package:editor/engine/look_service.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const ffmpeg = '/usr/bin/ffmpeg';

// A colour's hue in degrees, for the tolerance check
// (the matcher's own conversion, read back).
double hueOf(int argb) {
  return rgbToHsv(
    (argb >> 16) & 0xFF,
    (argb >> 8) & 0xFF,
    argb & 0xFF,
  ).h;
}

// The circular distance between two hues.
double hueDistance(double a, double b) {
  var d = (a - b).abs() % 360;
  if (d > 180) d = 360 - d;
  return d;
}

void main() {
  testWidgets('a teal reference measures teal, end to end',
      (tester) async {
    if (!File(ffmpeg).existsSync()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg not found at /usr/bin.');
      return;
    }
    final results = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave89_look_');
      // The reference: six seconds of strong teal.
      final referencePath = '${dir.path}/reference.mp4';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=0x008080:size=320x180:duration=6:rate=24',
        '-f', 'lavfi', '-i',
        'sine=frequency=200:sample_rate=44100:duration=6',
        '-map', '0:v', '-map', '1:a',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac',
        referencePath,
      ]);
      expect(gen.exitCode, 0, reason: 'reference failed: ${gen.stderr}');

      // The production look service over the Direct
      // Clips service's own frame grabber.
      final clipService = AppDirectClipService(
        runner: createDefaultRunner(),
        probe: createDefaultProbe(),
        momentFinder: createDefaultMomentFinder(),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        filesDirPath: () async => dir.path,
      );
      final lookService = AppLookService(grabFrame: clipService.grabFrame);
      final measurement = await lookService.measure(
        filePath: referencePath,
        duration: const Duration(seconds: 6),
      );
      return (
        accent: measurement.accentArgb,
        colourName: measurement.colourName,
        summary: measurement.summaryLine,
        saturation: measurement.meanSaturation,
      );
    }))!;

    // The accent stands, and its hue is teal's.
    expect(results.accent, isNotNull);
    expect(
      hueDistance(hueOf(results.accent!), 180),
      lessThan(12),
      reason: 'accent was ${results.accent?.toRadixString(16)}',
    );
    expect(results.colourName, contains('teal'));
    expect(results.summary, contains('teal'));
    // The reference is fully saturated: the mean
    // says so.
    expect(results.saturation, greaterThan(0.9));
  });
}
