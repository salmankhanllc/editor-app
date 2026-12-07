// wave90_centre_test.dart — WAVE 90's Centre
// Captions, at the argument level (the fake runner
// records every ffmpeg call; the real-render pixel
// proof lives in wave90_smoke_test.dart):
//   * CENTRE: the caption strip's overlay top is
//     the fraction that centres the MEASURED band
//     on the 1920-tall frame — (1920 − band) / 2
//     over 1920 — read off the strip encode's own
//     canvas height, not a guessed number;
//   * STANDARD (and the default): the export's
//     arguments are byte-identical to each other
//     and carry the standing 0.17 top — the wave 89
//     behaviour, untouched;
//   * FACE-SPLIT FALLBACK: with a face found, the
//     centre choice changes NOTHING — the graph is
//     the split's own, identical to the standard
//     render's, because centre captions would cover
//     the faces the split exists to show.

import 'dart:io';

import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/face_finder.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The spoken moment the renders use: seconds
// 45–75 of a two-minute video, five heard words
// across 47–58 (the wave 83 fixture's own shape).
ClipMoment spokenMoment() {
  return ClipMoment(
    start: const Duration(seconds: 45),
    end: const Duration(seconds: 75),
    peakAt: const Duration(seconds: 50),
    peakDb: -6,
    louderDb: 24,
    score: 90,
    segments: [
      RecognizedSegment(
        text: 'we scored the winning goal',
        start: const Duration(seconds: 47),
        end: const Duration(seconds: 58),
        words: [
          for (var i = 0; i < 5; i++)
            RecognizedWord(
              word: ['we', 'scored', 'the', 'winning', 'goal'][i],
              start: Duration(seconds: 47 + i * 2),
              end: Duration(seconds: 49 + i * 2),
            ),
        ],
      ),
    ],
    title: 'we scored the winning goal',
  );
}

// The service under test, over fakes, writing into
// [dir] (the direct_clip_service_test factory's
// shape).
AppDirectClipService serviceFor(
  Directory dir, {
  FakeFaceFinder? faceFinder,
  required FakeFfmpegRunner runner,
}) {
  return AppDirectClipService(
    runner: runner,
    probe: FakeMediaProbe(),
    momentFinder: FakeMomentFinder(series: const []),
    recognizer: FakeCaptionRecognizer(),
    faceFinder: faceFinder ?? FakeFaceFinder(),
    layoutService: FakeClipLayoutService(dir),
    filesDirPath: () async => dir.path,
  );
}

// One render over a fresh runner; returns the
// runner so its calls can be read.
Future<FakeFfmpegRunner> renderWith(
  Directory dir, {
  DirectClipCaptionPlacement placement =
      DirectClipCaptionPlacement.standard,
  FakeFaceFinder? faceFinder,
}) async {
  final runner = FakeFfmpegRunner();
  final service = serviceFor(dir, faceFinder: faceFinder, runner: runner);
  await service.render(
    sourcePath: '/video.mp4',
    sourceWidth: 1920,
    sourceHeight: 1080,
    sourceDuration: const Duration(seconds: 120),
    moment: spokenMoment(),
    title: 'The goal',
    token: DirectClipToken(),
    onProgress: (_, _) {},
    captionPlacement: placement,
  );
  return runner;
}

// The export call among a render's runner calls:
// the one carrying a filter graph AND ending at
// the clip (the strip encode ends at its .apng).
List<String> exportCallOf(FakeFfmpegRunner runner) {
  return runner.calls.firstWhere(
    (args) =>
        args.contains('-filter_complex') && args.last.endsWith('.mp4'),
  );
}

// The strip encode call: the one ending at the
// captions strip.
List<String> stripCallOf(FakeFfmpegRunner runner) {
  return runner.calls.firstWhere(
    (args) => args.last.endsWith('captions.apng'),
  );
}

// The filter graph of a call.
String graphOf(List<String> args) =>
    args[args.indexOf('-filter_complex') + 1];

// The strip overlay's top fraction in an export
// graph ("[2:v]overlay=x=(W-w)/2:y='0.17*H':…").
double stripTopOf(String graph) {
  final match = RegExp(
    r"\[2:v\]overlay=x=\(W-w\)/2:y='([0-9.]+)\*H'",
  ).firstMatch(graph);
  expect(match, isNotNull, reason: 'no strip overlay in: $graph');
  return double.parse(match!.group(1)!);
}

// The strip canvas height in a strip encode call
// (its pad spells the measured band size).
int stripHeightOf(List<String> stripArgs) {
  final match = RegExp(r'pad=\d+:(\d+):0:0').firstMatch(graphOf(stripArgs));
  expect(match, isNotNull, reason: 'no pad in the strip graph');
  return int.parse(match!.group(1)!);
}

void main() {
  // The scratch folder every service here writes
  // into.
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wave90_centre_');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  testWidgets('centre: the band stands at the frame\u2019s centre',
      (tester) async {
    final runner = await tester.runAsync(
      () => renderWith(
        dir,
        placement: DirectClipCaptionPlacement.centre,
      ),
    );
    final exportArgs = exportCallOf(runner!);
    final graph = graphOf(exportArgs);
    // The band's measured height, from the strip
    // encode's own canvas.
    final bandHeight = stripHeightOf(stripCallOf(runner));
    expect(bandHeight, greaterThan(0));
    // The overlay's top: the fraction that puts
    // THIS band's centre on the frame's centre —
    // top × 1920 + band / 2 == 960, within a couple
    // of pixels (the fraction is printed rounded).
    final top = stripTopOf(graph);
    final bandCentre = top * 1920 + bandHeight / 2;
    expect(bandCentre, closeTo(960, 3));
    // And it is NOT the standing place.
    expect(graph, isNot(contains("y='0.17*H'")));
  });

  testWidgets('standard and the default are byte-identical, at the '
      'standing place', (tester) async {
    final standard = await tester.runAsync(
      () => renderWith(dir, placement: DirectClipCaptionPlacement.standard),
    );
    final byDefault = await tester.runAsync(() => renderWith(dir));
    // Every call, argument for argument — with the
    // scratch files' timestamp stamps normalised
    // (each render names its working files by the
    // millisecond it ran; everything else must
    // match exactly, graphs included).
    String normalise(String arg) =>
        arg.replaceAll(RegExp(r'_\d{10,}'), '_N');
    expect(byDefault!.calls.length, standard!.calls.length);
    for (var i = 0; i < standard.calls.length; i++) {
      expect(
        byDefault.calls[i].map(normalise).toList(),
        standard.calls[i].map(normalise).toList(),
        reason: 'call $i',
      );
    }
    // The standing place, as wave 89 left it.
    final graph = graphOf(exportCallOf(standard));
    expect(
      graph,
      contains("[2:v]overlay=x=(W-w)/2:y='0.17*H':shortest=1"),
    );
  });

  testWidgets('face-split: centre falls back to the split\u2019s own '
      'place', (tester) async {
    // A face stands in the frame: the layout
    // resolves to the split for both renders.
    FakeFaceFinder faces() => FakeFaceFinder(
          face: const FaceBox(x: 0.4, y: 0.1, w: 0.2, h: 0.3),
        );
    final centre = await tester.runAsync(
      () => renderWith(
        dir,
        placement: DirectClipCaptionPlacement.centre,
        faceFinder: faces(),
      ),
    );
    final standard = await tester.runAsync(
      () => renderWith(
        dir,
        placement: DirectClipCaptionPlacement.standard,
        faceFinder: faces(),
      ),
    );
    // The graphs are the same graph: the split's
    // caption place in both, no centre fraction
    // anywhere.
    final centreGraph = graphOf(exportCallOf(centre!));
    final standardGraph = graphOf(exportCallOf(standard!));
    expect(centreGraph, standardGraph);
    expect(centreGraph, isNot(contains("y='0.17*H'")));
  });
}
