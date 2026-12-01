// silence_finder_test.dart — unit tests for the silence scan's log
// parser and argument list (engine/silence_finder.dart).
//
// The parser tests feed it log text in ffmpeg's exact silencedetect
// format (the line shapes below were verified against the real
// ffmpeg 8.1.2 while this feature was built — see the engine smoke
// test for the live end-to-end proof). The sample deliberately
// includes one silence shorter than the 0.5s minimum: the real
// command asks the filter itself for that minimum, so such a line
// should never arrive — the parser's own drop rule is the second
// line of defence, and it is what is on trial here.

import 'package:editor/engine/silence_finder.dart';
import 'package:editor/models/silence_range.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseSilenceDetectOutput', () {
    // A log in ffmpeg's shape: banner noise around three detector
    // events — a 1.6s silence, a 0.3s dip (below the minimum), and
    // a silence that runs past the window's end.
    const sample = '''
Input #0, mov,mp4,m4a,3gp,3g2,mj2, from 'clip.mp4':
  Duration: 00:00:06.00, start: 0.000000, bitrate: 500 kb/s
[Parsed_silencedetect_0 @ 0x75f928002000] silence_start: 1.0
[Parsed_silencedetect_0 @ 0x75f928002000] silence_end: 2.6 | silence_duration: 1.6
[Parsed_silencedetect_0 @ 0x75f928002000] silence_start: 3.0
[Parsed_silencedetect_0 @ 0x75f928002000] silence_end: 3.3 | silence_duration: 0.3
[Parsed_silencedetect_0 @ 0x75f928002000] silence_start: 5.0
[Parsed_silencedetect_0 @ 0x75f928002000] silence_end: 7.5 | silence_duration: 2.5
''';

    test('keeps real silences, drops the sub-minimum one, clamps to '
        'the window', () {
      final ranges = parseSilenceDetectOutput(
        sample,
        window: const Duration(seconds: 6),
      );
      expect(ranges, [
        const SilenceRange(
          start: Duration(seconds: 1),
          end: Duration(milliseconds: 2600),
        ),
        // 5.0–7.5 clamped to the window's end: 5.0–6.0.
        const SilenceRange(
          start: Duration(seconds: 5),
          end: Duration(seconds: 6),
        ),
      ]);
    });

    test('a silence still open at the log\'s end closes at the '
        'window\'s end', () {
      // Some builds print no silence_end for a silence that runs
      // out of the analysed window.
      const dangling = '''
[Parsed_silencedetect_0 @ 0x75f928002000] silence_start: 4.5
''';
      final ranges = parseSilenceDetectOutput(
        dangling,
        window: const Duration(seconds: 6),
      );
      expect(ranges, [
        const SilenceRange(
          start: Duration(milliseconds: 4500),
          end: Duration(seconds: 6),
        ),
      ]);
    });

    test('fractional seconds land as exact microseconds', () {
      // The real detector's own numbers (a 440 Hz tone silenced
      // between 2.0s and 3.5s, AAC edge smear included).
      const real = '''
[Parsed_silencedetect_0 @ 0x79cb64002000] silence_start: 2.020136
[Parsed_silencedetect_0 @ 0x79cb64002000] silence_end: 3.506213 | silence_duration: 1.486077
''';
      final ranges = parseSilenceDetectOutput(
        real,
        window: const Duration(seconds: 6),
      );
      expect(ranges, [
        const SilenceRange(
          start: Duration(microseconds: 2020136),
          end: Duration(microseconds: 3506213),
        ),
      ]);
    });

    test('no detector lines means no silences', () {
      expect(
        parseSilenceDetectOutput(
          'ffmpeg version 8.1.2\nframe=  180 fps= 60\n',
          window: const Duration(seconds: 6),
        ),
        isEmpty,
      );
      expect(
        parseSilenceDetectOutput(
          '',
          window: const Duration(seconds: 6),
        ),
        isEmpty,
      );
    });

    test('a silence shorter than the minimum after clamping is '
        'dropped', () {
      // Starts inside the window but only 0.2s of it survives the
      // clamp to the window's end.
      const tail = '''
[Parsed_silencedetect_0 @ 0x75f928002000] silence_start: 5.8
[Parsed_silencedetect_0 @ 0x75f928002000] silence_end: 9.0 | silence_duration: 3.2
''';
      expect(
        parseSilenceDetectOutput(
          tail,
          window: const Duration(seconds: 6),
        ),
        isEmpty,
      );
    });
  });

  group('the detection command', () {
    test('windows the input and carries the -35 dB / 0.5s '
        'vocabulary', () {
      final args = silenceDetectArgs(
        '/videos/a.mp4',
        start: const Duration(seconds: 2),
        duration: const Duration(seconds: 6),
      );
      // The window is read the builder's way: -ss/-t before -i.
      expect(
        args.sublist(0, 6),
        ['-ss', '2.000', '-t', '6.000', '-i', '/videos/a.mp4'],
      );
      // No picture, the detector with the printed vocabulary, and
      // the null muxer (the log is the product).
      expect(args, contains('-vn'));
      expect(args, contains('silencedetect=noise=-35dB:d=0.5'));
      expect(args.sublist(args.length - 3), ['-f', 'null', '-']);
    });

    test('the interface constants are the printed vocabulary', () {
      expect(SilenceFinder.thresholdDb, -35);
      expect(SilenceFinder.minSilence, const Duration(milliseconds: 500));
    });
  });
}
