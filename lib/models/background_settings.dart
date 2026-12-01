// background_settings.dart — the BACKGROUND choice: what fills the
// canvas space a clip or photo does not cover when its shape differs
// from the chosen canvas shape (a landscape clip on a 9:16 canvas
// leaves bands above and below). Three fills, mirroring InShot's
// Background system (INSHOT-TEARDOWN.md top-5 #1):
//
//   black  — plain black bars. The original behaviour, and the
//            default, so every project saved before this choice
//            existed renders byte-identically (the builders prove
//            it with their legacy tests).
//   blur   — the clip/photo itself, scaled to COVER the canvas and
//            heavily blurred, with the sharp original centred on
//            top. InShot's signature look.
//   colour — one flat colour from a small set of swatches.
//
// The choice is per PROJECT for videos (Project.background) and per
// EDIT for photos (PhotoEdit.background); both builders read the
// same model, and both panels offer the same row. JSON is lenient
// throughout: an old save without the 'background' key loads as the
// black default, and an unknown enum name falls back the same way.

/// What fills the canvas space the picture does not cover.
enum BackgroundFill {
  black('Black'),
  blur('Blur'),
  colour('Colour');

  const BackgroundFill(this.label);

  /// The plain-words name the panels show.
  final String label;
}

/// The flat colours offered when the fill is [BackgroundFill.colour]:
/// a small, bright, social-video set — enough to match a brand or a
/// mood without turning the panel into a colour picker.
enum BackgroundColour {
  white('White', 0xFFFFFFFF),
  yellow('Yellow', 0xFFFFEB3B),
  red('Red', 0xFFE53935),
  blue('Blue', 0xFF1E88E5),
  green('Green', 0xFF43A047),
  pink('Pink', 0xFFEC407A);

  const BackgroundColour(this.label, this.argb);

  /// The plain-words name the panels show.
  final String label;

  /// The colour as a 32-bit ARGB value (the panels build a Flutter
  /// Color from it directly).
  final int argb;

  /// The colour as ffmpeg's pad filter wants it: '0xRRGGBB'
  /// (uppercase hex, alpha dropped — a pad is opaque by nature).
  /// Verified against the real binary: color=0x3366CC pads exactly
  /// (51, 102, 204).
  String get ffmpegColour =>
      '0x${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// A project's (or photo edit's) background choice: the fill kind,
/// plus the swatch the colour fill uses. Immutable; changed through
/// copyWith, stored through toJson/fromJson.
class BackgroundSettings {
  /// Which fill covers the leftover canvas space.
  final BackgroundFill fill;

  /// The swatch used when [fill] is [BackgroundFill.colour].
  /// Remembered across fill switches, so flipping Blur → Colour →
  /// Blur never loses the picked colour.
  final BackgroundColour colour;

  /// A CUSTOM colour for the colour fill — one of the user's own
  /// My Brand colours (storage/brand_store.dart) — as a 32-bit
  /// ARGB integer, or null when no brand colour is chosen. When
  /// set, it wins over [colour]: the builders pad with
  /// [ffmpegColour], which reads this first, so a brand colour
  /// needs no new BackgroundColour value. Null — the default,
  /// and what every save from before My Brand existed loads —
  /// renders exactly as backgrounds always have. Like [colour],
  /// it is remembered across fill switches.
  final int? customArgb;

  const BackgroundSettings({
    this.fill = BackgroundFill.black,
    this.colour = BackgroundColour.white,
    this.customArgb,
  });

  /// True for the original plain-black behaviour.
  bool get isBlack => fill == BackgroundFill.black;

  /// The colour the colour fill actually pads with, as ffmpeg's
  /// pad filter wants it ('0xRRGGBB', uppercase hex, alpha
  /// dropped): the custom brand colour when one is chosen, the
  /// built-in swatch otherwise. Both builders read THIS getter,
  /// never colour.ffmpegColour directly, so the two can never
  /// disagree about which colour is in force. (The collage
  /// builder has its own same-named getter on CollageSettings —
  /// unrelated, and untouched by My Brand.)
  String get ffmpegColour {
    // The custom colour in force, when one is chosen.
    final custom = customArgb;
    if (custom == null) return colour.ffmpegColour;
    // The swatch's own formatting, applied to the custom ARGB.
    return '0x${(custom & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  /// Returns a copy with the given fields replaced.
  /// [clearCustomArgb] is the one way to REMOVE the custom brand
  /// colour: picking a built-in swatch clears it (a plain
  /// copyWith cannot express "set back to null").
  BackgroundSettings copyWith({
    BackgroundFill? fill,
    BackgroundColour? colour,
    int? customArgb,
    bool clearCustomArgb = false,
  }) {
    return BackgroundSettings(
      fill: fill ?? this.fill,
      colour: colour ?? this.colour,
      customArgb:
          clearCustomArgb ? null : (customArgb ?? this.customArgb),
    );
  }

  /// Serialises to JSON for the project/photo stores.
  Map<String, dynamic> toJson() => {
        'fill': fill.name,
        'colour': colour.name,
        // The custom brand colour's ARGB, or null when none is
        // chosen — the key stays either way, so the save's shape
        // never changes (the title map's habit).
        'customArgb': customArgb,
      };

  /// Deserialises. Lenient on purpose — an unknown (or missing)
  /// enum name falls back to the default for that field, so a save
  /// written by a newer or older build still loads.
  factory BackgroundSettings.fromJson(Map<String, dynamic> json) {
    // Matches an enum value by its stored name, or null.
    T? pick<T extends Enum>(List<T> values, Object? name) {
      for (final value in values) {
        if (value.name == name) return value;
      }
      return null;
    }

    return BackgroundSettings(
      fill: pick(BackgroundFill.values, json['fill']) ?? BackgroundFill.black,
      colour:
          pick(BackgroundColour.values, json['colour']) ?? BackgroundColour.white,
      // The custom colour key is read leniently the same way: a
      // save from before My Brand existed carries no key and
      // loads with no custom colour; a non-number reads as none.
      customArgb: (json['customArgb'] as num?)?.toInt(),
    );
  }
}
