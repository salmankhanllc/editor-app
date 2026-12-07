// wave86_styles_test.dart — WAVE 86's two pro-finish
// styles as DATA (models/clip_style.dart), and the
// render machinery they ride: the builder's zoom
// chains and title-card step, the delayed title, and
// the title renderer's card drawing. The styles are
// definitions; these tests pin the definitions and
// the exact argument shapes they produce, so a future
// style edit cannot quietly change what a shipped
// style means.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/title_png.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

// A one-clip project on the tall canvas, 30 seconds
// of a 1080p source — the Direct Clips render's own
// shape.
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

void main() {
  // The title renderer's drawing needs the engine
  // binding (its rasteriser is dart:ui).
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the style definitions', () {
    test('the picker offers the built-ins, in order', () {
      // Wave 87 added Cinema and Mono at the shelf's
      // end; wave 89 added Royal and Sport after them;
      // the wave 86 five keep their order.
      expect(
        ClipStyle.builtIns.map((s) => s.id),
        [
          'classic',
          'punch',
          'clean',
          'showcase',
          'impact',
          'cinema',
          'mono',
          'royal',
          'sport',
        ],
      );
      expect(ClipStyle.byId('showcase'), ClipStyle.showcase);
      expect(ClipStyle.byId('impact'), ClipStyle.impact);
      // The brand id still names no built-in.
      expect(ClipStyle.byId(ClipStyle.brandId), isNull);
    });

    test('Showcase is the polished card style', () {
      const style = ClipStyle.showcase;
      expect(style.titleCard, isTrue);
      expect(style.zoom, ClipZoomKind.gentle);
      expect(style.grade, VideoFilterPreset.brightClean);
      expect(style.accentArgb, 0xFFFFFFFF);
      expect(style.titleStyle, TitleStyle.solidBar);
      expect(style.titleSize, TitleSize.medium);
      expect(style.captionSize, CaptionSize.medium);
      // The zoom's honest framing, said in the picker.
      expect(style.layout, ClipLayoutPreference.fullFrame);
      expect(style.blurb, contains('full frame'));
      expect(style.blurb, contains('title card'));
    });

    test('Impact is the peak-punch style', () {
      const style = ClipStyle.impact;
      expect(style.titleCard, isFalse);
      expect(style.zoom, ClipZoomKind.punch);
      expect(style.grade, isNull);
      // Electric blue on the Clipper box's black.
      expect(style.accentArgb, 0xFF2979FF);
      expect(style.titleStyle, TitleStyle.clipper);
      expect(style.titleTiming, TitleTiming.first5s);
      // The largest captions the app draws.
      expect(style.captionSize, CaptionSize.large);
      expect(style.layout, ClipLayoutPreference.fullFrame);
      expect(style.blurb, contains('full frame'));
    });

    test('the older styles gained no wave 86 knobs', () {
      // Classic, Punch and Clean render exactly as
      // before: no zoom, no card, no grade.
      for (final style in [
        ClipStyle.classic,
        ClipStyle.punch,
        ClipStyle.clean,
      ]) {
        expect(style.zoom, ClipZoomKind.none, reason: style.id);
        expect(style.titleCard, isFalse, reason: style.id);
        expect(style.grade, isNull, reason: style.id);
      }
    });
  });

  group('the builder\u2019s zoom', () {
    final builder = FfmpegCommandBuilder();

    test('a gentle zoom spells the centred scale/crop', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        zoom: ClipZoom.gentle(span: const Duration(seconds: 30)),
      );
      final graph = args.join(' ');
      // The growth: 1 → 1.12 across the 30 seconds,
      // scaled per frame, cropped back to the canvas
      // around its centre.
      expect(
        graph,
        contains("scale=w='iw*(1+0.12*t/30)':h='ih*(1+0.12*t/30)'"
            ':eval=frame'),
      );
      expect(
        graph,
        contains('crop=1080:1920:'
            "x='0.5*1080*(1+0.12*t/30)-540'"
            ":y='0.5*1920*(1+0.12*t/30)-960'"),
      );
    });

    test('a punch zoom peaks at its named second', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        zoom: ClipZoom.punch(atSeconds: 10),
      );
      final graph = args.join(' ');
      // The triangle: full 18% at t=10, back to 1 at
      // ±0.45 s around it.
      expect(
        graph,
        contains('(1+0.18*max(0,1-abs(t-10)/0.45))'),
      );
    });

    test('a zoom on a multi-clip project is refused', () {
      final two = Project(
        canvas: CanvasPreset.portrait916,
        clips: const [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 5),
            sourceWidth: 1920,
            sourceHeight: 1080,
          ),
          Clip(
            id: 'b',
            sourcePath: '/videos/b.mp4',
            fileName: 'b.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 5),
            sourceWidth: 1920,
            sourceHeight: 1080,
          ),
        ],
      );
      expect(
        () => builder.build(
          project: two,
          outputPath: '/out/final.mp4',
          zoom: ClipZoom.gentle(span: const Duration(seconds: 5)),
        ),
        throwsArgumentError,
      );
    });

    test('no zoom leaves the segment chain untouched', () {
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
      );
      // The standing graph has exactly one scale (the
      // fit's): a zoom would add its own eval=frame one.
      expect(plain.join(' '), isNot(contains('eval=frame')));
    });
  });

  group('the builder\u2019s title card and delayed title', () {
    final builder = FfmpegCommandBuilder();

    test('the card is one input, overlaid at the origin for its window',
        () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        titleCard: const TitleCardOverlay(
          pngPath: '/work/title_card.png',
          seconds: 2,
        ),
      );
      // The card's input: looped for the project's
      // length, like every PNG input.
      final joined = args.join(' ');
      expect(joined, contains('-loop 1 -t 30.000 -i /work/title_card.png'));
      // Its step: the frame's origin, the opening
      // window only.
      expect(
        joined,
        contains("overlay=x=0:y=0:enable='between(t,0,2)':shortest=1"),
      );
    });

    test('a delayed whole-video title opens at its second', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        title: const TitleOverlay(
          pngPath: '/work/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          startSeconds: 2,
        ),
      );
      expect(args.join(' '), contains("enable='gte(t,2)'"));
    });

    test('a delayed hook title opens at its second, closes at its own',
        () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        title: const TitleOverlay(
          pngPath: '/work/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.first5s,
          startSeconds: 2,
        ),
      );
      expect(args.join(' '), contains("enable='between(t,2,5)'"));
    });

    test('an undelayed title keeps its standing window', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        title: const TitleOverlay(
          pngPath: '/work/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
        ),
      );
      // Whole-video, no delay: no enable window at all.
      expect(args.join(' '), isNot(contains("enable='gte")));
      expect(args.join(' '), isNot(contains("enable='between(t,0,")));
    });
  });

  group('the title card drawing', () {
    test('the card is a full-canvas PNG with type in its middle band',
        () async {
      final dir =
          await Directory.systemTemp.createTemp('wave86_card_');
      addTearDown(() => dir.delete(recursive: true));
      final path = await TitlePngRenderer().renderTitleCard(
        title: 'Big Jets of the World',
        author: 'Aircraft Weekly',
        width: 1080,
        height: 1920,
        outputPath: '${dir.path}/card.png',
      );
      // The canvas is the export's own.
      expect(await pngSizeOf(path), (1080, 1920));

      // Decode it and read the alpha: the corners are
      // transparent (the picture shows through), the
      // middle band carries the drawn type.
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final raw = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      expect(raw, isNotNull);
      int alphaAt(int x, int y) =>
          raw!.getUint8((y * 1080 + x) * 4 + 3);
      // The corners: nothing drawn.
      expect(alphaAt(10, 10), 0);
      expect(alphaAt(1070, 1910), 0);
      // The middle band: some pixel of the type block
      // is drawn (the title stands centred on 48% of
      // the height).
      var drawn = 0;
      for (var y = 700; y < 1250; y += 6) {
        for (var x = 100; x < 980; x += 6) {
          if (alphaAt(x, y) > 0) drawn++;
        }
      }
      expect(drawn, greaterThan(20));
    });

    test('a card with no channel draws the title alone', () async {
      final dir =
          await Directory.systemTemp.createTemp('wave86_card2_');
      addTearDown(() => dir.delete(recursive: true));
      // No author: the drawing still lands (the title
      // carries the card by itself).
      final path = await TitlePngRenderer().renderTitleCard(
        title: 'A Title With No Channel',
        author: '',
        width: 1080,
        height: 1920,
        outputPath: '${dir.path}/card.png',
      );
      expect(await pngSizeOf(path), (1080, 1920));
      expect(File(path).lengthSync(), greaterThan(1000));
    });
  });
}
