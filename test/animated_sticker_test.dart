// animated_sticker_test.dart — WAVE 78: the animated
// stickers' model, painter, service, command-builder and
// state behaviour, exercised without a phone: the spec's
// cache key and names, the placement's JSON round trip
// and the project's lenient read, the painter's measure
// and a rasterised frame's real pixels (the colourway's
// colour must actually be IN the drawing), the service's
// render-once cache and placed copies over a fake runner,
// the builder's looped inputs and overlay steps (and the
// byte-identical build for a stickerless project), and
// the state's one-undo-step placements.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/animated_sticker_service.dart';
import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/sticker_painter.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/placed_sound.dart';
import 'package:editor/models/placed_sticker.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A runner that reports failure with a planted message:
// the service must surface those exact words.
class _FailingRunner implements FfmpegRunner {
  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    return ExportResult(
      success: false,
      outputPath: outputPath,
      errorMessage: 'encode boom',
    );
  }
}

// A one-clip project, ten seconds, landscape 1280x720.
Project _project({List<PlacedSound> sounds = const []}) {
  return Project(
    canvas: CanvasPreset.landscape169,
    quality: ExportQuality.p720,
    clips: [
      Clip(
        id: 'a',
        sourcePath: '/media/clip.mp4',
        fileName: 'clip.mp4',
        sourceDuration: const Duration(seconds: 10),
        trimStart: Duration.zero,
        trimEnd: const Duration(seconds: 10),
        sourceWidth: 1280,
        sourceHeight: 720,
      ),
    ],
    sounds: sounds,
  );
}

void main() {
  // The painter and the service draw through dart:ui: the
  // test engine must be alive for the raster checks.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AnimatedStickerSpec', () {
    test('names and cache keys follow the drawing facts', () {
      // A text spec: the words are its name, quoted.
      final words = AnimatedStickerSpec.textOf(
        '  Wait for it ',
        TextStickerStyle.pop,
        StickerColourway.yellow,
      );
      expect(words.displayName, '"Wait for it"');
      // The key names family, style, colourway and the
      // file-safe words.
      expect(words.cacheKey, 'text_pop_yellow_wait-for-it');
      // A graphic spec: the graphic's name.
      final badge = AnimatedStickerSpec.graphicOf(
        GraphicStickerKind.newBadge,
        StickerColourway.red,
      );
      expect(badge.displayName, 'NEW');
      expect(badge.cacheKey, 'graphic_newBadge_red');
      // The missing-file message speaks singular and plural.
      expect(animatedStickerMissingMessage(1), contains('One animated'));
      expect(animatedStickerMissingMessage(3), contains('3 animated'));
    });
  });

  group('PlacedSticker + Project JSON', () {
    test('a placement round-trips through the project save', () {
      // A placement with a free centre, fully described.
      const placed = PlacedSticker(
        id: 'animsticker-7',
        spec: AnimatedStickerSpec(
          kind: AnimatedStickerKind.text,
          text: 'WOW',
          style: TextStickerStyle.stamp,
          colourway: StickerColourway.teal,
        ),
        renderPath: '/files/stickers/placed/x.apng',
        at: Duration(seconds: 2),
        duration: Duration(seconds: 4),
        position: StickerPositionPreset.bottomRight,
        freeX: 0.7,
        freeY: 0.3,
        sizePercent: 45,
      );
      // Through the project's own save and load.
      final project = Project(clips: const [], animatedStickers: [placed]);
      final loaded = Project.fromJson(project.toJson());
      expect(loaded.animatedStickers, [placed]);
      // The key is always present, even with none.
      final empty = Project(clips: const []);
      expect(empty.toJson()['animatedStickers'], isEmpty);
      expect(Project.fromJson(empty.toJson()).animatedStickers, isEmpty);
    });

    test('a damaged entry is skipped, never fatal', () {
      // A save carrying one good placement and one broken
      // shape: the good one survives, the project loads.
      final good = PlacedSticker(
        id: 'animsticker-1',
        spec: AnimatedStickerSpec.graphicOf(
          GraphicStickerKind.heart,
          StickerColourway.red,
        ),
        renderPath: '/files/stickers/placed/h.apng',
        at: const Duration(seconds: 1),
        duration: const Duration(seconds: 3),
      ).toJson();
      final json = Project(clips: const []).toJson();
      json['animatedStickers'] = [
        {'not': 'a placement'},
        good,
      ];
      final loaded = Project.fromJson(json);
      expect(loaded.animatedStickers, hasLength(1));
      expect(loaded.animatedStickers.single.spec.graphic,
          GraphicStickerKind.heart);
      // A save from before wave 78 (no key at all) loads
      // with no stickers.
      json.remove('animatedStickers');
      expect(Project.fromJson(json).animatedStickers, isEmpty);
    });
  });

  group('StickerPainter', () {
    test('measure gives every spec a real, positive shape', () {
      // Every text style and every graphic measures to a
      // positive size at the render width.
      for (final style in TextStickerStyle.values) {
        final size = StickerPainter.measure(
          AnimatedStickerSpec.textOf('GO', style, StickerColourway.yellow),
          480,
        );
        expect(size.width, greaterThan(0), reason: '$style width');
        expect(size.height, greaterThan(0), reason: '$style height');
        // The canvas hugs the words plus the style's own
        // padding (the stamp's ring room is the widest), so
        // it stays within a sane reach of the render width.
        expect(size.width, lessThanOrEqualTo(480 * 1.5),
            reason: '$style width sanity');
      }
      for (final graphic in GraphicStickerKind.values) {
        final size = StickerPainter.measure(
          AnimatedStickerSpec.graphicOf(graphic, StickerColourway.teal),
          480,
        );
        expect(size.width, 480, reason: '$graphic width');
        expect(size.height, greaterThan(0), reason: '$graphic height');
        // The bell stands a shade taller than wide (its
        // swing room); the rest sit at or under the width.
        expect(size.height, lessThanOrEqualTo(480 * 1.1),
            reason: '$graphic height sanity');
      }
      // Empty words still measure (the sheet shows its
      // hint instead of drawing).
      final empty = StickerPainter.measure(
        AnimatedStickerSpec.textOf('', TextStickerStyle.pop,
            StickerColourway.yellow),
        480,
      );
      expect(empty.height, greaterThan(0));
    });

    testWidgets('every style and graphic paints at the loop ends '
        'and middle without throwing', (tester) async {
      // Paint each spec at t = 0, 0.5 and 1 onto a real
      // canvas: no moment of any loop may throw.
      final specs = <AnimatedStickerSpec>[
        for (final style in TextStickerStyle.values)
          AnimatedStickerSpec.textOf(
              'WOW', style, StickerColourway.purple),
        for (final graphic in GraphicStickerKind.values)
          AnimatedStickerSpec.graphicOf(graphic, StickerColourway.white),
      ];
      for (final spec in specs) {
        final size = StickerPainter.measure(spec, 240);
        for (final t in [0.0, 0.5, 1.0]) {
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder);
          StickerPainter.paint(canvas, spec, size, t);
          final picture = recorder.endRecording();
          // Rasterise under runAsync: toImage is real
          // engine work, which a widget test's fake-async
          // zone would otherwise wait on forever.
          final image = await tester.runAsync(
            () => picture.toImage(size.width.ceil(), size.height.ceil()),
          );
          expect(image!.width, greaterThan(0),
              reason: '${spec.cacheKey} $t');
          image.dispose();
          picture.dispose();
        }
      }
    });

    testWidgets('a rasterised Pop frame carries the colourway colour',
        (tester) async {
      // The proof the painter really draws: the yellow
      // colourway's exact yellow must appear in the frame
      // at full opacity mid-loop.
      final spec = AnimatedStickerSpec.textOf(
        'GO',
        TextStickerStyle.pop,
        StickerColourway.yellow,
      );
      final size = StickerPainter.measure(spec, 480);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      StickerPainter.paint(canvas, spec, size, 0.5);
      final picture = recorder.endRecording();
      // Rasterise under runAsync (real engine work — see
      // the paints test above).
      final image = await tester.runAsync(
        () => picture.toImage(size.width.ceil(), size.height.ceil()),
      );
      final bytes = await tester.runAsync(
        () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      picture.dispose();
      image!.dispose();
      expect(bytes, isNotNull);
      // Scan for the yellow (255, 210, 31) at full alpha —
      // the letters' fill, allowing a hair of rounding.
      var found = false;
      final data = bytes!.buffer.asUint8List();
      for (var i = 0; i + 3 < data.length; i += 4) {
        if (data[i + 3] == 255 &&
            (data[i] - 255).abs() <= 2 &&
            (data[i + 1] - 210).abs() <= 2 &&
            (data[i + 2] - 31).abs() <= 2) {
          found = true;
          break;
        }
      }
      expect(found, isTrue,
          reason: 'the yellow letters must be in the drawing');
    });
  });

  group('AppAnimatedStickerService (fake runner)', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('sticker_service_');
    });
    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('renders once, caches by existence, copies for the project',
        () async {
      // The real service over the fake runner, its files
      // folder the scratch dir.
      final runner = FakeFfmpegRunner();
      final service = AppAnimatedStickerService(
        runner: runner,
        filesDirPath: () async => dir.path,
      );
      final spec = AnimatedStickerSpec.textOf(
        'GO',
        TextStickerStyle.pop,
        StickerColourway.yellow,
      );
      // The first ask renders: one runner call, a file at
      // the cache path, the encode's APNG shape in the args.
      final path = await service.ensureRendered(spec);
      expect(path, '${dir.path}/stickers/${spec.cacheKey}.apng');
      expect(File(path).existsSync(), isTrue);
      expect(runner.calls, hasLength(1));
      expect(runner.calls.single, contains('apng'));
      expect(runner.calls.single, contains('rgba'));
      // The second ask is the cache: no new render.
      final again = await service.ensureRendered(spec);
      expect(again, path);
      expect(runner.calls, hasLength(1));
      // The placed copy is a different, real file.
      final copy = await service.copyForProject(path);
      expect(copy, isNot(path));
      expect(copy, contains('/placed/'));
      expect(File(copy).existsSync(), isTrue);
    });

    test('a failed encode surfaces ffmpeg words and keeps no file',
        () async {
      // The failing runner: the exception carries its
      // message, and no partial file is left to be mistaken
      // for a cached render.
      final service = AppAnimatedStickerService(
        runner: _FailingRunner(),
        filesDirPath: () async => dir.path,
      );
      final spec = AnimatedStickerSpec.graphicOf(
        GraphicStickerKind.bell,
        StickerColourway.red,
      );
      await expectLater(
        service.ensureRendered(spec),
        throwsA(
          isA<AnimatedStickerException>()
              .having((e) => e.message, 'message', 'encode boom'),
        ),
      );
      expect(
        File('${dir.path}/stickers/${spec.cacheKey}.apng').existsSync(),
        isFalse,
      );
    });

    test('no files folder is a plain refusal', () async {
      // A platform that cannot name its files folder: the
      // refusal, never a guessed location.
      final service = AppAnimatedStickerService(
        runner: FakeFfmpegRunner(),
        filesDirPath: () async => null,
      );
      await expectLater(
        service.ensureRendered(
          AnimatedStickerSpec.graphicOf(
            GraphicStickerKind.arrow,
            StickerColourway.yellow,
          ),
        ),
        throwsA(isA<AnimatedStickerException>()),
      );
    });
  });

  group('FfmpegCommandBuilder animated stickers', () {
    // One overlay value, reused.
    AnimatedStickerOverlay overlay({
      double start = 2,
      double duration = 3,
      double cx = 0.5,
      double cy = 0.5,
      int size = 32,
      String path = '/files/stickers/placed/a.apng',
    }) {
      return AnimatedStickerOverlay(
        filePath: path,
        startSeconds: start,
        durationSeconds: duration,
        centerX: cx,
        centerY: cy,
        sizePercent: size,
      );
    }

    test('the looped input and the overlay step are built', () {
      // One sticker on a one-clip project: its input rides
      // after the clip (index 1 here — nothing else rides),
      // looped and capped at its window; its step scales,
      // shifts and centres it inside its window.
      final args = FfmpegCommandBuilder().build(
        project: _project(),
        outputPath: '/tmp/out.mp4',
        animatedStickers: [overlay()],
      );
      // The input: looped, capped at the 3-second window.
      final inputAt = args.indexOf('/files/stickers/placed/a.apng');
      expect(args[inputAt - 5], '-stream_loop');
      expect(args[inputAt - 4], '-1');
      expect(args[inputAt - 3], '-t');
      expect(args[inputAt - 2], '3.000');
      expect(args[inputAt - 1], '-i');
      // The graph: the preparation and the overlay.
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(
        graph,
        contains('[1:v]scale=410:-2,format=rgba,'
            'setpts=PTS-STARTPTS+2.000/TB[astk0]'),
      );
      expect(
        graph,
        contains("[astk0]overlay=x=0.5*W-w/2:y=0.5*H-h/2"
            ":enable='between(t,2.000,5.000)'"),
      );
      // No shortest: the video must not end at the sticker.
      expect(graph, isNot(contains('shortest=1')));
    });

    test('the sticker input follows the placed sounds', () {
      // A project with a placed sound AND a sticker: the
      // sound keeps index 1, the sticker takes 2 — no
      // earlier index moved.
      final project = _project(
        sounds: const [
          PlacedSound(
            id: 'sound-1',
            path: '/files/sfx/placed/pop.wav',
            name: 'Pop',
            at: Duration(seconds: 1),
            duration: Duration(seconds: 1),
          ),
        ],
      );
      final args = FfmpegCommandBuilder().build(
        project: project,
        outputPath: '/tmp/out.mp4',
        animatedStickers: [overlay()],
      );
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(graph, contains('[2:v]scale=410:-2'));
      expect(graph, contains('[astk0]'));
    });

    test('a stickerless build is byte-identical, and an '
        'out-of-window sticker changes nothing', () {
      // The wave's standing promise: projects made before
      // animated stickers existed build exactly as before.
      final plain = FfmpegCommandBuilder().build(
        project: _project(),
        outputPath: '/tmp/out.mp4',
      );
      final explicitEmpty = FfmpegCommandBuilder().build(
        project: _project(),
        outputPath: '/tmp/out.mp4',
        animatedStickers: const [],
      );
      expect(explicitEmpty, plain);
      // A sticker wholly past the video's end is dropped.
      final pastEnd = FfmpegCommandBuilder().build(
        project: _project(),
        outputPath: '/tmp/out.mp4',
        animatedStickers: [overlay(start: 20)],
      );
      expect(pastEnd, plain);
    });

    test('a window past the end is pinned to the video', () {
      // Start 8 + length 5 on a 10-second video: the input
      // is capped at 2 seconds and the enable window ends
      // at 10.000.
      final args = FfmpegCommandBuilder().build(
        project: _project(),
        outputPath: '/tmp/out.mp4',
        animatedStickers: [overlay(start: 8, duration: 5)],
      );
      final inputAt = args.indexOf('/files/stickers/placed/a.apng');
      expect(args[inputAt - 2], '2.000');
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(graph, contains("between(t,8.000,10.000)"));
    });

    test('drafts and GIFs carry the stickers too', () {
      // The wrappers pass the overlays through.
      final draft = FfmpegCommandBuilder().buildDraft(
        project: _project(),
        outputPath: '/tmp/out.mp4',
        animatedStickers: [overlay()],
      );
      expect(draft, contains('/files/stickers/placed/a.apng'));
      final gif = FfmpegCommandBuilder().buildGif(
        project: _project(),
        outputPath: '/tmp/out.gif',
        animatedStickers: [overlay()],
      );
      expect(gif, contains('/files/stickers/placed/a.apng'));
    });
  });

  group('EditorState animated stickers', () {
    // A state with one ten-second clip.
    EditorState seeded() {
      final state = EditorState();
      state.addClips([
        state.makeClip(
          sourcePath: '/media/clip.mp4',
          fileName: 'clip.mp4',
          sourceDuration: const Duration(seconds: 10),
          sourceWidth: 1280,
          sourceHeight: 720,
        ),
      ]);
      return state;
    }

    test('add, update and remove are one undo step each', () {
      final state = seeded();
      final spec = AnimatedStickerSpec.textOf(
        'GO',
        TextStickerStyle.wiggle,
        StickerColourway.teal,
      );
      // Add: pinned, sorted, one step.
      final placed = state.addAnimatedSticker(
        spec: spec,
        renderPath: '/files/stickers/placed/a.apng',
        at: const Duration(seconds: 2),
      );
      expect(placed.id, startsWith('animsticker-'));
      expect(state.project.animatedStickers, [placed]);
      // Update: the size changes, one step.
      state.updateAnimatedSticker(placed.copyWith(sizePercent: 50));
      expect(state.project.animatedStickers.single.sizePercent, 50);
      state.undo();
      expect(state.project.animatedStickers.single.sizePercent,
          PlacedSticker.defaultSizePercent);
      // Remove: one step, and undo restores the placement.
      state.removeAnimatedSticker(placed.id);
      expect(state.project.animatedStickers, isEmpty);
      state.undo();
      expect(state.project.animatedStickers, hasLength(1));
      // Undo the add itself: the timeline is clean again.
      state.undo();
      expect(state.project.animatedStickers, isEmpty);
    });

    test('the facts are pinned on the way in', () {
      final state = seeded();
      // A start past the end lands AT the end; a blink
      // length is floored; a huge size is pinned.
      final placed = state.addAnimatedSticker(
        spec: AnimatedStickerSpec.graphicOf(
          GraphicStickerKind.arrow,
          StickerColourway.yellow,
        ),
        renderPath: '/files/stickers/placed/a.apng',
        at: const Duration(seconds: 99),
        duration: const Duration(milliseconds: 100),
        sizePercent: 99,
      );
      expect(placed.at, const Duration(seconds: 10));
      expect(placed.duration, const Duration(milliseconds: 500));
      expect(placed.sizePercent, PlacedSticker.maxSizePercent);
      // A dragged centre is pinned into the safe margin.
      final dragged = state.addAnimatedSticker(
        spec: placed.spec,
        renderPath: '/files/stickers/placed/b.apng',
        at: Duration.zero,
        freeX: 0.0,
        freeY: 1.0,
      );
      expect(dragged.freeX, 0.05);
      expect(dragged.freeY, 0.95);
      expect(dragged.centerX, 0.05);
    });

    test('unknown ids change nothing', () {
      final state = seeded();
      final before = state.project;
      state.removeAnimatedSticker('animsticker-nope');
      state.updateAnimatedSticker(
        PlacedSticker(
          id: 'animsticker-nope',
          spec: AnimatedStickerSpec.graphicOf(
            GraphicStickerKind.bell,
            StickerColourway.red,
          ),
          renderPath: '/x.apng',
          at: Duration.zero,
          duration: const Duration(seconds: 1),
        ),
      );
      expect(identical(state.project, before), isTrue);
    });
  });
}
