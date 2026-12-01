// photo_colour.dart — the photo editor's deep-colour shelf: the
// fine colour work that sits AFTER the look (preset/LUT +
// adjustments) and the Fix shelf in a photo's chain — a Vibrance
// dose, a per-colour saturation mix, a three-range colour grade,
// and the two finishing amounts, grain and vignette.
//
// The shelf is deliberately NOT part of FilterSettings: a look is
// a recipe the user saves and shares (My Looks) and the same model
// drives the VIDEO editor, whose grade chain this wave must not
// touch. The deep colour work is a property of the photo edit
// alone, so it lives beside the filter and the fix on PhotoEdit,
// and the photo builder splices its chain onto the FINAL frame —
// after the canvas crop and the look — so the grain and the
// vignette fall on the picture exactly as it will be saved.
//
// Every chain below was verified against the real ffmpeg 8.x
// binary before being written here — filter names, option
// spellings and the measured effects in the comments are that
// binary's own.

// The six colour bands the Colour Mix can dose separately —
// exactly the hue ranges ffmpeg's huesaturation filter addresses
// with its `colors` flags (r, y, g, c, b, m). Adobe's shelf has
// eight bands; Orange and Purple are NOT separately addressable
// here (measured: an orange patch is caught partly by Reds and
// partly by Yellows, the two sectors it sits between), so the
// shelf ships the six honest bands rather than two fake ones.
enum ColourMixBand {
  // The red sector.
  reds('Reds', 'r'),

  // The yellow sector.
  yellows('Yellows', 'y'),

  // The green sector.
  greens('Greens', 'g'),

  // The cyan sector.
  cyans('Cyans', 'c'),

  // The blue sector.
  blues('Blues', 'b'),

  // The magenta sector.
  magentas('Magentas', 'm');

  // Enums with fields need a const constructor.
  const ColourMixBand(this.label, this.flag);

  // The name shown on the band's slider in the Colour section.
  final String label;

  // The band's letter in huesaturation's `colors` option.
  final String flag;
}

// One deep-colour setup: every dose at its default (0) means the
// shelf changes nothing and the photo chain stays byte-identical
// to the chain from before this shelf existed. Immutable, like
// every other model value in this app.
class PhotoColourSettings {
  // The Vibrance dose, −100..100: saturation that favours the
  // quiet colours. In the chain it becomes ffmpeg's vibrance
  // filter at intensity dose/100 (see [ffmpegChain]).
  final int vibrance;

  // The Colour Mix doses, one per band, −100..100 each: how much
  // that colour's saturation rises (positive) or falls
  // (negative) while the other colours stay put.
  final int mixReds;
  final int mixYellows;
  final int mixGreens;
  final int mixCyans;
  final int mixBlues;
  final int mixMagentas;

  // The Colour Grading axes, two per tonal range, −100..100
  // each. Warmth: negative is cool (blue), positive is warm
  // (red). Tint: negative is green, positive is magenta — the
  // FilterSettings tint convention (positive tint REMOVES green).
  final int shadowsWarmth;
  final int shadowsTint;
  final int midtonesWarmth;
  final int midtonesTint;
  final int highlightsWarmth;
  final int highlightsTint;

  // The grain amount, 0..100: fine noise laid over the finished
  // picture, the film look. 0 is off.
  final int grain;

  // The vignette amount, 0..100: how strongly the corners
  // darken. 0 is off. (An AMOUNT beside the colour work — not
  // the video clips' on/off Vignette effect.)
  final int vignette;

  const PhotoColourSettings({
    this.vibrance = 0,
    this.mixReds = 0,
    this.mixYellows = 0,
    this.mixGreens = 0,
    this.mixCyans = 0,
    this.mixBlues = 0,
    this.mixMagentas = 0,
    this.shadowsWarmth = 0,
    this.shadowsTint = 0,
    this.midtonesWarmth = 0,
    this.midtonesTint = 0,
    this.highlightsWarmth = 0,
    this.highlightsTint = 0,
    this.grain = 0,
    this.vignette = 0,
  });

  // The slider ranges, named once so the state (clamping), the
  // UI (slider min/max) and this model can never disagree — the
  // FilterSettings/FixSettings habit. The signed doses (vibrance,
  // mix bands, grading axes) share one range; the two finishing
  // amounts share the other.
  static const int doseMin = -100;
  static const int doseMax = 100;
  static const int amountMin = 0;
  static const int amountMax = 100;

  // True when every dose sits at its default — the shelf then
  // contributes no chain at all (the builders check exactly
  // this) and the panel hides its Reset colour line.
  bool get isDefault =>
      vibrance == 0 &&
      mixReds == 0 &&
      mixYellows == 0 &&
      mixGreens == 0 &&
      mixCyans == 0 &&
      mixBlues == 0 &&
      mixMagentas == 0 &&
      shadowsWarmth == 0 &&
      shadowsTint == 0 &&
      midtonesWarmth == 0 &&
      midtonesTint == 0 &&
      highlightsWarmth == 0 &&
      highlightsTint == 0 &&
      grain == 0 &&
      vignette == 0;

  // The Colour Mix dose of one band — the panel's band loop and
  // the chain builder read the six fields through here so the
  // band order lives in exactly one place (the enum's order).
  int mixDose(ColourMixBand band) {
    return switch (band) {
      ColourMixBand.reds => mixReds,
      ColourMixBand.yellows => mixYellows,
      ColourMixBand.greens => mixGreens,
      ColourMixBand.cyans => mixCyans,
      ColourMixBand.blues => mixBlues,
      ColourMixBand.magentas => mixMagentas,
    };
  }

  // A copy with one band's mix dose replaced — the panel commits
  // a band slider this way, so one drag changes exactly one band.
  PhotoColourSettings withMixDose(ColourMixBand band, int dose) {
    return switch (band) {
      ColourMixBand.reds => copyWith(mixReds: dose),
      ColourMixBand.yellows => copyWith(mixYellows: dose),
      ColourMixBand.greens => copyWith(mixGreens: dose),
      ColourMixBand.cyans => copyWith(mixCyans: dose),
      ColourMixBand.blues => copyWith(mixBlues: dose),
      ColourMixBand.magentas => copyWith(mixMagentas: dose),
    };
  }

  // Formats a chain number the stable way: whole numbers print
  // plainly ("1", "0"), fractions keep their decimals ("0.2",
  // "-0.25", "0.333333") — fixed to six decimals first so float
  // dust never reaches the command, then padding zeros stripped
  // (the FixSettings/AudioFix habit).
  static String _num(double value) {
    // Six decimals of truth, then the padding goes away.
    var text = value.toStringAsFixed(6);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    // A value that rounded to zero must print "0", never "-0".
    if (text == '-0') return '0';
    return text;
  }

  // The Colour Grading as ONE colorbalance filter, or null when
  // all six axes sit at 0. Each axis maps at /500 — the
  // FilterSettings tint scale, so a full slider is a 0.2 shift:
  // warmth moves red WITH the slider and blue AGAINST it (warm =
  // more red, less blue); tint moves green AGAINST the slider
  // (positive tint = magenta = less green, the house convention).
  // Only the non-zero components are printed, in the filter's
  // own rs,gs,bs,rm,gm,bm,rh,gh,bh order.
  //
  // Measured on this ffmpeg build (a neutral grey ramp through
  // colorbalance at ±0.5): the filter's three ranges are NARROW
  // windows, not Adobe's broad thirds — shadows act on the
  // darkest tones only (levels 0–51, gone by 68), midtones on
  // the lower mids (34–85), highlights from mid-bright up
  // (102–255). The panel's range names are the honest names for
  // where each window bites; at the shipping scale of /500 a
  // Shadows Warmth of +100 took a level-32 grey to R+30/B−32 and
  // left a level-224 grey exactly where it was.
  String? get _gradingChain {
    // The components that apply, in filter order.
    final parts = <String>[];
    // Appends one component when its axis is off zero.
    void add(String name, int axis, {bool invert = false}) {
      if (axis == 0) return;
      final shift = (invert ? -axis : axis) / 500;
      parts.add('$name=${_num(shift)}');
    }

    // Shadows: red with warmth, green against tint, blue
    // against warmth.
    add('rs', shadowsWarmth);
    add('gs', shadowsTint, invert: true);
    add('bs', shadowsWarmth, invert: true);
    // Midtones: the same three moves in the middle window.
    add('rm', midtonesWarmth);
    add('gm', midtonesTint, invert: true);
    add('bm', midtonesWarmth, invert: true);
    // Highlights: the same three moves in the bright window.
    add('rh', highlightsWarmth);
    add('gh', highlightsTint, invert: true);
    add('bh', highlightsWarmth, invert: true);
    // No axis moved: no grading filter at all.
    if (parts.isEmpty) return null;
    return 'colorbalance=${parts.join(':')}';
  }

  // This shelf as an ffmpeg filter chain (filters joined by
  // commas, NO leading comma — the photo builder appends it), in
  // the one honest order:
  //
  //   1. vibrance first: the broad saturation rebalance, so the
  //      per-band mix below works on the rebalanced picture.
  //      The dose maps to intensity dose/100 — HALF the filter's
  //      −2..2 range, capped on purpose by measurement: at
  //      intensity 1 a muted red (saturation 0.39) rose to 0.66
  //      while an already-strong red simply clipped at the
  //      channel ceiling; at intensity 2 even the muted colour
  //      clipped flat. The cap keeps the top of the slider
  //      strong but short of clipping.
  //   2. the Colour Mix: one huesaturation per moved band, in
  //      the enum's r,y,g,c,b,m order, each at saturation
  //      dose/100 (the filter's own −1..1 shift range, so +100
  //      is the full push and −100 greys the band out —
  //      measured: Reds −100 took a pure red's saturation
  //      1.00 → 0.02 and left a pure blue exactly unchanged).
  //   3. the Colour Grading: the single colorbalance above.
  //   4. grain: ffmpeg's noise at strength (dose × 40 / 100)
  //      rounded — the brief's cap of 40 at full dose (measured:
  //      a flat 128-grey's pixel variance rose 0 → ~515 at
  //      strength 40), temporally flagged (allf=t, the Character
  //      bundle's grain spelling; on a still the flag simply
  //      means each frame's noise is its own). A dose so small
  //      the rounded strength is 0 (dose 1) emits nothing — the
  //      Character bundle's rule, since a strength-0 noise could
  //      not be seen anyway.
  //   5. vignette last: the lens darkening falls over the
  //      finished, grained picture. The dose maps LINEARLY onto
  //      the filter's angle, angle = PI/3 × dose/100, printed as
  //      PI*<dose/300>. NOTE the direction, measured on this
  //      build and OPPOSITE to the natural guess: a LARGER angle
  //      is a STRONGER vignette (on flat 128-grey, the corner
  //      went 95 at PI/8, 57 at PI/5, 34 at PI/4, 9 at PI/3).
  //      Full dose (PI/3) is thus stronger than the video clips'
  //      fixed Vignette effect (PI/4), and small doses stay
  //      subtle, as an amount slider should.
  //
  // Null when the shelf is at its defaults — the photo builder
  // then writes exactly the chain it always has.
  String? get ffmpegChain {
    // All defaults: no chain at all (the byte-identical promise).
    if (isDefault) return null;
    // The stages that apply, in order.
    final parts = <String>[];
    // 1. Vibrance.
    if (vibrance != 0) parts.add('vibrance=${_num(vibrance / 100)}');
    // 2. The Colour Mix, band by band in the enum's order.
    for (final band in ColourMixBand.values) {
      final dose = mixDose(band);
      if (dose != 0) {
        parts.add(
          'huesaturation=colors=${band.flag}'
          ':saturation=${_num(dose / 100)}',
        );
      }
    }
    // 3. The Colour Grading.
    final grading = _gradingChain;
    if (grading != null) parts.add(grading);
    // 4. Grain, when the rounded strength reaches a visible 1.
    final grainStrength = (grain * 40 / 100).round();
    if (grainStrength > 0) parts.add('noise=alls=$grainStrength:allf=t');
    // 5. Vignette.
    if (vignette > 0) {
      parts.add('vignette=angle=PI*${_num(vignette / 300)}');
    }
    // The one way to arrive here with no parts: a grain dose of
    // 1 alone, whose rounded strength is 0 — the shelf is off
    // its defaults but has nothing speakable, so it answers null
    // like a default shelf (never an empty chain, which the
    // builder would splice in as a broken filter).
    if (parts.isEmpty) return null;
    return parts.join(',');
  }

  // A copy of this shelf with every dose pinned into its range —
  // the panel runs incoming shelves through this so a stored
  // shelf is always one the sliders can show and the chains can
  // speak (the FixSettings clamping habit).
  PhotoColourSettings clamped() {
    // Pins one signed dose into the shared dose range.
    int dose(int v) => v.clamp(doseMin, doseMax).toInt();
    // Pins one finishing amount into the amount range.
    int amount(int v) => v.clamp(amountMin, amountMax).toInt();
    return PhotoColourSettings(
      vibrance: dose(vibrance),
      mixReds: dose(mixReds),
      mixYellows: dose(mixYellows),
      mixGreens: dose(mixGreens),
      mixCyans: dose(mixCyans),
      mixBlues: dose(mixBlues),
      mixMagentas: dose(mixMagentas),
      shadowsWarmth: dose(shadowsWarmth),
      shadowsTint: dose(shadowsTint),
      midtonesWarmth: dose(midtonesWarmth),
      midtonesTint: dose(midtonesTint),
      highlightsWarmth: dose(highlightsWarmth),
      highlightsTint: dose(highlightsTint),
      grain: amount(grain),
      vignette: amount(vignette),
    );
  }

  // This shelf as a plain JSON map for the photo auto-save.
  Map<String, dynamic> toJson() {
    return {
      'vibrance': vibrance,
      'mixReds': mixReds,
      'mixYellows': mixYellows,
      'mixGreens': mixGreens,
      'mixCyans': mixCyans,
      'mixBlues': mixBlues,
      'mixMagentas': mixMagentas,
      'shadowsWarmth': shadowsWarmth,
      'shadowsTint': shadowsTint,
      'midtonesWarmth': midtonesWarmth,
      'midtonesTint': midtonesTint,
      'highlightsWarmth': highlightsWarmth,
      'highlightsTint': highlightsTint,
      'grain': grain,
      'vignette': vignette,
    };
  }

  // Rebuilds a shelf from its toJson map. Every field is read
  // leniently (absent = the constructor's default): saves written
  // before this shelf existed carry no map at all (PhotoEdit
  // handles that), and a partially-written one must still load as
  // "the shelf it mostly describes" rather than sinking the save.
  factory PhotoColourSettings.fromJson(Map<String, dynamic> json) {
    // Reads one stored dose, defaulting when absent.
    int read(String key) => (json[key] as num?)?.toInt() ?? 0;
    return PhotoColourSettings(
      vibrance: read('vibrance'),
      mixReds: read('mixReds'),
      mixYellows: read('mixYellows'),
      mixGreens: read('mixGreens'),
      mixCyans: read('mixCyans'),
      mixBlues: read('mixBlues'),
      mixMagentas: read('mixMagentas'),
      shadowsWarmth: read('shadowsWarmth'),
      shadowsTint: read('shadowsTint'),
      midtonesWarmth: read('midtonesWarmth'),
      midtonesTint: read('midtonesTint'),
      highlightsWarmth: read('highlightsWarmth'),
      highlightsTint: read('highlightsTint'),
      grain: read('grain'),
      vignette: read('vignette'),
    );
  }

  // Returns a copy with the given fields changed — the panel
  // builds each edit from the current shelf this way, so one
  // control changes exactly its own field.
  PhotoColourSettings copyWith({
    int? vibrance,
    int? mixReds,
    int? mixYellows,
    int? mixGreens,
    int? mixCyans,
    int? mixBlues,
    int? mixMagentas,
    int? shadowsWarmth,
    int? shadowsTint,
    int? midtonesWarmth,
    int? midtonesTint,
    int? highlightsWarmth,
    int? highlightsTint,
    int? grain,
    int? vignette,
  }) {
    return PhotoColourSettings(
      vibrance: vibrance ?? this.vibrance,
      mixReds: mixReds ?? this.mixReds,
      mixYellows: mixYellows ?? this.mixYellows,
      mixGreens: mixGreens ?? this.mixGreens,
      mixCyans: mixCyans ?? this.mixCyans,
      mixBlues: mixBlues ?? this.mixBlues,
      mixMagentas: mixMagentas ?? this.mixMagentas,
      shadowsWarmth: shadowsWarmth ?? this.shadowsWarmth,
      shadowsTint: shadowsTint ?? this.shadowsTint,
      midtonesWarmth: midtonesWarmth ?? this.midtonesWarmth,
      midtonesTint: midtonesTint ?? this.midtonesTint,
      highlightsWarmth: highlightsWarmth ?? this.highlightsWarmth,
      highlightsTint: highlightsTint ?? this.highlightsTint,
      grain: grain ?? this.grain,
      vignette: vignette ?? this.vignette,
    );
  }

  // Two shelves are the same shelf when every dose matches — the
  // panel spends no commit on a shelf that changes nothing (the
  // FixSettings/AudioFix equality habit).
  @override
  bool operator ==(Object other) =>
      other is PhotoColourSettings &&
      other.vibrance == vibrance &&
      other.mixReds == mixReds &&
      other.mixYellows == mixYellows &&
      other.mixGreens == mixGreens &&
      other.mixCyans == mixCyans &&
      other.mixBlues == mixBlues &&
      other.mixMagentas == mixMagentas &&
      other.shadowsWarmth == shadowsWarmth &&
      other.shadowsTint == shadowsTint &&
      other.midtonesWarmth == midtonesWarmth &&
      other.midtonesTint == midtonesTint &&
      other.highlightsWarmth == highlightsWarmth &&
      other.highlightsTint == highlightsTint &&
      other.grain == grain &&
      other.vignette == vignette;

  @override
  int get hashCode => Object.hash(
        vibrance,
        mixReds,
        mixYellows,
        mixGreens,
        mixCyans,
        mixBlues,
        mixMagentas,
        shadowsWarmth,
        shadowsTint,
        midtonesWarmth,
        midtonesTint,
        highlightsWarmth,
        highlightsTint,
        grain,
        vignette,
      );
}
