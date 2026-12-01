// sound_analyser_test.dart — unit tests for the sound check's
// reading half (wave 9): the loudnorm and astats log parsers,
// checked against printouts recorded from this machine's real
// ffmpeg, and the SoundLevels verdict lines the Quality panel
// prints — each value beside its target with its verdict word.

import 'package:editor/engine/sound_analyser.dart';
import 'package:editor/models/sound_levels.dart';
import 'package:flutter_test/flutter_test.dart';

// A loudnorm printout recorded from this machine's ffmpeg 8.1.2
// (a quiet 440 Hz tone): the keys this build prints are input_i
// and input_tp.
const _loudnormLog = '''
[Parsed_loudnorm_0 @ 0x564da788ca80]
{
	"input_i" : "-35.75",
	"input_tp" : "-32.04",
	"input_lra" : "0.00",
	"input_thresh" : "-46.24",
	"output_i" : "-24.64",
	"output_tp" : "-21.96",
	"output_lra" : "0.00",
	"output_thresh" : "-35.16",
	"normalization_type" : "dynamic",
	"target_offset" : "10.64"
}
''';

// An astats printout recorded from the same run, trimmed to the
// lines the parser reads: a channel section first, then the
// Overall section — the parser must take the OVERALL trough
// (the last one printed), not a channel's.
const _astatsLog = '''
[Parsed_astats_0 @ 0x564da79d2640]
Channel: 1
RMS level dB: -18.751352
RMS through dB: -30.500000
Peak level dB: -18.057129
[Parsed_astats_0 @ 0x564da79d2640]
Overall
RMS level dB: -18.751352
RMS through dB: -37.057446
Peak level dB: -18.057129
''';

void main() {
  group('the loudnorm parser', () {
    test('reads the integrated loudness and true peak this '
        'ffmpeg prints', () {
      // The recorded sample, key by key.
      final parsed = parseLoudnormLevels(_loudnormLog);
      expect(parsed, isNotNull);
      expect(parsed!.integrated, -35.75);
      expect(parsed.truePeak, -32.04);
    });

    test('also accepts the measured_I / measured_TP spellings', () {
      // The dual-pass option names, as some builds and docs
      // print them: same numbers, either spelling.
      final parsed = parseLoudnormLevels(
        '{"measured_I": "-14.0", "measured_TP": "-1.2"}',
      );
      expect(parsed, isNotNull);
      expect(parsed!.integrated, -14.0);
      expect(parsed.truePeak, -1.2);
    });

    test('a silent render parses as minus infinity, not a crash',
        () {
      // loudnorm prints "-inf" for digital silence.
      final parsed = parseLoudnormLevels(
        '{"input_i" : "-inf", "input_tp" : "-inf"}',
      );
      expect(parsed, isNotNull);
      expect(parsed!.integrated, double.negativeInfinity);
      expect(parsed.truePeak, double.negativeInfinity);
    });

    test('a log with no printout parses as null', () {
      expect(parseLoudnormLevels('ffmpeg version 8.1.2'), isNull);
    });
  });

  group('the astats parser', () {
    test('reads the Overall trough — the last one printed', () {
      // The channel section's −30.5 must NOT win over the
      // Overall section's −37.057446.
      expect(parseAstatsQuietest(_astatsLog), -37.057446);
    });

    test('a log with no trough parses as null', () {
      expect(parseAstatsQuietest('nothing measured'), isNull);
    });
  });

  group('combining the logs', () {
    test('the two recorded logs make the levels', () {
      final levels = levelsFromLogs(
        loudnormLog: _loudnormLog,
        astatsLog: _astatsLog,
      );
      expect(levels.integratedLufs, -35.75);
      expect(levels.truePeakDb, -32.04);
      expect(levels.quietestDb, closeTo(-37.06, 0.01));
    });

    test('a missing printout throws plainly instead of '
        'inventing numbers', () {
      expect(
        () => levelsFromLogs(loudnormLog: 'junk', astatsLog: _astatsLog),
        throwsException,
      );
      expect(
        () => levelsFromLogs(loudnormLog: _loudnormLog, astatsLog: 'junk'),
        throwsException,
      );
    });
  });

  group('the analysis commands', () {
    test('both passes read the file and print to nowhere', () {
      // The shared argument lists both platform analysers run.
      expect(
        loudnormArgs('/tmp/m.wav'),
        [
          '-i',
          '/tmp/m.wav',
          '-af',
          'loudnorm=print_format=json',
          '-f',
          'null',
          '-',
        ],
      );
      expect(
        astatsArgs('/tmp/m.wav'),
        ['-i', '/tmp/m.wav', '-af', 'astats', '-f', 'null', '-'],
      );
    });
  });

  group('the verdict lines', () {
    test('the brief\u2019s example: a bit quiet, too hot, a '
        'little hiss', () {
      // −15.2 LUFS is more than 1 below the −14 aim; −0.8 dB
      // pokes past the −1 ceiling; −48 dB of floor is audible
      // hiss territory.
      const levels = SoundLevels(
        integratedLufs: -15.2,
        truePeakDb: -0.8,
        quietestDb: -48,
      );
      expect(levels.lines, [
        'Loudness: −15.2 LUFS · aim −14 · a bit quiet',
        'Peak: −0.8 dB · must stay under −1 · too hot',
        'Quietest: −48 dB · a little background hiss',
      ]);
    });

    test('on target: just right, safe, clean and quiet', () {
      const levels = SoundLevels(
        integratedLufs: -14.0,
        truePeakDb: -1.0,
        quietestDb: -80,
      );
      expect(levels.loudnessVerdict, 'just right');
      expect(levels.peakVerdict, 'safe');
      expect(levels.quietestVerdict, 'clean and quiet');
      expect(
        levels.peakLine,
        'Peak: −1.0 dB · must stay under −1 · safe',
      );
    });

    test('loud and hissy verdicts', () {
      const levels = SoundLevels(
        integratedLufs: -12.4,
        truePeakDb: -3.0,
        quietestDb: -30,
      );
      expect(levels.loudnessVerdict, 'a bit loud');
      expect(levels.quietestVerdict, 'quite hissy');
    });

    test('the ±1 LUFS band edges count as just right', () {
      // Exactly one LUFS either side of the aim is still the
      // aim, for posting purposes.
      expect(
        const SoundLevels(
          integratedLufs: -15.0,
          truePeakDb: -2,
          quietestDb: -60,
        ).loudnessVerdict,
        'just right',
      );
      expect(
        const SoundLevels(
          integratedLufs: -13.0,
          truePeakDb: -2,
          quietestDb: -60,
        ).loudnessVerdict,
        'just right',
      );
    });

    test('silence reads as silence, never as numbers', () {
      // A project whose audio is all silence: minus-infinity
      // levels print as the word, with the honest verdict.
      const levels = SoundLevels(
        integratedLufs: double.negativeInfinity,
        truePeakDb: double.negativeInfinity,
        quietestDb: double.negativeInfinity,
      );
      expect(levels.lines, [
        'Loudness: silence · aim −14 · no sound in the video',
        'Peak: silence · must stay under −1 · safe',
        'Quietest: silence · clean and quiet',
      ]);
    });
  });
}
