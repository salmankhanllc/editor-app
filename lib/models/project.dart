// project.dart — the model for a whole editing project.
//
// A project is an ordered list of clips plus the canvas (output frame)
// settings, the project-wide colour look, the transition applied at
// every join, the one text title, the background-music choices, the
// one sticker (emoji or badge) overlaid on the video, the brand logo
// placement, the one picture-in-picture overlay (a video or a
// photo laid over part of the video), the manual captions
// (hand-typed lines, each with its window on the timeline), and
// the timeline markers (bookmarks for cuts, in project-timeline
// seconds — they steer the Split tool and never reach the export),
// and the placed sound effects (short sounds mixed in at one
// moment each — models/placed_sound.dart).
// The project itself does not know how to edit — EditorState performs
// operations and produces new Project values, which is what makes
// undo simple (keep the old Project, restore it on undo).

import 'audio_settings.dart';
import 'background_settings.dart';
import 'captions.dart';
import 'clip.dart';
import 'fix_settings.dart';
import 'logo_settings.dart';
import 'overlay_settings.dart';
import 'placed_sound.dart';
import 'placed_sticker.dart';
import 'sticker_settings.dart';
import 'structural_template.dart';
import 'title_settings.dart';
import 'transition.dart';
import 'video_filter.dart';

// The shape of the exported video frame.
enum CanvasPreset {
  portrait916, // 9:16 — reels / shorts
  landscape169, // 16:9 — classic video
  square11, // 1:1 — square posts
  original, // keep the first clip's own size
}

// Export resolution choice shown to the user as "720p" / "1080p".
enum ExportQuality { p720, p1080 }

// A whole editing project: clips in timeline order + output settings.
class Project {
  // Clips in the order they will appear in the exported video.
  final List<Clip> clips;

  // Chosen output frame shape.
  final CanvasPreset canvas;

  // Chosen output resolution.
  final ExportQuality quality;

  // The colour look applied to EVERY clip in the export (preset grade
  // plus brightness/contrast/saturation adjustments). Project-wide, the
  // way a CapCut filter covers the whole video.
  final FilterSettings filter;

  // The Fix shelf applied to EVERY clip in the export BEFORE the
  // colour look: denoise, automatic light, old-video flicker repair
  // (models/fix_settings.dart). Project-wide like the look, but a
  // separate stage — the fix describes the FOOTAGE (noisy, dark,
  // flickery), the look describes the STYLE laid over it, and a
  // saved look (My Looks) never carries a fix with it.
  final FixSettings fix;

  // The transition applied at EVERY join between clips in the export
  // (none = plain hard cuts, exactly as before transitions existed).
  final TransitionKind transition;

  // The one text title drawn over the exported video (empty text =
  // no title at all).
  final TitleSettings title;

  // The background music of the export: the chosen file, its volume,
  // and whether the clips' own sound is muted under it. No file =
  // the clips' sound alone, exactly as before music existed.
  final AudioSettings audio;

  // The one sticker (an emoji or a graphic badge) drawn over the
  // exported video (no emoji and no badge = no sticker at all). It
  // rides the same PNG-overlay step as the title.
  final StickerSettings sticker;

  // The placement of the user's own brand logo over the exported
  // video (models/logo_settings.dart): on/off, corner, size,
  // opacity. The logo FILE itself is not the project's — it lives
  // in the My Brand kit (storage/brand_store.dart); this is only
  // how THIS project places it. Disabled by default, so a project
  // that never touches it exports exactly as it always has.
  final LogoSettings logo;

  // The one picture-in-picture overlay (models/
  // overlay_settings.dart): an extra video or photo laid over
  // the exported video for part of its length — its file, its
  // spot, its size, its see-through and its window on the
  // timeline. Unlike the logo, the overlay's file is the
  // project's own pick, so the settings carry its path.
  // Disabled by default, so a project that never touches it
  // exports exactly as it always has.
  final OverlaySettings overlay;

  // The manual captions (models/captions.dart): hand-typed
  // lines, each covering a stretch of the video, drawn into the
  // export at the bottom of the frame and written out as the
  // export's .srt sidecar. Disabled by default, so a project
  // that never touches them exports exactly as it always has.
  final CaptionSettings captions;

  // The structural-template slot plan, when this project was
  // started from a structural template (null for every other
  // project). While slots remain unfilled, EditorState trims each
  // added clip to the next slot's length and the editor's status
  // line counts the places left. The plan never locks anything:
  // once a clip is in, it edits like any other clip.
  final TemplatePlan? templatePlan;

  // What fills the canvas space a clip does not cover when its
  // shape differs from the canvas shape (black bars / the clip
  // itself blurred / a flat colour — models/background_settings.dart).
  // Project-wide, like the filter look: every clip's leftover space
  // fills the same way. Defaults to black, the original behaviour.
  final BackgroundSettings background;

  // True when the export evens out its loudness: the finished
  // audio passes through loudnorm aimed at -14 LUFS (the level
  // social platforms expect) so a quiet video and a loud one come
  // out at the same level. An export-time choice — it changes no
  // clip, level or mix setting — so it lives on the project beside
  // the quality choice, and the Quality panel holds its switch.
  // Off (the default) leaves the audio exactly as mixed.
  final bool evenOutLoudness;

  // The file name the user last chose for this project's main
  // export, exactly as typed in the Export panel's File name
  // field (wave 69) — the base name, without the ".mp4" the
  // panel shows as the field's suffix. Empty (the default)
  // means "no name chosen": exports are named the way they
  // always were (a preset's pattern, or the dated name). The
  // name is cleaned and uniquified at export time (see
  // storage/export_name.dart), never here — what is stored is
  // the user's own words, so the field can show them back
  // exactly as typed when the project is opened again. Like
  // the loudness choice it is export furniture, not an edit:
  // changing it is not an undo step (see
  // EditorState.setExportName).
  final String exportName;

  // The placed SOUND EFFECTS (wave 70): short sounds mixed
  // into the export at one moment each, on top of the clips'
  // sound and the music — a whoosh on a cut, a pop on a title.
  // Each placement owns a copy of its file inside the app's
  // storage (see models/placed_sound.dart), so the list is
  // just descriptions. Kept sorted by start time (EditorState
  // keeps it so). Empty (the default) = no placed sounds: the
  // export's arguments stay byte-identical to a project made
  // before they existed (a builder test pins that).
  final List<PlacedSound> sounds;

  // The placed ANIMATED STICKERS (wave 78): short looping
  // animations the app draws itself (the user's own words in
  // an animated style, or one of the built-in drawn
  // graphics), composited into the export at one moment
  // each, at one place on the frame, for a chosen stretch.
  // Each placement owns a copy of its rendered animated
  // file inside the app's storage (see
  // models/placed_sticker.dart), so the list is just
  // descriptions. Kept sorted by start time (EditorState
  // keeps it so). Empty (the default) = no animated
  // stickers: the export's arguments stay byte-identical to
  // a project made before they existed (a builder test pins
  // that). NOT the project's one static sticker above —
  // that is a single still picture for the whole video;
  // these are timeline citizens, like the placed sounds.
  final List<PlacedSticker> animatedStickers;

  // The timeline MARKERS (wave 34): bookmarks the user drops at
  // moments they mean to cut at, each stored as seconds along the
  // PROJECT timeline in export time — the same clock
  // [totalDuration] reads (an ignored clip contributes no time,
  // exactly as it contributes none there). The list is kept
  // SORTED, every value inside [0, totalDuration], and no two
  // markers closer than [markerSpacingSeconds] (EditorState's
  // add rule and [normalizeMarkers] both keep that shape).
  // Markers are pure editing furniture: the Split tool snaps to
  // them, the Trim panel lists them, and the export never sees
  // them — a project with markers exports byte-identically to
  // the same project without (a builder test pins that).
  final List<double> markers;

  // How close two markers may sit, in seconds: adding a marker
  // this near an existing one is a no-op instead of a duplicate
  // (two bookmarks a twentieth of a second apart are one
  // bookmark the user tapped twice).
  static const double markerSpacingSeconds = 0.05;

  // How near the split point must come to a marker, in seconds,
  // for the split point to snap exactly onto it (EditorState's
  // setSplitOffset): a nudge's worth of slop, so aiming at a
  // marker lands ON it instead of a hair beside it.
  static const double markerSnapSeconds = 0.15;

  const Project({
    required this.clips,
    this.canvas = CanvasPreset.portrait916,
    this.quality = ExportQuality.p1080,
    this.filter = const FilterSettings(),
    this.fix = const FixSettings(),
    this.transition = TransitionKind.none,
    this.title = const TitleSettings(),
    this.audio = const AudioSettings(),
    this.sticker = const StickerSettings(),
    this.logo = const LogoSettings(),
    this.overlay = const OverlaySettings(),
    this.captions = const CaptionSettings(),
    this.templatePlan,
    this.background = const BackgroundSettings(),
    this.evenOutLoudness = false,
    this.markers = const [],
    this.exportName = '',
    this.sounds = const [],
    this.animatedStickers = const [],
  });

  // Brings raw marker values into the stored shape: non-finite
  // and negative values dropped, values past the end pinned to
  // [totalSeconds], the rest sorted, and any value within
  // [markerSpacingSeconds] of one already kept dropped (the
  // lower one wins). Used by fromJson, whose input is a saved
  // file that may predate the spacing rule or outlive a trim
  // that shortened the project under its markers.
  static List<double> normalizeMarkers(
    Iterable<double> values,
    double totalSeconds,
  ) {
    // The end markers may sit at: never negative, even for an
    // empty project.
    final end = totalSeconds < 0 ? 0.0 : totalSeconds;
    // The candidates that survive the range rules, sorted.
    final sorted = [
      for (final value in values)
        if (value.isFinite && value >= 0) value > end ? end : value,
    ]..sort();
    // The kept markers: a candidate too close to the last kept
    // one is the same bookmark — drop it.
    final kept = <double>[];
    for (final value in sorted) {
      if (kept.isNotEmpty &&
          value - kept.last <= markerSpacingSeconds) {
        continue;
      }
      kept.add(value);
    }
    return kept;
  }

  // The project the app starts with: no clips yet.
  factory Project.empty() => const Project(clips: []);

  // Total length of the exported video: the sum of every clip's used
  // part. Ignored clips count for nothing here — they sit on the
  // timeline but are not in the export, so no total anywhere in the
  // app (the editor's status line, the project lists, the export's
  // own progress) may charge the user for their length.
  Duration get totalDuration => clips.fold(
        Duration.zero,
        (sum, clip) =>
            sum + (clip.ignored ? Duration.zero : clip.effectiveDuration),
      );

  // True when there is nothing to export yet.
  bool get isEmpty => clips.isEmpty;

  // The output frame size in pixels for the current canvas + quality.
  //
  // For the fixed presets the size follows the quality (720p / 1080p).
  // For CanvasPreset.original the FIRST clip's own size is used (falling
  // back to 1280x720 when there are no clips or the size is unknown), so
  // every clip is scaled/padded to one shared frame and can be joined.
  ({int width, int height}) canvasSize() {
    switch (canvas) {
      case CanvasPreset.portrait916:
        return quality == ExportQuality.p1080
            ? (width: 1080, height: 1920)
            : (width: 720, height: 1280);
      case CanvasPreset.landscape169:
        return quality == ExportQuality.p1080
            ? (width: 1920, height: 1080)
            : (width: 1280, height: 720);
      case CanvasPreset.square11:
        return quality == ExportQuality.p1080
            ? (width: 1080, height: 1080)
            : (width: 720, height: 720);
      case CanvasPreset.original:
        if (clips.isNotEmpty &&
            clips.first.sourceWidth > 0 &&
            clips.first.sourceHeight > 0) {
          return (
            width: clips.first.sourceWidth,
            height: clips.first.sourceHeight
          );
        }
        return (width: 1280, height: 720);
    }
  }

  // This project as a plain JSON map for the project auto-save:
  // every clip and every project-wide setting, enums by name.
  Map<String, dynamic> toJson() {
    return {
      'canvas': canvas.name,
      'quality': quality.name,
      'filter': filter.toJson(),
      'fix': fix.toJson(),
      'transition': transition.name,
      'title': title.toJson(),
      'audio': audio.toJson(),
      'sticker': sticker.toJson(),
      'logo': logo.toJson(),
      'overlay': overlay.toJson(),
      'captions': captions.toJson(),
      // Null when the project carries no plan — the key stays, so
      // the map's shape never changes (the audio map's habit).
      'templatePlan': templatePlan?.toJson(),
      'background': background.toJson(),
      'evenOutLoudness': evenOutLoudness,
      // The markers ride as plain seconds (a list of numbers is
      // JSON as it stands); the key is always present, so the
      // map's shape never changes.
      'markers': markers,
      // The chosen export file name rides as the plain string
      // it is; the key is always present, same habit.
      'exportName': exportName,
      // The placed sounds ride as their own maps; the key is
      // always present, same habit.
      'sounds': [for (final sound in sounds) sound.toJson()],
      // The placed animated stickers ride as their own maps
      // the same way; the key is always present, same habit.
      'animatedStickers': [
        for (final sticker in animatedStickers) sticker.toJson(),
      ],
      'clips': [for (final clip in clips) clip.toJson()],
    };
  }

  // Rebuilds a project from its toJson map. Throws on any missing
  // or wrongly-typed field (the project store catches that and
  // treats the save as unreadable); unknown enum names fall back
  // to the constructor's defaults, the same damaged-value habit as
  // the defaults store.
  factory Project.fromJson(Map<String, dynamic> json) {
    // Matches one choice by its enum name, keeping [fallback] when
    // the saved name matches nothing.
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) {
      for (final value in values) {
        if (value.name == name) return value;
      }
      return fallback;
    }

    // The clips are rebuilt FIRST, ahead of the constructor call:
    // the markers' load rule pins them to the project's total
    // length, which only the clips can say.
    final clips = [
      for (final raw in json['clips'] as List<dynamic>)
        Clip.fromJson((raw as Map).cast<String, dynamic>()),
    ];
    // The project's total length in seconds, counted exactly as
    // totalDuration counts it (ignored clips contribute nothing).
    final totalSeconds = clips.fold(
          Duration.zero,
          (sum, clip) =>
              sum + (clip.ignored ? Duration.zero : clip.effectiveDuration),
        ).inMicroseconds /
        Duration.microsecondsPerSecond;

    return Project(
      clips: clips,
      canvas: pick(
        CanvasPreset.values,
        json['canvas'],
        CanvasPreset.portrait916,
      ),
      quality: pick(
        ExportQuality.values,
        json['quality'],
        ExportQuality.p1080,
      ),
      filter: FilterSettings.fromJson(
        (json['filter'] as Map).cast<String, dynamic>(),
      ),
      // The fix key is read leniently: saves written before the
      // Fix shelf existed carry no 'fix' key at all, and they must
      // still load — with no fix, as they were saved.
      fix: json['fix'] is Map
          ? FixSettings.fromJson(
              (json['fix'] as Map).cast<String, dynamic>(),
            )
          : const FixSettings(),
      transition: pick(
        TransitionKind.values,
        json['transition'],
        TransitionKind.none,
      ),
      title: TitleSettings.fromJson(
        (json['title'] as Map).cast<String, dynamic>(),
      ),
      audio: AudioSettings.fromJson(
        (json['audio'] as Map).cast<String, dynamic>(),
      ),
      // The sticker key is read leniently: saves written before
      // stickers existed carry no 'sticker' key at all, and they
      // must still load — with no sticker, as they were saved.
      sticker: json['sticker'] is Map
          ? StickerSettings.fromJson(
              (json['sticker'] as Map).cast<String, dynamic>(),
            )
          : const StickerSettings(),
      // The logo key is read leniently the same way: saves
      // written before My Brand existed carry no 'logo' key at
      // all, and they must still load — with the logo off, as
      // they were saved.
      logo: json['logo'] is Map
          ? LogoSettings.fromJson(
              (json['logo'] as Map).cast<String, dynamic>(),
            )
          : const LogoSettings(),
      // The overlay key is read leniently the same way: saves
      // written before the overlay existed carry no 'overlay'
      // key at all, and they must still load — with no overlay,
      // as they were saved.
      overlay: json['overlay'] is Map
          ? OverlaySettings.fromJson(
              (json['overlay'] as Map).cast<String, dynamic>(),
            )
          : const OverlaySettings(),
      // The captions key is read leniently the same way: saves
      // written before manual captions existed carry no
      // 'captions' key at all, and they must still load — with
      // captions off, as they were saved.
      captions: json['captions'] is Map
          ? CaptionSettings.fromJson(
              (json['captions'] as Map).cast<String, dynamic>(),
            )
          : const CaptionSettings(),
      // The template plan is read leniently the same way: saves
      // written before structural templates existed carry no plan
      // (or a null one), and they must still load — planless, as
      // they were saved.
      templatePlan: json['templatePlan'] is Map
          ? TemplatePlan.fromJson(
              (json['templatePlan'] as Map).cast<String, dynamic>(),
            )
          : null,
      // The background key is read leniently the same way: saves
      // written before the Background choice existed carry no
      // 'background' key, and they must still load — with the
      // black default they were saved under.
      background: json['background'] is Map
          ? BackgroundSettings.fromJson(
              (json['background'] as Map).cast<String, dynamic>(),
            )
          : const BackgroundSettings(),
      // The loudness key is read leniently the same way: saves
      // written before the choice existed carry no key, and they
      // must still load — with the off default they were saved
      // under.
      evenOutLoudness: json['evenOutLoudness'] as bool? ?? false,
      // The markers key is read leniently the same way: saves
      // written before markers existed carry no key, and they
      // must still load — with no markers, as they were saved.
      // Values that are present are normalised against the
      // clips' total (negatives dropped, the tail pinned to the
      // end, near-duplicates merged — see normalizeMarkers), so
      // a stored list always wakes up in the stored shape.
      markers: json['markers'] is List
          ? normalizeMarkers(
              [
                for (final raw in json['markers'] as List<dynamic>)
                  if (raw is num) raw.toDouble(),
              ],
              totalSeconds,
            )
          : const [],
      // The export-name key is read leniently the same way:
      // saves written before the File name field existed carry
      // no key, and they must still load — with no name chosen,
      // as they were saved. A non-string value reads the same.
      exportName: json['exportName'] is String
          ? json['exportName'] as String
          : '',
      // The sounds key is read leniently the same way: saves
      // written before placed sounds existed carry no key,
      // and they must still load — with no sounds, as they
      // were saved. An entry whose shape is not a placement's
      // is skipped rather than losing the whole save over one
      // sound (PlacedSound.fromJson throws on a bad shape;
      // the try turns that into a skip here, and only here —
      // the project store's unreadable-save rule is about the
      // project's own facts, not one effect's).
      sounds: json['sounds'] is List
          ? [
              for (final raw in json['sounds'] as List<dynamic>)
                if (raw is Map)
                  for (final sound in _tryPlacedSound(raw)) sound,
            ]
          : const [],
      // The animated stickers key is read leniently the
      // same way: saves written before animated stickers
      // existed carry no key, and they must still load —
      // with no stickers, as they were saved. An entry
      // whose shape is not a placement's is skipped rather
      // than losing the whole save over one sticker (the
      // sounds read's rule, for the same reason).
      animatedStickers: json['animatedStickers'] is List
          ? [
              for (final raw in json['animatedStickers'] as List<dynamic>)
                if (raw is Map)
                  for (final sticker in _tryPlacedSticker(raw)) sticker,
            ]
          : const [],
    );
  }

  // Reads ONE saved placed animated sticker, answering a
  // one-element list on success and an empty one when the
  // saved shape is not a placement's (see the animated
  // stickers read in fromJson: a damaged entry is skipped,
  // never fatal — the placed sounds' _tryPlacedSound,
  // mirrored).
  static List<PlacedSticker> _tryPlacedSticker(
    Map<dynamic, dynamic> raw,
  ) {
    try {
      return [PlacedSticker.fromJson(raw.cast<String, dynamic>())];
    } catch (_) {
      return const [];
    }
  }

  // Reads ONE saved placed sound, answering a one-element
  // list on success and an empty one when the saved shape is
  // not a placement's (see the sounds read in fromJson: a
  // damaged entry is skipped, never fatal).
  static List<PlacedSound> _tryPlacedSound(Map<dynamic, dynamic> raw) {
    try {
      return [PlacedSound.fromJson(raw.cast<String, dynamic>())];
    } catch (_) {
      return const [];
    }
  }

  // Returns a copy of this project with the given fields changed.
  Project copyWith({
    List<Clip>? clips,
    CanvasPreset? canvas,
    ExportQuality? quality,
    FilterSettings? filter,
    FixSettings? fix,
    TransitionKind? transition,
    TitleSettings? title,
    AudioSettings? audio,
    StickerSettings? sticker,
    LogoSettings? logo,
    OverlaySettings? overlay,
    CaptionSettings? captions,
    TemplatePlan? templatePlan,
    BackgroundSettings? background,
    bool? evenOutLoudness,
    List<double>? markers,
    String? exportName,
    List<PlacedSound>? sounds,
    List<PlacedSticker>? animatedStickers,
  }) {
    return Project(
      clips: clips ?? this.clips,
      canvas: canvas ?? this.canvas,
      quality: quality ?? this.quality,
      filter: filter ?? this.filter,
      fix: fix ?? this.fix,
      transition: transition ?? this.transition,
      title: title ?? this.title,
      audio: audio ?? this.audio,
      sticker: sticker ?? this.sticker,
      logo: logo ?? this.logo,
      overlay: overlay ?? this.overlay,
      captions: captions ?? this.captions,
      templatePlan: templatePlan ?? this.templatePlan,
      background: background ?? this.background,
      evenOutLoudness: evenOutLoudness ?? this.evenOutLoudness,
      markers: markers ?? this.markers,
      exportName: exportName ?? this.exportName,
      sounds: sounds ?? this.sounds,
      animatedStickers: animatedStickers ?? this.animatedStickers,
    );
  }
}
