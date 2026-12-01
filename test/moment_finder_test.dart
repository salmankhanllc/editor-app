// moment_finder_test.dart — unit tests for the loudness
// scan (engine/moment_finder.dart): the log → series reading,
// the argument lists, and the pure peak picking.
//
// The parser tests feed it log text in ffmpeg's exact astats
// metadata format (the line shapes were verified against the
// real ffmpeg 8.1.2 while this feature was built — see the
// engine smoke test for the live end-to-end proof). The
// picking tests feed it hand-built series whose medians and
// peaks are known exactly, so every boundary the brief names
// — the +6 dB line, the 20-second merge, the clamps, the cap
// of ten — is on trial with exact numbers.

import 'package:editor/engine/moment_finder.dart';
import 'package:editor/models/loud_moment.dart';
import 'package:flutter_test/flutter_test.dart';

// Builds a series of [seconds] values at [base], with the
// given per-second peaks laid over it.
List<double> seriesOf(
  int seconds, {
  double base = -40,
  Map<int, double> peaks = const {},
}) {
  // The flat baseline, one value per second.
  final series = List<double>.filled(seconds, base);
  // Each named second takes its peak value.
  peaks.forEach((second, value) => series[second] = value);
  return series;
}

void main() {
  group('seriesFromLog (per-second pass)', () {
    // A log in ffmpeg's shape: banner noise around three
    // printed levels — an ordinary second, a digitally silent
    // second ("-inf"), and a loud second.
    const sample = '''
Input #0, mov,mp4,m4a,3gp,3g2,mj2, from 'clip.mp4':
  Duration: 00:00:03.00, start: 0.000000, bitrate: 500 kb/s
[Parsed_ametadata_3 @ 0x75f928002000] lavfi.astats.Overall.RMS_level=-40.5
[Parsed_ametadata_3 @ 0x75f928002000] lavfi.astats.Overall.RMS_level=-inf
[Parsed_ametadata_3 @ 0x75f928002000] lavfi.astats.Overall.RMS_level=-20.25
''';

    test('reads the levels in order, silence in its stored form',
        () {
      expect(
        seriesFromLog(sample, wholeWindow: false),
        [-40.5, MomentFinder.silenceDb, -20.25],
      );
    });

    test('a level above full scale is clamped to 0', () {
      // RMS can never pass 0 dB; a hand-fed log claiming so
      // must not carry the impossible value into the picker.
      const hot = '''
[Parsed_ametadata_3 @ 0x0] lavfi.astats.Overall.RMS_level=2.5
''';
      expect(seriesFromLog(hot, wholeWindow: false), [0.0]);
    });

    test('no printed levels throws with a plain reason', () {
      expect(
        () => seriesFromLog('ffmpeg version 8.1.2\n',
            wholeWindow: false),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('reported no levels'),
          ),
        ),
      );
    });
  });

  group('seriesFromLog (whole-window pass)', () {
    // A plain astats log: per-channel sections first, the
    // Overall section (its RMS level) LAST.
    const sample = '''
[Parsed_astats_0 @ 0x75f928002000] Channel: 1
[Parsed_astats_0 @ 0x75f928002000] RMS level dB: -20.0
[Parsed_astats_0 @ 0x75f928002000] Overall
[Parsed_astats_0 @ 0x75f928002000] RMS level dB: -33.25
''';

    test('the Overall section\u2019s level is the single value',
        () {
      expect(seriesFromLog(sample, wholeWindow: true), [-33.25]);
    });

    test('digital silence reads as the stored floor', () {
      const silent = '''
[Parsed_astats_0 @ 0x75f928002000] RMS level dB: -inf
''';
      expect(
        seriesFromLog(silent, wholeWindow: true),
        [MomentFinder.silenceDb],
      );
    });

    test('no RMS line throws with a plain reason', () {
      expect(
        () => seriesFromLog('ffmpeg version 8.1.2\n',
            wholeWindow: true),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('reported no level'),
          ),
        ),
      );
    });
  });

  group('the measurement command', () {
    test('windows the input and carries the one-second chain',
        () {
      final args = momentWindowArgs(
        '/videos/a.mp4',
        start: const Duration(seconds: 2),
        duration: const Duration(seconds: 60),
      );
      // The window is read the builder's way: -ss/-t before -i.
      expect(
        args.sublist(0, 6),
        ['-ss', '2.000', '-t', '60.000', '-i', '/videos/a.mp4'],
      );
      // No picture, the per-second chain, and the null muxer
      // (the log is the product).
      expect(args, contains('-vn'));
      expect(
        args,
        contains(
          'aresample=48000,asetnsamples=n=48000:p=0'
          ',astats=metadata=1:reset=1'
          ',ametadata=mode=print:key=lavfi.astats.Overall.RMS_level',
        ),
      );
      expect(args.sublist(args.length - 3), ['-f', 'null', '-']);
    });

    test('a sub-second window takes the plain astats pass', () {
      final args = momentWholeArgs(
        '/videos/a.mp4',
        start: Duration.zero,
        duration: const Duration(milliseconds: 400),
      );
      // One plain astats, no framing chain.
      expect(args, contains('astats'));
      expect(args.join(' '), isNot(contains('asetnsamples')));
    });

    test('the whole-window line sits exactly at one second', () {
      expect(
        momentWholeWindow(const Duration(milliseconds: 999)),
        isTrue,
      );
      expect(momentWholeWindow(const Duration(seconds: 1)), isFalse);
      expect(momentWholeWindow(Duration.zero), isTrue);
    });

    test('the interface constants are the printed vocabulary',
        () {
      expect(MomentFinder.thresholdDb, 6);
      expect(MomentFinder.mergeGap, const Duration(seconds: 20));
      expect(MomentFinder.beforePeak, const Duration(seconds: 3));
      expect(MomentFinder.afterPeak, const Duration(seconds: 27));
      expect(MomentFinder.maxMoments, 10);
    });
  });

  group('findLoudMoments', () {
    test('an empty series finds nothing', () {
      expect(
        findLoudMoments(const [], window: const Duration(seconds: 60)),
        isEmpty,
      );
    });

    test('a flat series finds nothing — no second stands above '
        'the usual loudness', () {
      expect(
        findLoudMoments(
          seriesOf(30),
          window: const Duration(seconds: 30),
        ),
        isEmpty,
      );
    });

    test('a digitally silent series finds nothing', () {
      expect(
        findLoudMoments(
          seriesOf(30, base: MomentFinder.silenceDb),
          window: const Duration(seconds: 30),
        ),
        isEmpty,
      );
    });

    test('a clip loud throughout finds nothing — its loudness '
        'IS its usual loudness', () {
      // Fifty loud seconds and ten quiet ones: the median sits
      // up at the loud level, so no second clears the line.
      final series = seriesOf(60, base: -10);
      for (var i = 0; i < 10; i++) {
        series[i] = -40;
      }
      expect(
        findLoudMoments(series, window: const Duration(seconds: 60)),
        isEmpty,
      );
    });

    test('one clear peak becomes one 30-second moment around it',
        () {
      final moments = findLoudMoments(
        seriesOf(60, peaks: {20: -10}),
        window: const Duration(seconds: 60),
      );
      expect(moments, [
        const LoudMoment(
          start: Duration(seconds: 17),
          end: Duration(seconds: 47),
          peakDb: -10,
          louderDb: 30,
        ),
      ]);
    });

    test('the threshold edge: exactly +6 dB counts, +5.5 does '
        'not', () {
      // The peak at exactly the printed line over the median.
      expect(
        findLoudMoments(
          seriesOf(60, peaks: {20: -34}),
          window: const Duration(seconds: 60),
        ),
        hasLength(1),
      );
      // Half a dB under the line: honestly nothing.
      expect(
        findLoudMoments(
          seriesOf(60, peaks: {20: -34.5}),
          window: const Duration(seconds: 60),
        ),
        isEmpty,
      );
    });

    test('peaks 15 seconds apart merge into one moment around '
        'the stronger', () {
      final moments = findLoudMoments(
        seriesOf(90, peaks: {10: -10, 25: -12}),
        window: const Duration(seconds: 90),
      );
      expect(moments, [
        const LoudMoment(
          start: Duration(seconds: 7),
          end: Duration(seconds: 37),
          peakDb: -10,
          louderDb: 30,
        ),
      ]);
    });

    test('peaks 19 seconds apart still merge; exactly 20 stay '
        'separate', () {
      // 19 apart: one moment.
      expect(
        findLoudMoments(
          seriesOf(90, peaks: {10: -10, 29: -12}),
          window: const Duration(seconds: 90),
        ),
        hasLength(1),
      );
      // Exactly the merge gap apart: two moments, strongest
      // first.
      final two = findLoudMoments(
        seriesOf(90, peaks: {10: -10, 30: -12}),
        window: const Duration(seconds: 90),
      );
      expect(two, [
        const LoudMoment(
          start: Duration(seconds: 7),
          end: Duration(seconds: 37),
          peakDb: -10,
          louderDb: 30,
        ),
        const LoudMoment(
          start: Duration(seconds: 27),
          end: Duration(seconds: 57),
          peakDb: -12,
          louderDb: 28,
        ),
      ]);
    });

    test('a loud plateau is one moment around its loudest '
        'second', () {
      final moments = findLoudMoments(
        seriesOf(60, peaks: {10: -11, 11: -10, 12: -8, 13: -10}),
        window: const Duration(seconds: 60),
      );
      expect(moments, [
        const LoudMoment(
          start: Duration(seconds: 9),
          end: Duration(seconds: 39),
          peakDb: -8,
          louderDb: 32,
        ),
      ]);
    });

    test('a peak near the start clamps the moment to the '
        'window\u2019s start', () {
      final moments = findLoudMoments(
        seriesOf(60, peaks: {1: -10}),
        window: const Duration(seconds: 60),
      );
      expect(moments.single.start, Duration.zero);
      expect(moments.single.end, const Duration(seconds: 28));
    });

    test('a peak near the end clamps the moment to the '
        'window\u2019s end', () {
      final moments = findLoudMoments(
        seriesOf(40, peaks: {38: -10}),
        window: const Duration(seconds: 40),
      );
      expect(moments.single.start, const Duration(seconds: 35));
      expect(moments.single.end, const Duration(seconds: 40));
    });

    test('the clamp honours a fractional window end', () {
      // A 10.5-second window: ten measured seconds, and the
      // last moment ends at the true end, not the last whole
      // second.
      final moments = findLoudMoments(
        seriesOf(10, peaks: {9: -10}),
        window: const Duration(milliseconds: 10500),
      );
      expect(moments.single.start, const Duration(seconds: 6));
      expect(
        moments.single.end,
        const Duration(milliseconds: 10500),
      );
    });

    test('an even-length series takes the averaged median', () {
      // [-40, -40, -20, -20]: the median is -30, so the loud
      // pair stands +10 over it and forms one moment clamped
      // to the whole 4-second window.
      final moments = findLoudMoments(
        const [-40, -40, -20, -20],
        window: const Duration(seconds: 4),
      );
      expect(moments, [
        const LoudMoment(
          start: Duration.zero,
          end: Duration(seconds: 4),
          peakDb: -20,
          louderDb: 10,
        ),
      ]);
    });

    test('twelve peaks keep the ten strongest, strongest first',
        () {
      // Twelve peaks thirty seconds apart (never merging),
      // with heights from +12 to +40 over the -50 baseline.
      final peaks = <int, double>{
        0: -38, // +12 — dropped by the cap
        30: -10, // +40 — the strongest
        60: -35, // +15 — dropped by the cap
        90: -15, // +35
        120: -32, // +18 — the weakest kept
        150: -12, // +38
        180: -30, // +20
        210: -17, // +33
        240: -28, // +22
        270: -14, // +36
        300: -25, // +25
        330: -20, // +30
      };
      final moments = findLoudMoments(
        seriesOf(400, base: -50, peaks: peaks),
        window: const Duration(seconds: 400),
      );
      // Ten stand, in descending height order.
      expect(moments, hasLength(MomentFinder.maxMoments));
      expect(
        [for (final m in moments) m.louderDb],
        [40, 38, 36, 35, 33, 30, 25, 22, 20, 18],
      );
      // The strongest moment is the second-30 peak's window.
      expect(moments.first.start, const Duration(seconds: 27));
      expect(moments.first.end, const Duration(seconds: 57));
    });
  });
}
