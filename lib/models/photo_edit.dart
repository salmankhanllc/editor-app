// photo_edit.dart — the model for ONE photo being edited: the photo
// file plus the same look tools the video editor has (filter look,
// text title, sticker), a canvas shape, and the basic turns.
//
// A photo edit is deliberately NOT a video Project: it has no clips,
// no timeline and no duration — it is one still picture and the
// choices laid over it. It lives in its own remembered save (see
// storage/photo_store.dart), never in the video ProjectLibrary, so
// photos never pollute the projects list. Like every other model
// here it is immutable: the photo screen replaces the whole value
// on every change.

import 'sticker_settings.dart';
import 'title_settings.dart';
import 'video_filter.dart';

// The shape the finished photo is saved in. The fixed shapes crop
// the photo to fill them, centred (crop-to-fill — the photo screen's
// Size panel says so in plain words); "Original" keeps the photo's
// own shape. [aspectWidth]/[aspectHeight] are the shape as a simple
// fraction (0/0 for Original, which has no fixed shape).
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

  const PhotoEdit({
    required this.sourcePath,
    this.sourceWidth = 0,
    this.sourceHeight = 0,
    this.filter = const FilterSettings(),
    this.title = const TitleSettings(),
    this.sticker = const StickerSettings(),
    this.canvas = PhotoCanvas.original,
    this.quarterTurns = 0,
    this.flipH = false,
  });

  // True when the look changes nothing and no turn/flip is set —
  // the export is then a plain (but still real) re-encode of the
  // photo in its own shape, overlays aside.
  bool get isNeutral =>
      filter.ffmpegChain == null &&
      canvas == PhotoCanvas.original &&
      quarterTurns == 0 &&
      !flipH;

  // This photo edit as a plain JSON map for its remembered save:
  // the file, its size, and every choice (sub-models as their own
  // maps, enums by name).
  Map<String, dynamic> toJson() {
    return {
      'sourcePath': sourcePath,
      'sourceWidth': sourceWidth,
      'sourceHeight': sourceHeight,
      'filter': filter.toJson(),
      'title': title.toJson(),
      'sticker': sticker.toJson(),
      'canvas': canvas.name,
      'quarterTurns': quarterTurns,
      'flipH': flipH,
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
    return PhotoEdit(
      sourcePath: json['sourcePath'] as String,
      sourceWidth: (json['sourceWidth'] as num?)?.toInt() ?? 0,
      sourceHeight: (json['sourceHeight'] as num?)?.toInt() ?? 0,
      filter: json['filter'] is Map
          ? FilterSettings.fromJson(
              (json['filter'] as Map).cast<String, dynamic>())
          : const FilterSettings(),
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
    );
  }

  // Returns a copy with the given fields changed.
  PhotoEdit copyWith({
    String? sourcePath,
    int? sourceWidth,
    int? sourceHeight,
    FilterSettings? filter,
    TitleSettings? title,
    StickerSettings? sticker,
    PhotoCanvas? canvas,
    int? quarterTurns,
    bool? flipH,
  }) {
    return PhotoEdit(
      sourcePath: sourcePath ?? this.sourcePath,
      sourceWidth: sourceWidth ?? this.sourceWidth,
      sourceHeight: sourceHeight ?? this.sourceHeight,
      filter: filter ?? this.filter,
      title: title ?? this.title,
      sticker: sticker ?? this.sticker,
      canvas: canvas ?? this.canvas,
      quarterTurns: quarterTurns ?? this.quarterTurns,
      flipH: flipH ?? this.flipH,
    );
  }
}
