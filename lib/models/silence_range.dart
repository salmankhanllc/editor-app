// silence_range.dart — one stretch of silence inside a clip, as found
// by the silence scan (engine/silence_finder.dart) and consumed by the
// Cut Silences operation (state/editor_state.dart).
//
// A range is measured in SOURCE time from the start of the clip's
// USED (trim) window: start 0 is the trim start, whatever source
// position that is. The scan only ever runs on a clip at plain 1x
// speed with no speed curve (the Audio panel refuses otherwise), so
// source time and window time are the same scale and no speed
// mapping ever applies to these values.

// One silent stretch: from [start] to [end], window-relative.
class SilenceRange {
  // Where the silence begins, measured from the trim window's start.
  final Duration start;

  // Where the silence ends (sound resumes), same base as [start].
  final Duration end;

  const SilenceRange({required this.start, required this.end});

  // How long the silence lasts.
  Duration get length => end - start;

  // Two ranges are the same range when they cover the same stretch
  // (keeps test comparisons and list handling honest).
  @override
  bool operator ==(Object other) =>
      other is SilenceRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  // Debug form: the two ends in seconds (never shown to the user —
  // the Audio panel formats its own clock text).
  @override
  String toString() =>
      'SilenceRange(${start.inMilliseconds / 1000}s–'
      '${end.inMilliseconds / 1000}s)';
}
