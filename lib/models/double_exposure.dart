// double_exposure.dart — the photo editor's DOUBLE EXPOSURE
// choice: a second photo blended over the finished picture.
//
// The blend modes are ffmpeg blend filter modes, named in the
// panel the way photo apps name them (Screen, Overlay, Multiply,
// Soft Light, Lighten, Darken). Every mode below was verified to
// exist in the `blend` filter of the real ffmpeg 8.1.2 binary
// (`ffmpeg -h filter=blend` lists all six, and a trial blend in
// each mode ran clean) — nothing here is a name the engine cannot
// speak.
//
// The settings live in their own model beside PhotoColourSettings
// and FixSettings, for the same reason those do: this is a
// property of the photo edit alone (the video editor has no
// second-photo blend), and the photo builder splices its blend
// onto the FINAL frame — after the canvas shaping, the fix and
// the whole colour look — so the two photos meet as finished
// pictures (see engine/photo_command_builder.dart).

// How the second photo blends with the finished picture: one
// ffmpeg `blend` mode each. [ffmpegName] is the filter's own
// spelling for its all_mode option; [label] is the panel's word.
enum PhotoBlendMode {
  // Screen: lightens — the classic double-exposure look, where
  // the bright parts of either photo win.
  screen('Screen', 'screen'),

  // Overlay: contrast blend — dark gets darker, bright brighter.
  overlay('Overlay', 'overlay'),

  // Multiply: darkens — white in the second photo changes
  // nothing (it is the mode's neutral colour).
  multiply('Multiply', 'multiply'),

  // Soft Light: a gentler overlay.
  softlight('Soft Light', 'softlight'),

  // Lighten: keeps whichever photo is brighter, pixel by pixel.
  lighten('Lighten', 'lighten'),

  // Darken: keeps whichever photo is darker, pixel by pixel.
  darken('Darken', 'darken');

  // Enums with fields need a const constructor.
  const PhotoBlendMode(this.label, this.ffmpegName);

  // The name shown on the mode's chip in the panel.
  final String label;

  // The mode's name in ffmpeg blend's all_mode option.
  final String ffmpegName;
}

// The double-exposure choice: WHICH second photo, HOW it blends,
// and HOW STRONGLY. Immutable, like every other model value in
// this app. An absent photo (null [secondPath]) or an opacity of
// 0 means the feature is off and the photo chain stays
// byte-identical to the chain from before it existed.
class DoubleExposureSettings {
  // Full path of the second photo file on the device, or null
  // when no second photo is chosen. The path is the picker's own
  // (a photo is only READ by the export, never written, so —
  // unlike a LUT — it needs no copy into app storage).
  final String? secondPath;

  // How the second photo blends (see PhotoBlendMode).
  final PhotoBlendMode blendMode;

  // How strongly the blend applies, 0..100 — the blend filter's
  // all_opacity as a percentage. 100 is the full blend; 0 is no
  // blend at all (the feature is off, whatever photo is chosen).
  final int opacity;

  const DoubleExposureSettings({
    this.secondPath,
    this.blendMode = PhotoBlendMode.screen,
    this.opacity = 50,
  });

  // The opacity range, named once so the model (clamping), the
  // panel (slider min/max) and the tests can never disagree.
  static const int opacityMin = 0;
  static const int opacityMax = 100;

  // True when the blend actually happens: a second photo is
  // chosen AND the opacity is above zero. The builders test
  // exactly this — an inactive exposure adds no input and no
  // filter, so the command stays byte-identical to the one from
  // before this feature existed.
  bool get isActive => secondPath != null && opacity > 0;

  // A copy of this choice with the opacity pinned into its
  // range — the panel runs incoming choices through this so a
  // stored choice is always one the slider can show and the
  // chain can speak (the FixSettings clamping habit).
  DoubleExposureSettings clamped() {
    return DoubleExposureSettings(
      secondPath: secondPath,
      blendMode: blendMode,
      opacity: opacity.clamp(opacityMin, opacityMax).toInt(),
    );
  }

  // This choice as a plain JSON map for the photo auto-save.
  Map<String, dynamic> toJson() {
    return {
      'secondPath': secondPath,
      'blendMode': blendMode.name,
      'opacity': opacity,
    };
  }

  // Rebuilds a choice from its toJson map. Lenient, in the house
  // style: a missing path reads as "no second photo", an unknown
  // mode name falls back to Screen, a missing opacity to the
  // default 50 — and the opacity is pinned into its range, since
  // a stored value outside it is damage, not a choice (the same
  // spirit as PhotoEdit pinning its quarter turns on load).
  factory DoubleExposureSettings.fromJson(Map<String, dynamic> json) {
    // Matches the mode by its enum name, keeping Screen when the
    // saved name matches nothing.
    var mode = PhotoBlendMode.screen;
    for (final value in PhotoBlendMode.values) {
      if (value.name == json['blendMode']) mode = value;
    }
    // The stored path, when it is a string at all.
    final path = json['secondPath'];
    return DoubleExposureSettings(
      secondPath: path is String ? path : null,
      blendMode: mode,
      opacity: ((json['opacity'] as num?)?.toInt() ?? 50)
          .clamp(opacityMin, opacityMax)
          .toInt(),
    );
  }

  // Returns a copy with the given fields changed.
  // [clearSecond] is the one way to REMOVE the second photo: a
  // plain copyWith cannot express "set back to null" (the
  // BackgroundSettings clearCustomArgb habit).
  DoubleExposureSettings copyWith({
    String? secondPath,
    PhotoBlendMode? blendMode,
    int? opacity,
    bool clearSecond = false,
  }) {
    return DoubleExposureSettings(
      secondPath: clearSecond ? null : (secondPath ?? this.secondPath),
      blendMode: blendMode ?? this.blendMode,
      opacity: opacity ?? this.opacity,
    );
  }

  // Two choices are the same choice when every field matches —
  // the panel spends no commit on a choice that changes nothing
  // (the FixSettings/AudioFix equality habit).
  @override
  bool operator ==(Object other) =>
      other is DoubleExposureSettings &&
      other.secondPath == secondPath &&
      other.blendMode == blendMode &&
      other.opacity == opacity;

  @override
  int get hashCode => Object.hash(secondPath, blendMode, opacity);
}
