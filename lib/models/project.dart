// project.dart — the model for a whole editing project.
//
// A project is an ordered list of clips plus the canvas (output frame)
// settings. The project itself does not know how to edit — EditorState
// performs operations and produces new Project values, which is what makes
// undo simple (keep the old Project, restore it on undo).

import 'clip.dart';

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

  const Project({
    required this.clips,
    this.canvas = CanvasPreset.portrait916,
    this.quality = ExportQuality.p1080,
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

  // Returns a copy of this project with the given fields changed.
  Project copyWith({
    List<Clip>? clips,
    CanvasPreset? canvas,
    ExportQuality? quality,
  }) {
    return Project(
      clips: clips ?? this.clips,
      canvas: canvas ?? this.canvas,
      quality: quality ?? this.quality,
    );
  }
}
