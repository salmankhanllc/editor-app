// wave87_tighten_test.dart — WAVE 87's Cut the
// Pauses: the silence log parser, the cut map (spans,
// remap, word drop/shift), the cut graph's arguments,
// and the Direct Clips service driven by fakes —
// proving the tightened render is built from REMAPPED
// timings (the caption strip's own segment list, read
// back by a capturing runner), that the face path
// never runs under the toggle, that a moment with no
// cuttable pause renders exactly as it did before,
// and that OFF is byte-identical to the render from
// before the toggle existed. The sheet's toggle and
// its session persistence are proven at the file's
// end. The end-to-end sync proof on real audio lives
// in wave87_tighten_smoke_test.dart.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/clip_tightener.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/direct_clip_session.dart';
import 'package:editor/engine/face_finder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A runner that also READS the caption strip's
// timeline when the strip encode passes through: the
// encode's looped inputs (state files and their
// lengths, in order) are the strip's timeline made
// visible — the one place a service test can SEE the
// timings the strip was built from, before the work
// folder is cleaned away. (Wave 83 read the concat
// demuxer's list the same way; wave 89's corrected
// recipe carries the timeline in the arguments
// themselves.)
class CapturingRunner extends FakeFfmpegRunner {
  // The strip timelines read, one per strip encode:
  // each entry is (isGap, lengthSeconds) in order.
  final List<List<(bool, double)>> stripLists = [];

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    // The strip encode is the one call that ends at
    // the strip file with its states as looped
    // inputs: read its (-t seconds, -i path) pairs
    // before the fake "render" answers.
    if (arguments.last.endsWith('captions.apng') &&
        arguments.contains('-loop')) {
      final entries = <(bool, double)>[];
      for (var i = 0; i + 7 < arguments.length; i++) {
        if (arguments[i] == '-loop' && arguments[i + 4] == '-t') {
          entries.add((
            arguments[i + 7].contains('caption_gap'),
            double.parse(arguments[i + 5]),
          ));
        }
      }
      stripLists.add(entries);
    }
    return super.run(
      arguments,
      outputPath: outputPath,
      totalDuration: totalDuration,
      onProgress: onProgress,
    );
  }
}

// The fixture moment: ten seconds (100–110 of its
// video) holding three one-second words with long
// pauses between them — alpha at 101–102, bravo at
// 105–106, charlie at 109–110 (window-local 1–2, 5–6,
// 9–10). The pauses a finder would hear: local 2–5
// and 6–9.
ClipMoment fixtureMoment() {
  // One heard word: its own segment, its own timing.
  RecognizedSegment word(String text, int atSecond) {
    return RecognizedSegment(
      text: text,
      start: Duration(seconds: atSecond),
      end: Duration(seconds: atSecond + 1),
      words: [
        RecognizedWord(
          word: text,
          start: Duration(seconds: atSecond),
          end: Duration(seconds: atSecond + 1),
        ),
      ],
    );
  }

  return ClipMoment(
    start: const Duration(seconds: 100),
    end: const Duration(seconds: 110),
    peakAt: const Duration(seconds: 101),
    peakDb: -8,
    louderDb: 22,
    score: 90,
    segments: [word('alpha', 101), word('bravo', 105), word('charlie', 109)],
    title: 'alpha bravo charlie',
  );
}

// The fixture's pauses, window-local, as the fake
// finder answers them.
List<SilenceSpan> fixturePauses() => const [
      SilenceSpan(
        start: Duration(seconds: 2),
        end: Duration(seconds: 5),
      ),
      SilenceSpan(
        start: Duration(seconds: 6),
        end: Duration(seconds: 9),
      ),
    ];

// The service under test, over fakes, writing into
// [dir] — with the pause listener the test hands in.
AppDirectClipService serviceFor(
  Directory dir, {
  required FakeSilenceFinder silenceFinder,
  CapturingRunner? runner,
  FakeClipLayoutService? layoutService,
  FakeFaceFinder? faceFinder,
}) {
  return AppDirectClipService(
    runner: runner ?? CapturingRunner(),
    probe: FakeMediaProbe(),
    momentFinder: FakeMomentFinder(),
    recognizer: FakeCaptionRecognizer(),
    faceFinder: faceFinder ?? FakeFaceFinder(),
    layoutService: layoutService ?? FakeClipLayoutService(dir),
    silenceFinder: silenceFinder,
    filesDirPath: () async => dir.path,
  );
}

// Renders the fixture moment through [service].
Future<MadeClip> renderFixture(
  AppDirectClipService service, {
  bool tighten = false,
}) {
  return service.render(
    sourcePath: '/video.mp4',
    sourceWidth: 640,
    sourceHeight: 360,
    sourceDuration: const Duration(seconds: 200),
    moment: fixtureMoment(),
    title: 'alpha bravo charlie',
    token: DirectClipToken(),
    onProgress: (_, _) {},
    tightenPauses: tighten,
  );
}

// A runner call list with its per-render stamps
// normalised away (the clip/work names carry the
// millisecond the render began): two renders of the
// same moment can then be compared call for call.
List<List<String>> normalised(List<List<String>> calls) {
  return [
    for (final call in calls)
      [
        for (final arg in call)
          arg.replaceAll(RegExp(r'\d{6,}'), 'N'),
      ],
  ];
}

void main() {
  // The scratch folder every service here writes into.
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wave87_tighten_');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  group('the silence log parser', () {
    test('pairs starts and ends, in window-local seconds', () {
      // A log in ffmpeg's own shape: two full pairs.
      const log = '''
[silencedetect @ 0x55] silence_start: 2.003
[silencedetect @ 0x55] silence_end: 5.011 | silence_duration: 3.008
[silencedetect @ 0x55] silence_start: 6.5
[silencedetect @ 0x55] silence_end: 9.25 | silence_duration: 2.75
''';
      final spans = silenceSpansFromLog(
        log,
        windowLength: const Duration(seconds: 10),
      );
      expect(spans, hasLength(2));
      expect(spans[0].start, const Duration(milliseconds: 2003));
      expect(spans[0].end, const Duration(milliseconds: 5011));
      expect(spans[1].start, const Duration(milliseconds: 6500));
      expect(spans[1].end, const Duration(milliseconds: 9250));
    });

    test('a silence still standing at the end closes at the window end',
        () {
      const log = '[silencedetect @ 0x55] silence_start: 8.25\n';
      final spans = silenceSpansFromLog(
        log,
        windowLength: const Duration(seconds: 10),
      );
      expect(spans, hasLength(1));
      expect(spans.single.end, const Duration(seconds: 10));
    });

    test('a stretch under the minimum pause is not a pause', () {
      // A 0.3 s dip: a breath, not dead air.
      const log = '''
[silencedetect @ 0x55] silence_start: 1.0
[silencedetect @ 0x55] silence_end: 1.3 | silence_duration: 0.3
''';
      expect(
        silenceSpansFromLog(log, windowLength: const Duration(seconds: 10)),
        isEmpty,
      );
    });

    test('the detect arguments carry the standing line and length', () {
      final args = silenceDetectArgs(
        '/video.mp4',
        windowStart: const Duration(seconds: 100),
        windowLength: const Duration(seconds: 10),
      );
      expect(args, contains('silencedetect=noise=-45.0dB:d=0.6'));
      // Input seeking to the window, the window's
      // length, the picture dropped.
      expect(args.sublist(0, 5), ['-ss', '100.000', '-t', '10.000', '-i']);
      expect(args, contains('-vn'));
    });
  });

  group('the cut map', () {
    // The fixture's map: window 10, pauses [2,5] + [6,9].
    final removed = fixturePauses();
    const window = Duration(seconds: 10);

    test('kept spans are the speech between the pauses', () {
      final kept = keptSpans(windowLength: window, removed: removed);
      expect(kept, [
        const SilenceSpan(start: Duration.zero, end: Duration(seconds: 2)),
        const SilenceSpan(
          start: Duration(seconds: 5),
          end: Duration(seconds: 6),
        ),
        const SilenceSpan(
          start: Duration(seconds: 9),
          end: Duration(seconds: 10),
        ),
      ]);
      expect(
        tightenedLength(windowLength: window, removed: removed),
        const Duration(seconds: 4),
      );
    });

    test('normalise sorts, clips and merges overlaps', () {
      final messy = normaliseRemovedSpans(
        [
          // Out of order, overlapping, one past the end.
          const SilenceSpan(
            start: Duration(seconds: 6),
            end: Duration(seconds: 12),
          ),
          const SilenceSpan(
            start: Duration(seconds: 2),
            end: Duration(seconds: 5),
          ),
          const SilenceSpan(
            start: Duration(seconds: 4),
            end: Duration(seconds: 7),
          ),
        ],
        windowLength: window,
      );
      expect(messy, [
        const SilenceSpan(
          start: Duration(seconds: 2),
          end: Duration(seconds: 10),
        ),
      ]);
    });

    test('remapTime shifts by what was removed before it', () {
      // Before any cut: unmoved.
      expect(remapTime(const Duration(seconds: 1), removed),
          const Duration(seconds: 1));
      // Inside the first pause: lands on the cut point.
      expect(remapTime(const Duration(seconds: 3), removed),
          const Duration(seconds: 2));
      // Between the pauses: the first pause's 3 s gone.
      expect(remapTime(const Duration(seconds: 5), removed),
          const Duration(seconds: 2));
      expect(
          remapTime(const Duration(milliseconds: 5500), removed),
          const Duration(milliseconds: 2500));
      // After both: 6 s gone.
      expect(remapTime(const Duration(seconds: 10), removed),
          const Duration(seconds: 4));
    });

    test('remapSegments drops cut words and shifts later ones', () {
      // Window-local words: alpha 1–2, a word standing
      // inside the first pause (3–4, dropped), bravo
      // straddling the pause's end (4.5–5.5: its cut
      // part goes, its surviving part stays), charlie
      // 9–10.
      final segments = [
        RecognizedSegment(
          text: 'alpha gone bravo charlie',
          start: const Duration(seconds: 1),
          end: const Duration(seconds: 10),
          words: const [
            RecognizedWord(
              word: 'alpha',
              start: Duration(seconds: 1),
              end: Duration(seconds: 2),
            ),
            RecognizedWord(
              word: 'gone',
              start: Duration(seconds: 3),
              end: Duration(seconds: 4),
            ),
            RecognizedWord(
              word: 'bravo',
              start: Duration(milliseconds: 4500),
              end: Duration(milliseconds: 5500),
            ),
            RecognizedWord(
              word: 'charlie',
              start: Duration(seconds: 9),
              end: Duration(seconds: 10),
            ),
          ],
        ),
      ];
      final remapped = remapSegments(segments, removed: removed);
      expect(remapped, hasLength(1));
      final segment = remapped.single;
      // The dropped word is gone from the text too.
      expect(segment.text, 'alpha bravo charlie');
      expect(segment.start, const Duration(seconds: 1));
      expect(segment.end, const Duration(seconds: 4));
      expect(
        [for (final w in segment.words!) (w.word, w.start, w.end)],
        [
          ('alpha', const Duration(seconds: 1), const Duration(seconds: 2)),
          // Bravo straddled: 4.5–5 was inside the cut,
          // so it stands at the cut point (2) to its
          // remapped end (2.5).
          (
            'bravo',
            const Duration(seconds: 2),
            const Duration(milliseconds: 2500),
          ),
          (
            'charlie',
            const Duration(seconds: 3),
            const Duration(seconds: 4),
          ),
        ],
      );
    });

    test('a segment with no word timings remaps its own window', () {
      // No recogniser timings: the standing split gives
      // the segment's words their shares of its window,
      // and those shares remap like any words — the
      // segment lands whole at its remapped place.
      final remapped = remapSegments(
        const [
          RecognizedSegment(
            text: 'untimed words here',
            start: Duration(seconds: 5),
            end: Duration(seconds: 6),
          ),
        ],
        removed: removed,
      );
      expect(remapped, hasLength(1));
      expect(remapped.single.start, const Duration(seconds: 2));
      expect(remapped.single.end, const Duration(seconds: 3));
      expect(remapped.single.text, 'untimed words here');
      // Its split words ride inside the remapped window.
      final words = remapped.single.words!;
      expect(words.first.start, const Duration(seconds: 2));
      expect(words.last.end, const Duration(seconds: 3));
    });

    test('the effective removals fold a speech sliver into the cut', () {
      // A 50 ms sliver of speech between two pauses:
      // too short to stand as a cut piece, so the kept
      // list skips it — and the effective map must
      // remove it too, or later words would land late.
      final slivered = [
        const SilenceSpan(
          start: Duration(seconds: 2),
          end: Duration(seconds: 5),
        ),
        const SilenceSpan(
          start: Duration(milliseconds: 5050),
          end: Duration(seconds: 9),
        ),
      ];
      final kept = keptSpans(windowLength: window, removed: slivered);
      expect(kept, [
        const SilenceSpan(start: Duration.zero, end: Duration(seconds: 2)),
        const SilenceSpan(
          start: Duration(seconds: 9),
          end: Duration(seconds: 10),
        ),
      ]);
      final effective = effectiveRemovedSpans(
        windowLength: window,
        removed: slivered,
      );
      expect(effective, [
        const SilenceSpan(
          start: Duration(seconds: 2),
          end: Duration(seconds: 9),
        ),
      ]);
      // The map and the kept total agree: 10 − 7 = 3.
      expect(
        tightenedLength(windowLength: window, removed: slivered),
        const Duration(seconds: 3),
      );
      expect(remapTime(const Duration(seconds: 10), effective),
          const Duration(seconds: 3));
    });

    test('the cut graph trims the kept spans and concats them', () {
      final kept = keptSpans(windowLength: window, removed: removed);
      final args = tightenCutArgs(
        sourcePath: '/video.mp4',
        windowStart: const Duration(seconds: 100),
        kept: kept,
        hasAudio: true,
        outputPath: '/out/tightened.mp4',
      );
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(graph, contains('trim=start=0.000:end=2.000'));
      expect(graph, contains('trim=start=5.000:end=6.000'));
      expect(graph, contains('atrim=start=9.000:end=10.000'));
      expect(graph, contains('concat=n=3:v=1:a=1'));
      // Input seeking to the window's start.
      expect(args.sublist(0, 3), ['-ss', '100.000', '-i']);
      // Soundless: no audio leg at all.
      final silent = tightenCutArgs(
        sourcePath: '/video.mp4',
        windowStart: const Duration(seconds: 100),
        kept: kept,
        hasAudio: false,
        outputPath: '/out/tightened.mp4',
      );
      final silentGraph =
          silent[silent.indexOf('-filter_complex') + 1];
      expect(silentGraph, contains('concat=n=3:v=1:a=0'));
      expect(silentGraph, isNot(contains('atrim')));
      expect(silent, isNot(contains('[outa]')));
    });
  });

  group('the service', () {
    test('a tightened render cuts first, then builds the strip from '
        'remapped timings', () async {
      final runner = CapturingRunner();
      final service = serviceFor(
        dir,
        silenceFinder: FakeSilenceFinder(spans: fixturePauses()),
        runner: runner,
      );
      final made = await renderFixture(service, tighten: true);
      expect(made.faceLayout, isFalse);
      // The calls, in order: the tighten cut, the strip
      // encode, the export.
      expect(runner.calls, hasLength(3));
      final cutGraph =
          runner.calls[0][runner.calls[0].indexOf('-filter_complex') + 1];
      expect(cutGraph, contains('concat=n=3:v=1:a=1'));
      // The export reads the tightened file, not the
      // source.
      expect(runner.calls[2].join(' '), contains('tightened.mp4'));
      expect(runner.calls[2].join(' '), isNot(contains('/video.mp4')));
      // The strip's timeline is the REMAPPED one: a 1 s
      // gap, then alpha / bravo / charlie standing back
      // to back at 1–2, 2–3, 3–4 — 4 s in all, where the
      // untightened strip (below) runs 10.
      expect(runner.stripLists, hasLength(1));
      expect(runner.stripLists.single, [
        (true, 1.0),
        (false, 1.0),
        (false, 1.0),
        (false, 1.0),
      ]);
    });

    test('the untightened strip of the same moment runs the full 10 s',
        () async {
      final runner = CapturingRunner();
      final service = serviceFor(
        dir,
        silenceFinder: FakeSilenceFinder(spans: fixturePauses()),
        runner: runner,
      );
      await renderFixture(service);
      // No cut call: the face reading's frame grab, the
      // strip encode and the export — and nothing wrote
      // a tightened file. (The export's own graph spells
      // a one-segment concat of its own; the tightened
      // file's absence is the honest discriminator.)
      expect(runner.calls, hasLength(3));
      expect(runner.calls[0], contains('-frames:v'));
      expect(
        runner.calls.any(
          (call) => call.any((arg) => arg.endsWith('tightened.mp4')),
        ),
        isFalse,
      );
      // Gap, alpha, the long pause as a gap, bravo, the
      // long pause, charlie: the words at their ORIGINAL
      // seconds — the control the tightened list above
      // is measured against.
      expect(runner.stripLists.single, [
        (true, 1.0),
        (false, 1.0),
        (true, 3.0),
        (false, 1.0),
        (true, 3.0),
        (false, 1.0),
      ]);
    });

    test('OFF renders byte-identical arguments to the default render',
        () async {
      // Two services, two runners: one render with the
      // toggle never mentioned, one with it passed OFF.
      final defaultRunner = CapturingRunner();
      final offRunner = CapturingRunner();
      await renderFixture(
        serviceFor(
          dir,
          silenceFinder: FakeSilenceFinder(spans: fixturePauses()),
          runner: defaultRunner,
        ),
      );
      await serviceFor(
        dir,
        silenceFinder: FakeSilenceFinder(spans: fixturePauses()),
        runner: offRunner,
      ).render(
        sourcePath: '/video.mp4',
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 200),
        moment: fixtureMoment(),
        title: 'alpha bravo charlie',
        token: DirectClipToken(),
        onProgress: (_, _) {},
        tightenPauses: false,
      );
      expect(
        normalised(offRunner.calls),
        normalised(defaultRunner.calls),
      );
    });

    test('ON with no cuttable pause renders exactly the OFF render',
        () async {
      final onRunner = CapturingRunner();
      final offRunner = CapturingRunner();
      await renderFixture(
        serviceFor(
          dir,
          silenceFinder: FakeSilenceFinder(),
          runner: onRunner,
        ),
        tighten: true,
      );
      await renderFixture(
        serviceFor(
          dir,
          silenceFinder: FakeSilenceFinder(),
          runner: offRunner,
        ),
      );
      expect(normalised(onRunner.calls), normalised(offRunner.calls));
    });

    test('tighten wins over the face path: no reading, no bake', () async {
      final layout = FakeClipLayoutService(dir);
      final service = serviceFor(
        dir,
        silenceFinder: FakeSilenceFinder(spans: fixturePauses()),
        layoutService: layout,
        // A face stands ready to be found — under the
        // toggle it must never even be asked.
        faceFinder: FakeFaceFinder(
          face: const FaceBox(x: 0.4, y: 0.1, w: 0.2, h: 0.3),
        ),
      );
      final made = await renderFixture(service, tighten: true);
      expect(layout.asks, isEmpty);
      expect(made.faceLayout, isFalse);
      expect(made.faceCheckFailed, isFalse);
    });

    test('a listener that cannot answer fails the clip in plain words',
        () async {
      final service = serviceFor(
        dir,
        silenceFinder: FakeSilenceFinder(
          error: Exception('ffmpeg could not listen for pauses: boom'),
        ),
      );
      await expectLater(
        renderFixture(service, tighten: true),
        throwsA(
          isA<DirectClipException>().having(
            (e) => e.message,
            'message',
            contains('could not be heard'),
          ),
        ),
      );
    });

    test('a moment that is all pause refuses in plain words', () async {
      final service = serviceFor(
        dir,
        silenceFinder: FakeSilenceFinder(
          spans: const [
            SilenceSpan(start: Duration.zero, end: Duration(seconds: 10)),
          ],
        ),
      );
      await expectLater(
        renderFixture(service, tighten: true),
        throwsA(
          isA<DirectClipException>().having(
            (e) => e.message,
            'message',
            contains('all pause'),
          ),
        ),
      );
    });
  });

  group('the session', () {
    test('the toggle standing survives a session round trip', () {
      // A session with the toggle on, written and read
      // back whole.
      final session = DirectClipSession(
        sourcePath: '/video.mp4',
        sourceDurationMs: 200000,
        sourceWidth: 640,
        sourceHeight: 360,
        languageTag: 'en',
        tightenPauses: true,
        analysis: const DirectClipAnalysis(
          moments: [],
          speechFound: false,
          speechNote: null,
        ),
        count: 3,
        tickedStartsMs: const {},
        titles: const {},
        made: const [],
      );
      final back = DirectClipSession.fromJson(session.toJson());
      expect(back.tightenPauses, isTrue);
    });

    test('a session saved before the toggle existed reads as OFF', () {
      // The same JSON with the key simply absent.
      final json = <String, Object?>{
        'sourcePath': '/video.mp4',
        'sourceDurationMs': 200000,
        'sourceWidth': 640,
        'sourceHeight': 360,
        'languageTag': 'en',
        'count': 3,
        'tickedStartsMs': <int>[],
        'titles': <String, String>{},
        'made': <Object?>[],
        'analysis': <String, Object?>{
          'moments': <Object?>[],
          'speechFound': false,
        },
      };
      expect(DirectClipSession.fromJson(json).tightenPauses, isFalse);
    });
  });

  group('the sheet', () {
    // Opens the sheet over a launcher button with the
    // given service and store (the flow tests' shape).
    // The surface stands extra tall: the sheet now
    // carries seven style rows and the pauses toggle
    // above the Find button, and the taps must land on
    // visible widgets.
    Future<void> openSheet(
      WidgetTester tester, {
      required FakeDirectClipService service,
      required FakeDirectClipSessionStore store,
    }) async {
      tester.view.physicalSize = const Size(1080, 3900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    enableDrag: false,
                    builder: (_) => DirectClipsSheet(
                      videoName: 'video.mp4',
                      sourcePath: '/video.mp4',
                      sourceDuration: const Duration(seconds: 3600),
                      sourceWidth: 1920,
                      sourceHeight: 1080,
                      introText: 'Intro words.',
                      service: service,
                      sessionStore: store,
                      useLabel: 'Save to Gallery',
                      closeOnUse: false,
                      onUseClip: (_) async {},
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('the toggle stands, persists, and rides the render',
        (tester) async {
      final service = FakeDirectClipService(
        dir,
        analysis: DirectClipAnalysis(
          moments: [fixtureMoment()],
          speechFound: true,
          speechNote: null,
        ),
      );
      final store = FakeDirectClipSessionStore();
      await openSheet(tester, service: service, store: store);

      // The toggle stands OFF, with its honest line.
      final toggle = find.byKey(const ValueKey('direct-clips-tighten'));
      expect(toggle, findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(
        find.textContaining('cut on the full frame'),
        findsOneWidget,
      );

      // Find the moments, then flip the toggle on.
      await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      // The standing was written into the session.
      expect(store.session?.tightenPauses, isTrue);

      // Make: the render is handed the standing.
      await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
      await tester.pumpAndSettle();
      expect(service.renderTightens, [true]);
    });

    testWidgets('a restored session brings the toggle back on',
        (tester) async {
      // A previous visit over this video, saved with
      // the toggle on.
      final store = FakeDirectClipSessionStore(
        session: DirectClipSession(
          sourcePath: '/video.mp4',
          sourceDurationMs: 3600000,
          sourceWidth: 1920,
          sourceHeight: 1080,
          languageTag: 'en',
          tightenPauses: true,
          analysis: DirectClipAnalysis(
            moments: [fixtureMoment()],
            speechFound: true,
            speechNote: null,
          ),
          count: 3,
          tickedStartsMs: const {},
          titles: const {},
          made: const [],
        ),
      );
      final service = FakeDirectClipService(dir);
      await openSheet(tester, service: service, store: store);
      // The restore lands the standing on the switch.
      final toggle = find.byKey(const ValueKey('direct-clips-tighten'));
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    });
  });
}
