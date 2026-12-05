// auto_sfx.dart — one SUGGESTED sound placement from
// the Auto SFX review (wave 76): a library sound the
// review wants to drop on the project's timeline, the
// kind of moment it answers, and the evidence it rests
// on.
//
// Auto SFX follows the app's standing law for every
// auto feature (the Cut Silences / Perfect Cuts
// design): the review only PROPOSES — nothing is
// placed until the user has seen the list, unticked
// what they do not want, and tapped Apply. A proposal
// is therefore a plain value: the library effect it
// would place (by its catalogue id), where on the
// PROJECT TIMELINE it would start (export time — the
// clock PlacedSound.at reads), its kind, and the
// evidence printed on its row.
//
// The three kinds, and what each one rests on:
//   * transition — a clip boundary on the timeline:
//     the next clip starts, and a whoosh centred on
//     the cut carries the viewer across it.
//   * keyword — a word the caption transcript heard
//     that stands in the review's small keyword map
//     (laughter, surprise, success — and a caption
//     line ending in a question mark). The proposal
//     names the very word (or the question line) it
//     rests on.
//   * impact — a clip's loudest second, measured by
//     the loudness scan (engine/moment_finder.dart):
//     a second standing markedly above the clip's own
//     usual loudness earns an impact hit.

// The kind of moment one proposal answers (see the
// file header for what each kind rests on).
enum AutoSfxKind {
  // A clip boundary: a whoosh across the cut.
  transition('Transition'),

  // A transcript word (or question line) in the map.
  keyword('Word moment'),

  // A clip's loudest second: an impact hit.
  impact('Loud moment');

  // Enums with fields need a const constructor.
  const AutoSfxKind(this.label);

  // The name shown on the proposal's row in the sheet.
  final String label;
}

// One suggested placement: the library effect, where
// it would start on the timeline, its kind, and the
// evidence its row prints. Immutable, like every other
// model value.
class AutoSfxProposal {
  // The kind of moment this proposal answers.
  final AutoSfxKind kind;

  // The built-in library effect it would place, by its
  // catalogue id (engine/sfx_catalogue.dart) — the
  // sheet and the apply step resolve the id to the
  // effect for its name, length and render.
  final String effectId;

  // Where the sound would start on the project
  // timeline, in export time (zero is the finished
  // video's first frame) — PlacedSound.at's own clock.
  final Duration at;

  // The evidence the row prints, in plain words: the
  // clip a transition cuts to ("Cut to clip2.mp4"),
  // the very word a keyword proposal rests on (the
  // word as the captions heard it), the question line
  // a question proposal rests on, or a loud moment's
  // height ("+9 dB louder than usual in clip.mp4").
  final String evidence;

  // When this proposal won its moment against another
  // kind's proposal at the same instant, the kind it
  // beat — the row names the win ("Chosen over the
  // Transition suggestion at the same moment"), so the
  // one-winner rule is visible, never silent. Null when
  // nothing stood against it.
  final AutoSfxKind? beatKind;

  const AutoSfxProposal({
    required this.kind,
    required this.effectId,
    required this.at,
    required this.evidence,
    this.beatKind,
  });

  // A copy of this proposal with its beaten kind set —
  // the selection pass (engine/auto_sfx.dart) marks the
  // winner of a same-instant contest this way, after
  // the fact, without rebuilding the rest of the value.
  AutoSfxProposal withBeatKind(AutoSfxKind beaten) {
    return AutoSfxProposal(
      kind: kind,
      effectId: effectId,
      at: at,
      evidence: evidence,
      beatKind: beaten,
    );
  }

  // Two proposals are the same when every field matches
  // (keeps test comparisons and list handling honest —
  // the sheet's unticked set compares by value, like
  // Perfect Cuts').
  @override
  bool operator ==(Object other) =>
      other is AutoSfxProposal &&
      other.kind == kind &&
      other.effectId == effectId &&
      other.at == at &&
      other.evidence == evidence &&
      other.beatKind == beatKind;

  @override
  int get hashCode => Object.hash(kind, effectId, at, evidence, beatKind);

  // Debug form: kind, effect, position in seconds
  // (never shown to the user — the sheet formats its
  // own rows).
  @override
  String toString() =>
      'AutoSfxProposal(${kind.name} $effectId '
      '@${at.inMilliseconds / 1000}s "$evidence")';
}
