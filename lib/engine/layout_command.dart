// layout_command.dart — builds the ONE ffmpeg command that
// bakes a clip into the Clipper Layout (wave 67): the tall
// 1080x1920 stream layout — facecam on top, gameplay below,
// over a blurred, darkened copy of the frame itself.
//
// Like the other builders this class is pure Dart: it only
// produces the argument list from a LayoutGeometry (engine/
// layout_geometry.dart, where every number is worked out and
// unit-tested), so it is unit-tested exactly. The WHOLE
// source file is baked, never just the clip's used window:
// the baked file takes the source's place under the clip
// (EditorState.replaceClipSource), the kept trim window must
// stay valid against it, and only a whole-file bake keeps
// the baked file's duration equal to the source's. The audio
// is copied unchanged — the layout is a picture change only.

import 'layout_geometry.dart';

// Builds the Layout bake's ffmpeg arguments.
class LayoutCommandBuilder {
  // Creates the builder (const: it holds no state).
  const LayoutCommandBuilder();

  // The bake's argument list: [sourcePath] baked with
  // [geometry] into [outputPath].
  List<String> build({
    required String sourcePath,
    required LayoutGeometry geometry,
    required String outputPath,
  }) {
    // The geometry, in the graph's own terms.
    final g = geometry;
    // The filter graph, branch by branch:
    //   cam  — the facecam crop, scaled to the full width at
    //          its pinned height.
    //   game — the full frame scaled to the full width, then
    //          centre-cropped vertically to the height that
    //          shows (a no-op crop when the whole frame fits).
    //   bg   — the full frame scaled to FILL the canvas
    //          (cover, then centre-crop), blurred hard and
    //          darkened: the canvas behind the stack.
    //   fg   — the two regions stacked, cam on top.
    //   out  — the stack over the background, top-aligned so
    //          the seam sits right under the cam region; one
    //          shared pixel format and square pixels out.
    final filter = '[0:v]crop=${g.cropW}:${g.cropH}:${g.cropX}:${g.cropY},'
        'scale=$layoutOutWidth:${g.camHeight},setsar=1[cam];'
        '[0:v]scale=$layoutOutWidth:-2,'
        'crop=$layoutOutWidth:${g.gameVisibleHeight}:0:${g.gameCropY},'
        'setsar=1[game];'
        '[0:v]scale=$layoutOutWidth:$layoutOutHeight:'
        'force_original_aspect_ratio=increase,'
        'crop=$layoutOutWidth:$layoutOutHeight,'
        'gblur=sigma=24,eq=brightness=-0.12,setsar=1[bg];'
        '[cam][game]vstack=inputs=2[fg];'
        '[bg][fg]overlay=0:0,format=yuv420p[outv]';
    return [
      // The one input: the clip's whole source file.
      '-i', sourcePath,
      // The graph above.
      '-filter_complex', filter,
      // The composed picture…
      '-map', '[outv]',
      // …and the source's sound, when it has any, copied
      // bit-for-bit: the layout never re-encodes audio.
      '-map', '0:a?',
      // The picture encoder: the export's own settings
      // family (H.264, a fast preset, high quality) — a baked
      // project source should not be the weak link in a
      // later export.
      '-c:v', 'libx264',
      '-preset', 'veryfast',
      '-crf', '18',
      // The sound: copied unchanged (see above).
      '-c:a', 'copy',
      // Fast start, like every file the app writes.
      '-movflags', '+faststart',
      // The baked file.
      outputPath,
    ];
  }
}
