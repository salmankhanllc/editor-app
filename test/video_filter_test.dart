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
}
