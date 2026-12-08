// wave91_srt_test.dart — WAVE 91: a finished
// clip's captions as an .srt file.
//
// Pinned: the render builds the SRT from the SAME
// cues the caption strip displays (the standing
// grouping, the standing writer), so the file's
// text and timings are the clip's own; through Cut
// the Pauses the timings are the REMAPPED ones —
// a word after a cut stands at its tightened time,
// not its source time; a clip with no words
// carries no SRT at all (null — the sheet explains
// instead of writing an empty file); and the
// exporter writes the text beside the clip and
// hands it to the standing share route.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/clip_srt.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The service under test, over fakes, writing into
// [dir] (the wave 80 helper's shape).
AppDirectClipService serviceFor(
  Directory dir, {
  FakeSilenceFinder? silenceFinder,
}) {
  return AppDirectClipService(
    runner: FakeFfmpegRunner(),
    probe: FakeMediaProbe(),
    momentFinder: FakeMomentFinder(series: const []),
    recognizer: FakeCaptionRecognizer(),
    faceFinder: FakeFaceFinder(),
    layoutService: FakeClipLayoutService(dir),
    silenceFinder: silenceFinder,
    filesDirPath: () async => dir.path,
  );
}

// One heard word standing alone in its segment.
RecognizedSegment word(String text, int startSec, int endSec) {
  return RecognizedSegment(
    text: text,
    start: Duration(seconds: startSec),
    end: Duration(seconds: endSec),
    words: [
      RecognizedWord(
        word: text,
        start: Duration(seconds: startSec),
        end: Duration(seconds: endSec),
      ),
    ],
  );
}

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wave91_srt_');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  // Renders one moment (40–70 of a 120 s source)
  // carrying [segments] and answers the made clip.
  Future<MadeClip> renderMoment(
    WidgetTester tester, {
    required List<RecognizedSegment> segments,
    bool tightenPauses = false,
    FakeSilenceFinder? silenceFinder,
  }) async {
    final service = serviceFor(dir, silenceFinder: silenceFinder);
    final moment = ClipMoment(
      start: const Duration(seconds: 40),
      end: const Duration(seconds: 70),
      peakAt: const Duration(seconds: 50),
      peakDb: -10,
      louderDb: 20,
      score: 65,
      segments: segments,
      title: '',
    );
    final made = await tester.runAsync(
      () => service.render(
        sourcePath: '/video.mp4',
        sourceWidth: 1920,
        sourceHeight: 1080,
        sourceDuration: const Duration(seconds: 120),
        moment: moment,
        title: 'The clip',
        token: DirectClipToken(),
        onProgress: (_, _) {},
        tightenPauses: tightenPauses,
      ),
    );
    return made!;
  }

  testWidgets('the SRT is the clip\u2019s own cues, exactly spelled',
      (tester) async {
    // Two words, 44–46 in the source: clip-local
    // 4–6, one cue.
    final segment = RecognizedSegment(
      text: 'hello there',
      start: const Duration(seconds: 44),
      end: Duration(seconds: 46),
      words: const [
        RecognizedWord(
          word: 'hello',
          start: Duration(seconds: 44),
          end: Duration(seconds: 45),
        ),
        RecognizedWord(
          word: 'there',
          start: Duration(seconds: 45),
          end: Duration(seconds: 46),
        ),
      ],
    );
    final made = await renderMoment(tester, segments: [segment]);
    expect(
      made.captionsSrt,
      '1\n'
      '00:00:04,000 --> 00:00:06,000\n'
      'hello there\n'
      '\n',
    );
  });

  testWidgets('the grouping is the caption grouping, not a re-derivation',
      (tester) async {
    // Ten words a second apart: the standing
    // grouping (7 words / 3.5 s per cue) splits
    // them; the SRT must equal the standing writer
    // over the standing grouping of the same words.
    final words = [
      for (var i = 0; i < 10; i++)
        RecognizedWord(
          word: 'word$i',
          start: Duration(seconds: 44 + i),
          end: Duration(seconds: 45 + i),
        ),
    ];
    final segment = RecognizedSegment(
      text: [for (final w in words) w.word].join(' '),
      start: const Duration(seconds: 44),
      end: const Duration(seconds: 54),
      words: words,
    );
    final made = await renderMoment(tester, segments: [segment]);
    // The expected text, built from the standing
    // pieces exactly as the render builds it.
    final shifted = [segment.shifted(const Duration(seconds: -40))];
    final cues = groupCaptionCues(shifted, timelineStart: Duration.zero);
    final expected = buildSrt(
      CaptionSettings(enabled: true, lines: cues)
          .linesForDuration(30),
    );
    expect(expected, isNotEmpty);
    expect(made.captionsSrt, expected);
    // And it really is grouped (more than one cue,
    // numbered in order).
    expect(made.captionsSrt, contains('\n2\n'));
  });

  testWidgets('through Cut the Pauses the timings are the remapped ones',
      (tester) async {
    // "before" at 44–45 and "after" at 54–55, with
    // a four-second silence at 48–52 (window-local
    // 8–12) cut out: in the tightened clip "after"
    // stands at 10–11, not 14–15.
    final made = await renderMoment(
      tester,
      segments: [word('before', 44, 45), word('after', 54, 55)],
      tightenPauses: true,
      silenceFinder: FakeSilenceFinder(
        spans: const [
          SilenceSpan(
            start: Duration(seconds: 8),
            end: Duration(seconds: 12),
          ),
        ],
      ),
    );
    expect(made.captionsSrt, isNotNull);
    expect(
      made.captionsSrt,
      contains('00:00:04,000 --> 00:00:05,000\nbefore'),
    );
    expect(
      made.captionsSrt,
      contains('00:00:10,000 --> 00:00:11,000\nafter'),
    );
    // The uncut time appears nowhere.
    expect(made.captionsSrt, isNot(contains('00:00:14,000')));
  });

  testWidgets('a clip with no words carries no SRT', (tester) async {
    final made = await renderMoment(tester, segments: const []);
    expect(made.captionsSrt, isNull);
  });

  group('the exporter', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    // The share route's calls, recorded through a
    // mock handler on the standing media channel.
    final shared = <MethodCall>[];

    setUp(() {
      shared.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('editor/media'), (
            call,
          ) async {
            shared.add(call);
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('editor/media'),
            null,
          );
    });

    test('writes the text beside the clip and shares the .srt', () async {
      final clipPath = '${dir.path}/clip_123.mp4';
      await File(clipPath).writeAsBytes(const [1, 2, 3]);
      const clip = MadeClip(
        filePath: '/unused/clip_123.mp4',
        title: 'The clip',
        duration: Duration(seconds: 30),
        width: 1080,
        height: 1920,
        hasAudio: true,
        faceLayout: false,
        captionsSrt: fakeSrtText,
      );
      // The clip under its real temp path.
      final realClip = MadeClip(
        filePath: clipPath,
        title: clip.title,
        duration: clip.duration,
        width: clip.width,
        height: clip.height,
        hasAudio: true,
        faceLayout: false,
        captionsSrt: clip.captionsSrt,
      );
      final path = await AppClipSrtExporter().export(clip: realClip);
      expect(path, '${dir.path}/clip_123.srt');
      // The file stands with the exact text.
      expect(await File(path).readAsString(), fakeSrtText);
      // The share route was asked for exactly it.
      expect(shared, hasLength(1));
      expect(shared.single.method, 'shareFile');
      expect(shared.single.arguments['path'], path);
    });

    test('a clip with no words refuses, and writes nothing', () async {
      const clip = MadeClip(
        filePath: '/unused/clip_9.mp4',
        title: 'The quiet clip',
        duration: Duration(seconds: 30),
        width: 1080,
        height: 1920,
        hasAudio: true,
        faceLayout: false,
      );
      await expectLater(
        AppClipSrtExporter().export(clip: clip),
        throwsA(isA<ClipSrtException>()),
      );
      expect(shared, isEmpty);
    });
  });
}
