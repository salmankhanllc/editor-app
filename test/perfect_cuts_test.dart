// perfect_cuts_test.dart — WAVE 75: the Perfect Cuts
// review's pure checks and its apply step.
//
// The analyser half drives engine/perfect_cuts.dart with
// hand-built evidence — silence ranges and caption
// segments — and proves the three proposal kinds: pauses
// (threshold, kept breath, nothing-to-remove gaps),
// repetitions (the earlier try proposed, the later one
// kept; too-short and too-far-apart lines left alone),
// and bad takes (an abandoned fragment before its
// restart; a finished line never read as one). It also
// proves the removals merge and the transcript reader
// re-bases the project's caption lines into the clip's
// window.
//
// The state half drives EditorState.applyPerfectCuts:
// the ticked ranges land as ignored pieces in ONE undo
// step, a range that would strand a sliver is skipped
// and counted, and a frozen clip is refused.

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/perfect_cuts.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/perfect_cut.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/silence_range.dart';
import 'package:editor/state/editor_state.dart';
import 'package:flutter_test/flutter_test.dart';

// A segment standing in a clip's window: the words the
// listener heard, and when.
RecognizedSegment seg(String text, double startSec, double endSec) {
  return RecognizedSegment(
    text: text,
    start: Duration(microseconds: (startSec * 1e6).round()),
    end: Duration(microseconds: (endSec * 1e6).round()),
  );
}

// A silence range in seconds.
SilenceRange gap(double startSec, double endSec) {
  return SilenceRange(
    start: Duration(microseconds: (startSec * 1e6).round()),
    end: Duration(microseconds: (endSec * 1e6).round()),
  );
}

void main() {
  group('pause proposals', () {
    test('a long gap is proposed with a breath kept at both ends',
        () {
      // A 3-second gap at 2–5s, threshold 1.2s: the
      // removal is the middle 2.7s, keeping 0.15s of
      // breath at each end of the gap.
      final proposals = pauseProposals(
        [gap(2, 5)],
        minPause: const Duration(milliseconds: 1200),
      );
      expect(proposals, hasLength(1));
      final proposal = proposals.single;
      expect(proposal.kind, PerfectCutKind.pause);
      expect(proposal.start, const Duration(milliseconds: 2150));
      expect(proposal.end, const Duration(milliseconds: 4850));
      expect(proposal.note, 'keeps a 0.3s breath');
      expect(proposal.text, isEmpty);
    });

    test('a gap under the threshold is not proposed', () {
      // 1.0s against a 1.2s threshold: just a beat
      // between sentences, not a pause to trim.
      final proposals = pauseProposals(
        [gap(2, 3)],
        minPause: const Duration(milliseconds: 1200),
      );
      expect(proposals, isEmpty);
    });

    test('a gap with almost nothing removable is not proposed',
        () {
      // 0.5s against a 0.2s threshold: over the
      // threshold, but keeping the 0.3s breath leaves
      // only 0.2s to remove — under the worth-it floor.
      final proposals = pauseProposals(
        [gap(2, 2.5)],
        minPause: const Duration(milliseconds: 200),
      );
      expect(proposals, isEmpty);
    });

    test('a leading gap keeps its breath too', () {
      // A gap at the very start of the window trims the
      // same way: breath kept, middle proposed.
      final proposals = pauseProposals(
        [gap(0, 3)],
        minPause: const Duration(milliseconds: 1200),
      );
      expect(proposals, hasLength(1));
      expect(proposals.single.start,
          const Duration(milliseconds: 150));
      expect(proposals.single.end,
          const Duration(milliseconds: 2850));
    });

    test('a higher threshold drops the shorter gaps only', () {
      // Two gaps, 1.5s and 4s: at 1.2s both are
      // proposed; at 3s only the long one stands.
      final silences = [gap(1, 2.5), gap(10, 14)];
      expect(
        pauseProposals(
          silences,
          minPause: const Duration(milliseconds: 1200),
        ),
        hasLength(2),
      );
      final atThree = pauseProposals(
        silences,
        minPause: const Duration(seconds: 3),
      );
      expect(atThree, hasLength(1));
      expect(atThree.single.start,
          const Duration(milliseconds: 10150));
    });
  });

  group('repetition proposals', () {
    test('the same line twice proposes the earlier try', () {
      // The retake pattern: the line at 0–3s is said
      // again at 5–8s. The first try is proposed, the
      // second named as the keeper.
      final proposals = transcriptProposals([
        seg('welcome back to the channel everyone', 0, 3),
        seg('welcome back to the channel everyone', 5, 8),
      ]);
      expect(proposals, hasLength(1));
      final proposal = proposals.single;
      expect(proposal.kind, PerfectCutKind.repetition);
      expect(proposal.start, Duration.zero);
      expect(proposal.end, const Duration(seconds: 3));
      expect(proposal.text, 'welcome back to the channel everyone');
      expect(proposal.keptText,
          'welcome back to the channel everyone');
    });

    test('a near-same line counts (word overlap, not identity)',
        () {
      // The second try drops one word: nine of the
      // shorter line's nine words are heard again.
      final proposals = transcriptProposals([
        seg('today we are going to build a small wooden table',
            0, 4),
        seg('today we are going to build a wooden table', 6, 10),
      ]);
      expect(proposals, hasLength(1));
      expect(proposals.single.kind, PerfectCutKind.repetition);
    });

    test('case and punctuation never hide a repeat', () {
      // The same line, shouted and punctuated the
      // second time: normalized, they are one line.
      final proposals = transcriptProposals([
        seg('welcome back to the channel everyone', 0, 3),
        seg('Welcome back, to the channel, everyone!', 5, 8),
      ]);
      expect(proposals, hasLength(1));
      expect(proposals.single.kind, PerfectCutKind.repetition);
    });

    test('a line under three words is never a repetition', () {
      // "thank you" twice is just talk.
      final proposals = transcriptProposals([
        seg('thank you', 0, 1),
        seg('thank you', 3, 4),
      ]);
      expect(proposals, isEmpty);
    });

    test('a line repeated much later is a refrain, not a retake',
        () {
      // The same line a minute on: outside the retake
      // gap, so nothing is proposed.
      final proposals = transcriptProposals([
        seg('welcome back to the channel everyone', 0, 3),
        seg('welcome back to the channel everyone', 60, 63),
      ]);
      expect(proposals, isEmpty);
    });

    test('different lines are left alone', () {
      // Two lines sharing only small words: the overlap
      // (3 of the shorter line's 8) is under the bar.
      final proposals = transcriptProposals([
        seg('the cat sat on the warm mat today', 0, 3),
        seg('a dog ran through the rainy field fast', 5, 8),
      ]);
      expect(proposals, isEmpty);
    });

    test('three takes propose the first two and keep the third',
        () {
      // Each earlier try is claimed by the next standing
      // of the line; the last one is the keeper.
      final proposals = transcriptProposals([
        seg('welcome back to the channel everyone', 0, 3),
        seg('welcome back to the channel everyone', 5, 8),
        seg('welcome back to the channel everyone', 10, 13),
      ]);
      expect(proposals, hasLength(2));
      expect(proposals[0].start, Duration.zero);
      expect(proposals[1].start, const Duration(seconds: 5));
      expect(
        proposals.every((p) => p.kind == PerfectCutKind.repetition),
        isTrue,
      );
    });
  });

  group('bad take proposals', () {
    test('an abandoned start before its restart is proposed',
        () {
      // "I went to the —" then the whole line: the
      // fragment goes, the restart is the keeper.
      final proposals = transcriptProposals([
        seg('i went to the', 0, 1.2),
        seg('i went to the store yesterday', 2, 5),
      ]);
      expect(proposals, hasLength(1));
      final proposal = proposals.single;
      expect(proposal.kind, PerfectCutKind.badTake);
      expect(proposal.start, Duration.zero);
      expect(proposal.end, const Duration(milliseconds: 1200));
      expect(proposal.text, 'i went to the');
      expect(proposal.keptText, 'i went to the store yesterday');
    });

    test('a stumbled last word still reads as a bad take', () {
      // The fragment's last word is the cut-off one
      // ("sto" for "store"): the words before it match
      // the restart's opening, which is the evidence.
      final proposals = transcriptProposals([
        seg('i went to the sto', 0, 1.4),
        seg('i went to the store yesterday', 2, 5),
      ]);
      expect(proposals, hasLength(1));
      expect(proposals.single.kind, PerfectCutKind.badTake);
    });

    test('a finished short line is not a bad take', () {
      // "Thank you." is complete — its fullstop says so
      // — and the longer line after it is an expansion,
      // not a rescue. (And at two words it is under the
      // repetition floor too: nothing is proposed.)
      final proposals = transcriptProposals([
        seg('Thank you.', 0, 1),
        seg('Thank you for watching today', 2, 5),
      ]);
      expect(proposals, isEmpty);
    });

    test('a different line after a fragment is not a restart',
        () {
      // The second line starts differently: no prefix
      // match, and the word overlap (3 of 5) is under
      // the repetition bar as well.
      final proposals = transcriptProposals([
        seg('i went to the market', 0, 2),
        seg('i drove to the store yesterday', 3, 6),
      ]);
      expect(proposals, isEmpty);
    });

    test('a late restart reads as a repetition, not a bad take',
        () {
      // The same opening, restarted 18.8s later: past
      // the bad-take gap, inside the retake gap — the
      // earlier try is still proposed, as a repetition.
      final proposals = transcriptProposals([
        seg('i went to the', 0, 1.2),
        seg('i went to the store yesterday', 20, 23),
      ]);
      expect(proposals, hasLength(1));
      expect(proposals.single.kind, PerfectCutKind.repetition);
    });

    test('a bad take is never also proposed as a repetition',
        () {
      // The standard bad-take pair also passes the
      // repetition overlap (every fragment word is in
      // the restart): exactly one proposal stands, and
      // it is the bad take — the more specific story.
      final proposals = transcriptProposals([
        seg('i went to the', 0, 1.2),
        seg('i went to the store yesterday', 2, 5),
        seg('and then we opened the box', 7, 10),
      ]);
      expect(proposals, hasLength(1));
      expect(proposals.single.kind, PerfectCutKind.badTake);
    });
  });

  group('the review combined', () {
    test('pauses and transcript kinds stand in window order',
        () {
      // A repetition at 0–3s and a 4s pause at 20–24s:
      // one list, sorted by where each cut stands.
      final proposals = perfectCutProposals(
        silences: [gap(20, 24)],
        segments: [
          seg('welcome back to the channel everyone', 0, 3),
          seg('welcome back to the channel everyone', 5, 8),
        ],
        minPause: const Duration(milliseconds: 1200),
      );
      expect(proposals, hasLength(2));
      expect(proposals[0].kind, PerfectCutKind.repetition);
      expect(proposals[1].kind, PerfectCutKind.pause);
    });

    test('no transcript means pauses only', () {
      // The honest no-captions case: the same evidence
      // minus the words proposes only the pause.
      final proposals = perfectCutProposals(
        silences: [gap(20, 24)],
        segments: null,
        minPause: const Duration(milliseconds: 1200),
      );
      expect(proposals, hasLength(1));
      expect(proposals.single.kind, PerfectCutKind.pause);
    });
  });

  group('merged removal ranges', () {
    // A proposal by hand, for the merging maths.
    PerfectCutProposal proposal(double startSec, double endSec) {
      return PerfectCutProposal(
        start: Duration(microseconds: (startSec * 1e6).round()),
        end: Duration(microseconds: (endSec * 1e6).round()),
        kind: PerfectCutKind.pause,
      );
    }

    test('overlapping ranges merge into one', () {
      // 2–5 and 4–7 overlap; 10–12 and 11.5–13 overlap:
      // two merged ranges stand.
      final merged = mergedRemovalRanges([
        proposal(2, 5),
        proposal(4, 7),
        proposal(10, 12),
        proposal(11.5, 13),
      ]);
      expect(merged, [gap(2, 7), gap(10, 13)]);
    });

    test('touching ranges merge, disjoint ranges stay apart', () {
      // 2–5 and 5–8 touch at 5: one range. 20–22 stands
      // apart, and the output is in window order even
      // though the input was not.
      final merged = mergedRemovalRanges([
        proposal(20, 22),
        proposal(5, 8),
        proposal(2, 5),
      ]);
      expect(merged, [gap(2, 8), gap(20, 22)]);
    });

    test('the removed total sums the merged ranges', () {
      // 2–7 (5s) and 10–13 (3s): 8 seconds altogether.
      final merged = mergedRemovalRanges([
        proposal(2, 5),
        proposal(4, 7),
        proposal(10, 13),
      ]);
      expect(removedDuration(merged), const Duration(seconds: 8));
    });
  });

  group('transcript segments in window', () {
    // A caption line by hand, in timeline seconds.
    CaptionLine line(
      double startSec,
      double endSec,
      String text, {
      List<CaptionWord>? words,
    }) {
      return CaptionLine(
        startSeconds: startSec,
        endSeconds: endSec,
        text: text,
        words: words,
      );
    }

    test('lines are re-based into the window, words riding', () {
      // The clip's window stands at 10–30s on the
      // timeline; a line at 12–15s becomes the segment
      // 2–5s, its word timings re-based with it.
      final segments = transcriptSegmentsInWindow(
        lines: [
          line(12, 15, 'hello brave world', words: const [
            CaptionWord(text: 'hello', startSeconds: 12, endSeconds: 13),
            CaptionWord(text: 'brave', startSeconds: 13, endSeconds: 14),
            CaptionWord(text: 'world', startSeconds: 14, endSeconds: 15),
          ]),
        ],
        windowStart: const Duration(seconds: 10),
        windowLength: const Duration(seconds: 20),
      );
      expect(segments, hasLength(1));
      final segment = segments.single;
      expect(segment.start, const Duration(seconds: 2));
      expect(segment.end, const Duration(seconds: 5));
      expect(segment.words, hasLength(3));
      expect(segment.words!.first.start, const Duration(seconds: 2));
      expect(segment.words!.last.end, const Duration(seconds: 5));
    });

    test('a line without timings stays a segment without them',
        () {
      // A hand-typed line: no word timings — the
      // segment carries none, and the checks read its
      // words through the proportional split.
      final segments = transcriptSegmentsInWindow(
        lines: [line(11, 14, 'typed by hand')],
        windowStart: const Duration(seconds: 10),
        windowLength: const Duration(seconds: 20),
      );
      expect(segments, hasLength(1));
      expect(segments.single.words, isNull);
      expect(
        timedWordsForSegment(segments.single).map((w) => w.word),
        ['typed', 'by', 'hand'],
      );
    });

    test('lines outside the window and blank lines are skipped',
        () {
      // One line before the window, one blank inside
      // it, one after it: no segments at all.
      final segments = transcriptSegmentsInWindow(
        lines: [
          line(2, 5, 'before the clip'),
          line(12, 14, '   '),
          line(40, 44, 'after the clip'),
        ],
        windowStart: const Duration(seconds: 10),
        windowLength: const Duration(seconds: 20),
      );
      expect(segments, isEmpty);
    });

    test('a line straddling the window start is pinned inside',
        () {
      // A line at 8–12s against a window starting at
      // 10s: the segment stands at 0–2s.
      final segments = transcriptSegmentsInWindow(
        lines: [line(8, 12, 'starts before')],
        windowStart: const Duration(seconds: 10),
        windowLength: const Duration(seconds: 20),
      );
      expect(segments, hasLength(1));
      expect(segments.single.start, Duration.zero);
      expect(segments.single.end, const Duration(seconds: 2));
    });
  });

  group('applyPerfectCuts (EditorState)', () {
    // A state holding ONE clip of [seconds], selected,
    // with an EMPTY undo history, so the tests can count
    // exactly the steps the apply spends (the
    // cutSilences tests' seed, mirrored).
    EditorState oneClipState({int seconds = 20, Clip? clip}) {
      final state = EditorState(
        initialProject: Project(clips: [
          clip ??
              Clip(
                id: 'clip-1',
                sourcePath: '/fake/a.mp4',
                fileName: 'a.mp4',
                sourceDuration: Duration(seconds: seconds),
                trimStart: Duration.zero,
                trimEnd: Duration(seconds: seconds),
              ),
        ]),
      );
      // The import flow's habit: the clip is selected.
      state.selectClip('clip-1');
      return state;
    }

    test('the ticked ranges land as ignored pieces in ONE undo '
        'step', () {
      final state = oneClipState();
      final clip = state.project.clips.single;
      // Two removals: 3–5s and 10–12s of the 20s window.
      final result = state.applyPerfectCuts(clip.id, [
        gap(3, 5),
        gap(10, 12),
      ]);
      expect(result.cut, 2);
      expect(result.tooSmall, 0);
      // Five pieces: sound / cut / sound / cut / sound.
      final pieces = state.project.clips;
      expect(pieces, hasLength(5));
      expect(
        [for (final piece in pieces) piece.ignored],
        [false, true, false, true, false],
      );
      expect(pieces[1].trimStart, const Duration(seconds: 3));
      expect(pieces[1].trimEnd, const Duration(seconds: 5));
      expect(pieces[3].trimStart, const Duration(seconds: 10));
      expect(pieces[3].trimEnd, const Duration(seconds: 12));
      // The first piece keeps the clip's id, and the
      // played total is the window minus both removals.
      expect(pieces[0].id, clip.id);
      expect(state.project.totalDuration, const Duration(seconds: 16));
      // ONE undo restores the single original clip — and
      // the history is then empty, proving the whole
      // apply was a single step.
      state.undo();
      expect(state.project.clips.length, 1);
      expect(state.project.clips.single.id, clip.id);
      expect(state.project.totalDuration, const Duration(seconds: 20));
      expect(state.canUndo, isFalse);
    });

    test('overlapping ranges cut their union, still one step',
        () {
      final state = oneClipState();
      final clip = state.project.clips.single;
      // 3–6 and 5–8 overlap: their union (3–8) is what
      // leaves the played total — 15s of the 20 remain.
      final result = state.applyPerfectCuts(clip.id, [
        gap(3, 6),
        gap(5, 8),
      ]);
      expect(result.cut, greaterThan(0));
      expect(state.project.totalDuration, const Duration(seconds: 15));
      // The ignored pieces together cover exactly 3–8s.
      final ignored = [
        for (final piece in state.project.clips)
          if (piece.ignored) piece,
      ];
      expect(ignored.first.trimStart, const Duration(seconds: 3));
      expect(ignored.last.trimEnd, const Duration(seconds: 8));
      // One undo restores the clip whole.
      state.undo();
      expect(state.project.clips.length, 1);
      expect(state.canUndo, isFalse);
    });

    test('a range stranding a sliver is skipped and counted', () {
      final state = oneClipState();
      final clip = state.project.clips.single;
      // Cutting 0.05–2s would strand a 50ms sound piece
      // at the window's start — under the 100ms floor.
      final result = state.applyPerfectCuts(clip.id, [
        gap(0.05, 2),
      ]);
      expect(result.cut, 0);
      expect(result.tooSmall, 1);
      // Untouched: one clip, no undo step spent.
      expect(state.project.clips.length, 1);
      expect(state.project.clips.single.ignored, isFalse);
      expect(state.canUndo, isFalse);
    });

    test('a frozen clip is refused outright', () {
      // The freeze stands after the moving window, where
      // the review's ranges do not reach: no cut, no
      // undo step (the cutSilences backstop, shared).
      final state = oneClipState(
        clip: const Clip(
          id: 'clip-1',
          sourcePath: '/fake/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: Duration(seconds: 20),
          trimStart: Duration.zero,
          trimEnd: Duration(seconds: 20),
          freezeDuration: Duration(seconds: 2),
        ),
      );
      final result = state.applyPerfectCuts('clip-1', [gap(3, 5)]);
      expect(result, (cut: 0, tooSmall: 0));
      expect(state.project.clips.length, 1);
      expect(state.canUndo, isFalse);
    });

    test('no ranges (or a missing clip) changes nothing', () {
      final state = oneClipState();
      final clip = state.project.clips.single;
      expect(state.applyPerfectCuts(clip.id, const []),
          (cut: 0, tooSmall: 0));
      expect(state.applyPerfectCuts('nope', [gap(1, 2)]),
          (cut: 0, tooSmall: 0));
      expect(state.project.clips.length, 1);
      expect(state.canUndo, isFalse);
    });
  });
}
