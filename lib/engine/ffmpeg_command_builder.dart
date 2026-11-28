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
//   1. `-ss <trimStart> -t <trim length> -i <file>` reads only the used
//      window of each source file (the window is in SOURCE time — the
//      clip's speed is applied later, inside the filter graph).
//   2. A filter chain scales each clip into the chosen canvas (keeping the
//      picture's shape, padding with black — never stretching), applies
//      the clip's speed (setpts on video, atempo on audio) when it is not
//      1x, normalises frame rate / pixel format, applies the project's
//      colour look (filter preset + adjustments) when one is set, and
//      normalises audio to 48 kHz stereo. Clips WITHOUT audio get a
//      generated silent track of the same length, so every clip has
//      both streams and the joins below can treat them uniformly.
//   3. The prepared clips are joined in timeline order. With no
//      transition chosen this is the plain `concat` join, byte-for-byte
//      the graph this builder has always produced. With a transition,
//      the video goes through a chain of `xfade` filters (each segment
//      first normalised with settb=AVTB, which xfade demands) and the
//      audio mirrors it with `acrossfade`, so picture and sound blend
//      over the same span and the total shrinks by one transition
//      length per join.
//   4. When the project has a title, its PNG (drawn by title_png.dart)
//      is added as one more looped input and overlaid on the JOINED
//      video — after the concat/xfade and after the per-segment look —
//      so the title sits on the final picture whichever join was used.
//   5. When the project has background music (or its own sound is
//      muted), the joined audio is finished AFTER the join: the clips'
//      sound is set to its level (zero when muted) and, with music,
//      mixed with the music file — added as a looped input after the
//      title PNG and trimmed in the graph to the video's exact
//      length. With neither music nor mute the graph is exactly the
//      one this builder has always produced.
//   6. The result is encoded as H.264 + AAC in an MP4 with faststart
//      (metadata first, so players start quickly).

import '../models/project.dart';
import '../models/title_settings.dart';
import '../models/transition.dart';

// Everything the builder needs to overlay a title: the PNG file the
// title_png service drew, plus the placement and timing choices from
// the project's TitleSettings (the words, size and colour are already
// baked into the PNG itself).
class TitleOverlay {
  // Path of the PNG file holding the drawn title text.
  final String pngPath;

  // Where on the frame the title sits.
  final TitlePosition position;

  // How long the title stays on screen.
  final TitleTiming timing;

  const TitleOverlay({
    required this.pngPath,
    required this.position,
    required this.timing,
  });
}

class FfmpegCommandBuilder {
  // Formats a Duration as seconds with milliseconds, the way ffmpeg
  // expects it (e.g. Duration(seconds: 2, milliseconds: 500) -> "2.500").
  static String seconds(Duration d) =>
      (d.inMilliseconds / 1000).toStringAsFixed(3);

  // Formats a speed for an ffmpeg expression: whole speeds print with
  // no fraction ("2"), fractional ones keep theirs ("0.5", "1.5").
  static String _speedText(double speed) {
    if (speed == speed.roundToDouble()) return speed.toInt().toString();
    return speed.toString();
  }

  // Formats a 0.0–1.0 volume for an ffmpeg volume filter: at most two
  // decimals and no trailing-zero dust (0.5 -> "0.5", 1 -> "1",
  // 0.333 -> "0.33"), so generated commands stay short and stable.
  static String _volumeText(double volume) {
    // Pin the value to the range the audio model promises.
    final v = volume.clamp(0.0, 1.0).toDouble();
    // Two decimals at most, then strip the padding zeros and a
    // possibly orphaned decimal point.
    var text = v.toStringAsFixed(2);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text;
  }

  // The transition length this project will actually use, or null when
  // the export must join with plain cuts. Transitions are dropped when
  // the project chose none, when there is only one clip (nothing to
  // join), or when the clips are so short that even a halved-shortest
  // transition would fall under 0.1s — a project of tiny clips must
  // never break. Otherwise the length is the nominal 0.5s, shortened
  // to half the shortest clip's used length when a clip is shorter
  // than a second, so a transition never eats more than half a clip.
  Duration? _transitionDuration(Project project) {
    // No transition chosen: plain cuts.
    if (project.transition == TransitionKind.none) return null;
    // A single clip has no joins to transition between.
    if (project.clips.length < 2) return null;
    // The shortest used length among the clips (the binding limit).
    var shortest = project.clips.first.effectiveDuration;
    for (final clip in project.clips.skip(1)) {
      if (clip.effectiveDuration < shortest) shortest = clip.effectiveDuration;
    }
    // Start from the nominal transition length.
    var duration =
        Duration(milliseconds: (transitionDurationSeconds * 1000).round());
    // Shorten to half the shortest clip when that is smaller.
    final half = Duration(microseconds: shortest.inMicroseconds ~/ 2);
    if (half < duration) duration = half;
    // Too short to see or to survive the filters: no transitions.
    if (duration < const Duration(milliseconds: 100)) return null;
    return duration;
  }

  // The overlay filter statement that puts the title PNG (input
  // [pngIndex]) over the joined video stream [vjoined] and names the
  // result [vout]. x centres the PNG; y follows the position choice —
  // 6% of the frame height in from the top/bottom edge, or centred.
  // The timed choices add an enable window over the opening seconds;
  // wholeVideo adds none, so the title stays to the last frame.
  // shortest=1 is load-bearing: overlay's frame sync otherwise keeps
  // producing frames until the LONGER input ends, and the looped PNG
  // input runs for the pre-transition total length — with transitions
  // the video would grow back by the blended time (verified against
  // the real ffmpeg: 3.97s instead of 3.5s without it).
  String _titleOverlayStatement(int pngIndex, TitleOverlay title) {
    // The vertical placement expression for the chosen position.
    final y = switch (title.position) {
      TitlePosition.top => 'H*0.06',
      TitlePosition.center => '(H-h)/2',
      TitlePosition.bottom => 'H-h-H*0.06',
    };
    // The enable window for the chosen timing ('' = always enabled).
    // The quotes are part of the filter syntax: they protect the
    // commas inside between() from the filter-graph parser.
    final enable = switch (title.timing) {
      TitleTiming.wholeVideo => '',
      TitleTiming.first3s => ":enable='between(t,0,3)'",
      TitleTiming.first5s => ":enable='between(t,0,5)'",
    };
    return '[vjoined][$pngIndex:v]overlay=x=(W-w)/2:y=$y$enable'
        ':shortest=1[vout]';
  }

  // The filter statements that finish the joined audio ([aclip] in,
  // [aout] out) for a project with background music and/or muted
  // original sound. Only called when one of those applies — with
  // neither, the join names [aout] itself and none of this exists.
  //
  // [musicIndex] is the music file's input index; [totalEffective]
  // is the finished video's exact length (transitions accounted
  // for), which the looped music is trimmed to.
  List<String> _audioFinishStatements({
    required Project project,
    required int musicIndex,
    required Duration totalEffective,
  }) {
    // The project's background-audio choices.
    final audio = project.audio;
    // The statements, in the order they consume each other's labels.
    final statements = <String>[];
    // The clips' own sound level in the final audio: zero when
    // muted, full otherwise.
    final clipVolume = _volumeText(audio.originalMuted ? 0 : 1);
    if (!audio.hasMusic) {
      // Muted with no music: the clips' track itself, silenced, IS
      // the final audio — a silent track, never a missing one.
      statements.add('[aclip]volume=$clipVolume[aout]');
      return statements;
    }
    // The clips' sound at its chosen level, ready for mixing.
    statements.add('[aclip]volume=$clipVolume[aclipv]');
    // The music: the looped input trimmed to the video's exact
    // length and set to the chosen music volume.
    statements.add(
      '[$musicIndex:a]atrim=0:${seconds(totalEffective)}'
      ',volume=${_volumeText(audio.musicVolume)}[amusic]',
    );
    // The mix: the clips' sound decides the length (duration=first,
    // so the mix is exactly as long as the joined video's audio),
    // and dropout_transition=0 keeps the levels steady — no fading
    // dips where one side's frames end.
    statements.add(
      '[aclipv][amusic]amix=inputs=2:duration=first'
      ':dropout_transition=0[aout]',
    );
    return statements;
  }

  // Builds the full ffmpeg argument list for exporting [project] to
  // [outputPath]. The first argument is '-y' (overwrite the output).
  // [title] carries the drawn title PNG when the project has a title.
  // Throws ArgumentError when the project has no clips — the UI disables
  // Export in that case, and this guard keeps the engine honest too.
  List<String> build({
    required Project project,
    required String outputPath,
    TitleOverlay? title,
  }) {
    if (project.clips.isEmpty) {
      throw ArgumentError('Cannot export a project with no clips.');
    }

    final size = project.canvasSize();
    final args = <String>['-y'];

    // Step 1: one input per clip, already windowed by -ss/-t. The -t
    // window is the clip's TRIM length (source time): at 2x speed the
    // export still reads the whole trimmed window, then plays it back
    // in half the time inside the filter graph.
    for (final clip in project.clips) {
      args
        ..addAll(['-ss', seconds(clip.trimStart)])
        ..addAll(['-t', seconds(clip.trimLength)])
        ..addAll(['-i', clip.sourcePath]);
    }

    // The transition length for this export (null = plain concat).
    // Decided once, before any input or filter is written, because it
    // changes both the segment chains (settb) and the join below.
    final fade = _transitionDuration(project);

    // The title PNG becomes the input right after the clips, looped
    // for the project's whole (pre-transition) length — always at
    // least as long as the joined video it will be overlaid on.
    if (title != null) {
      args
        ..addAll(['-loop', '1'])
        ..addAll(['-t', seconds(project.totalDuration)])
        ..addAll(['-i', title.pngPath]);
    }

    // The project's background-audio choices (music file + levels).
    final audio = project.audio;

    // The music file becomes the input right after the title PNG (or
    // right after the clips when there is no title), looped forever:
    // the filter graph trims the loop to the video's exact length, so
    // a short song covers a long video and a long song is cut short.
    if (audio.hasMusic) {
      args
        ..addAll(['-stream_loop', '-1'])
        ..addAll(['-i', audio.musicPath!]);
    }

    // The music input's index in the command, used by its filter
    // chain below: one past the clips, plus one when the title PNG
    // input sits between the clips and the music.
    final musicIndex = project.clips.length + (title != null ? 1 : 0);

    // The finished video's exact length: the clips' total, minus one
    // transition length per join when transitions apply. The music
    // is trimmed to THIS length, not the raw total, so it ends with
    // the picture instead of running past the last blend.
    final totalEffective = fade == null
        ? project.totalDuration
        : project.totalDuration - fade * (project.clips.length - 1);

    // True when the joined audio still needs finishing after the
    // join: music to mix in, or the clips' own sound to mute. When
    // neither applies, the join names the final [aout] itself and
    // the graph stays byte-identical to the original builder.
    final finishAudio = audio.hasMusic || audio.originalMuted;

    // The label the join hands the clips' audio to: the finisher's
    // [aclip] when finishing applies, otherwise the final [aout].
    final joinedAudioLabel = finishAudio ? 'aclip' : 'aout';

    // The project's colour look as one filter chain (null when the
    // project has no preset and neutral sliders — then segments stay
    // exactly as they were before filters existed).
    final lookChain = project.filter.ffmpegChain;

    // Step 2: the per-segment filter chains.
    final filter = StringBuffer();
    for (var i = 0; i < project.clips.length; i++) {
      final clip = project.clips[i];
      // Speed pieces for this clip, empty at normal speed: video
      // timestamps divided by the speed, audio tempo set to the speed.
      final setpts =
          clip.speed != 1 ? ',setpts=PTS/${_speedText(clip.speed)}' : '';
      final atempo =
          clip.speed != 1 ? ',atempo=${_speedText(clip.speed)}' : '';
      // The colour look, appended to this segment's video chain when
      // the project has one — exactly once per segment.
      final look = lookChain != null ? ',$lookChain' : '';
      // When transitions are on, xfade also demands one shared
      // timebase on every segment: settb=AVTB at the very end of the
      // video chain normalises it. With plain cuts the chain is left
      // exactly as it has always been.
      final settb = fade != null ? ',settb=AVTB' : '';
      // Video: fit into the canvas without distortion, pad black, apply
      // speed, normalise so every clip has identical stream properties,
      // then apply the project's colour look.
      filter.write(
        '[$i:v]scale=${size.width}:${size.height}'
        ':force_original_aspect_ratio=decrease'
        ',pad=${size.width}:${size.height}:(ow-iw)/2:(oh-ih)/2:color=black'
        ',setsar=1$setpts,fps=30,format=yuv420p$look$settb[v$i];',
      );
      // Audio: real track normalised (and tempo-shifted with the
      // video), or generated silence of exactly the clip's trim length
      // when the source has no audio — tempo-shifted too, so a silent
      // clip still takes trim length / speed in the export.
      if (clip.hasAudio) {
        filter.write(
          '[$i:a]aresample=48000'
          ',aformat=sample_fmts=fltp:channel_layouts=stereo$atempo[a$i];',
        );
      } else {
        filter.write(
          'anullsrc=channel_layout=stereo:sample_rate=48000'
          ',atrim=0:${seconds(clip.trimLength)}$atempo[a$i];',
        );
      }
    }

    // Step 3: the join statements, collected and written after the
    // segments. Each statement is one filter chain link; they are
    // joined with ';' exactly the way the hand-written graph was.
    final joins = <String>[];
    if (fade == null) {
      // Plain cuts: interleave the prepared [v][a] pairs in timeline
      // order into one concat. With no title and no audio finishing
      // this writes [vout][aout] directly — the exact graph this
      // builder has always produced. With a title the video leaves
      // as [vjoined] so the overlay statement below can consume it;
      // with audio finishing the audio leaves as [aclip] so the
      // finisher below can consume it (the video is already final).
      final concat = StringBuffer();
      for (var i = 0; i < project.clips.length; i++) {
        concat.write('[v$i][a$i]');
      }
      concat.write('concat=n=${project.clips.length}:v=1:a=1');
      concat.write(title == null ? '[vout]' : '[vjoined]');
      concat.write('[$joinedAudioLabel]');
      joins.add(concat.toString());
    } else {
      // Transitions: fold the segments together pairwise, left to
      // right. xfade's offset is the moment in the ACCUMULATED stream
      // where the blend starts: the accumulated length so far minus
      // one transition length. Each join then shrinks the running
      // total by that same length, so the finished video lasts
      // sum(clips) - (joins x fade).
      var videoLabel = 'v0';
      // The accumulated video length before the next join.
      var running = project.clips.first.effectiveDuration;
      for (var i = 1; i < project.clips.length; i++) {
        // The blend starts one transition length before the
        // accumulated stream would end.
        final offset = running - fade;
        // The last join names the finished video ([vout], or
        // [vjoined] when a title overlay still has to consume it);
        // earlier joins get working labels.
        final outLabel = i == project.clips.length - 1
            ? (title == null ? 'vout' : 'vjoined')
            : 'xv$i';
        joins.add(
          '[$videoLabel][v$i]xfade=transition=${project.transition.xfadeName}'
          ':duration=${seconds(fade)}:offset=${seconds(offset)}[$outLabel]',
        );
        videoLabel = outLabel;
        // The accumulated stream grows by this clip, minus the blend.
        running = running + project.clips[i].effectiveDuration - fade;
      }
      // Audio mirrors the video: acrossfade pairwise in the same
      // order with the same length, so sound and picture blend over
      // the same spans and stay in sync.
      var audioLabel = 'a0';
      for (var i = 1; i < project.clips.length; i++) {
        // The last acrossfade names the finished audio ([aout], or
        // [aclip] when the audio finisher still has to consume it);
        // earlier joins get working labels.
        final outLabel =
            i == project.clips.length - 1 ? joinedAudioLabel : 'xa$i';
        joins.add(
          '[$audioLabel][a$i]acrossfade=d=${seconds(fade)}[$outLabel]',
        );
        audioLabel = outLabel;
      }
    }

    // Step 4: the title overlay, on the joined video, when the
    // project has a title. Its input index is the one right after the
    // clips (the looped PNG input added in step 1).
    if (title != null) {
      joins.add(_titleOverlayStatement(project.clips.length, title));
    }

    // Step 5: the audio finishing, on the joined audio, when the
    // project has music or is muted. The join above named its audio
    // [aclip] for exactly this; the finisher turns it into [aout].
    if (finishAudio) {
      joins.addAll(_audioFinishStatements(
        project: project,
        musicIndex: musicIndex,
        totalEffective: totalEffective,
      ));
    }

    // Write the join statements after the segment chains.
    filter.write(joins.join(';'));

    args
      ..addAll(['-filter_complex', filter.toString()])
      ..addAll(['-map', '[vout]', '-map', '[aout]']);

    // Step 6: encoding settings. 1080p gets a lower CRF (better picture)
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
