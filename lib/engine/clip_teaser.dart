// clip_teaser.dart — WAVE 89: the Hook Teaser, the
// honest on-device version of CreatorSuite's "hook
// first" edit. A clip made with the teaser OPENS with
// its moment's peak — the loudest couple of seconds,
// the part the moment was picked FOR — and then plays
// the whole moment from its start, peak included at
// its natural place. Nothing is invented and nothing
// is re-ordered beyond that one honest duplication:
// the teaser is the moment's own peak, shown twice,
// and the clip grows by exactly the teaser's length.
//
// This file is the teaser's pure heart, in the
// tightener's shape (engine/clip_tightener.dart):
//
//   * which span of the window the teaser is (the
//     peak's neighbourhood, pinned inside the window);
//   * the moment REMAPPED onto the teaser file (its
//     start at zero, its length grown by the teaser,
//     its peak and every heard word shifted by the
//     teaser length — so the caption strip the render
//     builds from these segments speaks TEASER time:
//     no caption stands over the teaser itself, and
//     every word lands on its own second of the
//     moment that follows);
//   * the ffmpeg arguments that build the teaser
//     file: the teaser span, then the whole window,
//     joined by one concat — a small, fixed graph
//     (the wave 83 memory discipline: two pieces,
//     never per word).
//
// Everything here works in WINDOW-LOCAL time: second
// zero is the moment's own start.

import '../models/direct_clip.dart';
import 'ffmpeg_command_builder.dart';
import 'silence_finder.dart';

/// How long the teaser stands: the peak's own two
/// seconds — long enough to land the hook, short
/// enough that the moment itself is not kept waiting.
/// The clip grows by exactly this much (less when the
/// peak stands at a window edge and its neighbourhood
/// is pinned shorter — see [teaserSpanFor]).
const Duration hookTeaserLength = Duration(seconds: 2);

/// The shortest teaser that may stand at all: a
/// pinned neighbourhood shorter than this is a flash,
/// not a hook, and the teaser honestly does not
/// stand (see [teaserSpanFor]).
const Duration hookTeaserMinLength = Duration(seconds: 1);

/// The span of the window the teaser shows: the
/// peak's neighbourhood — half the teaser length
/// either side of the peak — pinned inside the
/// window (a peak near an edge shows the window's
/// first or last stretch instead of running past
/// it). Null when no honest teaser stands: the
/// pinned span is shorter than [hookTeaserMinLength]
/// (a moment barely longer than the teaser itself
/// has nothing to tease WITH — the whole moment
/// would simply play twice).
SilenceSpan? teaserSpanFor({
  required Duration momentLength,
  required Duration peakLocal,
}) {
  // A window no longer than the teaser plus a breath
  // has no room for a teaser AND the moment: the
  // teaser does not stand.
  if (momentLength <= hookTeaserLength + hookTeaserMinLength) {
    return null;
  }
  // The neighbourhood: half the teaser either side
  // of the peak.
  final half = Duration(
    microseconds: hookTeaserLength.inMicroseconds ~/ 2,
  );
  var start = peakLocal - half;
  var end = peakLocal + half;
  // Pinned inside the window: an edge peak slides
  // the whole span in rather than shortening it, so
  // the teaser keeps its full length wherever the
  // window has room for it.
  if (start < Duration.zero) {
    end -= start;
    start = Duration.zero;
  }
  if (end > momentLength) {
    start -= end - momentLength;
    end = momentLength;
  }
  if (start < Duration.zero) start = Duration.zero;
  final span = SilenceSpan(start: start, end: end);
  // A span still shorter than the minimum (a window
  // only a breath longer than the teaser) is no
  // teaser at all.
  if (span.length < hookTeaserMinLength) return null;
  return span;
}

/// The moment remapped onto the teaser file: the
/// teaser file is the teaser span followed by the
/// WHOLE window, so in its timeline the moment
/// starts at [teaserLength] and every time the
/// moment carries — its peak, its heard words —
/// shifts later by exactly that much. The returned
/// moment starts at zero and ends at the moment's
/// length plus the teaser: the render that follows
/// treats the teaser file exactly the way it treats
/// any source (the tightener's remap contract,
/// restated for the prepend instead of the cut).
ClipMoment teaserRemapMoment(
  ClipMoment moment, {
  required Duration teaserLength,
}) {
  // How far every window-local time moves: the
  // teaser length, less the moment's own start (the
  // remap re-bases the moment onto its file first —
  // on the untightened path the moment still speaks
  // SOURCE time, and its file window starts at its
  // start; on the tightened path it already starts
  // at zero and the shift is the teaser length
  // alone).
  final shift = teaserLength - moment.start;
  return ClipMoment(
    start: Duration.zero,
    end: moment.length + teaserLength,
    peakAt: moment.peakAt + shift,
    peakDb: moment.peakDb,
    louderDb: moment.louderDb,
    score: moment.score,
    segments: [
      for (final segment in moment.segments) segment.shifted(shift),
    ],
    title: moment.title,
  );
}

/// The ffmpeg arguments that build the teaser file:
/// input-seek to the window, the teaser span cut out
/// and the whole window cut out (one trim pair each,
/// timestamps re-based), then a concat joining teaser
/// then window into one continuous file. The output
/// is a fresh encode at the app's standing
/// intermediate quality (the window cut's own recipe:
/// veryfast, crf 18, AAC when sound rides). [teaser]
/// speaks window-local time (see the header); the
/// trims are spelled in the same local seconds
/// because the input seek re-bases the file's clock.
List<String> teaserCutArgs({
  required String sourcePath,
  required Duration windowStart,
  required SilenceSpan teaser,
  required Duration windowLength,
  required bool hasAudio,
  required String outputPath,
}) {
  // One span's seconds, in the builder's own format
  // (so the numbers print the way every other
  // stage's do).
  String seconds(Duration d) => FfmpegCommandBuilder.seconds(d);
  // The graph: the teaser span's trim pair, the
  // whole window's trim pair, then the concat of
  // the two pieces in that order.
  final graph = StringBuffer();
  // Piece 0: the teaser span.
  graph.write(
    '[0:v]trim=start=${seconds(teaser.start)}:end=${seconds(teaser.end)}'
    ',setpts=PTS-STARTPTS[v0];',
  );
  if (hasAudio) {
    graph.write(
      '[0:a]atrim=start=${seconds(teaser.start)}:end=${seconds(teaser.end)}'
      ',asetpts=PTS-STARTPTS[a0];',
    );
  }
  // Piece 1: the whole window.
  graph.write(
    '[0:v]trim=start=0:end=${seconds(windowLength)}'
    ',setpts=PTS-STARTPTS[v1];',
  );
  if (hasAudio) {
    graph.write(
      '[0:a]atrim=start=0:end=${seconds(windowLength)}'
      ',asetpts=PTS-STARTPTS[a1];',
    );
  }
  // The join: teaser first, then the moment whole.
  graph.write('[v0]');
  if (hasAudio) graph.write('[a0]');
  graph.write('[v1]');
  if (hasAudio) graph.write('[a1]');
  graph.write('concat=n=2:v=1:a=${hasAudio ? 1 : 0}[outv]');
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
