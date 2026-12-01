// layout_service_test.dart — WAVE 67: the Layout bake
// service over the fake engine: a bake lands in the files
// folder's layouts subfolder and answers the PROBE's facts;
// the refusals are named in plain words and run nothing —
// an already-tall clip, an unknown frame size, ffmpeg's own
// failure, and a baked file that cannot be read back.

import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/layout_service.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/models/facecam_box.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A runner that always reports failure with a fixed real
// reason (the frame-save test's FailingRunner shape).
class FailingRunner implements FfmpegRunner {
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
      errorMessage: 'the real bake reason',
    );
  }
}

// A probe that always throws (a file that cannot be read
// back at all).
class ThrowingProbe implements MediaProbe {
  @override
  Future<MediaInfo> probe(String path) async {
    throw StateError('no streams found');
  }
}

void main() {
  // The scratch folder standing in for the phone's files
  // folder, removed when the file is done.
  late Directory filesDir;

  setUp(() async {
    filesDir = await Directory.systemTemp.createTemp('editor_layout_');
  });

  tearDown(() async {
    if (filesDir.existsSync()) {
      await filesDir.delete(recursive: true);
    }
  });

  // A service over the given engine pieces, its files folder
  // the scratch folder.
  AppClipLayoutService service({
    FfmpegRunner? runner,
    MediaProbe? probe,
  }) {
    return AppClipLayoutService(
      runner: runner ?? FakeFfmpegRunner(),
      probe: probe ?? FakeMediaProbe(),
      filesDirPath: () async => filesDir.path,
    );
  }

  // One ordinary bake ask: a 16:9 source, ten seconds.
  Future<LayoutResult> bake(AppClipLayoutService s) {
    return s.bake(
      sourcePath: '/media/stream.mp4',
      sourceWidth: 1280,
      sourceHeight: 720,
      sourceDuration: const Duration(seconds: 10),
      box: FacecamBox.defaultBox,
    );
  }

  test('a bake lands in layouts/ and answers the probe\u2019s '
      'facts', () async {
    final runner = FakeFfmpegRunner();
    final result = await bake(service(runner: runner));
    // The file: in the files folder's layouts subfolder, a
    // real file the fake runner wrote.
    expect(result.filePath, startsWith('${filesDir.path}/layouts/'));
    expect(result.filePath, endsWith('.mp4'));
    expect(File(result.filePath).existsSync(), isTrue);
    // The facts: the fake probe's fallback answers (its word
    // for any path it has no planted facts for).
    expect(result.width, 1280);
    expect(result.height, 720);
    expect(result.duration, const Duration(seconds: 6));
    expect(result.hasAudio, isTrue);
    // The one command ran the layout graph.
    expect(runner.calls, hasLength(1));
    expect(runner.calls.single.join(' '), contains('vstack=inputs=2'));
    expect(runner.calls.single.join(' '), contains('gblur=sigma=24'));
  });

  test('an already-tall clip is refused in plain words and '
      'runs nothing', () async {
    final runner = FakeFfmpegRunner();
    await expectLater(
      service(runner: runner).bake(
        sourcePath: '/media/tall.mp4',
        sourceWidth: 1080,
        sourceHeight: 1920,
        sourceDuration: const Duration(seconds: 10),
        box: FacecamBox.defaultBox,
      ),
      throwsA(isA<LayoutException>().having(
        (e) => e.message,
        'message',
        'This clip is already tall \u2014 no layout needed.',
      )),
    );
    // Nothing ran, nothing was written.
    expect(runner.calls, isEmpty);
  });

  test('an unknown frame size is refused in plain words', () async {
    await expectLater(
      service().bake(
        sourcePath: '/media/mystery.mp4',
        sourceWidth: 0,
        sourceHeight: 0,
        sourceDuration: const Duration(seconds: 10),
        box: FacecamBox.defaultBox,
      ),
      throwsA(isA<LayoutException>().having(
        (e) => e.message,
        'message',
        contains('frame size is not known'),
      )),
    );
  });

  test('ffmpeg\u2019s failure is the exception\u2019s message', () async {
    await expectLater(
      bake(service(runner: FailingRunner())),
      throwsA(isA<LayoutException>().having(
        (e) => e.message,
        'message',
        'the real bake reason',
      )),
    );
  });

  test('a baked file that cannot be read back says so', () async {
    await expectLater(
      bake(service(probe: ThrowingProbe())),
      throwsA(isA<LayoutException>().having(
        (e) => e.message,
        'message',
        contains('could not be read back'),
      )),
    );
  });
}
