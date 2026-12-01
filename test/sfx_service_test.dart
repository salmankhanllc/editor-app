// sfx_service_test.dart — tests for the sound-effects
// service (wave 70): the render cache (a second ask never
// re-renders), named failures that leave no partial file
// behind, and the per-project copies a placement keeps. The
// runner here is a local counting double; the REAL synthesis
// is proven in sfx_smoke_test.dart.

import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/sfx_catalogue.dart';
import 'package:editor/engine/sfx_service.dart';
import 'package:flutter_test/flutter_test.dart';

// A runner that counts its runs and writes dummy bytes where
// the output was asked for — or, when [errorLog] is set,
// fails the way ffmpeg fails, with the log as its words.
class CountingRunner implements FfmpegRunner {
  CountingRunner({this.errorLog});

  // When set, every run fails with this as its log.
  final String? errorLog;

  // How many runs were asked for.
  int runs = 0;

  // The argument lists of every run, in order.
  final List<List<String>> calls = [];

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    // Count and remember the ask.
    runs++;
    calls.add(arguments);
    // The planted failure.
    if (errorLog != null) {
      return ExportResult(
        success: false,
        outputPath: outputPath,
        errorMessage: errorLog!,
      );
    }
    // A finished render leaves a file behind.
    await File(outputPath).writeAsBytes(const [9, 8, 7]);
    return ExportResult(success: true, outputPath: outputPath);
  }
}

void main() {
  // The effect these tests render: the catalogue's Pop.
  final pop = sfxCatalogue.firstWhere((effect) => effect.id == 'pop');

  // A fresh temp root per test, removed afterwards.
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sfx_service_');
  });
  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  // The service over the temp root.
  AppSfxService serviceFor(FfmpegRunner runner) => AppSfxService(
        runner: runner,
        filesDirPath: () async => root.path,
      );

  test('ensureRendered renders once and caches by file', () async {
    // The counting runner.
    final runner = CountingRunner();
    // The service under test.
    final service = serviceFor(runner);
    // The first ask renders.
    final first = await service.ensureRendered(pop);
    expect(first, '${root.path}/sfx/pop.wav');
    expect(runner.runs, 1);
    // The run was the catalogue's own recipe for the effect.
    expect(runner.calls.single, buildSfxArgs(pop, first));
    // The second ask answers the same file WITHOUT running.
    final second = await service.ensureRendered(pop);
    expect(second, first);
    expect(runner.runs, 1);
  });

  test('a failed render names ffmpeg\'s words and leaves '
      'no partial file', () async {
    // A runner that fails with ffmpeg's words.
    final runner = CountingRunner(errorLog: 'No such filter: \'nope\'');
    // The service under test.
    final service = serviceFor(runner);
    // The ask throws, carrying the words.
    await expectLater(
      service.ensureRendered(pop),
      throwsA(
        isA<SfxException>().having(
          (error) => error.message,
          'message',
          contains('No such filter'),
        ),
      ),
    );
    // No partial render is left behind to poison the cache.
    expect(await File('${root.path}/sfx/pop.wav').exists(), isFalse);
  });

  test('copyForProject makes a distinct copy the placement owns',
      () async {
    // The service under test (runner unused by copies).
    final service = serviceFor(CountingRunner());
    // A "rendered" library file.
    final library = File('${root.path}/sfx/pop.wav');
    await library.parent.create(recursive: true);
    await library.writeAsBytes(const [1, 2, 3, 4]);
    // Two placements of the same library file.
    final first = await service.copyForProject(library.path);
    final second = await service.copyForProject(library.path);
    // Distinct files, both under the placed folder, both with
    // the library file's bytes.
    expect(first, isNot(second));
    expect(first, contains('/sfx/placed/'));
    expect(await File(first).readAsBytes(), [1, 2, 3, 4]);
    expect(await File(second).readAsBytes(), [1, 2, 3, 4]);
    // The library file itself is untouched.
    expect(await library.readAsBytes(), [1, 2, 3, 4]);
  });

  test('copyForProject of a missing file refuses in plain words',
      () async {
    // The service under test.
    final service = serviceFor(CountingRunner());
    await expectLater(
      service.copyForProject('${root.path}/sfx/gone.wav'),
      throwsA(isA<SfxException>()),
    );
  });

  test('without a files directory the service refuses plainly',
      () async {
    // A service whose storage answer is "unknown" — the
    // platform could not name a files folder.
    final service = AppSfxService(
      runner: CountingRunner(),
      filesDirPath: () async => null,
    );
    await expectLater(
      service.ensureRendered(pop),
      throwsA(
        isA<SfxException>().having(
          (error) => error.message,
          'message',
          contains('no room'),
        ),
      ),
    );
  });
}
