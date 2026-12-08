// wave92_ai_client_test.dart — WAVE 92's AI core,
// proven without any live call (no key exists on
// this machine — the HTTP seam's fake stands in):
//   * the request the picker builds (endpoint,
//     key header, transcript inside, podcast-first
//     instructions);
//   * transcript chunking for very long videos
//     (honest parts, never a silent truncation);
//   * the hard validation: bounds, the 15–60 s
//     band AFTER word-boundary snapping, words
//     actually inside, overlap, the cap — every
//     refusal counted as a drop;
//   * the error mapping (429 = quota, a rejected
//     key = invalid, transport = network) for both
//     picking and the Test key check;
//   * the key store: one key, saved/loaded/cleared.

import 'dart:convert';

import 'package:editor/engine/ai_moments.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A segment of [seconds] one-second words starting
// at [startSeconds]: word i is "w<i>", timed
// exactly [start+i, start+i+1].
RecognizedSegment wordSegment(int startSeconds, int seconds) {
  final words = [
    for (var i = 0; i < seconds; i++)
      RecognizedWord(
        word: 'w${startSeconds + i}',
        start: Duration(seconds: startSeconds + i),
        end: Duration(seconds: startSeconds + i + 1),
      ),
  ];
  return RecognizedSegment(
    text: words.map((w) => w.word).join(' '),
    start: Duration(seconds: startSeconds),
    end: Duration(seconds: startSeconds + seconds),
    words: words,
  );
}

// The timed words of [segments], the validation's
// ground truth.
List<RecognizedWord> allWords(List<RecognizedSegment> segments) => [
  for (final segment in segments) ...timedWordsForSegment(segment),
];

void main() {
  group('the request the picker builds', () {
    test('endpoint, key header, transcript and podcast-first prompt',
        () async {
      final http = FakeAiHttpClient(
        answerText:
            '[{"start": 5, "end": 35, "title": "The big story"}]',
      );
      final ai = GeminiMomentAi(http);
      final outcome = await ai.pickMoments(
        apiKey: 'KEY-123',
        segments: [wordSegment(0, 60)],
        sourceDuration: const Duration(seconds: 60),
        count: 3,
      );
      expect(outcome.moments, hasLength(1));
      expect(outcome.moments.single.start, const Duration(seconds: 5));
      expect(outcome.moments.single.end, const Duration(seconds: 35));
      expect(outcome.moments.single.title, 'The big story');
      expect(outcome.dropped, 0);
      // Exactly one request, to Google's endpoint,
      // the key in its header (never the URL).
      expect(http.requests, hasLength(1));
      final request = http.requests.single;
      expect(request.url.host, 'generativelanguage.googleapis.com');
      expect(request.url.path, contains('gemini-3.1-flash-lite'));
      expect(request.url.toString(), isNot(contains('KEY-123')));
      expect(request.headers['x-goog-api-key'], 'KEY-123');
      // The body: the transcript with its stamps,
      // and the podcast-first picking instructions.
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final prompt =
          ((body['contents'] as List).first['parts'] as List).first['text']
              as String;
      expect(prompt, contains('[0:00] w0 w1 w2'));
      expect(prompt, contains('podcast'));
      expect(prompt, contains('stand completely on their own'));
      expect(prompt, contains('question-and-answer'));
      expect(prompt, contains('Between 15 and 60 seconds'));
    });

    test('a fenced answer still parses', () async {
      final http = FakeAiHttpClient(
        answerText:
            '```json\n[{"start": 5, "end": 35, "title": "Fenced"}]\n```',
      );
      final outcome = await GeminiMomentAi(http).pickMoments(
        apiKey: 'K',
        segments: [wordSegment(0, 60)],
        sourceDuration: const Duration(seconds: 60),
        count: 3,
      );
      expect(outcome.moments.single.title, 'Fenced');
    });

    test('an unparseable answer is the badAnswer failure', () async {
      final http = FakeAiHttpClient(answerText: 'no json here');
      await expectLater(
        GeminiMomentAi(http).pickMoments(
          apiKey: 'K',
          segments: [wordSegment(0, 60)],
          sourceDuration: const Duration(seconds: 60),
          count: 3,
        ),
        throwsA(
          isA<AiException>().having(
            (e) => e.kind,
            'kind',
            AiFailureKind.badAnswer,
          ),
        ),
      );
    });

    test('no transcript at all: badAnswer, and no request is made',
        () async {
      final http = FakeAiHttpClient();
      await expectLater(
        GeminiMomentAi(http).pickMoments(
          apiKey: 'K',
          segments: const [],
          sourceDuration: const Duration(seconds: 60),
          count: 3,
        ),
        throwsA(isA<AiException>()),
      );
      expect(http.requests, isEmpty);
    });
  });

  group('chunking', () {
    test('a very long transcript is asked about in parts', () async {
      // 30 one-minute segments, each ~2.5 K
      // characters of transcript: ~75 K in all,
      // over the 60 K per-request budget.
      final segments = [
        for (var s = 0; s < 30; s++)
          RecognizedSegment(
            text: List.filled(420, 'podcast').join(' '),
            start: Duration(seconds: s * 60),
            end: Duration(seconds: s * 60 + 60),
          ),
      ];
      final http = FakeAiHttpClient();
      http.responses.addAll([
        AiHttpResponse(
          200,
          geminiAnswerBody(
            '[{"start": 10, "end": 40, "title": "Early story"}]',
          ),
        ),
        AiHttpResponse(
          200,
          geminiAnswerBody(
            '[{"start": 1500, "end": 1540, "title": "Late story"}]',
          ),
        ),
      ]);
      final outcome = await GeminiMomentAi(http).pickMoments(
        apiKey: 'K',
        segments: segments,
        sourceDuration: const Duration(seconds: 1800),
        count: 4,
      );
      // Two requests (two chunks), one moment from
      // each, nothing dropped.
      expect(http.requests, hasLength(2));
      expect(
        outcome.moments.map((m) => m.title),
        ['Early story', 'Late story'],
      );
      expect(outcome.dropped, 0);
      // The second request's transcript starts
      // where the first chunk ended (a later stamp,
      // not [0:00]).
      final secondBody = http.requests[1].body;
      expect(secondBody, isNot(contains('[0:00]')));
    });
  });

  group('validation', () {
    // Words tile 0–120 s, one per second.
    final segments = [wordSegment(0, 120)];
    final words = allWords(segments);

    AiPickOutcome validate(List<dynamic> raw, {int cap = 10}) {
      return validateAiMoments(
        raw: raw,
        words: words,
        sourceDuration: const Duration(seconds: 120),
        cap: cap,
      );
    }

    test('a sound entry stands, snapped to word boundaries', () {
      final outcome = validate([
        {'start': 10.4, 'end': 40.6, 'title': 'Snapped'},
      ]);
      expect(outcome.dropped, 0);
      final moment = outcome.moments.single;
      // 10.4 lands in word 10 (10–11) → start 10;
      // 40.6 lands in word 40 (40–41) → end 41.
      expect(moment.start, const Duration(seconds: 10));
      expect(moment.end, const Duration(seconds: 41));
    });

    test('out-of-bounds, wrong lengths and junk all drop, counted', () {
      final outcome = validate([
        {'start': -5, 'end': 40, 'title': 'before the video'},
        {'start': 10, 'end': 130, 'title': 'past the end'},
        {'start': 40, 'end': 30, 'title': 'backwards'},
        {'start': 10, 'end': 20, 'title': 'too short (10 s)'},
        {'start': 0, 'end': 90, 'title': 'too long (90 s)'},
        {'start': '10', 'end': 40, 'title': 'string times'},
        'not even a map',
        {'start': 10, 'end': 40, 'title': 'The keeper'},
      ]);
      expect(outcome.moments.map((m) => m.title), ['The keeper']);
      expect(outcome.dropped, 7);
    });

    test('a missing title falls back to the moment\u2019s own words',
        () {
      final outcome = validate([
        {'start': 10, 'end': 40},
      ]);
      expect(outcome.moments.single.title, 'w10 w11 w12 w13 w14 w15');
    });

    test('a near-duplicate of an accepted moment drops', () {
      final outcome = validate([
        {'start': 10, 'end': 40, 'title': 'First'},
        {'start': 12, 'end': 42, 'title': 'Same story again'},
        {'start': 60, 'end': 90, 'title': 'Another'},
      ]);
      expect(outcome.moments.map((m) => m.title), ['First', 'Another']);
      expect(outcome.dropped, 1);
    });

    test('entries past the cap drop and count', () {
      final outcome = validate([
        {'start': 0, 'end': 30, 'title': 'One'},
        {'start': 40, 'end': 70, 'title': 'Two'},
        {'start': 80, 'end': 110, 'title': 'Three'},
      ], cap: 2);
      expect(outcome.moments, hasLength(2));
      expect(outcome.dropped, 1);
    });

    test('a window over a wordless gap drops', () {
      // Words only 0–30 and 90–120: a 40–70
      // proposal snaps to nothing speakable.
      final gapped = [wordSegment(0, 30), wordSegment(90, 30)];
      final outcome = validateAiMoments(
        raw: [
          {'start': 40, 'end': 70, 'title': 'Over silence'},
        ],
        words: allWords(gapped),
        sourceDuration: const Duration(seconds: 120),
        cap: 5,
      );
      expect(outcome.moments, isEmpty);
      expect(outcome.dropped, 1);
    });
  });

  group('error mapping', () {
    Future<AiFailureKind> kindFor(AiHttpResponse response) async {
      final http = FakeAiHttpClient();
      http.responses.add(response);
      try {
        await GeminiMomentAi(http).pickMoments(
          apiKey: 'K',
          segments: [wordSegment(0, 60)],
          sourceDuration: const Duration(seconds: 60),
          count: 3,
        );
        fail('should have thrown');
      } on AiException catch (e) {
        return e.kind;
      }
    }

    test('429 is quota', () async {
      expect(
        await kindFor(const AiHttpResponse(429, 'RESOURCE_EXHAUSTED')),
        AiFailureKind.quota,
      );
    });

    test('a body naming the key is invalidKey; so is a bare 403',
        () async {
      expect(
        await kindFor(
          const AiHttpResponse(
            400,
            '{"error": {"status": "API_KEY_INVALID"}}',
          ),
        ),
        AiFailureKind.invalidKey,
      );
      expect(
        await kindFor(const AiHttpResponse(403, '{}')),
        AiFailureKind.invalidKey,
      );
    });

    test('a 500 is a service error', () async {
      expect(
        await kindFor(const AiHttpResponse(500, 'oops')),
        AiFailureKind.service,
      );
    });

    test('a transport failure is network', () async {
      final http = FakeAiHttpClient()
        ..error = const AiException(AiFailureKind.network);
      await expectLater(
        GeminiMomentAi(http).pickMoments(
          apiKey: 'K',
          segments: [wordSegment(0, 60)],
          sourceDuration: const Duration(seconds: 60),
          count: 3,
        ),
        throwsA(
          isA<AiException>().having(
            (e) => e.kind,
            'kind',
            AiFailureKind.network,
          ),
        ),
      );
    });
  });

  group('the Test key check', () {
    test('a 200 answers works', () async {
      final http = FakeAiHttpClient(answerText: 'OK');
      expect(await GeminiMomentAi(http).testKey('K'), AiKeyCheck.works);
      // The test call is tiny: a capped output.
      expect(http.requests.single.body, contains('maxOutputTokens'));
    });

    test('each failure maps to its own check answer', () async {
      Future<AiKeyCheck> checkFor(AiHttpResponse response) {
        final http = FakeAiHttpClient();
        http.responses.add(response);
        return GeminiMomentAi(http).testKey('K');
      }

      expect(
        await checkFor(const AiHttpResponse(403, '{}')),
        AiKeyCheck.invalidKey,
      );
      expect(
        await checkFor(const AiHttpResponse(429, '')),
        AiKeyCheck.quotaReached,
      );
      expect(
        await checkFor(const AiHttpResponse(500, '')),
        AiKeyCheck.serviceError,
      );
      final offline = FakeAiHttpClient()
        ..error = const AiException(AiFailureKind.network);
      expect(
        await GeminiMomentAi(offline).testKey('K'),
        AiKeyCheck.unreachable,
      );
    });
  });

  group('the key store', () {
    test('one key: save (trimmed), load, clear', () async {
      final store = AiKeyStore(MemoryKeyValueStore());
      expect(await store.load(), '');
      await store.save('  KEY-9  ');
      expect(await store.load(), 'KEY-9');
      await store.save('KEY-10');
      expect(await store.load(), 'KEY-10');
      await store.clear();
      expect(await store.load(), '');
    });
  });
}
