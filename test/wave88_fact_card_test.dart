// wave88_fact_card_test.dart — WAVE 88's Animated
// Fact Card: the fact pool (only facts the app truly
// knows, the two-fact rule), the compact/clock
// formatting, the count-up curve (monotonic, landing
// exactly on the real number), the card's timing
// window (after the title card, after a hook title,
// the short-clip skip), the per-frame animation
// states (staggered rows, the running count), the
// drawn frames themselves, the builder's one extra
// input and step, the Direct Clips service (the card
// rides only when it can stand; OFF byte-identical;
// the Cut the Pauses interplay computed on the
// tightened length), the session's memory of the
// toggle, and the sheet's toggle — its honest line
// both ways and its hand on the render. The
// end-to-end proof on real renders lives in
// wave88_fact_card_smoke_test.dart.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/direct_clip_session.dart';
import 'package:editor/engine/fact_card.dart';
import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/engine/title_png.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// The full fact set, as a channel download hands it
// in: every fact known.
FactCardData fullData() => buildFactCardData(
      title: '  Big Jets of the World  ',
      author: 'Aircraft Weekly',
      viewCount: 1234567,
      sourceDuration: const Duration(seconds: 754),
      sourceWidth: 1920,
      sourceHeight: 1080,
      momentStart: const Duration(seconds: 272),
    );

void main() {
  // The renderer's drawing needs the engine binding
  // (its rasteriser is dart:ui).
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // The real Inter, so the drawn frames carry real
    // glyphs (the test font's identical boxes would
    // make a running count and its resting value
    // pixel-identical — the count's proof needs the
    // true letterforms).
    for (final asset in [
      'assets/fonts/Inter-Regular.ttf',
      'assets/fonts/Inter-Medium.ttf',
      'assets/fonts/Inter-SemiBold.ttf',
      'assets/fonts/Inter-Bold.ttf',
    ]) {
      final loader = FontLoader('Inter')..addFont(rootBundle.load(asset));
      await loader.load();
    }
  });

  group('the fact pool', () {
    test('every known fact stands, in the card\u2019s order', () {
      final data = fullData();
      // The heading is the video's own title, trimmed.
      expect(data.titleLine, 'Big Jets of the World');
      expect(
        [for (final row in data.rows) (row.label, row.restText)],
        [
          ('CHANNEL', 'Aircraft Weekly'),
          ('VIEWS', '1.2M'),
          ('VIDEO LENGTH', '12:34'),
          ('SOURCE SIZE', '1920 × 1080'),
          ('MOMENT AT', '04:32'),
        ],
      );
      // The views row is the counting fact, carrying
      // its raw target.
      expect(data.rows[1].countTo, 1234567);
      expect(data.rows[0].countTo, isNull);
      // Six facts in all: the heading plus five rows.
      expect(data.factCount, 6);
      expect(data.canRender, isTrue);
    });

    test('a fact with no value is omitted, never guessed', () {
      final data = buildFactCardData(
        title: 'A Video',
        author: '   ',
        viewCount: null,
        sourceDuration: Duration.zero,
        sourceWidth: 0,
        sourceHeight: 1080,
        momentStart: const Duration(seconds: 5),
      );
      // Only the moment's place survives as a row.
      expect(
        [for (final row in data.rows) row.label],
        ['MOMENT AT'],
      );
      expect(data.factCount, 2);
      expect(data.canRender, isTrue);
    });

    test('an unstated count (the extractor\u2019s -1 shape) is omitted',
        () {
      final data = buildFactCardData(
        title: null,
        author: null,
        viewCount: -1,
        sourceDuration: null,
        sourceWidth: 640,
        sourceHeight: 360,
        momentStart: null,
      );
      expect(
        [for (final row in data.rows) row.label],
        ['SOURCE SIZE'],
      );
      expect(data.factCount, 1);
      expect(data.canRender, isFalse);
    });

    test('the two-fact rule: one fact is not a card', () {
      // The moment's place alone.
      final momentOnly = buildFactCardData(
        title: null,
        author: null,
        viewCount: null,
        sourceDuration: null,
        sourceWidth: 0,
        sourceHeight: 0,
        momentStart: Duration.zero,
      );
      expect(momentOnly.factCount, 1);
      expect(momentOnly.canRender, isFalse);
      // The title alone.
      final titleOnly = buildFactCardData(
        title: 'Only A Title',
        author: null,
        viewCount: null,
        sourceDuration: null,
        sourceWidth: 0,
        sourceHeight: 0,
        momentStart: null,
      );
      expect(titleOnly.factCount, 1);
      expect(titleOnly.canRender, isFalse);
      // Two rows and no heading still make a card.
      final rowsOnly = buildFactCardData(
        title: null,
        author: 'A Channel',
        viewCount: null,
        sourceDuration: null,
        sourceWidth: 640,
        sourceHeight: 360,
        momentStart: null,
      );
      expect(rowsOnly.titleLine, isNull);
      expect(rowsOnly.factCount, 2);
      expect(rowsOnly.canRender, isTrue);
    });
  });

  group('the formatting', () {
    test('counts wear the channel pages\u2019 compact shape', () {
      expect(formatFactCount(0), '0');
      expect(formatFactCount(950), '950');
      expect(formatFactCount(999), '999');
      expect(formatFactCount(1000), '1K');
      expect(formatFactCount(12300), '12.3K');
      expect(formatFactCount(950000), '950K');
      expect(formatFactCount(1000000), '1M');
      expect(formatFactCount(3400000), '3.4M');
      expect(formatFactCount(1234567), '1.2M');
    });

    test('lengths and places wear a clock', () {
      expect(formatFactClock(Duration.zero), '00:00');
      expect(formatFactClock(const Duration(seconds: 59)), '00:59');
      expect(formatFactClock(const Duration(seconds: 272)), '04:32');
      expect(formatFactClock(const Duration(seconds: 754)), '12:34');
      expect(formatFactClock(const Duration(seconds: 3723)), '1:02:03');
    });
  });

  group('the count-up', () {
    test('starts at nothing and lands exactly on the real number', () {
      expect(factCountUpValue(target: 950000, progress: 0), 0);
      expect(factCountUpValue(target: 950000, progress: -0.5), 0);
      expect(factCountUpValue(target: 950000, progress: 1), 950000);
      expect(factCountUpValue(target: 950000, progress: 1.5), 950000);
      // Half-way through the ease-out run: 1 − 0.5³.
      expect(factCountUpValue(target: 950000, progress: 0.5), 831250);
    });

    test('never runs backwards', () {
      var last = -1;
      for (var p = 0.0; p <= 1.0001; p += 0.01) {
        final value = factCountUpValue(target: 1234567, progress: p);
        expect(value, greaterThanOrEqualTo(last),
            reason: 'the count fell back at progress $p');
        expect(value, lessThanOrEqualTo(1234567));
        last = value;
      }
      expect(last, 1234567);
    });
  });

  group('the window', () {
    test('an ordinary clip: the card stands at 2.5 for its full life',
        () {
      expect(
        factCardWindow(
          clipSeconds: 30,
          hookTitle: false,
          titleCardEndSeconds: 0,
        ),
        (start: 2.5, end: 7.0),
      );
    });

    test('after a title card: never before the card has left', () {
      // The Showcase shape: the style's card ends at
      // 2.0, the base start already clears it.
      expect(
        factCardWindow(
          clipSeconds: 30,
          hookTitle: false,
          titleCardEndSeconds: titleCardSeconds,
        ),
        (start: 2.5, end: 7.0),
      );
      // A longer opening card would push the start
      // to its own end.
      expect(
        factCardWindow(
          clipSeconds: 30,
          hookTitle: false,
          titleCardEndSeconds: 3.25,
        ),
        (start: 3.25, end: 7.75),
      );
    });

    test('after a hook title: the five seconds are the hook\u2019s', () {
      expect(
        factCardWindow(
          clipSeconds: 30,
          hookTitle: true,
          titleCardEndSeconds: 0,
        ),
        (start: 5.0, end: 9.5),
      );
    });

    test('a short clip skips the card honestly', () {
      // Under the standing minimum: no card at all.
      expect(
        factCardWindow(
          clipSeconds: 5.9,
          hookTitle: false,
          titleCardEndSeconds: 0,
        ),
        isNull,
      );
      // Exactly at the minimum: the card stands,
      // shortened to end with the clip.
      expect(
        factCardWindow(
          clipSeconds: 6.0,
          hookTitle: false,
          titleCardEndSeconds: 0,
        ),
        (start: 2.5, end: 6.0),
      );
      // A hook title in a short clip leaves a life
      // too short to read: the card skips rather
      // than flash past.
      expect(
        factCardWindow(
          clipSeconds: 6.5,
          hookTitle: true,
          titleCardEndSeconds: 0,
        ),
        isNull,
      );
      expect(
        factCardWindow(
          clipSeconds: 8.0,
          hookTitle: true,
          titleCardEndSeconds: 0,
        ),
        (start: 5.0, end: 8.0),
      );
    });
  });

  group('the frame states', () {
    // A three-row card: channel, views (counting),
    // moment place.
    FactCardData threeRows() => buildFactCardData(
          title: 'Big Jets of the World',
          author: 'Aircraft Weekly',
          viewCount: 950000,
          sourceDuration: null,
          sourceWidth: 0,
          sourceHeight: 0,
          momentStart: const Duration(seconds: 272),
        );

    test('the first instant: faded out, lowered, no rows yet', () {
      final state = factCardFrameAt(
        threeRows(),
        0,
        lifeSeconds: 4.5,
        width: 1080,
      );
      expect(state.opacity, 0);
      expect(state.rows, isEmpty);
      expect(state.yShiftPx, FactCardMetrics(1080).slideRoom);
    });

    test('the rows land staggered, in order', () {
      final data = threeRows();
      // At 0.4 s only the first row has appeared
      // (its moment is 0.35), part-way through its
      // own fade.
      final early = factCardFrameAt(data, 0.4,
          lifeSeconds: 4.5, width: 1080);
      expect(early.rows, hasLength(1));
      expect(early.rows.single.index, 0);
      expect(early.rows.single.opacity, closeTo(1 / 3, 0.01));
      // The card itself is fully in and risen.
      expect(early.opacity, 1);
      expect(early.yShiftPx, 0);
      // By 1.0 s all three rows stand.
      final later = factCardFrameAt(data, 1.0,
          lifeSeconds: 4.5, width: 1080);
      expect([for (final row in later.rows) row.index], [0, 1, 2]);
    });

    test('the count runs while the card settles, then rests exact',
        () {
      final data = threeRows();
      // The views row appears at 0.53; at 1.0 its
      // count is part-way — its words are NOT the
      // resting count yet.
      final mid = factCardFrameAt(data, 1.0,
          lifeSeconds: 4.5, width: 1080);
      final midViews = mid.rows.firstWhere((row) => row.index == 1);
      expect(midViews.valueText, isNot('950K'));
      expect(midViews.valueText, isNot('0'));
      // Once the count's second is past, the row
      // rests at the true compact count.
      final rest = factCardFrameAt(data, 2.0,
          lifeSeconds: 4.5, width: 1080);
      final restViews = rest.rows.firstWhere((row) => row.index == 1);
      expect(restViews.valueText, '950K');
      expect(restViews.valueText, restViews.fact.restText);
      // A plain fact stands at its resting words
      // from the moment it appears.
      final channel = rest.rows.firstWhere((row) => row.index == 0);
      expect(channel.valueText, 'Aircraft Weekly');
    });

    test('the close is a fade: the last stretch dims', () {
      final state = factCardFrameAt(
        threeRows(),
        4.4,
        lifeSeconds: 4.5,
        width: 1080,
      );
      expect(state.opacity, closeTo(0.25, 0.01));
      // The rows themselves stay solid — the card's
      // fade carries them.
      expect(state.rows, hasLength(3));
      expect(state.rows.last.opacity, 1);
    });
  });

  group('the drawn frames', () {
    // Decodes a drawn frame and counts its bright
    // pixels in a region (the text detector: the
    // panel is near-black, the type is white).
    Future<int> brightIn(
      String path,
      int width,
      int x0,
      int x1,
      int y0,
      int y1,
    ) async {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final raw = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      expect(raw, isNotNull);
      var count = 0;
      for (var y = y0; y < y1; y += 2) {
        for (var x = x0; x < x1; x += 2) {
          final at = (y * width + x) * 4;
          if (raw!.getUint8(at) > 180 &&
              raw.getUint8(at + 1) > 180 &&
              raw.getUint8(at + 2) > 180) {
            count++;
          }
        }
      }
      return count;
    }

    test('frames are band-sized; rows appear staggered; the count '
        'moves', () async {
      final dir = await Directory.systemTemp.createTemp('wave88_frames_');
      addTearDown(() => dir.delete(recursive: true));
      final renderer = TitlePngRenderer();
      final data = fullData();
      // Draws the frame at one instant of the card's
      // life.
      Future<String> frame(double t, String name) =>
          renderer.renderFactCardFrame(
            data: data,
            state: factCardFrameAt(
              data,
              t,
              lifeSeconds: 4.5,
              width: 1080,
            ),
            width: 1080,
            outputPath: '${dir.path}/$name.png',
            accentArgb: 0xFFFFFFFF,
          );

      // The band's size: the export width, the card's
      // own height from the shared metrics.
      final first = await frame(0.2, 'f_first');
      expect(
        await pngSizeOf(first),
        (
          1080,
          FactCardMetrics(1080)
              .bandHeight(rowCount: 5, hasTitle: true)
              .round(),
        ),
      );

      // The rows' region (below the heading block):
      // at 0.2 s no row has appeared — nothing bright
      // stands there; at 2.2 s every row stands.
      const metrics = FactCardMetrics(1080);
      final rowsTop = (metrics.padTop +
              metrics.ruleHeight +
              metrics.gapAfterRule +
              metrics.titleLineHeight +
              metrics.gapAfterTitle)
          .round();
      final bandBottom = metrics
          .bandHeight(rowCount: 5, hasTitle: true)
          .round();
      final earlyBright =
          await brightIn(first, 1080, 60, 1020, rowsTop + 6, bandBottom);
      expect(earlyBright, lessThan(5),
          reason: 'no row stands at 0.2 s, so no type may show');
      final settled = await frame(2.2, 'f_settled');
      final settledBright =
          await brightIn(settled, 1080, 60, 1020, rowsTop + 6, bandBottom);
      expect(settledBright, greaterThan(200),
          reason: 'five rows of type stand once the card settles');

      // The count, mid-climb vs at rest: the views
      // row's value region (row 1, the right side)
      // holds different words at the two instants.
      final viewsCentre =
          rowsTop + (metrics.rowHeight * 1.5).round();
      final mid = await frame(0.83, 'f_mid');
      final midBright = await brightIn(
        mid,
        1080,
        780,
        1010,
        viewsCentre - 26,
        viewsCentre + 26,
      );
      expect(midBright, greaterThan(10),
          reason: 'the running count stands at 0.83 s');
      // The differing pixels between the mid-count
      // frame and the settled one, in that region.
      Future<ByteData> rawOf(String path) async {
        final bytes = await File(path).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        return (await frame.image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
      }

      final midRaw = await rawOf(mid);
      final restRaw = await rawOf(settled);
      var differing = 0;
      for (var y = viewsCentre - 26; y < viewsCentre + 26; y++) {
        for (var x = 780; x < 1010; x++) {
          final at = (y * 1080 + x) * 4;
          if ((midRaw.getUint8(at) - restRaw.getUint8(at)).abs() > 40) {
            differing++;
          }
        }
      }
      expect(differing, greaterThan(40),
          reason: 'the mid-count number differs from the final one');
    });
  });

  group('the builder', () {
    // A one-clip project on the tall canvas — the
    // Direct Clips render's own shape.
    Project oneClipProject() {
      return Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p1080,
        clips: const [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 30),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 30),
            sourceWidth: 1920,
            sourceHeight: 1080,
          ),
        ],
      );
    }

    test('the card is ONE extra input, shifted onto its window', () {
      final builder = FfmpegCommandBuilder();
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
      );
      final carded = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        factCard: const FactCardOverlay(
          filePath: '/work/fact_card.apng',
          startSeconds: 2.5,
          seconds: 4.5,
          topFraction: 0.56,
        ),
      );
      // Exactly one more input in the whole command.
      int inputs(List<String> args) =>
          args.where((arg) => arg == '-i').length;
      expect(inputs(carded), inputs(plain) + 1);
      // The input: the strip, looped and capped at
      // its window (the animated stickers' shape).
      expect(
        carded.join(' '),
        contains('-stream_loop -1 -t 4.500 -i /work/fact_card.apng'),
      );
      // Its step: RGBA, shifted so its first frame
      // lands at the window's start, overlaid at the
      // band's place, enabled only inside the window,
      // and carrying no :shortest (the stickers'
      // measured reason).
      final graph = carded.join(' ');
      expect(graph, contains('format=rgba,setpts=PTS-STARTPTS+2.500/TB'
          '[factcard]'));
      expect(
        graph,
        contains("overlay=x=(W-w)/2:y='0.56*H'"
            ":enable='between(t,2.500,7.000)'"),
      );
      expect(graph, isNot(contains('shortest')));
      // The plain build names no card anywhere.
      expect(plain.join(' '), isNot(contains('fact_card')));
      expect(plain.join(' '), isNot(contains('factcard')));
    });

    test('the card and the title card keep their own inputs and '
        'windows', () {
      final args = FfmpegCommandBuilder().build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        titleCard: const TitleCardOverlay(
          pngPath: '/work/title_card.png',
          seconds: 2,
        ),
        factCard: const FactCardOverlay(
          filePath: '/work/fact_card.apng',
          startSeconds: 2.5,
          seconds: 4.5,
          topFraction: 0.56,
        ),
      );
      final joined = args.join(' ');
      // Both inputs stand, the fact strip after the
      // title card's PNG (the input order's last
      // place).
      expect(
        joined.indexOf('/work/fact_card.apng'),
        greaterThan(joined.indexOf('/work/title_card.png')),
      );
      // Both windows stand in the graph.
      expect(joined, contains("enable='between(t,0,2)'"));
      expect(joined, contains("enable='between(t,2.500,7.000)'"));
    });
  });

  group('the service', () {
    // The scratch folder every service here writes
    // into.
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('wave88_service_');
    });
    tearDown(() async {
      await dir.delete(recursive: true);
    });

    // A thirty-second moment with heard words, at
    // 100–130 of its video.
    ClipMoment longMoment() {
      return ClipMoment(
        start: const Duration(seconds: 100),
        end: const Duration(seconds: 130),
        peakAt: const Duration(seconds: 110),
        peakDb: -8,
        louderDb: 22,
        score: 90,
        segments: const [
          RecognizedSegment(
            text: 'a big moment indeed',
            start: Duration(seconds: 102),
            end: Duration(seconds: 112),
            words: [
              RecognizedWord(
                word: 'a',
                start: Duration(seconds: 102),
                end: Duration(seconds: 104),
              ),
              RecognizedWord(
                word: 'big',
                start: Duration(seconds: 104),
                end: Duration(seconds: 106),
              ),
              RecognizedWord(
                word: 'moment',
                start: Duration(seconds: 106),
                end: Duration(seconds: 108),
              ),
              RecognizedWord(
                word: 'indeed',
                start: Duration(seconds: 108),
                end: Duration(seconds: 112),
              ),
            ],
          ),
        ],
        title: 'a big moment indeed',
      );
    }

    // The service under test, over fakes.
    AppDirectClipService serviceFor({
      FakeFfmpegRunner? runner,
      FakeMediaProbe? probe,
      FakeSilenceFinder? silenceFinder,
    }) {
      return AppDirectClipService(
        runner: runner ?? FakeFfmpegRunner(),
        probe: probe ?? FakeMediaProbe(),
        momentFinder: FakeMomentFinder(),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        silenceFinder: silenceFinder ?? FakeSilenceFinder(),
        filesDirPath: () async => dir.path,
      );
    }

    // Renders the long moment with the given card
    // choices (the full fact set by default).
    Future<MadeClip> renderCard(
      AppDirectClipService service, {
      bool factCard = true,
      ClipStyle? style,
      ClipMoment? moment,
      bool tighten = false,
      String? sourceTitle = 'Big Jets of the World',
      String? sourceAuthor = 'Aircraft Weekly',
      int? sourceViewCount = 950000,
    }) {
      return service.render(
        sourcePath: '/video.mp4',
        sourceWidth: 1920,
        sourceHeight: 1080,
        sourceDuration: const Duration(seconds: 3600),
        moment: moment ?? longMoment(),
        title: 'a big moment indeed',
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: style,
        sourceTitle: sourceTitle,
        sourceAuthor: sourceAuthor,
        tightenPauses: tighten,
        factCard: factCard,
        sourceViewCount: sourceViewCount,
      );
    }

    // A runner call list with its per-render stamps
    // normalised away (the wave 87 helper's shape).
    List<List<String>> normalised(List<List<String>> calls) {
      return [
        for (final call in calls)
          [
            for (final arg in call)
              arg.replaceAll(RegExp(r'\d{6,}'), 'N'),
          ],
      ];
    }

    test('ON: the export gains exactly one input — the card strip',
        () async {
      final onRunner = FakeFfmpegRunner();
      final offRunner = FakeFfmpegRunner();
      await renderCard(serviceFor(runner: onRunner));
      await renderCard(serviceFor(runner: offRunner), factCard: false);
      // The ON render ran one more stage than OFF:
      // the card strip's encode.
      expect(onRunner.calls, hasLength(offRunner.calls.length + 1));
      expect(
        onRunner.calls.any(
          (call) =>
              call.last.endsWith('fact_card.apng') &&
              call.contains('-loop'),
        ),
        isTrue,
        reason: 'the card strip encode should have run',
      );
      // The exports: exactly one more -i when ON, and
      // it is the card strip.
      final onExport = onRunner.calls.last;
      final offExport = offRunner.calls.last;
      int inputs(List<String> args) =>
          args.where((arg) => arg == '-i').length;
      expect(inputs(onExport), inputs(offExport) + 1);
      expect(
        onExport.where((arg) => arg.endsWith('fact_card.apng')),
        hasLength(1),
      );
      // The window: an ordinary clip's card stands at
      // 2.5 for 4.5 s.
      expect(
        onExport.join(' '),
        contains(":enable='between(t,2.500,7.000)'"),
      );
      expect(offExport.join(' '), isNot(contains('fact_card')));
    });

    test('OFF renders byte-identical arguments to the default render',
        () async {
      final defaultRunner = FakeFfmpegRunner();
      final offRunner = FakeFfmpegRunner();
      // One render with the toggle never mentioned,
      // one with it passed OFF.
      await serviceFor(runner: defaultRunner).render(
        sourcePath: '/video.mp4',
        sourceWidth: 1920,
        sourceHeight: 1080,
        sourceDuration: const Duration(seconds: 3600),
        moment: longMoment(),
        title: 'a big moment indeed',
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      await renderCard(serviceFor(runner: offRunner), factCard: false);
      expect(
        normalised(offRunner.calls),
        normalised(defaultRunner.calls),
      );
    });

    test('a hook style holds the card until the hook leaves', () async {
      final runner = FakeFfmpegRunner();
      await renderCard(
        serviceFor(runner: runner),
        style: ClipStyle.punch,
      );
      expect(
        runner.calls.last.join(' '),
        contains(":enable='between(t,5.000,9.500)'"),
      );
    });

    test('a title-card style: the fact card follows the title card',
        () async {
      final runner = FakeFfmpegRunner();
      await renderCard(
        serviceFor(runner: runner),
        style: ClipStyle.showcase,
      );
      final joined = runner.calls.last.join(' ');
      // Both cards ride: the style's own title card
      // over the opening, the fact card after it.
      expect(joined, contains('title_card.png'));
      expect(joined, contains('fact_card.apng'));
      expect(joined, contains(":enable='between(t,2.500,7.000)'"));
    });

    test('too few known facts: no card rides, the render is the OFF '
        'render', () async {
      // A probe that cannot answer, a render handed
      // no title, channel or count, no length and no
      // size: the moment's place is the ONLY fact —
      // under the two-fact rule no card stands.
      final probe = FakeMediaProbe(
        failures: {'/video.mp4': Exception('cannot read')},
      );
      final onRunner = FakeFfmpegRunner();
      final offRunner = FakeFfmpegRunner();
      await serviceFor(runner: onRunner, probe: probe).render(
        sourcePath: '/video.mp4',
        sourceWidth: 0,
        sourceHeight: 0,
        sourceDuration: Duration.zero,
        moment: longMoment(),
        title: 'a big moment indeed',
        token: DirectClipToken(),
        onProgress: (_, _) {},
        factCard: true,
      );
      await serviceFor(runner: offRunner, probe: probe).render(
        sourcePath: '/video.mp4',
        sourceWidth: 0,
        sourceHeight: 0,
        sourceDuration: Duration.zero,
        moment: longMoment(),
        title: 'a big moment indeed',
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      expect(
        normalised(onRunner.calls),
        normalised(offRunner.calls),
      );
    });

    test('a clip too short for a card renders without one', () async {
      final runner = FakeFfmpegRunner();
      await renderCard(
        serviceFor(runner: runner),
        moment: ClipMoment(
          start: const Duration(seconds: 100),
          end: const Duration(seconds: 105),
          peakAt: const Duration(seconds: 102),
          peakDb: -8,
          louderDb: 22,
          score: 90,
          segments: const [],
          title: '',
        ),
      );
      expect(runner.calls.last.join(' '), isNot(contains('fact_card')));
    });

    test('with the pauses cut, the window is computed on the '
        'tightened length', () async {
      // A 12 s moment whose pauses ([2,5] + [6,9]
      // local) tighten it to exactly 6 s: the card's
      // end is the TIGHTENED end (6.0), not the
      // untightened one (7.0).
      final runner = FakeFfmpegRunner();
      await renderCard(
        serviceFor(
          runner: runner,
          silenceFinder: FakeSilenceFinder(
            spans: const [
              SilenceSpan(
                start: Duration(seconds: 2),
                end: Duration(seconds: 5),
              ),
              SilenceSpan(
                start: Duration(seconds: 6),
                end: Duration(seconds: 9),
              ),
            ],
          ),
        ),
        moment: ClipMoment(
          start: const Duration(seconds: 100),
          end: const Duration(seconds: 112),
          peakAt: const Duration(seconds: 101),
          peakDb: -8,
          louderDb: 22,
          score: 90,
          segments: const [
            RecognizedSegment(
              text: 'alpha',
              start: Duration(seconds: 100),
              end: Duration(seconds: 101),
            ),
          ],
          title: 'alpha',
        ),
        tighten: true,
      );
      expect(
        runner.calls.last.join(' '),
        contains(":enable='between(t,2.500,6.000)'"),
      );
    });

    test('tightened under the minimum, the card honestly skips',
        () async {
      // The wave 87 fixture: a 10 s moment tightened
      // to 4 s — under the card's minimum, so no card
      // rides even with the toggle on and every fact
      // known.
      final runner = FakeFfmpegRunner();
      await renderCard(
        serviceFor(
          runner: runner,
          silenceFinder: FakeSilenceFinder(
            spans: const [
              SilenceSpan(
                start: Duration(seconds: 2),
                end: Duration(seconds: 5),
              ),
              SilenceSpan(
                start: Duration(seconds: 6),
                end: Duration(seconds: 9),
              ),
            ],
          ),
        ),
        moment: ClipMoment(
          start: const Duration(seconds: 100),
          end: const Duration(seconds: 110),
          peakAt: const Duration(seconds: 101),
          peakDb: -8,
          louderDb: 22,
          score: 90,
          segments: const [],
          title: '',
        ),
        tighten: true,
      );
      expect(
        runner.calls.any(
          (call) => call.any((arg) => arg.contains('fact_card')),
        ),
        isFalse,
      );
    });
  });

  group('the session', () {
    test('the toggle standing survives a session round trip', () {
      final session = DirectClipSession(
        sourcePath: '/video.mp4',
        sourceDurationMs: 200000,
        sourceWidth: 640,
        sourceHeight: 360,
        languageTag: 'en',
        factCard: true,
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
      expect(back.factCard, isTrue);
    });

    test('a session saved before the toggle existed reads as OFF', () {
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
      expect(DirectClipSession.fromJson(json).factCard, isFalse);
    });
  });

  group('the sheet', () {
    // One spoken moment for the sheet to list.
    ClipMoment sheetMoment() {
      return ClipMoment(
        start: const Duration(seconds: 100),
        end: const Duration(seconds: 130),
        peakAt: const Duration(seconds: 110),
        peakDb: -10,
        louderDb: 20,
        score: 80,
        segments: const [
          RecognizedSegment(
            text: 'a big moment',
            start: Duration(seconds: 102),
            end: Duration(seconds: 112),
          ),
        ],
        title: 'a big moment',
      );
    }

    // Opens the sheet over a launcher button (the
    // flow tests' shape), on a surface tall enough
    // for the whole sheet to stand on screen.
    Future<void> openSheet(
      WidgetTester tester, {
      required FakeDirectClipService service,
      FakeDirectClipSessionStore? store,
      String videoName = 'Big Jets of the World',
      String? sourceAuthor = 'Aircraft Weekly',
      int? sourceViewCount = 950000,
      Duration sourceDuration = const Duration(seconds: 3600),
      int sourceWidth = 1920,
      int sourceHeight = 1080,
    }) async {
      tester.view.physicalSize = const Size(1080, 4200);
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
                      videoName: videoName,
                      sourcePath: '/video.mp4',
                      sourceDuration: sourceDuration,
                      sourceWidth: sourceWidth,
                      sourceHeight: sourceHeight,
                      introText: 'Intro words.',
                      service: service,
                      sessionStore: store,
                      sourceAuthor: sourceAuthor,
                      sourceViewCount: sourceViewCount,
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
      final dir = Directory.systemTemp.createTempSync('wave88_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(
        dir,
        analysis: DirectClipAnalysis(
          moments: [sheetMoment()],
          speechFound: true,
          speechNote: null,
        ),
      );
      final store = FakeDirectClipSessionStore();
      await openSheet(tester, service: service, store: store);

      // The toggle stands OFF, with its honest line.
      final toggle = find.byKey(const ValueKey('direct-clips-fact-card'));
      expect(toggle, findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(
        tester.widget<SwitchListTile>(toggle).onChanged,
        isNotNull,
      );
      expect(
        find.textContaining('Nothing on it is made up'),
        findsOneWidget,
      );

      // Find the moments, then flip the toggle on.
      await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      // The standing was written into the session.
      expect(store.session?.factCard, isTrue);

      // Make: the render is handed the standing and
      // the count the home knew.
      await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
      await tester.pumpAndSettle();
      expect(service.renderFactCards, [true]);
      expect(service.renderViewCounts, [950000]);
    });

    testWidgets('too few facts: the line says so and the switch '
        'sleeps', (tester) async {
      final dir = Directory.systemTemp.createTempSync('wave88_sheet2_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir);
      // A video the sheet knows almost nothing about:
      // no title, no channel, no count, no length, no
      // size — the moment's place is the only fact.
      await openSheet(
        tester,
        service: service,
        videoName: '',
        sourceAuthor: null,
        sourceViewCount: null,
        sourceDuration: Duration.zero,
        sourceWidth: 0,
        sourceHeight: 0,
      );
      final toggle = find.byKey(const ValueKey('direct-clips-fact-card'));
      expect(toggle, findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(tester.widget<SwitchListTile>(toggle).onChanged, isNull);
      expect(
        find.text('Not enough known facts for a card on this video.'),
        findsOneWidget,
      );
    });

    testWidgets('a restored session brings the toggle back on',
        (tester) async {
      final dir = Directory.systemTemp.createTempSync('wave88_sheet3_');
      addTearDown(() => dir.deleteSync(recursive: true));
      // A previous visit over this video, saved with
      // the toggle on.
      final store = FakeDirectClipSessionStore(
        session: DirectClipSession(
          sourcePath: '/video.mp4',
          sourceDurationMs: 3600000,
          sourceWidth: 1920,
          sourceHeight: 1080,
          languageTag: 'en',
          factCard: true,
          analysis: DirectClipAnalysis(
            moments: [sheetMoment()],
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
      final toggle = find.byKey(const ValueKey('direct-clips-fact-card'));
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    });
  });
}
