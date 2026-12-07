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
        // Wave 87: the Cinema style's warm film grade.
        VideoFilterPreset.cinema:
            'colorbalance=rs=0.12:gs=0.04:bs=-0.10'
                ',eq=contrast=1.08:saturation=1.12',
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

  group('imported LUT', () {
    test('a loaded LUT takes the grade slot with a lut3d chain', () {
      const look = FilterSettings(
        lutPath: '/luts/warm.cube',
        lutName: 'warm.cube',
      );
      expect(look.hasLut, isTrue);
      // A plain path (no special characters) passes the escaping
      // unchanged — the common case stays the readable case.
      expect(look.lutChain, 'lut3d=/luts/warm.cube');
      expect(look.gradeChain, 'lut3d=/luts/warm.cube');
      expect(look.ffmpegChain, 'lut3d=/luts/warm.cube');
      // The preset side is untouched by the LUT's presence.
      expect(look.presetChain, isNull);
    });

    test('no LUT means no LUT chain, and the preset holds the slot',
        () {
      const look = FilterSettings(preset: VideoFilterPreset.vivid);
      expect(look.hasLut, isFalse);
      expect(look.lutChain, isNull);
      expect(look.gradeChain, look.presetChain);
    });

    test('the LUT chain escapes the path for the filter parser', () {
      // Spaces take a backslash each (two-level escaping, no
      // quotes — the recipe verified against the real binary; see
      // the model). Other characters pass through.
      const spaced = FilterSettings(lutPath: '/my luts/teal & orange.cube');
      expect(
        spaced.lutChain,
        'lut3d=/my\\ luts/teal\\ &\\ orange.cube',
      );
      // The graph-breaking characters of a hostile path are all
      // backslash-escaped in the chain: apostrophe, colon,
      // brackets, comma, semicolon.
      const nasty = FilterSettings(
        lutPath: "/tmp/lut lab's [x]:y/we,ird;na me.cube",
      );
      final chain = nasty.lutChain!;
      expect(chain, startsWith('lut3d='));
      expect(chain, contains(r"\'"));
      expect(chain, contains(r'\:'));
      expect(chain, contains(r'\['));
      expect(chain, contains(r'\]'));
      expect(chain, contains(r'\,'));
      expect(chain, contains(r'\;'));
      // And no RAW space survives anywhere in the chain.
      expect(chain.replaceAll(r'\ ', ''), isNot(contains(' ')));
    });

    test('LUT and adjustments compose: LUT first, adjustments after',
        () {
      const look = FilterSettings(
        lutPath: '/luts/warm.cube',
        lutName: 'warm.cube',
        warmth: 25,
      );
      expect(
        look.ffmpegChain,
        'lut3d=/luts/warm.cube,colorbalance=rs=0.125:bs=-0.125',
      );
    });

    test('copyWith can load and clear the LUT (clearLut flag)', () {
      const base = FilterSettings();
      final loaded = base.copyWith(
        lutPath: '/luts/a.cube',
        lutName: 'a.cube',
      );
      expect(loaded.hasLut, isTrue);
      expect(loaded.lutName, 'a.cube');
      // A plain copy keeps the LUT...
      expect(loaded.copyWith(warmth: 10).hasLut, isTrue);
      // ...and only the explicit flag removes it, name included.
      final cleared = loaded.copyWith(clearLut: true);
      expect(cleared.hasLut, isFalse);
      expect(cleared.lutName, '');
    });
  });

  group('highlights, shadows and tint adjustments', () {
    test('shadows move the tone curve dark end only', () {
      // The verified curve points: the black point lifts a
      // little, the quarter point a lot, the bright half is the
      // identity line (see the model's grey-ramp verification).
      expect(
        const FilterSettings(shadows: 100).adjustChain,
        "curves=master='0/0.1 0.25/0.45 0.5/0.5 0.75/0.75 1/1'",
      );
      expect(
        const FilterSettings(shadows: -100).adjustChain,
        "curves=master='0/0 0.25/0.05 0.5/0.5 0.75/0.75 1/1'",
      );
      expect(
        const FilterSettings(shadows: 50).adjustChain,
        "curves=master='0/0.05 0.25/0.35 0.5/0.5 0.75/0.75 1/1'",
      );
    });

    test('highlights move the tone curve bright end only', () {
      expect(
        const FilterSettings(highlights: -100).adjustChain,
        "curves=master='0/0 0.25/0.25 0.5/0.5 0.75/0.55 1/0.9'",
      );
      expect(
        const FilterSettings(highlights: 100).adjustChain,
        "curves=master='0/0 0.25/0.25 0.5/0.5 0.75/0.95 1/1'",
      );
    });

    test('highlights and shadows compose into ONE curves filter',
        () {
      expect(
        const FilterSettings(shadows: 100, highlights: -100)
            .adjustChain,
        "curves=master='0/0.1 0.25/0.45 0.5/0.5 0.75/0.55 1/0.9'",
      );
    });

    test('tint pushes the green channel against the slider', () {
      // Positive tint = magenta = green REMOVED, in all three
      // tonal ranges (verified on a neutral grey patch).
      expect(
        const FilterSettings(tint: 100).adjustChain,
        'colorbalance=gs=-0.2:gm=-0.2:gh=-0.2',
      );
      expect(
        const FilterSettings(tint: -50).adjustChain,
        'colorbalance=gs=0.1:gm=0.1:gh=0.1',
      );
    });

    test('all eight adjustments compose in order', () {
      // eq, then the tone curve, then unsharp, then warmth's
      // balance, then tint's balance — the model's fixed order.
      const look = FilterSettings(
        brightness: 0.1,
        shadows: 100,
        sharpen: 50,
        warmth: 25,
        tint: 100,
      );
      expect(
        look.adjustChain,
        'eq=brightness=0.1:contrast=1:saturation=1'
        ",curves=master='0/0.1 0.25/0.45 0.5/0.5 0.75/0.75 1/1'"
        ',unsharp=5:5:1'
        ',colorbalance=rs=0.125:bs=-0.125'
        ',colorbalance=gs=-0.2:gm=-0.2:gh=-0.2',
      );
    });

    test('neutral new sliders keep legacy chains byte-identical',
        () {
      // The pre-depth look (preset + the original five moved)
      // produces exactly the chain it always has — the new pieces
      // exist only when their sliders move.
      const look = FilterSettings(
        brightness: 0.1,
        sharpen: 50,
        warmth: 25,
      );
      expect(
        look.adjustChain,
        'eq=brightness=0.1:contrast=1:saturation=1'
        ',unsharp=5:5:1'
        ',colorbalance=rs=0.125:bs=-0.125',
      );
      expect(const FilterSettings().adjustChain, isNull);
      expect(const FilterSettings().ffmpegChain, isNull);
    });

    test('adjustIsNeutral needs all eight at their defaults', () {
      expect(const FilterSettings().adjustIsNeutral, isTrue);
      expect(
        const FilterSettings(highlights: 1).adjustIsNeutral,
        isFalse,
      );
      expect(
        const FilterSettings(shadows: -1).adjustIsNeutral,
        isFalse,
      );
      expect(const FilterSettings(tint: 1).adjustIsNeutral, isFalse);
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

    test('LUT and the colour-depth sliders round-trip', () {
      const look = FilterSettings(
        lutPath: '/luts/lut_1_warm.cube',
        lutName: 'warm.cube',
        intensity: 0.7,
        highlights: 40,
        shadows: -30,
        tint: 15,
      );
      final restored = FilterSettings.fromJson(look.toJson());
      expect(restored.toJson(), look.toJson());
      expect(restored.lutPath, '/luts/lut_1_warm.cube');
      expect(restored.lutName, 'warm.cube');
      expect(restored.highlights, 40);
      expect(restored.shadows, -30);
      expect(restored.tint, 15);
    });

    test('a save from before the LUT/depth keys loads cleanly', () {
      // The pre-depth-wave shape: no lutPath/lutName and no
      // highlights/shadows/tint keys. The look must load with no
      // LUT and the new sliders at neutral.
      final restored = FilterSettings.fromJson(const {
        'preset': 'food',
        'intensity': 0.6,
        'brightness': 0.0,
        'contrast': 1.0,
        'saturation': 1.0,
        'sharpen': 40.0,
        'warmth': -20.0,
      });
      expect(restored.preset, VideoFilterPreset.food);
      expect(restored.hasLut, isFalse);
      expect(restored.lutPath, isNull);
      expect(restored.lutName, '');
      expect(restored.highlights, 0);
      expect(restored.shadows, 0);
      expect(restored.tint, 0);
    });
  });

  group('character', () {
    test('dose 0: the bundle is absent and every chain stays legacy', () {
      // No preset, no Character: no graded branch, no chain at all —
      // the exact pre-Character behaviour.
      const look = FilterSettings();
      expect(look.character, 0);
      expect(look.characterChain, isNull);
      expect(look.gradedChain, isNull);
      expect(look.ffmpegChain, isNull);
      // A preset with no Character: the graded branch is the preset
      // chain alone, byte-identical to before Character existed.
      const graded = FilterSettings(preset: VideoFilterPreset.warm);
      expect(graded.characterChain, isNull);
      expect(graded.gradedChain, graded.presetChain);
      expect(graded.ffmpegChain, graded.presetChain);
    });

    test('the bundle chain scales with the dose (fade, tilt, grain)',
        () {
      // Half dose: black lift 0.18·0.5 = 0.09, contrast
      // 1 + 0.15·0.5 = 1.075, grain (20·0.5) = 10.
      expect(
        const FilterSettings(character: 0.5).characterChain,
        "curves=master='0/0.09 1/1',eq=contrast=1.075"
        ',noise=alls=10:allf=t',
      );
      // Full dose: lift 0.18, contrast 1.15, grain 20.
      expect(
        const FilterSettings(character: 1).characterChain,
        "curves=master='0/0.18 1/1',eq=contrast=1.15"
        ',noise=alls=20:allf=t',
      );
      // A whisper of a dose: the grain rounds to 0 and is omitted —
      // the fade and tilt still apply.
      expect(
        const FilterSettings(character: 0.02).characterChain,
        "curves=master='0/0.004 1/1',eq=contrast=1.003",
      );
    });

    test('the bundle rides INSIDE the graded branch, after the grade',
        () {
      // Character alone forms the branch (no grade needed).
      const solo = FilterSettings(character: 1);
      expect(solo.gradedChain, solo.characterChain);
      expect(solo.ffmpegChain, solo.characterChain);
      // Preset + Character: preset first, bundle after it.
      const look =
          FilterSettings(preset: VideoFilterPreset.warm, character: 1);
      expect(
        look.gradedChain,
        'eq=saturation=1.15,colorbalance=rs=0.12:gs=0.04:bs=-0.10'
        ",curves=master='0/0.18 1/1',eq=contrast=1.15"
        ',noise=alls=20:allf=t',
      );
      // LUT + Character: the same composition over the LUT chain.
      const lut = FilterSettings(
        lutPath: '/luts/warm.cube',
        lutName: 'warm.cube',
        character: 0.5,
      );
      expect(
        lut.gradedChain,
        'lut3d=/luts/warm.cube'
        ",curves=master='0/0.09 1/1',eq=contrast=1.075"
        ',noise=alls=10:allf=t',
      );
      // Adjustments still apply AFTER the whole graded branch.
      const adjusted = FilterSettings(character: 1, brightness: 0.1);
      expect(adjusted.ffmpegChain,
          startsWith('${adjusted.characterChain},'));
      expect(adjusted.ffmpegChain, contains('brightness=0.1'));
    });

    test('character survives the JSON round trip; old saves load at 0',
        () {
      const look = FilterSettings(character: 0.7);
      final restored = FilterSettings.fromJson(look.toJson());
      expect(restored.character, 0.7);
      // A save from before Character existed has no key at all.
      final legacy = FilterSettings.fromJson(const {
        'preset': 'warm',
        'intensity': 0.8,
        'brightness': 0.0,
        'contrast': 1.0,
        'saturation': 1.0,
      });
      expect(legacy.character, 0);
      expect(legacy.characterChain, isNull);
    });
  });

  group('levels (wave 22)', () {
    test('the trio defaults to 0 and contributes no chain at all', () {
      // The byte-identical promise: a look with the Levels trio at
      // its defaults produces exactly the chain it always has —
      // here, none.
      const look = FilterSettings();
      expect(look.blackPoint, 0);
      expect(look.midtones, 0);
      expect(look.whitePoint, 0);
      expect(look.levelsChain, isNull);
      expect(look.adjustChain, isNull);
      expect(look.adjustIsNeutral, isTrue);
      expect(look.ffmpegChain, isNull);
    });

    test('black point +100 compiles to the verified lift curve', () {
      // Output black rises to 0.2, the rest of the ramp stretches
      // linearly over it — the exact points measured on the real
      // binary's grey ramp (10-grey lifted to 59, 245-grey to 247).
      const look = FilterSettings(blackPoint: 100);
      expect(
        look.levelsChain,
        "curves=master='0/0.2 0.25/0.4 0.5/0.6 0.75/0.8 1/1'",
      );
      // Alone among the adjustments, it IS the whole adjust chain.
      expect(look.adjustChain, look.levelsChain);
      expect(look.adjustIsNeutral, isFalse);
    });

    test('white point -100 compiles to the verified pull-down curve',
        () {
      // Output white falls to 0.8 (245-grey measured down to 196).
      const look = FilterSettings(whitePoint: -100);
      expect(
        look.levelsChain,
        "curves=master='0/0 0.25/0.2 0.5/0.4 0.75/0.6 1/0.8'",
      );
    });

    test('midtones +100 compiles to the gamma-2 lift curve', () {
      // Gamma 2.0: the square-root curve (128-grey measured up to
      // 180), both ends pinned.
      const look = FilterSettings(midtones: 100);
      expect(
        look.levelsChain,
        "curves=master='0/0 0.25/0.5 0.5/0.707 0.75/0.866 1/1'",
      );
    });

    test('the negative directions crush, blow and deepen', () {
      // Black point -100: input black 0.2 — tones below it land on
      // 0, the ramp above compresses (the points stay ordered and
      // inside 0..1).
      final crush = const FilterSettings(blackPoint: -100).levelsChain!;
      expect(crush, startsWith("curves=master='0/0 0.25/"));
      expect(crush, endsWith("1/1'"));
      // White point +100: input white 0.8 — the top of the ramp
      // reaches 1 early.
      final blow = const FilterSettings(whitePoint: 100).levelsChain!;
      expect(blow, startsWith("curves=master='0/0 "));
      expect(blow, endsWith("1/1'"));
      // Midtones -100: gamma 0.5 — the square curve, mid-grey at
      // a quarter (0.5 -> 0.25 in the remap).
      final deepen = const FilterSettings(midtones: -100).levelsChain!;
      expect(deepen, contains('0.5/0.25'));
    });

    test('levels runs FIRST in the adjust chain; the rest keep '
        'their order', () {
      // Levels ahead of the eq, the tone curve and the rest: the
      // range is set before the finer stages work on it, and every
      // older stage keeps its position relative to the others.
      const look = FilterSettings(
        blackPoint: 100,
        brightness: 0.1,
        highlights: 50,
        sharpen: 50,
        warmth: 25,
        tint: -50,
      );
      final chain = look.adjustChain!;
      // The full expected chain, in order.
      expect(
        chain,
        "curves=master='0/0.2 0.25/0.4 0.5/0.6 0.75/0.8 1/1'"
        ',eq=brightness=0.1:contrast=1:saturation=1'
        ",curves=master='0/0 0.25/0.25 0.5/0.5 0.75/0.85 1/1'"
        ',unsharp=5:5:1'
        ',colorbalance=rs=0.125:bs=-0.125'
        ',colorbalance=gs=0.1:gm=0.1:gh=0.1',
      );
    });

    test('levels and a preset: the grade still leads the chain', () {
      const look = FilterSettings(
        preset: VideoFilterPreset.vivid,
        whitePoint: -100,
      );
      expect(
        look.ffmpegChain,
        'eq=contrast=1.15:saturation=1.45'
        ",curves=master='0/0 0.25/0.2 0.5/0.4 0.75/0.6 1/0.8'",
      );
    });

    test('the trio round-trips through JSON; old saves load at 0',
        () {
      const look = FilterSettings(
        blackPoint: -40,
        midtones: 65,
        whitePoint: 20,
      );
      final restored = FilterSettings.fromJson(look.toJson());
      expect(restored.toJson(), look.toJson());
      expect(restored.blackPoint, -40);
      expect(restored.midtones, 65);
      expect(restored.whitePoint, 20);
      // A save from before Levels existed has none of the keys.
      final legacy = FilterSettings.fromJson(const {
        'preset': 'vivid',
        'brightness': 0.1,
        'contrast': 1.0,
        'saturation': 1.0,
      });
      expect(legacy.blackPoint, 0);
      expect(legacy.midtones, 0);
      expect(legacy.whitePoint, 0);
      expect(legacy.levelsChain, isNull);
    });

    test('copyWith moves only the Levels fields it is given', () {
      const look = FilterSettings(blackPoint: 10, brightness: 0.2);
      final moved = look.copyWith(midtones: -30, whitePoint: 45);
      expect(moved.blackPoint, 10);
      expect(moved.midtones, -30);
      expect(moved.whitePoint, 45);
      // Untouched fields ride along exactly.
      expect(moved.brightness, 0.2);
    });
  });
}
