// video_filter.dart — the project's colour look: one preset grade plus
// three hand adjustments (brightness / contrast / saturation).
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

// The whole colour look of a project: a preset plus the three slider
// adjustments. Immutable, like every other model value in this app.
class FilterSettings {
  // Which named grade is applied (none = no preset chain).
  final VideoFilterPreset preset;

  // Brightness adjustment, -0.3..0.3; 0 is neutral (no change).
  final double brightness;

  // Contrast adjustment, 0.7..1.5; 1 is neutral (no change).
  final double contrast;

  // Saturation adjustment, 0..2; 1 is neutral (no change).
  final double saturation;

  const FilterSettings({
    this.preset = VideoFilterPreset.none,
    this.brightness = 0,
    this.contrast = 1,
    this.saturation = 1,
  });

  // The slider ranges, named once so the state (clamping) and the UI
  // (slider min/max) can never disagree about them.
  static const double brightnessMin = -0.3;
  static const double brightnessMax = 0.3;
  static const double contrastMin = 0.7;
  static const double contrastMax = 1.5;
  static const double saturationMin = 0;
  static const double saturationMax = 2;

  // True when all three sliders sit at their neutral values, meaning
  // the adjustments contribute nothing and no eq filter is needed.
  bool get slidersAreNeutral =>
      brightness == 0 && contrast == 1 && saturation == 1;

  // The full ffmpeg video filter chain for this look, or null when the
  // look changes nothing (no preset and neutral sliders) — the builder
  // then leaves the segment chain untouched. When BOTH a preset and
  // slider adjustments exist, the preset chain comes first and one
  // combined eq= with all three adjustments is appended after it.
  String? get ffmpegChain {
    // The chain pieces, in application order.
    final parts = <String>[];
    // The preset's own chain, when a preset is chosen.
    if (preset.chain.isNotEmpty) parts.add(preset.chain);
    // The sliders as ONE eq filter, only when at least one slider has
    // been moved off neutral.
    if (!slidersAreNeutral) {
      parts.add(
        'eq=brightness=${_eqValue(brightness)}'
        ':contrast=${_eqValue(contrast)}'
        ':saturation=${_eqValue(saturation)}',
      );
    }
    // Nothing to apply: the builder adds nothing.
    if (parts.isEmpty) return null;
    // Preset and adjustment chains join into one comma chain.
    return parts.join(',');
  }

  // This look as a plain JSON map for the project auto-save: the
  // preset by enum name, the three adjustments as plain numbers.
  Map<String, dynamic> toJson() {
    return {
      'preset': preset.name,
      'brightness': brightness,
      'contrast': contrast,
      'saturation': saturation,
    };
  }

  // Rebuilds a look from its toJson map. Throws on a missing or
  // wrongly-typed field (the project store treats that as an
  // unreadable save); an unknown preset NAME falls back to none,
  // the same damaged-value habit as the defaults store.
  factory FilterSettings.fromJson(Map<String, dynamic> json) {
    return FilterSettings(
      preset: VideoFilterPreset.values.firstWhere(
        (p) => p.name == json['preset'],
        orElse: () => VideoFilterPreset.none,
      ),
      brightness: (json['brightness'] as num).toDouble(),
      contrast: (json['contrast'] as num).toDouble(),
      saturation: (json['saturation'] as num).toDouble(),
    );
  }

  // Returns a copy with the given fields changed (preset and/or any of
  // the three adjustments).
  FilterSettings copyWith({
    VideoFilterPreset? preset,
    double? brightness,
    double? contrast,
    double? saturation,
  }) {
    return FilterSettings(
      preset: preset ?? this.preset,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
    );
  }
}
