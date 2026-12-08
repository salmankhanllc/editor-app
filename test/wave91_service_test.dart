// wave91_service_test.dart — WAVE 91 at the
// service seam: the Follow-Face render, its
// fallbacks, and a topic clip's road through the
// standard path.
//
// Pinned: with the Follow face choice and a face
// that moves, the export's graph carries ONE crop
// with its x spelled over t, the bake is never
// asked, and the clip wears followFramed; with no
// face anywhere, the choice falls back to the
// standing framing (no crop, no bake, the flag
// down); a reader that fails mid-sampling latches
// broken like the standing reading's does, and the
// clip carries faceCheckFailed; the Full frame
// choice never asks the reader at all; a zoom
// style beats the choice (no sampling, no crop);
// Follow rides Cut the Pauses on the remapped
// timeline; and a moment shaped around a topic
// match renders through the standard path with
// the builder's window standing on the shaped
// window.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_moments.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/face_finder.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A face reader that hands out a MOVING face: the
// k-th ask (0-based) answers a face centred on
// [centreFor] of k, so a test can walk a face
// across the frame in sampling order.
class MovingFaceFinder implements FaceFinder {
  MovingFaceFinder(this.centreFor);

  // The centre (fraction of width) for the k-th ask.
  final double Function(int k) centreFor;

  // Every frame path asked about, in order.
  final List<String> asks = [];

  @override
  Future<FaceBox?> findFace({required String imagePath}) async {
    asks.add(imagePath);
    final centre = centreFor(asks.length - 1);
    return FaceBox(x: centre - 0.1, y: 0.2, w: 0.2, h: 0.3);
  }
}

// The service under test, over fakes, writing into
// [dir] (the wave 80 helper's shape, with the
// silence seam added).
AppDirectClipService serviceFor(
  Directory dir, {
  required FakeFfmpegRunner runner,
  FaceFinder? faceFinder,
  FakeClipLayoutService? layoutService,
  FakeSilenceFinder? silenceFinder,
}) {
  return AppDirectClipService(
    runner: runner,
    probe: FakeMediaProbe(),
    momentFinder: FakeMomentFinder(series: const []),
    recognizer: FakeCaptionRecognizer(),
    faceFinder: faceFinder ?? FakeFaceFinder(),
    layoutService: layoutService ?? FakeClipLayoutService(dir),
    silenceFinder: silenceFinder,
    filesDirPath: () async => dir.path,
  );
}

// The export call among a render's runner calls:
// the one whose graph fits the source onto the
// tall canvas.
List<String> exportArgs(FakeFfmpegRunner runner, {String? sourcePath}) {
  return runner.calls.firstWhere((args) {
    if (!args.contains('-filter_complex')) return false;
    if (sourcePath != null && !args.contains(sourcePath)) return false;
    final graph = args[args.indexOf('-filter_complex') + 1];
    return graph.contains('scale=1080:1920');
  });
}

// Any runner call whose graph carries [needle].
bool anyGraphContains(FakeFfmpegRunner runner, String needle) {
  return runner.calls.any((args) {
    if (!args.contains('-filter_complex')) return false;
    return args[args.indexOf('-filter_complex') + 1].contains(needle);
  });
}

// The moment every render here makes: 40–70 of a
// 1920x1080 source.
const moment = ClipMoment(
  start: Duration(seconds: 40),
  end: Duration(seconds: 70),
  peakAt: Duration(seconds: 50),
  peakDb: -10,
  louderDb: 20,
  score: 65,
  segments: [],
  title: '',
);

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wave91_service_');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  // Renders [moment] on a fresh service and answers
  // the made clip, the runner and the layout fake.
  Future<({MadeClip made, FakeFfmpegRunner runner, FakeClipLayoutService layout})>
  renderIt(
    WidgetTester tester, {
    FaceFinder? faceFinder,
    DirectClipLayoutChoice layoutChoice = DirectClipLayoutChoice.auto,
    ClipStyle? style,
    bool tightenPauses = false,
    FakeSilenceFinder? silenceFinder,
    ClipMoment theMoment = moment,
  }) async {
    final runner = FakeFfmpegRunner();
    final layout = FakeClipLayoutService(dir);
    final service = serviceFor(
      dir,
      runner: runner,
      faceFinder: faceFinder,
      layoutService: layout,
      silenceFinder: silenceFinder,
    );
    final made = await tester.runAsync(
      () => service.render(
        sourcePath: '/video.mp4',
        sourceWidth: 1920,
        sourceHeight: 1080,
        sourceDuration: const Duration(seconds: 120),
        moment: theMoment,
        title: 'The goal',
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: style,
        tightenPauses: tightenPauses,
        layoutChoice: layoutChoice,
      ),
    );
    return (made: made!, runner: runner, layout: layout);
  }

  testWidgets('follow: a moving face earns the travelling crop',
      (tester) async {
    // The face walks from 0.2 to 0.8 of the width
    // across the moment's 60 samples.
    final faces = MovingFaceFinder((k) => 0.2 + 0.6 * (k / 59));
    final result = await renderIt(
      tester,
      faceFinder: faces,
      layoutChoice: DirectClipLayoutChoice.followFace,
    );
    // The clip wears the follow's mark, and no bake
    // was ever asked (the crop replaced the split).
    expect(result.made.followFramed, isTrue);
    expect(result.made.faceLayout, isFalse);
    expect(result.layout.asks, isEmpty);
    // The sampling asked once per half second of
    // the 30 s moment — and the standing peak-frame
    // reading never ran on top of it.
    expect(faces.asks, hasLength(60));
    // The export's graph: one crop at the head,
    // 606x1080 (the 1080-tall window), x over t.
    final graph =
        exportArgs(result.runner, sourcePath: '/video.mp4')[
            exportArgs(result.runner, sourcePath: '/video.mp4')
                    .indexOf('-filter_complex') +
                1];
    expect(graph, contains("crop=w=606:h=1080:x='if(lt(t,"));
    expect(graph, contains('[fc0]'));
  });

  testWidgets('follow with no face anywhere falls back to Auto\u2019s '
      'outcome', (tester) async {
    final faces = FakeFaceFinder();
    final result = await renderIt(
      tester,
      faceFinder: faces,
      layoutChoice: DirectClipLayoutChoice.followFace,
    );
    // No crop, no bake, no follow mark — the plain
    // full-frame framing, and NOT a failure.
    expect(result.made.followFramed, isFalse);
    expect(result.made.faceCheckFailed, isFalse);
    expect(result.layout.asks, isEmpty);
    expect(anyGraphContains(result.runner, 'crop=w=606'), isFalse);
    // The sampling ran (60 asks), then the standing
    // reading ran too (1 more) — the fallback IS
    // Auto's road.
    expect(faces.asks, hasLength(61));
  });

  testWidgets('follow with a failing reader: latched broken, the clip '
      'flagged', (tester) async {
    final faces = FakeFaceFinder(error: StateError('detector died'));
    final runner = FakeFfmpegRunner();
    final service = serviceFor(dir, runner: runner, faceFinder: faces);
    Future<MadeClip> render() => tester.runAsync(
          () => service.render(
            sourcePath: '/video.mp4',
            sourceWidth: 1920,
            sourceHeight: 1080,
            sourceDuration: const Duration(seconds: 120),
            moment: moment,
            title: 'The goal',
            token: DirectClipToken(),
            onProgress: (_, _) {},
            layoutChoice: DirectClipLayoutChoice.followFace,
          ),
        ).then((made) => made!);
    final first = await render();
    // The first sample failed the sampling: the
    // clip landed full-frame WITH the failure flag.
    expect(first.followFramed, isFalse);
    expect(first.faceCheckFailed, isTrue);
    expect(faces.asks, hasLength(1));
    // A second render on the same service never
    // asks the reader again, and lands flagged too.
    final second = await render();
    expect(second.faceCheckFailed, isTrue);
    expect(faces.asks, hasLength(1));
  });

  testWidgets('full frame: the reader is never asked', (tester) async {
    final faces = FakeFaceFinder(
      face: const FaceBox(x: 0.4, y: 0.1, w: 0.2, h: 0.3),
    );
    final result = await renderIt(
      tester,
      faceFinder: faces,
      layoutChoice: DirectClipLayoutChoice.fullFrame,
    );
    expect(faces.asks, isEmpty);
    expect(result.layout.asks, isEmpty);
    expect(result.made.faceLayout, isFalse);
    expect(result.made.followFramed, isFalse);
  });

  testWidgets('a zoom style beats the follow choice', (tester) async {
    final faces = MovingFaceFinder((_) => 0.5);
    final result = await renderIt(
      tester,
      faceFinder: faces,
      layoutChoice: DirectClipLayoutChoice.followFace,
      style: ClipStyle.impact,
    );
    // No sampling, no crop: the style's full frame
    // (and its zoom) stand, as the sheet's line
    // promises.
    expect(faces.asks, isEmpty);
    expect(result.made.followFramed, isFalse);
    expect(anyGraphContains(result.runner, '[fc0]'), isFalse);
  });

  testWidgets('follow rides Cut the Pauses on the remapped timeline',
      (tester) async {
    final faces = MovingFaceFinder((k) => 0.3 + 0.4 * (k / 51));
    final result = await renderIt(
      tester,
      faceFinder: faces,
      layoutChoice: DirectClipLayoutChoice.followFace,
      tightenPauses: true,
      silenceFinder: FakeSilenceFinder(
        spans: const [
          SilenceSpan(
            start: Duration(seconds: 8),
            end: Duration(seconds: 12),
          ),
        ],
      ),
    );
    // The tightened moment is 26 s: the sampling ran
    // on the tightened file (52 half-seconds), and
    // the crop stands in its export.
    expect(faces.asks, hasLength(52));
    expect(result.made.followFramed, isTrue);
    expect(
      anyGraphContains(result.runner, "crop=w=606:h=1080:x='if(lt(t,"),
      isTrue,
    );
  });

  testWidgets('a topic clip renders through the standard path, its '
      'window on the shaped window', (tester) async {
    // A sentence standing 280–340 in a 900 s video,
    // and the moment a topic match at its middle
    // shapes (see the topic tests for the shaping
    // itself).
    final sentence = RecognizedSegment(
      text: 'the harbour lights were fading',
      start: const Duration(seconds: 280),
      end: const Duration(seconds: 340),
      words: [
        for (var i = 0; i < 5; i++)
          RecognizedWord(
            word: ['the', 'harbour', 'lights', 'were', 'fading'][i],
            start: Duration(seconds: 280 + i * 12),
            end: Duration(seconds: 292 + i * 12),
          ),
      ],
    );
    final topicMoment = momentAroundMatch(
      matchStart: const Duration(seconds: 304),
      matchEnd: const Duration(seconds: 316),
      sourceDuration: const Duration(seconds: 900),
      segments: [sentence],
    );
    expect(topicMoment.start, const Duration(seconds: 280));
    expect(topicMoment.end, const Duration(seconds: 340));
    final runner = FakeFfmpegRunner();
    final service = serviceFor(dir, runner: runner);
    final made = await tester.runAsync(
      () => service.render(
        sourcePath: '/video.mp4',
        sourceWidth: 1920,
        sourceHeight: 1080,
        sourceDuration: const Duration(seconds: 900),
        moment: topicMoment,
        title: topicMoment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      ),
    );
    expect(made, isNotNull);
    // The standard path's window: the export seeks
    // the shaped window and takes its length.
    final args = exportArgs(runner, sourcePath: '/video.mp4');
    expect(args[args.indexOf('-ss') + 1], '280.000');
    expect(args[args.indexOf('-t') + 1], '60.000');
  });
}
