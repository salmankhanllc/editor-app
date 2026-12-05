// scene_service_test.dart — WAVE 79 service proof: the
// 3D Photo Scene bake's pipeline decisions through the
// app's fakes — the person probe (found / not found /
// the reader could not answer, and what each keeps),
// the frame grab, the render (flat and layered, its
// stage calls and progress), the spoken refusals, the
// mask's consumption however the bake ends, and the
// cancel.

import 'dart:io';

import 'package:editor/engine/scene_light.dart';
import 'package:editor/engine/scene_service.dart';
import 'package:editor/models/scene_settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A light painter that never paints: it writes dummy
// bytes at the asked path and records every ask (kind
// and size), so the service's light stage can be
// asserted without a canvas.
class _FakeLightRenderer implements SceneLightRenderer {
  // Every (kind, width, height) asked, in order.
  final List<(SceneLightKind, int, int)> asks = [];

  @override
  Future<void> render({
    required SceneLightKind kind,
    required int width,
    required int height,
    required String outputPath,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((kind, width, height));
    // The dummy picture: a real file with a few bytes.
    await File(outputPath).writeAsBytes(const [1, 2, 3]);
  }
}

void main() {
  // The scratch folder each test builds its world in.
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('scene_service_');
  });

  tearDown(() async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  // A service over the fakes, its files folder the
  // scratch dir, the segmenter scripted per test.
  AppPhotoSceneService service({
    FakeFfmpegRunner? runner,
    FakePersonSegmenter? segmenter,
    _FakeLightRenderer? light,
  }) {
    return AppPhotoSceneService(
      runner: runner ?? FakeFfmpegRunner(),
      probe: FakeMediaProbe(),
      segmenter: segmenter ?? FakePersonSegmenter(),
      lightRenderer: light ?? _FakeLightRenderer(),
      filesDirPath: () async => dir.path,
    );
  }

  // A photo file for the asks (its bytes never matter:
  // the fakes do not read it).
  Future<String> photo() async {
    final file = File('${dir.path}/photo.jpg');
    await file.writeAsBytes(const [1, 2, 3]);
    return file.path;
  }

  // The probe folders standing in the scene folder.
  List<Directory> probeDirs() {
    final scene = Directory('${dir.path}/scene');
    if (!scene.existsSync()) return const [];
    return scene
        .listSync()
        .whereType<Directory>()
        .where((d) => d.path.contains('probe-'))
        .toList();
  }

  group('the person probe', () {
    test('a found person keeps the mask for the bake', () async {
      // The reader says the person covers 40% of the frame.
      final probe = await service(
        segmenter: FakePersonSegmenter(fractions: const [0.4]),
      ).probePerson(
        imagePath: await photo(),
        imageWidth: 800,
        imageHeight: 600,
      );
      expect(probe.found, isTrue);
      expect(probe.personFraction, 0.4);
      expect(probe.note, isNull);
      // The mask stands, in its probe folder, kept.
      expect(probe.maskPath, isNotNull);
      expect(File(probe.maskPath!).existsSync(), isTrue);
      expect(probeDirs().length, 1);
    });

    test('nobody found: the probe folder is thrown away', () async {
      // A share under the cutout's own person line.
      final probe = await service(
        segmenter: FakePersonSegmenter(fractions: const [0.001]),
      ).probePerson(
        imagePath: await photo(),
        imageWidth: 800,
        imageHeight: 600,
      );
      expect(probe.found, isFalse);
      expect(probe.maskPath, isNull);
      expect(probe.note, isNull);
      // Nothing is kept for a bake that has no layers.
      expect(probeDirs(), isEmpty);
    });

    test('a reader that cannot answer says so in the note', () async {
      // The segmenter throws its named failure.
      final probe = await service(
        segmenter: FakePersonSegmenter(failAt: const {0}),
      ).probePerson(
        imagePath: await photo(),
        imageWidth: 800,
        imageHeight: 600,
      );
      expect(probe.found, isFalse);
      expect(probe.maskPath, isNull);
      // Its own words ride in the note — never a silent
      // empty mask.
      expect(probe.note, 'The person reader failed.');
      expect(probeDirs(), isEmpty);
    });

    test('discardProbe throws a kept mask away', () async {
      final s = service(
        segmenter: FakePersonSegmenter(fractions: const [0.4]),
      );
      final probe = await s.probePerson(
        imagePath: await photo(),
        imageWidth: 800,
        imageHeight: 600,
      );
      expect(probeDirs().length, 1);
      await s.discardProbe(probe.maskPath);
      expect(probeDirs(), isEmpty);
      // A null discard is a quiet no-op.
      await s.discardProbe(null);
    });
  });

  group('the frame grab', () {
    test('grabs through the builder and answers the path', () async {
      final runner = FakeFfmpegRunner();
      final path = await service(runner: runner).grabFrame(
        videoPath: 'clip.mp4',
        at: const Duration(seconds: 2),
      );
      // One run, the grab's own arguments.
      expect(runner.calls.length, 1);
      expect(runner.calls.single, contains('-ss'));
      expect(runner.calls.single, contains('clip.mp4'));
      // The frame file stands where the answer says.
      expect(File(path).existsSync(), isTrue);
    });
  });

  group('the render', () {
    test('a flat scene runs one command and answers the probed facts',
        () async {
      final runner = FakeFfmpegRunner();
      final stages = <String>[];
      final result = await service(runner: runner).renderScene(
        photoPath: await photo(),
        photoWidth: 800,
        photoHeight: 600,
        maskPath: null,
        settings: const SceneSettings(),
        duration: const Duration(seconds: 5),
        canvasWidth: 640,
        canvasHeight: 360,
        token: SceneCancelToken(),
        onProgress: (_, stage) => stages.add(stage),
      );
      // One run: the render itself (no person to prep,
      // no light to draw).
      expect(runner.calls.length, 1);
      // The facts are the probe's answers about the file.
      expect(result.width, 1280);
      expect(result.height, 720);
      expect(result.hasAudio, isTrue);
      expect(result.layered, isFalse);
      expect(File(result.filePath).existsSync(), isTrue);
      // The stages spoke, in order, ending at Done.
      expect(stages.first, 'Preparing the layers');
      expect(stages.last, 'Done');
    });

    test('a layered scene preps the person, draws the sweep wide, '
        'and consumes the mask', () async {
      final runner = FakeFfmpegRunner();
      final light = _FakeLightRenderer();
      final s = service(runner: runner, light: light);
      // A real probe first, so the mask and its folder
      // are the genuine article.
      final probe = await s.probePerson(
        imagePath: await photo(),
        imageWidth: 800,
        imageHeight: 600,
      );
      expect(probe.found, isTrue);
      final result = await s.renderScene(
        photoPath: await photo(),
        photoWidth: 800,
        photoHeight: 600,
        maskPath: probe.maskPath,
        settings: const SceneSettings(
          depth: 0.8,
          light: SceneLightKind.goldenSweep,
        ),
        duration: const Duration(seconds: 5),
        canvasWidth: 640,
        canvasHeight: 360,
        token: SceneCancelToken(),
        onProgress: (_, _) {},
      );
      expect(result.layered, isTrue);
      // Two runs after the probe's: the person prep and
      // the render.
      expect(runner.calls.length, 3);
      // The sweep was drawn twice the canvas wide.
      expect(light.asks, [(SceneLightKind.goldenSweep, 1280, 360)]);
      // The mask's folder was consumed by the bake.
      expect(probeDirs(), isEmpty);
    });

    test('a scene past the spoken minute is refused, mask still consumed',
        () async {
      final s = service();
      final probe = await s.probePerson(
        imagePath: await photo(),
        imageWidth: 800,
        imageHeight: 600,
      );
      await expectLater(
        s.renderScene(
          photoPath: await photo(),
          photoWidth: 800,
          photoHeight: 600,
          maskPath: probe.maskPath,
          settings: const SceneSettings(),
          duration: const Duration(seconds: 61),
          canvasWidth: 640,
          canvasHeight: 360,
          token: SceneCancelToken(),
          onProgress: (_, _) {},
        ),
        throwsA(
          isA<SceneException>().having(
            (e) => e.message,
            'message',
            contains('up to a minute'),
          ),
        ),
      );
      // Refused or not, the handed mask is consumed.
      expect(probeDirs(), isEmpty);
    });

    test('an unknown photo size is refused in words', () async {
      await expectLater(
        service().renderScene(
          photoPath: await photo(),
          photoWidth: 0,
          photoHeight: 0,
          maskPath: null,
          settings: const SceneSettings(),
          duration: const Duration(seconds: 5),
          canvasWidth: 640,
          canvasHeight: 360,
          token: SceneCancelToken(),
          onProgress: (_, _) {},
        ),
        throwsA(
          isA<SceneException>().having(
            (e) => e.message,
            'message',
            contains('size is not known'),
          ),
        ),
      );
    });

    test('a cancelled bake throws SceneCancelled and keeps nothing',
        () async {
      final token = SceneCancelToken()..cancel();
      await expectLater(
        service().renderScene(
          photoPath: await photo(),
          photoWidth: 800,
          photoHeight: 600,
          maskPath: null,
          settings: const SceneSettings(),
          duration: const Duration(seconds: 5),
          canvasWidth: 640,
          canvasHeight: 360,
          token: token,
          onProgress: (_, _) {},
        ),
        throwsA(isA<SceneCancelled>()),
      );
      // No scene file stands in the scene folder.
      final scene = Directory('${dir.path}/scene');
      final leftovers = scene
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.mp4'))
          .toList();
      expect(leftovers, isEmpty);
    });
  });
}
