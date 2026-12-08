// direct_clip_moments.dart — PlayCut Direct Clips' moment
// hunting (wave 80): the PURE half of the finder. From a
// video's per-second loudness series (measured by the
// Wave 76 route — engine/moment_finder.dart's measure)
// and its heard speech (the caption recogniser's timed
// segments) it shapes and scores the moments the Make
// Clips sheet proposes.
//
// The phone's own way, stated plainly (the limit sal
// agreed on 2026-12-01): NO AI picks these moments. The
// score is two honest signals and nothing else —
//   * LOUDNESS: how far the moment's peak stands above
//     the video's own usual loudness (its median), the
//     Loud Moments yardstick (findLoudMoments).
//   * SPEECH: how much talking the window holds. A loud
//     stretch with no words in it (a crash, a cheer over
//     music) scores low on purpose — it is capped well
//     under what the same loudness earns with speech.
// The window is shaped around the peak and SNAPPED to
// speech boundaries, so a clip never starts or ends in
// the middle of a sentence the recogniser heard, and its
// length is held to the 15–60 seconds a short clip wants.
//
// THE TWO TIERS (wave 81). The search (searchClipMoments)
// tries the standing loudness line first — TIER 1: the
// seconds standing at least 6 dB over the video's median,
// findLoudMoments' own rule. Wave 80's first real-phone
// run proved that line too proud for ordinary videos: a
// normal spoken video's peaks sit only ~2–4 dB over its
// median, so Tier 1 answered "no loud moments" for a
// video full of them. When Tier 1 finds nothing, TIER 2
// looks for the video's simply-loudest parts instead:
// local peaks standing at or over the series' 90th
// percentile AND at least 2 dB over the median, grouped
// and shaped by exactly Tier 1's machinery. The search
// reports which tier answered, and the sheet says so in
// the open ("This video is evenly loud, so these are
// simply its loudest parts."). A truly flat video — no
// local peak even 2 dB over its own middle — still
// answers empty from both tiers: that answer stays
// honest, and the sheet prints it as before.
//
// Everything here is pure Dart — no ffmpeg, no phone —
// so the whole rule is unit-tested exactly, and the
// service (engine/direct_clip_service.dart) only ever
// feeds it measurements and carries its answers.

import '../models/direct_clip.dart';
import 'caption_recognizer.dart';
import 'moment_finder.dart';

// The most moments one analysis proposes. The sheet's
// count choice picks from these (default 3, up to this
// cap), so a longer list would only bury the strong
// ones under the weak.
const int maxClipMoments = 10;

// The count the sheet starts on: the GTA6 Clipper's own
// default — three clips from one video.
const int defaultClipCount = 3;

// The shortest window a moment may take: under this a
// clip is a fragment, not a moment. (A video shorter
// than this is itself the only moment it can offer —
// the shaping below then takes the whole video.)
const Duration clipMomentMinLength = Duration(seconds: 15);

// The longest window a moment may take: a short clip's
// ceiling. A shaped window running past it is pulled
// back — to a sentence end when one stands inside the
// cap, so the cut still lands between sentences.
const Duration clipMomentMaxLength = Duration(seconds: 60);

// The room two PICKED moments must keep between them
// (see pickTopMoments): clips carved from neighbouring
// peaks would repeat each other's best seconds.
const Duration clipMomentMinGap = Duration(seconds: 5);

// The window's first shape around its peak: a run-up
// before it and the longer tail after it — thirty
// seconds in all, the Loud Moments shape widened a
// little at the front so the peak's own sentence
// usually starts inside the window.
const Duration _peakBefore = Duration(seconds: 10);
const Duration _peakAfter = Duration(seconds: 20);

// The loudness a peak must stand over the usual level
// to earn full loudness marks: 15 dB over the median is
// a shout over speech, well past the 6 dB candidacy
// line (MomentFinder.thresholdDb).
const double _fullLoudDb = 15;

// The speech rate that earns full speech marks, in
// words per second: 2.5 is fast, excited talking (150
// words a minute); ordinary speech earns its share.
const double _fullSpeechWps = 2.5;

// The score's two weights when speech stands in the
// window: loudness a little ahead of speech (a clip is
// first of all a MOMENT — the shout is the hook, the
// words are what make it more than a noise).
const double _loudWeight = 0.55;
const double _speechWeight = 0.45;

// The share of its loudness marks a wordless window
// keeps: a loud silent stretch is a real moment, but
// it must rank under speech — 40% of the loudness half
// alone can never beat a spoken peak's combined score.
const double _wordlessFactor = 0.4;

// How many words a proposed title takes at most: a
// hook is a glance (the GTA6 title's own measure).
const int _titleMaxWords = 6;

// A series' median: the video's usual loudness (for an
// even count, the average of the two middle values) —
// findLoudMoments' own yardstick, kept identical so the
// features never disagree about "usual".
double _medianOf(List<double> seriesDb) {
  final sorted = [...seriesDb]..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2;
}

// Groups candidate seconds (findLoudMoments' rule): a
// candidate joins the group before it when it follows
// that group's last candidate by less than the merge
// gap — one shouting spell is one moment. Both tiers
// group through here, so their moments are carved by
// one rule.
List<List<int>> _groupCandidates(List<int> candidates) {
  final groups = <List<int>>[];
  for (final index in candidates) {
    final last = groups.isEmpty ? null : groups.last;
    if (last != null && index - last.last < MomentFinder.mergeGap.inSeconds) {
      last.add(index);
    } else {
      groups.add([index]);
    }
  }
  return groups;
}

// Shapes one moment per group, ranks them strongest
// first (an earlier peak wins a tie) and caps the list
// — the shared tail of both tiers, so a Tier 2 moment
// is shaped, scored and ranked by exactly Tier 1's
// machinery.
List<ClipMoment> _shapeGroups({
  required List<double> seriesDb,
  required double median,
  required List<List<int>> groups,
  required List<RecognizedSegment> segments,
  required Duration duration,
  required int maxCount,
}) {
  // The video's length in seconds (the windows' clamp).
  final totalSeconds = duration.inMicroseconds / 1e6;
  // One shaped, scored moment per group.
  final moments = <ClipMoment>[
    for (final group in groups)
      _shapeMoment(
        seriesDb: seriesDb,
        median: median,
        group: group,
        segments: segments,
        totalSeconds: totalSeconds,
      ),
  ];
  moments.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    return a.peakAt.compareTo(b.peakAt);
  });
  return moments.length <= maxCount ? moments : moments.sublist(0, maxCount);
}

// TIER 1 — the standing finder, pure: from the loudness
// series (value i is second i of the video) and the
// heard segments to the ranked candidate moments,
// strongest first, capped at [maxClipMoments].
// [duration] is the video's own length (the windows'
// clamp). An empty series, or one where nothing clears
// the loudness line, gives the honest empty list — a
// quiet video has no loud moments, and the sheet says
// so.
List<ClipMoment> findClipMoments({
  required List<double> seriesDb,
  required List<RecognizedSegment> segments,
  required Duration duration,
  int maxCount = maxClipMoments,
}) {
  // No seconds measured, or no video to speak of: no
  // moments.
  if (seriesDb.isEmpty || duration <= Duration.zero) return const [];
  // The video's usual loudness.
  final median = _medianOf(seriesDb);
  // The candidate seconds: at or over the threshold
  // line above the median, in time order.
  final candidates = <int>[
    for (var i = 0; i < seriesDb.length; i++)
      if (seriesDb[i] - median >= MomentFinder.thresholdDb) i,
  ];
  // Nothing clears the line: the honest empty answer.
  if (candidates.isEmpty) return const [];
  // Group, shape, rank, cap.
  return _shapeGroups(
    seriesDb: seriesDb,
    median: median,
    groups: _groupCandidates(candidates),
    segments: segments,
    duration: duration,
    maxCount: maxCount,
  );
}

// What the tiered search answers: the moments, and
// whether the SECOND tier produced them (see
// searchClipMoments) — the fact the sheet's evenly-loud
// line stands on.
class ClipMomentSearch {
  // The proposed moments, strongest first (empty when
  // neither tier found anything).
  final List<ClipMoment> moments;

  // True when Tier 2 (the loudest-parts fallback)
  // produced [moments]; false for a Tier 1 list and for
  // the honest empty answer.
  final bool usedTier2;

  const ClipMomentSearch(this.moments, this.usedTier2);
}

// Tier 2's percentile line: a candidate peak must stand
// at or over the series' 90th percentile — the video's
// own top tenth. (At-or-over, not strictly over: when
// the loudest parts fill more than a tenth of the video
// the percentile lands ON their level, and they are
// still the loudest parts there are.)
const double _tier2Percentile = 0.90;

// Tier 2's floor over the median, in dB: the gentlest
// height that still means "louder than usual" — half
// the GTA6 loudness mark's own step, and the line that
// keeps a truly flat video's answer empty (no peak of a
// flat series stands even this far over its middle).
const double _tier2FloorDb = 2;

// Tier 2's candidate seconds: the series' LOCAL PEAKS
// (a second at least as loud as each neighbour it has —
// a plateau's seconds all qualify, and the grouping
// then treats the plateau as one spell, exactly as
// Tier 1 treats a loud run) standing at or over the
// 90th percentile AND at least [_tier2FloorDb] over the
// median. In time order.
List<int> _tier2Candidates(List<double> seriesDb, double median) {
  // The percentile line: the nearest-rank 90th
  // percentile — the value at rank ceil(0.9 × n) of the
  // sorted series.
  final sorted = [...seriesDb]..sort();
  final rank = (_tier2Percentile * sorted.length).ceil();
  final line = sorted[(rank - 1).clamp(0, sorted.length - 1)];
  // The peaks clearing both lines.
  return <int>[
    for (var i = 0; i < seriesDb.length; i++)
      if (seriesDb[i] >= line &&
          seriesDb[i] - median >= _tier2FloorDb &&
          (i == 0 || seriesDb[i] >= seriesDb[i - 1]) &&
          (i == seriesDb.length - 1 || seriesDb[i] >= seriesDb[i + 1]))
        i,
  ];
}

// THE SEARCH — what the service runs: Tier 1 first (the
// standing 6 dB line); when it answers empty, Tier 2
// (the loudest parts, see the file header); when Tier 2
// also answers empty, the honest empty list. Speech
// density, the wordless cap, the window shaping and
// the ranking are shared — Tier 2 changes only WHICH
// seconds become candidates, never how a moment is
// made from them.
ClipMomentSearch searchClipMoments({
  required List<double> seriesDb,
  required List<RecognizedSegment> segments,
  required Duration duration,
  int maxCount = maxClipMoments,
}) {
  // Tier 1: the standing line. Its answer, when it has
  // one, is the answer.
  final tier1 = findClipMoments(
    seriesDb: seriesDb,
    segments: segments,
    duration: duration,
    maxCount: maxCount,
  );
  if (tier1.isNotEmpty) return ClipMomentSearch(tier1, false);
  // Nothing measured, or no video: no second tier to
  // try (Tier 1's empty stands).
  if (seriesDb.isEmpty || duration <= Duration.zero) {
    return const ClipMomentSearch([], false);
  }
  // Tier 2: the loudest parts. No peak clears even its
  // gentle lines: the honest empty answer, from neither
  // tier.
  final median = _medianOf(seriesDb);
  final candidates = _tier2Candidates(seriesDb, median);
  if (candidates.isEmpty) return const ClipMomentSearch([], false);
  // Group, shape, rank, cap — Tier 1's machinery,
  // unchanged.
  final moments = _shapeGroups(
    seriesDb: seriesDb,
    median: median,
    groups: _groupCandidates(candidates),
    segments: segments,
    duration: duration,
    maxCount: maxCount,
  );
  return ClipMomentSearch(moments, true);
}

// Shapes ONE group's moment: its peak, its window
// (snapped to speech, held to the length band), its
// window's own segments, its score and its title.
ClipMoment _shapeMoment({
  required List<double> seriesDb,
  required double median,
  required List<int> group,
  required List<RecognizedSegment> segments,
  required double totalSeconds,
}) {
  // The group's peak: its loudest second (the FIRST
  // one, on a tie — findLoudMoments' rule).
  var peak = group.first;
  for (final index in group) {
    if (seriesDb[index] > seriesDb[peak]) peak = index;
  }
  // The peak's height over the usual loudness.
  final louderDb = seriesDb[peak] - median;
  // The peak's own moment: the middle of its second.
  final peakAt = Duration(milliseconds: peak * 1000 + 500);

  // The window around the peak: the standing shape
  // (the run-up before the peak and the tail after
  // it), snapped to speech and held to the length
  // band — the one shaping every moment in this app
  // wears, a topic match's included (see
  // _shapeWindow).
  final shaped = _shapeWindow(
    start: (peak - _peakBefore.inSeconds).toDouble(),
    end: (peak + _peakAfter.inSeconds).toDouble(),
    segments: segments,
    totalSeconds: totalSeconds,
  );
  final start = shaped.start;
  final end = shaped.end;

  // The window as Durations (whole milliseconds — the
  // series and the recogniser both speak no finer).
  final startDuration =
      Duration(milliseconds: (start * 1000).round());
  final endDuration = Duration(milliseconds: (end * 1000).round());

  // The window's own speech: the heard words inside it,
  // regrouped by their own segments (see
  // segmentsInWindow) — the score's speech half, the
  // title and the render's captions all read these.
  final windowSegments = segmentsInWindow(segments, startDuration, endDuration);
  // The window's words, in order.
  final words = [
    for (final segment in windowSegments) ...timedWordsForSegment(segment),
  ];

  // THE SCORE (see the file header): loudness and
  // speech combined when words stand in the window;
  // loudness alone, cut down, when they do not.
  final loudScore = (louderDb / _fullLoudDb).clamp(0.0, 1.0).toDouble();
  final int score;
  if (words.isNotEmpty) {
    // Speech density: words per second of window.
    final wps = words.length / (end - start);
    final speechScore = (wps / _fullSpeechWps).clamp(0.0, 1.0).toDouble();
    score = (100 * (_loudWeight * loudScore + _speechWeight * speechScore))
        .round();
  } else {
    score = (100 * _wordlessFactor * loudScore).round();
  }

  return ClipMoment(
    start: startDuration,
    end: endDuration,
    peakAt: peakAt,
    peakDb: seriesDb[peak],
    louderDb: louderDb,
    score: score,
    segments: windowSegments,
    title: titleForMoment(windowSegments, peakAt),
  );
}

// Shapes one window around a peak: the seed
// [start]/[end] (seconds) clamped into the video,
// SPEECH SNAPPING (a boundary standing inside a
// heard sentence moves to that sentence's own edge,
// so a clip neither starts nor ends mid-sentence —
// only when speech exists at all), and THE LENGTH
// BAND (over the cap, the end pulls back to the
// last sentence end inside the cap when one stands
// there, else the plain cap; under the floor, the
// end grows first, then the start). The one
// shaping every moment wears — the loudness
// finder's groups and Find a Topic's matches alike
// — so a clip made either way obeys the same rules.
({double start, double end}) _shapeWindow({
  required double start,
  required double end,
  required List<RecognizedSegment> segments,
  required double totalSeconds,
}) {
  // Clamped into the video.
  if (start < 0) start = 0;
  if (end > totalSeconds) end = totalSeconds;

  // SPEECH SNAPPING (see the header).
  if (segments.isNotEmpty) {
    // The sentence covering the start, if one does.
    for (final segment in segments) {
      final segStart = segment.start.inMicroseconds / 1e6;
      final segEnd = segment.end.inMicroseconds / 1e6;
      if (segStart < start && start < segEnd) {
        start = segStart;
        break;
      }
    }
    // The sentence covering the end, if one does.
    for (final segment in segments) {
      final segStart = segment.start.inMicroseconds / 1e6;
      final segEnd = segment.end.inMicroseconds / 1e6;
      if (segStart < end && end < segEnd) {
        end = segEnd;
        break;
      }
    }
  }

  // THE LENGTH BAND (see the header).
  final maxLen = clipMomentMaxLength.inMicroseconds / 1e6;
  final minLen = clipMomentMinLength.inMicroseconds / 1e6;
  if (end - start > maxLen) {
    // The friendliest sentence end inside the cap: the
    // LARGEST sentence end that keeps the length legal
    // (walked for the max explicitly, so unordered
    // segments cannot pick a worse one). None standing:
    // the plain cap.
    var best = 0.0;
    for (final segment in segments) {
      final segEnd = segment.end.inMicroseconds / 1e6;
      if (segEnd >= start + minLen && segEnd <= start + maxLen) {
        if (segEnd > best) best = segEnd;
      }
    }
    end = best > 0 ? best : start + maxLen;
  }
  if (end - start < minLen) {
    // Grow the end as far as the video allows…
    end = start + minLen;
    if (end > totalSeconds) end = totalSeconds;
    // …then the start, for a moment at the video's end.
    if (end - start < minLen) {
      start = end - minLen;
      if (start < 0) start = 0;
    }
  }
  return (start: start, end: end);
}

// A moment shaped around a TOPIC MATCH (wave 91):
// the words a Find a Topic search found, made into
// a clip through the SAME window rules the
// loudness finder's moments wear — the standing
// run-up before and tail after the match's middle,
// speech snapping, the 15–60 s length band (all in
// _shapeWindow) — with the match's own sentence
// words as its title. Its loudness fields stand at
// zero and its score at zero, honestly: the
// analysis keeps no loudness series to measure
// them from, the moment was picked by its WORDS,
// and the sheet never lists it among the ranked
// moments — it goes straight to the render like a
// ticked moment does, and lands in the results as
// a normal clip.
ClipMoment momentAroundMatch({
  required Duration matchStart,
  required Duration matchEnd,
  required Duration sourceDuration,
  required List<RecognizedSegment> segments,
}) {
  // The match's middle: the point the window
  // centres on.
  final peakAt = matchStart + (matchEnd - matchStart) ~/ 2;
  final peakSeconds = peakAt.inMicroseconds / 1e6;
  // The standing shape around it.
  final shaped = _shapeWindow(
    start: peakSeconds - _peakBefore.inSeconds,
    end: peakSeconds + _peakAfter.inSeconds,
    segments: segments,
    totalSeconds: sourceDuration.inMicroseconds / 1e6,
  );
  // The window as Durations (whole milliseconds —
  // the recogniser speaks no finer).
  final startDuration =
      Duration(milliseconds: (shaped.start * 1000).round());
  final endDuration = Duration(milliseconds: (shaped.end * 1000).round());
  // The window's own speech, for the title and the
  // render's captions.
  final windowSegments = segmentsInWindow(segments, startDuration, endDuration);
  return ClipMoment(
    start: startDuration,
    end: endDuration,
    peakAt: peakAt,
    peakDb: 0,
    louderDb: 0,
    score: 0,
    segments: windowSegments,
    title: titleForMoment(windowSegments, peakAt),
  );
}

// The heard segments clipped to one window: for each
// segment, the words standing inside [start, end] —
// kept whole (a word is never cut in half; one
// straddling an edge belongs to the side its START
// stands on) — regrouped as a segment spanning its
// kept words, with the words as its timings. A segment
// with no word inside contributes nothing. The result
// speaks SOURCE time, like its input.
List<RecognizedSegment> segmentsInWindow(
  List<RecognizedSegment> segments,
  Duration start,
  Duration end,
) {
  // The window's segments, in the input's order.
  final kept = <RecognizedSegment>[];
  for (final segment in segments) {
    // This segment's words with their timings.
    final words = [
      for (final word in timedWordsForSegment(segment))
        if (word.start >= start && word.start < end) word,
    ];
    // No word inside: not this window's speech.
    if (words.isEmpty) continue;
    kept.add(
      RecognizedSegment(
        text: [for (final word in words) word.word].join(' '),
        start: words.first.start,
        end: words.last.end,
        words: words,
      ),
    );
  }
  return kept;
}

// A moment's proposed title: a short hook phrase from
// its OWN spoken words — the words of the sentence
// covering the peak (or the first sentence starting
// after it, when the peak stands in a pause), from
// that sentence's first word, up to [_titleMaxWords]
// words, running into the following sentences when the
// first runs out. No words: no title ('' — the sheet
// leaves the field for the user; the app never invents
// words the video does not say).
String titleForMoment(List<RecognizedSegment> windowSegments, Duration peakAt) {
  // No speech: no title.
  if (windowSegments.isEmpty) return '';
  // The sentence the hook starts in: the one covering
  // the peak; failing that, the first starting after
  // it; failing that, the last one in the window.
  var startIndex = windowSegments.length - 1;
  for (var i = 0; i < windowSegments.length; i++) {
    final segment = windowSegments[i];
    if (segment.start <= peakAt && peakAt < segment.end) {
      startIndex = i;
      break;
    }
    if (segment.start > peakAt) {
      startIndex = i;
      break;
    }
  }
  // The hook's words: from that sentence's first word,
  // up to the cap, running on into later sentences.
  final hook = <String>[];
  for (var i = startIndex; i < windowSegments.length; i++) {
    for (final word in timedWordsForSegment(windowSegments[i])) {
      if (hook.length >= _titleMaxWords) break;
      hook.add(word.word);
    }
    if (hook.length >= _titleMaxWords) break;
  }
  return hook.join(' ');
}

// THE PICK — from the ranked candidates to the [count]
// the sheet will list: greedy in ranked order, skipping
// any candidate that would stand within
// [clipMomentMinGap] of an already-picked moment (their
// windows, each widened by the gap, must not touch), so
// the picked clips never repeat each other's seconds.
// The answer keeps the ranked order — strongest first,
// the way the sheet lists them.
List<ClipMoment> pickTopMoments(List<ClipMoment> ranked, int count) {
  // Nothing asked, nothing picked.
  if (count <= 0) return const [];
  // The picked, in ranked order.
  final picked = <ClipMoment>[];
  for (final candidate in ranked) {
    if (picked.length >= count) break;
    // Too close to a picked moment: its best seconds
    // are already spoken for.
    var tooClose = false;
    for (final kept in picked) {
      // The candidate's widened window against the
      // kept one's: any overlap is too close.
      final candidateStart = candidate.start - clipMomentMinGap;
      final candidateEnd = candidate.end + clipMomentMinGap;
      if (candidateStart < kept.end && kept.start < candidateEnd) {
        tooClose = true;
        break;
      }
    }
    if (!tooClose) picked.add(candidate);
  }
  return picked;
}
