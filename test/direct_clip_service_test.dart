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
}) {
  return AppDirectClipService(
    runner: FakeFfmpegRunner(),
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
  });
}
