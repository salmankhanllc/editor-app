// cutout_command.dart — builds the ffmpeg commands of a
// Person Cutout bake (wave 73): the frame extraction that
// feeds the person reader, the all-person mask the
// no-person moments fall back to, and the composite that
// puts the person over their new background.
//
// Like every builder in this app, this class is pure Dart:
// it only produces argument lists from facts, so each one
// is unit-tested exactly. The bake that runs them (and
// reads the masks between the extraction and the
// composite) is engine/cutout_service.dart; the decisions
// the arguments embody (frame rate, read size, limits)
// are models/cutout_settings.dart's.
//
// The composite's shape, in one paragraph: the source
// window is split — one branch becomes the foreground by
// having the mask sequence's brightness merged into its
// alpha channel (alphamerge: white in the mask = the
// person stays, black = see-through, grey = a soft edge);
// the other branch, or a colour, or another photo, becomes
// the background; overlay lays the person over it. Frames
// whose reading found no person carry an ALL-WHITE mask
// (see buildWhiteMask), so for those moments the composite
// is the original frame itself — never a hole.

import '../models/cutout_settings.dart';
import 'ffmpeg_command_builder.dart';

/// Builds the Person Cutout bake's ffmpeg arguments.
class CutoutCommandBuilder {
  /// Creates the builder (const: it holds no state).
  const CutoutCommandBuilder();

  /// A Duration as ffmpeg's -ss / -t speak it: seconds
  /// with millisecond precision ("12.340").
  static String _seconds(Duration d) =>
      (d.inMilliseconds / 1000).toStringAsFixed(3);

  /// The all-person mask: one white PNG of [width] x
  /// [height] (the read size), written to [outputPath].
  /// The bake copies this file into every mask slot whose
  /// frame held no person (see the header).
  List<String> buildWhiteMask({
    required int width,
    required int height,
    required String outputPath,
  }) {
    return [
      // A generated solid-white picture as the one input.
      '-f', 'lavfi',
      '-i', 'color=c=white:size=${width}x$height',
      // One frame only: this is a still, not a video.
      '-frames:v', '1',
      // The mask file (PNG by its extension).
      outputPath,
    ];
  }

  /// The frame extraction: the source's used window
  /// ([windowStart]..+[windowLength]) read as JPEG frames
  /// at [frameRate] per second, scaled to the read size
  /// ([readWidth] x [readHeight]), written to
  /// [framesPattern] (an ffmpeg image pattern like
  /// ".../f%04d.jpg"). The person reader reads these; the
  /// composite never does (its foreground is the source
  /// itself, at full size).
  List<String> buildFrameExtraction({
    required String sourcePath,
    required Duration windowStart,
    required Duration windowLength,
    required int frameRate,
    required int readWidth,
    required int readHeight,
    required String framesPattern,
  }) {
    return [
      // Seek to the window's start before opening the
      // input (fast, and frame-accurate in this ffmpeg).
      '-ss', _seconds(windowStart),
      // The clip's source file.
      '-i', sourcePath,
      // Only the used window is read.
      '-t', _seconds(windowLength),
      // No sound is needed for outline reading.
      '-an',
      // The reading rate and size (models/cutout_settings
      // decided both): fps first, then the scale.
      '-vf', 'fps=$frameRate,scale=$readWidth:$readHeight',
      // JPEG quality 3 (near the top of its 2–31 scale,
      // lower is better): the reader wants a clean frame,
      // and these files are deleted when the bake ends.
      '-q:v', '3',
      // The frame files.
      framesPattern,
    ];
  }

  /// The video composite: the source window at
  /// [sourcePath], the mask sequence at [maskPattern]
  /// (read at [frameRate] per second), and the [settings]'
  /// background, composed into [outputPath] at the
  /// source's full [sourceWidth] x [sourceHeight].
  List<String> buildComposite({
    required String sourcePath,
    required Duration windowStart,
    required Duration windowLength,
    required String maskPattern,
    required int frameRate,
    required int sourceWidth,
    required int sourceHeight,
    required CutoutSettings settings,
    required String outputPath,
  }) {
    // The frame's size, as the graph speaks it.
    final w = sourceWidth;
    final h = sourceHeight;
    // The person branch, shared by every background: the
    // source gains an alpha channel from the mask's
    // brightness. The mask is scaled to the full frame —
    // it was read smaller (see the header of
    // cutout_settings.dart) and its softness survives the
    // stretch.
    final person = '[0:v]format=rgba[fgmain];'
        '[1:v]scale=$w:$h,format=gray[mask];'
        '[fgmain][mask]alphamerge[fg];';
    // The background branch, per the user's choice, ending
    // in the overlay that lays the person over it.
    final String graph;
    // The input list beyond the source and the masks: the
    // background photo, for the image choice only.
    final extraInputs = <String>[];
    switch (settings.kind) {
      case CutoutBackgroundKind.blur:
        // The background is the scene itself, blurred
        // hard: the source splits, one half for the
        // person, one half for the blur (its sigma is the
        // Background fill's own, so the two features blur
        // alike).
        graph = '[0:v]split=2[va][vb];'
            '[va]format=rgba[fgmain];'
            '[vb]gblur=sigma=${FfmpegCommandBuilder.backgroundBlurSigma(w)},'
            'setsar=1[bg];'
            '[1:v]scale=$w:$h,format=gray[mask];'
            '[fgmain][mask]alphamerge[fg];'
            '[bg][fg]overlay=0:0:shortest=1,format=yuv420p,setsar=1[outv]';
      case CutoutBackgroundKind.colour:
        // The background is one flat colour, generated in
        // the graph (an endless source; the overlay's
        // shortest=1 ends it with the person).
        graph = '$person'
            'color=c=${settings.colour.ffmpegColour}:size=${w}x$h[bg];'
            '[bg][fg]overlay=0:0:shortest=1,format=yuv420p,setsar=1[outv]';
      case CutoutBackgroundKind.image:
        // The background is the user's photo, looped as a
        // still and scaled to COVER the frame (fill, then
        // centre-crop the overflow) — the Background
        // fill's cover habit.
        extraInputs.addAll(['-loop', '1', '-i', settings.imagePath!]);
        graph = '$person'
            '[2:v]scale=$w:$h:force_original_aspect_ratio=increase,'
            'crop=$w:$h,setsar=1[bg];'
            '[bg][fg]overlay=0:0:shortest=1,format=yuv420p,setsar=1[outv]';
    }
    return [
      // Seek to the window's start, then the source.
      '-ss', _seconds(windowStart),
      '-i', sourcePath,
      // The mask sequence, at the rate it was read.
      '-framerate', '$frameRate',
      '-i', maskPattern,
      // The background photo, when the choice needs one.
      ...extraInputs,
      // The graph above.
      '-filter_complex', graph,
      // The composed picture…
      '-map', '[outv]',
      // …and the window's sound, when the source has any.
      '-map', '0:a?',
      // The picture encoder: the bake family's own
      // settings (H.264, a fast preset, high quality) — a
      // baked project source should not be the weak link
      // in a later export.
      '-c:v', 'libx264',
      '-preset', 'veryfast',
      '-crf', '18',
      // The sound is RE-encoded, not copied (the Layout
      // bake copies): a clip can come from a WebM download
      // whose Opus sound an MP4 cannot hold bit-for-bit,
      // and a refused composite would waste the whole
      // bake. AAC at 160k is the export's own family.
      '-c:a', 'aac',
      '-b:a', '160k',
      // Only the window, however the graph's sources run.
      '-t', _seconds(windowLength),
      // Fast start, like every file the app writes.
      '-movflags', '+faststart',
      // The baked file.
      outputPath,
    ];
  }

  /// The still's reading copy: the photo at [photoPath]
  /// scaled to the read size ([readWidth] x [readHeight])
  /// as one JPEG at [outputPath]. A photo can be far
  /// bigger than the outline needs (and than the reader
  /// should hold in memory); the mask read from this copy
  /// is stretched back over the full photo by the still
  /// composite, exactly like a video frame's mask.
  List<String> buildStillReadCopy({
    required String photoPath,
    required int readWidth,
    required int readHeight,
    required String outputPath,
  }) {
    return [
      // The photo itself.
      '-i', photoPath,
      // Scaled to the read size (decided by
      // cutout_settings.dart, like the video frames).
      '-vf', 'scale=$readWidth:$readHeight',
      // One frame: a still in, a still out.
      '-frames:v', '1',
      // JPEG quality 3, like the video frames.
      '-q:v', '3',
      // The reading copy.
      outputPath,
    ];
  }

  /// The still composite: the photo at [photoPath], its
  /// one mask at [maskPath], and the [settings]'
  /// background, composed into [outputPath] (a PNG) at the
  /// photo's full [width] x [height]. The video
  /// composite's single-frame twin: same graph, one frame.
  List<String> buildStillComposite({
    required String photoPath,
    required String maskPath,
    required int width,
    required int height,
    required CutoutSettings settings,
    required String outputPath,
  }) {
    // The frame's size, as the graph speaks it.
    final w = width;
    final h = height;
    // The person branch: the photo gains its alpha from
    // the mask (scaled to the photo, in case the reading
    // came back at a different size).
    final person = '[0:v]format=rgba[fgmain];'
        '[1:v]scale=$w:$h,format=gray[mask];'
        '[fgmain][mask]alphamerge[fg];';
    // The background branch, per the user's choice.
    final String graph;
    // The input list beyond the photo and the mask: the
    // background photo, for the image choice only.
    final extraInputs = <String>[];
    switch (settings.kind) {
      case CutoutBackgroundKind.blur:
        // The photo itself, blurred hard, behind the
        // person (see the video composite's blur branch).
        graph = '[0:v]split=2[va][vb];'
            '[va]format=rgba[fgmain];'
            '[vb]gblur=sigma=${FfmpegCommandBuilder.backgroundBlurSigma(w)},'
            'setsar=1[bg];'
            '[1:v]scale=$w:$h,format=gray[mask];'
            '[fgmain][mask]alphamerge[fg];'
            '[bg][fg]overlay=0:0,format=rgb24,setsar=1[outv]';
      case CutoutBackgroundKind.colour:
        // One flat colour behind the person.
        graph = '$person'
            'color=c=${settings.colour.ffmpegColour}:size=${w}x$h[bg];'
            '[bg][fg]overlay=0:0,format=rgb24,setsar=1[outv]';
      case CutoutBackgroundKind.image:
        // The user's other photo, covering the frame.
        extraInputs.addAll(['-i', settings.imagePath!]);
        graph = '$person'
            '[2:v]scale=$w:$h:force_original_aspect_ratio=increase,'
            'crop=$w:$h,setsar=1[bg];'
            '[bg][fg]overlay=0:0,format=rgb24,setsar=1[outv]';
    }
    return [
      // The photo being cut out.
      '-i', photoPath,
      // Its mask.
      '-i', maskPath,
      // The background photo, when the choice needs one.
      ...extraInputs,
      // The graph above.
      '-filter_complex', graph,
      // The composed picture.
      '-map', '[outv]',
      // One frame: a still in, a still out.
      '-frames:v', '1',
      // The finished photo (PNG by its extension: lossless,
      // and the photo editor reads it like any photo).
      outputPath,
    ];
  }
}
