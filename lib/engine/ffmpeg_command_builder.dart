// ffmpeg_command_builder.dart — builds the ONE ffmpeg command that turns
// a Project into a finished MP4.
//
// This class is pure Dart: it only produces the argument list, it never
// runs anything. That separation matters:
//   * the builder can be unit-tested exactly (see the builder test), and
//   * the RUNNER behind it can change (system ffmpeg process on desktop,
//     ffmpeg-kit on Android) without the builder changing at all.
//
// How the command works, per clip:
//   1. `-ss <trimStart> -t <used length> -i <file>` reads only the used
//      window of each source file.
//   2. A filter chain scales each clip into the chosen canvas (keeping the
//      picture's shape, padding with black — never stretching), normalises
//      frame rate / pixel format, and normalises audio to 48 kHz stereo.
//      Clips WITHOUT audio get a generated silent track of the same length,
//      so every clip has both streams and one concat can join them all.
//   3. `concat` joins the prepared clips in timeline order.
//   4. The result is encoded as H.264 + AAC in an MP4 with faststart
//      (metadata first, so players start quickly).

import '../models/project.dart';

class FfmpegCommandBuilder {
  // Formats a Duration as seconds with milliseconds, the way ffmpeg
  // expects it (e.g. Duration(seconds: 2, milliseconds: 500) -> "2.500").
  static String seconds(Duration d) =>
      (d.inMilliseconds / 1000).toStringAsFixed(3);

  // Builds the full ffmpeg argument list for exporting [project] to
  // [outputPath]. The first argument is '-y' (overwrite the output).
  // Throws ArgumentError when the project has no clips — the UI disables
  // Export in that case, and this guard keeps the engine honest too.
  List<String> build({
    required Project project,
    required String outputPath,
  }) {
    if (project.clips.isEmpty) {
      throw ArgumentError('Cannot export a project with no clips.');
    }

    final size = project.canvasSize();
    final args = <String>['-y'];

    // Step 1: one input per clip, already windowed by -ss/-t.
    for (final clip in project.clips) {
      args
        ..addAll(['-ss', seconds(clip.trimStart)])
        ..addAll(['-t', seconds(clip.effectiveDuration)])
        ..addAll(['-i', clip.sourcePath]);
    }

    // Step 2 + 3: the filter graph.
    final filter = StringBuffer();
    for (var i = 0; i < project.clips.length; i++) {
      final clip = project.clips[i];
      // Video: fit into the canvas without distortion, pad black, and
      // normalise so every clip has identical stream properties.
      filter.write(
        '[$i:v]scale=${size.width}:${size.height}'
        ':force_original_aspect_ratio=decrease'
        ',pad=${size.width}:${size.height}:(ow-iw)/2:(oh-ih)/2:color=black'
        ',setsar=1,fps=30,format=yuv420p[v$i];',
      );
      // Audio: real track normalised, or generated silence of exactly the
      // clip's used length when the source has no audio.
      if (clip.hasAudio) {
        filter.write(
          '[$i:a]aresample=48000'
          ',aformat=sample_fmts=fltp:channel_layouts=stereo[a$i];',
        );
      } else {
        filter.write(
          'anullsrc=channel_layout=stereo:sample_rate=48000'
          ',atrim=0:${seconds(clip.effectiveDuration)}[a$i];',
        );
      }
    }
    // Concat: interleave the prepared [v][a] pairs in timeline order.
    for (var i = 0; i < project.clips.length; i++) {
      filter.write('[v$i][a$i]');
    }
    filter.write('concat=n=${project.clips.length}:v=1:a=1[vout][aout]');

    args
      ..addAll(['-filter_complex', filter.toString()])
      ..addAll(['-map', '[vout]', '-map', '[aout]']);

    // Step 4: encoding settings. 1080p gets a lower CRF (better picture)
    // than 720p; both use a fast preset so phone exports do not crawl.
    final crf = project.quality == ExportQuality.p1080 ? '18' : '20';
    args
      ..addAll(['-c:v', 'libx264', '-preset', 'veryfast', '-crf', crf])
      ..addAll(['-c:a', 'aac', '-b:a', '160k'])
      ..addAll(['-movflags', '+faststart'])
      ..add(outputPath);

    return args;
  }
}
