// direct_clip_moments_test.dart — WAVE 80: the Direct
// Clips moment finder's pure checks.
//
// Drives engine/direct_clip_moments.dart with hand-built
// evidence — a per-second loudness series and timed
// speech segments — and proves the finder's whole rule:
// peaks clear the Loud Moments line over the video's
// median, nearby peaks merge into one moment, windows
// shape around the peak and snap to speech boundaries,
// lengths hold to the 15–60 second band (pulling back
// to a sentence end when one stands inside the cap),
// speech lifts a moment's score over the same loudness
// wordless, titles come from the moment's own words
// only, and the pick keeps its minimum gap.

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_moments.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:flutter_test/flutter_test.dart';

// A loudness series of [seconds] seconds at [baseDb],
// with [bursts] (startSecond → dB) painted over it.
List<double> series(int seconds, double baseDb, Map<int, double> bursts) {
  // The flat series.
  final values = List<double>.filled(seconds, baseDb);
  // Each burst painted at its second.
  bursts.forEach((second, db) {
    values[second] = db;
  });
  return values;
}

// A heard segment with explicit word timings: [words]
// spread evenly over [startSec]–[endSec].
RecognizedSegment seg(
  List<String> words,
  double startSec,
  double endSec,
) {
  // The segment's span and each word's even share of it.
  final startUs = (startSec * 1e6).round();
  final endUs = (endSec * 1e6).round();
  final step = (endUs - startUs) ~/ words.length;
  return RecognizedSegment(
    text: words.join(' '),
    start: Duration(microseconds: startUs),
    end: Duration(microseconds: endUs),
    words: [
      for (var i = 0; i < words.length; i++)
        RecognizedWord(
          word: words[i],
          start: Duration(microseconds: startUs + step * i),
          end: Duration(microseconds: startUs + step * (i + 1)),
        ),
    ],
  );
}

// A bare moment for the pick tests: only its window and
// score matter there.
ClipMoment bareMoment(double startSec, double endSec, int score) {
  return ClipMoment(
    start: Duration(seconds: startSec.round()),
    end: Duration(seconds: endSec.round()),
    peakAt: Duration(seconds: ((startSec + endSec) / 2).round()),
    peakDb: -10,
    louderDb: 20,
    score: score,
    segments: const [],
    title: '',
  );
}

void main() {
  group('findClipMoments', () {
    test('a loud burst with speech becomes one scored moment', () {
      // 120 quiet seconds at -30 dB, a five-second shout
      // at -10 dB from second 50, and speech throughout.
      final values = series(120, -30, {
        for (var s = 50; s <= 54; s++) s: -10,
      });
      final segments = [
        seg(['the', 'crowd', 'goes', 'wild', 'tonight'], 38, 46),
        seg(['we', 'scored', 'the', 'winning', 'goal', 'at', 'last'],
            47, 58),
        seg(['and', 'nobody', 'can', 'believe', 'it', 'happened'],
            59, 68),
      ];
      final moments = findClipMoments(
        seriesDb: values,
        segments: segments,
        duration: const Duration(seconds: 120),
      );
      // One moment, shaped around the peak.
      expect(moments, hasLength(1));
      final moment = moments.single;
      // The peak: the burst's first loudest second, at
      // its middle.
      expect(moment.peakAt, const Duration(milliseconds: 50500));
      expect(moment.peakDb, -10);
      expect(moment.louderDb, 20);
      // The window: the start snapped back to the first
      // sentence's start (40 stood inside 38–46), the
      // end unsnapped (70 stands in no sentence).
      expect(moment.start, const Duration(seconds: 38));
      expect(moment.end, const Duration(seconds: 70));
      // The length sits inside the band.
      expect(moment.length, const Duration(seconds: 32));
      // The score: full loudness marks (20 dB over the
      // median, past the 15 dB full line) and 18 words
      // over 32 seconds of speech.
      expect(moment.score, 65);
      expect(moment.hasSpeech, isTrue);
      // The title: the peak sentence's own first six
      // words, nothing invented.
      expect(moment.title, 'we scored the winning goal at');
    });

    test('the same loudness without speech scores lower, titleless', () {
      // The identical series, no speech heard at all.
      final values = series(120, -30, {
        for (var s = 50; s <= 54; s++) s: -10,
      });
      final moments = findClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 120),
      );
      expect(moments, hasLength(1));
      final moment = moments.single;
      // The plain window shape (no snapping without
      // speech): ten before the peak, twenty after.
      expect(moment.start, const Duration(seconds: 40));
      expect(moment.end, const Duration(seconds: 70));
      // Loudness alone, cut down: 40% of full marks.
      expect(moment.score, 40);
      expect(moment.hasSpeech, isFalse);
      // No words: no title, ever.
      expect(moment.title, '');
    });

    test('a quiet video proposes nothing', () {
      // Nothing stands 6 dB over the median anywhere.
      final values = series(60, -30, {20: -26, 40: -25});
      final moments = findClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 60),
      );
      expect(moments, isEmpty);
    });

    test('nearby peaks merge; far peaks stay separate moments', () {
      // Bursts at 50 and 65 (inside the 20-second merge
      // gap) are one shouting spell; the burst at 110 is
      // its own moment.
      final values = series(180, -30, {50: -10, 65: -12, 110: -10});
      final moments = findClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 180),
      );
      expect(moments, hasLength(2));
      // The merged moment peaks at its loudest second.
      final merged =
          moments.firstWhere((m) => m.peakAt.inSeconds == 50);
      expect(merged.peakDb, -10);
      // Ranked: the two full-height wordless peaks tie,
      // the earlier one first.
      expect(moments.first.peakAt, const Duration(milliseconds: 50500));
    });

    test('an over-long shaped window pulls back to a sentence end', () {
      // Sentences: a long one ends at 58s; a very long
      // one runs 59–250. The peak stands at 50 (inside
      // the 41–58 sentence): the start snaps to 0 (the
      // first sentence covers 35), the end snaps to 250
      // (the long sentence covers 65) — 250 seconds is
      // far over the cap, so the end pulls back to the
      // LARGEST sentence end inside the cap: 58.
      final values = series(300, -30, {
        for (var s = 45; s <= 55; s++) s: -10,
      });
      final segments = [
        seg(['one', 'two', 'three', 'four'], 0, 40),
        seg(['five', 'six', 'seven', 'eight'], 41, 58),
        seg(['nine', 'ten', 'eleven', 'twelve'], 59, 250),
      ];
      final moments = findClipMoments(
        seriesDb: values,
        segments: segments,
        duration: const Duration(seconds: 300),
      );
      expect(moments, hasLength(1));
      final moment = moments.single;
      expect(moment.start, Duration.zero);
      expect(moment.end, const Duration(seconds: 58));
      expect(moment.length.inSeconds, lessThanOrEqualTo(60));
    });

    test('an over-long window with no sentence end inside caps plainly',
        () {
      // One unbroken sentence 0–250: the shaped window
      // snaps to 0–250 and the cap is a plain 60 seconds.
      final values = series(300, -30, {
        for (var s = 95; s <= 105; s++) s: -10,
      });
      final segments = [
        seg(['a', 'very', 'long', 'sentence', 'indeed'], 0, 250),
      ];
      final moments = findClipMoments(
        seriesDb: values,
        segments: segments,
        duration: const Duration(seconds: 300),
      );
      expect(moments, hasLength(1));
      expect(moments.single.start, Duration.zero);
      expect(moments.single.end, const Duration(seconds: 60));
    });

    test('a moment at the end of a short video grows to the floor', () {
      // A 20-second video, its burst at second 18: the
      // plain shape (8–20) is under the 15-second floor,
      // so the window grows backwards to 5–20.
      final values = series(20, -30, {18: -10});
      final moments = findClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 20),
      );
      expect(moments, hasLength(1));
      expect(moments.single.start, const Duration(seconds: 5));
      expect(moments.single.end, const Duration(seconds: 20));
      expect(moments.single.length, const Duration(seconds: 15));
    });

    test('stronger moments rank first', () {
      // A spoken shout at 50 outranks a louder-but-later
      // wordless crash at 150: speech beats raw volume.
      final values = series(200, -30, {
        for (var s = 50; s <= 54; s++) s: -14,
        for (var s = 150; s <= 154; s++) s: -5,
      });
      final segments = [
        seg(['we', 'did', 'it', 'we', 'really', 'did', 'it'], 40, 70),
      ];
      final moments = findClipMoments(
        seriesDb: values,
        segments: segments,
        duration: const Duration(seconds: 200),
      );
      expect(moments, hasLength(2));
      // The spoken moment (16 dB over, with words) beats
      // the wordless one (25 dB over, capped at 40% of
      // its loudness marks = 40).
      expect(moments.first.peakAt, const Duration(milliseconds: 50500));
      expect(moments.last.score, 40);
      expect(moments.first.score, greaterThan(moments.last.score));
    });
  });

  group('searchClipMoments (the tiered search, wave 81)', () {
    test('Tier 1 wins when it has candidates', () {
      // The standing shout: 20 dB over the median clears
      // the 6 dB line, so the fallback never engages.
      final values = series(120, -30, {
        for (var s = 50; s <= 54; s++) s: -10,
      });
      final search = searchClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 120),
      );
      expect(search.usedTier2, isFalse);
      expect(search.moments, hasLength(1));
      // The very list Tier 1 alone gives.
      expect(
        search.moments,
        findClipMoments(
          seriesDb: values,
          segments: const [],
          duration: const Duration(seconds: 120),
        ),
      );
    });

    test('Tier 2 engages on a modest video Tier 1 finds empty', () {
      // The real-phone shape: bursts only +3 dB over the
      // median — under the 6 dB line, over Tier 2's
      // floor, and the series' loudest parts.
      final values = series(120, -30, {
        for (var s = 50; s <= 54; s++) s: -27,
      });
      // Tier 1 alone honestly finds nothing here.
      expect(
        findClipMoments(
          seriesDb: values,
          segments: const [],
          duration: const Duration(seconds: 120),
        ),
        isEmpty,
      );
      final search = searchClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 120),
      );
      expect(search.usedTier2, isTrue);
      expect(search.moments, hasLength(1));
      final moment = search.moments.single;
      // Shaped exactly like a Tier 1 moment: the peak at
      // the burst's first second, ten before, twenty
      // after.
      expect(moment.peakAt, const Duration(milliseconds: 50500));
      expect(moment.start, const Duration(seconds: 40));
      expect(moment.end, const Duration(seconds: 70));
      expect(moment.louderDb, 3);
      // The score keeps the shared rule: wordless, 40%
      // of loudness marks for 3 of the full 15 dB.
      expect(moment.score, 8);
    });

    test('Tier 2 speech scoring and titles work unchanged', () {
      // The modest burst, with words over its window:
      // the combined score and the spoken-words title
      // are Tier 1's own machinery.
      final values = series(120, -30, {
        for (var s = 50; s <= 54; s++) s: -27,
      });
      final segments = [
        seg(['we', 'scored', 'the', 'winning', 'goal'], 47, 58),
      ];
      final search = searchClipMoments(
        seriesDb: values,
        segments: segments,
        duration: const Duration(seconds: 120),
      );
      expect(search.usedTier2, isTrue);
      final moment = search.moments.single;
      expect(moment.hasSpeech, isTrue);
      expect(moment.title, 'we scored the winning goal');
      // 100 × (0.55 × 3/15 + 0.45 × (5 words / 30 s) /
      // 2.5) = 14 — over the wordless 8 for the same
      // loudness.
      expect(moment.score, 14);
    });

    test('Tier 2 percentile gate: a crowded middle band is skipped',
        () {
      // 100 seconds: 60 at -30, 25 at -27 (+3), 15 at
      // -25 (+5). Nothing clears Tier 1's 6 dB. The 90th
      // percentile lands ON -25 (the top band fills the
      // top ranks), so only the -25 seconds are
      // candidates — the +3 band, though over the floor,
      // is not among the video's loudest parts.
      final values = series(100, -30, {
        for (var s = 10; s <= 34; s++) s: -27,
        for (var s = 60; s <= 74; s++) s: -25,
      });
      final search = searchClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 100),
      );
      expect(search.usedTier2, isTrue);
      expect(search.moments, hasLength(1));
      expect(
        search.moments.single.peakAt.inSeconds,
        inInclusiveRange(60, 74),
      );
    });

    test('Tier 2 percentile line adapts when the top band is gone',
        () {
      // The same shape without the -25 band: 85 at -30,
      // 15 at -27. Now the 90th percentile lands on -27
      // itself, and the +3 bursts are the loudest parts.
      final values = series(100, -30, {
        for (var s = 40; s <= 54; s++) s: -27,
      });
      final search = searchClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 100),
      );
      expect(search.usedTier2, isTrue);
      expect(search.moments, hasLength(1));
      expect(
        search.moments.single.peakAt.inSeconds,
        inInclusiveRange(40, 54),
      );
    });

    test('Tier 2 floor gate: +1 dB peaks are not moments', () {
      // Peaks a single dB over the median are the
      // video's ordinary wobble, not its loudest parts
      // in any honest sense: both tiers answer empty.
      final values = series(200, -30, {
        for (var s = 100; s <= 109; s++) s: -29,
      });
      final search = searchClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 200),
      );
      expect(search.moments, isEmpty);
      expect(search.usedTier2, isFalse);
    });

    test('Tier 2 takes local peaks only, not the ramp into them', () {
      // A ramp -28, -26, -28 at seconds 50–52: the -28s
      // clear the percentile and the floor, but each
      // has a louder neighbour — only the peak second
      // is a candidate.
      final values = series(120, -30, {50: -28, 51: -26, 52: -28});
      final search = searchClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 120),
      );
      expect(search.usedTier2, isTrue);
      expect(search.moments, hasLength(1));
      expect(
        search.moments.single.peakAt,
        const Duration(milliseconds: 51500),
      );
    });

    test('Tier 2 groups nearby peaks and splits far ones, like Tier 1',
        () {
      // Bursts ten seconds apart merge into one spell;
      // a burst fifty seconds later is its own moment —
      // the shared merge gap at work.
      final values = series(180, -30, {
        for (var s = 50; s <= 52; s++) s: -27,
        for (var s = 62; s <= 64; s++) s: -27,
        for (var s = 120; s <= 122; s++) s: -27,
      });
      final search = searchClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 180),
      );
      expect(search.usedTier2, isTrue);
      expect(search.moments, hasLength(2));
    });

    test('a truly flat video answers empty from both tiers', () {
      // No second stands even 2 dB over the middle: the
      // honest empty answer, flagged as neither tier's.
      final values = series(120, -30, const {});
      final search = searchClipMoments(
        seriesDb: values,
        segments: const [],
        duration: const Duration(seconds: 120),
      );
      expect(search.moments, isEmpty);
      expect(search.usedTier2, isFalse);
    });
  });

  group('segmentsInWindow', () {
    test('keeps words by the side their start stands on', () {
      // One segment, words at 10, 12, 14, 16, 18; the
      // window 13–17 keeps the words STARTING inside it
      // (14 and 16) — the word starting at 12 belongs to
      // the moment before, though it ends inside.
      final segment = seg(['a', 'b', 'c', 'd', 'e'], 10, 20);
      final kept = segmentsInWindow(
        [segment],
        const Duration(seconds: 13),
        const Duration(seconds: 17),
      );
      expect(kept, hasLength(1));
      expect(kept.single.text, 'c d');
      expect(kept.single.start, const Duration(seconds: 14));
      expect(kept.single.end, const Duration(seconds: 18));
    });

    test('a segment with no word inside contributes nothing', () {
      final segment = seg(['a', 'b'], 10, 20);
      final kept = segmentsInWindow(
        [segment],
        const Duration(seconds: 30),
        const Duration(seconds: 40),
      );
      expect(kept, isEmpty);
    });
  });

  group('titleForMoment', () {
    test('starts at the sentence after the peak when the peak is a pause',
        () {
      // The peak at 30s stands between the sentences:
      // the hook comes from the next sentence's words.
      final window = [
        seg(['before', 'the', 'pause'], 10, 20),
        seg(['after', 'the', 'pause', 'we', 'go', 'on', 'now'], 40, 55),
      ];
      expect(
        titleForMoment(window, const Duration(seconds: 30)),
        'after the pause we go on',
      );
    });

    test('runs into the next sentence when the first runs out', () {
      // The peak sentence holds two words; the hook
      // continues into the following sentence up to six.
      final window = [
        seg(['watch', 'this'], 10, 14),
        seg(['it', 'is', 'the', 'big', 'one', 'today'], 15, 30),
      ];
      expect(
        titleForMoment(window, const Duration(seconds: 12)),
        'watch this it is the big',
      );
    });

    test('no words, no title', () {
      expect(titleForMoment(const [], const Duration(seconds: 5)), '');
    });
  });

  group('pickTopMoments', () {
    test('skips a moment standing too close to a picked one', () {
      // A (0–30) picked; B (20–50) overlaps A's widened
      // window and is skipped however strong; C stands
      // clear and is picked.
      final a = bareMoment(0, 30, 90);
      final b = bareMoment(20, 50, 95);
      final c = bareMoment(100, 130, 70);
      // In ranked order the pick walks the list as
      // given: B first (95), then A is too close to B
      // and is skipped, then C stands clear.
      expect(pickTopMoments([b, a, c], 3), [b, c]);
      expect(pickTopMoments([a, b, c], 3), [a, c]);
    });

    test('a moment exactly one gap clear is picked', () {
      // B starts 5 seconds (the gap) after A ends: its
      // widened start touches A's end but does not cross
      // it — picked.
      final a = bareMoment(0, 30, 90);
      final b = bareMoment(35, 65, 80);
      expect(pickTopMoments([a, b], 3), [a, b]);
    });

    test('the count is a hard cap', () {
      final moments = [
        bareMoment(0, 30, 90),
        bareMoment(100, 130, 80),
        bareMoment(200, 230, 70),
      ];
      expect(pickTopMoments(moments, 2), hasLength(2));
      expect(pickTopMoments(moments, 0), isEmpty);
    });
  });
}
