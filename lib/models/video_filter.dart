// video_filter.dart — the project's colour look: one grade source
// (a named preset OR an imported .cube LUT — one slot, two sources,
// applied at a chosen intensity), the Character bundle dosed inside
// that grade (a fixed fade + contrast-tilt + grain recipe — VSCO's
// second dose axis, VSCO-TEARDOWN.md VS3), plus eleven hand
// adjustments (brightness / contrast / saturation / highlights /
// shadows / sharpen / warmth / tint, and the wave-22 Levels trio:
// black point / midtones / white point).
//
// The look is PROJECT-wide (it applies to every clip in the export, the
// way a CapCut filter covers the whole video) and it lives on the
// Project value, so changing it is an ordinary undoable edit. This file
// only DESCRIBES the look and turns it into an ffmpeg filter chain; the
// command builder is what actually puts the chain into the export.
//
// Every preset chain below was verified against the real ffmpeg 8.x
// binary before being written here — filter names and options are the
// exact spellings that ffmpeg accepts. The same holds for the LUT
// chain and the highlights/shadows/tint chains further down: each was
// rendered through the real binary (a grey ramp for the tone curve, a
// neutral grey patch for the tint, a real sample .cube for the LUT,
// including from a path full of spaces and quotes) before it was
// allowed in here. The Levels chain below joins that list: its
// curves points were sampled from the levels remap and measured on
// the same grey ramp (see [FilterSettings.levelsChain]).

// Only for the Levels remap's gamma power — everything else in
// this file is plain arithmetic.
import 'dart:math' as math;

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
  ),

  // Cinema (wave 87, the Cinema style's grade): the Warm
  // preset's own colour balance (reds up, greens a touch up,
  // blues down) with a gentle contrast lift and slightly
  // richer colour — the warm film finish. Verified against
  // the real binary like every chain above.
  cinema(
    'Cinema',
    'colorbalance=rs=0.12:gs=0.04:bs=-0.10'
        ',eq=contrast=1.08:saturation=1.12',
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

// Escapes a file path for use as an ffmpeg filter argument (the
// lut3d file below), in the two levels ffmpeg's parser applies —
// and WITHOUT wrapping quotes, which the real binary showed do
// not protect the path's special characters the way one expects:
//
//   * level 1, the filter-option parser: backslash, apostrophe
//     and the option separator ":" each take a backslash;
//   * level 2, the filter-graph parser: in that result, every
//     backslash, apostrophe, bracket, comma, semicolon and space
//     takes a backslash — including the backslashes level 1 added.
//
// Verified against the real binary with a path containing spaces,
// an apostrophe, a colon, brackets, a comma and a semicolon, in a
// plain -vf chain and inside a filter_complex blend: the LUT at
// the end of that path applied. A plain path (no special
// characters) passes through unchanged.
String _escapeFilterPath(String path) {
  // Level 1: the option parser's three specials.
  final level1 = path
      .replaceAll('\\', '\\\\')
      .replaceAll("'", "\\'")
      .replaceAll(':', '\\:');
  // The graph parser's specials, as a set for the per-char pass.
  const specials = {'\\', "'", '[', ']', ',', ';', ' '};
  // Level 2: backslash-escape every special in the level-1 text.
  final out = StringBuffer();
  for (final ch in level1.split('')) {
    if (specials.contains(ch)) out.write('\\');
    out.write(ch);
  }
  return out.toString();
}

// The whole colour look of a project: one grade source (preset or
// LUT), the Character dose inside that grade, plus the eleven
// slider adjustments. Immutable, like every other model value in
// this app.
class FilterSettings {
  // Which named grade is applied (none = no preset chain). A loaded
  // LUT takes this preset's place — choosing one source clears the
  // other (see [lutPath]); the state enforces that, so a stored
  // look never carries both.
  final VideoFilterPreset preset;

  // Path of the imported .cube LUT file (null = no LUT). The file
  // itself lives in the app's own storage (see storage/lut_store):
  // the importer copied it there, so this path stays valid for as
  // long as the project does. The export only reads it.
  final String? lutPath;

  // Display name of the LUT file (usually its original file name),
  // shown on its Filters panel tile. Empty when no LUT is loaded.
  final String lutName;

  // How strongly the grade (preset or LUT) is applied, 0.0–1.0
  // (the Filters panel shows it as 0–100%). At 1.0 the grade chain
  // applies exactly as written; below that the command builder
  // blends the graded picture with the original at this strength
  // (see the builder's segment chains). It only ever affects the
  // GRADE — the sliders below always apply in full, after the
  // blend.
  final double intensity;

  // The Character dose, 0.0–1.0 (the Filters panel shows it as
  // 0–100%): a second axis beside Intensity, borrowed from VSCO's
  // Film X presets (VSCO-TEARDOWN.md VS3) — where Intensity doses
  // HOW MUCH of the grade shows, Character doses the grade's film
  // PERSONALITY: a fixed bundle of fade (lifted blacks), a gentle
  // contrast tilt and animated grain, applied INSIDE the graded
  // branch after the preset/LUT chain and before the intensity
  // blend (see [characterChain] for the exact dose mapping). At 0
  // the bundle is absent from the chain entirely, so every legacy
  // chain stays byte-identical. It needs no grade to work: with no
  // preset or LUT chosen, the bundle alone forms the graded
  // branch (and Intensity then doses the bundle itself).
  final double character;

  // Brightness adjustment, -0.3..0.3; 0 is neutral (no change).
  final double brightness;

  // Contrast adjustment, 0.7..1.5; 1 is neutral (no change).
  final double contrast;

  // Saturation adjustment, 0..2; 1 is neutral (no change).
  final double saturation;

  // Highlights adjustment, -100..+100; 0 is neutral. Moves the
  // BRIGHT end of the tone curve (see [adjustChain]): positive
  // brightens the highlights, negative darkens them, and the dark
  // end of the picture stays where it was.
  final double highlights;

  // Shadows adjustment, -100..+100; 0 is neutral. Moves the DARK
  // end of the tone curve: positive lifts the shadows, negative
  // deepens them, and the bright end stays where it was.
  final double shadows;

  // Sharpen adjustment, 0..100 in the panel's units; 0 is off (the
  // export adds nothing). In the chain it becomes an unsharp whose
  // amount is this value mapped to 0.0–2.0 (see [adjustChain]).
  final double sharpen;

  // Warmth adjustment, -50..+50; 0 is neutral. Positive warms the
  // picture (reds up, blues down), negative cools it. In the chain
  // it becomes a colorbalance whose shift is this value / 200.
  final double warmth;

  // Tint adjustment, -100..+100; 0 is neutral. The green↔magenta
  // axis (warmth's red↔blue twin): positive pushes the picture
  // toward magenta, negative toward green. In the chain it becomes
  // a colorbalance on the green channel whose shift is this
  // value / 500 (see [adjustChain]).
  final double tint;

  // Levels — black point, -100..+100; 0 is neutral. The Levels
  // trio (this, [midtones], [whitePoint]) is the classic levels
  // tool's three controls, compiled to ONE curves filter (see
  // [levelsChain] for the measured mapping — ffmpeg 8.1.2 has NO
  // levels filter, verified with `ffmpeg -h filter=levels`:
  // "Unknown filter 'levels'"). Positive black point LIFTS the
  // picture's blacks (the output black point rises, up to 0.2 at
  // +100 — the faded floor); negative CRUSHES the shadows (the
  // input black point rises to 0.2 at −100, so near-blacks fall
  // to true black).
  final int blackPoint;

  // Levels — midtones (gamma), -100..+100; 0 is neutral. Maps to
  // a gamma of 0.5..2.0 in the levels remap: positive lifts the
  // middle tones (gamma up to 2.0 at +100), negative deepens
  // them (down to 0.5 at −100); the black and white ends stay
  // where the other two sliders put them.
  final int midtones;

  // Levels — white point, -100..+100; 0 is neutral. Positive
  // LOWERS the input white point (down to 0.8 at +100), so
  // bright tones reach full white sooner; negative lowers the
  // OUTPUT white point (to 0.8 at −100), pulling near-whites
  // down — the rescue for blown highlights.
  final int whitePoint;

  const FilterSettings({
    this.preset = VideoFilterPreset.none,
    this.lutPath,
    this.lutName = '',
    this.intensity = 1,
    this.character = 0,
    this.brightness = 0,
    this.contrast = 1,
    this.saturation = 1,
    this.highlights = 0,
    this.shadows = 0,
    this.sharpen = 0,
    this.warmth = 0,
    this.tint = 0,
    this.blackPoint = 0,
    this.midtones = 0,
    this.whitePoint = 0,
  });

  // The slider ranges, named once so the state (clamping) and the UI
  // (slider min/max) can never disagree about them.
  static const double brightnessMin = -0.3;
  static const double brightnessMax = 0.3;
  static const double contrastMin = 0.7;
  static const double contrastMax = 1.5;
  static const double saturationMin = 0;
  static const double saturationMax = 2;
  static const double highlightsMin = -100;
  static const double highlightsMax = 100;
  static const double shadowsMin = -100;
  static const double shadowsMax = 100;
  static const double sharpenMin = 0;
  static const double sharpenMax = 100;
  static const double warmthMin = -50;
  static const double warmthMax = 50;
  static const double tintMin = -100;
  static const double tintMax = 100;
  // The Levels trio's ranges (whole numbers — the panel's sliders
  // step through them one by one, like the Fix denoise dose).
  static const int blackPointMin = -100;
  static const int blackPointMax = 100;
  static const int midtonesMin = -100;
  static const int midtonesMax = 100;
  static const int whitePointMin = -100;
  static const int whitePointMax = 100;

  // True when all three eq sliders sit at their neutral values,
  // meaning those adjustments contribute nothing and no eq filter
  // is needed.
  bool get slidersAreNeutral =>
      brightness == 0 && contrast == 1 && saturation == 1;

  // True when a LUT file is loaded as the grade source.
  bool get hasLut => lutPath != null;

  // The preset's own chain alone (null when no preset is chosen).
  // The builder needs it separately from the sliders when intensity
  // is below full: the grade is what gets blended with the
  // original, and the sliders then apply after the blend.
  String? get presetChain => preset.chain.isEmpty ? null : preset.chain;

  // The LUT's chain alone (null when no LUT is loaded): one lut3d
  // filter reading the imported file, its path escaped for the
  // filter parser (see _escapeFilterPath). If the ffmpeg build
  // running the export has no lut3d, the render fails with that
  // build's own error — the chain is never faked or substituted.
  String? get lutChain {
    // The stored LUT file (null = no LUT, no chain).
    final path = lutPath;
    if (path == null) return null;
    return 'lut3d=${_escapeFilterPath(path)}';
  }

  // The grade's chain, from whichever source holds the grade slot:
  // the LUT when one is loaded, otherwise the preset. This is the
  // chain the builders blend at partial intensity and the one
  // ffmpegChain puts first at full intensity.
  String? get gradeChain => lutChain ?? presetChain;

  // The Character bundle's chain (null at dose 0): the fixed
  // fade + contrast-tilt + grain recipe, every part scaled by the
  // one dose c = [character] (0–1):
  //
  //   * fade — a two-point curves lift of the black point:
  //     black maps to 0.18·c (at full dose pure black comes out
  //     at about 18% grey — the washed, filmic floor), white
  //     stays at 1, so the lift fades smoothly up the ramp;
  //   * contrast tilt — eq contrast 1 + 0.15·c: a gentle punch
  //     that keeps the faded picture from going flat (the faded
  //     blacks plus punchy mids ARE the film-stock personality);
  //   * grain — the noise filter at strength (20·c) rounded,
  //     temporally animated (allf=t, the Film Grain preset's own
  //     spelling) so the grain lives frame to frame; omitted
  //     when the rounded strength is 0 (a dose under 0.025),
  //     where it could not be seen anyway.
  //
  // Order is fade, tilt, grain: the grain lands ON the graded
  // picture, the way film grain sits in the emulsion. The whole
  // bundle was verified against the real ffmpeg before it was
  // written here: on a black / mid-grey test frame the black
  // half's mean rose 0 → 12.7 → 31.1 and the grey half's pixel
  // spread (the grain) rose 0 → 3.1 → 12.9 as the dose went
  // 0 → 0.5 → 1.
  String? get characterChain {
    // Dose 0: the bundle is not in the chain at all.
    if (character <= 0) return null;
    // The dose, pinned to the range the field promises.
    final c = character.clamp(0.0, 1.0).toDouble();
    // The bundle's pieces, in application order.
    final parts = <String>[
      // Fade: the black-point lift (white point untouched).
      "curves=master='0/${_eqValue(0.18 * c)} 1/1'",
      // Contrast tilt: the gentle punch.
      'eq=contrast=${_eqValue(1 + 0.15 * c)}',
    ];
    // Grain: the rounded strength, when it reaches a visible 1.
    final grain = (20 * c).round();
    if (grain > 0) parts.add('noise=alls=$grain:allf=t');
    return parts.join(',');
  }

  // The whole GRADED branch: the grade source's chain (preset or
  // LUT) followed by the Character bundle — the branch the
  // builders blend with the original at partial intensity, and
  // the head of ffmpegChain at full intensity. Null when neither
  // a grade nor any Character is chosen.
  String? get gradedChain {
    // The branch's pieces, in application order.
    final parts = <String>[];
    // The grade source (preset or LUT), when one holds the slot.
    final grade = gradeChain;
    if (grade != null) parts.add(grade);
    // The Character bundle, when its dose is above zero.
    final bundle = characterChain;
    if (bundle != null) parts.add(bundle);
    // Neither: no graded branch at all.
    if (parts.isEmpty) return null;
    return parts.join(',');
  }

  // True when ALL ELEVEN adjustments sit at their neutral values.
  // Only then does the look contribute nothing beyond the grade.
  bool get adjustIsNeutral =>
      slidersAreNeutral &&
      highlights == 0 &&
      shadows == 0 &&
      sharpen == 0 &&
      warmth == 0 &&
      tint == 0 &&
      blackPoint == 0 &&
      midtones == 0 &&
      whitePoint == 0;

  // The highlights/shadows tone curve as a curves filter, or null
  // when both sliders sit at neutral. The curve runs through five
  // fixed x positions; the shadows slider moves the two dark
  // points (the black point a little, the quarter point more) and
  // the highlights slider the two bright ones, while the middle
  // point never moves — so each slider changes its own end of the
  // ramp and leaves the other end alone (verified on a grey ramp
  // through the real binary: shadows +100 took the 32-grey to 79
  // and left the 224-grey within a step; highlights −100 took the
  // 224-grey to 177 and left the 32-grey within a step). Points
  // are clamped into 0..1 so the curve can never fold back on
  // itself at the extremes.
  String? get _toneCurveChain {
    // Both sliders centred: no curve at all.
    if (highlights == 0 && shadows == 0) return null;
    // The sliders as -1..+1 strengths.
    final s = shadows / 100;
    final h = highlights / 100;
    // Pins a computed point inside the curve's 0..1 world.
    double pin(double v) => v.clamp(0.0, 1.0).toDouble();
    // The five points' heights: dark pair from the shadows
    // slider, bright pair from the highlights slider.
    final y0 = pin(s * 0.10);
    final y25 = pin(0.25 + s * 0.20);
    final y75 = pin(0.75 + h * 0.20);
    final y100 = pin(1 + h * 0.10);
    return "curves=master='0/${_eqValue(y0)} 0.25/${_eqValue(y25)} "
        "0.5/0.5 0.75/${_eqValue(y75)} 1/${_eqValue(y100)}'";
  }

  // The Levels trio as one curves filter, or null when all three
  // sliders sit at 0. ffmpeg 8.1.2 has NO levels filter (checked
  // first, per the wave brief: `ffmpeg -h filter=levels` answers
  // "Unknown filter 'levels'"), so the trio compiles to the curves
  // filter instead — the points below are SAMPLES of the exact
  // remap the levels tool performs, taken at the same five x
  // positions the highlights/shadows curve uses, and curves'
  // smooth interpolation between them stays within a step or two
  // of the true remap everywhere (measured on the grey ramp).
  //
  // The remap (the levels tool's own maths — the same formula
  // ffmpeg's levels filter documents for its LUT):
  //
  //     out = outBlack + (outWhite − outBlack)
  //             · clamp((in − inBlack) / (inWhite − inBlack))^(1/γ)
  //
  // with the three sliders mapped onto its five parameters:
  //
  //   * black point +100 → output black 0.2 (blacks LIFT to a
  //     faded floor); black point −100 → input black 0.2 (the
  //     shadows crush to true black);
  //   * white point +100 → input white 0.8 (brights reach full
  //     white sooner); white point −100 → output white 0.8
  //     (near-whites are pulled DOWN);
  //   * midtones −100..+100 → γ 0.5..2.0 (γ = 1 + dose/100 above
  //     zero, 1 + dose/200 below it, so both ends land exactly on
  //     the documented 0.5 and 2.0).
  //
  // Measured on a 0–255 grey ramp through the real binary:
  // black point +100 lifted the 10-grey to 59 while the 245-grey
  // moved only to 247; white point −100 pulled the 245-grey down
  // to 196; midtones +100 lifted the 128-grey to 180 — each
  // slider moves its own part of the ramp, as the tool promises.
  String? get levelsChain {
    // All three centred: no levels stage at all.
    if (blackPoint == 0 && midtones == 0 && whitePoint == 0) {
      return null;
    }
    // The remap's five parameters, from the mapping above. The
    // two black parameters and the two white parameters are
    // one-sided: each slider drives ONE of its pair per direction
    // and leaves the other at its end of the range.
    final inBlack = blackPoint < 0 ? -blackPoint / 100 * 0.2 : 0.0;
    final outBlack = blackPoint > 0 ? blackPoint / 100 * 0.2 : 0.0;
    final inWhite = whitePoint > 0 ? 1 - whitePoint / 100 * 0.2 : 1.0;
    final outWhite = whitePoint < 0 ? 1 + whitePoint / 100 * 0.2 : 1.0;
    // The midtones gamma, 0.5..2.0 over the slider's range.
    final gamma = midtones >= 0
        ? 1 + midtones / 100
        : 1 + midtones / 200;
    // The remap itself, for one input tone 0..1.
    double remap(double x) {
      // The tone's position between the input black/white points,
      // pinned inside them (tones outside the range land on the
      // output ends — that IS the crush/blow the tool promises).
      final t = ((x - inBlack) / (inWhite - inBlack))
          .clamp(0.0, 1.0)
          .toDouble();
      // Gamma in the middle, then stretched over the output range.
      return outBlack + (outWhite - outBlack) * math.pow(t, 1 / gamma);
    }

    // The five sample points, in the tone curve's own spelling.
    final points = <String>[
      for (final x in const [0.0, 0.25, 0.5, 0.75, 1.0])
        '${_eqValue(x)}/${_eqValue(remap(x))}',
    ];
    return "curves=master='${points.join(' ')}'";
  }

  // The eleven hand adjustments as one chain (null when all
  // eleven are neutral), in application order: the Levels remap
  // FIRST (it sets the picture's black/white range and midtone
  // gamma — the primary range correction every editor applies
  // before finer work, so the stages after it work on the ranged
  // picture), then the combined eq, then the highlights/shadows
  // tone curve, then the sharpen unsharp (its amount is the
  // 0..100 slider mapped onto 0.0–2.0), then the warmth
  // colorbalance (its shift is the -50..+50 slider divided by
  // 200, reds and blues pushed in opposite directions), then the
  // tint colorbalance (its shift is the -100..+100 slider divided
  // by 500, applied to the green channel only, against the slider:
  // positive tint REMOVES green, which is what magenta means —
  // verified on a neutral grey patch through the real binary:
  // tint +100 took 128-grey to (128, 92, 128)). Each piece is
  // omitted entirely at its neutral value, so a look with no
  // adjustments moved produces exactly the chain it always has —
  // and every stage keeps the position it has always had relative
  // to the others; Levels only takes the new head slot.
  String? get adjustChain {
    // The pieces, in application order.
    final parts = <String>[];
    // Levels: the range remap, when any of its trio has moved.
    final levels = levelsChain;
    if (levels != null) parts.add(levels);
    // The three eq sliders as ONE eq filter, only when at least one
    // of them has been moved off neutral.
    if (!slidersAreNeutral) {
      parts.add(
        'eq=brightness=${_eqValue(brightness)}'
        ':contrast=${_eqValue(contrast)}'
        ':saturation=${_eqValue(saturation)}',
      );
    }
    // Highlights/shadows: the tone curve, when either has moved.
    final tone = _toneCurveChain;
    if (tone != null) parts.add(tone);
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
    // Tint: the green channel moves AGAINST the slider (positive
    // tint = magenta = less green), in all three tonal ranges so
    // the cast is even across the picture.
    if (tint != 0) {
      final green = -tint / 500;
      parts.add(
        'colorbalance=gs=${_eqValue(green)}'
        ':gm=${_eqValue(green)}:gh=${_eqValue(green)}',
      );
    }
    // Nothing moved: no adjustment chain at all.
    if (parts.isEmpty) return null;
    return parts.join(',');
  }

  // The full ffmpeg video filter chain for this look, or null when
  // the look changes nothing (no grade, no Character and all
  // adjustments neutral) — the builder then leaves the segment
  // chain untouched. When a graded branch and adjustments both
  // exist, the branch comes first and the adjustment chain is
  // appended after it.
  // This is the chain for FULL intensity; below full intensity the
  // builder composes gradedChain + blend + adjustChain itself.
  String? get ffmpegChain {
    // The chain pieces, in application order.
    final parts = <String>[];
    // The graded branch (grade source + Character bundle), when
    // either part of it exists.
    final graded = gradedChain;
    if (graded != null) parts.add(graded);
    // The hand adjustments, when any of the eleven has moved.
    final adjust = adjustChain;
    if (adjust != null) parts.add(adjust);
    // Nothing to apply: the builder adds nothing.
    if (parts.isEmpty) return null;
    // Branch and adjustment chains join into one comma chain.
    return parts.join(',');
  }

  // This look as a plain JSON map for the project auto-save: the
  // preset by enum name, the LUT path/name (the path may be null —
  // the map keeps the key with a null value so the shape never
  // changes, the audio setup's habit), the intensity and the
  // eleven adjustments as plain numbers.
  Map<String, dynamic> toJson() {
    return {
      'preset': preset.name,
      'lutPath': lutPath,
      'lutName': lutName,
      'intensity': intensity,
      'character': character,
      'brightness': brightness,
      'contrast': contrast,
      'saturation': saturation,
      'highlights': highlights,
      'shadows': shadows,
      'sharpen': sharpen,
      'warmth': warmth,
      'tint': tint,
      'blackPoint': blackPoint,
      'midtones': midtones,
      'whitePoint': whitePoint,
    };
  }

  // Rebuilds a look from its toJson map. Throws on a missing or
  // wrongly-typed field (the project store treats that as an
  // unreadable save); an unknown preset NAME falls back to none,
  // the same damaged-value habit as the defaults store. The newer
  // keys (intensity, character, sharpen, warmth, the LUT pair, the
  // highlights/shadows/tint sliders and the Levels trio) are read
  // leniently (absent = their defaults): saves written before
  // they existed must still load.
  factory FilterSettings.fromJson(Map<String, dynamic> json) {
    return FilterSettings(
      preset: VideoFilterPreset.values.firstWhere(
        (p) => p.name == json['preset'],
        orElse: () => VideoFilterPreset.none,
      ),
      lutPath: json['lutPath'] as String?,
      lutName: (json['lutName'] as String?) ?? '',
      intensity: (json['intensity'] as num?)?.toDouble() ?? 1,
      character: (json['character'] as num?)?.toDouble() ?? 0,
      brightness: (json['brightness'] as num).toDouble(),
      contrast: (json['contrast'] as num).toDouble(),
      saturation: (json['saturation'] as num).toDouble(),
      highlights: (json['highlights'] as num?)?.toDouble() ?? 0,
      shadows: (json['shadows'] as num?)?.toDouble() ?? 0,
      sharpen: (json['sharpen'] as num?)?.toDouble() ?? 0,
      warmth: (json['warmth'] as num?)?.toDouble() ?? 0,
      tint: (json['tint'] as num?)?.toDouble() ?? 0,
      blackPoint: (json['blackPoint'] as num?)?.toInt() ?? 0,
      midtones: (json['midtones'] as num?)?.toInt() ?? 0,
      whitePoint: (json['whitePoint'] as num?)?.toInt() ?? 0,
    );
  }

  // Returns a copy with the given fields changed (grade source,
  // intensity and/or any of the eleven adjustments). [clearLut] is
  // the one way to REMOVE the LUT: a plain copyWith cannot express
  // "set lutPath back to null", so clearing is an explicit flag
  // that also empties the display name (the music setup's habit).
  FilterSettings copyWith({
    VideoFilterPreset? preset,
    String? lutPath,
    String? lutName,
    double? intensity,
    double? character,
    double? brightness,
    double? contrast,
    double? saturation,
    double? highlights,
    double? shadows,
    double? sharpen,
    double? warmth,
    double? tint,
    int? blackPoint,
    int? midtones,
    int? whitePoint,
    bool clearLut = false,
  }) {
    return FilterSettings(
      preset: preset ?? this.preset,
      lutPath: clearLut ? null : (lutPath ?? this.lutPath),
      lutName: clearLut ? '' : (lutName ?? this.lutName),
      intensity: intensity ?? this.intensity,
      character: character ?? this.character,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
      highlights: highlights ?? this.highlights,
      shadows: shadows ?? this.shadows,
      sharpen: sharpen ?? this.sharpen,
      warmth: warmth ?? this.warmth,
      tint: tint ?? this.tint,
      blackPoint: blackPoint ?? this.blackPoint,
      midtones: midtones ?? this.midtones,
      whitePoint: whitePoint ?? this.whitePoint,
    );
  }
}
