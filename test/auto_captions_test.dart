// auto_captions_test.dart — WAVE 68: Auto captions — the
// pure machinery and the platform listener, without a phone.
// The chunk plan, the extraction arguments, the channel
// answer's parsing, the proportional word split, the cue
// grouping, the timeline placement and the channel-error
// words are all pinned exactly; the platform listener is
// driven through a mocked channel and the fake runner, so
// its chunking, offsets, cleanup and named failures are
// proven the way the sheet will meet them.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A runner whose every extraction fails with ffmpeg's own
// words (the platform listener's audioFailed path).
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
      errorMessage: 'ffmpeg said no',
    );
  }
}

// One clip value for the timeline tests.
Clip clip(
  String id, {
  required double from,
  required double to,
  bool ignored = false,
}) {
  return Clip(
    id: id,
    sourcePath: '/media/$id.mp4',
    fileName: '$id.mp4',
    sourceDuration: const Duration(seconds: 30),
    trimStart: Duration(milliseconds: (from * 1000).round()),
    trimEnd: Duration(milliseconds: (to * 1000).round()),
    ignored: ignored,
  );
}

void main() {
  // The binding the platform-listener group mocks its
  // channel on (initialized once, here, before any group
  // body reads it).
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the chunk plan', () {
    test('an empty window plans nothing', () {
      expect(captionChunkPlan(Duration.zero), isEmpty);
    });

    test('a short window is one chunk of its own length', () {
      expect(
        captionChunkPlan(const Duration(seconds: 30)),
        [(Duration.zero, const Duration(seconds: 30))],
      );
    });

    test('a window of exactly one chunk is one chunk', () {
      expect(
        captionChunkPlan(const Duration(seconds: 60)),
        [(Duration.zero, const Duration(seconds: 60))],
      );
    });

    test('a long window splits into full chunks and a tail', () {
      expect(
        captionChunkPlan(const Duration(seconds: 150)),
        [
          (Duration.zero, const Duration(seconds: 60)),
          (const Duration(seconds: 60), const Duration(seconds: 60)),
          (const Duration(seconds: 120), const Duration(seconds: 30)),
        ],
      );
    });
  });

  group('the extraction arguments', () {
    test('they read only the window, mono at the '
        'recogniser\u2019s rate, as WAV', () {
      expect(
        captionAudioArgs(
          '/media/clip.mp4',
          start: const Duration(seconds: 5),
          duration: const Duration(seconds: 30),
          outputPath: '/files/captions/chunk.wav',
        ),
        [
          '-ss', '5.000',
          '-t', '30.000',
          '-i', '/media/clip.mp4',
          '-vn',
          '-ac', '1',
          '-ar', '16000',
          '-f', 'wav',
          '/files/captions/chunk.wav',
        ],
      );
    });
  });

  group('the channel answer\u2019s parsing', () {
    // The chunk every parse below reads against.
    const chunk = Duration(seconds: 30);

    test('nothing, a non-map and a blank text are no segment', () {
      expect(parseCaptionChunkResult(null, chunkLength: chunk), isNull);
      expect(parseCaptionChunkResult('words', chunkLength: chunk), isNull);
      expect(
        parseCaptionChunkResult(
          {'text': '   ', 'startMs': 0, 'endMs': 1000},
          chunkLength: chunk,
        ),
        isNull,
      );
    });

    test('a full answer reads its text, window and words', () {
      final segment = parseCaptionChunkResult(
        {
          'text': 'hello brave world',
          'startMs': 500,
          'endMs': 3500,
          'words': [
            {'word': 'hello', 'startMs': 500, 'endMs': 1500},
            {'word': 'brave', 'startMs': 1500, 'endMs': 2500},
            {'word': 'world', 'startMs': 2500, 'endMs': 3500},
          ],
        },
        chunkLength: chunk,
      );
      expect(
        segment,
        const RecognizedSegment(
          text: 'hello brave world',
          start: Duration(milliseconds: 500),
          end: Duration(milliseconds: 3500),
          words: [
            RecognizedWord(
              word: 'hello',
              start: Duration(milliseconds: 500),
              end: Duration(milliseconds: 1500),
            ),
            RecognizedWord(
              word: 'brave',
              start: Duration(milliseconds: 1500),
              end: Duration(milliseconds: 2500),
            ),
            RecognizedWord(
              word: 'world',
              start: Duration(milliseconds: 2500),
              end: Duration(milliseconds: 3500),
            ),
          ],
        ),
      );
    });

    test('times are pinned inside the chunk', () {
      final segment = parseCaptionChunkResult(
        {'text': 'late words', 'startMs': -50, 'endMs': 999999},
        chunkLength: chunk,
      );
      expect(segment!.start, Duration.zero);
      expect(segment.end, chunk);
    });

    test('an end at or before the start runs to the chunk\u2019s '
        'end', () {
      final segment = parseCaptionChunkResult(
        {'text': 'words', 'startMs': 2000, 'endMs': 1000},
        chunkLength: chunk,
      );
      expect(segment!.end, chunk);
    });

    test('no words, an empty word list and malformed entries '
        'all read as no timings', () {
      // No 'words' key at all.
      expect(
        parseCaptionChunkResult(
          {'text': 'words', 'startMs': 0, 'endMs': 1000},
          chunkLength: chunk,
        )!
            .words,
        isNull,
      );
      // An empty list.
      expect(
        parseCaptionChunkResult(
          {'text': 'words', 'startMs': 0, 'endMs': 1000, 'words': []},
          chunkLength: chunk,
        )!
            .words,
        isNull,
      );
      // Entries missing their word or a time are skipped —
      // here every entry is malformed, so no timings stand.
      expect(
        parseCaptionChunkResult(
          {
            'text': 'words',
            'startMs': 0,
            'endMs': 1000,
            'words': [
              {'startMs': 0, 'endMs': 500},
              {'word': 'half', 'startMs': 500},
              'not a map',
            ],
          },
          chunkLength: chunk,
        )!
            .words,
        isNull,
      );
      // One good entry among the malformed survives alone.
      expect(
        parseCaptionChunkResult(
          {
            'text': 'words',
            'startMs': 0,
            'endMs': 1000,
            'words': [
              {'word': 'half', 'startMs': 500},
              {'word': 'good', 'startMs': 0, 'endMs': 500},
            ],
          },
          chunkLength: chunk,
        )!
            .words,
        const [
          RecognizedWord(
            word: 'good',
            start: Duration.zero,
            end: Duration(milliseconds: 500),
          ),
        ],
      );
    });
  });

  group('the word timings', () {
    test('the recogniser\u2019s own timings are used as they came', () {
      const segment = RecognizedSegment(
        text: 'one two',
        start: Duration(seconds: 1),
        end: Duration(seconds: 3),
        words: [
          RecognizedWord(
            word: 'one',
            start: Duration(seconds: 1),
            end: Duration(seconds: 2),
          ),
          RecognizedWord(
            word: 'two',
            start: Duration(seconds: 2),
            end: Duration(seconds: 3),
          ),
        ],
      );
      expect(timedWordsForSegment(segment), segment.words);
    });

    test('without timings, the segment splits by word length', () {
      // Lengths 2, 4, 2 of 8 letters over 10 seconds:
      // shares of 2.5s, 5s and 2.5s, laid end to end.
      const segment = RecognizedSegment(
        text: 'aa bbbb cc',
        start: Duration(seconds: 2),
        end: Duration(seconds: 12),
      );
      expect(
        timedWordsForSegment(segment),
        const [
          RecognizedWord(
            word: 'aa',
            start: Duration(seconds: 2),
            end: Duration(milliseconds: 4500),
          ),
          RecognizedWord(
            word: 'bbbb',
            start: Duration(milliseconds: 4500),
            end: Duration(milliseconds: 9500),
          ),
          RecognizedWord(
            word: 'cc',
            start: Duration(milliseconds: 9500),
            end: Duration(seconds: 12),
          ),
        ],
      );
    });

    test('a single word takes the whole segment, exactly', () {
      const segment = RecognizedSegment(
        text: 'hello',
        start: Duration(milliseconds: 300),
        end: Duration(milliseconds: 1750),
      );
      expect(
        timedWordsForSegment(segment),
        const [
          RecognizedWord(
            word: 'hello',
            start: Duration(milliseconds: 300),
            end: Duration(milliseconds: 1750),
          ),
        ],
      );
    });
  });

  group('the cue grouping', () {
    test('seven words make a cue; the eighth opens a new one', () {
      // Eight words, each half a second, back to back.
      final segment = RecognizedSegment(
        text: 'w1 w2 w3 w4 w5 w6 w7 w8',
        start: Duration.zero,
        end: const Duration(seconds: 4),
        words: [
          for (var i = 0; i < 8; i++)
            RecognizedWord(
              word: 'w${i + 1}',
              start: Duration(milliseconds: i * 500),
              end: Duration(milliseconds: (i + 1) * 500),
            ),
        ],
      );
      final cues = groupCaptionCues(
        [segment],
        timelineStart: Duration.zero,
      );
      expect(cues, hasLength(2));
      expect(cues[0].text, 'w1 w2 w3 w4 w5 w6 w7');
      expect(cues[0].startSeconds, 0);
      expect(cues[0].endSeconds, 3.5);
      expect(cues[1].text, 'w8');
      expect(cues[1].startSeconds, 3.5);
      expect(cues[1].endSeconds, 4);
    });

    test('a cue never spans more than three and a half seconds', () {
      // Four slow words: the fourth would stretch the cue to
      // 4 seconds, so it opens a new cue at 3.
      const segment = RecognizedSegment(
        text: 'one two three four',
        start: Duration.zero,
        end: Duration(seconds: 4),
        words: [
          RecognizedWord(
            word: 'one',
            start: Duration.zero,
            end: Duration(seconds: 1),
          ),
          RecognizedWord(
            word: 'two',
            start: Duration(seconds: 1),
            end: Duration(seconds: 2),
          ),
          RecognizedWord(
            word: 'three',
            start: Duration(seconds: 2),
            end: Duration(seconds: 3),
          ),
          RecognizedWord(
            word: 'four',
            start: Duration(seconds: 3),
            end: Duration(seconds: 4),
          ),
        ],
      );
      final cues = groupCaptionCues(
        [segment],
        timelineStart: Duration.zero,
      );
      expect(cues, hasLength(2));
      expect(cues[0].text, 'one two three');
      expect(cues[1].text, 'four');
    });

    test('a cue never spans two segments', () {
      // Two short segments with room to spare: still two cues
      // — the pause between segments closes the first.
      const first = RecognizedSegment(
        text: 'hello there',
        start: Duration.zero,
        end: Duration(seconds: 1),
      );
      const second = RecognizedSegment(
        text: 'again now',
        start: Duration(seconds: 2),
        end: Duration(seconds: 3),
      );
      final cues = groupCaptionCues(
        [first, second],
        timelineStart: Duration.zero,
      );
      expect(cues, hasLength(2));
      expect(cues[0].text, 'hello there');
      expect(cues[1].text, 'again now');
    });

    test('the timeline start lands on the cue and its words', () {
      const segment = RecognizedSegment(
        text: 'hello world',
        start: Duration(seconds: 1),
        end: Duration(seconds: 2),
        words: [
          RecognizedWord(
            word: 'hello',
            start: Duration(seconds: 1),
            end: Duration(milliseconds: 1500),
          ),
          RecognizedWord(
            word: 'world',
            start: Duration(milliseconds: 1500),
            end: Duration(seconds: 2),
          ),
        ],
      );
      final cues = groupCaptionCues(
        [segment],
        timelineStart: const Duration(seconds: 10),
      );
      expect(cues, hasLength(1));
      expect(cues.single.startSeconds, 11);
      expect(cues.single.endSeconds, 12);
      expect(
        cues.single.words,
        const [
          CaptionWord(
            text: 'hello',
            startSeconds: 11,
            endSeconds: 11.5,
          ),
          CaptionWord(
            text: 'world',
            startSeconds: 11.5,
            endSeconds: 12,
          ),
        ],
      );
    });

    test('a segment without timings groups by the split', () {
      // Two words of equal length over two seconds: the
      // proportional split gives each a second, and the cue
      // carries those estimated timings.
      const segment = RecognizedSegment(
        text: 'ab cd',
        start: Duration.zero,
        end: Duration(seconds: 2),
      );
      final cues = groupCaptionCues(
        [segment],
        timelineStart: Duration.zero,
      );
      expect(cues, hasLength(1));
      expect(
        cues.single.words,
        const [
          CaptionWord(text: 'ab', startSeconds: 0, endSeconds: 1),
          CaptionWord(text: 'cd', startSeconds: 1, endSeconds: 2),
        ],
      );
    });
  });

  group('the timeline placement', () {
    test('a clip\u2019s start is the played lengths before it, '
        'ignored clips counting for nothing', () {
      // A plays 10s, B is ignored (would be 5s), C plays 4s.
      final a = clip('a', from: 0, to: 10);
      final b = clip('b', from: 0, to: 5, ignored: true);
      final c = clip('c', from: 0, to: 4);
      final project = Project(clips: [a, b, c]);
      expect(clipTimelineStart(project, a), Duration.zero);
      expect(clipTimelineStart(project, c), const Duration(seconds: 10));
      // The ignored clip itself has no timeline place.
      expect(clipTimelineStart(project, b), isNull);
      // A clip not on the timeline has none either.
      expect(clipTimelineStart(project, clip('z', from: 0, to: 1)), isNull);
    });
  });

  group('the model\u2019s wave-68 pieces', () {
    test('word timings ride the line\u2019s JSON, and a line '
        'without them writes none', () {
      const line = CaptionLine(
        startSeconds: 1,
        endSeconds: 3,
        text: 'hello world',
        words: [
          CaptionWord(text: 'hello', startSeconds: 1, endSeconds: 2),
          CaptionWord(text: 'world', startSeconds: 2, endSeconds: 3),
        ],
      );
      // The round trip keeps the line whole.
      expect(CaptionLine.fromJson(line.toJson()), line);
      // A hand-typed line's map carries no 'words' key — its
      // saved form is what it has always been.
      const plain = CaptionLine(
        startSeconds: 0,
        endSeconds: 2,
        text: 'typed',
      );
      expect(plain.toJson().containsKey('words'), isFalse);
      expect(CaptionLine.fromJson(plain.toJson()), plain);
      // A save from before wave 68 (no 'words' key) loads
      // with no timings.
      expect(
        CaptionLine.fromJson({'start': 0, 'end': 2, 'text': 'old'}),
        plain.copyWith(text: 'old'),
      );
    });

    test('the look rides the style\u2019s JSON, defaulting to '
        'standard', () {
      const clipper = CaptionStyle(look: CaptionLook.clipper);
      expect(CaptionStyle.fromJson(clipper.toJson()), clipper);
      // A save from before the look existed loads standard.
      expect(
        CaptionStyle.fromJson({'size': 'medium'}).look,
        CaptionLook.standard,
      );
      expect(const CaptionStyle().look, CaptionLook.standard);
    });

    test('highlight windows cover the line with no gaps', () {
      // Words heard at 2.5–3, 3.5–4 and 5–5.5 inside a
      // 2–6 line: the lights stretch to cover the whole line.
      const line = CaptionLine(
        startSeconds: 2,
        endSeconds: 6,
        text: 'one two three',
        words: [
          CaptionWord(text: 'one', startSeconds: 2.5, endSeconds: 3),
          CaptionWord(text: 'two', startSeconds: 3.5, endSeconds: 4),
          CaptionWord(text: 'three', startSeconds: 5, endSeconds: 5.5),
        ],
      );
      expect(
        captionHighlightWindows(line),
        [(2.0, 3.5), (3.5, 5.0), (5.0, 6.0)],
      );
      // A line without timings has no windows.
      expect(
        captionHighlightWindows(
          const CaptionLine(startSeconds: 0, endSeconds: 2, text: 'x'),
        ),
        isEmpty,
      );
    });

    test('the standing line and the lit word read one moment', () {
      // Two lines, the second carrying timed words.
      const settings = CaptionSettings(
        enabled: true,
        lines: [
          CaptionLine(startSeconds: 0, endSeconds: 2, text: 'first'),
          CaptionLine(
            startSeconds: 2,
            endSeconds: 6,
            text: 'one two three',
            words: [
              CaptionWord(text: 'one', startSeconds: 2.5, endSeconds: 3),
              CaptionWord(text: 'two', startSeconds: 3.5, endSeconds: 4),
              CaptionWord(
                text: 'three',
                startSeconds: 5,
                endSeconds: 5.5,
              ),
            ],
          ),
        ],
      );
      expect(captionLineAt(settings, 1)?.text, 'first');
      expect(captionLineAt(settings, 4.5)?.text, 'one two three');
      // A moment between lines stands under nothing.
      expect(captionLineAt(settings, 7), isNull);
      // The lit word at 3.7 is 'two' (index 1); before the
      // first word's own start, its light already stands
      // (the windows cover the line — see above).
      final line = settings.lines[1];
      expect(captionActiveWordIndex(line, 3.7), 1);
      expect(captionActiveWordIndex(line, 2.2), 0);
      expect(captionActiveWordIndex(line, 5.9), 2);
      expect(captionActiveWordIndex(line, 6.5), -1);
    });
  });

  group('the channel error words', () {
    test('known codes read in plain English with the '
        'language\u2019s name', () {
      expect(
        captionChannelErrorMessage(
          'languageNotDownloaded',
          CaptionLanguage.urdu,
          'platform detail',
        ),
        contains('Urdu is not downloaded on this phone'),
      );
      expect(
        captionChannelErrorMessage(
          'languageNotSupported',
          CaptionLanguage.hindi,
          null,
        ),
        contains('does not support Hindi'),
      );
      expect(
        captionChannelErrorMessage('noService', CaptionLanguage.english, null),
        contains('no speech recognition service'),
      );
      expect(
        captionChannelErrorMessage(
          'noPermission',
          CaptionLanguage.english,
          null,
        ),
        contains('Microphone permission is needed'),
      );
    });

    test('an unknown code passes the platform\u2019s own words '
        'through', () {
      expect(
        captionChannelErrorMessage(
          'recognizerFailed',
          CaptionLanguage.english,
          'The phone\u2019s speech listener stopped (error 7).',
        ),
        'The phone\u2019s speech listener stopped (error 7).',
      );
      // And with no platform words, a plain generic stands.
      expect(
        captionChannelErrorMessage(
          'recognizerFailed',
          CaptionLanguage.english,
          null,
        ),
        contains('could not listen'),
      );
    });
  });

  group('the platform listener', () {
    // The channel the listener talks to (mocked per test).
    const channel = MethodChannel('editor/captions');
    // The messenger the mocks register on.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    // A fresh temp folder per test (the chunk WAVs' home).
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('auto_captions_');
    });

    tearDown(() async {
      // No mock may leak into another test.
      messenger.setMockMethodCallHandler(channel, null);
      await tempDir.delete(recursive: true);
    });

    // A listener over the fake runner and the temp folder.
    PlatformCaptionRecognizer listener({FfmpegRunner? runner}) {
      return PlatformCaptionRecognizer(
        runner: runner ?? FakeFfmpegRunner(),
        channel: channel,
        filesDirPath: () async => tempDir.path,
      );
    }

    test('a two-chunk window is extracted, asked and offset', () async {
      // The channel's answers, one per chunk, and its calls.
      final answers = <Object?>[
        {
          'text': 'first part',
          'startMs': 1000,
          'endMs': 60000,
          'words': [
            {'word': 'first', 'startMs': 1000, 'endMs': 2000},
            {'word': 'part', 'startMs': 2000, 'endMs': 3000},
          ],
        },
        {'text': 'second part', 'startMs': 0, 'endMs': 30000},
      ];
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return answers.removeAt(0);
      });
      // The runner the extraction runs through.
      final runner = FakeFfmpegRunner();
      // Listen to a 90-second window in Urdu.
      final segments = await listener(runner: runner).recognize(
        sourcePath: '/media/clip.mp4',
        windowStart: const Duration(seconds: 5),
        windowLength: const Duration(seconds: 90),
        language: CaptionLanguage.urdu,
      );
      // Two extractions: the window's chunks, read from the
      // trim start (5s in) at 5s and 65s.
      expect(runner.calls, hasLength(2));
      expect(runner.calls[0][1], '5.000');
      expect(runner.calls[1][1], '65.000');
      // Two channel asks: the chunk files, the language tag,
      // the chunk lengths.
      expect(calls, hasLength(2));
      expect(calls[0].method, 'recognize');
      expect(calls[0].arguments['language'], 'ur');
      expect(calls[0].arguments['durationMs'], 60000);
      expect(calls[1].arguments['durationMs'], 30000);
      expect(
        calls[0].arguments['path'],
        '${tempDir.path}/captions/auto_caption_chunk_0.wav',
      );
      // The segments: the first as parsed, the second shifted
      // by its chunk's offset (60s into the window).
      expect(segments, hasLength(2));
      expect(segments[0].start, const Duration(seconds: 1));
      expect(segments[1].text, 'second part');
      expect(segments[1].start, const Duration(seconds: 60));
      expect(segments[1].end, const Duration(seconds: 90));
      // The chunk WAVs are gone: no extracted audio is left
      // behind in the files folder.
      final leftovers = await Directory('${tempDir.path}/captions')
          .list()
          .toList();
      expect(leftovers, isEmpty);
    });

    test('progress is reported per finished chunk', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        return {'text': 'words', 'startMs': 0, 'endMs': 1000};
      });
      // The fractions the sheet would have shown.
      final seen = <double>[];
      await listener().recognize(
        sourcePath: '/media/clip.mp4',
        windowStart: Duration.zero,
        windowLength: const Duration(seconds: 90),
        language: CaptionLanguage.english,
        onProgress: seen.add,
      );
      expect(seen, [0.5, 1.0]);
    });

    test('chunks with no speech are skipped, not fatal', () async {
      // The first chunk hears nothing; the second hears words.
      final answers = <Object?>[
        null,
        {'text': 'late words', 'startMs': 0, 'endMs': 30000},
      ];
      messenger.setMockMethodCallHandler(channel, (call) async {
        return answers.removeAt(0);
      });
      final segments = await listener().recognize(
        sourcePath: '/media/clip.mp4',
        windowStart: Duration.zero,
        windowLength: const Duration(seconds: 90),
        language: CaptionLanguage.english,
      );
      expect(segments, hasLength(1));
      expect(segments.single.text, 'late words');
    });

    test('when every chunk hears nothing, the failure is named '
        'noWords', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      await expectLater(
        listener().recognize(
          sourcePath: '/media/clip.mp4',
          windowStart: Duration.zero,
          windowLength: const Duration(seconds: 30),
          language: CaptionLanguage.english,
        ),
        throwsA(
          isA<CaptionRecognitionException>()
              .having((e) => e.code, 'code', 'noWords')
              .having(
                (e) => e.message,
                'message',
                contains('No words could be heard'),
              ),
        ),
      );
    });

    test('a channel failure keeps its code and earns its '
        'plain words', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'languageNotDownloaded',
          message: 'The language is not downloaded on this phone.',
        );
      });
      await expectLater(
        listener().recognize(
          sourcePath: '/media/clip.mp4',
          windowStart: Duration.zero,
          windowLength: const Duration(seconds: 30),
          language: CaptionLanguage.urdu,
        ),
        throwsA(
          isA<CaptionRecognitionException>()
              .having((e) => e.code, 'code', 'languageNotDownloaded')
              .having(
                (e) => e.message,
                'message',
                contains('Urdu is not downloaded on this phone'),
              ),
        ),
      );
    });

    test('a channel with no handler is the noService failure', () async {
      // No mock registered at all: the channel has no handler
      // on this platform, as on a desktop build.
      await expectLater(
        listener().recognize(
          sourcePath: '/media/clip.mp4',
          windowStart: Duration.zero,
          windowLength: const Duration(seconds: 30),
          language: CaptionLanguage.english,
        ),
        throwsA(
          isA<CaptionRecognitionException>()
              .having((e) => e.code, 'code', 'noService'),
        ),
      );
    });

    test('a failed extraction is named with ffmpeg\u2019s words', () async {
      await expectLater(
        listener(runner: _FailingRunner()).recognize(
          sourcePath: '/media/clip.mp4',
          windowStart: Duration.zero,
          windowLength: const Duration(seconds: 30),
          language: CaptionLanguage.english,
        ),
        throwsA(
          isA<CaptionRecognitionException>()
              .having((e) => e.code, 'code', 'audioFailed')
              .having(
                (e) => e.message,
                'message',
                contains('ffmpeg said no'),
              ),
        ),
      );
    });

    test('a cancel between chunks ends the flight as cancelled', () async {
      // The listener under test (its cancel is called from
      // inside the first chunk's answer).
      late PlatformCaptionRecognizer recognizer;
      messenger.setMockMethodCallHandler(channel, (call) async {
        // The sheet's own cancel call rides the same channel.
        if (call.method == 'cancel') return null;
        // After the first chunk is answered, the user cancels.
        recognizer.cancel();
        return {'text': 'words', 'startMs': 0, 'endMs': 1000};
      });
      recognizer = listener();
      await expectLater(
        recognizer.recognize(
          sourcePath: '/media/clip.mp4',
          windowStart: Duration.zero,
          windowLength: const Duration(seconds: 90),
          language: CaptionLanguage.english,
        ),
        throwsA(
          isA<CaptionRecognitionException>()
              .having((e) => e.code, 'code', 'cancelled'),
        ),
      );
    });

    test('an empty window is refused before any listening', () async {
      await expectLater(
        listener().recognize(
          sourcePath: '/media/clip.mp4',
          windowStart: Duration.zero,
          windowLength: Duration.zero,
          language: CaptionLanguage.english,
        ),
        throwsA(
          isA<CaptionRecognitionException>()
              .having((e) => e.code, 'code', 'emptyWindow'),
        ),
      );
    });
  });
}
