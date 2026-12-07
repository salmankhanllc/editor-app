// clip_tightener.dart — WAVE 87: the cut map behind
// Make Clips' "Cut the pauses". Pure Dart (plus one
// argument builder): given the silent spans a
// SilenceFinder heard inside a moment's window
// (engine/silence_finder.dart), this file answers
// everything the tightened render needs —
//
//   * which spans are REMOVED (the pauses, normalised:
//     sorted, clipped to the window, overlaps merged);
//   * which spans are KEPT (the speech between them);
//   * the tightened length (the kept spans' total);
//   * where any window-local time LANDS after the cut
//     (remapTime) — a time inside a removed span lands
//     on the cut point itself, a time after it shifts
//     earlier by everything removed before it;
//   * the moment's heard segments REMAPPED through
//     that same map (remapSegments): a word inside a
//     removed span drops, a word straddling a cut
//     keeps only its surviving part, later words shift
//     — so the caption strip the render builds from
//     these segments speaks TIGHTENED time and stays
//     in sync with the tightened picture, word for
//     word;
//   * the ffmpeg arguments that cut the window down
//     to its kept spans (tightenCutArgs): one trim per
//     kept span, joined by concat — a small, fixed
//     graph however many pauses the moment holds (the
//     wave 83 memory discipline: spans are counted in
//     single digits, never per word).
//
// Everything here works in WINDOW-LOCAL time: second
// zero is the moment's own start.

import 'caption_recognizer.dart';
import 'ffmpeg_command_builder.dart';
import 'silence_finder.dart';

/// The removed spans, made safe to cut by: sorted by
/// start, clipped into the window, overlapping or
/// touching spans merged into one, empty spans gone.
/// A finder's raw answer passes through here before
/// anything trusts it (a hand-fed or overlapping
/// answer must not corrupt the map).
List<SilenceSpan> normaliseRemovedSpans(
  List<SilenceSpan> spans, {
  required Duration windowLength,
}) {
  // The candidates: clipped into the window, empties
  // dropped, in time order.
  final clipped = <SilenceSpan>[
    for (final span in spans)
      if (span.end > Duration.zero && span.start < windowLength)
        SilenceSpan(
          start: span.start < Duration.zero ? Duration.zero : span.start,
          end: span.end > windowLength ? windowLength : span.end,
        ),
  ]..sort((a, b) => a.start.compareTo(b.start));
  // The merge: a span that starts before the standing
  // span ends (or exactly at its end — two pauses with
  // no speech between them are one pause) extends it;
  // otherwise it opens a new standing span.
  final merged = <SilenceSpan>[];
  for (final span in clipped) {
    if (span.end <= span.start) continue;
    final last = merged.isEmpty ? null : merged.last;
    if (last != null && span.start <= last.end) {
      if (span.end > last.end) {
        merged[merged.length - 1] =
            SilenceSpan(start: last.start, end: span.end);
      }
    } else {
      merged.add(span);
    }
  }
  return merged;
}

/// The spans that SURVIVE the cut: the window minus
/// the (normalised) removed spans, in time order.
/// Slivers under [minKept] are dropped — a frame or
/// two of speech stranded between two pauses cannot
/// be cut cleanly (the concat would stutter on it),
/// and folding it into the cut changes nothing the
/// ear could catch. When the whole window is pause,
/// the answer is empty — the caller names that case
/// rather than rendering nothing.
List<SilenceSpan> keptSpans({
  required Duration windowLength,
  required List<SilenceSpan> removed,
  Duration minKept = const Duration(milliseconds: 120),
}) {
  // The kept spans, walked between the removed ones.
  final kept = <SilenceSpan>[];
  // Where the standing kept span opens.
  var cursor = Duration.zero;
  for (final span in removed) {
    // The speech before this pause, when it is long
    // enough to stand as a cut piece.
    if (span.start - cursor >= minKept) {
      kept.add(SilenceSpan(start: cursor, end: span.start));
    }
    // The next kept span opens where this pause ends.
    if (span.end > cursor) cursor = span.end;
  }
  // The speech after the last pause.
  if (windowLength - cursor >= minKept) {
    kept.add(SilenceSpan(start: cursor, end: windowLength));
  }
  return kept;
}

/// The removed spans the REMAP must use: the window
/// minus the KEPT spans — the heard pauses PLUS any
/// speech slivers [keptSpans] folded into the cut.
/// The cut file is exactly the kept spans joined, so
/// the map and the file agree only when the remap
/// removes everything the file leaves out; feeding
/// remapTime the merely-heard pauses would leave
/// later captions late by every dropped sliver.
List<SilenceSpan> effectiveRemovedSpans({
  required Duration windowLength,
  required List<SilenceSpan> removed,
}) {
  // The kept spans (slivers already folded away).
  final kept = keptSpans(windowLength: windowLength, removed: removed);
  // The complement: every stretch of the window no
  // kept span covers, in time order.
  final out = <SilenceSpan>[];
  var cursor = Duration.zero;
  for (final span in kept) {
    if (span.start > cursor) {
      out.add(SilenceSpan(start: cursor, end: span.start));
    }
    if (span.end > cursor) cursor = span.end;
  }
  if (windowLength > cursor) {
    out.add(SilenceSpan(start: cursor, end: windowLength));
  }
  return out;
}

/// The tightened window's length: the kept spans'
/// total — the duration the tightened file, the
/// remapped captions and the finished clip all agree
/// on.
Duration tightenedLength({
  required Duration windowLength,
  required List<SilenceSpan> removed,
}) {
  // Sum the kept spans (the single source of the
  // number, so the file and the map cannot disagree).
  var total = Duration.zero;
  for (final span in keptSpans(windowLength: windowLength, removed: removed)) {
    total += span.length;
  }
  return total;
}

/// Where a window-local time [t] lands in tightened
/// time: [t] minus everything removed BEFORE it. A
/// time inside a removed span lands exactly on the
/// cut point (the span's start, remapped) — the first
/// tightened instant after the pause began. [removed]
/// must be the EFFECTIVE removed spans (see
/// effectiveRemovedSpans).
Duration remapTime(Duration t, List<SilenceSpan> removed) {
  // The total removed before [t]: each span gives its
  // whole length when it ends at or before [t], its
  // part up to [t] when [t] falls inside it, and
  // nothing when it starts after [t].
  var removedBefore = Duration.zero;
  for (final span in removed) {
    if (span.end <= t) {
      removedBefore += span.length;
    } else if (span.start < t) {
      removedBefore += t - span.start;
    }
  }
  return t - removedBefore;
}

/// The heard segments, remapped through the cut map:
/// the input speaks WINDOW-LOCAL time, the output
/// speaks TIGHTENED time. A word inside a removed span
/// drops; a word straddling a cut keeps its surviving
/// part (its remapped start to its remapped end); a
/// segment left with no words drops — unless it never
/// carried word timings, when its own window is
/// remapped and its text kept whole (the caption
/// grouping splits such a segment across its words in
/// the NEW window, the standing fallback). A surviving
/// segment's text is rebuilt from its surviving words,
/// so a caption can never show a word the cut removed.
/// [removed] must be the EFFECTIVE removed spans (see effectiveRemovedSpans).
List<RecognizedSegment> remapSegments(
  List<RecognizedSegment> segments, {
  required List<SilenceSpan> removed,
}) {
  // The surviving segments, in order.
  final out = <RecognizedSegment>[];
  for (final segment in segments) {
    // The segment's own words with timings (the
    // standing split — the same words the captions
    // would have been grouped from un-tightened).
    final words = timedWordsForSegment(segment);
    if (words.isEmpty) {
      // No words at all: the segment's window remaps,
      // and a window that collapses to nothing drops.
      final start = remapTime(segment.start, removed);
      final end = remapTime(segment.end, removed);
      if (end > start) {
        out.add(RecognizedSegment(
          text: segment.text,
          start: start,
          end: end,
        ));
      }
      continue;
    }
    // The words that survive, each remapped: a word
    // whose remapped window is empty (it stood wholly
    // inside a removed span, or on a cut point) drops.
    final keptWords = <RecognizedWord>[
      for (final word in words)
        if (remapTime(word.end, removed) > remapTime(word.start, removed))
          RecognizedWord(
            word: word.word,
            start: remapTime(word.start, removed),
            end: remapTime(word.end, removed),
          ),
    ];
    // A segment whose every word was cut is gone.
    if (keptWords.isEmpty) continue;
    out.add(
      RecognizedSegment(
        // The surviving words ARE the segment now (see
        // the header): its text is their join, its
        // window their span.
        text: [for (final word in keptWords) word.word].join(' '),
        start: keptWords.first.start,
        end: keptWords.last.end,
        words: keptWords,
      ),
    );
  }
  return out;
}

/// The ffmpeg arguments that cut [sourcePath]'s window
/// down to its kept spans: input-seek to the window,
/// one trim (and atrim, when the source carries sound)
/// per kept span with its timestamps re-based, then a
/// concat joining the pieces into one continuous file.
/// The output is a fresh encode at the app's standing
/// intermediate quality (the window cut's own recipe:
/// veryfast, crf 18, AAC at 44.1 kHz when sound rides).
/// [kept] speaks window-local time (see the header);
/// the trims are spelled in the same local seconds
/// because the input seek re-bases the file's clock.
List<String> tightenCutArgs({
  required String sourcePath,
  required Duration windowStart,
  required List<SilenceSpan> kept,
  required bool hasAudio,
  required String outputPath,
}) {
  // One kept span's trim spelling, in local seconds
  // (the builder's own seconds format, so the numbers
  // print the way every other stage's do).
  String seconds(Duration d) => FfmpegCommandBuilder.seconds(d);
  // The graph: one trim pair per kept span, then the
  // concat of all the pieces in order.
  final graph = StringBuffer();
  for (var i = 0; i < kept.length; i++) {
    final span = kept[i];
    graph.write(
      '[0:v]trim=start=${seconds(span.start)}:end=${seconds(span.end)}'
      ',setpts=PTS-STARTPTS[v$i];',
    );
    if (hasAudio) {
      graph.write(
        '[0:a]atrim=start=${seconds(span.start)}:end=${seconds(span.end)}'
        ',asetpts=PTS-STARTPTS[a$i];',
      );
    }
  }
  // The concat's inputs, in kept order.
  for (var i = 0; i < kept.length; i++) {
    graph.write('[v$i]');
    if (hasAudio) graph.write('[a$i]');
  }
  graph.write('concat=n=${kept.length}:v=1:a=${hasAudio ? 1 : 0}[outv]');
  if (hasAudio) graph.write('[outa]');
  return [
    // Read from the window's start: the trims' local
    // seconds count from here.
    '-ss', seconds(windowStart),
    '-i', sourcePath,
    // The cut graph (see above).
    '-filter_complex', graph.toString(),
    '-map', '[outv]',
    if (hasAudio) ...['-map', '[outa]'],
    // The intermediate encode, the window cut's recipe.
    '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18',
    if (hasAudio) ...['-c:a', 'aac', '-ar', '44100'],
    outputPath,
  ];
}
