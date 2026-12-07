// clip_style.dart — the Make Clips STYLES (wave 85):
// preset packages a finished clip can wear, in the
// CreatorSuite shape sal pointed at ("pick a style,
// the edit comes back in that style") — but standing
// entirely on machinery this app already had: the
// Clipper title renderer's accent, the title's style /
// size / timing choices, the caption size, and the
// face-layout framing choice.
//
// Wave 86 widened the package with the pro-finish
// knobs sal's showcase samples asked for: a picture
// ZOOM (gentle push-in, or a punch at the moment's
// peak), an opening TITLE CARD carrying the source
// video's own title, and a colour GRADE from the
// standing filter presets. Same rule as every knob
// before them: the render reads them from this data,
// and a knob left at its default keeps the standing
// behaviour exactly.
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
import 'video_filter.dart';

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

/// How a style asks the render to MOVE its picture
/// (wave 86): still, a gentle push-in across the whole
/// clip, or a quick punch at the moment's own peak.
/// The zoom is spelled by the command builder from
/// this word alone (engine/ffmpeg_command_builder's
/// ClipZoom) — a single-input scale/crop with a time
/// expression, so it costs the graph one scale and
/// one crop, never new inputs (the wave 83 memory
/// discipline).
enum ClipZoomKind {
  /// No movement: the picture stands still, exactly
  /// as clips were made before zooms existed.
  none,

  /// A gentle punch-in: the picture grows about 12%
  /// across the clip, centred — the showcase edits'
  /// slow push toward the subject.
  gentle,

  /// A quick punch AT the moment's peak second: in
  /// fast (about 18%), held a breath, and back out —
  /// the emphasis lands exactly where the moment is
  /// loudest.
  punch,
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

  /// The picture movement the clips are made with
  /// (wave 86 — see [ClipZoomKind]). A zoom needs the
  /// WHOLE picture to move, so a style that names one
  /// also names [ClipLayoutPreference.fullFrame]: on
  /// the baked face split the zoom would drag the
  /// seam (and the title standing on it) across the
  /// frame, so the honest answer is the full frame —
  /// and the style's blurb says so in the picker.
  final ClipZoomKind zoom;

  /// True when the clip opens with the style's TITLE
  /// CARD (wave 86): the SOURCE VIDEO'S OWN title (and
  /// its channel, when known) in clean type over the
  /// frame for the card's opening seconds, before the
  /// moment's own title takes over. The card is drawn
  /// by the title renderer from the facts the sheet
  /// hands the render (the source title and author) —
  /// never invented words.
  final bool titleCard;

  /// The colour grade the clip's picture wears (wave
  /// 86): one of the standing filter presets, applied
  /// through the project's own filter slot. Null = no
  /// grade, the picture exactly as filmed.
  final VideoFilterPreset? grade;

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
    // The wave 86 knobs default to the standing
    // behaviour, so a style that does not name them
    // renders exactly as clips were made before they
    // existed.
    this.zoom = ClipZoomKind.none,
    this.titleCard = false,
    this.grade,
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
    blurb:
        'The standing look: yellow highlights, the '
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
    blurb:
        'Hot pink highlights, and the title is a '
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
    blurb:
        'A plain white bar title, smaller '
        'captions, and the full frame every time — '
        'no face split.',
    accentArgb: 0xFFFFFFFF,
    titleStyle: TitleStyle.solidBar,
    titleSize: TitleSize.medium,
    titleTiming: TitleTiming.wholeVideo,
    captionSize: CaptionSize.medium,
    layout: ClipLayoutPreference.fullFrame,
  );

  /// The polished one (wave 86, sal's showcase
  /// samples): the clip opens with a title card
  /// carrying the SOURCE VIDEO'S OWN title and its
  /// channel in clean white type, the picture pushes
  /// in gently across the whole clip under a soft
  /// clean grade, and the captions wear the clean
  /// treatment (medium, white). The zoom needs the
  /// whole picture, so the framing is the full frame
  /// every time — said in the blurb, never hidden.
  static const ClipStyle showcase = ClipStyle(
    id: 'showcase',
    name: 'Showcase',
    blurb:
        'Opens with a title card naming the video '
        'and its channel, a gentle zoom-in, a soft '
        'clean grade, and the full frame every time '
        '— no face split.',
    accentArgb: 0xFFFFFFFF,
    titleStyle: TitleStyle.solidBar,
    titleSize: TitleSize.medium,
    titleTiming: TitleTiming.wholeVideo,
    captionSize: CaptionSize.medium,
    layout: ClipLayoutPreference.fullFrame,
    zoom: ClipZoomKind.gentle,
    titleCard: true,
    grade: VideoFilterPreset.brightClean,
  );

  /// The emphatic one (wave 86): electric blue on the
  /// Clipper heading's black box, the biggest
  /// captions, the title as a five-second hook — and
  /// a quick zoom punch exactly at the moment's peak
  /// second, in and back out. The punch needs the
  /// whole picture, so the framing is the full frame
  /// every time — said in the blurb, never hidden.
  static const ClipStyle impact = ClipStyle(
    id: 'impact',
    name: 'Impact',
    blurb:
        'Electric blue highlights, the biggest '
        'captions, a 5-second hook title, and a zoom '
        'punch at the moment\u2019s peak — the full '
        'frame every time, no face split.',
    accentArgb: 0xFF2979FF,
    titleStyle: TitleStyle.clipper,
    titleSize: TitleSize.large,
    titleTiming: TitleTiming.first5s,
    captionSize: CaptionSize.large,
    layout: ClipLayoutPreference.fullFrame,
    zoom: ClipZoomKind.punch,
  );

  /// The filmic one (wave 87): a warm film grade from
  /// the standing filter slot (the Cinema preset: a
  /// warm colour balance with a gentle contrast lift),
  /// a gold accent on the boxed Clipper heading, and
  /// medium captions. The framing keeps the standing
  /// behaviour — a face still splits when one stands.
  static const ClipStyle cinema = ClipStyle(
    id: 'cinema',
    name: 'Cinema',
    blurb:
        'A warm film grade with a gold boxed '
        'title and medium captions — the cinema look.',
    accentArgb: 0xFFFFC24B,
    titleStyle: TitleStyle.clipper,
    titleSize: TitleSize.medium,
    titleTiming: TitleTiming.wholeVideo,
    captionSize: CaptionSize.medium,
    layout: ClipLayoutPreference.autoFace,
    grade: VideoFilterPreset.cinema,
  );

  /// The monochrome one (wave 87): the picture in
  /// black and white (the standing Black & White
  /// grade), a white accent, a clean solid-bar title,
  /// medium captions, and the full frame every time —
  /// the calm, timeless shelf-mate of Clean.
  static const ClipStyle mono = ClipStyle(
    id: 'mono',
    name: 'Mono',
    blurb:
        'Black and white with a clean white '
        'title bar and medium captions — the full '
        'frame every time, no face split.',
    accentArgb: 0xFFFFFFFF,
    titleStyle: TitleStyle.solidBar,
    titleSize: TitleSize.medium,
    titleTiming: TitleTiming.wholeVideo,
    captionSize: CaptionSize.medium,
    layout: ClipLayoutPreference.fullFrame,
    grade: VideoFilterPreset.blackAndWhite,
  );

  /// The regal one (wave 89): a deep purple accent on
  /// the boxed Clipper heading, the standing Warm
  /// grade under the picture (reds up, blues down —
  /// the grade that flatters the purple), and medium
  /// captions. The framing keeps the standing
  /// behaviour — a face still splits when one stands.
  static const ClipStyle royal = ClipStyle(
    id: 'royal',
    name: 'Royal',
    blurb:
        'A deep purple title with a warm grade '
        'and medium captions — the regal look.',
    accentArgb: 0xFF7C4DFF,
    titleStyle: TitleStyle.clipper,
    titleSize: TitleSize.large,
    titleTiming: TitleTiming.wholeVideo,
    captionSize: CaptionSize.medium,
    layout: ClipLayoutPreference.autoFace,
    grade: VideoFilterPreset.warm,
  );

  /// The match-day one (wave 89): a strong red accent,
  /// the biggest captions, and the Impact style's zoom
  /// punch at the moment's peak — but WITHOUT the
  /// hook-title rule: Sport's boxed title stands for
  /// the whole clip, the way a scoreboard banner does.
  /// The punch needs the whole picture, so the framing
  /// is the full frame every time — said in the blurb,
  /// never hidden.
  static const ClipStyle sport = ClipStyle(
    id: 'sport',
    name: 'Sport',
    blurb:
        'Strong red highlights, the biggest '
        'captions, a title that stands the whole clip, '
        'and a zoom punch at the moment\u2019s peak — '
        'the full frame every time, no face split.',
    accentArgb: 0xFFFF3B30,
    titleStyle: TitleStyle.clipper,
    titleSize: TitleSize.large,
    titleTiming: TitleTiming.wholeVideo,
    captionSize: CaptionSize.large,
    layout: ClipLayoutPreference.fullFrame,
    zoom: ClipZoomKind.punch,
  );

  /// Every built-in style, in picker order. A new
  /// style ships by adding its definition here.
  static const List<ClipStyle> builtIns = [
    classic,
    punch,
    clean,
    showcase,
    impact,
    cinema,
    mono,
    royal,
    sport,
  ];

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
