// perfect_cut.dart — one SUGGESTED cut from the Perfect
// Cuts review (wave 75): a stretch of the selected clip's
// used window the review proposes removing, the kind of
// problem it is, and the words it rests on.
//
// Perfect Cuts follows the app's standing law for every
// auto feature (the Cut Silences design): the review only
// PROPOSES — nothing is removed until the user has seen
// the list, unticked what they want to keep, and tapped
// Apply. A proposal is therefore a plain value: the range
// it would remove (measured from the start of the clip's
// used window, in source time — the SilenceRange measure,
// which the review's gates keep honest by running only at
// plain 1x speed with no speed curve), its kind, and the
// transcript evidence printed on its row.
//
// The three kinds, and what each one rests on:
//   * pause — a silent gap found by the silence scan
//     (engine/silence_finder.dart), longer than the user's
//     chosen threshold. The proposal removes the gap's
//     middle and KEEPS a short breath of it, so the speech
//     either side does not slam together.
//   * repetition — a line the transcript shows spoken
//     again shortly after (a retake). The proposal removes
//     the EARLIER try and keeps the later one, the way a
//     speaker re-records a fluffed line.
//   * badTake — a try the speaker gave up on mid-sentence,
//     followed by a restart of the same line. The proposal
//     removes the abandoned fragment.

import 'silence_range.dart';

// The kind of problem one proposal answers (see the file
// header for what each kind rests on).
enum PerfectCutKind {
  // A long silent gap, trimmed down to a short breath.
  pause('Pause'),

  // A line spoken again shortly after: the earlier try goes.
  repetition('Repeated line'),

  // A try abandoned mid-sentence: the fragment goes.
  badTake('Unfinished try');

  // Enums with fields need a const constructor.
  const PerfectCutKind(this.label);

  // The name shown on the proposal's row in the sheet.
  final String label;
}

// One suggested cut: the window-relative range it would
// remove, its kind, and the words it rests on. Immutable,
// like every other model value.
class PerfectCutProposal {
  // Where the removal starts, from the used window's start.
  final Duration start;

  // Where the removal ends, same base as [start].
  final Duration end;

  // The kind of problem this proposal answers.
  final PerfectCutKind kind;

  // The words this proposal removes, as the transcript
  // heard them — printed on the row so the user can see
  // exactly what would go. For a pause this is empty (a
  // pause has no words; the row says what it keeps
  // instead — see [note]).
  final String text;

  // The line that STAYS, for a repetition or a bad take:
  // the later, kept try the removed words were compared
  // against. Printed on the row under the removed words,
  // so the user can judge the match before ticking
  // anything. Empty for a pause.
  final String keptText;

  // A short plain-words note about the cut itself — for a
  // pause, the breath it keeps ("keeps a 0.3s breath");
  // empty when the kind and the words say it all.
  final String note;

  const PerfectCutProposal({
    required this.start,
    required this.end,
    required this.kind,
    this.text = '',
    this.keptText = '',
    this.note = '',
  });

  // How much time this proposal removes.
  Duration get length => end - start;

  // The removal as the plain range the apply step consumes
  // (EditorState.applyPerfectCuts takes SilenceRanges —
  // the same window-relative measure).
  SilenceRange get removal => SilenceRange(start: start, end: end);

  // Two proposals are the same when every field matches
  // (keeps test comparisons and list handling honest).
  @override
  bool operator ==(Object other) =>
      other is PerfectCutProposal &&
      other.start == start &&
      other.end == end &&
      other.kind == kind &&
      other.text == text &&
      other.keptText == keptText &&
      other.note == note;

  @override
  int get hashCode => Object.hash(start, end, kind, text, keptText, note);

  // Debug form: kind, span in seconds, and the removed
  // words (never shown to the user — the sheet formats its
  // own rows).
  @override
  String toString() =>
      'PerfectCutProposal(${kind.name} '
      '${start.inMilliseconds / 1000}s–${end.inMilliseconds / 1000}s '
      '"$text")';
}
