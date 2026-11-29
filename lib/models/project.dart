// project.dart — the model for a whole editing project.
//
// A project is an ordered list of clips plus the canvas (output frame)
// settings, the project-wide colour look, the transition applied at
// every join, the one text title, the background-music choices, and
// the one sticker (emoji or badge) overlaid on the video.
// The project itself does not know how to edit — EditorState performs
// operations and produces new Project values, which is what makes
// undo simple (keep the old Project, restore it on undo).

import 'audio_settings.dart';
import 'clip.dart';
import 'sticker_settings.dart';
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

  const Project({
    required this.clips,
    this.canvas = CanvasPreset.portrait916,
    this.quality = ExportQuality.p1080,
    this.filter = const FilterSettings(),
    this.transition = TransitionKind.none,
    this.title = const TitleSettings(),
    this.audio = const AudioSettings(),
    this.sticker = const StickerSettings(),
  });

  // The project the app starts with: no clips yet.
  factory Project.empty() => const Project(clips: []);

  // Total length of the exported video: the sum of every clip's used part.
  Duration get totalDuration => clips.fold(
        Duration.zero,
        (sum, clip) => sum + clip.effectiveDuration,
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
      'transition': transition.name,
      'title': title.toJson(),
      'audio': audio.toJson(),
      'sticker': sticker.toJson(),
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

    return Project(
      clips: [
        for (final raw in json['clips'] as List<dynamic>)
          Clip.fromJson((raw as Map).cast<String, dynamic>()),
      ],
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
    );
  }

  // Returns a copy of this project with the given fields changed.
  Project copyWith({
    List<Clip>? clips,
    CanvasPreset? canvas,
    ExportQuality? quality,
    FilterSettings? filter,
    TransitionKind? transition,
    TitleSettings? title,
    AudioSettings? audio,
    StickerSettings? sticker,
  }) {
    return Project(
      clips: clips ?? this.clips,
      canvas: canvas ?? this.canvas,
      quality: quality ?? this.quality,
      filter: filter ?? this.filter,
      transition: transition ?? this.transition,
      title: title ?? this.title,
      audio: audio ?? this.audio,
      sticker: sticker ?? this.sticker,
    );
  }
}
