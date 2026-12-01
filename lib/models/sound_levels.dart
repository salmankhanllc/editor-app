// sound_levels.dart — the result of one sound check (the Export
// panel's Measure step): how loud the finished video's sound is,
// how hot its loudest peak runs, and how quiet its quietest moment
// gets — each with the plain-words verdict the panel prints beside
// it.
//
// The numbers come from the sound analyser (engine/sound_analyser
// .dart), which measures a render of the project's real export
// graph — music, ducking and the even-out choice included — so
// what is printed here describes the video the user is about to
// export, not some other mix. This file only HOLDS the numbers and
// words them; it measures nothing itself.
//
// The verdicts are the Audition teardown's discipline: every value
// stands beside its target with a pass/fail word, so the user
// never has to know what a LUFS is to know whether they are fine.

// One measured set of levels for a project's export sound.
class SoundLevels {
  // The integrated loudness of the whole soundtrack, in LUFS —
  // the number the platforms normalise by (-14 LUFS is their
  // shared target, the one the even-out switch aims at).
  final double integratedLufs;

  // The loudest true peak, in dB. It must stay under -1 dB: above
  // that, phones and platforms clip or turn the whole video down.
  final double truePeakDb;

  // The quietest short-window RMS level, in dB (astats' "RMS
  // trough"): a stand-in for the background hiss level — the lower
  // it sits, the cleaner the quiet parts are. Digital silence
  // measures as negative infinity.
  final double quietestDb;

  const SoundLevels({
    required this.integratedLufs,
    required this.truePeakDb,
    required this.quietestDb,
  });

  // The loudness the check judges against (the platforms' level —
  // the same -14 the even-out switch aims at).
  static const double loudnessTarget = -14;

  // The ceiling the peak must stay under.
  static const double peakCeiling = -1;

  // Formats a dB value for the panel's lines: one decimal, the
  // typographic minus the lines are written with, and "-inf"
  // spelled as words (a silent soundtrack has no number to print).
  static String _db(double value, {bool whole = false}) {
    // No finite number exists for digital silence.
    if (value == double.negativeInfinity) return 'silence';
    if (value == double.infinity) return 'over full scale';
    // One decimal (LUFS and peaks are read that way), or a whole
    // number for the quietest line (hiss is judged coarsely).
    final text = whole
        ? value.round().toString()
        : value.toStringAsFixed(1);
    // The lines use the proper minus sign, like the mock in the
    // wave brief ("−15.2"), not the hyphen on the keyboard.
    return text.replaceAll('-', '−');
  }

  // The loudness verdict: within a LU of the target either way is
  // "just right" (the platforms' own tolerance); beyond that the
  // word says which side and how plainly.
  String get loudnessVerdict {
    // A silent soundtrack has no loudness to judge.
    if (!integratedLufs.isFinite) return 'no sound in the video';
    // The distance from the target, in LU.
    final off = integratedLufs - loudnessTarget;
    if (off.abs() <= 1) return 'just right';
    return off < 0 ? 'a bit quiet' : 'a bit loud';
  }

  // The peak verdict: under the ceiling is safe, over it is too
  // hot — there is no third state worth printing.
  String get peakVerdict {
    // Silence has no peak; it cannot clip anything.
    if (!truePeakDb.isFinite) return 'safe';
    return truePeakDb <= peakCeiling ? 'safe' : 'too hot';
  }

  // The quietest verdict: how much background hiss the quiet parts
  // carry, in three honest bands. A quietest window down at -75 dB
  // or beyond is effectively silence between the sounds; around
  // -48 dB is ordinary room tone (a little hiss); anything louder
  // than -45 dB in the QUIETEST moment means the background is
  // never really quiet at all.
  String get quietestVerdict {
    // Digital silence in the quiet parts: no hiss at all.
    if (!quietestDb.isFinite || quietestDb <= -75) return 'clean and quiet';
    if (quietestDb <= -45) return 'a little background hiss';
    return 'quite hissy';
  }

  // The three lines the panel prints, in order. Each is value ·
  // target · verdict — the shape the wave brief fixed:
  //   "Loudness: −15.2 LUFS · aim −14 · a bit quiet"
  //   "Peak: −0.8 dB · must stay under −1 · too hot"
  //   "Quietest: −48 dB · a little background hiss"
  // (The quietest line's middle slot names what the number IS
  // rather than a target — there is no target hiss level, only
  // less is better — so its verdict carries the judgement alone.)
  String get loudnessLine => integratedLufs.isFinite
      ? 'Loudness: ${_db(integratedLufs)} LUFS · aim −14 · $loudnessVerdict'
      // A silent soundtrack: the word stands where the number
      // would (no LUFS value exists for silence).
      : 'Loudness: silence · aim −14 · $loudnessVerdict';
  String get peakLine => truePeakDb.isFinite
      ? 'Peak: ${_db(truePeakDb)} dB · must stay under −1 · $peakVerdict'
      : 'Peak: silence · must stay under −1 · $peakVerdict';
  String get quietestLine => quietestDb.isFinite
      ? 'Quietest: ${_db(quietestDb, whole: true)} dB · $quietestVerdict'
      // Digital silence has no dB number to print — the word alone
      // is the measurement.
      : 'Quietest: silence · $quietestVerdict';

  // The three lines as one list, in print order — the panel and
  // the tests read them from here so they can never drift apart.
  List<String> get lines => [loudnessLine, peakLine, quietestLine];

  // Two measurements are the same when all three numbers match —
  // keeps test comparisons honest.
  @override
  bool operator ==(Object other) =>
      other is SoundLevels &&
      other.integratedLufs == integratedLufs &&
      other.truePeakDb == truePeakDb &&
      other.quietestDb == quietestDb;

  @override
  int get hashCode => Object.hash(integratedLufs, truePeakDb, quietestDb);
}
