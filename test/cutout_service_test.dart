// cutout_service_test.dart — WAVE 73: the Person Cutout
// bake's pipeline, exercised end to end over fakes: the
// frame loop and its per-frame decisions (a person uses
// their mask; nobody there keeps the original picture; a
// failed reading keeps it too, counted apart), the named
// refusals (unknown size, over-limit window, no photo for
// an image background, no person anywhere, a segmenter
// that is not there at all), cancel between frames, the
// work folder's cleanup, and the still bake's shape
// (the reader is asked about the scaled reading copy,
// never the full photo).
//
// The runner is a test-local fake that plays ffmpeg's
// part honestly: the extraction writes real frame files
// where the pattern points, and every other stage writes
// its asked output — so the service's own file handling
// (listing, copying the white mask, deleting scratch) is
// what is really being tested.

import 'dart:io';

import 'package:editor/engine/cutout_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/person_segmenter.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/cutout_settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// An FfmpegRunner that plays the bake's stages: for the
// frame extraction (whose "output" is the frame pattern)
// it writes [frameCount] real frame files beside the
// pattern; for every other stage it writes the asked
// output file. [failOn] names a stage whose run reports
// failure with a planted message ('extract' or
// 'composite').
class CutoutFakeRunner implements FfmpegRunner {
  CutoutFakeRunner({this.frameCount = 3, this.failOn = ''});

  // How many frames the extraction "reads".
  final int frameCount;

  // The stage that fails ('extract' / 'composite' / '').
  final String failOn;

  // Every argument list this runner was asked to run.
  final List<List<String>> calls = [];

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    // Remember the call for the test's assertions.
    calls.add(arguments);
    // The extraction: its output path is the frame PATTERN
    // — write the frames the pattern names, in its folder.
    if (outputPath.contains('f%04d')) {
      if (failOn == 'extract') {
        return ExportResult(
          success: false,
          outputPath: outputPath,
          errorMessage: 'extract boom',
        );
      }
      final dir = File(outputPath).parent;
      for (var i = 1; i <= frameCount; i++) {
        final name = 'f${i.toString().padLeft(4, '0')}.jpg';
        await File('${dir.path}/$name').writeAsBytes(const [1]);
      }
      onProgress?.call(1);
      return ExportResult(success: true, outputPath: outputPath);
    }
    // A composite (video or still) that is set to fail.
    final isComposite =
        outputPath.endsWith('.mp4') || outputPath.contains('cutout-still');
    if (isComposite && failOn == 'composite') {
      return ExportResult(
        success: false,
        outputPath: outputPath,
        errorMessage: 'composite boom',
      );
    }
    // Every other stage: the asked output, written.
    await File(outputPath).writeAsBytes(const [1, 2, 3]);
    onProgress?.call(1);
    return ExportResult(success: true, outputPath: outputPath);
  }
}

void main() {
  // The scratch the services keep their files in.
  late Directory filesDir;

  setUp(() async {
    filesDir = await Directory.systemTemp.createTemp('editor_cutout_');
  });

  tearDown(() async {
    if (filesDir.existsSync()) {
      await filesDir.delete(recursive: true);
    }
  });

  // A service over the given seams, its files folder the
  // scratch dir.
  AppPersonCutoutService service({
    required CutoutFakeRunner runner,
    required PersonSegmenter segmenter,
  }) {
    return AppPersonCutoutService(
      runner: runner,
      probe: FakeMediaProbe(),
      segmenter: segmenter,
      filesDirPath: () async => filesDir.path,
    );
  }

  // The standard video ask: a 1280x720 clip, 5s..25s used.
  Future<CutoutResult> bakeVideo(
    AppPersonCutoutService svc, {
    CutoutSettings settings = const CutoutSettings(),
    CutoutCancelToken? token,
    CutoutProgress? onProgress,
    Duration trimEnd = const Duration(seconds: 25),
    int sourceWidth = 1280,
  }) {
    return svc.cutoutVideo(
      sourcePath: '/v/clip.mp4',
      sourceWidth: sourceWidth,
      sourceHeight: 720,
      trimStart: const Duration(seconds: 5),
      trimEnd: trimEnd,
      settings: settings,
      token: token ?? CutoutCancelToken(),
      onProgress: onProgress ?? (_, _) {},
    );
  }

  // The cutout folder's contents (finished files only —
  // work folders are deleted by the bake).
  List<String> keptFiles() {
    final dir = Directory('${filesDir.path}/cutout');
    if (!dir.existsSync()) return [];
    return dir
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.path)
        .toList();
  }

  group('the video bake', () {
    test('a person in every frame: counts, facts, cleanup',
        () async {
      final runner = CutoutFakeRunner(frameCount: 3);
      final segmenter = FakePersonSegmenter(fractions: const [0.4]);
      final svc = service(runner: runner, segmenter: segmenter);
      // The progress the bake reported.
      final stages = <String>[];
      final result = await bakeVideo(
        svc,
        onProgress: (_, stage) => stages.add(stage),
      );
      // Three stages ran: extract, white mask, composite.
      expect(runner.calls, hasLength(3));
      // Every frame was read once.
      expect(segmenter.asks, hasLength(3));
      // The counts: a person everywhere.
      expect(result.framesTotal, 3);
      expect(result.framesWithPerson, 3);
      expect(result.framesKeptOriginal, 0);
      expect(result.framesFailed, 0);
      // The facts are the probe's (the fake's fallback:
      // 1280x720, 6 s, with sound).
      expect(result.width, 1280);
      expect(result.height, 720);
      expect(result.hasAudio, isTrue);
      // The finished file is kept; the work folder is gone.
      expect(File(result.filePath).existsSync(), isTrue);
      expect(keptFiles(), [result.filePath]);
      // Progress spoke all three stages and finished.
      expect(stages.first, 'Reading frames');
      expect(stages, contains('Finding the person'));
      expect(stages.last, 'Done');
    });

    test('a frame with nobody in it keeps the original picture',
        () async {
      final runner = CutoutFakeRunner(frameCount: 3);
      final segmenter =
          FakePersonSegmenter(fractions: const [0.4, 0.0, 0.4]);
      final svc = service(runner: runner, segmenter: segmenter);
      final result = await bakeVideo(svc);
      expect(result.framesWithPerson, 2);
      expect(result.framesKeptOriginal, 1);
      expect(result.framesFailed, 0);
      // The bake still landed (a person WAS found).
      expect(File(result.filePath).existsSync(), isTrue);
    });

    test('a failed reading keeps the frame too, counted apart',
        () async {
      final runner = CutoutFakeRunner(frameCount: 3);
      final segmenter = FakePersonSegmenter(
        fractions: const [0.4],
        failAt: const {1},
      );
      final svc = service(runner: runner, segmenter: segmenter);
      final result = await bakeVideo(svc);
      expect(result.framesWithPerson, 2);
      expect(result.framesKeptOriginal, 0);
      expect(result.framesFailed, 1);
    });

    test('no person in ANY frame refuses, and composites nothing',
        () async {
      final runner = CutoutFakeRunner(frameCount: 3);
      final segmenter = FakePersonSegmenter(fractions: const [0.0]);
      final svc = service(runner: runner, segmenter: segmenter);
      await expectLater(
        bakeVideo(svc),
        throwsA(isA<CutoutException>().having(
          (e) => e.message,
          'message',
          contains('No person was found'),
        )),
      );
      // Extract + white mask ran; the composite never did.
      expect(runner.calls, hasLength(2));
      // Nothing is kept.
      expect(keptFiles(), isEmpty);
    });

    test('a segmenter that is not there aborts on the first frame',
        () async {
      final runner = CutoutFakeRunner(frameCount: 3);
      final segmenter = FakePersonSegmenter(
        failAt: const {0},
        failureCode: 'unavailable',
        failureMessage: 'Person cutout is not available on this device.',
      );
      final svc = service(runner: runner, segmenter: segmenter);
      await expectLater(
        bakeVideo(svc),
        throwsA(isA<CutoutException>().having(
          (e) => e.message,
          'message',
          'Person cutout is not available on this device.',
        )),
      );
      // One reading was attempted, not three.
      expect(segmenter.asks, hasLength(1));
      expect(keptFiles(), isEmpty);
    });

    test('an over-limit window refuses before any work', () async {
      final runner = CutoutFakeRunner();
      final svc = service(runner: runner, segmenter: FakePersonSegmenter());
      await expectLater(
        bakeVideo(svc, trimEnd: const Duration(seconds: 300)),
        throwsA(isA<CutoutException>().having(
          (e) => e.message,
          'message',
          contains('up to 3 minutes'),
        )),
      );
      expect(runner.calls, isEmpty);
    });

    test('an unknown frame size refuses before any work', () async {
      final runner = CutoutFakeRunner();
      final svc = service(runner: runner, segmenter: FakePersonSegmenter());
      await expectLater(
        bakeVideo(svc, sourceWidth: 0),
        throwsA(isA<CutoutException>().having(
          (e) => e.message,
          'message',
          contains('frame size is not known'),
        )),
      );
      expect(runner.calls, isEmpty);
    });

    test('an image background with no photo refuses', () async {
      final runner = CutoutFakeRunner();
      final svc = service(runner: runner, segmenter: FakePersonSegmenter());
      await expectLater(
        bakeVideo(
          svc,
          settings: const CutoutSettings(kind: CutoutBackgroundKind.image),
        ),
        throwsA(isA<CutoutException>().having(
          (e) => e.message,
          'message',
          contains('Choose the photo'),
        )),
      );
      expect(runner.calls, isEmpty);
    });

    test('a cancel before the bake stops it at once', () async {
      final runner = CutoutFakeRunner(frameCount: 3);
      final svc = service(runner: runner, segmenter: FakePersonSegmenter());
      final token = CutoutCancelToken()..cancel();
      await expectLater(
        bakeVideo(svc, token: token),
        throwsA(isA<CutoutCancelled>()),
      );
      expect(runner.calls, isEmpty);
      expect(keptFiles(), isEmpty);
    });

    test('a cancel mid-reading stops before the composite', () async {
      final runner = CutoutFakeRunner(frameCount: 3);
      final segmenter = FakePersonSegmenter(fractions: const [0.4]);
      final svc = service(runner: runner, segmenter: segmenter);
      final token = CutoutCancelToken();
      // The progress callback pulls the brake as soon as
      // the reading stage first reports.
      await expectLater(
        bakeVideo(
          svc,
          token: token,
          onProgress: (_, stage) {
            if (stage == 'Finding the person') token.cancel();
          },
        ),
        throwsA(isA<CutoutCancelled>()),
      );
      // One frame was read; the composite never ran.
      expect(segmenter.asks, hasLength(1));
      expect(runner.calls, hasLength(2));
      expect(keptFiles(), isEmpty);
    });

    test('a failed composite names ffmpeg\u2019s words and keeps nothing',
        () async {
      final runner = CutoutFakeRunner(frameCount: 2, failOn: 'composite');
      final svc = service(
        runner: runner,
        segmenter: FakePersonSegmenter(fractions: const [0.4]),
      );
      await expectLater(
        bakeVideo(svc),
        throwsA(isA<CutoutException>().having(
          (e) => e.message,
          'message',
          'composite boom',
        )),
      );
      expect(keptFiles(), isEmpty);
    });

    test('a failed extraction names ffmpeg\u2019s words', () async {
      final runner = CutoutFakeRunner(failOn: 'extract');
      final svc = service(runner: runner, segmenter: FakePersonSegmenter());
      await expectLater(
        bakeVideo(svc),
        throwsA(isA<CutoutException>().having(
          (e) => e.message,
          'message',
          'extract boom',
        )),
      );
      expect(keptFiles(), isEmpty);
    });
  });

  group('the still bake', () {
    // The standard still ask: a 1280x720 photo.
    Future<CutoutStillResult> bakeStill(
      AppPersonCutoutService svc, {
      CutoutSettings settings = const CutoutSettings(),
      CutoutCancelToken? token,
    }) {
      return svc.cutoutStill(
        photoPath: '/p/photo.jpg',
        photoWidth: 1280,
        photoHeight: 720,
        settings: settings,
        token: token ?? CutoutCancelToken(),
        onProgress: (_, _) {},
      );
    }

    test('the reader is asked about the reading copy, not the photo',
        () async {
      final runner = CutoutFakeRunner();
      final segmenter = FakePersonSegmenter(fractions: const [0.4]);
      final svc = service(runner: runner, segmenter: segmenter);
      final result = await bakeStill(svc);
      // Two runs: the reading copy, then the composite.
      expect(runner.calls, hasLength(2));
      // The one reading was of the scaled copy (its path
      // carries the still-read name), at the read size.
      expect(segmenter.asks, hasLength(1));
      expect(segmenter.asks.single.$1, contains('still-read'));
      // The result: the kept PNG, at the photo's full size.
      expect(result.filePath, contains('cutout-still'));
      expect(result.width, 1280);
      expect(result.height, 720);
      // Only the finished photo is kept (copy + mask gone).
      expect(keptFiles(), [result.filePath]);
    });

    test('no person in the photo refuses after the reading', () async {
      final runner = CutoutFakeRunner();
      final segmenter = FakePersonSegmenter(fractions: const [0.0]);
      final svc = service(runner: runner, segmenter: segmenter);
      await expectLater(
        bakeStill(svc),
        throwsA(isA<CutoutException>().having(
          (e) => e.message,
          'message',
          contains('No person was found in this photo'),
        )),
      );
      // The reading copy ran; the composite never did.
      expect(runner.calls, hasLength(1));
      expect(keptFiles(), isEmpty);
    });

    test('a colour background rides through to the composite', () async {
      final runner = CutoutFakeRunner();
      final svc = service(
        runner: runner,
        segmenter: FakePersonSegmenter(fractions: const [0.4]),
      );
      await bakeStill(
        svc,
        settings: const CutoutSettings(
          kind: CutoutBackgroundKind.colour,
          colour: BackgroundColour.blue,
        ),
      );
      // The composite's graph carries the swatch's colour.
      final composite = runner.calls.last.join(' ');
      expect(composite, contains('0x1E88E5'));
    });
  });
}
