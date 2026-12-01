// frame_save_service.dart — renders ONE frame of a clip as a
// finished photo: the frame at a chosen moment of the clip's
// played timeline, fitted onto the project's canvas and graded
// with the project's look, written as a single JPEG. The
// Filters panel's "Save this frame as a photo" button (wave
// 58) is its one caller: it renders through here, then
// delivers the file into the Gallery's Pictures/Editor album
// through MediaSaver — the photo editor's own road, under the
// same dated image name every finished photo gets.
//
// THE GRADE IS THE EXPORT'S. The graph below composes the
// selected clip's grade exactly the way
// FfmpegCommandBuilder composes the clip's segment in build():
//   * the clip fitted into the canvas (the builder's own
//     three fill spellings — black bars, a flat colour, or
//     the clip itself blurred behind),
//   * the setsar + pixel-format normalisation,
//   * the project's Fix chain (footage first),
//   * the project's look: at full intensity its whole chain;
//     below full, the graded branch (the grade source plus
//     the Character bundle) split off and blended with the
//     fixed original at the project's intensity, the hand
//     adjustments after the blend — the builder's blend
//     branch, statement for statement, over one frame
//     instead of a stream. So the saved photo carries the
//     intensity the EXPORT would apply, not the compare
//     strip's full-strength reading (wave 56 owns that
//     simplification for its on-screen picture; a saved
//     photo is a delivery, and a delivery reads the export).
// The export's TIMING stages (the backwards stage, the
// speed's setpts, the shared frame rate) are not in the
// graph: they move frames in time, and this render has
// exactly one frame — WHICH frame it is has already been
// decided by the seek (see [saveFrame]'s offset). The clip's
// per-clip Effect is not baked either: the grade here is the
// PROJECT's look (the compare strip's grade), and the Effect
// is a step of the clip's own panel, not of the look.
//
// Every spelling here was rendered through the real ffmpeg
// 8.1.2 before it was written down (the smoke test carries
// the measured numbers: a red frame under Black & White
// comes out at grey 76; at half intensity it comes out
// halfway there, (164, 39, 37)).
//
// A render is a DELIVERY, not a decoration: failures throw a
// FrameSaveException carrying the runner's real error text
// (LESSONS.md rule 3) — never a silent null. The panel shows
// the reason and saves nothing.

import 'dart:io';

import '../models/background_settings.dart';
import '../models/clip.dart';
import '../models/project.dart';
import 'ffmpeg_command_builder.dart';
import 'ffmpeg_runner.dart';

// A frame render failure with the real reason in [message].
// toString() returns just the message, so showing the
// exception directly never adds "Exception:" noise in front
// of the reason (the MediaSaveException shape).
class FrameSaveException implements Exception {
  // The real reason, exactly as the render reported it.
  final String message;

  const FrameSaveException(this.message);

  @override
  String toString() => message;
}

// What every frame renderer must be able to do.
abstract class FrameSaveService {
  // Renders the frame at [outputOffset] — a position along
  // [clip]'s PLAYED timeline, in export time (the clock the
  // preview's transport bar speaks: 0 is the used part's
  // first played moment, [Clip.playedDuration] its last) —
  // fitted onto [project]'s canvas, graded with [project]'s
  // fix + look, and written as one JPEG to [outputPath].
  // Answers the written file. Throws a FrameSaveException
  // with the real reason when the render fails, and writes
  // nothing usable then. Implementations never touch the
  // project: saving a frame is not an edit.
  Future<File> saveFrame({
    required Project project,
    required Clip clip,
    required Duration outputOffset,
    required String outputPath,
  });
}

// Renders frames by running the composed graph (see the file
// header) through the platform's FfmpegRunner — the same
// argument list runs on the system ffmpeg (desktop) and
// ffmpeg-kit (Android).
class FfmpegFrameSaveService implements FrameSaveService {
  // The executor the render command runs through.
  final FfmpegRunner runner;

  const FfmpegFrameSaveService({required this.runner});

  @override
  Future<File> saveFrame({
    required Project project,
    required Clip clip,
    required Duration outputOffset,
    required String outputPath,
  }) async {
    // The full argument list for this frame (composed below).
    final args = argumentsFor(
      project: project,
      clip: clip,
      outputOffset: outputOffset,
      outputPath: outputPath,
    );
    // Run it. A runner that throws instead of reporting (the
    // kit runner can, where the process runner converts) has
    // its reason carried the same way.
    final ExportResult result;
    try {
      result = await runner.run(args, outputPath: outputPath);
    } catch (e) {
      throw FrameSaveException('$e');
    }
    // A failed run: ffmpeg's own error text, shown as-is.
    if (!result.success) {
      throw FrameSaveException(result.errorMessage);
    }
    // Only a run that actually wrote a non-empty file counts
    // as a photo (the preview services' standard).
    final file = File(outputPath);
    if (!await file.exists() || await file.length() == 0) {
      throw const FrameSaveException(
        'ffmpeg finished but wrote no photo',
      );
    }
    return file;
  }

  // The full ffmpeg argument list for one frame render: an
  // input seek to the frame's source position, the composed
  // graph (see [_graph]), one frame out as a high-quality
  // JPEG (q:v 2 — the photo builder's own save quality).
  // Static and public so tests can pin the command without
  // running it.
  static List<String> argumentsFor({
    required Project project,
    required Clip clip,
    required Duration outputOffset,
    required String outputPath,
  }) {
    return [
      '-y',
      // Seek BEFORE the input: ffmpeg lands on the exact
      // frame (it decodes forward from the nearest keyframe
      // and discards up to the timestamp).
      '-ss', FfmpegCommandBuilder.seconds(
        sourcePositionFor(clip, outputOffset),
      ),
      '-i', clip.sourcePath,
      '-filter_complex', _graph(project, clip),
      '-map', '[fout]',
      '-frames:v', '1',
      '-q:v', '2',
      outputPath,
    ];
  }

  // Where in the SOURCE file the frame at [outputOffset]
  // (export time along the clip's played timeline) lives:
  // the model's own mapping (Clip.sourceOffsetForOutput
  // Offset — the speed, or the curve piece by piece, with a
  // position inside the freeze hold pinned to the window's
  // end, the held frame itself), then mirrored for a
  // backwards clip: the export plays the window end-first,
  // so the frame that far along the played timeline sits
  // that far from the window's END (the split tool's own
  // reading, in editor_state.dart's splitClip). The mirror
  // keys off Clip.reverseApplies — the builder's word for
  // when the export actually reverses — so a stored flag
  // the export would not honour (an over-long window)
  // maps forwards here too.
  static Duration sourcePositionFor(Clip clip, Duration outputOffset) {
    // The offset within the used window, in source time,
    // measured in playback direction.
    final windowOffset = clip.sourceOffsetForOutputOffset(outputOffset);
    // Mirrored from the window's end when the clip plays
    // backwards in the export; from its start otherwise.
    return clip.reverseApplies
        ? clip.trimEnd - windowOffset
        : clip.trimStart + windowOffset;
  }

  // The filter graph for one frame of [clip] under
  // [project]'s canvas, background, fix and look — the
  // export segment's grade composition (see the file
  // header), with the graph labels standing where the
  // builder's per-clip labels stand in its segment chains.
  static String _graph(Project project, Clip clip) {
    // The canvas this frame is fitted onto (the project's
    // own size — a real photo at the export's dimensions).
    final size = project.canvasSize();
    final w = size.width;
    final h = size.height;
    // The fit itself, with no tail yet: every fill path
    // produces the canvas-sized picture as its last
    // filter's output (the builder's _fitChainStart
    // spellings, with fixed labels — there is one clip).
    final String fit;
    switch (project.background.fill) {
      case BackgroundFill.black:
        // Scale inside the canvas, pad black.
        fit = '[0:v]scale=$w:$h:force_original_aspect_ratio=decrease'
            ',pad=$w:$h:(ow-iw)/2:(oh-ih)/2:color=black';
      case BackgroundFill.colour:
        // The same fit, with the pad in the chosen colour.
        fit = '[0:v]scale=$w:$h:force_original_aspect_ratio=decrease'
            ',pad=$w:$h:(ow-iw)/2:(oh-ih)/2'
            ':color=${project.background.ffmpegColour}';
      case BackgroundFill.blur:
        // Split, cover + blur behind, fit in front.
        fit = '[0:v]split=2[fbs][ffs];'
            '[fbs]scale=$w:$h:force_original_aspect_ratio=increase'
            ',crop=$w:$h'
            ',gblur=sigma=${FfmpegCommandBuilder.backgroundBlurSigma(w)}'
            '[fbb];'
            '[ffs]scale=$w:$h:force_original_aspect_ratio=decrease[ffb];'
            '[fbb][ffb]overlay=(W-w)/2:(H-h)/2';
    }
    // The shared normalisation the builder's segment tail
    // applies (its timing stages — reverse, setpts, fps —
    // move frames in time and are omitted for a single
    // frame; see the file header).
    final head = '$fit,setsar=1,format=yuv420p';
    // The project's Fix stage, riding ahead of the look
    // exactly as it rides inside the export's segments
    // ('' when no fix applies).
    final fixChain = project.fix.ffmpegChain;
    final fixPart = fixChain != null ? ',$fixChain' : '';
    // The look, in the pieces the segment chains compose.
    final look = project.filter;
    final gradedChain = look.gradedChain;
    // The export's blend condition, read the builder's
    // way: a graded branch exists and the intensity sits
    // below full.
    if (gradedChain != null && look.intensity < 1) {
      // The intensity blend: the FIXED picture splits in
      // two — the graded branch grades one, the other stays
      // the original — and blend mixes them at the chosen
      // strength (the graded branch first: blend lays its
      // second input under its first at 1 − all_opacity, so
      // all_opacity IS the intensity — the builder's
      // measured order). The hand adjustments then apply
      // after the blend, in full.
      final adjustChain = look.adjustChain;
      return '$head$fixPart,split=2[forg][fgrd];'
          '[fgrd]$gradedChain[fprs];'
          '[fprs][forg]blend=all_mode=normal'
          ':all_opacity=${_intensityText(look.intensity)}'
          '${adjustChain != null ? ',$adjustChain' : ''}[fout]';
    }
    // The plain path: the look's whole chain appended after
    // the fix ('' when the look changes nothing — the frame
    // is then the fitted, fixed picture itself).
    final lookChain = look.ffmpegChain;
    final lookPart = lookChain != null ? ',$lookChain' : '';
    return '$head$fixPart$lookPart[fout]';
  }

  // Formats an intensity the way the builder's volume text
  // formats a 0.0–1.0 strength: at most two decimals, no
  // trailing-zero dust (0.5 -> "0.5", 0.33 -> "0.33"), so
  // the blend's all_opacity reads exactly as the export's
  // does.
  static String _intensityText(double intensity) {
    // Pin the value to the range the model promises.
    final v = intensity.clamp(0.0, 1.0).toDouble();
    // Two decimals at most, then strip the padding zeros
    // and a possibly orphaned decimal point.
    var text = v.toStringAsFixed(2);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text;
  }
}
