// perfect_cuts.dart — PERFECT CUTS (wave 75): the pure
// review that reads one clip's used window and proposes
// the cuts a careful editor would make — long pauses,
// lines said twice, and tries given up on halfway.
//
// Everything here is evidence on the device, and every
// function is pure (the sheet and the tests drive them
// with no phone and no ffmpeg):
//   * PAUSES rest on the silence scan's ranges
//     (engine/silence_finder.dart) — the same evidence
//     Cut Silences lists, read with a user-chosen
//     threshold and a kept breath (see pauseProposals).
//   * REPETITIONS and BAD TAKES rest on the caption
//     transcript: the project's own caption lines for
//     this clip's window, converted to timed segments by
//     transcriptSegmentsInWindow. No captions, no
//     transcript proposals — the sheet says so plainly
//     and routes to Auto Captions instead of guessing.
//
// The review only ever PROPOSES (models/perfect_cut.dart):
// the user unticks what they want to keep, and Apply
// removes exactly the ticked ranges, merged, through
// EditorState.applyPerfectCuts — one undo step.

import '../models/captions.dart';
import '../models/perfect_cut.dart';
import '../models/silence_range.dart';
import 'caption_recognizer.dart';

// The pause threshold the sheet starts on: a gap longer
// than this is proposed for trimming. The sheet offers
// the user other thresholds (pauseThresholdChoices); the
// scan underneath reports every gap of 0.5s or more, so
// re-reading the stored scan at a new threshold is pure.
const Duration perfectCutDefaultMinPause = Duration(milliseconds: 1200);

// The thresholds the sheet's chips offer, shortest first.
const List<Duration> pauseThresholdChoices = [
  Duration(milliseconds: 800),
  Duration(milliseconds: 1200),
  Duration(seconds: 2),
  Duration(seconds: 3),
];

// The breath a trimmed pause KEEPS: the gap is cut down
// to this much, not deleted whole, so the speech either
// side keeps a natural beat between the sentences.
const Duration perfectCutKeepBreath = Duration(milliseconds: 300);

// The smallest removal worth proposing: a pause whose
// trimmable middle is shorter than this would change
// nothing the ear can hear, so it is never listed.
const Duration _minRemovable = Duration(milliseconds: 300);

// REPETITIONS: the fewest words a line must hold before
// two of them can be called the same line (shorter
// matches — "thank you" after "thank you" — are just
// talk, not retakes).
const int _repetitionMinWords = 3;

// REPETITIONS: the share of the shorter line's words
// that must appear in the longer one (counting repeats)
// before the two count as the same line said again.
const double _repetitionOverlap = 0.75;

// REPETITIONS: how far apart the two tries may stand
// and still read as a retake — a line repeated half a
// minute later is a refrain, not a second try.
const Duration _repetitionMaxGap = Duration(seconds: 30);

// BAD TAKES: the fewest words an abandoned try must
// hold (a lone stumbled word is not a take).
const int _badTakeMinWords = 2;

// BAD TAKES: how soon the restart must follow the
// abandoned try — the speaker stops, breathes, and
// starts the same line again.
const Duration _badTakeMaxGap = Duration(seconds: 12);

// The words of [text] as the comparisons read them:
// lower-cased, punctuation stripped (letters, digits
// and apostrophes kept — "don't" stays one word), split
// on whitespace. The transcript's own cases and commas
// must never make the same line read as two lines.
List<String> normalizedWords(String text) {
  // Punctuation becomes a space (word boundaries), then
  // the split drops the empties the edges leave.
  final cleaned = text
      .toLowerCase()
      .replaceAll(RegExp(r"[^\p{L}\p{N}']+", unicode: true), ' ');
  return [
    for (final word in cleaned.split(RegExp(r'\s+')))
      if (word.isNotEmpty) word,
  ];
}

// The project's caption lines for one clip's window, as
// the timed segments the transcript checks read: each
// worded line standing inside the window becomes one
// segment, its times re-based from the project's
// timeline to the window's start and pinned inside the
// window. A line's own word timings (wave 68) ride
// along, re-based the same way; a line without timings
// becomes a segment without them, and the checks read
// its words through timedWordsForSegment's proportional
// split, like the cue grouping does.
//
// [windowStart] is where the clip's window stands on
// the project's timeline (clipTimelineStart) and
// [windowLength] the window's length — both in the
// plain-1x measure the sheet's gates guarantee, so a
// window second and a timeline second inside the clip
// are the same second.
List<RecognizedSegment> transcriptSegmentsInWindow({
  required List<CaptionLine> lines,
  required Duration windowStart,
  required Duration windowLength,
}) {
  // The window's end on the timeline.
  final windowEnd = windowStart + windowLength;
  // The segments, in the lines' stored (sorted) order.
  final segments = <RecognizedSegment>[];
  for (final line in lines) {
    // A blank line heard nothing: it is not evidence.
    if (!line.hasText) continue;
    // The line's window in timeline Durations.
    final lineStart =
        Duration(microseconds: (line.startSeconds * 1e6).round());
    final lineEnd =
        Duration(microseconds: (line.endSeconds * 1e6).round());
    // No overlap with the clip's window: not this clip's
    // speech.
    if (lineEnd <= windowStart || lineStart >= windowEnd) continue;
    // The segment's span: the overlap, re-based to the
    // window's start (so pinned inside the window by
    // construction).
    final start =
        (lineStart > windowStart ? lineStart : windowStart) - windowStart;
    final end =
        (lineEnd < windowEnd ? lineEnd : windowEnd) - windowStart;
    // The line's word timings, re-based and pinned the
    // same way; a word wholly outside the window drops.
    List<RecognizedWord>? words;
    final lineWords = line.words;
    if (lineWords != null) {
      // The surviving words, in order.
      final kept = <RecognizedWord>[];
      for (final word in lineWords) {
        // The word's window in timeline Durations.
        final wordStart =
            Duration(microseconds: (word.startSeconds * 1e6).round());
        final wordEnd =
            Duration(microseconds: (word.endSeconds * 1e6).round());
        // Wholly outside the clip's window: not evidence.
        if (wordEnd <= windowStart || wordStart >= windowEnd) continue;
        kept.add(
          RecognizedWord(
            word: word.text,
            start: (wordStart > windowStart ? wordStart : windowStart) -
                windowStart,
            end:
                (wordEnd < windowEnd ? wordEnd : windowEnd) - windowStart,
          ),
        );
      }
      // An emptied list reads as NO timings (the
      // recognizer's own convention — see
      // parseCaptionChunkResult), so the proportional
      // split applies to this segment instead.
      if (kept.isNotEmpty) words = kept;
    }
    segments.add(
      RecognizedSegment(
        text: line.text.trim(),
        start: start,
        end: end,
        words: words,
      ),
    );
  }
  return segments;
}

// PAUSES: one proposal per silence longer than
// [minPause], removing the gap's middle and keeping
// [keepBreath] of it — half at each end, so the speech
// before the gap ends into a short beat and the speech
// after it starts out of one. A gap whose trimmable
// middle is under _minRemovable is never listed: it
// would change nothing the ear can hear.
List<PerfectCutProposal> pauseProposals(
  List<SilenceRange> silences, {
  required Duration minPause,
  Duration keepBreath = perfectCutKeepBreath,
}) {
  // The proposals, in the scan's (positional) order.
  final proposals = <PerfectCutProposal>[];
  for (final silence in silences) {
    // Only gaps longer than the user's threshold count.
    if (silence.length <= minPause) continue;
    // What removing the middle would actually take out.
    if (silence.length - keepBreath < _minRemovable) continue;
    // The kept breath, split between the gap's two ends.
    final head = keepBreath ~/ 2;
    final tail = keepBreath - head;
    proposals.add(
      PerfectCutProposal(
        start: silence.start + head,
        end: silence.end - tail,
        kind: PerfectCutKind.pause,
        // The note the row prints: the breath that stays,
        // in tenths of a second ("0.3s").
        note: 'keeps a '
            '${(keepBreath.inMilliseconds / 1000).toStringAsFixed(1)}s '
            'breath',
      ),
    );
  }
  return proposals;
}

// How many of the shorter line's words appear in the
// longer one, counting repeats (a word said twice in
// the short line must be found twice in the long one
// to count twice): the repetition check's overlap.
int _sharedWordCount(List<String> shorter, List<String> longer) {
  // The longer line's words as a spendable count.
  final pool = <String, int>{};
  for (final word in longer) {
    pool[word] = (pool[word] ?? 0) + 1;
  }
  // The shorter line's words found in the pool.
  var shared = 0;
  for (final word in shorter) {
    // This word's remaining count in the longer line.
    final left = pool[word] ?? 0;
    if (left > 0) {
      shared++;
      pool[word] = left - 1;
    }
  }
  return shared;
}

// Whether [fragment] reads as the abandoned start of
// [restart]: its words match the restart's first words
// one for one — except, at most, its LAST word, which
// is the word the speaker stumbled on (misheard by the
// listener, or never finished). An EXACT match still
// needs the fragment to read unfinished: a fragment
// whose own text ends a sentence ('Thank you.') is a
// finished line, not a take given up on — its restart
// is a repetition's business, not a bad take's.
bool _isAbandonedStart(
  List<String> fragment,
  List<String> restart,
  String fragmentText,
) {
  // Every word but the last must match the restart's
  // opening words exactly.
  for (var i = 0; i < fragment.length - 1; i++) {
    if (fragment[i] != restart[i]) return false;
  }
  // The last word: the same word (an exact prefix), or
  // the stumbled word (the cut-off the check exists
  // for).
  final lastMatches = fragment.last == restart[fragment.length - 1];
  if (lastMatches) {
    // An exact prefix that ends a sentence is a
    // finished line (see above).
    final trimmed = fragmentText.trimRight();
    if (trimmed.endsWith('.') ||
        trimmed.endsWith('!') ||
        trimmed.endsWith('?') ||
        trimmed.endsWith('…')) {
      return false;
    }
  }
  return true;
}

// REPETITIONS and BAD TAKES: the transcript checks over
// one clip's segments (transcriptSegmentsInWindow's
// output, in window order).
//
// BAD TAKES are read first — the more specific story:
// a segment whose words are the abandoned start of the
// NEXT segment's (see _isAbandonedStart), with the
// restart following within _badTakeMaxGap. Its proposal
// removes the fragment and names the restart as the
// line that stays.
//
// REPETITIONS then read what is left: a segment whose
// line is spoken again within _repetitionMaxGap — the
// two lines sharing at least _repetitionOverlap of the
// shorter one's words, the shorter holding at least
// _repetitionMinWords. Its proposal removes the
// EARLIER try and names the later one as the keeper.
// A segment already proposed as a bad take is never
// proposed twice; a segment claimed as a keeper can
// still be an earlier try of a later line (three takes
// propose the first two and keep the third).
List<PerfectCutProposal> transcriptProposals(
  List<RecognizedSegment> segments,
) {
  // Each segment's words, normalized once.
  final words = [
    for (final segment in segments) normalizedWords(segment.text),
  ];
  // The proposals, and the segments already claimed as
  // removals (a segment is removed at most once).
  final proposals = <PerfectCutProposal>[];
  final claimed = <int>{};

  // BAD TAKES: each segment against the one after it.
  for (var i = 0; i + 1 < segments.length; i++) {
    // The pair: the possible fragment and its restart.
    final fragment = segments[i];
    final restart = segments[i + 1];
    // Too few words to be a take at all.
    if (words[i].length < _badTakeMinWords) continue;
    // The restart must hold MORE than the fragment (a
    // fuller try of the same line).
    if (words[i + 1].length <= words[i].length) continue;
    // The restart must follow soon (a line restarted
    // much later is a new attempt, not a rescue).
    if (restart.start - fragment.end > _badTakeMaxGap) continue;
    // The fragment must read as the restart's own start.
    if (!_isAbandonedStart(words[i], words[i + 1], fragment.text)) {
      continue;
    }
    proposals.add(
      PerfectCutProposal(
        start: fragment.start,
        end: fragment.end,
        kind: PerfectCutKind.badTake,
        text: fragment.text,
        keptText: restart.text,
      ),
    );
    claimed.add(i);
  }

  // REPETITIONS: each unclaimed segment against the
  // ones after it.
  for (var i = 0; i < segments.length; i++) {
    // Already going as a bad take: never twice.
    if (claimed.contains(i)) continue;
    // Too few words to call two lines the same line.
    if (words[i].length < _repetitionMinWords) continue;
    for (var j = i + 1; j < segments.length; j++) {
      // The later try must start soon after this one
      // ends (segments stand in order, so a later j
      // only stands further away — the first miss ends
      // the search for this i).
      if (segments[j].start - segments[i].end > _repetitionMaxGap) {
        break;
      }
      // The shorter line sets the bar: it must hold
      // enough words, and enough of them must be heard
      // again in the later line.
      final shorter =
          words[i].length <= words[j].length ? words[i] : words[j];
      final longer =
          words[i].length <= words[j].length ? words[j] : words[i];
      if (shorter.length < _repetitionMinWords) continue;
      // The overlap: the shorter line's words found in
      // the longer one, as a share of the shorter line.
      final shared = _sharedWordCount(shorter, longer);
      if (shared / shorter.length < _repetitionOverlap) continue;
      // The same line, said again: this earlier try is
      // proposed for removal, the later one named as
      // the keeper — and this segment is claimed.
      proposals.add(
        PerfectCutProposal(
          start: segments[i].start,
          end: segments[i].end,
          kind: PerfectCutKind.repetition,
          text: segments[i].text,
          keptText: segments[j].text,
        ),
      );
      claimed.add(i);
      break;
    }
  }

  // In window order, whatever kind each one is.
  proposals.sort((a, b) => a.start.compareTo(b.start));
  return proposals;
}

// THE REVIEW: every proposal for one clip — the pauses
// from its silence scan and, when a transcript exists
// ([segments] non-null), the repetitions and bad takes
// from its words — in window order. A null [segments]
// is the honest "no captions" case: pauses only, and
// the sheet says why.
List<PerfectCutProposal> perfectCutProposals({
  required List<SilenceRange> silences,
  required List<RecognizedSegment>? segments,
  required Duration minPause,
  Duration keepBreath = perfectCutKeepBreath,
}) {
  // The pauses (always checkable — they rest on sound,
  // not words).
  final proposals = pauseProposals(
    silences,
    minPause: minPause,
    keepBreath: keepBreath,
  );
  // The transcript kinds, when a transcript exists.
  if (segments != null) proposals.addAll(transcriptProposals(segments));
  // One list, in window order.
  proposals.sort((a, b) => a.start.compareTo(b.start));
  return proposals;
}

// The removals a set of TICKED proposals makes, merged:
// sorted by start, with overlapping or touching ranges
// joined into one — two proposals can claim the same
// stretch (a pause inside a retake's span, two readings
// of one gap), and the apply step must be handed each
// stretch once, in order.
List<SilenceRange> mergedRemovalRanges(
  List<PerfectCutProposal> proposals,
) {
  // The proposals' spans, in window order.
  final spans = [for (final proposal in proposals) proposal.removal]
    ..sort((a, b) => a.start.compareTo(b.start));
  // The merged ranges, built left to right.
  final merged = <SilenceRange>[];
  for (final span in spans) {
    // An empty span removes nothing (defensive — the
    // checks never build one).
    if (span.end <= span.start) continue;
    if (merged.isNotEmpty && span.start <= merged.last.end) {
      // Overlapping or touching the open range: stretch
      // it to the further end (a wholly-inside span
      // changes nothing).
      final last = merged.last;
      if (span.end > last.end) {
        merged[merged.length - 1] =
            SilenceRange(start: last.start, end: span.end);
      }
    } else {
      // A new range, apart from the last.
      merged.add(span);
    }
  }
  return merged;
}

// How much time a set of (merged) removal ranges takes
// out altogether — the sheet's "removes 1:35" number.
Duration removedDuration(List<SilenceRange> ranges) {
  // The ranges' lengths, summed.
  var total = Duration.zero;
  for (final range in ranges) {
    total += range.length;
  }
  return total;
}
