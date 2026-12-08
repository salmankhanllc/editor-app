// wave93_render_test.dart — WAVE 93's real renders:
// one per template, from fixtures, through the
// REAL pipeline (real ffmpeg, real layout bake),
// with pixel checks for each template's signature
// element:
//   * Duo — the split: the layout bake is asked,
//     and the finished frame's top band is the
//     facecam panel (the source's crimson side),
//     where the same source rendered full-frame
//     (Studio's bundle) shows almost none of it;
//   * Solo — the follow: the travelling disc stays
//     framed to the end of its journey (the wave
//     91 proof's fixture, under Solo's bundle);
//   * Studio — the title card + fact card + large
//     captions: the fact card's frames ride the
//     graph, the card's type stands in the opening
//     frame where the no-card render has none, and
//     the large captions light more of the caption
//     band than the same style's own medium.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/face_finder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/layout_service.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/models/facecam_box.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'wave91_follow_proof_test.dart' as proof;

const ffmpeg = '/usr/bin/ffmpeg';
const ffprobe = '/usr/bin/ffprobe';

// A runner that records every argument list and
// runs it for real.
class RecordingRunner implements FfmpegRunner {
  final FfmpegRunner inner = const ProcessFfmpegRunner(ffmpegPath: ffmpeg);
  final List<List<String>> calls = [];

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) {
    calls.add(arguments);
    return inner.run(
      arguments,
      outputPath: outputPath,
      totalDuration: totalDuration,
      onProgress: onProgress,
    );
  }

  // Every call's -filter_complex graph, joined.
  String get allGraphs => calls
      .map(
        (args) => args.contains('-filter_complex')
            ? args[args.indexOf('-filter_complex') + 1]
            : '',
      )
      .join('\n');

  // Every call's arguments, flattened.
  String get allArgs => calls.map((args) => args.join(' ')).join('\n');
}

// A layout service that records the bake asks and
// bakes for real.
class RecordingLayoutService implements ClipLayoutService {
  RecordingLayoutService(this.inner);
  final ClipLayoutService inner;
  final List<FacecamBox> asks = [];

  @override
  Future<LayoutResult> bake({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration sourceDuration,
    required FacecamBox box,
  }) {
    asks.add(box);
    return inner.bake(
      sourcePath: sourcePath,
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      sourceDuration: sourceDuration,
      box: box,
    );
  }
}

// Builds the two-tone source: crimson on the left
// 30%, deep navy on the right 70%, 1280x720, 8 s,
// with a silent track.
Future<String> makeTwoToneSource(Directory dir) async {
  final path = '${dir.path}/twotone.mp4';
  final result = await Process.run(ffmpeg, [
    '-y',
    '-f', 'lavfi', '-i', 'color=c=0xC0273C:s=384x720:d=8:r=24',
    '-f', 'lavfi', '-i', 'color=c=0x1B2A6B:s=896x720:d=8:r=24',
    '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
    '-filter_complex', '[0:v][1:v]hstack=inputs=2[v]',
    '-map', '[v]', '-map', '2:a',
    '-t', '8',
    '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
    '-c:a', 'aac',
    path,
  ]);
  if (result.exitCode != 0) throw StateError('fixture: ${result.stderr}');
  return path;
}

// Grabs one frame of [videoPath] at [t] seconds
// and decodes it.
var _grabCount = 0;
Future<ui.Image> grabImage(String videoPath, double t, Directory dir) async {
  final png = '${dir.path}/grab_${_grabCount++}.png';
  final result = await Process.run(ffmpeg, [
    '-y', '-ss', '$t', '-i', videoPath, '-frames:v', '1', png,
  ]);
  if (result.exitCode != 0) throw StateError('grab: ${result.stderr}');
  final bytes = await File(png).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  return (await codec.getNextFrame()).image;
}

// The fraction of pixels in the horizontal band
// [y0], [y1] (fractions of the height) that read
// as the fixture's crimson (strong red, little
// blue).
Future<double> crimsonFraction(
  ui.Image image,
  double y0,
  double y1,
) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final bytes = data!.buffer.asUint8List();
  final w = image.width;
  final h = image.height;
  var hits = 0;
  var total = 0;
  for (var y = (h * y0).floor(); y < (h * y1).floor(); y += 2) {
    for (var x = 0; x < w; x += 2) {
      final i = (y * w + x) * 4;
      final r = bytes[i];
      final b = bytes[i + 2];
      total++;
      if (r > 110 && r > b + 40) hits++;
    }
  }
  return hits / total;
}

// The fraction of bright pixels (every channel
// over 170) in the horizontal band [y0], [y1].
Future<double> brightFraction(ui.Image image, double y0, double y1) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final bytes = data!.buffer.asUint8List();
  final w = image.width;
  final h = image.height;
  var hits = 0;
  var total = 0;
  for (var y = (h * y0).floor(); y < (h * y1).floor(); y++) {
    for (var x = 0; x < w; x += 2) {
      final i = (y * w + x) * 4;
      total++;
      if (bytes[i] > 170 && bytes[i + 1] > 170 && bytes[i + 2] > 170) {
        hits++;
      }
    }
  }
  return hits / total;
}

void main() {
  // One service over the real machinery, with the
  // given layout service and runner.
  AppDirectClipService serviceFor(
    Directory dir, {
    required ClipLayoutService layoutService,
    required FfmpegRunner runner,
    required FaceFinder faceFinder,
  }) {
    return AppDirectClipService(
      runner: runner,
      probe: createDefaultProbe(),
      momentFinder: createDefaultMomentFinder(),
      recognizer: FakeCaptionRecognizer(),
      faceFinder: faceFinder,
      layoutService: layoutService,
      filesDirPath: () async => dir.path,
    );
  }

  const moment8 = ClipMoment(
    start: Duration.zero,
    end: Duration(seconds: 8),
    peakAt: Duration(seconds: 4),
    peakDb: -10,
    louderDb: 20,
    score: 65,
    segments: [],
    title: '',
  );

  testWidgets('Duo: the split bakes, and its panel tops the frame',
      (tester) async {
    if (!File(ffmpeg).existsSync()) return;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave93_duo_');
      final source = await makeTwoToneSource(dir);
      final runner = RecordingRunner();
      final layout = RecordingLayoutService(
        AppClipLayoutService(
          runner: createDefaultRunner(),
          probe: createDefaultProbe(),
          filesDirPath: () async => dir.path,
        ),
      );
      final service = serviceFor(
        dir,
        layoutService: layout,
        runner: runner,
        // A face standing in the crimson side.
        faceFinder: FakeFaceFinder(
          face: const FaceBox(x: 0.06, y: 0.3, w: 0.12, h: 0.25),
        ),
      );
      final made = await service.render(
        sourcePath: source,
        sourceWidth: 1280,
        sourceHeight: 720,
        sourceDuration: const Duration(seconds: 8),
        moment: moment8,
        title: 'Duo test',
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.classic,
        layoutChoice: DirectClipLayoutChoice.auto,
      );
      // The bake was asked exactly once: the split
      // stands.
      expect(layout.asks, hasLength(1));
      final frame = await grabImage(made.filePath, 4, dir);
      expect(frame.width, 1080);
      expect(frame.height, 1920);
      final top = await crimsonFraction(frame, 0.02, 0.20);
      // ignore: avoid_print
      print('duo top-band crimson: $top');
      expect(top, greaterThan(0.45));
    });
  });

  testWidgets('contrast: the same source full-frame (Studio\u2019s '
      'framing) shows almost no crimson up top', (tester) async {
    if (!File(ffmpeg).existsSync()) return;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave93_full_');
      final source = await makeTwoToneSource(dir);
      final layout = RecordingLayoutService(
        AppClipLayoutService(
          runner: createDefaultRunner(),
          probe: createDefaultProbe(),
          filesDirPath: () async => dir.path,
        ),
      );
      final service = serviceFor(
        dir,
        layoutService: layout,
        runner: RecordingRunner(),
        faceFinder: FakeFaceFinder(
          face: const FaceBox(x: 0.06, y: 0.3, w: 0.12, h: 0.25),
        ),
      );
      final made = await service.render(
        sourcePath: source,
        sourceWidth: 1280,
        sourceHeight: 720,
        sourceDuration: const Duration(seconds: 8),
        moment: moment8,
        title: 'Full test',
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.showcase,
        layoutChoice: DirectClipLayoutChoice.fullFrame,
      );
      // No bake: the full frame never splits.
      expect(layout.asks, isEmpty);
      final frame = await grabImage(made.filePath, 4, dir);
      final top = await crimsonFraction(frame, 0.02, 0.20);
      // ignore: avoid_print
      print('full-frame top-band crimson: $top');
      expect(top, lessThan(0.10));
    });
  });

  testWidgets('Solo: the disc stays framed under the follow bundle',
      (tester) async {
    if (!File(ffmpeg).existsSync()) return;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave93_solo_');
      final source = await proof.makeDiscSource(dir);
      final service = serviceFor(
        dir,
        layoutService: FakeClipLayoutService(dir),
        runner: createDefaultRunner(),
        faceFinder: proof.DiscFaceFinder(),
      );
      final made = await service.render(
        sourcePath: source,
        sourceWidth: 1280,
        sourceHeight: 720,
        sourceDuration: const Duration(seconds: 12),
        moment: proof.discMoment,
        title: 'Solo test',
        token: DirectClipToken(),
        onProgress: (_, _) {},
        // Solo's bundle: Punch, Follow face,
        // centre captions.
        style: ClipStyle.punch,
        layoutChoice: DirectClipLayoutChoice.followFace,
        captionPlacement: DirectClipCaptionPlacement.centre,
      );
      expect(made.followFramed, isTrue);
      final late = await proof.grabPng(made.filePath, 11, dir, 'late.png');
      final image = await proof.decodeImage(late);
      final band = proof.discInBand(image.bytes, image.width, image.height);
      // ignore: avoid_print
      print('solo late: ${band.count} px, centroid ${band.centroidX}');
      expect(band.count, greaterThan(500));
      expect(band.centroidX, inInclusiveRange(360, 720));
    });
  });

  testWidgets('Studio: title card, fact card, and large captions',
      (tester) async {
    if (!File(ffmpeg).existsSync()) return;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave93_studio_');
      // A plain dark source, 20 s.
      final source = '${dir.path}/studio.mp4';
      final fixture = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'color=c=0x181820:s=1280x720:d=20:r=24',
        '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
        '-map', '0:v', '-map', '1:a', '-t', '20',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac',
        source,
      ]);
      if (fixture.exitCode != 0) {
        throw StateError('fixture: ${fixture.stderr}');
      }
      // Words across the whole moment (captions
      // stand), one per second.
      final words = [
        for (var i = 0; i < 15; i++)
          RecognizedWord(
            word: 'word$i',
            start: Duration(seconds: i),
            end: Duration(seconds: i + 1),
          ),
      ];
      final segment = RecognizedSegment(
        text: words.map((w) => w.word).join(' '),
        start: Duration.zero,
        end: const Duration(seconds: 15),
        words: words,
      );
      final moment = ClipMoment(
        start: Duration.zero,
        end: const Duration(seconds: 15),
        peakAt: const Duration(seconds: 10),
        peakDb: -10,
        louderDb: 20,
        score: 65,
        segments: [segment],
        title: '',
      );
      Future<({MadeClip made, RecordingRunner runner})> render({
        required ClipStyle style,
        required bool fact,
        required CaptionSize? sizeOverride,
      }) async {
        final runner = RecordingRunner();
        final service = serviceFor(
          dir,
          layoutService: FakeClipLayoutService(dir),
          runner: runner,
          faceFinder: FakeFaceFinder(face: null),
        );
        final made = await service.render(
          sourcePath: source,
          sourceWidth: 1280,
          sourceHeight: 720,
          sourceDuration: const Duration(seconds: 20),
          moment: moment,
          title: 'A harbour story',
          token: DirectClipToken(),
          onProgress: (_, _) {},
          style: style,
          sourceTitle: 'The Harbour Show',
          sourceAuthor: 'Harbour FM',
          layoutChoice: DirectClipLayoutChoice.fullFrame,
          factCard: fact,
          captionSizeOverride: sizeOverride,
        );
        return (made: made, runner: runner);
      }

      // A: Studio's whole bundle. B: the same style
      // without the bundle's extras (no fact card,
      // the style's own medium captions). C: a
      // style with NO title card at all (Classic),
      // for the card contrast.
      final bundle = await render(
        style: ClipStyle.showcase,
        fact: true,
        sizeOverride: CaptionSize.large,
      );
      // The service names its output from the
      // moment + title: later renders would land on
      // the same path and overwrite it. Keep each
      // clip aside under its own name.
      final bundlePath = '${dir.path}/studio_bundle.mp4';
      await File(bundle.made.filePath).copy(bundlePath);
      final plain = await render(
        style: ClipStyle.showcase,
        fact: false,
        sizeOverride: null,
      );
      final plainPath = '${dir.path}/studio_plain.mp4';
      await File(plain.made.filePath).copy(plainPath);
      final noCard = await render(
        style: ClipStyle.classic,
        fact: false,
        sizeOverride: null,
      );
      final noCardPath = '${dir.path}/studio_nocard.mp4';
      await File(noCard.made.filePath).copy(noCardPath);
      // The fact card's frames ride Studio's graph
      // — and only Studio's.
      expect(bundle.runner.allArgs, contains('fact_frame_'));
      expect(plain.runner.allArgs, isNot(contains('fact_frame_')));
      // The title card: at t=1 the card's clean
      // type (the show's name + channel) stands in
      // the band under the title zone, where the
      // no-card render (Classic) has nothing.
      final cardFrame = await grabImage(bundlePath, 1, dir);
      final plainFrame = await grabImage(noCardPath, 1, dir);
      final cardBand = await brightFraction(cardFrame, 0.30, 0.58);
      final plainBand = await brightFraction(plainFrame, 0.30, 0.58);
      // ignore: avoid_print
      print('title-card band: studio $cardBand vs nocard $plainBand');
      expect(cardBand, greaterThan(0.004));
      expect(cardBand, greaterThan(plainBand * 3));
      // Large captions: at t=10 a caption stands;
      // the large size lights more of the caption
      // band than the style's own medium.
      final capStudio = await grabImage(bundlePath, 10, dir);
      final capPlain = await grabImage(plainPath, 10, dir);
      final bandStudio = await brightFraction(capStudio, 0.10, 0.45);
      final bandPlain = await brightFraction(capPlain, 0.10, 0.45);
      // ignore: avoid_print
      print('caption band: large $bandStudio vs medium $bandPlain');
      expect(bandStudio, greaterThan(bandPlain * 1.25));
    });
    },
    // The two full renders (title card, fact card,
    // caption strips) are the suite's slowest on
    // this machine: a generous ceiling, honestly
    // named — the render is minutes of real ffmpeg
    // work here, seconds on a phone.
    timeout: const Timeout(Duration(minutes: 30)),
  );
}
