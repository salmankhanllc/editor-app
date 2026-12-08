// topic_search.dart — WAVE 91: Find a topic, the
// honest on-device version of the cloud clippers'
// "topic search". Nothing here understands what
// the words MEAN — there is no model on the phone
// that could. What it does is simpler and says so
// on its face ("Finds where a word or phrase is
// spoken"): it searches the video's recognised
// words — the same words the captions are drawn
// from — for the typed word or phrase, and answers
// every place it is SPOKEN, with the time it is
// spoken at and the line of speech around it.
// Tapping a match makes a clip centred on it
// through the standing moment window rules
// (engine/direct_clip_moments.dart's
// momentAroundMatch) and the standing render path:
// a topic clip is a normal clip in every way that
// matters.
//
// Matching is case-insensitive, and punctuation
// clinging to a word's edges (the recogniser's
// "landed," or a quoted "go") never blocks a match:
// both the typed words and the spoken words are
// normalised the same way before they are compared.
// A phrase matches only as CONSECUTIVE spoken
// words, in order — the words scattered across a
// minute of speech are not the phrase.
//
// Pure Dart: the sheet hands in the analysis's
// recognised segments and reads matches back.

import 'caption_recognizer.dart';

/// One place the searched word or phrase is
/// spoken: when it starts and ends (source time),
/// and the line of speech around it — the words a
/// viewer would read on the results row, so they
/// can tell THIS mention from the others before
/// tapping it into a clip.
class TopicMatch {
  /// When the matched words start being spoken
  /// (source time).
  final Duration at;

  /// When the matched words finish being spoken
  /// (source time) — the match's own span, whose
  /// middle is where a made clip centres.
  final Duration matchEnd;

  /// The spoken line around the match: up to
  /// [findTopicMatches]' context words either side
  /// of it, in the recogniser's own words.
  final String line;

  const TopicMatch({
    required this.at,
    required this.matchEnd,
    required this.line,
  });
}

/// The comparison form of one word: lowercased,
/// with anything that is not a letter or a digit
/// stripped from its edges (quotes, commas, full
/// stops the recogniser leaves clinging). A word
/// that is ALL punctuation normalises to the empty
/// string — it can never be (part of) a match.
String normaliseTopicWord(String word) {
  final lower = word.toLowerCase();
  // The punctuation that clings to spoken words'
  // edges: sentence marks, quotes (straight and
  // curly), brackets, dashes, ellipses.
  const edgeMarks = '.,;:!?¿¡"\'\u2018\u2019\u201c\u201d«»()[]{}<>—–-…*_#@/\\|~^`';
  bool isEdgeMark(int index) => edgeMarks.contains(lower[index]);

  var start = 0;
  var end = lower.length;
  while (start < end && isEdgeMark(start)) {
    start++;
  }
  while (end > start && isEdgeMark(end - 1)) {
    end--;
  }
  return lower.substring(start, end);
}

/// Finds every place [query] is spoken in
/// [segments] (the analysis's recognised words, in
/// source time). [query] is one word or a short
/// phrase; a phrase matches only as consecutive
/// spoken words. [contextWords] is how many spoken
/// words either side of a match its line carries.
/// An empty or all-punctuation query, and a video
/// with no recognised words, both answer an empty
/// list — the sheet says why in each case (the
/// no-words state is the analysis's own, checked
/// before this is ever called).
List<TopicMatch> findTopicMatches({
  required List<RecognizedSegment> segments,
  required String query,
  int contextWords = 5,
}) {
  // The typed phrase, normalised word by word; a
  // word that normalises away (pure punctuation)
  // drops out, and nothing left means no search.
  final wanted = [
    for (final word in query.trim().split(RegExp(r'\s+')))
      if (word.isNotEmpty) normaliseTopicWord(word),
  ]..removeWhere((word) => word.isEmpty);
  if (wanted.isEmpty) return const [];

  final matches = <TopicMatch>[];
  for (final segment in segments) {
    // This segment's spoken words with their times
    // (the caption recogniser's own word timing —
    // the real timings when the recogniser gave
    // them, its honest proportional split when it
    // did not).
    final words = timedWordsForSegment(segment);
    if (words.length < wanted.length) continue;
    // The words' comparison forms, aligned with
    // [words] by index.
    final forms = [for (final word in words) normaliseTopicWord(word.word)];
    // Slide the phrase across the segment: a match
    // is [wanted] standing consecutively at i.
    for (var i = 0; i + wanted.length <= words.length; i++) {
      var hit = true;
      for (var k = 0; k < wanted.length; k++) {
        if (forms[i + k] != wanted[k]) {
          hit = false;
          break;
        }
      }
      if (!hit) continue;
      // The line around the match: the context
      // words either side, pinned to the segment
      // (a line never borrows words from the next
      // stretch of speech).
      final from = (i - contextWords) < 0 ? 0 : i - contextWords;
      final to = (i + wanted.length + contextWords) > words.length
          ? words.length
          : i + wanted.length + contextWords;
      matches.add(
        TopicMatch(
          at: words[i].start,
          matchEnd: words[i + wanted.length - 1].end,
          line: [
            for (var j = from; j < to; j++) words[j].word,
          ].join(' '),
        ),
      );
    }
  }
  // The segments stand in time order already; the
  // sort keeps the promise even for a hand-built
  // list.
  matches.sort((a, b) => a.at.compareTo(b.at));
  return matches;
}
