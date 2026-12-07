// direct_clip_service_test.dart — WAVE 80: the Direct
// Clips service's seams, driven by fakes.
//
// Proves the analyse stage's honesty rules: speech
// heard → moments with speech; no words heard →
// loudness-only moments WITH the plain-words note; a
// phone that cannot listen (a language pack it does
// not hold) → loudness-only moments carrying the
// recogniser's own words; a cancelled listen → the
// cancelled kind, not an error; a real listen failure
// → the analysis ends with the failure's own words.
// And the render stage's framing rule: a found face
// earns the Layout bake, a face reader that cannot
// answer still lands the full-frame clip.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/face_finder.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A loudness series with one shout: 120 seconds at
// -30 dB, seconds 50–54 at -10 dB.
List<double> shoutSeries() {
  // The flat series with the burst painted over it.
  final values = List<double>.filled(120, -30);
  for (var s = 50; s <= 54; s++) {
    values[s] = -10;
  }
  return values;
}

// A loudness series at REALISTIC levels (wave 81):
// 120 seconds at -30 dB, seconds 50–54 at only -27 dB
// — a normal spoken video's peaks, +3 dB over the
// median, under the standing 6 dB line.
List<double> modestSeries() {
  // The flat series with the modest burst painted.
  final values = List<double>.filled(120, -30);
  for (var s = 50; s <= 54; s++) {
    values[s] = -27;
  }
  return values;
}

// One heard segment inside the shout's window.
RecognizedSegment heard() {
  return RecognizedSegment(
    text: 'we scored the winning goal',
    start: const Duration(seconds: 47),
    end: const Duration(seconds: 58),
    words: [
      for (var i = 0; i < 5; i++)
        RecognizedWord(
          word: ['we', 'scored', 'the', 'winning', 'goal'][i],
          start: Duration(seconds: 47 + i * 2),
          end: Duration(seconds: 49 + i * 2),
        ),
    ],
  );
}

// The service under test, over fakes, writing into [dir].
AppDirectClipService serviceFor(
  Directory dir, {
  required FakeMomentFinder finder,
  required FakeCaptionRecognizer recognizer,
  FakeFaceFinder? faceFinder,
  FakeClipLayoutService? layoutService,
  FakeFfmpegRunner? runner,
}) {
  return AppDirectClipService(
    runner: runner ?? FakeFfmpegRunner(),
    probe: FakeMediaProbe(),
    momentFinder: finder,
    recognizer: recognizer,
    faceFinder: faceFinder ?? FakeFaceFinder(),
    layoutService: layoutService ?? FakeClipLayoutService(dir),
    filesDirPath: () async => dir.path,
  );
}

void main() {
  // The scratch folder every service here writes into.
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dc_service_test');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  group('analyse', () {
    test('speech heard: moments carry speech, no note', () async {
      final finder = FakeMomentFinder(series: shoutSeries());
      final recognizer = FakeCaptionRecognizer(segments: [heard()]);
      final service = serviceFor(dir, finder: finder, recognizer: recognizer);
      final analysis = await service.analyse(
        sourcePath: '/video.mp4',
        duration: const Duration(seconds: 120),
        language: CaptionLanguage.english,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      // Speech stood: the flag, no note, a spoken moment.
      expect(analysis.speechFound, isTrue);
      expect(analysis.speechNote, isNull);
      expect(analysis.moments, hasLength(1));
      expect(analysis.moments.single.hasSpeech, isTrue);
      // Both seams were asked about the WHOLE video.
      expect(finder.asks.single.$2, Duration.zero);
      expect(finder.asks.single.$3, const Duration(seconds: 120));
      expect(recognizer.asks.single.$3, const Duration(seconds: 120));
    });

    test('no words heard: loudness-only moments with the note', () async {
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(
          error: const CaptionRecognitionException(
            'noWords',
            'No speech could be heard.',
          ),
        ),
      );
      final analysis = await service.analyse(
        sourcePath: '/video.mp4',
        duration: const Duration(seconds: 120),
        language: CaptionLanguage.english,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      // The moments stand, wordless, and the note says
      // why in plain words.
      expect(analysis.speechFound, isFalse);
      expect(analysis.moments, hasLength(1));
      expect(analysis.moments.single.hasSpeech, isFalse);
      expect(analysis.speechNote, contains('loudness alone'));
    });

    test('a language the phone cannot hear: its words ride the note',
        () async {
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(
          error: const CaptionRecognitionException(
            'languageNotDownloaded',
            'This phone has not downloaded the Urdu '
                'language pack for listening.',
          ),
        ),
      );
      final analysis = await service.analyse(
        sourcePath: '/video.mp4',
        duration: const Duration(seconds: 120),
        language: CaptionLanguage.urdu,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      expect(analysis.speechFound, isFalse);
      expect(analysis.speechNote, contains('language pack'));
      expect(analysis.speechNote, contains('loudness alone'));
      expect(analysis.moments, hasLength(1));
    });

    test('an evenly loud video: Tier 2 moments, flagged as such',
        () async {
      // Wave 81's phone failure, at the service seam:
      // peaks only +3 dB over the median found NOTHING
      // in wave 80. Now the loudest-parts fallback
      // answers, and the analysis carries the flag the
      // sheet's evenly-loud line stands on.
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: modestSeries()),
        recognizer: FakeCaptionRecognizer(
          error: const CaptionRecognitionException(
            'languageNotSupported',
            'This phone\u2019s speech listener does not '
                'support English.',
          ),
        ),
      );
      final analysis = await service.analyse(
        sourcePath: '/video.mp4',
        duration: const Duration(seconds: 120),
        language: CaptionLanguage.english,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      expect(analysis.moments, hasLength(1));
      expect(analysis.moments.single.peakAt,
          const Duration(milliseconds: 50500));
      expect(analysis.evenlyLoud, isTrue);
      // The speech story is unchanged: the phone could
      // not listen, so the note carries its words.
      expect(analysis.speechFound, isFalse);
      expect(analysis.speechNote, contains('loudness alone'));
    });

    test('a loud video: Tier 1 moments, not flagged', () async {
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(segments: [heard()]),
      );
      final analysis = await service.analyse(
        sourcePath: '/video.mp4',
        duration: const Duration(seconds: 120),
        language: CaptionLanguage.english,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      expect(analysis.moments, hasLength(1));
      expect(analysis.evenlyLoud, isFalse);
    });

    test('a flat video: no moments from either tier, not flagged',
        () async {
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(
          series: List<double>.filled(120, -30),
        ),
        recognizer: FakeCaptionRecognizer(
          error: const CaptionRecognitionException(
            'noWords',
            'No speech could be heard.',
          ),
        ),
      );
      final analysis = await service.analyse(
        sourcePath: '/video.mp4',
        duration: const Duration(seconds: 120),
        language: CaptionLanguage.english,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      // The honest empty answer survives the fallback.
      expect(analysis.moments, isEmpty);
      expect(analysis.evenlyLoud, isFalse);
    });

    test('a cancelled listen ends as cancelled, not an error', () async {
      final recognizer = FakeCaptionRecognizer(waitForCancel: true);
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: recognizer,
      );
      // The analysis starts; the service's brake is
      // pulled (the sheet's Cancel route).
      final future = service.analyse(
        sourcePath: '/video.mp4',
        duration: const Duration(seconds: 120),
        language: CaptionLanguage.english,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      // Let the analysis reach the listening stage.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      service.cancelListening();
      await expectLater(future, throwsA(isA<DirectClipCancelled>()));
      expect(recognizer.cancelCalls, 1);
    });

    test('a real listen failure ends the analysis with its words',
        () async {
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(
          error: const CaptionRecognitionException(
            'extractionFailed',
            'The sound could not be taken out of this video.',
          ),
        ),
      );
      await expectLater(
        service.analyse(
          sourcePath: '/video.mp4',
          duration: const Duration(seconds: 120),
          language: CaptionLanguage.english,
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
        throwsA(
          isA<DirectClipException>().having(
            (e) => e.message,
            'message',
            contains('could not be taken out'),
          ),
        ),
      );
    });

    test('a video with no length is refused in plain words', () async {
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(),
      );
      await expectLater(
        service.analyse(
          sourcePath: '/video.mp4',
          duration: Duration.zero,
          language: CaptionLanguage.english,
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
        throwsA(isA<DirectClipException>()),
      );
    });

    test('a loudness failure ends the analysis with its words', () async {
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(error: Exception('ffmpeg said no')),
        recognizer: FakeCaptionRecognizer(),
      );
      await expectLater(
        service.analyse(
          sourcePath: '/video.mp4',
          duration: const Duration(seconds: 120),
          language: CaptionLanguage.english,
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
        throwsA(
          isA<DirectClipException>().having(
            (e) => e.message,
            'message',
            contains('ffmpeg said no'),
          ),
        ),
      );
    });
  });

  group('windowCutArgs', () {
    test('a frame-accurate re-encode of exactly the window', () {
      // A moment standing at 40–70 of the source.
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
      final args = windowCutArgs('/video.mp4', moment, '/out.mp4');
      // Input seeking to the window's start, for its
      // length, then the re-encode.
      expect(args.sublist(0, 5), ['-ss', '40.000', '-t', '30.000', '-i']);
      expect(args, containsAll(['libx264', 'aac', '+faststart']));
      expect(args.last, '/out.mp4');
    });
  });

  group('render framing', () {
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

    testWidgets('a found face earns the Layout bake', (tester) async {
      final faceFinder = FakeFaceFinder(
        face: const FaceBox(x: 0.4, y: 0.1, w: 0.2, h: 0.3),
      );
      final layout = FakeClipLayoutService(dir);
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: faceFinder,
        layoutService: layout,
      );
      final made = await tester.runAsync(
        () => service.render(
          sourcePath: '/video.mp4',
          sourceWidth: 1920,
          sourceHeight: 1080,
          sourceDuration: const Duration(seconds: 120),
          moment: moment,
          title: 'The goal',
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
      );
      // The face was read and the bake was asked; the
      // made clip wears the split's mark.
      expect(faceFinder.asks, hasLength(1));
      expect(layout.asks, hasLength(1));
      expect(made!.faceLayout, isTrue);
      expect(File(made.filePath).existsSync(), isTrue);
      // The scratch folder went with the render.
      final leftovers = dir
          .listSync(recursive: true)
          .where((e) => e.path.contains('work_'));
      expect(leftovers, isEmpty);
    });

    testWidgets('a face reader that cannot answer still lands the clip',
        (tester) async {
      final layout = FakeClipLayoutService(dir);
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(
          error: const FaceFinderException(
            'unavailable',
            'Face reading is not available on this phone.',
          ),
        ),
        layoutService: layout,
      );
      final made = await tester.runAsync(
        () => service.render(
          sourcePath: '/video.mp4',
          sourceWidth: 1920,
          sourceHeight: 1080,
          sourceDuration: const Duration(seconds: 120),
          moment: moment,
          title: 'The goal',
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
      );
      // No bake was asked; the clip stands full-frame.
      expect(layout.asks, isEmpty);
      expect(made!.faceLayout, isFalse);
      expect(File(made.filePath).existsSync(), isTrue);
    });

    testWidgets('a broken face reader is not asked again in the batch',
        (tester) async {
      // Wave 82: the reader fails with a GENERIC error
      // (the shape the phone crash took — not one of the
      // named kinds). The first clip still lands
      // full-frame, flagged; the second render of the
      // same batch never asks the reader again, and
      // lands flagged too.
      final faceFinder = FakeFaceFinder(
        error: StateError('the detector died natively'),
      );
      final layout = FakeClipLayoutService(dir);
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: faceFinder,
        layoutService: layout,
      );
      final first = await tester.runAsync(
        () => service.render(
          sourcePath: '/video.mp4',
          sourceWidth: 1920,
          sourceHeight: 1080,
          sourceDuration: const Duration(seconds: 120),
          moment: moment,
          title: 'One',
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
      );
      final second = await tester.runAsync(
        () => service.render(
          sourcePath: '/video.mp4',
          sourceWidth: 1920,
          sourceHeight: 1080,
          sourceDuration: const Duration(seconds: 120),
          moment: moment,
          title: 'Two',
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
      );
      // Asked ONCE, across both renders.
      expect(faceFinder.asks, hasLength(1));
      expect(layout.asks, isEmpty);
      expect(first!.faceLayout, isFalse);
      expect(first.faceCheckFailed, isTrue);
      expect(second!.faceLayout, isFalse);
      expect(second.faceCheckFailed, isTrue);
      expect(File(first.filePath).existsSync(), isTrue);
      expect(File(second.filePath).existsSync(), isTrue);
    });
  });

  group('render captions strip (wave 83)', () {
    // The framing group's moment, now WITH the heard
    // words standing inside it (47–58 of the source,
    // inside the 40–70 window): five timed words, so
    // five caption states — the per-line spelling would
    // have made five looped inputs of them.
    const spokenMoment = ClipMoment(
      start: Duration(seconds: 40),
      end: Duration(seconds: 70),
      peakAt: Duration(seconds: 50),
      peakDb: -10,
      louderDb: 20,
      score: 65,
      segments: [],
      title: '',
    );

    // The export call among a render's runner calls:
    // the one carrying the filter graph.
    // The export call among a render's runner calls: the
    // one carrying the filter graph AND ending at the
    // clip (the strip encode carries a graph too since
    // wave 89's recipe correction — it ends at its
    // .apng, which is what tells them apart).
    List<String> exportCallOf(FakeFfmpegRunner runner) {
      return runner.calls.firstWhere(
        (args) =>
            args.contains('-filter_complex') &&
            args.last.endsWith('.mp4'),
      );
    }

    // The inputs of an argument list, in order.
    List<String> inputsOf(List<String> args) {
      return [
        for (var i = 0; i + 1 < args.length; i++)
          if (args[i] == '-i') args[i + 1],
      ];
    }

    testWidgets('the words ride ONE strip: an encode '
        'before the export, one APNG input, no caption '
        'PNG inputs', (tester) async {
      final runner = FakeFfmpegRunner();
      final moment = ClipMoment(
        start: spokenMoment.start,
        end: spokenMoment.end,
        peakAt: spokenMoment.peakAt,
        peakDb: spokenMoment.peakDb,
        louderDb: spokenMoment.louderDb,
        score: spokenMoment.score,
        segments: [heard()],
        title: '',
      );
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(),
        runner: runner,
      );
      final made = await tester.runAsync(
        () => service.render(
          sourcePath: '/video.mp4',
          sourceWidth: 1920,
          sourceHeight: 1080,
          sourceDuration: const Duration(seconds: 120),
          moment: moment,
          title: 'The goal',
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
      );
      expect(File(made!.filePath).existsSync(), isTrue);

      // The strip encode ran, before the export: the
      // call ending at the strip file, its states
      // looped inputs joined by the concat filter
      // (wave 89's corrected recipe — the demuxer
      // list mistimed the states; see captionStripArgs).
      final stripAt = runner.calls.indexWhere(
        (args) => args.last.endsWith('captions.apng'),
      );
      expect(stripAt, greaterThanOrEqualTo(0));
      final stripArgs = runner.calls[stripAt];
      expect(stripArgs, containsAll(['-loop', '-c:v', 'apng']));
      final stripFilter =
          stripArgs[stripArgs.indexOf('-filter_complex') + 1];
      expect(stripFilter, contains('concat=n='));
      expect(stripFilter, contains('fps=10'));
      final exportAt = runner.calls.indexWhere(
        (args) =>
            args.contains('-filter_complex') &&
            args.last.endsWith('.mp4'),
      );
      expect(exportAt, greaterThan(stripAt));

      // The export's inputs: the source, the title PNG,
      // and the ONE strip — no caption PNG anywhere,
      // however many words the moment carries.
      final exportArgs = exportCallOf(runner);
      final inputs = inputsOf(exportArgs);
      expect(inputs, hasLength(3));
      expect(inputs[0], '/video.mp4');
      expect(inputs[1], endsWith('title.png'));
      expect(inputs[2], endsWith('captions.apng'));
      expect(
        inputs.where((path) => path.contains('caption_')),
        isEmpty,
      );
      // The strip input is capped at the clip's 30
      // seconds, not looped.
      final stripInputAt = exportArgs.indexOf(inputs[2]);
      expect(
        exportArgs.sublist(stripInputAt - 3, stripInputAt + 1),
        ['-t', '30.000', '-i', inputs[2]],
      );
      // The graph: the title's step and the strip's ONE
      // step (input 2, at the full-frame band top), and
      // no per-word enable windows at all. (The blur
      // fill's own overlay in the segment chain spells
      // differently — no x= — so the PNG-statement shape
      // counts exactly the title and the strip.)
      final graph =
          exportArgs[exportArgs.indexOf('-filter_complex') + 1];
      expect(
        graph,
        contains("[2:v]overlay=x=(W-w)/2:y='0.17*H':shortest=1"),
      );
      expect(graph, isNot(contains('between(t')));
      expect('overlay=x=(W-w)/2'.allMatches(graph).length, 2);

      // The scratch (states, list, strip) went with the
      // render, like always.
      final leftovers = dir
          .listSync(recursive: true)
          .where((e) => e.path.contains('work_'));
      expect(leftovers, isEmpty);
    });

    testWidgets('the face path: the strip stands under '
        'the seam, still one input', (tester) async {
      final runner = FakeFfmpegRunner();
      final moment = ClipMoment(
        start: spokenMoment.start,
        end: spokenMoment.end,
        peakAt: spokenMoment.peakAt,
        peakDb: spokenMoment.peakDb,
        louderDb: spokenMoment.louderDb,
        score: spokenMoment.score,
        segments: [heard()],
        title: '',
      );
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(
          face: const FaceBox(x: 0.4, y: 0.1, w: 0.2, h: 0.3),
        ),
        layoutService: FakeClipLayoutService(dir),
        runner: runner,
      );
      final made = await tester.runAsync(
        () => service.render(
          sourcePath: '/video.mp4',
          sourceWidth: 1920,
          sourceHeight: 1080,
          sourceDuration: const Duration(seconds: 120),
          moment: moment,
          title: 'The goal',
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
      );
      expect(made!.faceLayout, isTrue);
      // One strip input, and its step's top is the seam
      // fraction — not the full-frame path's 0.17.
      final exportArgs = exportCallOf(runner);
      final inputs = inputsOf(exportArgs);
      expect(
        inputs.where((path) => path.endsWith('.apng')),
        hasLength(1),
      );
      expect(
        inputs.where((path) => path.contains('caption_')),
        isEmpty,
      );
      final graph =
          exportArgs[exportArgs.indexOf('-filter_complex') + 1];
      expect(graph, contains("[2:v]overlay=x=(W-w)/2:y='0."));
      expect(graph, isNot(contains("y='0.17*H'")));
    });

    testWidgets('a moment with no words names no '
        'captions at all', (tester) async {
      final runner = FakeFfmpegRunner();
      final service = serviceFor(
        dir,
        finder: FakeMomentFinder(series: shoutSeries()),
        recognizer: FakeCaptionRecognizer(),
        runner: runner,
      );
      final made = await tester.runAsync(
        () => service.render(
          sourcePath: '/video.mp4',
          sourceWidth: 1920,
          sourceHeight: 1080,
          sourceDuration: const Duration(seconds: 120),
          moment: spokenMoment,
          title: 'The goal',
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
      );
      expect(File(made!.filePath).existsSync(), isTrue);
      // No strip encode ran, and the export holds only
      // the source and the title.
      expect(
        runner.calls.where((args) => args.last.endsWith('captions.apng')),
        isEmpty,
      );
      final inputs = inputsOf(exportCallOf(runner));
      expect(inputs, hasLength(2));
    });
  });
}
