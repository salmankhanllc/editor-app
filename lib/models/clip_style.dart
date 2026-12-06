// clip_style.dart — the Make Clips STYLES (wave 85):
// preset packages a finished clip can wear, in the
// CreatorSuite shape sal pointed at ("pick a style,
// the edit comes back in that style") — but standing
// entirely on machinery this app already had: the
// Clipper title renderer's accent, the title's style /
// size / timing choices, the caption size, and the
// face-layout framing choice.
//
// A style is DATA, not code: one immutable definition
// the Direct Clips render reads its knobs from. That
// is deliberate — sal will keep ordering new styles,
// and a new style must be a new entry in
// [ClipStyle.builtIns] (plus its picker row, which the
// sheet builds FROM this list), never a new branch in
// the render path. The render's rule is equally
// simple: a knob the style does not set keeps the
// standing behaviour, so the Classic style below —
// every knob at its standing value — renders exactly
// the clip the app made before styles existed.
//
// "My Brand" is NOT a ClipStyle: it is the user's own
// kit (storage/brand_store.dart), whose pieces (logo,
// accent, music) ride the render's brandKit hand. The
// sheet's picker offers it as one more choice beside
// these built-ins, under the reserved id
// [ClipStyle.brandId].

import 'captions.dart';
import 'title_settings.dart';

/// How a style asks the render to frame its clips:
/// the face reading's own answer, or the full frame
/// always.
enum ClipLayoutPreference {
  /// The standing behaviour: when a face stands in
  /// the moment, the clip wears the face split; when
  /// none does (or the reading cannot run), the full
  /// frame over the blurred fill.
  autoFace('Auto'),

  /// The face reading is never run: every clip is the
  /// full frame over the blurred fill. A calmer, more
  /// even look — and the honest choice for footage
  /// whose faces are not the point.
  fullFrame('Full frame');

  // Enums with fields need a const constructor.
  const ClipLayoutPreference(this.label);

  // The name shown beside the choice in the picker.
  final String label;
}

/// One style definition: the whole package, as data.
/// See the file header for the contract.
class ClipStyle {
  /// The style's stable id — the value the sheet
  /// stands on and the session store writes down. Ids
  /// never change once shipped (a saved session names
  /// its style by id; an unknown id loads as Classic).
  final String id;

  /// The name the picker shows.
  final String name;

  /// One plain line under the name, saying what the
  /// style does — the picker prints it so the choice
  /// is never a guess.
  final String blurb;

  /// The accent colour (ARGB) the title's border and
  /// shouted words and the captions' lit word wear.
  /// Null = the renderer's own standing yellow (the
  /// GTA6 Clipper yellow the app has always drawn).
  final int? accentArgb;

  /// How the title is drawn (the boxed Clipper
  /// heading, a solid bar, …).
  final TitleStyle titleStyle;

  /// How big the title stands.
  final TitleSize titleSize;

  /// How long the title stays (the whole clip, or
  /// only the opening seconds — a hook that gets out
  /// of the picture's way).
  final TitleTiming titleTiming;

  /// How big the word captions are drawn. (The
  /// captions' LOOK is not a style knob: the caption
  /// strip only draws the Clipper look — see
  /// engine/direct_clip_service.dart's strip note.)
  final CaptionSize captionSize;

  /// The framing the clips are made in.
  final ClipLayoutPreference layout;

  const ClipStyle({
    required this.id,
    required this.name,
    required this.blurb,
    required this.accentArgb,
    required this.titleStyle,
    required this.titleSize,
    required this.titleTiming,
    required this.captionSize,
    required this.layout,
  });

  /// The reserved picker id for the user's own My
  /// Brand kit (see the file header): not a built-in,
  /// offered by the sheet only while a kit with
  /// something wearable stands.
  static const String brandId = 'brand';

  /// The standing look, exactly as clips were made
  /// before styles existed: the yellow accent, the
  /// boxed heading large for the whole clip, large
  /// captions, the face split when a face stands.
  static const ClipStyle classic = ClipStyle(
    id: 'classic',
    name: 'Classic',
    blurb: 'The standing look: yellow highlights, the '
        'boxed title, big captions, the face split '
        'when a face stands.',
    accentArgb: null,
    titleStyle: TitleStyle.clipper,
    titleSize: TitleSize.large,
    titleTiming: TitleTiming.wholeVideo,
    captionSize: CaptionSize.large,
    layout: ClipLayoutPreference.autoFace,
  );

  /// The loud one: a hot-pink accent, and the title
  /// is a hook only — it stands for the first five
  /// seconds, then the picture has the frame to
  /// itself. Captions stay large; a face still splits.
  static const ClipStyle punch = ClipStyle(
    id: 'punch',
    name: 'Punch',
    blurb: 'Hot pink highlights, and the title is a '
        'hook: it stands for the first 5 seconds, '
        'then clears the frame.',
    accentArgb: 0xFFFF2E7E,
    titleStyle: TitleStyle.clipper,
    titleSize: TitleSize.large,
    titleTiming: TitleTiming.first5s,
    captionSize: CaptionSize.large,
    layout: ClipLayoutPreference.autoFace,
  );

  /// The calm one: no accent colour at all — a white
  /// bar title, medium captions, and the full frame
  /// always (the face reading is never run), for
  /// footage that should speak quietly.
  static const ClipStyle clean = ClipStyle(
    id: 'clean',
    name: 'Clean',
    blurb: 'A plain white bar title, smaller '
        'captions, and the full frame every time — '
        'no face split.',
    accentArgb: 0xFFFFFFFF,
    titleStyle: TitleStyle.solidBar,
    titleSize: TitleSize.medium,
    titleTiming: TitleTiming.wholeVideo,
    captionSize: CaptionSize.medium,
    layout: ClipLayoutPreference.fullFrame,
  );

  /// Every built-in style, in picker order. A new
  /// style ships by adding its definition here.
  static const List<ClipStyle> builtIns = [classic, punch, clean];

  /// The built-in a saved id names, or null when the
  /// id names none of them (the brand id included —
  /// the kit is not a built-in). The sheet turns a
  /// null answer into Classic standing, the same
  /// lenient habit as every other saved choice here.
  static ClipStyle? byId(String? id) {
    for (final style in builtIns) {
      if (style.id == id) return style;
    }
    return null;
  }
}
