// audio_settings_test.dart — the wave-5 audio model: ducking
// strengths, envelope points and their compiled expression, the
// loudness choice, and the EditorState operations behind them.
//
// The expression expectations below are the exact strings the
// real-ffmpeg proofs were measured with (see the engine smoke
// tests): the compiler's shape is part of the contract, not an
// implementation detail that may drift.

import 'dart:convert';

import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ducking', () {
    test('defaults to off, with no compressor parameters', () {
      const audio = AudioSettings();
      expect(audio.ducking, DuckingStrength.off);
      expect(audio.ducking.sidechainParams, isNull);
    });

    test('strengths carry the verified parameter sets', () {
      // Measured on the real ffmpeg: dips of about 6.5 dB (weak),
      // 14.5 dB (medium) and 22 dB (strong) under a tone voice,
      // with full recovery afterwards.
      expect(
        DuckingStrength.weak.sidechainParams,
        'threshold=0.02:ratio=2:attack=40:release=400',
      );
      expect(
        DuckingStrength.medium.sidechainParams,
        'threshold=0.01:ratio=4:attack=20:release=300',
      );
      expect(
        DuckingStrength.strong.sidechainParams,
        'threshold=0.005:ratio=8:attack=10:release=250',
      );
    });

    test('labels are the panel words', () {
      expect(DuckingStrength.off.label, 'Off');
      expect(DuckingStrength.weak.label, 'Weak');
      expect(DuckingStrength.medium.label, 'Medium');
      expect(DuckingStrength.strong.label, 'Strong');
    });
  });

  group('envelope expression', () {
    test('no points: no expression', () {
      expect(const AudioSettings().envelopeExpression, isNull);
      expect(const AudioSettings().hasEnvelope, isFalse);
    });

    test('one point: a constant level', () {
      const audio = AudioSettings(
        envelope: [EnvelopePoint(at: Duration(seconds: 2), level: 0.4)],
      );
      expect(audio.envelopeExpression, '0.4');
    });

    test('three points: the verified piecewise shape', () {
      const audio = AudioSettings(
        envelope: [
          EnvelopePoint(at: Duration.zero, level: 1),
          EnvelopePoint(at: Duration(seconds: 3), level: 0.25),
          EnvelopePoint(at: Duration(seconds: 6), level: 1),
        ],
      );
      expect(
        audio.envelopeExpression,
        'if(lt(t,0),1,'
        'if(lt(t,3),1+(0.25-1)*((t-0)/(3-0)),'
        'if(lt(t,6),0.25+(1-0.25)*((t-3)/(6-3)),1)))',
      );
    });

    test('points compile in time order whatever the stored order',
        () {
      const audio = AudioSettings(
        envelope: [
          EnvelopePoint(at: Duration(seconds: 6), level: 1),
          EnvelopePoint(at: Duration.zero, level: 1),
          EnvelopePoint(at: Duration(seconds: 3), level: 0.25),
        ],
      );
      expect(
        audio.envelopeExpression,
        'if(lt(t,0),1,'
        'if(lt(t,3),1+(0.25-1)*((t-0)/(3-0)),'
        'if(lt(t,6),0.25+(1-0.25)*((t-3)/(6-3)),1)))',
      );
    });

    test('a later point at the same time replaces the earlier', () {
      const audio = AudioSettings(
        envelope: [
          EnvelopePoint(at: Duration(seconds: 3), level: 0.9),
          EnvelopePoint(at: Duration.zero, level: 1),
          EnvelopePoint(at: Duration(seconds: 3), level: 0.25),
          EnvelopePoint(at: Duration(seconds: 6), level: 1),
        ],
      );
      // The 0.9 at 3s is gone; the 0.25 stands.
      expect(audio.envelopeExpression, contains('(0.25-1)'));
      expect(audio.envelopeExpression, isNot(contains('0.9')));
    });

    test('fractional times print trimmed, never padded', () {
      const audio = AudioSettings(
        envelope: [
          EnvelopePoint(at: Duration(milliseconds: 2500), level: 0.5),
          EnvelopePoint(at: Duration(seconds: 5), level: 1),
        ],
      );
      expect(
        audio.envelopeExpression,
        'if(lt(t,2.5),0.5,'
        'if(lt(t,5),0.5+(1-0.5)*((t-2.5)/(5-2.5)),1))',
      );
    });
  });

  group('audio JSON', () {
    test('ducking and envelope round-trip', () {
      const audio = AudioSettings(
        musicPath: '/music/song.mp3',
        musicName: 'song.mp3',
        musicVolume: 0.7,
        ducking: DuckingStrength.strong,
        envelope: [
          EnvelopePoint(at: Duration.zero, level: 1),
          EnvelopePoint(at: Duration(seconds: 4), level: 0.3),
        ],
      );
      final back = AudioSettings.fromJson(
        jsonDecode(jsonEncode(audio.toJson())) as Map<String, dynamic>,
      );
      expect(back.ducking, DuckingStrength.strong);
      expect(back.envelope, audio.envelope);
      expect(back.musicVolume, 0.7);
    });

    test('a legacy save (no ducking/envelope keys) loads off + empty',
        () {
      // A save written before wave 5: the original six keys only.
      final legacy = {
        'musicPath': '/music/song.mp3',
        'musicName': 'song.mp3',
        'musicVolume': 0.5,
        'originalMuted': false,
        'musicFadeIn': true,
        'musicFadeOut': false,
      };
      final audio = AudioSettings.fromJson(legacy);
      expect(audio.ducking, DuckingStrength.off);
      expect(audio.envelope, isEmpty);
      expect(audio.musicFadeIn, isTrue);
    });

    test('an unknown ducking name loads as off', () {
      final json = const AudioSettings().toJson()
        ..['ducking'] = 'turbo';
      expect(AudioSettings.fromJson(json).ducking, DuckingStrength.off);
    });
  });

  group('project loudness JSON', () {
    // A minimal exportable project value to serialise.
    Project project({bool loud = false}) => Project(
          clips: const [
            Clip(
              id: 'a',
              sourcePath: '/videos/a.mp4',
              fileName: 'a.mp4',
              sourceDuration: Duration(seconds: 10),
              trimStart: Duration.zero,
              trimEnd: Duration(seconds: 2),
            ),
          ],
          evenOutLoudness: loud,
        );

    test('evenOutLoudness round-trips', () {
      final back = Project.fromJson(
        jsonDecode(jsonEncode(project(loud: true).toJson()))
            as Map<String, dynamic>,
      );
      expect(back.evenOutLoudness, isTrue);
    });

    test('a legacy save (no loudness key) loads off', () {
      final json = project().toJson()..remove('evenOutLoudness');
      expect(Project.fromJson(json).evenOutLoudness, isFalse);
    });

    test('defaults to off', () {
      expect(const Project(clips: []).evenOutLoudness, isFalse);
    });
  });


  group('envelope curves (wave 25)', () {
    // A two-point envelope, 0 at 0s rising to full at 4s, whose
    // single segment travels by [curve].
    AudioSettings twoPoint(EnvelopeCurve curve) => AudioSettings(
          envelope: [
            EnvelopePoint(
              at: Duration.zero,
              level: 0,
              curve: curve,
            ),
            const EnvelopePoint(at: Duration(seconds: 4), level: 1),
          ],
        );

    test('points default to Linear, and curves cycle in order', () {
      const point = EnvelopePoint(at: Duration.zero, level: 0.5);
      expect(point.curve, EnvelopeCurve.linear);
      expect(EnvelopeCurve.linear.next, EnvelopeCurve.smooth);
      expect(EnvelopeCurve.smooth.next, EnvelopeCurve.fast);
      expect(EnvelopeCurve.fast.next, EnvelopeCurve.slow);
      expect(EnvelopeCurve.slow.next, EnvelopeCurve.hold);
      expect(EnvelopeCurve.hold.next, EnvelopeCurve.linear);
      expect(EnvelopeCurve.smooth.label, 'Smooth');
      expect(EnvelopeCurve.hold.label, 'Hold');
    });

    test('linear compiles to the wave-5 string, byte for byte', () {
      expect(
        twoPoint(EnvelopeCurve.linear).envelopeExpression,
        'if(lt(t,0),0,'
        'if(lt(t,4),0+(1-0)*((t-0)/(4-0)),1))',
      );
    });

    test('smooth compiles to the smoothstep body', () {
      expect(
        twoPoint(EnvelopeCurve.smooth).envelopeExpression,
        'if(lt(t,0),0,'
        'if(lt(t,4),0+(1-0)*(((t-0)/(4-0))*((t-0)/(4-0))'
        '*(3-2*((t-0)/(4-0)))),1))',
      );
    });

    test('fast compiles to the ease-out body', () {
      expect(
        twoPoint(EnvelopeCurve.fast).envelopeExpression,
        'if(lt(t,0),0,'
        'if(lt(t,4),0+(1-0)*(1-(1-((t-0)/(4-0)))'
        '*(1-((t-0)/(4-0)))),1))',
      );
    });

    test('slow compiles to the ease-in body', () {
      expect(
        twoPoint(EnvelopeCurve.slow).envelopeExpression,
        'if(lt(t,0),0,'
        'if(lt(t,4),0+(1-0)*(((t-0)/(4-0))*((t-0)/(4-0))),1))',
      );
    });

    test('hold compiles to the start level for the whole segment',
        () {
      expect(
        twoPoint(EnvelopeCurve.hold).envelopeExpression,
        'if(lt(t,0),0,if(lt(t,4),0,1))',
      );
    });

    test('a curve on the LAST point shapes nothing', () {
      // The last point starts no segment, so its curve — even
      // Hold — leaves the expression the all-Linear one.
      const audio = AudioSettings(
        envelope: [
          EnvelopePoint(at: Duration.zero, level: 0),
          EnvelopePoint(
            at: Duration(seconds: 4),
            level: 1,
            curve: EnvelopeCurve.hold,
          ),
        ],
      );
      expect(
        audio.envelopeExpression,
        'if(lt(t,0),0,'
        'if(lt(t,4),0+(1-0)*((t-0)/(4-0)),1))',
      );
    });

    test('curves round-trip through the audio JSON', () {
      const audio = AudioSettings(
        musicPath: '/music/song.mp3',
        musicName: 'song.mp3',
        envelope: [
          EnvelopePoint(
            at: Duration.zero,
            level: 0,
            curve: EnvelopeCurve.smooth,
          ),
          EnvelopePoint(
            at: Duration(seconds: 4),
            level: 1,
            curve: EnvelopeCurve.hold,
          ),
        ],
      );
      final back = AudioSettings.fromJson(
        jsonDecode(jsonEncode(audio.toJson())) as Map<String, dynamic>,
      );
      expect(back.envelope, audio.envelope);
    });

    test('a legacy point (no curve key) loads Linear', () {
      final point = EnvelopePoint.fromJson(
        const {'atMs': 1000, 'level': 0.5},
      );
      expect(point.curve, EnvelopeCurve.linear);
    });

    test('an unknown curve name loads Linear', () {
      final point = EnvelopePoint.fromJson(
        const {'atMs': 1000, 'level': 0.5, 'curve': 'wobbly'},
      );
      expect(point.curve, EnvelopeCurve.linear);
    });
  });

  group('envelope presets (wave 25)', () {
    // One expected preset point: [ms] into the video, at [level],
    // travelling Smooth like every preset point.
    EnvelopePoint p(int ms, double level) => EnvelopePoint(
          at: Duration(milliseconds: ms),
          level: level,
          curve: EnvelopeCurve.smooth,
        );

    test('the five shapes over a 12-second project', () {
      const total = Duration(seconds: 12);
      expect(
        EnvelopePreset.fadeIn.pointsFor(total),
        [p(0, 0), p(2000, 1), p(12000, 1)],
      );
      expect(
        EnvelopePreset.fadeOut.pointsFor(total),
        [p(0, 1), p(10000, 1), p(12000, 0)],
      );
      expect(
        EnvelopePreset.fadeInOut.pointsFor(total),
        [p(0, 0), p(2000, 1), p(10000, 1), p(12000, 0)],
      );
      expect(
        EnvelopePreset.dipMiddle.pointsFor(total),
        [p(0, 1), p(6000, 0.3), p(12000, 1)],
      );
      expect(
        EnvelopePreset.swell.pointsFor(total),
        [p(0, 0.3), p(7200, 1), p(12000, 0.6)],
      );
    });

    test('a 1-second project still gets valid, ordered points',
        () {
      const total = Duration(seconds: 1);
      // The fade span shrinks to half the video (500 ms).
      expect(
        EnvelopePreset.fadeIn.pointsFor(total),
        [p(0, 0), p(500, 1), p(1000, 1)],
      );
      // Fade In + Out's two middle points land on the same moment
      // and collapse into one.
      expect(
        EnvelopePreset.fadeInOut.pointsFor(total),
        [p(0, 0), p(500, 1), p(1000, 0)],
      );
      // Every shape: times strictly rising, inside the video,
      // starting at 0 and ending at the video's end.
      for (final preset in EnvelopePreset.values) {
        final points = preset.pointsFor(total);
        expect(points.length, greaterThanOrEqualTo(2),
            reason: '$preset on 1s');
        expect(points.first.at, Duration.zero, reason: '$preset');
        expect(points.last.at, total, reason: '$preset');
        for (var i = 1; i < points.length; i++) {
          expect(points[i].at, greaterThan(points[i - 1].at),
              reason: '$preset point $i');
        }
      }
    });

    test('no length, no points', () {
      for (final preset in EnvelopePreset.values) {
        expect(preset.pointsFor(Duration.zero), isEmpty);
      }
    });

    test('labels are the chip words', () {
      expect(EnvelopePreset.fadeIn.label, 'Fade In');
      expect(EnvelopePreset.fadeOut.label, 'Fade Out');
      expect(EnvelopePreset.fadeInOut.label, 'Fade In + Out');
      expect(EnvelopePreset.dipMiddle.label, 'Dip in the Middle');
      expect(EnvelopePreset.swell.label, 'Swell');
    });
  });

}
