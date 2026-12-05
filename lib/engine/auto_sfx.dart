// auto_sfx.dart — AUTO SFX PLACEMENT (wave 76): the
// pure review that reads a whole project's timeline and
// proposes placing library sounds at the moments that
// earn them — a whoosh on every cut, a reaction sound
// on the words that call for one, an impact hit on each
// clip's loudest second.
//
// Everything here is evidence on the device, and every
// function is pure (the sheet and the tests drive them
// with no phone and no ffmpeg):
//   * TRANSITIONS rest on the timeline itself: every
//     clip boundary the project has (the caller hands
//     them in as timeline positions).
//   * KEYWORD moments rest on the caption transcript:
//     the project's own caption lines converted to
//     timed segments over the whole timeline (the
//     Perfect Cuts reader, transcriptSegmentsInWindow,
//     with the window opened to the whole project). No
//     captions, no keyword proposals — the sheet says
//     so plainly and routes to Auto Captions.
//   * IMPACT rests on the loudness scan's per-second
//     series (engine/moment_finder.dart): a clip whose
//     loudest second stands markedly above its own
//     usual loudness — the Loud Moments yardstick,
//     MomentFinder.thresholdDb over the median, read
//     through findLoudMoments — earns ONE hit, on that
//     very second.
//
// The review only ever PROPOSES (models/auto_sfx.dart):
// the user unticks what they do not want, and Apply
// places exactly the ticked sounds as PlacedSounds
// through EditorState.addSounds — one undo step.
//
// The taste rules, all enforced in the selection pass
// (selectAutoSfxProposals) so no kind can break them:
//   * at least autoSfxMinGap between any two placed
//     sounds — the review's own AND the ones already
//     on the project (a machine-gun stack of sounds is
//     noise, not editing);
//   * at most autoSfxMaxPlacements from one review,
//     with the number left out reported, not hidden;
//   * two kinds wanting the same instant produce ONE
//     winner — impact beats keyword beats transition —
//     and the winner's row names the kind it beat;
//   * no sound starts inside the project's first or
//     last autoSfxEdgeGuard — a sound needs room to be
//     heard as an event, not as a glitch at the edge.

import '../models/auto_sfx.dart';
import 'caption_recognizer.dart';
import 'moment_finder.dart';
import 'perfect_cuts.dart';
import 'sfx_catalogue.dart';

// The smallest gap between two placed sounds' starts:
// closer than this, two sounds read as one clatter.
const Duration autoSfxMinGap = Duration(seconds: 2);

// The most sounds one review may place. A project that
// earns more keeps its earliest twenty (the selection
// walks in time order) and the review reports how many
// were left out — the user can run it again after
// placing these, or place the rest by hand.
const int autoSfxMaxPlacements = 20;

// The guard at the project's two ends: no suggested
// sound starts within this of the first frame, and
// none is still sounding within this of the last one.
const Duration autoSfxEdgeGuard = Duration(milliseconds: 500);

// Two starts this close together are THE SAME instant
// for the one-winner rule: a whoosh centred on a cut
// and a word spoken on the cut are one moment, however
// the arithmetic rounds them.
const Duration _sameInstant = Duration(milliseconds: 250);

// The transition suggestion's sound: the catalogue's
// plain Whoosh — the swell centred on the cut is the
// classic carry across a boundary.
const String autoSfxTransitionEffectId = 'whoosh';

// The impact suggestion's sound: the catalogue's
// heaviest hit, a dropping boom with a fast thump.
const String autoSfxImpactEffectId = 'impact-boom';

// The question suggestion's sound: a line ending in a
// question mark is punctuated with the bright Ding.
const String autoSfxQuestionEffectId = 'ding';

// One keyword rule of the map: the words that call for
// a sound, the sound they call for (by catalogue id),
// and the rule's name — printed in the sheet, so the
// map the review works by is never a secret.
class AutoSfxKeywordRule {
  // The rule's name, as the sheet's wording prints it.
  final String label;

  // The words that trigger the rule, in the normalized
  // form the matcher reads (lower-case, punctuation
  // stripped — see normalizedWords in perfect_cuts.dart).
  final Set<String> words;

  // The library effect the rule places, by catalogue id.
  final String effectId;

  const AutoSfxKeywordRule({
    required this.label,
    required this.words,
    required this.effectId,
  });
}

// THE KEYWORD MAP — small on purpose. Three word rules
// plus the question rule (a caption line ending in
// '?', which is punctuation, not a word). Every rule
// names a sound the library honestly has: the library
// is synthesised tones and noise, so laughter gets the
// playful Boing — the Fun shelf's cartoon reaction —
// not a fake recorded laugh.
const List<AutoSfxKeywordRule> autoSfxKeywordRules = [
  // Laughter: the words people actually type and say
  // when something is funny.
  AutoSfxKeywordRule(
    label: 'Laughter',
    words: {'haha', 'hahaha', 'lol', 'laugh', 'laughs', 'laughed', 'laughing'},
    effectId: 'boing',
  ),
  // Surprise: the gasp words — they earn the Pop, the
  // library's punctuation mark.
  AutoSfxKeywordRule(
    label: 'Surprise',
    words: {'wow', 'whoa', 'amazing', 'incredible', 'unbelievable'},
    effectId: 'pop',
  ),
  // Success: the celebration words earn the Alerts
  // shelf's rising chime.
  AutoSfxKeywordRule(
    label: 'Success',
    words: {'congratulations', 'congrats', 'success', 'winner', 'won'},
    effectId: 'success-chime',
  ),
];

// The rule a normalized word triggers, or null when the
// word stands in no rule (nearly every word — the map
// is small on purpose).
AutoSfxKeywordRule? autoSfxRuleForWord(String normalizedWord) {
  for (final rule in autoSfxKeywordRules) {
    if (rule.words.contains(normalizedWord)) return rule;
  }
  return null;
}

// One clip boundary the review reads: where a clip
// starts on the project's timeline, and that clip's
// name (the transition proposal's evidence — "Cut to
// <name>").
class AutoSfxBoundary {
  // Where the clip starts, in export time.
  final Duration timelineStart;

  // The clip's file name, as the user knows it.
  final String clipName;

  const AutoSfxBoundary({
    required this.timelineStart,
    required this.clipName,
  });
}

// One clip's loudness evidence for the review: the
// per-second series the loudness scan measured over
// the clip's used window, and where that window stands
// on the timeline. Only clips the listening gates pass
// (sound, plain 1x speed, no speed curve, not
// backwards) are ever measured — a window second must
// be a timeline second for the hit to land honestly.
class AutoSfxClipLoudness {
  // The clip's file name (the proposal's evidence).
  final String clipName;

  // Where the clip's used window starts on the
  // timeline, in export time.
  final Duration timelineStart;

  // The used window's length (the peak picker's clamp).
  final Duration windowLength;

  // One loudness value per second of the window, in
  // order (MomentFinder.measure's product).
  final List<double> seriesDb;

  const AutoSfxClipLoudness({
    required this.clipName,
    required this.timelineStart,
    required this.windowLength,
    required this.seriesDb,
  });
}

// The review's outcome: the proposals that stand, and
// how many selected proposals the per-review cap left
// out (zero when the cap never bit) — the sheet prints
// the count, so the cap is a fact the user reads, not
// a silent trim.
class AutoSfxReview {
  // The proposals, in timeline order.
  final List<AutoSfxProposal> proposals;

  // How many proposals the selection had kept that the
  // cap (autoSfxMaxPlacements) left out.
  final int cappedCount;

  const AutoSfxReview({required this.proposals, required this.cappedCount});
}

// TRANSITIONS: one proposal per boundary, the whoosh
// CENTRED on the cut — half of it over the outgoing
// clip's end, half over the incoming clip's start, the
// way a transition sound is meant to sit. (The edge
// guard in the selection pass drops a boundary too
// close to the project's ends for the centred sound
// to fit.)
List<AutoSfxProposal> transitionProposals(
  List<AutoSfxBoundary> boundaries,
) {
  // The whoosh and its half-length (the centring).
  final whoosh = sfxEffectById(autoSfxTransitionEffectId)!;
  final half = whoosh.duration ~/ 2;
  return [
    for (final boundary in boundaries)
      AutoSfxProposal(
        kind: AutoSfxKind.transition,
        effectId: whoosh.id,
        at: boundary.timelineStart - half,
        evidence: 'Cut to ${boundary.clipName}',
      ),
  ];
}

// KEYWORD MOMENTS: the transcript checks over the
// whole timeline's segments (in timeline order). Each
// segment is read word by word with its timings
// (timedWordsForSegment — the recogniser's own, or the
// proportional split when it returned none): a word
// standing in the keyword map proposes its rule's
// sound at the word's own start, and the proposal's
// evidence is the word exactly as heard. A segment
// whose text ends in a question mark proposes the
// Ding at the segment's END — the moment the question
// lands — with the question itself as its evidence.
List<AutoSfxProposal> keywordProposals(
  List<RecognizedSegment> segments,
) {
  // The proposals, in the order the words were heard.
  final proposals = <AutoSfxProposal>[];
  for (final segment in segments) {
    // The question rule: the line's own ending is the
    // evidence — no word needs to match anything.
    final text = segment.text.trim();
    if (text.endsWith('?')) {
      proposals.add(
        AutoSfxProposal(
          kind: AutoSfxKind.keyword,
          effectId: autoSfxQuestionEffectId,
          at: segment.end,
          evidence: text,
        ),
      );
    }
    // The word rules: each timed word against the map.
    for (final word in timedWordsForSegment(segment)) {
      // The word as the matcher reads it: normalized
      // (a heard token can still carry punctuation or
      // split in two — each piece is checked).
      for (final token in normalizedWords(word.word)) {
        // The rule this word triggers, if any.
        final rule = autoSfxRuleForWord(token);
        if (rule == null) continue;
        proposals.add(
          AutoSfxProposal(
            kind: AutoSfxKind.keyword,
            effectId: rule.effectId,
            at: word.start,
            evidence: word.word,
          ),
        );
      }
    }
  }
  return proposals;
}

// IMPACT: one proposal per measured clip whose loudest
// second stands markedly above its usual loudness. The
// picker is the Loud Moments one (findLoudMoments —
// its threshold over the median is what "markedly"
// means here); a clip with no moment over that line
// earns no hit. The hit lands on the clip's single
// loudest second: the strongest moment's peak IS that
// second (its group holds it), so the series' own
// maximum is the peak's position.
List<AutoSfxProposal> impactProposals(
  List<AutoSfxClipLoudness> loudness,
) {
  // The proposals, one per qualifying clip.
  final proposals = <AutoSfxProposal>[];
  for (final clip in loudness) {
    // The clip's loud moments, strongest first (the
    // picker's own reading of this very series).
    final moments = findLoudMoments(
      clip.seriesDb,
      window: clip.windowLength,
    );
    // Nothing markedly loud: no hit — the honest empty.
    if (moments.isEmpty) continue;
    // The loudest second of the window: the first
    // second standing at the series' maximum.
    var peakIndex = 0;
    for (var i = 1; i < clip.seriesDb.length; i++) {
      if (clip.seriesDb[i] > clip.seriesDb[peakIndex]) peakIndex = i;
    }
    proposals.add(
      AutoSfxProposal(
        kind: AutoSfxKind.impact,
        effectId: autoSfxImpactEffectId,
        at: clip.timelineStart + Duration(seconds: peakIndex),
        // The height over the clip's usual loudness —
        // the strongest moment's own figure, in whole
        // dB, with the clip it was heard in.
        evidence: '+${moments.first.louderDb.toStringAsFixed(0)} dB '
            'louder than usual in ${clip.clipName}',
      ),
    );
  }
  return proposals;
}

// Which kind wins a same-instant contest: an impact
// answers a real measured event, a keyword answers the
// words being spoken, a transition is the timeline's
// furniture — in that order. Lower rank wins.
int _kindRank(AutoSfxKind kind) => switch (kind) {
      AutoSfxKind.impact => 0,
      AutoSfxKind.keyword => 1,
      AutoSfxKind.transition => 2,
    };

// THE SELECTION: the taste rules over one review's raw
// candidates (see the file header). Walks the
// candidates in timeline order keeping a running
// anchor — the last kept proposal — and:
//   * drops a candidate inside the edge guard (its
//     span would touch the project's first or last
//     autoSfxEdgeGuard);
//   * drops a candidate starting within autoSfxMinGap
//     of a sound ALREADY on the project (the user's own
//     placements are never moved or crowded);
//   * at the same instant as the anchor (within
//     _sameInstant), keeps the higher-ranked kind and
//     names the beaten kind on the winner;
//   * inside the gap but not the same instant, drops
//     the candidate quietly (the anchor stands);
//   * finally caps the kept list at
//     autoSfxMaxPlacements and reports the overflow.
AutoSfxReview selectAutoSfxProposals(
  List<AutoSfxProposal> candidates, {
  required Duration totalDuration,
  required List<Duration> existingSoundStarts,
}) {
  // The candidates in timeline order; at one instant,
  // the higher-ranked kind reads first (so the winner
  // is the anchor the loser is measured against).
  final ordered = [...candidates]..sort((a, b) {
      // By start, first.
      final byStart = a.at.compareTo(b.at);
      if (byStart != 0) return byStart;
      // Same start: the stronger kind first.
      return _kindRank(a.kind).compareTo(_kindRank(b.kind));
    });
  // The existing starts, sorted for the gap checks.
  final existing = [...existingSoundStarts]..sort();
  // The kept proposals, in timeline order.
  final kept = <AutoSfxProposal>[];
  for (final candidate in ordered) {
    // This candidate's sound and its span on the
    // timeline (an id the catalogue does not know
    // cannot be placed at all — defensive; the
    // builders above only ever name real effects).
    final effect = sfxEffectById(candidate.effectId);
    if (effect == null) continue;
    // The edge guard: the sound must start at or after
    // the guard and end at or before the far guard.
    if (candidate.at < autoSfxEdgeGuard) continue;
    if (candidate.at + effect.duration >
        totalDuration - autoSfxEdgeGuard) {
      continue;
    }
    // The user's own sounds: a candidate starting
    // within the gap of any of them is dropped — their
    // placements were chosen, the review works around
    // them.
    var crowded = false;
    for (final start in existing) {
      // The difference, either way round.
      final diff = candidate.at - start;
      if (diff.abs() < autoSfxMinGap) {
        crowded = true;
        break;
      }
    }
    if (crowded) continue;
    // The anchor: the last kept proposal, if any.
    if (kept.isEmpty) {
      kept.add(candidate);
      continue;
    }
    final anchor = kept.last;
    // How far this candidate stands after the anchor
    // (never negative — the walk is in time order).
    final diff = candidate.at - anchor.at;
    if (diff >= autoSfxMinGap) {
      // Room enough: the candidate stands.
      kept.add(candidate);
    } else if (diff <= _sameInstant &&
        candidate.kind != anchor.kind) {
      // The same instant, two kinds: ONE winner.
      if (_kindRank(candidate.kind) < _kindRank(anchor.kind)) {
        // The candidate is the stronger kind: it takes
        // the moment, and its row names the kind it
        // beat. (The anchor's own beaten-kind note dies
        // with it — it no longer stands to tell it.)
        kept[kept.length - 1] = candidate.withBeatKind(anchor.kind);
      } else if (anchor.beatKind == null) {
        // The anchor stands and names its first win.
        kept[kept.length - 1] = anchor.withBeatKind(candidate.kind);
      }
      // A second loss at the same instant changes
      // nothing: the winner already names a win.
    }
    // Inside the gap but not the same instant: the
    // candidate is dropped quietly — the anchor's
    // sound owns that stretch of timeline.
  }
  // The cap: the earliest autoSfxMaxPlacements stand,
  // and the overflow is counted for the sheet to print.
  if (kept.length > autoSfxMaxPlacements) {
    return AutoSfxReview(
      proposals: kept.sublist(0, autoSfxMaxPlacements),
      cappedCount: kept.length - autoSfxMaxPlacements,
    );
  }
  return AutoSfxReview(proposals: kept, cappedCount: 0);
}

// THE REVIEW: every proposal for one project — the
// transitions from its boundaries, the keyword moments
// from its transcript (null segments = no captions:
// none, and the sheet says why), and the impact hits
// from its clips' loudness — selected under the taste
// rules into one timeline-ordered list.
AutoSfxReview buildAutoSfxReview({
  required Duration totalDuration,
  required List<AutoSfxBoundary> boundaries,
  required List<RecognizedSegment>? segments,
  required List<AutoSfxClipLoudness> loudness,
  required List<Duration> existingSoundStarts,
}) {
  // Every kind's raw candidates, gathered.
  final candidates = <AutoSfxProposal>[
    ...transitionProposals(boundaries),
    if (segments != null) ...keywordProposals(segments),
    ...impactProposals(loudness),
  ];
  // The taste rules decide what stands.
  return selectAutoSfxProposals(
    candidates,
    totalDuration: totalDuration,
    existingSoundStarts: existingSoundStarts,
  );
}
