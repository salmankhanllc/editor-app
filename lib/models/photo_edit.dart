// photo_edit.dart — the model for ONE photo being edited: the photo
// file plus the same look tools the video editor has (filter look,
// text title, sticker), a canvas shape, the basic turns, a fine
// straighten angle, an optional second photo blended over the
// finished picture (the double exposure), a border around the
// finished picture (the frame), and the save format.
//
// A photo edit is deliberately NOT a video Project: it has no clips,
// no timeline and no duration — it is one still picture and the
// choices laid over it. It lives in its own remembered save (see
// storage/photo_store.dart), never in the video ProjectLibrary, so
// photos never pollute the projects list. Like every other model
// here it is immutable: the photo screen replaces the whole value
// on every change.

import 'background_settings.dart';
import 'double_exposure.dart';
import 'fix_settings.dart';
import 'photo_colour.dart';
import 'photo_frame.dart';
import 'sticker_settings.dart';
import 'title_settings.dart';
import 'video_filter.dart';

// The shape the finished photo is saved in. With the default (black)
// background the fixed shapes crop the photo to fill them, centred
// (crop-to-fill — the photo screen's Size panel says so in plain
// words); with a Blur or Colour background the photo is instead
// placed WHOLE in the shape and the leftover space is filled (see
// BackgroundSettings). "Original" keeps the photo's own shape.
// [aspectWidth]/[aspectHeight] are the shape as a simple fraction
// (0/0 for Original, which has no fixed shape).
enum PhotoCanvas {
  // The photo's own shape, untouched.
  original('Original', 0, 0),

  // 1:1 — the square post.
  square11('1:1', 1, 1),

  // 4:5 — the tall feed post.
  portrait45('4:5', 4, 5),

  // 9:16 — the story / reel cover shape.
  portrait916('9:16', 9, 16),

  // 16:9 — the wide shape.
  landscape169('16:9', 16, 9);

  // Enums with fields need a const constructor.
  const PhotoCanvas(this.label, this.aspectWidth, this.aspectHeight);

  // The name shown on the choice in the Size panel.
  final String label;

  // The shape's width part (4 in 4:5); 0 for Original.
  final int aspectWidth;

  // The shape's height part (5 in 4:5); 0 for Original.
  final int aspectHeight;
}

// One STEP of a photo edit: a single change the export chain
// applies, in the order the chain applies them (the order this
// enum lists them). The Edits list (wave 47) names the steps an
// edit carries, one row per step, each with an eye that can
// rest it (see [PhotoEdit.disabledSteps]) and a ✕ that takes
// it off. The step DETECTION and labels, and what "neutral"
// means for each step, live in models/photo_edit_steps.dart —
// this enum is only the vocabulary the model, the list and the
// builder share.
enum PhotoEditStep {
  // The fine straighten angle (Turn panel).
  straighten,

  // The quarter turns and the sideways flip (Turn panel).
  turn,

  // The canvas shape and its background fill (Size panel).
  size,

  // The Fix shelf's denoise dose (Filters panel, Fix section).
  denoise,

  // The Fix shelf's automatic light (Filters panel, Fix section).
  autoLight,

  // The grade: a preset or a LUT (Filters panel).
  filter,

  // The Character bundle dosed inside the grade (Filters panel).
  character,

  // The Levels trio — black point, midtones, white point —
  // which compile to ONE curves filter (Filters panel).
  levels,

  // The Brightness adjustment (Filters panel).
  brightness,

  // The Contrast adjustment (Filters panel).
  contrast,

  // The Saturation adjustment (Filters panel).
  saturation,

  // The Highlights adjustment (Filters panel).
  highlights,

  // The Shadows adjustment (Filters panel).
  shadows,

  // The Sharpen adjustment (Filters panel).
  sharpen,

  // The Warmth adjustment (Filters panel).
  warmth,

  // The Tint adjustment (Filters panel).
  tint,

  // The deep-colour shelf's Vibrance (Filters panel, Colour).
  vibrance,

  // The deep-colour shelf's per-colour mix (Colour section).
  colourMix,

  // The deep-colour shelf's three-range grading (Colour).
  colourGrading,

  // The deep-colour shelf's grain amount (Colour section).
  grain,

  // The deep-colour shelf's vignette amount (Colour section).
  vignette,

  // The second photo blended over the finished picture
  // (Filters panel, Double Exposure section).
  doubleExposure,

  // The text title drawn over the photo (Text panel).
  text,

  // The sticker drawn over the photo (Sticker panel).
  sticker,

  // The border around the finished photo (Frame panel). It
  // stands LAST in the chain: the pad grows around the whole
  // finished picture, overlays included.
  frame,
}

// The file format the finished photo is saved in. JPG is the
// standing default — small, and what every Gallery app shows.
// PNG is the lossless choice: bigger files, but no compression
// marks — the pick for a photo that will be edited again.
// [extension] is the file ending the save flow names its files
// with (ffmpeg picks the encoder from it) and [label] the word
// the Size panel's choice and saved-size line speak.
enum PhotoSaveFormat {
  // The default: a JPEG file.
  jpg('JPG', 'jpg'),

  // The lossless choice: a PNG file.
  png('PNG', 'png');

  // Enums with fields need a const constructor.
  const PhotoSaveFormat(this.label, this.extension);

  // The name shown on the choice in the Size panel.
  final String label;

  // The file ending for this format ('jpg' / 'png').
  final String extension;
}

// One photo and everything laid over it.
class PhotoEdit {
  // Full path of the photo file on the device.
  final String sourcePath;

  // The photo's size in pixels AS THE APPS SHOW IT (after any
  // camera rotation stored in the file is applied — the size the
  // pick flow read by decoding the picture). The export's canvas
  // maths is computed from these; 0 means "unknown" (an old or
  // damaged save), in which case the export keeps the photo's own
  // shape rather than guessing a crop.
  final int sourceWidth;
  final int sourceHeight;

  // The colour look: the same preset + adjustments model the video
  // editor uses, applied by the same ffmpeg chains.
  final FilterSettings filter;

  // The Fix shelf applied BEFORE the colour look: denoise and
  // automatic light (models/fix_settings.dart). The model's
  // flicker flag exists here for symmetry with the video project,
  // but a still has no flicker: the photo panel never shows the
  // toggle and the photo chain never reads the flag.
  final FixSettings fix;

  // The deep-colour shelf applied AFTER the colour look:
  // vibrance, the per-colour mix, the three-range grading, grain
  // and vignette (models/photo_colour.dart). Photo-only — the
  // video editor's grade chain has no such shelf.
  final PhotoColourSettings colour;

  // The one text title drawn over the photo (empty text = none).
  // Its timing choice exists in the model (shared with video) but
  // means nothing for a still — the photo builder ignores it.
  final TitleSettings title;

  // The one sticker (emoji or badge) drawn over the photo.
  final StickerSettings sticker;

  // The shape the finished photo is saved in.
  final PhotoCanvas canvas;

  // How many quarter turns (90° steps) to the RIGHT the photo is
  // turned, 0–3. 0 = the way it was taken.
  final int quarterTurns;

  // True when the photo is flipped sideways (mirror image).
  final bool flipH;

  // The fine rotation that levels a tilted photo, in whole
  // degrees, −45..45 (see [straightenMin]/[straightenMax]).
  // POSITIVE turns the photo CLOCKWISE, negative counter-
  // clockwise — measured on the real ffmpeg 8.1.2: its rotate
  // filter with a positive angle moved a marker above the centre
  // to the RIGHT, which is a clockwise turn on screen. So a
  // horizon that sags to the right (the photo leaning clockwise)
  // is levelled with a NEGATIVE value. 0 = no straightening: the
  // export chain stays byte-identical to the one from before
  // this field existed.
  final int straighten;

  // The double exposure: an optional second photo blended over
  // the finished picture (models/double_exposure.dart). The
  // default has no second photo, so the blend never happens and
  // the export chain stays byte-identical.
  final DoubleExposureSettings doubleExposure;

  // The frame: a border around the finished picture
  // (models/photo_frame.dart) — a thickness and a colour. The
  // default stands no border, so the pad never happens and the
  // export chain stays byte-identical.
  final PhotoFrameSettings frame;

  // The format the finished photo is saved in (JPG unless the
  // user picks PNG in the Size panel). A property of the SAVE,
  // not of the picture: it changes the delivered file, never a
  // pixel — which is why [isNeutral] below ignores it.
  final PhotoSaveFormat saveFormat;

  // What happens at the canvas shape's edges: the black default
  // crops the photo to fill the shape; Blur/Colour instead place
  // the photo whole and fill the leftover space (the video editor's
  // Background choice — models/background_settings.dart). Only
  // matters for a fixed canvas shape; Original has no leftover.
  final BackgroundSettings background;

  // The steps whose eye is SHUT in the Edits list (wave 47):
  // a step in this set is SKIPPED by the preview and the Save —
  // the export renders the edit as if that step were neutral —
  // while its values stay stored here, untouched, so opening
  // the eye again restores the step exactly. Only steps the
  // edit actually carries can be listed (and rested); an entry
  // naming a step the edit does not carry is inert. Treated as
  // immutable, like the rest of the model: every change builds
  // a fresh set through copyWith. The rendering itself reads
  // the EFFECTIVE edit (models/photo_edit_steps.dart), never
  // this set directly.
  final Set<PhotoEditStep> disabledSteps;

  const PhotoEdit({
    required this.sourcePath,
    this.sourceWidth = 0,
    this.sourceHeight = 0,
    this.filter = const FilterSettings(),
    this.fix = const FixSettings(),
    this.colour = const PhotoColourSettings(),
    this.title = const TitleSettings(),
    this.sticker = const StickerSettings(),
    this.canvas = PhotoCanvas.original,
    this.quarterTurns = 0,
    this.flipH = false,
    this.background = const BackgroundSettings(),
    this.straighten = 0,
    this.doubleExposure = const DoubleExposureSettings(),
    this.frame = const PhotoFrameSettings(),
    this.saveFormat = PhotoSaveFormat.jpg,
    this.disabledSteps = const {},
  });

  // True when [step]'s eye is shut in the Edits list: the step
  // is rested (skipped by the preview and the Save, its values
  // kept). The Edits list's rows read this; the rendering reads
  // the effective edit instead (photo_edit_steps.dart).
  bool isStepDisabled(PhotoEditStep step) => disabledSteps.contains(step);

  // The straighten slider's ends, in degrees — named once so the
  // model (load pinning), the panel (slider min/max) and the
  // tests can never disagree.
  static const int straightenMin = -45;
  static const int straightenMax = 45;

  // True when the look, the fix and the deep-colour shelf change
  // nothing, no turn/flip/straighten is set, no double
  // exposure is active and no frame stands — the export is
  // then a plain (but still real) re-encode of the photo in
  // its own shape, overlays aside. (The background choice
  // cannot affect this: it only acts on fixed canvas shapes,
  // and neutrality already requires the Original shape. The
  // save format cannot affect it either: it changes the
  // delivered file, never the picture.)
  bool get isNeutral =>
      filter.ffmpegChain == null &&
      !fix.isUsedForPhoto &&
      colour.isDefault &&
      canvas == PhotoCanvas.original &&
      quarterTurns == 0 &&
      !flipH &&
      straighten == 0 &&
      !doubleExposure.isActive &&
      !frame.isActive;

  // This photo edit as a plain JSON map for its remembered save:
  // the file, its size, and every choice (sub-models as their own
  // maps, enums by name).
  Map<String, dynamic> toJson() {
    // The shut eyes, by enum name, in the enum's own order (the
    // chain's order): the same set always spells the same list,
    // so a save — or an edit file — never churns its text over
    // the order the eyes happened to be shut in.
    final eyes = disabledSteps.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    return {
      'sourcePath': sourcePath,
      'sourceWidth': sourceWidth,
      'sourceHeight': sourceHeight,
      'filter': filter.toJson(),
      'fix': fix.toJson(),
      'colour': colour.toJson(),
      'title': title.toJson(),
      'sticker': sticker.toJson(),
      'canvas': canvas.name,
      'quarterTurns': quarterTurns,
      'flipH': flipH,
      'background': background.toJson(),
      'straighten': straighten,
      'doubleExposure': doubleExposure.toJson(),
      'frame': frame.toJson(),
      'saveFormat': saveFormat.name,
      'disabledSteps': [for (final step in eyes) step.name],
    };
  }

  // Rebuilds a photo edit from its toJson map. Lenient, in the
  // house style: a missing sub-map or a missing number falls back
  // to its default (saves written before a field existed must
  // still load), an unknown enum name falls back to the default,
  // and only a missing/unreadable source path throws — the store
  // treats that as "no remembered photo", never a crash.
  factory PhotoEdit.fromJson(Map<String, dynamic> json) {
    // Matches the canvas by its enum name, keeping Original when
    // the saved name matches nothing.
    var canvas = PhotoCanvas.original;
    for (final value in PhotoCanvas.values) {
      if (value.name == json['canvas']) canvas = value;
    }
    // The saved quarter turns, pinned into 0–3 whatever was stored.
    final turns = (json['quarterTurns'] as num?)?.toInt() ?? 0;
    // The shut eyes (wave 47), read leniently like everything
    // else here: a save from before the Edits list existed has
    // no key and loads with every eye open, a name that matches
    // no step is skipped (a step from a newer version must not
    // sink the whole save), and a value of the wrong shape
    // reads as no shut eyes at all.
    final disabled = <PhotoEditStep>{};
    final rawSteps = json['disabledSteps'];
    if (rawSteps is List) {
      for (final raw in rawSteps) {
        for (final value in PhotoEditStep.values) {
          if (value.name == raw) disabled.add(value);
        }
      }
    }
    // The save format, matched by its enum name; an unknown name
    // (or none — a save from before the choice existed) is JPG.
    var saveFormat = PhotoSaveFormat.jpg;
    for (final value in PhotoSaveFormat.values) {
      if (value.name == json['saveFormat']) saveFormat = value;
    }
    return PhotoEdit(
      sourcePath: json['sourcePath'] as String,
      sourceWidth: (json['sourceWidth'] as num?)?.toInt() ?? 0,
      sourceHeight: (json['sourceHeight'] as num?)?.toInt() ?? 0,
      filter: json['filter'] is Map
          ? FilterSettings.fromJson(
              (json['filter'] as Map).cast<String, dynamic>())
          : const FilterSettings(),
      // Lenient like the filter: a save from before the Fix shelf
      // existed has no 'fix' key and loads with no fix.
      fix: json['fix'] is Map
          ? FixSettings.fromJson(
              (json['fix'] as Map).cast<String, dynamic>())
          : const FixSettings(),
      // Lenient like the fix: a save from before the deep-colour
      // shelf existed has no 'colour' key and loads all defaults.
      colour: json['colour'] is Map
          ? PhotoColourSettings.fromJson(
              (json['colour'] as Map).cast<String, dynamic>())
          : const PhotoColourSettings(),
      title: json['title'] is Map
          ? TitleSettings.fromJson(
              (json['title'] as Map).cast<String, dynamic>())
          : const TitleSettings(),
      sticker: json['sticker'] is Map
          ? StickerSettings.fromJson(
              (json['sticker'] as Map).cast<String, dynamic>())
          : const StickerSettings(),
      canvas: canvas,
      quarterTurns: turns % 4,
      flipH: json['flipH'] == true,
      // Lenient like the other sub-maps: a save from before the
      // Background choice existed has no key and loads black.
      background: json['background'] is Map
          ? BackgroundSettings.fromJson(
              (json['background'] as Map).cast<String, dynamic>())
          : const BackgroundSettings(),
      // Lenient like the turns: a save from before Straighten
      // existed has no key and loads 0, and a stored value
      // outside the slider's range is pinned into it (damage,
      // not a choice).
      straighten: ((json['straighten'] as num?)?.toInt() ?? 0)
          .clamp(straightenMin, straightenMax)
          .toInt(),
      // Lenient like the fix: a save from before Double Exposure
      // existed has no key and loads with no second photo.
      doubleExposure: json['doubleExposure'] is Map
          ? DoubleExposureSettings.fromJson(
              (json['doubleExposure'] as Map).cast<String, dynamic>())
          : const DoubleExposureSettings(),
      // Lenient like the exposure: a save from before the Frame
      // existed has no key and loads with no border.
      frame: json['frame'] is Map
          ? PhotoFrameSettings.fromJson(
              (json['frame'] as Map).cast<String, dynamic>())
          : const PhotoFrameSettings(),
      saveFormat: saveFormat,
      disabledSteps: disabled,
    );
  }

  // Returns a copy with the given fields changed.
  PhotoEdit copyWith({
    String? sourcePath,
    int? sourceWidth,
    int? sourceHeight,
    FilterSettings? filter,
    FixSettings? fix,
    PhotoColourSettings? colour,
    TitleSettings? title,
    StickerSettings? sticker,
    PhotoCanvas? canvas,
    int? quarterTurns,
    bool? flipH,
    BackgroundSettings? background,
    int? straighten,
    DoubleExposureSettings? doubleExposure,
    PhotoFrameSettings? frame,
    PhotoSaveFormat? saveFormat,
    Set<PhotoEditStep>? disabledSteps,
  }) {
    return PhotoEdit(
      sourcePath: sourcePath ?? this.sourcePath,
      sourceWidth: sourceWidth ?? this.sourceWidth,
      sourceHeight: sourceHeight ?? this.sourceHeight,
      filter: filter ?? this.filter,
      fix: fix ?? this.fix,
      colour: colour ?? this.colour,
      title: title ?? this.title,
      sticker: sticker ?? this.sticker,
      canvas: canvas ?? this.canvas,
      quarterTurns: quarterTurns ?? this.quarterTurns,
      flipH: flipH ?? this.flipH,
      background: background ?? this.background,
      straighten: straighten ?? this.straighten,
      doubleExposure: doubleExposure ?? this.doubleExposure,
      frame: frame ?? this.frame,
      saveFormat: saveFormat ?? this.saveFormat,
      disabledSteps: disabledSteps ?? this.disabledSteps,
    );
  }
}
