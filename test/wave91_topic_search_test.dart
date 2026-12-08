// wave91_topic_search_test.dart — WAVE 91: Find a
// topic (engine/topic_search.dart) and the moment
// a match makes (engine/direct_clip_moments.dart's
// momentAroundMatch).
//
// The search's promises, pinned: a word matches
// wherever it is spoken (case-insensitive, the
// recogniser's punctuation never blocking); a
// phrase matches only as consecutive words; each
// match carries its time and the spoken line
// around it; and the moment shaped around a match
// wears the standing window rules — centred on
// the match, snapped to speech, inside the
// 15–60 s band — with its title drawn from its own
// words.

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_moments.dart';
import 'package:editor/engine/topic_search.dart';
import 'package:flutter_test/flutter_test.dart';

// One recognised segment: [text]'s words standing
// one second apart from [startSeconds], each a
// second long.
RecognizedSegment segment(String text, double startSeconds) {
  final words = text.split(' ');
  return RecognizedSegment(
    text: text,
    start: Duration(milliseconds: (startSeconds * 1000).round()),
    end: Duration(
      milliseconds: ((startSeconds + words.length) * 1000).round(),
    ),
    words: [
      for (var i = 0; i < words.length; i++)
        RecognizedWord(
          word: words[i],
          start: Duration(
            milliseconds: ((startSeconds + i) * 1000).round(),
          ),
          end: Duration(
            milliseconds: ((startSeconds + i + 1) * 1000).round(),
          ),
        ),
    ],
  );
}

// The searched video's speech: two stretches, one
// at 100 s and one at 200 s, the word "harbour" in
// both, wearing different cases and punctuation.
List<RecognizedSegment> speech() {
  return [
    segment('the harbour lights were fading fast', 100),
    segment('we crossed the Harbour at dawn, then the HARBOUR bells rang', 200),
  ];
}

void main() {
  group('findTopicMatches', () {
    test('a single word matches everywhere it is spoken', () {
      final matches = findTopicMatches(segments: speech(), query: 'harbour');
      // Once in the first stretch, twice in the
      // second — in time order.
      expect(matches, hasLength(3));
      expect(matches[0].at, const Duration(seconds: 101));
      expect(matches[1].at, const Duration(seconds: 203));
      expect(matches[2].at, const Duration(seconds: 208));
      // The match's own span: the word's second.
      expect(matches[0].matchEnd, const Duration(seconds: 102));
    });

    test('matching is case-insensitive on both sides', () {
      final matches = findTopicMatches(segments: speech(), query: 'HARBOUR');
      expect(matches, hasLength(3));
    });

    test('punctuation on a spoken word never blocks a match', () {
      // "dawn," is spoken with its comma; the plain
      // word still finds it.
      final matches = findTopicMatches(segments: speech(), query: 'dawn');
      expect(matches, hasLength(1));
      expect(matches.single.at, const Duration(seconds: 205));
    });

    test('a phrase matches only as consecutive words', () {
      // "the harbour" stands three times (once in
      // the first stretch, twice in the second);
      // "harbour bells" once; the words of "harbour
      // fast" both occur in the video but never side
      // by side — no match.
      expect(
        findTopicMatches(segments: speech(), query: 'the harbour'),
        hasLength(3),
      );
      expect(
        findTopicMatches(segments: speech(), query: 'harbour bells'),
        hasLength(1),
      );
      expect(
        findTopicMatches(segments: speech(), query: 'harbour fast'),
        isEmpty,
      );
    });

    test('the line around a match carries its context words', () {
      final matches = findTopicMatches(segments: speech(), query: 'lights');
      expect(matches, hasLength(1));
      // Two words before, the rest of the sentence
      // after (the context is five; the segment
      // ends first).
      expect(
        matches.single.line,
        'the harbour lights were fading fast',
      );
    });

    test('no match, an empty query, and no words all answer empty', () {
      expect(findTopicMatches(segments: speech(), query: 'zeppelin'), isEmpty);
      expect(findTopicMatches(segments: speech(), query: '   '), isEmpty);
      expect(findTopicMatches(segments: speech(), query: '!?,'), isEmpty);
      expect(
        findTopicMatches(segments: const [], query: 'harbour'),
        isEmpty,
      );
    });

    test('the normaliser strips edge punctuation and case', () {
      expect(normaliseTopicWord('"Harbour,"'), 'harbour');
      expect(normaliseTopicWord('dawn,'), 'dawn');
      expect(normaliseTopicWord('\u2014'), '');
      expect(normaliseTopicWord("don't"), "don't");
    });
  });

  group('momentAroundMatch', () {
    test('the window centres on the match, snapped to its sentence', () {
      // One long sentence 280–340 s; a match at its
      // middle. The seed window (291–321) stands
      // inside the sentence, so both edges snap to
      // the sentence's own — the full 60 s, the
      // band's cap exactly.
      final segments = [segment(
        'one two three four five six seven eight nine ten '
        'eleven twelve thirteen fourteen fifteen sixteen '
        'seventeen eighteen nineteen twenty',
        280,
      )];
      // The fixture's segment runs 280–300 by the
      // one-second-per-word recipe; stretch it by
      // hand to the 280–340 sentence this test means.
      final sentence = RecognizedSegment(
        text: segments.single.text,
        start: const Duration(seconds: 280),
        end: const Duration(seconds: 340),
        words: segments.single.words,
      );
      final moment = momentAroundMatch(
        matchStart: const Duration(seconds: 300),
        matchEnd: const Duration(seconds: 302),
        sourceDuration: const Duration(seconds: 900),
        segments: [sentence],
      );
      expect(moment.start, const Duration(seconds: 280));
      expect(moment.end, const Duration(seconds: 340));
      expect(moment.length, const Duration(seconds: 60));
      // The match stands inside, its middle the peak.
      expect(moment.peakAt, const Duration(seconds: 301));
      // Its title is drawn from its own words.
      expect(moment.title, isNotEmpty);
      expect(moment.title, startsWith('one two three'));
    });

    test('a match near the start clamps to the video\u2019s edge', () {
      final moment = momentAroundMatch(
        matchStart: const Duration(seconds: 5),
        matchEnd: const Duration(seconds: 6),
        sourceDuration: const Duration(seconds: 900),
        segments: const [],
      );
      expect(moment.start, Duration.zero);
      // The standing shape: the match's middle
      // (5.5 s) plus the 20 s tail, grown to the
      // band's floor if needed — 25.5 s stands.
      expect(moment.end, const Duration(milliseconds: 25500));
      expect(moment.length.inSeconds, inInclusiveRange(15, 60));
    });

    test('with no speech the plain shape stands (10 before, 20 after)', () {
      final moment = momentAroundMatch(
        matchStart: const Duration(seconds: 300),
        matchEnd: const Duration(seconds: 302),
        sourceDuration: const Duration(seconds: 900),
        segments: const [],
      );
      expect(moment.start, const Duration(seconds: 291));
      expect(moment.end, const Duration(seconds: 321));
      expect(moment.title, '');
      // The loudness fields stand at zero, honestly:
      // the moment was picked by its words.
      expect(moment.score, 0);
      expect(moment.louderDb, 0);
    });
  });
}
