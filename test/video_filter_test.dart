// video_filter_test.dart — unit tests for the project's colour look:
// the preset chains, the adjustment eq, and how the two combine into
// the single chain the command builder puts into the export. Pure
// Dart, no files or devices needed. The chain strings asserted here
// are the exact spellings verified against the real ffmpeg 8.x binary.

import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FilterSettings chain building', () {
    test('no preset and neutral sliders means no chain at all', () {
      const look = FilterSettings();
      expect(look.slidersAreNeutral, isTrue);
      expect(look.ffmpegChain, isNull);
    });

    test('every preset carries its verified ffmpeg chain', () {
      // The preset chains, exactly as the Filters panel offers them.
      const expected = {
        VideoFilterPreset.none: '',
        VideoFilterPreset.brightClean:
            'eq=brightness=0.06:contrast=1.12:saturation=1.18'
                ',unsharp=5:5:0.8:5:5:0.0',
        VideoFilterPreset.vivid: 'eq=contrast=1.15:saturation=1.45',
        VideoFilterPreset.warm:
            'eq=saturation=1.15,colorbalance=rs=0.12:gs=0.04:bs=-0.10',
        VideoFilterPreset.cool:
            'eq=saturation=1.10,colorbalance=rs=-0.08:gs=0.02:bs=0.12',
        VideoFilterPreset.blackAndWhite: 'hue=s=0',
        VideoFilterPreset.vintage:
            'eq=contrast=0.92:saturation=0.65:brightness=0.05'
                ',vignette=PI/5',
        VideoFilterPreset.dark:
            'eq=brightness=-0.07:contrast=1.15:saturation=0.95',
        VideoFilterPreset.filmGrain:
            'noise=alls=18:allf=t,eq=saturation=0.85:contrast=1.05',
        // ffmpeg's rgbshift filter is absent from the target build,
        // so Glitch shifts the two chroma planes with chromashift —
        // the same colour-fringe effect (verified on the real binary).
        VideoFilterPreset.glitch: 'chromashift=cbh=6:crh=-6',
        VideoFilterPreset.softDream:
            'gblur=sigma=2,eq=brightness=0.04:saturation=1.15',
        VideoFilterPreset.sepia:
            'colorchannelmixer=.393:.769:.189:0:.349:.686:.168:0'
                ':.272:.534:.131:0',
        // The library wave's five additions, verified the same way.
        VideoFilterPreset.fade:
            'eq=contrast=0.88:brightness=0.07:gamma=1.15',
        VideoFilterPreset.goldenHour:
            'colorbalance=rs=0.15:gs=0.05:bs=-0.15'
                ',eq=saturation=1.2:contrast=1.05:brightness=0.03',
        VideoFilterPreset.mono:
            'hue=s=0,eq=contrast=0.95:brightness=0.03',
        VideoFilterPreset.food:
            'eq=saturation=1.35:contrast=1.08'
                ',colorbalance=rs=0.08:bs=-0.08',
        VideoFilterPreset.night:
            'eq=brightness=0.10:gamma=1.3'
                ',colorbalance=rs=-0.04:bs=0.12',
      };
      // Every preset in the enum is covered by the table above.
      expect(VideoFilterPreset.values.length, expected.length);
      for (final preset in VideoFilterPreset.values) {
        expect(preset.chain, expected[preset], reason: 'preset: $preset');
      }
    });

    test('Bright Clean alone produces exactly its preset chain', () {
      const look = FilterSettings(preset: VideoFilterPreset.brightClean);
      expect(
        look.ffmpegChain,
        'eq=brightness=0.06:contrast=1.12:saturation=1.18'
        ',unsharp=5:5:0.8:5:5:0.0',
      );
    });

    test('sliders alone combine into one eq filter', () {
      const look = FilterSettings(
        brightness: -0.15,
        contrast: 1.3,
        saturation: 0.5,
      );
      expect(look.slidersAreNeutral, isFalse);
      expect(
        look.ffmpegChain,
        'eq=brightness=-0.15:contrast=1.3:saturation=0.5',
      );
    });

    test('preset and sliders: preset first, one eq appended after', () {
      const look = FilterSettings(
        preset: VideoFilterPreset.vivid,
        saturation: 2,
      );
      expect(
        look.ffmpegChain,
        'eq=contrast=1.15:saturation=1.45'
        ',eq=brightness=0:contrast=1:saturation=2',
      );
    });

    test('eq values print without float dust or trailing zeros', () {
      // 0.1 + 0.2 is 0.30000000000000004 in doubles; the chain must
      // still say "0.3". Whole numbers print without a fraction.
      final look = FilterSettings(brightness: 0.1 + 0.2);
      expect(
        look.ffmpegChain,
        'eq=brightness=0.3:contrast=1:saturation=1',
      );
    });
  });

  group('intensity', () {
    test('defaults to full strength (1.0)', () {
      expect(const FilterSettings().intensity, 1.0);
    });

    test('presetChain and adjustChain split the full chain apart', () {
      // The builder's blend path needs the two pieces separately:
      // the preset (what gets blended) and the adjustments (what
      // applies after the blend).
      const look = FilterSettings(
        preset: VideoFilterPreset.vivid,
        brightness: 0.1,
      );
      expect(look.presetChain, 'eq=contrast=1.15:saturation=1.45');
      expect(
        look.adjustChain,
        'eq=brightness=0.1:contrast=1:saturation=1',
      );
      // And joined they are exactly the full chain.
      expect(
        look.ffmpegChain,
        '${look.presetChain},${look.adjustChain}',
      );
    });

    test('no preset means no presetChain; neutral means no adjustChain',
        () {
      const look = FilterSettings();
      expect(look.presetChain, isNull);
      expect(look.adjustChain, isNull);
    });
  });

  group('sharpen and warmth adjustments', () {
    test('sharpen maps 0..100 onto an unsharp amount of 0..2', () {
      // The mapping: amount = slider / 50, appended after the eq
      // step as a 5x5 unsharp; 0 omits the filter entirely.
      expect(const FilterSettings().adjustChain, isNull);
      expect(
        const FilterSettings(sharpen: 25).adjustChain,
        'unsharp=5:5:0.5',
      );
      expect(
        const FilterSettings(sharpen: 50).adjustChain,
        'unsharp=5:5:1',
      );
      expect(
        const FilterSettings(sharpen: 100).adjustChain,
        'unsharp=5:5:2',
      );
    });

    test('warmth maps -50..+50 onto a colorbalance shift of /200', () {
      // Warm pushes reds up and blues down by the same shift;
      // negative warmth reverses the two.
      expect(
        const FilterSettings(warmth: 50).adjustChain,
        'colorbalance=rs=0.25:bs=-0.25',
      );
      expect(
        const FilterSettings(warmth: -50).adjustChain,
        'colorbalance=rs=-0.25:bs=0.25',
      );
      expect(
        const FilterSettings(warmth: 25).adjustChain,
        'colorbalance=rs=0.125:bs=-0.125',
      );
    });

    test('the five adjustments compose in order: eq, unsharp, balance',
        () {
      const look = FilterSettings(
        brightness: 0.1,
        sharpen: 50,
        warmth: 25,
      );
      expect(look.adjustIsNeutral, isFalse);
      expect(
        look.adjustChain,
        'eq=brightness=0.1:contrast=1:saturation=1'
        ',unsharp=5:5:1'
        ',colorbalance=rs=0.125:bs=-0.125',
      );
      // And with a preset, the preset still comes first.
      const graded = FilterSettings(
        preset: VideoFilterPreset.vivid,
        sharpen: 50,
      );
      expect(
        graded.ffmpegChain,
        'eq=contrast=1.15:saturation=1.45,unsharp=5:5:1',
      );
    });

    test('adjustIsNeutral needs all five at their defaults', () {
      expect(const FilterSettings().adjustIsNeutral, isTrue);
      expect(const FilterSettings(sharpen: 1).adjustIsNeutral, isFalse);
      expect(const FilterSettings(warmth: -1).adjustIsNeutral, isFalse);
      expect(
        const FilterSettings(brightness: 0.01).adjustIsNeutral,
        isFalse,
      );
    });
  });

  group('filter JSON', () {
    test('intensity, sharpen and warmth round-trip', () {
      const look = FilterSettings(
        preset: VideoFilterPreset.food,
        intensity: 0.6,
        sharpen: 40,
        warmth: -20,
      );
      final restored = FilterSettings.fromJson(look.toJson());
      expect(restored.toJson(), look.toJson());
      expect(restored.intensity, 0.6);
      expect(restored.sharpen, 40);
      expect(restored.warmth, -20);
    });

    test('a save from before the new fields loads with defaults', () {
      // The pre-library-wave shape: no intensity/sharpen/warmth
      // keys at all. The look must load, with the new fields at
      // their defaults — old projects keep working untouched.
      final restored = FilterSettings.fromJson(const {
        'preset': 'vivid',
        'brightness': 0.1,
        'contrast': 1.0,
        'saturation': 1.0,
      });
      expect(restored.preset, VideoFilterPreset.vivid);
      expect(restored.intensity, 1.0);
      expect(restored.sharpen, 0);
      expect(restored.warmth, 0);
    });
  });
}
