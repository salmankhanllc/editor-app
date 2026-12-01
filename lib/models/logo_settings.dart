// logo_settings.dart — the project's logo overlay: the user's
// own brand logo (from their My Brand kit — storage/
// brand_store.dart holds the FILE; this model holds how one
// project PLACES it), laid over the exported video in one corner.
//
// The split is deliberate: the logo file is the user's brand kit
// (one logo for everything they make, kept in the app's own
// storage by storage/logo_store.dart), while its placement —
// on or off, which corner, how big, how see-through — is a
// per-project choice, so it lives on the Project value like the
// title and the sticker, and editing it is an ordinary undoable
// edit. The export reads both: the builder is handed a
// LogoOverlay (engine/ffmpeg_command_builder.dart) built from
// this placement plus the kit's file path.
//
// The logo is a FILE overlay, not a drawn PNG like the title and
// sticker: the builder adds the file itself as an extra input,
// scales it to a share of the frame width, fades its alpha by
// the opacity, and overlays it in the chosen corner after the
// sticker stage. Disabled — the default, and what every save
// from before My Brand existed loads — the export's arguments
// are byte-identical to what they have always been.

// Which corner of the frame the logo sits in.
enum LogoPosition {
  // Top-left corner.
  topLeft('Top left'),

  // Top-right corner.
  topRight('Top right'),

  // Bottom-left corner.
  bottomLeft('Bottom left'),

  // Bottom-right corner — the classic watermark spot, and the
  // default a fresh logo placement starts with.
  bottomRight('Bottom right');

  // Enums with fields need a const constructor.
  const LogoPosition(this.label);

  // The name shown on the choice in the Sticker panel.
  final String label;
}

// One project's logo placement: whether it shows, where, how
// big and how see-through. Immutable, like every other model
// value here.
class LogoSettings {
  // True when the logo shows on this project's export. False —
  // the default — is "no logo", whatever else is stored.
  final bool enabled;

  // Which corner the logo sits in.
  final LogoPosition position;

  // How wide the logo is drawn, as a percentage of the frame's
  // width: [sizeMin]–[sizeMax], defaulting to [sizeDefault].
  // The height follows the logo file's own shape — a logo is
  // never stretched.
  final int sizePercent;

  // How solid the logo is drawn, 0–100: 100 is the logo exactly
  // as its file holds it; lower fades it towards invisible (the
  // watermark look). 0 would draw nothing at all — the panel
  // still offers it, because "barely there" is a real choice,
  // and turning the logo off is the switch above it, not this.
  final int opacity;

  const LogoSettings({
    this.enabled = false,
    this.position = LogoPosition.bottomRight,
    this.sizePercent = sizeDefault,
    this.opacity = 100,
  });

  // The size range the Sticker panel's slider offers, and the
  // starting size: big enough to read as a brand mark, small
  // enough never to eat the picture.
  static const int sizeMin = 5;
  static const int sizeMax = 40;
  static const int sizeDefault = 15;

  // The opacity range the Sticker panel's slider offers.
  static const int opacityMin = 0;
  static const int opacityMax = 100;

  // True when the export should carry the logo (the placement
  // half of the decision — the export ALSO needs the kit to
  // hold a logo file; see the file header).
  bool get isUsed => enabled;

  // This placement pinned to the ranges the panel offers: the
  // one place the pinning rule lives, so the JSON loader and
  // any future writer agree on it (the title bend's habit).
  LogoSettings clamped() {
    return LogoSettings(
      enabled: enabled,
      position: position,
      sizePercent: sizePercent < sizeMin
          ? sizeMin
          : (sizePercent > sizeMax ? sizeMax : sizePercent),
      opacity: opacity < opacityMin
          ? opacityMin
          : (opacity > opacityMax ? opacityMax : opacity),
    );
  }

  // This placement as a plain JSON map for the project auto-save.
  Map<String, dynamic> toJson() {
    return {
      'enabled': enabled,
      'position': position.name,
      'sizePercent': sizePercent,
      'opacity': opacity,
    };
  }

  // Rebuilds a placement from its toJson map. Lenient, in the
  // house style: an unknown position name falls back to the
  // default corner, missing numbers to the defaults, and the
  // numbers are pinned to their ranges — a save from before the
  // logo existed is never even passed here (the project reads
  // its 'logo' key leniently), and a hand-mangled save can
  // never push a slider outside its range.
  factory LogoSettings.fromJson(Map<String, dynamic> json) {
    // The saved corner, matched by enum name.
    var position = LogoPosition.bottomRight;
    for (final value in LogoPosition.values) {
      if (value.name == json['position']) position = value;
    }
    return LogoSettings(
      enabled: json['enabled'] as bool? ?? false,
      position: position,
      sizePercent: (json['sizePercent'] as num?)?.toInt() ?? sizeDefault,
      opacity: (json['opacity'] as num?)?.toInt() ?? 100,
    ).clamped();
  }

  // Returns a copy with the given fields changed.
  LogoSettings copyWith({
    bool? enabled,
    LogoPosition? position,
    int? sizePercent,
    int? opacity,
  }) {
    return LogoSettings(
      enabled: enabled ?? this.enabled,
      position: position ?? this.position,
      sizePercent: sizePercent ?? this.sizePercent,
      opacity: opacity ?? this.opacity,
    );
  }

  // Two placements are equal when every field matches (the
  // brand store's colour equality habit — plain values compare
  // by value, so tests and the panel can compare directly).
  @override
  bool operator ==(Object other) =>
      other is LogoSettings &&
      other.enabled == enabled &&
      other.position == position &&
      other.sizePercent == sizePercent &&
      other.opacity == opacity;

  @override
  int get hashCode => Object.hash(enabled, position, sizePercent, opacity);
}
