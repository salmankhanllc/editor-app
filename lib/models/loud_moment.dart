// loud_moment.dart — one loud moment inside a clip, as found by
// the loudness scan (engine/moment_finder.dart) and consumed by
// the Audio panel's Loud moments section (wave 64).
//
// A moment is measured in SOURCE time from the start of the
// clip's USED (trim) window: start 0 is the trim start, whatever
// source position that is — the same base SilenceRange uses, and
// for the same reason: the scan only ever runs on a clip at
// plain 1x speed with no speed curve (the Audio panel refuses
// otherwise), so source time and window time are the same scale
// and no speed mapping ever applies to these values.

// One loud moment: the ~30 seconds around one loudness peak,
// from [start] to [end], window-relative.
class LoudMoment {
  // Where the moment begins, measured from the trim window's
  // start (the peak second minus 3 seconds, clamped to the
  // window — see findLoudMoments in engine/moment_finder.dart).
  final Duration start;

  // Where the moment ends (the peak second plus 27 seconds,
  // clamped the same way), same base as [start].
  final Duration end;

  // The peak second's own loudness, in dB (its RMS level).
  final double peakDb;

  // How far the peak stands above the clip's usual loudness —
  // its median per-second level — in dB. This is the number the
  // panel prints ("+9 dB louder than usual").
  final double louderDb;

  const LoudMoment({
    required this.start,
    required this.end,
    required this.peakDb,
    required this.louderDb,
  });

  // How long the moment lasts.
  Duration get length => end - start;

  // Two moments are the same moment when they cover the same
  // stretch with the same peak (keeps test comparisons and
  // list handling honest).
  @override
  bool operator ==(Object other) =>
      other is LoudMoment &&
      other.start == start &&
      other.end == end &&
      other.peakDb == peakDb &&
      other.louderDb == louderDb;

  @override
  int get hashCode => Object.hash(start, end, peakDb, louderDb);

  // Debug form: the span in seconds and the peak's height
  // (never shown to the user — the Audio panel formats its own
  // row text).
  @override
  String toString() =>
      'LoudMoment(${start.inMilliseconds / 1000}s–'
      '${end.inMilliseconds / 1000}s, +${louderDb.toStringAsFixed(1)} dB)';
}
