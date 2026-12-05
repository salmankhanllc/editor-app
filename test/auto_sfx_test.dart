// auto_sfx_test.dart — WAVE 76: the Auto SFX review's
// pure checks and its apply step.
//
// The analyser half drives engine/auto_sfx.dart with
// hand-built evidence — timeline boundaries, caption
// segments and per-second loudness series — and proves
// the three proposal kinds: transitions (a whoosh
// centred on each cut), keyword moments (the small
// map's words, and a question line's Ding, each
// proposal naming the word it rests on), and impacts
// (one hit on a clip's loudest second, only when that
// second stands markedly above the clip's usual
// loudness). It also proves the taste rules: the edge
// guard, the minimum gap (against the review's own
// sounds and the user's placed ones), the same-instant
// one-winner rule with the beaten kind named, and the
// per-review cap with its overflow counted.
//
// The state half drives EditorState.addSounds: a batch
// lands sorted and pinned as ONE undo step, and an
// empty batch commits nothing.

import 'package:editor/engine/auto_sfx.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/models/auto_sfx.dart';
import 'package:editor/state/editor_state.dart';
import 'package:flutter_test/flutter_test.dart';

// A segment standing on the project's timeline: the
// words the listener heard, and when (the Perfect Cuts
// tests' helper, mirrored).
RecognizedSegment seg(String text, double startSec, double endSec) {
  return RecognizedSegment(
    text: text,
    start: Duration(microseconds: (startSec * 1e6).round()),
    end: Duration(microseconds: (endSec * 1e6).round()),
  );
}

// A clip boundary at [atSec] on the timeline, into the
// clip named [name].
AutoSfxBoundary boundary(double atSec, [String name = 'b.mp4']) {
  return AutoSfxBoundary(
    timelineStart: Duration(microseconds: (atSec * 1e6).round()),
    clipName: name,
  );
}

// One clip's loudness evidence: a flat series at
// [baseDb] with one peak second of [peakDb] at
// [peakIndex], standing on the timeline at
// [timelineStartSec].
AutoSfxClipLoudness loud({
  String name = 'a.mp4',
  double timelineStartSec = 0,
  int seconds = 20,
  double baseDb = -30,
  int peakIndex = 5,
  double peakDb = -8,
}) {
  // The series: flat, with the one peak second set.
  final series = List<double>.filled(seconds, baseDb);
  if (peakIndex >= 0 && peakIndex < seconds) series[peakIndex] = peakDb;
  return AutoSfxClipLoudness(
    clipName: name,
    timelineStart:
        Duration(microseconds: (timelineStartSec * 1e6).round()),
    windowLength: Duration(seconds: seconds),
    seriesDb: series,
  );
}

// The whole review over the given evidence, in a
// project of [totalSec] seconds (the scenario default:
// 40s, nothing already placed, no transcript unless
// one is handed in).
AutoSfxReview review({
  double totalSec = 40,
  List<AutoSfxBoundary> boundaries = const [],
  List<RecognizedSegment>? segments,
  List<AutoSfxClipLoudness> loudness = const [],
  List<Duration> existingSoundStarts = const [],
}) {
  return buildAutoSfxReview(
    totalDuration: Duration(microseconds: (totalSec * 1e6).round()),
    boundaries: boundaries,
    segments: segments,
    loudness: loudness,
    existingSoundStarts: existingSoundStarts,
  );
}

void main() {
  group('transition proposals', () {
    test('a whoosh is proposed centred on the cut', () {
      // A boundary at 10s: the 700ms whoosh centred on
      // it starts 350ms before it.
      final proposals = transitionProposals([boundary(10)]);
      expect(proposals, hasLength(1));
      final proposal = proposals.single;
      expect(proposal.kind, AutoSfxKind.transition);
      expect(proposal.effectId, 'whoosh');
      expect(proposal.at, const Duration(milliseconds: 9650));
      expect(proposal.evidence, 'Cut to b.mp4');
    });

    test('every boundary gets one, in order', () {
      final proposals = transitionProposals(
        [boundary(10), boundary(25, 'c.mp4')],
      );
      expect(proposals, hasLength(2));
      expect(proposals[1].at, const Duration(milliseconds: 24650));
      expect(proposals[1].evidence, 'Cut to c.mp4');
    });
  });

  group('keyword proposals', () {
    test('a surprise word proposes a Pop at the word, '
        'named by the word as heard', () {
      // "wow" opens the segment, so the proportional
      // split starts it at the segment's own start.
      final proposals = keywordProposals(
        [seg('wow that was amazing', 2, 6)],
      );
      // Both map words stand: wow at 2s, amazing later.
      expect(proposals, hasLength(2));
      expect(proposals.first.kind, AutoSfxKind.keyword);
      expect(proposals.first.effectId, 'pop');
      expect(proposals.first.at, const Duration(seconds: 2));
      expect(proposals.first.evidence, 'wow');
      expect(proposals.last.effectId, 'pop');
      expect(proposals.last.evidence, 'amazing');
    });

    test('a laughter word proposes the Boing', () {
      final proposals = keywordProposals(
        [seg('that was so funny haha', 5, 8)],
      );
      expect(proposals, hasLength(1));
      expect(proposals.single.effectId, 'boing');
      expect(proposals.single.evidence, 'haha');
    });

    test('a success word proposes the Success Chime', () {
      final proposals = keywordProposals(
        [seg('congratulations you did it', 5, 9)],
      );
      expect(proposals, hasLength(1));
      expect(proposals.single.effectId, 'success-chime');
      expect(proposals.single.at, const Duration(seconds: 5));
      expect(proposals.single.evidence, 'congratulations');
    });

    test('matching ignores case and punctuation but the '
        'evidence keeps the word as heard', () {
      // "Wow" capitalised at the segment's start still
      // matches the map's lower-case word.
      final proposals = keywordProposals(
        [seg('Wow that is loud', 3, 6)],
      );
      expect(proposals, hasLength(1));
      expect(proposals.single.effectId, 'pop');
      expect(proposals.single.evidence, 'Wow');
    });

    test('a question line proposes a Ding at its end, '
        'resting on the question itself', () {
      final proposals = keywordProposals(
        [seg('where did it go?', 20, 23)],
      );
      expect(proposals, hasLength(1));
      final proposal = proposals.single;
      expect(proposal.kind, AutoSfxKind.keyword);
      expect(proposal.effectId, 'ding');
      expect(proposal.at, const Duration(seconds: 23));
      expect(proposal.evidence, 'where did it go?');
    });

    test('words outside the map propose nothing', () {
      final proposals = keywordProposals(
        [seg('the weather is fine today', 2, 5)],
      );
      expect(proposals, isEmpty);
    });
  });

  group('impact proposals', () {
    test('the loudest second earns an Impact Boom on '
        'that very second', () {
      // A peak of -8 dB at second 5 over a -30 dB
      // baseline: +22 dB, well over the marked line.
      final proposals = impactProposals([loud()]);
      expect(proposals, hasLength(1));
      final proposal = proposals.single;
      expect(proposal.kind, AutoSfxKind.impact);
      expect(proposal.effectId, 'impact-boom');
      expect(proposal.at, const Duration(seconds: 5));
      expect(
        proposal.evidence,
        '+22 dB louder than usual in a.mp4',
      );
    });

    test('the hit lands on the timeline, not the window',
        () {
      // The same clip standing at 10s on the timeline:
      // its peak second 5 lands at 15s.
      final proposals = impactProposals(
        [loud(timelineStartSec: 10)],
      );
      expect(proposals.single.at, const Duration(seconds: 15));
    });

    test('a flat clip earns no hit', () {
      // No peak at all (peakIndex off the end leaves
      // the series flat): nothing clears the line.
      final proposals = impactProposals([loud(peakIndex: -1)]);
      expect(proposals, isEmpty);
    });

    test('a second only a little louder earns no hit',
        () {
      // -27 dB over a -30 dB baseline is +3 dB — under
      // the +6 dB the Loud Moments yardstick calls
      // marked.
      final proposals = impactProposals([loud(peakDb: -27)]);
      expect(proposals, isEmpty);
    });
  });

  group('the taste rules', () {
    test('the edge guard drops a sound that would '
        'start in the first half-second', () {
      // A boundary at 0.6s centres its whoosh at 0.25s
      // — inside the guard, so the review drops it.
      final result = review(boundaries: [boundary(0.6)]);
      expect(result.proposals, isEmpty);
    });

    test('the edge guard drops a sound still sounding '
        'in the last half-second', () {
      // A Pop at 29.45s in a 30s project runs to
      // 29.57s — inside the last half-second.
      final dropped = review(
        totalSec: 30,
        segments: [seg('wow', 29.45, 29.9)],
      );
      expect(dropped.proposals, isEmpty);
      // The same word a breath earlier ends at 29.12s
      // and stands.
      final kept = review(
        totalSec: 30,
        segments: [seg('wow', 29, 29.5)],
      );
      expect(kept.proposals, hasLength(1));
    });

    test('the gap rule keeps two close sounds from '
        'stacking', () {
      // "wow" at 5s and again at 6s: the second stands
      // inside the first's 2-second gap and is dropped.
      final result = review(
        segments: [seg('wow', 5, 5.6), seg('wow', 6, 6.6)],
      );
      expect(result.proposals, hasLength(1));
      expect(result.proposals.single.at, const Duration(seconds: 5));
    });

    test('the gap rule works around sounds already '
        'placed', () {
      // A placed sound at 8s: a word at 9s is inside
      // its gap and dropped; a word at 10.5s stands
      // clear of it.
      final result = review(
        segments: [seg('wow', 9, 9.6), seg('wow', 10.5, 11.1)],
        existingSoundStarts: [const Duration(seconds: 8)],
      );
      expect(result.proposals, hasLength(1));
      expect(
        result.proposals.single.at,
        const Duration(milliseconds: 10500),
      );
    });

    test('at the same instant, the word beats the '
        'transition — and names it', () {
      // A boundary at 10.35s centres its whoosh at
      // exactly 10s, where a "wow" also lands: one
      // winner (the keyword), its beaten kind named.
      final result = review(
        boundaries: [boundary(10.35)],
        segments: [seg('wow', 10, 10.6)],
      );
      expect(result.proposals, hasLength(1));
      final winner = result.proposals.single;
      expect(winner.kind, AutoSfxKind.keyword);
      expect(winner.beatKind, AutoSfxKind.transition);
    });

    test('at the same instant, the impact beats the '
        'word — and names it', () {
      // A clip's peak at second 12, and a "wow" at
      // 12.1s: the same instant (within 250ms), the
      // impact wins.
      final result = review(
        segments: [seg('wow', 12.1, 12.7)],
        loudness: [loud(peakIndex: 12, peakDb: -10)],
      );
      expect(result.proposals, hasLength(1));
      final winner = result.proposals.single;
      expect(winner.kind, AutoSfxKind.impact);
      expect(winner.at, const Duration(seconds: 12));
      expect(winner.beatKind, AutoSfxKind.keyword);
    });

    test('the cap keeps the earliest twenty and counts '
        'the rest', () {
      // Twenty-five pops, three seconds apart in a
      // long project: all pass the gap, so the cap is
      // the only rule that bites.
      final candidates = [
        for (var i = 1; i <= 25; i++)
          AutoSfxProposal(
            kind: AutoSfxKind.keyword,
            effectId: 'pop',
            at: Duration(seconds: 3 * i),
            evidence: 'wow',
          ),
      ];
      final result = selectAutoSfxProposals(
        candidates,
        totalDuration: const Duration(seconds: 200),
        existingSoundStarts: const [],
      );
      expect(result.proposals, hasLength(autoSfxMaxPlacements));
      expect(result.cappedCount, 5);
      expect(
        result.proposals.last.at,
        const Duration(seconds: 60),
      );
    });

    test('no captions means no word moments, but cuts '
        'and loud moments still stand', () {
      // Null segments (the sheet's no-captions case):
      // the other kinds are unaffected.
      final result = review(
        boundaries: [boundary(20, 'b.mp4')],
        loudness: [loud()],
      );
      expect(result.proposals, hasLength(2));
      expect(
        result.proposals.map((p) => p.kind),
        containsAll([AutoSfxKind.transition, AutoSfxKind.impact]),
      );
    });
  });

  group('EditorState.addSounds', () {
    // A state holding one 30-second clip.
    EditorState seededState() {
      final state = EditorState();
      final clip = state.makeClip(
        sourcePath: '/media/a.mp4',
        fileName: 'a.mp4',
        sourceDuration: const Duration(seconds: 30),
        sourceWidth: 1280,
        sourceHeight: 720,
      );
      state.addClips([clip]);
      return state;
    }

    test('a batch lands sorted, as ONE undo step', () {
      final state = seededState();
      // Three placements, handed in out of order.
      final placed = state.addSounds([
        (
          path: '/files/sfx/placed/c.wav',
          name: 'Ding',
          at: const Duration(seconds: 20),
          duration: const Duration(seconds: 1),
        ),
        (
          path: '/files/sfx/placed/a.wav',
          name: 'Pop',
          at: const Duration(seconds: 5),
          duration: const Duration(milliseconds: 120),
        ),
        (
          path: '/files/sfx/placed/b.wav',
          name: 'Whoosh',
          at: const Duration(seconds: 12),
          duration: const Duration(milliseconds: 700),
        ),
      ]);
      // All three stand, in the order they will be
      // heard, and the answer matches the stored list.
      expect(state.project.sounds, hasLength(3));
      expect(
        state.project.sounds.map((s) => s.name),
        ['Pop', 'Whoosh', 'Ding'],
      );
      expect(placed.map((s) => s.name), ['Pop', 'Whoosh', 'Ding']);
      // ONE undo takes the whole batch back.
      state.undo();
      expect(state.project.sounds, isEmpty);
    });

    test('an empty batch commits nothing', () {
      final state = EditorState();
      expect(state.canUndo, isFalse);
      final placed = state.addSounds(const []);
      expect(placed, isEmpty);
      expect(state.canUndo, isFalse);
    });

    test('starts are pinned into the project', () {
      final state = seededState();
      // One start before the project, one past its end
      // (30s): both pinned to the project's own edges,
      // like addSound's.
      final placed = state.addSounds([
        (
          path: '/files/sfx/placed/a.wav',
          name: 'Pop',
          at: const Duration(seconds: -1),
          duration: const Duration(milliseconds: 120),
        ),
        (
          path: '/files/sfx/placed/b.wav',
          name: 'Ding',
          at: const Duration(seconds: 45),
          duration: const Duration(seconds: 1),
        ),
      ]);
      expect(placed.first.at, Duration.zero);
      expect(placed.last.at, const Duration(seconds: 30));
    });
  });
}
