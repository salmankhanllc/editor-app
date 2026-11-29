// video_filter.dart — the project's colour look: one preset grade
// (applied at a chosen intensity) plus five hand adjustments
// (brightness / contrast / saturation / sharpen / warmth).
//
// The look is PROJECT-wide (it applies to every clip in the export, the
// way a CapCut filter covers the whole video) and it lives on the
// Project value, so changing it is an ordinary undoable edit. This file
// only DESCRIBES the look and turns it into an ffmpeg filter chain; the
// command builder is what actually puts the chain into the export.
//
// Every preset chain below was verified against the real ffmpeg 8.x
// binary before being written here — filter names and options are the
// exact spellings that ffmpeg accepts.

// The named one-tap grades. [chain] is the ffmpeg video filter chain
// for the preset (empty for "no filter").
enum VideoFilterPreset {
  // No grade at all — the picture exports exactly as recorded.
  none('None', ''),

  // The owner's signature grade: brighter, punchier, lightly sharpened.
  brightClean(
    'Bright Clean',
    'eq=brightness=0.06:contrast=1.12:saturation=1.18'
        ',unsharp=5:5:0.8:5:5:0.0',
  ),

  // Strong colour and contrast for dull footage.
  vivid('Vivid', 'eq=contrast=1.15:saturation=1.45'),

  // A warm push: reds up, blues down.
  warm(
    'Warm',
    'eq=saturation=1.15,colorbalance=rs=0.12:gs=0.04:bs=-0.10',
  ),

  // A cool push: blues up, reds down.
  cool(
    'Cool',
    'eq=saturation=1.10,colorbalance=rs=-0.08:gs=0.02:bs=0.12',
  ),

  // All colour removed.
  blackAndWhite('Black & White', 'hue=s=0'),

  // Softer, faded colours with darkened corners.
  vintage(
    'Vintage',
    'eq=contrast=0.92:saturation=0.65:brightness=0.05,vignette=PI/5',
  ),

  // A moodier, darker grade.
  dark('Dark', 'eq=brightness=-0.07:contrast=1.15:saturation=0.95'),

  // Animated film grain over slightly faded colours — the "shot on
  // film" finish. noise allf=t makes the grain move every frame.
  filmGrain(
    'Film Grain',
    'noise=alls=18:allf=t,eq=saturation=0.85:contrast=1.05',
  ),

  // A colour-fringe glitch: the blue and red colour planes are pulled
  // apart sideways. (ffmpeg's rgbshift filter is absent from the
  // build this app targets, so chromashift does the same job — its
  // cbh/crh options shift exactly those two planes.)
  glitch('Glitch', 'chromashift=cbh=6:crh=-6'),

  // A soft, hazy dream: a light blur plus a gentle brightness and
  // colour lift.
  softDream(
    'Soft Dream',
    'gblur=sigma=2,eq=brightness=0.04:saturation=1.15',
  ),

  // The classic sepia tone: the standard sepia channel matrix.
  sepia(
    'Sepia',
    'colorchannelmixer=.393:.769:.189:0:.349:.686:.168:0'
        ':.272:.534:.131:0',
  ),

  // A faded, film-like finish: contrast pulled down, blacks lifted
  // (the brightness push), midtones opened up by the gamma lift —
  // the washed "old photo" look.
  fade(
    'Fade',
    'eq=contrast=0.88:brightness=0.07:gamma=1.15',
  ),

  // Golden hour: a strong warm push (reds up, blues down) with
  // richer colour and a gentle brightness lift — late-afternoon
  // sunlight over any footage.
  goldenHour(
    'Golden Hour',
    'colorbalance=rs=0.15:gs=0.05:bs=-0.15'
        ',eq=saturation=1.2:contrast=1.05:brightness=0.03',
  ),

  // A second, softer black & white: all colour removed like Mono's
  // harder sibling above, but with contrast eased and a small
  // brightness lift so faces stay gentle instead of gritty.
  mono(
    'Mono',
    'hue=s=0,eq=contrast=0.95:brightness=0.03',
  ),

  // Food shots: strong saturation and contrast with a warm push,
  // so curries, grills and desserts look rich instead of flat.
  food(
    'Food',
    'eq=saturation=1.35:contrast=1.08,colorbalance=rs=0.08:bs=-0.08',
  ),

  // Night: for dark clips — a brightness and gamma lift opens the
  // shadows, with a blue push for the night-time feel.
  night(
    'Night',
    'eq=brightness=0.10:gamma=1.3,colorbalance=rs=-0.04:bs=0.12',
  );

  // Enums with fields need a const constructor.
  const VideoFilterPreset(this.label, this.chain);

  // The name shown on the preset chip in the Filters panel.
  final String label;

  // The ffmpeg filter chain for this preset ('' when there is none).
  final String chain;
}

// Formats one eq value the way the tests (and ffmpeg) expect: up to
// three decimals, no trailing zeros — 1.0 prints as "1", 0.1 as "0.1",
// -0.25 as "-0.25". Slider doubles carry float dust (0.30000000000004),
// so the value is rounded to three decimals first.
String _eqValue(double value) {
  // Round to three decimals and print with exactly three.
  var text = value.toStringAsFixed(3);
  // Strip trailing zeros, then a bare trailing dot if one is left.
  text = text.replaceFirst(RegExp(r'0+$'), '');
  text = text.replaceFirst(RegExp(r'\.$'), '');
  // A value that rounded to zero must print "0", never "-0" or "".
  if (text.isEmpty || text == '-0') return '0';
  return text;
}

// The whole colour look of a project: a preset plus the five slider
// adjustments. Immutable, like every other model value in this app.
class FilterSettings {
  // Which named grade is applied (none = no preset chain).
  final VideoFilterPreset preset;

  // How strongly the preset is applied, 0.0–1.0 (the Filters panel
  // shows it as 0–100%). At 1.0 the preset chain applies exactly as
  // it always has; below that the command builder blends the graded
  // picture with the original at this strength (see the builder's
  // segment chains). It only ever affects the PRESET — the sliders
  // below always apply in full, after the blend.
  final double intensity;

  // Brightness adjustment, -0.3..0.3; 0 is neutral (no change).
  final double brightness;

  // Contrast adjustment, 0.7..1.5; 1 is neutral (no change).
  final double contrast;

  // Saturation adjustment, 0..2; 1 is neutral (no change).
  final double saturation;

  // Sharpen adjustment, 0..100 in the panel's units; 0 is off (the
  // export adds nothing). In the chain it becomes an unsharp whose
  // amount is this value mapped to 0.0–2.0 (see [adjustChain]).
  final double sharpen;

  // Warmth adjustment, -50..+50; 0 is neutral. Positive warms the
  // picture (reds up, blues down), negative cools it. In the chain
  // it becomes a colorbalance whose shift is this value / 200.
  final double warmth;

  const FilterSettings({
    this.preset = VideoFilterPreset.none,
    this.intensity = 1,
    this.brightness = 0,
    this.contrast = 1,
    this.saturation = 1,
    this.sharpen = 0,
    this.warmth = 0,
  });

  // The slider ranges, named once so the state (clamping) and the UI
  // (slider min/max) can never disagree about them.
  static const double brightnessMin = -0.3;
  static const double brightnessMax = 0.3;
  static const double contrastMin = 0.7;
  static const double contrastMax = 1.5;
  static const double saturationMin = 0;
  static const double saturationMax = 2;
  static const double sharpenMin = 0;
  static const double sharpenMax = 100;
  static const double warmthMin = -50;
  static const double warmthMax = 50;

  // True when all three sliders sit at their neutral values, meaning
  // the adjustments contribute nothing and no eq filter is needed.
  bool get slidersAreNeutral =>
      brightness == 0 && contrast == 1 && saturation == 1;

  // The preset's own chain alone (null when no preset is chosen).
  // The builder needs it separately from the sliders when intensity
  // is below full: the preset is what gets blended with the
  // original, and the sliders then apply after the blend.
  String? get presetChain => preset.chain.isEmpty ? null : preset.chain;

  // True when ALL FIVE adjustments sit at their neutral values —
  // the three eq sliders plus sharpen off and warmth centred. Only
  // then does the look contribute nothing beyond the preset.
  bool get adjustIsNeutral => slidersAreNeutral && sharpen == 0 && warmth == 0;

  // The five hand adjustments as one chain (null when all five are
  // neutral), in application order: the combined eq first, then the
  // sharpen unsharp (its amount is the 0..100 slider mapped onto
  // 0.0–2.0), then the warmth colorbalance (its shift is the
  // -50..+50 slider divided by 200, reds and blues pushed in
  // opposite directions). Each piece is omitted entirely at its
  // neutral value, so a look with no adjustments moved produces
  // exactly the chain it always has.
  String? get adjustChain {
    // The pieces, in application order.
    final parts = <String>[];
    // The three eq sliders as ONE eq filter, only when at least one
    // of them has been moved off neutral.
    if (!slidersAreNeutral) {
      parts.add(
        'eq=brightness=${_eqValue(brightness)}'
        ':contrast=${_eqValue(contrast)}'
        ':saturation=${_eqValue(saturation)}',
      );
    }
    // Sharpen: a 5x5 unsharp whose amount follows the slider.
    if (sharpen != 0) {
      parts.add('unsharp=5:5:${_eqValue(sharpen / 50)}');
    }
    // Warmth: reds move with the slider, blues against it.
    if (warmth != 0) {
      final shift = warmth / 200;
      parts.add(
        'colorbalance=rs=${_eqValue(shift)}:bs=${_eqValue(-shift)}',
      );
    }
    // Nothing moved: no adjustment chain at all.
    if (parts.isEmpty) return null;
    return parts.join(',');
  }

  // The full ffmpeg video filter chain for this look, or null when the
  // look changes nothing (no preset and all adjustments neutral) —
  // the builder then leaves the segment chain untouched. When BOTH a
  // preset and adjustments exist, the preset chain comes first and
  // the adjustment chain is appended after it.
  // This is the chain for FULL intensity; below full intensity the
  // builder composes presetChain + blend + adjustChain itself.
  String? get ffmpegChain {
    // The chain pieces, in application order.
    final parts = <String>[];
    // The preset's own chain, when a preset is chosen.
    if (preset.chain.isNotEmpty) parts.add(preset.chain);
    // The hand adjustments, when any of the five has moved.
    final adjust = adjustChain;
    if (adjust != null) parts.add(adjust);
    // Nothing to apply: the builder adds nothing.
    if (parts.isEmpty) return null;
    // Preset and adjustment chains join into one comma chain.
    return parts.join(',');
  }

  // This look as a plain JSON map for the project auto-save: the
  // preset by enum name, the intensity and the five adjustments as
  // plain numbers.
  Map<String, dynamic> toJson() {
    return {
      'preset': preset.name,
      'intensity': intensity,
      'brightness': brightness,
      'contrast': contrast,
      'saturation': saturation,
      'sharpen': sharpen,
      'warmth': warmth,
    };
  }

  // Rebuilds a look from its toJson map. Throws on a missing or
  // wrongly-typed field (the project store treats that as an
  // unreadable save); an unknown preset NAME falls back to none,
  // the same damaged-value habit as the defaults store. The newer
  // keys (intensity, sharpen, warmth) are read leniently (absent =
  // their defaults): saves written before they existed must still
  // load.
  factory FilterSettings.fromJson(Map<String, dynamic> json) {
    return FilterSettings(
      preset: VideoFilterPreset.values.firstWhere(
        (p) => p.name == json['preset'],
        orElse: () => VideoFilterPreset.none,
      ),
      intensity: (json['intensity'] as num?)?.toDouble() ?? 1,
      brightness: (json['brightness'] as num).toDouble(),
      contrast: (json['contrast'] as num).toDouble(),
      saturation: (json['saturation'] as num).toDouble(),
      sharpen: (json['sharpen'] as num?)?.toDouble() ?? 0,
      warmth: (json['warmth'] as num?)?.toDouble() ?? 0,
    );
  }

  // Returns a copy with the given fields changed (preset, intensity
  // and/or any of the five adjustments).
  FilterSettings copyWith({
    VideoFilterPreset? preset,
    double? intensity,
    double? brightness,
    double? contrast,
    double? saturation,
    double? sharpen,
    double? warmth,
  }) {
    return FilterSettings(
      preset: preset ?? this.preset,
      intensity: intensity ?? this.intensity,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
      sharpen: sharpen ?? this.sharpen,
      warmth: warmth ?? this.warmth,
    );
  }
}
