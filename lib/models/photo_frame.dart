// photo_frame.dart — the photo editor's FRAME choice: a clean
// border around the finished photo, in one of three thicknesses
// and a small set of colours.
//
// The settings live in their own model beside
// DoubleExposureSettings, for the same reason those do: this is
// a property of the photo edit alone (the video editor has no
// still-photo border), and the photo builder applies it LAST —
// a pad grown around the finished picture, after the canvas
// shaping, the fix, the whole colour look, the double exposure
// and even the title/sticker overlays — so the border wraps the
// whole finished print, words and all, the way a physical frame
// wraps a print (see engine/photo_command_builder.dart).
//
// The thickness is a FRACTION of the photo's smaller side, not
// a pixel count: the same choice then reads the same on a small
// phone photo and a big camera photo alike, and the builder can
// speak it as one ffmpeg expression (min(iw,ih) * fraction)
// that the export and the downscaled preview share exactly.

// How thick the border stands, as a share of the photo's
// smaller side. [fraction] is that share (0.05 = the border is
// 5% of the smaller side thick, on every side). The fractions
// were fixed by measuring the real ffmpeg 8.1.2 pad: at Medium
// a 400x300 photo grows to 430x330 (15 px a side) and a
// 1000x800 photo to 1080x880 (40 px a side) — the same visual
// weight at both sizes.
enum PhotoFrameThickness {
  // No border: the photo is saved exactly as it stands.
  none('None', 0),

  // A hairline border: 2% of the smaller side.
  thin('Thin', 0.02),

  // The everyday border: 5% of the smaller side.
  medium('Medium', 0.05),

  // A bold, poster border: 10% of the smaller side.
  thick('Thick', 0.10);

  // Enums with fields need a const constructor.
  const PhotoFrameThickness(this.label, this.fraction);

  // The name shown on the choice in the Frame panel.
  final String label;

  // The border's thickness as a fraction of the photo's
  // smaller side (0 for None — no border at all).
  final double fraction;
}

// The border's colour: a small swatch set in the app's standing
// colour habit (an enum with a label, an ARGB and ffmpeg's own
// spelling — the BackgroundColour shape). White and Black are
// the classic frame colours; Orange and Yellow are the design
// system's two warm standing colours (the Settings accent
// choices' values), named plainly.
enum PhotoFrameColour {
  // The classic gallery border.
  white('White', 0xFFFFFFFF),

  // The bold dark border.
  black('Black', 0xFF000000),

  // A warm orange (the Settings accent colour of the name).
  orange('Orange', 0xFFFFB74D),

  // A warm yellow (the Settings accent colour of the name).
  yellow('Yellow', 0xFFFFD54F);

  // Enums with fields need a const constructor.
  const PhotoFrameColour(this.label, this.argb);

  // The name shown on the choice in the Frame panel.
  final String label;

  // The colour as a 32-bit ARGB value (the panels build a
  // Flutter Color from it directly).
  final int argb;

  // The colour as ffmpeg's pad filter wants it: '0xRRGGBB'
  // (uppercase hex, alpha dropped — a pad is opaque by
  // nature). The BackgroundColour getter's exact formatting,
  // verified against the real binary there.
  String get ffmpegColour =>
      '0x${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

// The frame choice: HOW THICK the border stands and WHAT
// COLOUR it is. Immutable, like every other model value in
// this app. The default (thickness None) means the feature is
// off and the photo chain stays byte-identical to the chain
// from before it existed — the colour is still remembered
// then, so picking a colour first and a thickness later (or
// resting the frame and waking it) never loses the colour,
// the Background choice's swatch habit.
class PhotoFrameSettings {
  // How thick the border stands (None = no border).
  final PhotoFrameThickness thickness;

  // The border's colour, remembered across thickness switches.
  final PhotoFrameColour colour;

  const PhotoFrameSettings({
    this.thickness = PhotoFrameThickness.none,
    this.colour = PhotoFrameColour.white,
  });

  // True when a border actually stands: a thickness is chosen.
  // The builders test exactly this — an inactive frame adds no
  // filter, so the command stays byte-identical to the one
  // from before this feature existed.
  bool get isActive => thickness != PhotoFrameThickness.none;

  // This choice as a plain JSON map for the photo auto-save.
  Map<String, dynamic> toJson() {
    return {
      'thickness': thickness.name,
      'colour': colour.name,
    };
  }

  // Rebuilds a choice from its toJson map. Lenient, in the
  // house style: an unknown (or missing) enum name falls back
  // to that field's default, so a save written before the
  // Frame existed (no map at all — the caller passes the
  // default) or by a newer build still loads.
  factory PhotoFrameSettings.fromJson(Map<String, dynamic> json) {
    // Matches the thickness by its enum name, keeping None
    // when the saved name matches nothing.
    var thickness = PhotoFrameThickness.none;
    for (final value in PhotoFrameThickness.values) {
      if (value.name == json['thickness']) thickness = value;
    }
    // Matches the colour by its enum name, keeping White when
    // the saved name matches nothing.
    var colour = PhotoFrameColour.white;
    for (final value in PhotoFrameColour.values) {
      if (value.name == json['colour']) colour = value;
    }
    return PhotoFrameSettings(thickness: thickness, colour: colour);
  }

  // Returns a copy with the given fields changed.
  PhotoFrameSettings copyWith({
    PhotoFrameThickness? thickness,
    PhotoFrameColour? colour,
  }) {
    return PhotoFrameSettings(
      thickness: thickness ?? this.thickness,
      colour: colour ?? this.colour,
    );
  }

  // Two choices are the same choice when every field matches —
  // the panel spends no commit on a choice that changes
  // nothing (the DoubleExposureSettings equality habit).
  @override
  bool operator ==(Object other) =>
      other is PhotoFrameSettings &&
      other.thickness == thickness &&
      other.colour == colour;

  @override
  int get hashCode => Object.hash(thickness, colour);
}
