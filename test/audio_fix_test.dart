// audio_fix_test.dart — unit tests for the per-clip Voice Fix
// model (wave 9): the defaults that keep an unfixed clip's export
// byte-identical, the presets' documented numbers, the ffmpeg
// chain the stages compile to (in order, with the gate threshold
// converted from dB to linear), the clamping that keeps hand-fed
// values inside the honest ranges, and the JSON round-trip —
// including legacy clip JSON written before the fix existed.

import 'package:editor/models/audio_fix.dart';
import 'package:editor/models/clip.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('defaults', () {
    test('a fresh fix is fully off and compiles to no chain', () {
      // The byte-identical rule's foundation: unused means the
      // builder adds nothing at all.
      const fix = AudioFix();
      expect(fix.isUsed, isFalse);
      expect(fix.ffmpegChain, '');
      expect(fix.gateOn, isFalse);
      expect(fix.gateThresholdDb, -35);
      expect(fix.compOn, isFalse);
      expect(fix.compRatio, 3);
      expect(fix.limiterOn, isFalse);
      expect(fix.eqLow, 0);
      expect(fix.eqMid, 0);
      expect(fix.eqHigh, 0);
    });

    test('any single stage or band makes the fix used', () {
      // Each switch and each band counts on its own.
      expect(const AudioFix(gateOn: true).isUsed, isTrue);
      expect(const AudioFix(compOn: true).isUsed, isTrue);
      expect(const AudioFix(limiterOn: true).isUsed, isTrue);
      expect(const AudioFix(eqLow: -1).isUsed, isTrue);
      expect(const AudioFix(eqMid: 1).isUsed, isTrue);
      expect(const AudioFix(eqHigh: 12).isUsed, isTrue);
    });
  });

  group('presets', () {
    test('Off is the untouched default', () {
      expect(AudioFix.off, const AudioFix());
      expect(AudioFix.off.isUsed, isFalse);
    });

    test('Voice is gate −35, compressor 3, EQ 0/+2/+1', () {
      // The documented numbers, pinned field by field.
      expect(AudioFix.voice.gateOn, isTrue);
      expect(AudioFix.voice.gateThresholdDb, -35);
      expect(AudioFix.voice.compOn, isTrue);
      expect(AudioFix.voice.compRatio, 3);
      expect(AudioFix.voice.eqLow, 0);
      expect(AudioFix.voice.eqMid, 2);
      expect(AudioFix.voice.eqHigh, 1);
      expect(AudioFix.voice.limiterOn, isFalse);
    });

    test('Voice Memo is gate −30, compressor 4, EQ −2/+3/+2', () {
      expect(AudioFix.voiceMemo.gateOn, isTrue);
      expect(AudioFix.voiceMemo.gateThresholdDb, -30);
      expect(AudioFix.voiceMemo.compOn, isTrue);
      expect(AudioFix.voiceMemo.compRatio, 4);
      expect(AudioFix.voiceMemo.eqLow, -2);
      expect(AudioFix.voiceMemo.eqMid, 3);
      expect(AudioFix.voiceMemo.eqHigh, 2);
      expect(AudioFix.voiceMemo.limiterOn, isFalse);
    });

    test('Master −1 dB is the limiter and nothing else', () {
      expect(AudioFix.master.limiterOn, isTrue);
      expect(AudioFix.master.gateOn, isFalse);
      expect(AudioFix.master.compOn, isFalse);
      expect(AudioFix.master.eqLow, 0);
      expect(AudioFix.master.eqMid, 0);
      expect(AudioFix.master.eqHigh, 0);
      // Its whole chain is the one limiter stage.
      expect(
        AudioFix.master.ffmpegChain,
        'alimiter=limit=0.89:level=false',
      );
    });
  });

  group('the ffmpeg chain', () {
    test('the Voice preset compiles in gate → comp → EQ order, '
        'the gate threshold in linear', () {
      // −35 dB → 10^(−35/20) = 0.017783; low is 0 so its shelf is
      // absent; the limiter is off so it is absent too.
      expect(
        AudioFix.voice.ffmpegChain,
        'agate=threshold=0.017783:ratio=2:attack=5:release=120,'
        'acompressor=threshold=-18dB:ratio=3:attack=10:'
        'release=200:makeup=6dB,'
        'equalizer=f=1000:width_type=o:width=1:g=2,'
        'highshelf=g=1:f=4000',
      );
    });

    test('the Voice Memo preset compiles with all three bands', () {
      // −30 dB → 0.031623.
      expect(
        AudioFix.voiceMemo.ffmpegChain,
        'agate=threshold=0.031623:ratio=2:attack=5:release=120,'
        'acompressor=threshold=-18dB:ratio=4:attack=10:'
        'release=200:makeup=6dB,'
        'lowshelf=g=-2:f=200,'
        'equalizer=f=1000:width_type=o:width=1:g=3,'
        'highshelf=g=2:f=4000',
      );
    });

    test('a full custom fix compiles every stage in order', () {
      // Gate −40 dB → 0.01 exactly; ratio 2.5 keeps its decimal;
      // mid is 0 so its band is absent; the limiter closes.
      const fix = AudioFix(
        gateOn: true,
        gateThresholdDb: -40,
        compOn: true,
        compRatio: 2.5,
        limiterOn: true,
        eqLow: -3,
        eqHigh: 4,
      );
      expect(
        fix.ffmpegChain,
        'agate=threshold=0.01:ratio=2:attack=5:release=120,'
        'acompressor=threshold=-18dB:ratio=2.5:attack=10:'
        'release=200:makeup=6dB,'
        'lowshelf=g=-3:f=200,'
        'highshelf=g=4:f=4000,'
        'alimiter=limit=0.89:level=false',
      );
    });

    test('an EQ-only fix compiles just its bands', () {
      expect(
        const AudioFix(eqLow: 5).ffmpegChain,
        'lowshelf=g=5:f=200',
      );
    });

    test('the gate threshold conversion is 10^(dB/20)', () {
      // The getter the chain formats, checked at three points.
      expect(
        const AudioFix(gateThresholdDb: -35).gateThresholdLinear,
        closeTo(0.0177828, 0.0000001),
      );
      expect(
        const AudioFix(gateThresholdDb: -20).gateThresholdLinear,
        closeTo(0.1, 1e-9),
      );
      expect(
        const AudioFix(gateThresholdDb: -60).gateThresholdLinear,
        closeTo(0.001, 1e-9),
      );
    });
  });

  group('clamping', () {
    test('out-of-range values are pulled to the honest edges', () {
      // A hand-edited or corrupt store can hold anything; the
      // clamp is what the state stores and the engine runs.
      const wild = AudioFix(
        gateOn: true,
        gateThresholdDb: -100,
        compOn: true,
        compRatio: 99,
        eqLow: -99,
        eqMid: 99,
        eqHigh: 0,
      );
      final tamed = wild.clamped();
      expect(tamed.gateThresholdDb, AudioFix.gateMinDb);
      expect(tamed.compRatio, AudioFix.ratioMax);
      expect(tamed.eqLow, AudioFix.eqMinDb);
      expect(tamed.eqMid, AudioFix.eqMaxDb);
      // In-range values pass through untouched.
      expect(AudioFix.voice.clamped(), AudioFix.voice);
    });
  });

  group('JSON', () {
    test('a fix survives a clip JSON round trip', () {
      // The clip carries the fix; saving and loading the clip
      // brings it back whole.
      const clip = Clip(
        id: 'a',
        sourcePath: '/v/a.mp4',
        fileName: 'a.mp4',
        sourceDuration: Duration(seconds: 10),
        trimStart: Duration.zero,
        trimEnd: Duration(seconds: 10),
        audioFix: AudioFix.voiceMemo,
      );
      final restored = Clip.fromJson(clip.toJson());
      expect(restored.audioFix, AudioFix.voiceMemo);
    });

    test('legacy clip JSON without a fix loads fully off', () {
      // A clip saved before wave 9, in full: every required key
      // of its day, and no 'audioFix' key. The default applies,
      // so its export stays byte-identical.
      final restored = Clip.fromJson(const {
        'id': 'a',
        'sourcePath': '/v/a.mp4',
        'fileName': 'a.mp4',
        'sourceDurationUs': 10000000,
        'trimStartUs': 0,
        'trimEndUs': 10000000,
        'sourceWidth': 1920,
        'sourceHeight': 1080,
        'hasAudio': true,
        'speed': 1.0,
        'speedCurve': 'none',
        'effect': 'none',
        'ignored': false,
      });
      expect(restored.audioFix, const AudioFix());
      expect(restored.audioFix.isUsed, isFalse);
    });

    test('a partial fix JSON fills the rest with defaults', () {
      // Lenient like the model's other readers: present keys are
      // honoured, absent ones default.
      final fix = AudioFix.fromJson(const {'limiterOn': true});
      expect(fix, AudioFix.master);
    });
  });

  group('noise fix (wave 23)', () {
    test('the defaults are dose 0 and never measured', () {
      // The byte-identical foundation for the new stage: a fresh
      // fix carries no dose and no floor, and neither chain —
      // export or preview — has an afftdn in it.
      const fix = AudioFix();
      expect(fix.noiseAmount, 0);
      expect(fix.noiseFloorDb, isNull);
      expect(fix.noiseChain, '');
      expect(fix.noiseRemovedChain, '');
    });

    test('a measured floor alone changes nothing: the fix is '
        'still unused and compiles to no chain', () {
      // The floor only GUIDES the reduction; with the dose at 0
      // the export must stay byte-identical.
      const fix = AudioFix(noiseFloorDb: -48);
      expect(fix.isUsed, isFalse);
      expect(fix.ffmpegChain, '');
      expect(fix.noiseChain, '');
    });

    test('the dose maps to afftdn nr as a fraction of 24 dB', () {
      // The documented map, at four points including both ends.
      // (60's point is compared with a tolerance: 0.6 × 24 is
      // 14.39999… in binary — the CHAIN formats it to exactly
      // "14.4", which the chain tests below pin as a string.)
      expect(const AudioFix(noiseAmount: 25).noiseReductionDb, 6);
      expect(const AudioFix(noiseAmount: 50).noiseReductionDb, 12);
      expect(
        const AudioFix(noiseAmount: 60).noiseReductionDb,
        closeTo(14.4, 1e-9),
      );
      expect(const AudioFix(noiseAmount: 100).noiseReductionDb, 24);
    });

    test('a dose with a measured floor compiles nr and nf', () {
      // 60 → nr 14.4; the floor -48 sits inside afftdn's own
      // -80…-20 range, so it is spelled as measured.
      const fix = AudioFix(noiseAmount: 60, noiseFloorDb: -48);
      expect(fix.noiseChain, 'afftdn=nr=14.4:nf=-48');
      expect(fix.ffmpegChain, 'afftdn=nr=14.4:nf=-48');
      expect(fix.isUsed, isTrue);
    });

    test('a dose without a measurement leaves nf to the filter '
        'default', () {
      // No nf option at all: afftdn keeps its own -50 dB
      // default, which is exactly the honest difference the
      // panel's tip describes.
      const fix = AudioFix(noiseAmount: 100);
      expect(fix.noiseChain, 'afftdn=nr=24');
    });

    test('the chain clamps the floor into afftdn\u2019s range '
        'but the stored measurement is never falsified', () {
      // A floor measured above -20 (a loud room) compiles at
      // -20; one below -80 (near silence) compiles at -80. The
      // stored values stay what was measured.
      const loud = AudioFix(noiseAmount: 50, noiseFloorDb: -15);
      expect(loud.noiseChain, 'afftdn=nr=12:nf=-20');
      expect(loud.noiseFloorDb, -15);
      const quiet = AudioFix(noiseAmount: 50, noiseFloorDb: -95);
      expect(quiet.noiseChain, 'afftdn=nr=12:nf=-80');
      expect(quiet.noiseFloorDb, -95);
    });

    test('the stage sits after the gate and before the '
        'compressor in the full chain', () {
      // Gate -35 dB, dose 50 with floor -40, compressor 3: the
      // spliced order, nothing else reshuffled.
      const fix = AudioFix(
        gateOn: true,
        noiseAmount: 50,
        noiseFloorDb: -40,
        compOn: true,
      );
      expect(
        fix.ffmpegChain,
        'agate=threshold=0.017783:ratio=2:attack=5:release=120,'
        'afftdn=nr=12:nf=-40,'
        'acompressor=threshold=-18dB:ratio=3:attack=10:'
        'release=200:makeup=6dB',
      );
    });

    test('the removed-noise chain is the same stage in '
        'afftdn\u2019s noise output mode', () {
      // The preview's fragment: identical numbers, om=noise
      // appended — the filter then outputs only what it took
      // out. At dose 0 there is no fragment in either mode.
      const fix = AudioFix(noiseAmount: 60, noiseFloorDb: -48);
      expect(
        fix.noiseRemovedChain,
        'afftdn=nr=14.4:nf=-48:om=noise',
      );
      expect(const AudioFix().noiseRemovedChain, '');
      expect(
        const AudioFix(noiseFloorDb: -48).noiseRemovedChain,
        '',
      );
    });

    test('the noise values survive a JSON round trip', () {
      const fix = AudioFix(noiseAmount: 60, noiseFloorDb: -48.5);
      final restored = AudioFix.fromJson(fix.toJson());
      expect(restored, fix);
      expect(restored.noiseAmount, 60);
      expect(restored.noiseFloorDb, -48.5);
    });

    test('legacy fix JSON without the noise keys loads dose 0, '
        'never measured', () {
      // A fix saved before wave 23: every key of its day, no
      // noise keys. The defaults apply.
      final fix = AudioFix.fromJson(const {
        'gateOn': true,
        'gateThresholdDb': -30,
        'compOn': false,
        'compRatio': 3.0,
        'limiterOn': false,
        'eqLow': 0.0,
        'eqMid': 0.0,
        'eqHigh': 0.0,
      });
      expect(fix.noiseAmount, 0);
      expect(fix.noiseFloorDb, isNull);
      expect(fix.noiseChain, '');
    });

    test('clamping pins the dose and the floor to their ranges',
        () {
      // A hand-edited store can hold anything; the clamp is
      // what the state stores.
      const wild = AudioFix(noiseAmount: 250, noiseFloorDb: 5);
      final tamed = wild.clamped();
      expect(tamed.noiseAmount, 100);
      expect(tamed.noiseFloorDb, 0);
      const deep = AudioFix(noiseAmount: -5, noiseFloorDb: -150);
      final tamedDeep = deep.clamped();
      expect(tamedDeep.noiseAmount, 0);
      expect(tamedDeep.noiseFloorDb, -100);
      // In-range values pass through untouched.
      const sane = AudioFix(noiseAmount: 60, noiseFloorDb: -48);
      expect(sane.clamped(), sane);
    });

    test('copyWith sets the floor, and clearNoiseFloor returns '
        'it to never-measured', () {
      // The measure flow's two writes, in the model's own words.
      const measured =
          AudioFix(noiseAmount: 40, noiseFloorDb: -48);
      expect(measured.copyWith(noiseAmount: 70).noiseFloorDb, -48);
      final cleared = measured.copyWith(clearNoiseFloor: true);
      expect(cleared.noiseFloorDb, isNull);
      expect(cleared.noiseAmount, 40);
    });
  });
}
