// ffmpeg_command_builder_test.dart — unit tests for the pure-Dart ffmpeg
// command builder. The headline case is the one sal's spec asks for:
// a 2-clip project exported at 9:16, 1080p.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/audio_fix.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final builder = FfmpegCommandBuilder();

  // The spec case: clip A uses 0–2s of its file, clip B uses 1–4s,
  // canvas 9:16, quality 1080p.
  Project twoClipProject() {
    return Project(
      canvas: CanvasPreset.portrait916,
      quality: ExportQuality.p1080,
      clips: const [
        Clip(
          id: 'a',
          sourcePath: '/videos/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: Duration(seconds: 10),
          trimStart: Duration.zero,
          trimEnd: Duration(seconds: 2),
          sourceWidth: 1920,
          sourceHeight: 1080,
        ),
        Clip(
          id: 'b',
          sourcePath: '/videos/b.mp4',
          fileName: 'b.mp4',
          sourceDuration: Duration(seconds: 12),
          trimStart: Duration(seconds: 1),
          trimEnd: Duration(seconds: 4),
          sourceWidth: 1280,
          sourceHeight: 720,
          hasAudio: false,
        ),
      ],
    );
  }

  test('builds windowed inputs for each clip, in order', () {
    final args = builder.build(
      project: twoClipProject(),
      outputPath: '/out/final.mp4',
    );
    expect(args.first, '-y');
    // Clip A: -ss 0.000 -t 2.000 -i /videos/a.mp4
    expect(args.sublist(1, 7),
        ['-ss', '0.000', '-t', '2.000', '-i', '/videos/a.mp4']);
    // Clip B: -ss 1.000 -t 3.000 -i /videos/b.mp4
    expect(args.sublist(7, 13),
        ['-ss', '1.000', '-t', '3.000', '-i', '/videos/b.mp4']);
    expect(args.last, '/out/final.mp4');
  });

  test('filter graph scales to 1080x1920 and concats both clips', () {
    final args = builder.build(
      project: twoClipProject(),
      outputPath: '/out/final.mp4',
    );
    final filterIndex = args.indexOf('-filter_complex');
    expect(filterIndex, greaterThan(0));
    final filter = args[filterIndex + 1];
    // Both clips scaled/padded into the 9:16 1080p canvas.
    expect(filter, contains('scale=1080:1920'));
    expect(filter, contains('pad=1080:1920'));
    // Clip A has audio (normalised); clip B has none (generated silence
    // of exactly its used length, 3 seconds).
    expect(filter, contains('[0:a]aresample=48000'));
    expect(filter, contains('anullsrc=channel_layout=stereo'));
    expect(filter, contains('atrim=0:3.000'));
    // Joined in order and mapped out.
    expect(filter, contains('[v0][a0][v1][a1]concat=n=2:v=1:a=1'));
    expect(args, containsAllInOrder(['-map', '[vout]', '-map', '[aout]']));
  });

  test('1080p uses CRF 18 and H.264/AAC MP4 settings', () {
    final args = builder.build(
      project: twoClipProject(),
      outputPath: '/out/final.mp4',
    );
    expect(args, containsAllInOrder(['-c:v', 'libx264']));
    expect(args, containsAllInOrder(['-crf', '18']));
    expect(args, containsAllInOrder(['-c:a', 'aac']));
    expect(args, contains('+faststart'));
  });

  test('empty project is rejected with a clear error', () {
    expect(
      () => builder.build(project: Project.empty(), outputPath: '/x.mp4'),
      throwsArgumentError,
    );
  });

  // Reads the -filter_complex argument out of a built command.
  String filterOf(List<String> args) => args[args.indexOf('-filter_complex') + 1];

  group('project filter', () {
    test('no filter: the look chain is absent from every segment', () {
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out/final.mp4',
      );
      final filter = filterOf(args);
      // No eq, no sharpening, no colour balance — the segments are
      // exactly the pre-filter chains.
      expect(filter, isNot(contains('eq=')));
      expect(filter, isNot(contains('unsharp')));
      expect(filter, isNot(contains('colorbalance')));
    });

    test('Bright Clean: the chain appears exactly once per segment', () {
      final project = twoClipProject().copyWith(
        filter: const FilterSettings(preset: VideoFilterPreset.brightClean),
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/final.mp4'),
      );
      const chain = 'eq=brightness=0.06:contrast=1.12:saturation=1.18'
          ',unsharp=5:5:0.8:5:5:0.0';
      // The full chain is in the graph...
      expect(filter, contains(chain));
      // ...and the sharpening (its unique marker) appears once for
      // each of the two clips — never zero, never twice per clip.
      expect('unsharp'.allMatches(filter).length, 2);
    });

    test('sliders only: one combined eq is applied per segment', () {
      final project = twoClipProject().copyWith(
        filter: const FilterSettings(
          brightness: 0.1,
          contrast: 1.2,
          saturation: 0.8,
        ),
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/final.mp4'),
      );
      expect(
        filter,
        contains('eq=brightness=0.1:contrast=1.2:saturation=0.8'),
      );
    });

    test('preset plus sliders: preset chain first, eq appended', () {
      final project = twoClipProject().copyWith(
        filter: const FilterSettings(
          preset: VideoFilterPreset.vivid,
          brightness: -0.2,
        ),
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/final.mp4'),
      );
      expect(
        filter,
        contains(
          'eq=contrast=1.15:saturation=1.45'
          ',eq=brightness=-0.2:contrast=1:saturation=1',
        ),
      );
    });
  });

  group('clip speed', () {
    // Clip A: 0–4s at 2x with audio. Clip B: 0–2s at 0.5x, silent.
    Project speedProject() {
      return const Project(
        clips: [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 4),
            speed: 2.0,
          ),
          Clip(
            id: 'b',
            sourcePath: '/videos/b.mp4',
            fileName: 'b.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 2),
            hasAudio: false,
            speed: 0.5,
          ),
        ],
      );
    }

    test('inputs still read the full trim window (source time)', () {
      final args = builder.build(
        project: speedProject(),
        outputPath: '/out/final.mp4',
      );
      // Clip A reads 4 source seconds even though it plays in 2.
      expect(args.sublist(1, 7),
          ['-ss', '0.000', '-t', '4.000', '-i', '/videos/a.mp4']);
      // Clip B reads 2 source seconds even though it plays in 4.
      expect(args.sublist(7, 13),
          ['-ss', '0.000', '-t', '2.000', '-i', '/videos/b.mp4']);
    });

    test('2x clip: setpts divides timestamps, atempo doubles tempo', () {
      final filter = filterOf(
        builder.build(project: speedProject(), outputPath: '/out/f.mp4'),
      );
      expect(filter, contains('setpts=PTS/2'));
      expect(filter, contains('atempo=2'));
    });

    test('0.5x silent clip: setpts and the silence both slow down', () {
      final filter = filterOf(
        builder.build(project: speedProject(), outputPath: '/out/f.mp4'),
      );
      expect(filter, contains('setpts=PTS/0.5'));
      // The generated silence is trimmed to the 2s trim length and
      // then tempo-shifted, so it lasts 4s like the slowed video.
      expect(filter, contains('atrim=0:2.000,atempo=0.5'));
    });

    test('1x clips carry no setpts and no atempo anywhere', () {
      final filter = filterOf(
        builder.build(project: twoClipProject(), outputPath: '/out/f.mp4'),
      );
      expect(filter, isNot(contains('setpts')));
      expect(filter, isNot(contains('atempo')));
    });
  });

  group('speed curves', () {
    // One clip using 0–6s of its file, carrying the given curve.
    Project curveProject(SpeedCurve curve, {bool hasAudio = true}) {
      return Project(
        clips: [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: const Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 6),
            hasAudio: hasAudio,
            speedCurve: curve,
          ),
        ],
      );
    }

    test('hero time compiles to split / per-piece trim+setpts / concat',
        () {
      final filter = filterOf(
        builder.build(project: curveProject(SpeedCurve.heroTime),
            outputPath: '/out/f.mp4'),
      );
      // The video composition: rebase, split in three, each piece
      // cut to its third and re-timed by its own speed, rejoined,
      // then the shared fps/format tail.
      expect(
        filter,
        contains(
          ',setsar=1,setpts=PTS-STARTPTS,split=3[cs0_0][cs0_1][cs0_2];'
          '[cs0_0]trim=start=0.000:end=2.000,setpts=PTS-STARTPTS'
          ',setpts=PTS/2[cp0_0];'
          '[cs0_1]trim=start=2.000:end=4.000,setpts=PTS-STARTPTS'
          ',setpts=PTS/0.5[cp0_1];'
          '[cs0_2]trim=start=4.000:end=6.000,setpts=PTS-STARTPTS'
          ',setpts=PTS/2[cp0_2];'
          '[cp0_0][cp0_1][cp0_2]concat=n=3:v=1:a=0'
          ',fps=30,format=yuv420p',
        ),
      );
      // The audio mirrors it piece by piece.
      expect(
        filter,
        contains(
          '[0:a]aresample=48000'
          ',aformat=sample_fmts=fltp:channel_layouts=stereo'
          ',asetpts=PTS-STARTPTS,asplit=3[ca0_0][ca0_1][ca0_2];'
          '[ca0_0]atrim=start=0.000:end=2.000,asetpts=PTS-STARTPTS'
          ',atempo=2[cap0_0];'
          '[ca0_1]atrim=start=2.000:end=4.000,asetpts=PTS-STARTPTS'
          ',atempo=0.5[cap0_1];'
          '[ca0_2]atrim=start=4.000:end=6.000,asetpts=PTS-STARTPTS'
          ',atempo=2[cap0_2];'
          '[cap0_0][cap0_1][cap0_2]concat=n=3:v=0:a=1[a0];',
        ),
      );
      // No plain-speed spelling survives anywhere: the plain tail
      // would read "setpts=PTS/2,fps=30" and the plain audio would
      // end "atempo=2[a0]".
      expect(filter, isNot(contains('setpts=PTS/2,fps')));
      expect(filter, isNot(contains('atempo=2[a0]')));
      // The input still reads the full 6 source seconds.
      final args = builder.build(
          project: curveProject(SpeedCurve.heroTime),
          outputPath: '/out/f.mp4');
      expect(args.sublist(1, 7),
          ['-ss', '0.000', '-t', '6.000', '-i', '/videos/a.mp4']);
    });

    test('a silent curved clip\'s silence is cut to the summed length',
        () {
      final filter = filterOf(
        builder.build(
            project: curveProject(SpeedCurve.fastIn, hasAudio: false),
            outputPath: '/out/f.mp4'),
      );
      // Fast In over 6s sums to 4.333s — the silence is exactly
      // that long, with no atempo anywhere in its branch.
      expect(
        filter,
        contains('anullsrc=channel_layout=stereo:sample_rate=48000'
            ',atrim=0:4.333[a0];'),
      );
    });

    test('montage compiles to four pieces', () {
      final filter = filterOf(
        builder.build(project: curveProject(SpeedCurve.montage),
            outputPath: '/out/f.mp4'),
      );
      expect(filter, contains('split=4[cs0_0][cs0_1][cs0_2][cs0_3]'));
      expect(filter, contains('concat=n=4:v=1:a=0'));
      expect(filter, contains('asplit=4[ca0_0][ca0_1][ca0_2][ca0_3]'));
    });
  });

  group('character in the graph', () {
    // One 5-second clip (this group's own helper — the shared
    // oneClip further down is declared after this group).
    Clip charClip() => const Clip(
          id: 'a',
          sourcePath: '/videos/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: Duration(seconds: 10),
          trimStart: Duration.zero,
          trimEnd: Duration(seconds: 5),
        );

    test('full intensity: the bundle rides the plain segment chain', () {
      final g = filterOf(
        builder.build(
          project: Project(
            clips: [charClip()],
            filter: const FilterSettings(character: 1),
          ),
          outputPath: '/out.mp4',
        ),
      );
      // The whole bundle, in order, closing the segment.
      expect(
        g,
        contains(",curves=master='0/0.18 1/1',eq=contrast=1.15"
            ',noise=alls=20:allf=t[v0];'),
      );
      expect(g, isNot(contains('blend=')));
    });

    test('below full intensity the bundle blends WITH the grade', () {
      final g = filterOf(
        builder.build(
          project: Project(
            clips: [charClip()],
            filter: const FilterSettings(
              preset: VideoFilterPreset.vivid,
              character: 1,
              intensity: 0.5,
            ),
          ),
          outputPath: '/out.mp4',
        ),
      );
      // The graded branch carries the preset AND the bundle...
      expect(
        g,
        contains('[grd0]eq=contrast=1.15:saturation=1.45'
            ",curves=master='0/0.18 1/1',eq=contrast=1.15"
            ',noise=alls=20:allf=t[prs0]'),
      );
      // ...blended at the intensity, like any grade.
      expect(
        g,
        contains('[prs0][org0]blend=all_mode=normal:all_opacity=0.5'),
      );
    });

    test('character alone at partial intensity still blends', () {
      // No preset at all: the bundle alone forms the branch, so
      // Intensity has something to dose.
      final g = filterOf(
        builder.build(
          project: Project(
            clips: [charClip()],
            filter: const FilterSettings(character: 0.5, intensity: 0.5),
          ),
          outputPath: '/out.mp4',
        ),
      );
      expect(
        g,
        contains('[grd0]curves=master=\'0/0.09 1/1\',eq=contrast=1.075'
            ',noise=alls=10:allf=t[prs0]'),
      );
    });
  });

  group('transitions', () {
    // Three clips of 4 used seconds each, joined with the given kind.
    Project threeClipProject(TransitionKind kind) {
      Clip clip(String id) => Clip(
            id: id,
            sourcePath: '/videos/$id.mp4',
            fileName: '$id.mp4',
            sourceDuration: const Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 4),
          );
      return Project(
        transition: kind,
        clips: [clip('a'), clip('b'), clip('c')],
      );
    }

    test('no transition: the graph is byte-identical to the original', () {
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out/final.mp4',
      );
      // The complete filter graph of the two-clip spec project,
      // exactly as this builder produced it before transitions (and
      // titles) existed — segment chains, concat, output labels.
      expect(
        filterOf(args),
        '[0:v]scale=1080:1920:force_original_aspect_ratio=decrease'
        ',pad=1080:1920:(ow-iw)/2:(oh-ih)/2:color=black'
        ',setsar=1,fps=30,format=yuv420p[v0];'
        '[0:a]aresample=48000'
        ',aformat=sample_fmts=fltp:channel_layouts=stereo[a0];'
        '[1:v]scale=1080:1920:force_original_aspect_ratio=decrease'
        ',pad=1080:1920:(ow-iw)/2:(oh-ih)/2:color=black'
        ',setsar=1,fps=30,format=yuv420p[v1];'
        'anullsrc=channel_layout=stereo:sample_rate=48000'
        ',atrim=0:3.000[a1];'
        '[v0][a0][v1][a1]concat=n=2:v=1:a=1[vout][aout]',
      );
    });

    test('dissolve: xfade chain with cumulative offsets, acrossfade audio',
        () {
      final filter = filterOf(
        builder.build(
          project: threeClipProject(TransitionKind.dissolve),
          outputPath: '/out/f.mp4',
        ),
      );
      // Every segment is timebase-normalised for xfade.
      expect('settb=AVTB'.allMatches(filter).length, 3);
      // Two joins for three clips. Offsets: the accumulated length
      // minus one 0.5s blend — 4-0.5=3.5, then (4+4-0.5)-0.5=7.
      expect(
        filter,
        contains(
          '[v0][v1]xfade=transition=fade:duration=0.500:offset=3.500[xv1]',
        ),
      );
      expect(
        filter,
        contains(
          '[xv1][v2]xfade=transition=fade:duration=0.500:offset=7.000[vout]',
        ),
      );
      // Audio mirrors the video pairwise with the same length.
      expect(filter, contains('[a0][a1]acrossfade=d=0.500[xa1]'));
      expect(filter, contains('[xa1][a2]acrossfade=d=0.500[aout]'));
      // No concat anywhere in a transition graph.
      expect(filter, isNot(contains('concat')));
    });

    test('each kind reaches xfade under its ffmpeg name', () {
      // Every name below is one the real ffmpeg 8.x xfade filter
      // lists (checked with `ffmpeg -h filter=xfade`).
      const names = {
        TransitionKind.fadeBlack: 'fadeblack',
        TransitionKind.slideLeft: 'slideleft',
        TransitionKind.wipeLeft: 'wipeleft',
        TransitionKind.wipeRight: 'wiperight',
        TransitionKind.slideRight: 'slideright',
        TransitionKind.circleOpen: 'circleopen',
        TransitionKind.fadeWhite: 'fadewhite',
        TransitionKind.pixelize: 'pixelize',
        // The library wave's additions — all four verified against
        // this ffmpeg's xfade before being added to the enum.
        TransitionKind.circleClose: 'circleclose',
        TransitionKind.wipeUp: 'wipeup',
        TransitionKind.slideDown: 'slidedown',
        TransitionKind.zoomIn: 'zoomin',
      };
      for (final entry in names.entries) {
        final filter = filterOf(
          builder.build(
            project: threeClipProject(entry.key),
            outputPath: '/out/f.mp4',
          ),
        );
        expect(
          filter,
          contains('xfade=transition=${entry.value}:'),
          reason: 'kind: ${entry.key}',
        );
      }
    });

    test('offsets are measured in effective (sped-up) durations', () {
      // Clip A: 8 source seconds at 2x = 4 used seconds. Clip B: 4
      // used seconds. The blend must start at 4 - 0.5 = 3.5.
      final project = Project(
        transition: TransitionKind.dissolve,
        clips: const [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 8),
            speed: 2.0,
          ),
          Clip(
            id: 'b',
            sourcePath: '/videos/b.mp4',
            fileName: 'b.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 4),
          ),
        ],
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      expect(filter, contains('xfade=transition=fade:duration=0.500'
          ':offset=3.500'));
    });

    test('short clips shorten the transition to half the shortest', () {
      // Two 0.6s clips: the 0.5s nominal length would eat nearly a
      // whole clip, so the blend shrinks to 0.3s.
      final project = Project(
        transition: TransitionKind.dissolve,
        clips: const [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(milliseconds: 600),
          ),
          Clip(
            id: 'b',
            sourcePath: '/videos/b.mp4',
            fileName: 'b.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(milliseconds: 600),
          ),
        ],
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      expect(filter, contains('xfade=transition=fade:duration=0.300'
          ':offset=0.300'));
      expect(filter, contains('acrossfade=d=0.300'));
    });

    test('tiny clips fall back to plain cuts instead of breaking', () {
      // Two 0.15s clips: half the shortest is 0.075s, under the 0.1s
      // floor — the export must use the plain concat graph.
      final project = Project(
        transition: TransitionKind.dissolve,
        clips: const [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(milliseconds: 150),
          ),
          Clip(
            id: 'b',
            sourcePath: '/videos/b.mp4',
            fileName: 'b.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(milliseconds: 150),
          ),
        ],
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      expect(filter, isNot(contains('xfade')));
      expect(filter, contains('concat=n=2:v=1:a=1'));
    });

    test('a single clip never gets a transition graph', () {
      final project = Project(
        transition: TransitionKind.dissolve,
        clips: const [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 4),
          ),
        ],
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      expect(filter, isNot(contains('xfade')));
      expect(filter, contains('concat=n=1:v=1:a=1'));
    });
  });

  // One clip of [seconds] used length from a 10s source — the
  // library-wave groups below build their projects from it.
  Clip oneClip(int seconds) {
    return Clip(
      id: 'a',
      sourcePath: '/videos/a.mp4',
      fileName: 'a.mp4',
      sourceDuration: const Duration(seconds: 10),
      trimStart: Duration.zero,
      trimEnd: Duration(seconds: seconds),
    );
  }

  group('filter intensity', () {
    // The blend project's shape: one 5s clip, the vivid preset,
    // and the given intensity.
    Project blendProject(double intensity) {
      return Project(
        clips: [oneClip(5)],
        filter: FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: intensity,
        ),
      );
    }

    test('intensity 1.0 keeps the plain legacy graph byte-identical',
        () {
      // The same project at the default (no intensity field set)
      // and at an explicit 1.0 must produce the SAME command, and
      // the segment must carry the plain chain with no blend.
      final legacy = builder.build(
        project: Project(
          clips: [oneClip(5)],
          filter:
              const FilterSettings(preset: VideoFilterPreset.vivid),
        ),
        outputPath: '/out.mp4',
      );
      final full = builder.build(
        project: blendProject(1.0),
        outputPath: '/out.mp4',
      );
      expect(full, legacy);
      expect(
        filterOf(full),
        contains(',eq=contrast=1.15:saturation=1.45[v0];'),
      );
      expect(filterOf(full), isNot(contains('blend=')));
    });

    test('below 1.0 the preset runs on a split branch and blends back',
        () {
      final args = builder.build(
        project: blendProject(0.5),
        outputPath: '/out.mp4',
      );
      final g = filterOf(args);
      // The scaled base forks: original + graded branches.
      expect(g, contains('split=2[org0][grd0]'));
      // The graded branch carries ONLY the preset chain...
      expect(g, contains('[grd0]eq=contrast=1.15:saturation=1.45[prs0]'));
      // ...and blends over the original at the intensity — the
      // graded branch is the blend's FIRST input (verified
      // semantics: opacity 0 = first input fully).
      expect(
        g,
        contains('[prs0][org0]blend=all_mode=normal:all_opacity=0.5'),
      );
    });

    test('intensity 0 asks for the fully original picture', () {
      final g = filterOf(
        builder.build(project: blendProject(0), outputPath: '/out.mp4'),
      );
      expect(g, contains('all_opacity=0'));
    });

    test('adjustments still apply AFTER the blend', () {
      // Brightness moved as well: the eq step must sit after the
      // blend in the same segment statement, not inside the branch.
      final project = Project(
        clips: [oneClip(5)],
        filter: const FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: 0.5,
          brightness: 0.1,
        ),
      );
      final g = filterOf(builder.build(project: project, outputPath: '/out.mp4'));
      final blendAt = g.indexOf('blend=all_mode=normal:all_opacity=0.5');
      final eqAt = g.indexOf(
        ',eq=brightness=0.1:contrast=1:saturation=1[v0];',
      );
      expect(blendAt, greaterThanOrEqualTo(0));
      expect(eqAt, greaterThan(blendAt));
    });

    test('no preset means no blend, whatever the intensity', () {
      // Intensity only matters with a preset: with none, the
      // segment is the bare legacy chain (nothing to blend).
      final project = Project(
        clips: [oneClip(5)],
        filter: const FilterSettings(intensity: 0.5),
      );
      final g = filterOf(builder.build(project: project, outputPath: '/out.mp4'));
      expect(g, isNot(contains('blend=')));
      expect(g, isNot(contains('split=2')));
    });
  });

  group('LUT grade', () {
    // The LUT project's shape: one 5s clip and a loaded LUT at
    // the given intensity.
    Project lutProject(double intensity) {
      return Project(
        clips: [oneClip(5)],
        filter: FilterSettings(
          lutPath: '/luts/warm.cube',
          lutName: 'warm.cube',
          intensity: intensity,
        ),
      );
    }

    test('at full intensity the LUT chain sits plainly in the segment',
        () {
      final g = filterOf(
        builder.build(project: lutProject(1), outputPath: '/out.mp4'),
      );
      // The plain path: lut3d appended to the segment chain, no
      // blend machinery — the preset slot's exact behaviour.
      expect(g, contains(',lut3d=/luts/warm.cube[v0];'));
      expect(g, isNot(contains('blend=')));
    });

    test('below full intensity the LUT is dosed by the same blend',
        () {
      final g = filterOf(
        builder.build(project: lutProject(0.5), outputPath: '/out.mp4'),
      );
      // The graded branch carries ONLY the lut3d chain...
      expect(g, contains('[grd0]lut3d=/luts/warm.cube[prs0]'));
      // ...and blends over the original at the intensity, exactly
      // as a preset does.
      expect(
        g,
        contains('[prs0][org0]blend=all_mode=normal:all_opacity=0.5'),
      );
    });

    test('adjustments still apply AFTER the LUT blend', () {
      // Shadows moved as well: the tone curve must sit after the
      // blend in the same segment statement, not inside the branch.
      final project = Project(
        clips: [oneClip(5)],
        filter: const FilterSettings(
          lutPath: '/luts/warm.cube',
          lutName: 'warm.cube',
          intensity: 0.5,
          shadows: 100,
        ),
      );
      final g =
          filterOf(builder.build(project: project, outputPath: '/out.mp4'));
      final blendAt = g.indexOf('blend=all_mode=normal:all_opacity=0.5');
      final curveAt = g.indexOf(",curves=master='0/0.1");
      expect(blendAt, greaterThanOrEqualTo(0));
      expect(curveAt, greaterThan(blendAt));
    });

    test('no LUT and no preset means no lut3d anywhere', () {
      final g = filterOf(
        builder.build(
          project: Project(clips: [oneClip(5)]),
          outputPath: '/out.mp4',
        ),
      );
      expect(g, isNot(contains('lut3d')));
    });
  });

  group('clip effects', () {
    // A one-clip project carrying the given effect.
    Project effectProject(ClipEffect effect) {
      return Project(clips: [
        oneClip(5).copyWith(effect: effect),
      ]);
    }

    test('each static effect chain appears in the segment', () {
      final chains = {
        ClipEffect.vignette: 'vignette=PI/4',
        ClipEffect.mirror: 'hflip',
        ClipEffect.negative: 'negate',
        ClipEffect.softBlur: 'gblur=sigma=1.5',
        ClipEffect.extraSharp: 'unsharp=7:7:1.5:7:7:0.0',
      };
      for (final entry in chains.entries) {
        final g = filterOf(
          builder.build(
            project: effectProject(entry.key),
            outputPath: '/out.mp4',
          ),
        );
        expect(g, contains(',${entry.value}[v0];'),
            reason: '${entry.key} should end its segment with its chain');
      }
    });

    test('no effect keeps the segment byte-identical to legacy', () {
      final g = filterOf(
        builder.build(
          project: effectProject(ClipEffect.none),
          outputPath: '/out.mp4',
        ),
      );
      expect(
        g,
        contains(
          '[0:v]scale=1080:1920:force_original_aspect_ratio=decrease,'
          'pad=1080:1920:(ow-iw)/2:(oh-ih)/2:color=black,setsar=1,'
          'fps=30,format=yuv420p[v0];',
        ),
      );
    });

    test('the effect composes after the filter chain', () {
      // Preset + mirror: preset first, effect second, in one chain.
      final project = Project(
        clips: [oneClip(5).copyWith(effect: ClipEffect.mirror)],
        filter: const FilterSettings(preset: VideoFilterPreset.dark),
      );
      final g = filterOf(builder.build(project: project, outputPath: '/out.mp4'));
      expect(
        g,
        contains(
          'eq=brightness=-0.07:contrast=1.15:saturation=0.95,hflip[v0];',
        ),
      );
    });

    test('slow zoom scales per frame then crops back to the canvas',
        () {
      final g = filterOf(
        builder.build(
          project: effectProject(ClipEffect.slowZoom),
          outputPath: '/out.mp4',
        ),
      );
      // The verified chain: per-frame scale growth over the clip's
      // 5 export seconds, centre crop back to exactly the canvas
      // (its corner spelled from t and the canvas alone, so the
      // window stays centred as the picture grows — crop's own
      // iw/ih latch at setup and a default corner would freeze
      // the zoom at the top-left), aspect reset — so the output
      // size never changes.
      expect(
        g,
        contains(
          ",scale=w='iw*(1+0.3*t/5.000)':h='ih*(1+0.3*t/5.000)'"
          ':eval=frame,crop=1080:1920'
          ":x='0.5*1080*(1+0.3*t/5.000)-540'"
          ":y='0.5*1920*(1+0.3*t/5.000)-960',setsar=1[v0];",
        ),
      );
    });

    test('slow zoom span is the EXPORT duration (speed-aware)', () {
      // A 10s trim at 2x speed exports as 5 seconds — the zoom
      // must span those 5, not the 10 trimmed.
      final sped = oneClip(10).copyWith(
        speed: 2,
        effect: ClipEffect.slowZoom,
      );
      final g = filterOf(
        builder.build(
          project: Project(clips: [sped]),
          outputPath: '/out.mp4',
        ),
      );
      expect(g, contains('t/5.000'));
    });

    // A one-clip project carrying the given effect at the given
    // Amount dose.
    Project dosedProject(ClipEffect effect, int amount) {
      return Project(clips: [
        oneClip(5).copyWith(effect: effect, effectAmount: amount),
      ]);
    }

    test('effect amount 100 keeps every chain byte-identical', () {
      // The dose defaults to 100, so this is the same ground the
      // tests above already walk — stated once more as a full
      // argument-list equality: a project whose clips carry an
      // explicit 100 builds the EXACT command the pre-Amount
      // builder built (same effect, no dose stored).
      for (final effect in ClipEffect.values) {
        final withDose = builder.build(
          project: dosedProject(effect, 100),
          outputPath: '/out.mp4',
        );
        final plain = builder.build(
          project: effectProject(effect),
          outputPath: '/out.mp4',
        );
        expect(withDose, plain, reason: '$effect at amount 100');
      }
    });

    test('effect amount 50 scales each doseable parameter', () {
      // Each doseable effect's own parameter, halved.
      final chains = {
        ClipEffect.vignette: 'vignette=PI*0.125',
        ClipEffect.softBlur: 'gblur=sigma=0.75',
        ClipEffect.extraSharp: 'unsharp=7:7:0.75:7:7:0.0',
      };
      for (final entry in chains.entries) {
        final g = filterOf(
          builder.build(
            project: dosedProject(entry.key, 50),
            outputPath: '/out.mp4',
          ),
        );
        expect(g, contains(',${entry.value}[v0];'),
            reason: '${entry.key} at amount 50');
      }
      // Slow Zoom at half dose grows by 15%, not 30%.
      final g = filterOf(
        builder.build(
          project: dosedProject(ClipEffect.slowZoom, 50),
          outputPath: '/out.mp4',
        ),
      );
      expect(
        g,
        contains(
          ",scale=w='iw*(1+0.15*t/5.000)':h='ih*(1+0.15*t/5.000)'"
          ':eval=frame,crop=1080:1920'
          ":x='0.5*1080*(1+0.15*t/5.000)-540'"
          ":y='0.5*1920*(1+0.15*t/5.000)-960',setsar=1[v0];",
        ),
      );
    });

    test('effect amount 0 leaves the segment byte-identical to '
        'no effect', () {
      // The legacy no-effect segment, exactly as the test above
      // pins it.
      const legacySegment =
          '[0:v]scale=1080:1920:force_original_aspect_ratio=decrease,'
          'pad=1080:1920:(ow-iw)/2:(oh-ih)/2:color=black,setsar=1,'
          'fps=30,format=yuv420p[v0];';
      for (final effect in [
        ClipEffect.vignette,
        ClipEffect.softBlur,
        ClipEffect.extraSharp,
        ClipEffect.slowZoom,
      ]) {
        final g = filterOf(
          builder.build(
            project: dosedProject(effect, 0),
            outputPath: '/out.mp4',
          ),
        );
        expect(g, contains(legacySegment), reason: '$effect at 0');
      }
    });

    test('the binary effects ignore the amount entirely', () {
      // Mirror and Negative have no strength: any dose builds
      // the same chain as full dose.
      final chains = {
        ClipEffect.mirror: 'hflip',
        ClipEffect.negative: 'negate',
      };
      for (final entry in chains.entries) {
        final g = filterOf(
          builder.build(
            project: dosedProject(entry.key, 30),
            outputPath: '/out.mp4',
          ),
        );
        expect(g, contains(',${entry.value}[v0];'),
            reason: '${entry.key} at amount 30');
      }
    });
  });

  group('title overlay', () {
    // A title over the two-clip spec project (total length 5s).
    const overlay = TitleOverlay(
      pngPath: '/tmp/title.png',
      position: TitlePosition.top,
      timing: TitleTiming.first3s,
    );

    test('the PNG is added as a looped input after the clip inputs', () {
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out/f.mp4',
        title: overlay,
      );
      // The two clip inputs occupy argument slots 1..12; the PNG
      // input follows, looped for the project's total 5 seconds.
      expect(
        args.sublist(13, 19),
        ['-loop', '1', '-t', '5.000', '-i', '/tmp/title.png'],
      );
    });

    test('first 3s: overlay with the enable window, on the joined video',
        () {
      final filter = filterOf(
        builder.build(
          project: twoClipProject(),
          outputPath: '/out/f.mp4',
          title: overlay,
        ),
      );
      // The concat hands its video to the overlay as [vjoined]...
      expect(filter, contains('concat=n=2:v=1:a=1[vjoined][aout]'));
      // ...and the overlay centres the PNG near the top, enabled
      // only for the opening 3 seconds.
      expect(
        filter,
        contains(
          "[vjoined][2:v]overlay=x=(W-w)/2:y=H*0.06"
          ":enable='between(t,0,3)':shortest=1[vout]",
        ),
      );
    });

    test('whole video: overlay with no enable window', () {
      final filter = filterOf(
        builder.build(
          project: twoClipProject(),
          outputPath: '/out/f.mp4',
          title: const TitleOverlay(
            pngPath: '/tmp/title.png',
            position: TitlePosition.center,
            timing: TitleTiming.wholeVideo,
          ),
        ),
      );
      expect(
        filter,
        contains(
          '[vjoined][2:v]overlay=x=(W-w)/2:y=(H-h)/2:shortest=1[vout]',
        ),
      );
      expect(filter, isNot(contains('enable')));
    });

    test('yFraction (wave 80): the title centre sits at the named '
        'fraction of the frame height', () {
      final filter = filterOf(
        builder.build(
          project: twoClipProject(),
          outputPath: '/out/f.mp4',
          title: const TitleOverlay(
            pngPath: '/tmp/title.png',
            position: TitlePosition.top,
            timing: TitleTiming.wholeVideo,
            yFraction: 0.42,
          ),
        ),
      );
      // The centre-pinned spelling: the fraction of H,
      // minus half the PNG's own height — the place a
      // Direct Clip's title sits on its layout seam.
      expect(
        filter,
        contains(
          "[vjoined][2:v]overlay=x=(W-w)/2:y='0.42*H-h/2'"
          ':shortest=1[vout]',
        ),
      );
    });

    test('bottom + first 5s: bottom placement and the 5s window', () {
      final filter = filterOf(
        builder.build(
          project: twoClipProject(),
          outputPath: '/out/f.mp4',
          title: const TitleOverlay(
            pngPath: '/tmp/title.png',
            position: TitlePosition.bottom,
            timing: TitleTiming.first5s,
          ),
        ),
      );
      expect(
        filter,
        contains(
          'overlay=x=(W-w)/2:y=H-h-H*0.06'
          ":enable='between(t,0,5)'",
        ),
      );
    });

    test('title over a transition graph: xfade AND overlay both appear',
        () {
      final project = twoClipProject()
          .copyWith(transition: TransitionKind.dissolve);
      final filter = filterOf(
        builder.build(
          project: project,
          outputPath: '/out/f.mp4',
          title: overlay,
        ),
      );
      // The video is joined by xfade into [vjoined] (not [vout])...
      expect(filter, contains('xfade=transition=fade'));
      expect(filter, contains('offset=1.500[vjoined]'));
      // ...and the overlay consumes it exactly as in the plain graph.
      expect(
        filter,
        contains(
          "[vjoined][2:v]overlay=x=(W-w)/2:y=H*0.06"
          ":enable='between(t,0,3)':shortest=1[vout]",
        ),
      );
    });
  });

  group('background music', () {
    // The two-clip spec project (5s total) with a music file at the
    // default half volume.
    Project musicProject() {
      return twoClipProject().copyWith(
        audio: const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          musicVolume: 0.5,
        ),
      );
    }

    test('no music and not muted: no finishing anywhere', () {
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out/f.mp4',
      );
      // No looped input, no volume, no mix — the pre-music graph
      // (the transitions group proves it byte-for-byte as well).
      expect(args, isNot(contains('-stream_loop')));
      final filter = filterOf(args);
      expect(filter, isNot(contains('volume=')));
      expect(filter, isNot(contains('amix')));
      expect(filter, isNot(contains('[aclip]')));
    });

    test('music is added as a looped input after the clip inputs', () {
      final args = builder.build(
        project: musicProject(),
        outputPath: '/out/f.mp4',
      );
      // The two clip inputs occupy argument slots 1..12; the music
      // input follows, looped forever (the graph trims it later).
      expect(
        args.sublist(13, 17),
        ['-stream_loop', '-1', '-i', '/music/song.mp3'],
      );
    });

    test('music chain trims to the total, sets volume, mixes in', () {
      final filter = filterOf(
        builder.build(project: musicProject(), outputPath: '/out/f.mp4'),
      );
      // The concat hands its audio to the finisher as [aclip]...
      expect(filter, contains('concat=n=2:v=1:a=1[vout][aclip]'));
      // ...the clips stay at full volume (not muted)...
      expect(filter, contains('[aclip]volume=1[aclipv]'));
      // ...the music (input 2) is trimmed to the 5s total at half
      // volume...
      expect(filter, contains('[2:a]atrim=0:5.000,volume=0.5[amusic]'));
      // ...and the mix lets the clips' sound decide the length.
      expect(
        filter,
        contains(
          '[aclipv][amusic]amix=inputs=2:duration=first'
          ':dropout_transition=0[aout]',
        ),
      );
    });

    test('muted without music: volume=0 on the clips, no extra input',
        () {
      final project = twoClipProject().copyWith(
        audio: const AudioSettings(originalMuted: true),
      );
      final args = builder.build(project: project, outputPath: '/out/f.mp4');
      // No music input was added — still exactly the two clip inputs.
      expect(args.where((a) => a == '-i').length, 2);
      expect(args, isNot(contains('-stream_loop')));
      // The clips' own track, silenced, is the final audio.
      final filter = filterOf(args);
      expect(filter, contains('[aclip]volume=0[aout]'));
      expect(filter, isNot(contains('amix')));
    });

    test('music + muted: clips at 0, music at its own volume', () {
      final project = twoClipProject().copyWith(
        audio: const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          musicVolume: 0.8,
          originalMuted: true,
        ),
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      expect(filter, contains('[aclip]volume=0[aclipv]'));
      expect(filter, contains('[2:a]atrim=0:5.000,volume=0.8[amusic]'));
      expect(filter, contains('amix=inputs=2:duration=first'));
    });

    test('volumes print with at most two decimals, no float dust', () {
      final project = twoClipProject().copyWith(
        audio: const AudioSettings(
          musicPath: '/music/s.mp3',
          musicName: 's.mp3',
          musicVolume: 0.333,
        ),
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      expect(filter, contains('volume=0.33[amusic]'));
    });

    test('music over all-silent clips: silence still feeds the mix',
        () {
      // Both clips silent: the generated-silence branch yields the
      // clips' track, and the mix must still be built on it.
      const project = Project(
        audio: AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
        ),
        clips: [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 2),
            hasAudio: false,
          ),
          Clip(
            id: 'b',
            sourcePath: '/videos/b.mp4',
            fileName: 'b.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 2),
            hasAudio: false,
          ),
        ],
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      expect('anullsrc'.allMatches(filter).length, 2);
      expect(
        filter,
        contains('amix=inputs=2:duration=first:dropout_transition=0[aout]'),
      );
    });

    test('music over a transition graph: amix lands after acrossfade',
        () {
      // Three 4s clips with Dissolve and music: the finished length
      // is 12 - 2 x 0.5 = 11s, and the music trims to THAT length.
      Clip clip(String id) => Clip(
            id: id,
            sourcePath: '/videos/$id.mp4',
            fileName: '$id.mp4',
            sourceDuration: const Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 4),
          );
      final project = Project(
        transition: TransitionKind.dissolve,
        audio: const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
        ),
        clips: [clip('a'), clip('b'), clip('c')],
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      // The last acrossfade hands its audio to the finisher...
      expect(filter, contains('[xa1][a2]acrossfade=d=0.500[aclip]'));
      // ...the music is input 3 (after the three clips) and trims
      // to the blended 11 seconds at the default half volume...
      expect(filter, contains('[3:a]atrim=0:11.000,volume=0.5[amusic]'));
      // ...and the mix statement comes after the acrossfade chain.
      expect(
        filter.indexOf('amix=inputs=2'),
        greaterThan(filter.indexOf('acrossfade=d=0.500[aclip]')),
      );
    });

    test('music with a title: the music input follows the PNG input',
        () {
      final args = builder.build(
        project: musicProject(),
        outputPath: '/out/f.mp4',
        title: const TitleOverlay(
          pngPath: '/tmp/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
        ),
      );
      // The PNG input occupies slots 13..18; the music follows it.
      expect(
        args.sublist(19, 23),
        ['-stream_loop', '-1', '-i', '/music/song.mp3'],
      );
      // And the music chain reads input 3, not the PNG's input 2.
      expect(
        filterOf(args),
        contains('[3:a]atrim=0:5.000,volume=0.5[amusic]'),
      );
    });
  });

  group('wave 5 audio: ducking, envelope, loudness', () {
    // The two-clip spec project (5s total) with music, plus the
    // given wave-5 audio choices.
    Project wave5Project(AudioSettings audio) {
      return twoClipProject().copyWith(audio: audio);
    }

    test('ducking splits the clips sound and keys the compressor',
        () {
      final project = wave5Project(
        const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          musicVolume: 0.5,
          ducking: DuckingStrength.medium,
        ),
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      // The clips' sound is levelled, then split: one copy mixes,
      // one copy keys the compressor.
      expect(filter, contains('[aclip]volume=1,asplit=2[aclipv][akey]'));
      // The music branch stops at the working label...
      expect(filter, contains('[2:a]atrim=0:5.000,volume=0.5[amusicraw]'));
      // ...the compressor ducks it under the key copy...
      expect(
        filter,
        contains(
          '[amusicraw][akey]sidechaincompress='
          'threshold=0.01:ratio=4:attack=20:release=300[amusic]',
        ),
      );
      // ...and the mix itself is the one it has always been.
      expect(
        filter,
        contains(
          '[aclipv][amusic]amix=inputs=2:duration=first'
          ':dropout_transition=0[aout]',
        ),
      );
    });

    test('each ducking strength carries its verified parameters', () {
      // The parameter sets the synthetic voice/music proof was
      // measured with (dips of about 6.5 / 14.5 / 22 dB).
      final expected = {
        DuckingStrength.weak:
            'threshold=0.02:ratio=2:attack=40:release=400',
        DuckingStrength.medium:
            'threshold=0.01:ratio=4:attack=20:release=300',
        DuckingStrength.strong:
            'threshold=0.005:ratio=8:attack=10:release=250',
      };
      for (final entry in expected.entries) {
        final project = wave5Project(
          AudioSettings(
            musicPath: '/music/song.mp3',
            musicName: 'song.mp3',
            ducking: entry.key,
          ),
        );
        final filter = filterOf(
          builder.build(project: project, outputPath: '/out/f.mp4'),
        );
        expect(
          filter,
          contains('sidechaincompress=${entry.value}[amusic]'),
          reason: 'strength: ${entry.key}',
        );
      }
    });

    test('ducking off: the music graph is the legacy one, byte for byte',
        () {
      // The pre-wave-5 statements, exactly (the music group above
      // asserts them too — this test pins them beside the ducking
      // ones so the contrast is visible in one place).
      final project = wave5Project(
        const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          musicVolume: 0.5,
          ducking: DuckingStrength.off,
        ),
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      expect(filter, contains('[aclip]volume=1[aclipv]'));
      expect(filter, contains('[2:a]atrim=0:5.000,volume=0.5[amusic]'));
      expect(filter, isNot(contains('asplit')));
      expect(filter, isNot(contains('sidechaincompress')));
      expect(filter, isNot(contains('eval=frame')));
    });

    test('envelope replaces the flat volume with the expression', () {
      final project = wave5Project(
        const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          musicVolume: 0.5,
          envelope: [
            EnvelopePoint(at: Duration.zero, level: 1),
            EnvelopePoint(
              at: Duration(milliseconds: 2500),
              level: 0.25,
            ),
            EnvelopePoint(at: Duration(seconds: 5), level: 1),
          ],
        ),
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      // The compiled piecewise expression (the shape the real
      // ffmpeg proof was measured with), quoted, per-frame.
      expect(
        filter,
        contains(
          "[2:a]atrim=0:5.000,volume='"
          'if(lt(t,0),1,'
          'if(lt(t,2.5),1+(0.25-1)*((t-0)/(2.5-0)),'
          'if(lt(t,5),0.25+(1-0.25)*((t-2.5)/(5-2.5)),1)))'
          "':eval=frame[amusic]",
        ),
      );
      // The flat slider volume is GONE — the envelope replaced it.
      expect(filter, isNot(contains('volume=0.5')));
    });

    test('a curved envelope compiles its shape into the volume',
        () {
      final project = wave5Project(
        const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          envelope: [
            EnvelopePoint(
              at: Duration.zero,
              level: 1,
              curve: EnvelopeCurve.smooth,
            ),
            EnvelopePoint(at: Duration(seconds: 5), level: 0.2),
          ],
        ),
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      // The segment from 0s travels Smooth: the smoothstep body
      // sits where the straight line used to be, quoted and
      // per-frame exactly like the Linear form.
      expect(
        filter,
        contains(
          "[2:a]atrim=0:5.000,volume='"
          'if(lt(t,0),1,'
          'if(lt(t,5),1+(0.2-1)*(((t-0)/(5-0))*((t-0)/(5-0))'
          '*(3-2*((t-0)/(5-0)))),0.2))'
          "':eval=frame[amusic]",
        ),
      );
    });

    test('envelope and ducking compose: expression, then the duck',
        () {
      final project = wave5Project(
        const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          ducking: DuckingStrength.weak,
          envelope: [
            EnvelopePoint(at: Duration.zero, level: 0.8),
            EnvelopePoint(at: Duration(seconds: 5), level: 0.2),
          ],
        ),
      );
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      // The envelope rides the music branch into the working
      // label, and the compressor still finishes it.
      expect(filter, contains("':eval=frame[amusicraw]"));
      expect(filter, contains('[amusicraw][akey]sidechaincompress='));
    });

    test('loudness on: loudnorm finishes [aout], output maps [afinal]',
        () {
      // No music at all: the plain join's [aout] is normalised.
      final project = twoClipProject().copyWith(evenOutLoudness: true);
      final args = builder.build(project: project, outputPath: '/out/f.mp4');
      final filter = filterOf(args);
      expect(
        filter,
        contains(
          ';[aout]loudnorm=I=-14:TP=-1.5:LRA=11,aresample=48000[afinal]',
        ),
      );
      // The audio map reads the normalised stream.
      final mapAt = args.lastIndexOf('-map');
      expect(args[mapAt + 1], '[afinal]');
    });

    test('loudness on with music: loudnorm lands after the mix', () {
      final project = wave5Project(
        const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
        ),
      ).copyWith(evenOutLoudness: true);
      final filter = filterOf(
        builder.build(project: project, outputPath: '/out/f.mp4'),
      );
      expect(
        filter.indexOf('loudnorm=I=-14'),
        greaterThan(filter.indexOf('amix=inputs=2')),
      );
    });

    test('loudness off: no loudnorm anywhere, output maps [aout]', () {
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out/f.mp4',
      );
      expect(filterOf(args), isNot(contains('loudnorm')));
      final mapAt = args.lastIndexOf('-map');
      expect(args[mapAt + 1], '[aout]');
    });
  });

  group('sticker overlay', () {
    // A sticker over the two-clip spec project (total length 5s).
    const sticker = StickerOverlay(
      pngPath: '/tmp/sticker.png',
      position: TitlePosition.bottom,
      timing: TitleTiming.wholeVideo,
    );
    const title = TitleOverlay(
      pngPath: '/tmp/title.png',
      position: TitlePosition.top,
      timing: TitleTiming.wholeVideo,
    );

    test('sticker only: one looped PNG input after the clips', () {
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out/f.mp4',
        sticker: sticker,
      );
      // Two clip inputs, then the sticker's looped PNG input.
      expect(args.where((a) => a == '-i').length, 3);
      expect(
        args.sublist(args.indexOf('/videos/b.mp4') + 1),
        containsAllInOrder(
            ['-loop', '1', '-t', '5.000', '-i', '/tmp/sticker.png']),
      );
      // The single overlay lands straight on [vout], bottom centre
      // with the standard margin.
      expect(
        filterOf(args),
        contains(
          '[vjoined][2:v]overlay=x=(W-w)/2:'
          'y=H-h-H*0.06:shortest=1[vout]',
        ),
      );
    });

    test('title AND sticker: two overlays chain in order', () {
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out/f.mp4',
        title: title,
        sticker: sticker,
      );
      // Two clip inputs + two PNG inputs.
      expect(args.where((a) => a == '-i').length, 4);
      final g = filterOf(args);
      // The title (input 2) lands first, onto [vov0]...
      expect(
        g,
        contains('[vjoined][2:v]overlay=x=(W-w)/2:y=H*0.06'
            ':shortest=1[vov0]'),
      );
      // ...and the sticker (input 3) lands on that result, [vout].
      expect(
        g,
        contains('[vov0][3:v]overlay=x=(W-w)/2:'
            'y=H-h-H*0.06:shortest=1[vout]'),
      );
      // The final video map reads [vout].
      final mapAt = args.indexOf('-map');
      expect(args[mapAt + 1], '[vout]');
    });

    test('sticker timing gates like the title timing', () {
      // First 3 seconds: the same enable window the title uses.
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out/f.mp4',
        sticker: const StickerOverlay(
          pngPath: '/tmp/sticker.png',
          position: TitlePosition.bottom,
          timing: TitleTiming.first3s,
        ),
      );
      expect(
        filterOf(args),
        contains("overlay=x=(W-w)/2:"
            "y=H-h-H*0.06:enable='between(t,0,3)':shortest=1"),
      );
    });

    test('sticker + music: the music input follows the sticker PNG',
        () {
      // One clip + sticker: music must be input 2, not 1.
      final project = Project(
        clips: [oneClip(5)],
        audio: const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
        ),
      );
      final args = builder.build(
        project: project,
        outputPath: '/out/f.mp4',
        sticker: sticker,
      );
      expect(
        filterOf(args),
        contains('[2:a]atrim=0:5.000,volume=0.5[amusic]'),
      );
    });

    test('title + sticker + music: music is the last input', () {
      // One clip + title + sticker: music must be input 3.
      final project = Project(
        clips: [oneClip(5)],
        audio: const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
        ),
      );
      final args = builder.build(
        project: project,
        outputPath: '/out/f.mp4',
        title: title,
        sticker: sticker,
      );
      expect(
        filterOf(args),
        contains('[3:a]atrim=0:5.000,volume=0.5[amusic]'),
      );
      expect(
        filterOf(args),
        contains('[vov0][2:v]'),
      );
    });
  });

  group('music fades', () {
    // A 5s one-clip project with music and the given fade toggles.
    Project fadeProject({bool fadeIn = false, bool fadeOut = false}) {
      return Project(
        clips: [oneClip(5)],
        audio: AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          musicFadeIn: fadeIn,
          musicFadeOut: fadeOut,
        ),
      );
    }

    test('no toggles: the music chain is the legacy one', () {
      final g = filterOf(
        builder.build(project: fadeProject(), outputPath: '/out.mp4'),
      );
      expect(g, contains('[1:a]atrim=0:5.000,volume=0.5[amusic]'));
      expect(g, isNot(contains('afade')));
    });

    test('fade in appends a 1s fade after trim and volume', () {
      final g = filterOf(
        builder.build(
          project: fadeProject(fadeIn: true),
          outputPath: '/out.mp4',
        ),
      );
      expect(
        g,
        contains(
          '[1:a]atrim=0:5.000,volume=0.5,afade=t=in:st=0:d=1[amusic]',
        ),
      );
    });

    test('fade out starts one second before the music ends', () {
      final g = filterOf(
        builder.build(
          project: fadeProject(fadeOut: true),
          outputPath: '/out.mp4',
        ),
      );
      expect(
        g,
        contains(
          '[1:a]atrim=0:5.000,volume=0.5'
          ',afade=t=out:st=4.000:d=1[amusic]',
        ),
      );
    });

    test('both fades compose in order: in, then out', () {
      final g = filterOf(
        builder.build(
          project: fadeProject(fadeIn: true, fadeOut: true),
          outputPath: '/out.mp4',
        ),
      );
      expect(
        g,
        contains(
          ',afade=t=in:st=0:d=1,afade=t=out:st=4.000:d=1[amusic]',
        ),
      );
    });

    test('a sub-second video fades out from the very start', () {
      // Total 0.8s: end-1s would be negative, so the fade starts
      // at 0 and simply spans the whole (short) music.
      final project = Project(
        clips: [oneClip(1)],
        audio: const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          musicFadeOut: true,
        ),
      );
      // Trim the clip to 0.8s via copyWith on the trim end.
      final short = project.copyWith(clips: [
        project.clips.single.copyWith(
          trimEnd: const Duration(milliseconds: 800),
        ),
      ]);
      final g = filterOf(builder.build(project: short, outputPath: '/out.mp4'));
      expect(g, contains('afade=t=out:st=0.000:d=1'));
    });
  });

  group('background fill', () {
    test('black (the default) keeps the legacy segment byte-identical',
        () {
      // The whole first segment chain, exactly as the builder has
      // always written it: fit, black pad, setsar, fps, format.
      final g = filterOf(
        builder.build(project: twoClipProject(), outputPath: '/out.mp4'),
      );
      expect(
        g,
        contains(
          '[0:v]scale=1080:1920:force_original_aspect_ratio=decrease'
          ',pad=1080:1920:(ow-iw)/2:(oh-ih)/2:color=black'
          ',setsar=1,fps=30,format=yuv420p[v0];',
        ),
      );
      // No blur machinery anywhere in a black project.
      expect(g, isNot(contains('gblur')));
    });

    test('colour swaps the pad colour for the chosen swatch', () {
      final project = twoClipProject().copyWith(
        background: const BackgroundSettings(
          fill: BackgroundFill.colour,
          colour: BackgroundColour.yellow,
        ),
      );
      final g = filterOf(
        builder.build(project: project, outputPath: '/out.mp4'),
      );
      expect(
        g,
        contains('pad=1080:1920:(ow-iw)/2:(oh-ih)/2:color=0xFFEB3B'),
      );
      expect(g, isNot(contains('color=black')));
    });

    test('blur composes cover-blur behind and fit-sharp in front',
        () {
      final project = twoClipProject().copyWith(
        background: const BackgroundSettings(fill: BackgroundFill.blur),
      );
      final g = filterOf(
        builder.build(project: project, outputPath: '/out.mp4'),
      );
      // Segment 0's whole composition: split, the cover branch
      // (scale up, crop to canvas, blur at the 1080-wide sigma of
      // 39), the fit branch, and the centred overlay, then the
      // shared tail into [v0].
      expect(
        g,
        contains(
          '[0:v]split=2[bs0][fs0];'
          '[bs0]scale=1080:1920:force_original_aspect_ratio=increase'
          ',crop=1080:1920,gblur=sigma=39[bb0];'
          '[fs0]scale=1080:1920:force_original_aspect_ratio=decrease'
          '[fb0];'
          '[bb0][fb0]overlay=(W-w)/2:(H-h)/2'
          ',setsar=1,fps=30,format=yuv420p[v0];',
        ),
      );
      // Segment 1 gets its own labels (no collisions).
      expect(g, contains('[1:v]split=2[bs1][fs1];'));
      // No padding anywhere in a blur project.
      expect(g, isNot(contains('pad=')));
    });

    test('blur composes with the intensity blend after it', () {
      // A half-strength grade over a blur fill: the blend's split
      // continues from the composed frame, and its labels
      // (org/grd/prs) never collide with the fill's (bs/fs/bb/fb).
      final project = twoClipProject().copyWith(
        background: const BackgroundSettings(fill: BackgroundFill.blur),
        filter: const FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: 0.5,
        ),
      );
      final g = filterOf(
        builder.build(project: project, outputPath: '/out.mp4'),
      );
      expect(
        g,
        contains(
          '[bb0][fb0]overlay=(W-w)/2:(H-h)/2'
          ',setsar=1,fps=30,format=yuv420p,split=2[org0][grd0];',
        ),
      );
      expect(g, contains('blend=all_mode=normal:all_opacity=0.5'));
    });

    test('the blur sigma scales with the canvas width', () {
      // A twenty-eighth of the width, floored at 10.
      expect(FfmpegCommandBuilder.backgroundBlurSigma(720), 26);
      expect(FfmpegCommandBuilder.backgroundBlurSigma(1080), 39);
      expect(FfmpegCommandBuilder.backgroundBlurSigma(100), 10);
    });
  });

  group('title animation', () {
    // A title over the two-clip spec project (total length 5s).
    TitleOverlay animated(
      TitleAnimation animation, {
      TitleTiming timing = TitleTiming.wholeVideo,
      TitlePosition position = TitlePosition.top,
      List<String> prefixes = const [],
      Duration step = Duration.zero,
    }) {
      return TitleOverlay(
        pngPath: '/tmp/title.png',
        position: position,
        timing: timing,
        animation: animation,
        prefixPngPaths: prefixes,
        typewriterStep: step,
      );
    }

    test('fade pre-filters the PNG stream with an alpha fade-in', () {
      final g = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: animated(TitleAnimation.fade),
      ));
      // The fade statement, then the overlay reading the faded
      // stream instead of the raw input.
      expect(
        g,
        contains(
          '[2:v]fade=t=in:st=0:d=0.6:alpha=1[tfade];'
          '[vjoined][tfade]overlay=x=(W-w)/2:y=H*0.06'
          ':shortest=1[vout]',
        ),
      );
    });

    test('fade keeps the timing window on its overlay', () {
      final g = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: animated(TitleAnimation.fade, timing: TitleTiming.first3s),
      ));
      expect(
        g,
        contains(
          "[vjoined][tfade]overlay=x=(W-w)/2:y=H*0.06"
          ":enable='between(t,0,3)':shortest=1[vout]",
        ),
      );
    });

    test('rise travels the y up to its resting place', () {
      final g = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: animated(TitleAnimation.rise),
      ));
      // The same fade-in, plus the quoted travelling y: resting
      // place + a drop that shrinks to nothing over 0.6s.
      expect(g, contains('[2:v]fade=t=in:st=0:d=0.6:alpha=1[tfade]'));
      expect(
        g,
        contains("y='H*0.06+(1-min(t/0.6,1))*H*0.08'"),
      );
    });

    test('rise at the bottom travels from below its resting place',
        () {
      final g = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: animated(
          TitleAnimation.rise,
          position: TitlePosition.bottom,
        ),
      ));
      expect(
        g,
        contains("y='H-h-H*0.06+(1-min(t/0.6,1))*H*0.08'"),
      );
    });

    test('typewriter adds one looped input per prefix, in order', () {
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: animated(
          TitleAnimation.typewriter,
          prefixes: const [
            '/tmp/tw0.png',
            '/tmp/tw1.png',
            '/tmp/tw2.png',
            '/tmp/tw3.png',
          ],
          step: const Duration(milliseconds: 90),
        ),
      );
      // Two clips + four prefix PNGs.
      expect(args.where((a) => a == '-i').length, 6);
      // The prefixes follow the clips, each looped for the total.
      expect(
        args,
        containsAllInOrder([
          '-loop', '1', '-t', '5.000', '-i', '/tmp/tw0.png',
          '-loop', '1', '-t', '5.000', '-i', '/tmp/tw1.png',
          '-loop', '1', '-t', '5.000', '-i', '/tmp/tw2.png',
          '-loop', '1', '-t', '5.000', '-i', '/tmp/tw3.png',
        ]),
      );
    });

    test('typewriter steps the prefixes with enable windows', () {
      final g = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: animated(
          TitleAnimation.typewriter,
          prefixes: const [
            '/tmp/tw0.png',
            '/tmp/tw1.png',
            '/tmp/tw2.png',
            '/tmp/tw3.png',
          ],
          step: const Duration(milliseconds: 90),
        ),
      ));
      // Each middle prefix shows for exactly its step...
      expect(
        g,
        contains(
          "[vjoined][2:v]overlay=x=(W-w)/2:y=H*0.06"
          ":enable='between(t,0.000,0.090)':shortest=1[vov0]",
        ),
      );
      expect(
        g,
        contains(
          "[vov0][3:v]overlay=x=(W-w)/2:y=H*0.06"
          ":enable='between(t,0.090,0.180)':shortest=1[vov1]",
        ),
      );
      expect(
        g,
        contains(
          "[vov1][4:v]overlay=x=(W-w)/2:y=H*0.06"
          ":enable='between(t,0.180,0.270)':shortest=1[vov2]",
        ),
      );
      // ...and the last prefix stays to the end of the video.
      expect(
        g,
        contains(
          "[vov2][5:v]overlay=x=(W-w)/2:y=H*0.06"
          ":enable='gte(t,0.270)':shortest=1[vout]",
        ),
      );
    });

    test('typewriter last prefix ends with a timed title', () {
      final g = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: animated(
          TitleAnimation.typewriter,
          timing: TitleTiming.first3s,
          prefixes: const ['/tmp/tw0.png', '/tmp/tw1.png'],
          step: const Duration(milliseconds: 90),
        ),
      ));
      // The last prefix runs from its step to the 3s close.
      expect(g, contains(":enable='between(t,0.090,3)'"));
    });

    test('typewriter shifts the sticker and music inputs', () {
      // Four prefix frames occupy inputs 2–5: the sticker lands
      // on input 6, and with no sticker the music lands there too.
      final withSticker = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: animated(
          TitleAnimation.typewriter,
          prefixes: const [
            '/tmp/tw0.png',
            '/tmp/tw1.png',
            '/tmp/tw2.png',
            '/tmp/tw3.png',
          ],
          step: const Duration(milliseconds: 90),
        ),
        sticker: const StickerOverlay(
          pngPath: '/tmp/sticker.png',
          position: TitlePosition.bottom,
          timing: TitleTiming.wholeVideo,
        ),
      ));
      // The sticker overlays the last typewriter step's output.
      expect(
        withSticker,
        contains(
          '[vov3][6:v]overlay=x=(W-w)/2:y=H-h-H*0.06'
          ':shortest=1[vout]',
        ),
      );

      final project = twoClipProject().copyWith(
        audio: const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
        ),
      );
      final withMusic = filterOf(builder.build(
        project: project,
        outputPath: '/out.mp4',
        title: animated(
          TitleAnimation.typewriter,
          prefixes: const [
            '/tmp/tw0.png',
            '/tmp/tw1.png',
            '/tmp/tw2.png',
            '/tmp/tw3.png',
          ],
          step: const Duration(milliseconds: 90),
        ),
      ));
      expect(withMusic, contains('[6:a]atrim=0:5.000,volume=0.5[amusic]'));
    });

    test('a typewriter with no frames falls back to the plain overlay',
        () {
      // Defensive: an animation asked for without its frames must
      // still export — as the plain single-PNG title.
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: animated(TitleAnimation.typewriter),
      );
      expect(args.where((a) => a == '-i').length, 3);
      expect(
        filterOf(args),
        contains(
          '[vjoined][2:v]overlay=x=(W-w)/2:y=H*0.06'
          ':shortest=1[vout]',
        ),
      );
    });
  });

  group('ignored clips', () {
    // Three clips: A (0–2s of a.mp4), B (1–4s of b.mp4), C (0–1s
    // of c.mp4) — the raw material for the ignore cases below.
    Clip clipA() => const Clip(
          id: 'a',
          sourcePath: '/videos/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: Duration(seconds: 10),
          trimStart: Duration.zero,
          trimEnd: Duration(seconds: 2),
        );
    Clip clipB({bool ignored = false}) => Clip(
          id: 'b',
          sourcePath: '/videos/b.mp4',
          fileName: 'b.mp4',
          sourceDuration: const Duration(seconds: 12),
          trimStart: const Duration(seconds: 1),
          trimEnd: const Duration(seconds: 4),
          ignored: ignored,
        );
    Clip clipC() => const Clip(
          id: 'c',
          sourcePath: '/videos/c.mp4',
          fileName: 'c.mp4',
          sourceDuration: Duration(seconds: 5),
          trimStart: Duration.zero,
          trimEnd: Duration(seconds: 1),
        );
    Project threeClipProject({bool ignoreB = false}) => Project(
          canvas: CanvasPreset.portrait916,
          quality: ExportQuality.p1080,
          clips: [clipA(), clipB(ignored: ignoreB), clipC()],
        );

    test('an ignored middle clip is simply absent: its file is '
        'never opened and the join closes over it', () {
      final args = builder.build(
        project: threeClipProject(ignoreB: true),
        outputPath: '/out/final.mp4',
      );
      // Only A and C become inputs, in timeline order.
      final inputs = [
        for (var i = 0; i < args.length; i++)
          if (args[i] == '-i') args[i + 1],
      ];
      expect(inputs, ['/videos/a.mp4', '/videos/c.mp4']);
      // The composition joins exactly the two kept segments.
      final filter = filterOf(args);
      expect(filter, contains('[v0][a0][v1][a1]concat=n=2:v=1:a=1'));
    });

    test('ignoring a clip produces the very command of the project '
        'without it', () {
      // The strongest form of the rule: [A, B-ignored, C] must
      // build byte-identically to [A, C] — inputs, graph, totals.
      final withIgnored = builder.build(
        project: threeClipProject(ignoreB: true),
        outputPath: '/out/final.mp4',
      );
      final without = builder.build(
        project: Project(
          canvas: CanvasPreset.portrait916,
          quality: ExportQuality.p1080,
          clips: [clipA(), clipC()],
        ),
        outputPath: '/out/final.mp4',
      );
      expect(withIgnored, without);
    });

    test('a project of only ignored clips is rejected like an '
        'empty one', () {
      expect(
        () => builder.build(
          project: Project(clips: [clipB(ignored: true)]),
          outputPath: '/x.mp4',
        ),
        throwsArgumentError,
      );
    });
  });

  group('voice fix', () {
    // One 4-second clip with sound — the raw material for the fix
    // cases below. The fix is a parameter so each case states its
    // own.
    Clip fixedClip({
      AudioFix fix = const AudioFix(),
      double speed = 1.0,
      SpeedCurve curve = SpeedCurve.none,
      bool hasAudio = true,
    }) =>
        Clip(
          id: 'a',
          sourcePath: '/videos/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: const Duration(seconds: 10),
          trimStart: Duration.zero,
          trimEnd: const Duration(seconds: 4),
          speed: speed,
          speedCurve: curve,
          hasAudio: hasAudio,
          audioFix: fix,
        );

    // The one-clip project around it (default canvas/quality).
    Project fixedProject(Clip clip) => Project(clips: [clip]);

    test('an unfixed clip builds exactly the chain of today', () {
      // The byte-identical rule, stated against the literal
      // string: no fix, no fix filters, nothing extra.
      final filter = filterOf(builder.build(
        project: fixedProject(fixedClip()),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains(
          '[0:a]aresample=48000,'
          'aformat=sample_fmts=fltp:channel_layouts=stereo[a0]',
        ),
      );
      expect(filter, isNot(contains('agate')));
      expect(filter, isNot(contains('acompressor')));
      expect(filter, isNot(contains('alimiter')));
      expect(filter, isNot(contains('lowshelf')));
    });

    test('the full fix lands in the clip chain in its documented '
        'order, with the gate threshold converted to linear', () {
      // The Voice preset: gate −35 dB, compressor 3, EQ 0/+2/+1.
      final filter = filterOf(builder.build(
        project: fixedProject(fixedClip(fix: AudioFix.voice)),
        outputPath: '/out/final.mp4',
      ));
      // The whole chain, end to end: stereo first, then gate →
      // compressor → EQ (mid then high; low is 0 and absent) →
      // and the segment label last. −35 dB in linear is 0.017783.
      expect(
        filter,
        contains(
          'aformat=sample_fmts=fltp:channel_layouts=stereo,'
          'agate=threshold=0.017783:ratio=2:attack=5:release=120,'
          'acompressor=threshold=-18dB:ratio=3:attack=10:'
          'release=200:makeup=6dB,'
          'equalizer=f=1000:width_type=o:width=1:g=2,'
          'highshelf=g=1:f=4000[a0]',
        ),
      );
      // The limiter is off in this preset: absent, not dormant.
      expect(filter, isNot(contains('alimiter')));
      // Low is 0 dB: its shelf is absent too.
      expect(filter, isNot(contains('lowshelf')));
    });

    test('the limiter stage caps at the fixed ceiling and '
        'nothing else appears for the Master preset', () {
      final filter = filterOf(builder.build(
        project: fixedProject(fixedClip(fix: AudioFix.master)),
        outputPath: '/out/final.mp4',
      ));
      // limit=0.89 ≈ −1 dB, with level=false: ffmpeg's auto level
      // would re-normalise after limiting and undo the ceiling
      // (measured during the wave — the filter-level peak came
      // back at 0 dB with it on), so the ceiling is only real
      // with it off.
      expect(
        filter,
        contains(
          'channel_layouts=stereo,alimiter=limit=0.89:level=false[a0]',
        ),
      );
      expect(filter, isNot(contains('agate')));
      expect(filter, isNot(contains('acompressor')));
    });

    test('on a sped-up clip the fix follows the speed stage', () {
      // 2x: atempo first, then the fix — the fix hears the voice
      // at its exported speed, like every per-clip stage today.
      final filter = filterOf(builder.build(
        project: fixedProject(
          fixedClip(fix: AudioFix.master, speed: 2.0),
        ),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains('atempo=2,alimiter=limit=0.89:level=false[a0]'),
      );
    });

    test('on a curved clip the fix follows the pieces concat', () {
      // A Hero Time curve (0.5 / 1 / 2 pieces): the pieces join,
      // then the fix applies to the joined audio.
      final filter = filterOf(builder.build(
        project: fixedProject(
          fixedClip(fix: AudioFix.master, curve: SpeedCurve.heroTime),
        ),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains(
          'concat=n=3:v=0:a=1,alimiter=limit=0.89:level=false[a0]',
        ),
      );
    });

    test('a clip with no audio track emits no fix filters — its '
        'silence is generated, never fixed', () {
      // Even with a fix stored on it, a silent clip's branch is
      // the plain anullsrc of today, byte for byte.
      final filter = filterOf(builder.build(
        project: fixedProject(
          fixedClip(fix: AudioFix.voice, hasAudio: false),
        ),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains(
          'anullsrc=channel_layout=stereo:sample_rate=48000,'
          'atrim=0:4.000[a0]',
        ),
      );
      expect(filter, isNot(contains('agate')));
      expect(filter, isNot(contains('alimiter')));
    });

    test('a noise dose with a measured floor lands in the clip '
        'chain as afftdn (wave 23)', () {
      // Dose 60 → nr 14.4, floor -48 → nf -48, right after the
      // stereo normalisation (plain speed: no atempo before it).
      final filter = filterOf(builder.build(
        project: fixedProject(
          fixedClip(
            fix: const AudioFix(noiseAmount: 60, noiseFloorDb: -48),
          ),
        ),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains(
          'aformat=sample_fmts=fltp:channel_layouts=stereo,'
          'afftdn=nr=14.4:nf=-48[a0]',
        ),
      );
    });

    test('a measured floor at dose 0 builds byte-identical args '
        'to no fix at all (wave 23)', () {
      // The floor only guides the reduction: with the dose at 0
      // the whole command — not just the audio statement — is
      // exactly the unfixed command.
      final withFloor = builder.build(
        project: fixedProject(
          fixedClip(fix: const AudioFix(noiseFloorDb: -48)),
        ),
        outputPath: '/out/final.mp4',
      );
      final unfixed = builder.build(
        project: fixedProject(fixedClip()),
        outputPath: '/out/final.mp4',
      );
      expect(withFloor, unfixed);
      expect(filterOf(withFloor), isNot(contains('afftdn')));
    });

    test('on a sped-up clip the noise stage follows the speed '
        'stage (wave 23)', () {
      // 2x: atempo first, then afftdn — the reduction hears the
      // voice at its exported speed, like every per-clip stage.
      final filter = filterOf(builder.build(
        project: fixedProject(
          fixedClip(
            fix: const AudioFix(noiseAmount: 60, noiseFloorDb: -48),
            speed: 2.0,
          ),
        ),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains('atempo=2,afftdn=nr=14.4:nf=-48[a0]'),
      );
    });
  });

  group('audio measure', () {
    // A small project with sound, music and the even-out switch
    // set by the case — the measure cases compare its measure
    // command against its export command.
    Project measureProject({bool evenOut = false}) => Project(
          clips: const [
            Clip(
              id: 'a',
              sourcePath: '/videos/a.mp4',
              fileName: 'a.mp4',
              sourceDuration: Duration(seconds: 10),
              trimStart: Duration.zero,
              trimEnd: Duration(seconds: 4),
            ),
          ],
          audio: const AudioSettings(
            musicPath: '/music/song.mp3',
            musicName: 'song.mp3',
          ),
          evenOutLoudness: evenOut,
        );

    test('the measure command is the export command reshaped: '
        'same inputs, same graph, audio mapped to a WAV', () {
      // The export, for comparison.
      final exportArgs = builder.build(
        project: measureProject(),
        outputPath: '/out/final.mp4',
      );
      // The measure render of the same project.
      final measureArgs = builder.buildAudioMeasure(
        project: measureProject(),
        outputPath: '/tmp/measure.wav',
      );
      // The inputs are the export's own, untouched: everything
      // before the export's -filter_complex.
      final exportFilterAt = exportArgs.indexOf('-filter_complex');
      expect(
        measureArgs.sublist(0, exportFilterAt),
        exportArgs.sublist(0, exportFilterAt),
      );
      // The graph is the export's graph with the finished video
      // sunk (an unconnected output is an ffmpeg error) — the
      // audio stages are the export's own, music and all.
      final exportGraph = exportArgs[exportFilterAt + 1];
      final measureGraph =
          measureArgs[measureArgs.indexOf('-filter_complex') + 1];
      expect(measureGraph, '$exportGraph;[vout]nullsink');
      // Exactly one thing is mapped: the finished audio.
      expect(measureArgs.where((a) => a == '-map').length, 1);
      final mapAt = measureArgs.indexOf('-map');
      expect(measureArgs[mapAt + 1], '[aout]');
      // And the tail is the WAV encoding and the path.
      expect(
        measureArgs.sublist(measureArgs.length - 3),
        ['-c:a', 'pcm_s16le', '/tmp/measure.wav'],
      );
      // No video encoding settings ride along.
      expect(measureArgs, isNot(contains('-c:v')));
    });

    test('with even-out on, the measure maps the evened audio — '
        'the numbers describe the real export', () {
      final measureArgs = builder.buildAudioMeasure(
        project: measureProject(evenOut: true),
        outputPath: '/tmp/measure.wav',
      );
      // The graph carries the loudnorm stage...
      final measureGraph =
          measureArgs[measureArgs.indexOf('-filter_complex') + 1];
      expect(measureGraph, contains('loudnorm=I=-14'));
      // ...and the mapped label is its output, not the raw mix.
      final mapAt = measureArgs.indexOf('-map');
      expect(measureArgs[mapAt + 1], '[afinal]');
    });
  });

  group('motion overlays', () {
    // Baked frames with the given centres, named by prefix.
    List<OverlayMotionFrame> baked(
      String prefix,
      List<(double, double)> centres,
    ) {
      return [
        for (var k = 0; k < centres.length; k++)
          OverlayMotionFrame(
            pngPath: '$prefix$k.png',
            centerX: centres[k].$1,
            centerY: centres[k].$2,
          ),
      ];
    }

    // A title carrying three baked frames sliding in from the
    // left along the top row, at a 0.1s step.
    TitleOverlay motionTitle({
      TitleTiming timing = TitleTiming.wholeVideo,
      TitleAnimation animation = TitleAnimation.none,
      List<String> prefixes = const [],
    }) {
      return TitleOverlay(
        pngPath: '/tmp/mo0.png',
        position: TitlePosition.top,
        timing: timing,
        animation: animation,
        prefixPngPaths: prefixes,
        motionFrames: baked('/tmp/mo', const [
          (0.25, 0.12),
          (0.375, 0.12),
          (0.5, 0.12),
        ]),
        motionStep: const Duration(milliseconds: 100),
      );
    }

    test('a motion title adds one looped input per baked frame', () {
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: motionTitle(),
      );
      // Two clips + three frame PNGs.
      expect(args.where((a) => a == '-i').length, 5);
      // The frames follow the clips, each looped for the total.
      expect(
        args,
        containsAllInOrder([
          '-loop', '1', '-t', '5.000', '-i', '/tmp/mo0.png',
          '-loop', '1', '-t', '5.000', '-i', '/tmp/mo1.png',
          '-loop', '1', '-t', '5.000', '-i', '/tmp/mo2.png',
        ]),
      );
    });

    test('each frame sits at its own centre for its own slice', () {
      final g = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: motionTitle(),
      ));
      // Frame 0 for the first slice, at its centre (the centre
      // expression: the fraction of the frame minus half the PNG).
      expect(
        g,
        contains(
          "[vjoined][2:v]overlay=x='0.25*W-w/2':y='0.12*H-h/2'"
          ":enable='between(t,0.000,0.100)':shortest=1[vov0]",
        ),
      );
      // Frame 1 chains off frame 0's output for the next slice.
      expect(
        g,
        contains(
          "[vov0][3:v]overlay=x='0.375*W-w/2':y='0.12*H-h/2'"
          ":enable='between(t,0.100,0.200)':shortest=1[vov1]",
        ),
      );
      // The last frame of a whole-video title stays to the end:
      // a gte window from its slice on, and it names [vout].
      expect(
        g,
        contains(
          "[vov1][4:v]overlay=x='0.5*W-w/2':y='0.12*H-h/2'"
          ":enable='gte(t,0.200)':shortest=1[vout]",
        ),
      );
    });

    test('a timed motion title ends its last frame at the window',
        () {
      final g = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: TitleOverlay(
          pngPath: '/tmp/mo0.png',
          position: TitlePosition.top,
          timing: TitleTiming.first3s,
          motionFrames: baked('/tmp/mo', const [(0.25, 0.12), (0.5, 0.12)]),
          motionStep: const Duration(milliseconds: 100),
        ),
      ));
      // The last frame's window closes at 3s, not at the video's
      // end — the title leaves when its timing says so.
      expect(
        g,
        contains(
          "[vov0][3:v]overlay=x='0.5*W-w/2':y='0.12*H-h/2'"
          ":enable='between(t,0.100,3)':shortest=1[vout]",
        ),
      );
    });

    test('motion beats typewriter: the prefixes are never used', () {
      final args = builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: motionTitle(
          animation: TitleAnimation.typewriter,
          prefixes: const ['/tmp/tw0.png', '/tmp/tw1.png'],
        ),
      );
      // Only the motion frames were added as inputs...
      expect(args.where((a) => a == '-i').length, 5);
      expect(args, isNot(contains('/tmp/tw0.png')));
      expect(args, isNot(contains('/tmp/tw1.png')));
      // ...and the graph steps through them, not the prefixes.
      final g = filterOf(args);
      expect(g, contains('[vov0]'));
      expect(g, contains('[vov1]'));
    });

    test('an overlay with no frames is the plain overlay, exactly',
        () {
      // The same build twice: once plain, once with an (empty)
      // motion frame list riding along — the graphs must match
      // byte for byte.
      final plain = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: const TitleOverlay(
          pngPath: '/tmp/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
        ),
      ));
      final withEmpty = filterOf(builder.build(
        project: twoClipProject(),
        outputPath: '/out.mp4',
        title: const TitleOverlay(
          pngPath: '/tmp/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          motionFrames: [],
        ),
      ));
      expect(withEmpty, plain);
    });

    test('a sticker with motion steps too, and shifts the music',
        () {
      // The music project (two clips, 5s) plus a sticker with
      // three baked frames: the music input moves to index 5.
      final project = twoClipProject().copyWith(
        audio: const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          musicVolume: 0.5,
        ),
      );
      final args = builder.build(
        project: project,
        outputPath: '/out.mp4',
        sticker: StickerOverlay(
          pngPath: '/tmp/st0.png',
          position: TitlePosition.bottom,
          timing: TitleTiming.wholeVideo,
          motionFrames: baked('/tmp/st', const [
            (0.5, 1.4),
            (0.5, 1.1),
            (0.5, 0.88),
          ]),
          motionStep: const Duration(milliseconds: 100),
        ),
      );
      final g = filterOf(args);
      // The sticker's frames chain from the joined video (there
      // is no title), the first starting below the canvas.
      expect(
        g,
        contains(
          "[vjoined][2:v]overlay=x='0.5*W-w/2':y='1.4*H-h/2'"
          ":enable='between(t,0.000,0.100)':shortest=1[vov0]",
        ),
      );
      expect(
        g,
        contains(
          "[vov1][4:v]overlay=x='0.5*W-w/2':y='0.88*H-h/2'"
          ":enable='gte(t,0.200)':shortest=1[vout]",
        ),
      );
      // The music reads input 5 — past the sticker's three frames.
      expect(g, contains('[5:a]atrim=0:5.000,volume=0.5[amusic]'));
    });

    test('title motion shifts a plain sticker and the music', () {
      // Two title frames, one plain sticker, music: the sticker
      // reads input 4 and the music input 5.
      final project = twoClipProject().copyWith(
        audio: const AudioSettings(
          musicPath: '/music/song.mp3',
          musicName: 'song.mp3',
          musicVolume: 0.5,
        ),
      );
      final g = filterOf(builder.build(
        project: project,
        outputPath: '/out.mp4',
        title: TitleOverlay(
          pngPath: '/tmp/mo0.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          motionFrames: baked('/tmp/mo', const [(0.25, 0.12), (0.5, 0.12)]),
          motionStep: const Duration(milliseconds: 100),
        ),
        sticker: const StickerOverlay(
          pngPath: '/tmp/sticker.png',
          position: TitlePosition.bottom,
          timing: TitleTiming.wholeVideo,
        ),
      ));
      // The sticker's plain statement, at input 4, chained off
      // the title's last frame output ([vov1]).
      expect(
        g,
        contains(
          '[vov1][4:v]overlay=x=(W-w)/2:y=H-h-H*0.06'
          ':shortest=1[vout]',
        ),
      );
      expect(g, contains('[5:a]atrim=0:5.000,volume=0.5[amusic]'));
    });
  });

  group('export shelf (wave 14)', () {
    // Counts the '-i' input flags in a built command.
    int inputCount(List<String> args) =>
        args.where((a) => a == '-i').length;

    group('draft', () {
      test('draftSizeOf halves each side to the nearest even', () {
        // The standard canvases halve exactly.
        expect(
          FfmpegCommandBuilder.draftSizeOf((width: 1080, height: 1920)),
          (width: 540, height: 960),
        );
        expect(
          FfmpegCommandBuilder.draftSizeOf((width: 720, height: 1280)),
          (width: 360, height: 640),
        );
        // Odd source sizes (the "original" canvas): the half is
        // rounded to the even number nearest it (641/2 = 320.5
        // lands on 320; 479/2 = 239.5 lands on 240).
        expect(
          FfmpegCommandBuilder.draftSizeOf((width: 641, height: 479)),
          (width: 320, height: 240),
        );
        // A degenerate size still yields a renderable frame.
        expect(
          FfmpegCommandBuilder.draftSizeOf((width: 3, height: 3)),
          (width: 2, height: 2),
        );
      });

      test('renders the same project at half size, fastest preset',
          () {
        final args = builder.buildDraft(
          project: twoClipProject(),
          outputPath: '/out/draft.mp4',
        );
        final filter = filterOf(args);
        // Half of the 1080x1920 canvas, in the fit itself.
        expect(filter, contains('scale=540:960'));
        expect(filter, contains('pad=540:960'));
        // The same composition as the full export: both clips,
        // joined the same way.
        expect(filter, contains('[v0][a0][v1][a1]concat=n=2:v=1:a=1'));
        // The fastest preset replaces veryfast; the CRF still
        // follows the quality (1080p -> 18).
        expect(args, containsAllInOrder(['-preset', 'ultrafast']));
        expect(args, isNot(contains('veryfast')));
        expect(args, containsAllInOrder(['-crf', '18']));
        // The inputs are the export's own (same windows).
        expect(
          args.sublist(1, 7),
          ['-ss', '0.000', '-t', '2.000', '-i', '/videos/a.mp4'],
        );
        expect(args.last, '/out/draft.mp4');
      });

      test('the graph is the export graph at the smaller size', () {
        // Shape proof: the draft is build() with a smaller canvas,
        // not a forked graph — swapping the canvas size in the
        // full export's graph reproduces the draft's graph.
        final project = twoClipProject();
        final full = filterOf(
          builder.build(project: project, outputPath: '/out/f.mp4'),
        );
        final draft = filterOf(
          builder.buildDraft(project: project, outputPath: '/out/d.mp4'),
        );
        expect(draft, full.replaceAll('1080:1920', '540:960'));
      });
    });

    group('GIF', () {
      test('palettises the finished picture at 480 wide, 12 fps',
          () {
        final args = builder.buildGif(
          project: twoClipProject(),
          outputPath: '/out/anim.gif',
        );
        final filter = filterOf(args);
        // The GIF stage on the finished video: re-time, scale to
        // 480 wide (height follows the aspect, kept even), split
        // for the palette, generate + use the palette.
        expect(filter, contains('fps=12,scale=480:-2:flags=lanczos'));
        expect(filter, contains('palettegen=stats_mode=diff[gifpal]'));
        expect(
          filter,
          contains('paletteuse=dither=bayer:bayer_scale=5[gifout]'),
        );
        // The export's own composition is upstream of the stage.
        expect(filter, contains('[v0][a0][v1][a1]concat=n=2:v=1:a=1'));
        // The export's sound is sunk — a GIF has none.
        expect(filter, contains('[aout]anullsink'));
        // Only the GIF stream is mapped out: neither of the
        // export's maps survives.
        expect(args, containsAllInOrder(['-map', '[gifout]']));
        expect(args, isNot(contains('[vout]')));
        expect(args, isNot(contains('[aout]')));
        // No H.264 encoding anywhere: the GIF encoder follows
        // from the .gif output name.
        expect(args, isNot(contains('libx264')));
        // The 20-second cap rides as an output-side -t (the LAST
        // -t in the command — the inputs carry their own -t
        // windows earlier), right before the output path.
        final capIndex = args.lastIndexOf('-t');
        expect(args[capIndex + 1], '20.000');
        expect(capIndex, greaterThan(args.indexOf('-map')));
        expect(args.last, '/out/anim.gif');
      });

      test('sinks the even-out label when loudness even-out is on',
          () {
        // With even-out on, the finished audio is [afinal], and
        // the sink must name THAT label or ffmpeg refuses the
        // unconsumed output.
        final project = twoClipProject().copyWith(evenOutLoudness: true);
        final filter = filterOf(
          builder.buildGif(project: project, outputPath: '/out/a.gif'),
        );
        expect(filter, contains('[afinal]anullsink'));
      });
    });

    group('audio only', () {
      test('maps only the finished audio, as AAC, picture sunk',
          () {
        final args = builder.buildAudioOnly(
          project: twoClipProject(),
          outputPath: '/out/sound.m4a',
        );
        final filter = filterOf(args);
        // The picture is sunk, the measure command's proven shape.
        expect(filter, contains('[vout]nullsink'));
        // No video map; the finished audio label is the only map.
        expect(args, isNot(contains('[vout]')));
        expect(args, containsAllInOrder(['-map', '[aout]']));
        // AAC at the export's own bitrate; no video codec at all.
        expect(args, containsAllInOrder(['-c:a', 'aac', '-b:a', '160k']));
        expect(args, isNot(contains('libx264')));
        expect(args.last, '/out/sound.m4a');
      });

      test('carries the export audio graph: ducking + even-out',
          () {
        // Music with ducking, plus the loudness even-out: the
        // audio-only file must be the export's sound, not a
        // simplified mix.
        final project = twoClipProject().copyWith(
          audio: const AudioSettings(
            musicPath: '/music/song.mp3',
            musicName: 'song.mp3',
            ducking: DuckingStrength.medium,
          ),
          evenOutLoudness: true,
        );
        final args = builder.buildAudioOnly(
          project: project,
          outputPath: '/out/sound.m4a',
        );
        final filter = filterOf(args);
        // The music input rides along (it is part of the sound).
        expect(args, contains('/music/song.mp3'));
        // The ducking compressor is in the graph...
        expect(filter, contains('sidechaincompress'));
        // ...and the even-out stage renames the finished audio —
        // THAT label is the one mapped out.
        expect(filter, contains('loudnorm=I=-14:TP=-1.5:LRA=11'));
        expect(args, containsAllInOrder(['-map', '[afinal]']));
      });
    });

    group('single clip', () {
      // The two-clip spec project dressed with project furniture:
      // a transition, a colour look and a music bed — so the
      // tests can prove what rides along and what stays behind.
      Project dressedProject() {
        return twoClipProject().copyWith(
          transition: TransitionKind.fadeBlack,
          filter: const FilterSettings(preset: VideoFilterPreset.vivid),
          audio: const AudioSettings(
            musicPath: '/music/song.mp3',
            musicName: 'song.mp3',
          ),
          title: const TitleSettings(text: 'HELLO'),
        );
      }

      test('renders only the chosen clip, with its trim and speed',
          () {
        final project = dressedProject();
        // Clip B (1–4s of b.mp4) at 2x speed.
        final clipB = project.clips[1].copyWith(speed: 2.0);
        final args = builder.buildSingleClip(
          project: project,
          clip: clipB,
          outputPath: '/out/clip.mp4',
        );
        // Exactly ONE input: clip B's own window.
        expect(inputCount(args), 1);
        expect(
          args.sublist(1, 7),
          ['-ss', '1.000', '-t', '3.000', '-i', '/videos/b.mp4'],
        );
        final filter = filterOf(args);
        // Its speed rides in its segment...
        expect(filter, contains('setpts=PTS/2'));
        // ...joined as a one-clip concat, with no transition
        // anywhere (a single clip has no joins to blend).
        expect(filter, contains('concat=n=1:v=1:a=1'));
        expect(filter, isNot(contains('xfade')));
        // The project's colour look still grades the clip.
        expect(filter, contains('eq=contrast=1.15:saturation=1.45'));
        // The project's canvas still frames it (1080x1920).
        expect(filter, contains('scale=1080:1920'));
        // The music bed stays behind: no music input, no mix.
        expect(args, isNot(contains('/music/song.mp3')));
        expect(filter, isNot(contains('amix')));
        expect(args.last, '/out/clip.mp4');
      });

      test('an ignored clip still exports when it is the chosen one',
          () {
        // The tap on "Export this clip" is the user's explicit
        // word for this one piece: the solo render clears the
        // flag the whole-project export honours.
        final project = dressedProject();
        final ignoredB = project.clips[1].copyWith(ignored: true);
        final args = builder.buildSingleClip(
          project: project,
          clip: ignoredB,
          outputPath: '/out/clip.mp4',
        );
        expect(inputCount(args), 1);
        expect(args, contains('/videos/b.mp4'));
      });
    });

    test('the shelf builders refuse an empty project like build does',
        () {
      // Same guard, same error: the panel shows build()'s words.
      expect(
        () => builder.buildDraft(
          project: Project.empty(),
          outputPath: '/x.mp4',
        ),
        throwsArgumentError,
      );
      expect(
        () => builder.buildGif(
          project: Project.empty(),
          outputPath: '/x.gif',
        ),
        throwsArgumentError,
      );
      expect(
        () => builder.buildAudioOnly(
          project: Project.empty(),
          outputPath: '/x.m4a',
        ),
        throwsArgumentError,
      );
    });
  });

  group('fix shelf (wave 18)', () {
    // The full fix: every stage on, denoise at full dose.
    const fullFix = FixSettings(
      denoise: 100,
      autoLight: true,
      fixFlicker: true,
    );
    // Its chain, in the model's order.
    const fullChain =
        'deflicker=size=10,hqdn3d=12:9:24:18,normalize=smoothing=100';

    test('no fix: the args are the legacy args, stage-free', () {
      // The same project with an explicitly-default fix must
      // build EXACTLY the args the plain project builds — the
      // byte-identical promise the whole suite leans on.
      final plain = builder.build(
        project: twoClipProject(),
        outputPath: '/out/final.mp4',
      );
      final defaulted = builder.build(
        project: twoClipProject().copyWith(fix: const FixSettings()),
        outputPath: '/out/final.mp4',
      );
      expect(defaulted, plain);
      final filter = filterOf(plain);
      expect(filter, isNot(contains('hqdn3d')));
      expect(filter, isNot(contains('deflicker')));
      expect(filter, isNot(contains('normalize=')));
    });

    test('the fix rides inside each segment, before the grade', () {
      final project = twoClipProject().copyWith(
        filter: const FilterSettings(preset: VideoFilterPreset.vivid),
        fix: fullFix,
      );
      final filter = filterOf(builder.build(
        project: project,
        outputPath: '/out/final.mp4',
      ));
      // The whole fix chain sits between the segment's format
      // normalisation and the Vivid grade — footage first, style
      // second — in BOTH segments (one fix per clip).
      expect(
        filter,
        contains('format=yuv420p,$fullChain,'
            'eq=contrast=1.15:saturation=1.45'),
      );
      expect('hqdn3d'.allMatches(filter).length, 2);
      expect('deflicker'.allMatches(filter).length, 2);
    });

    test('in the intensity blend the fix sits before the split', () {
      // Intensity under 1: the segment splits into graded and
      // original branches. The fix must precede the split, so
      // BOTH branches are the fixed picture (the blend doses the
      // grade, never the fix).
      final project = twoClipProject().copyWith(
        filter: const FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: 0.5,
        ),
        fix: fullFix,
      );
      final filter = filterOf(builder.build(
        project: project,
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains('format=yuv420p,$fullChain,split=2[org0][grd0]'),
      );
    });

    test('each stage rides alone, and only its own spelling', () {
      String segmentFor(FixSettings fix) => filterOf(builder.build(
            project: twoClipProject().copyWith(fix: fix),
            outputPath: '/out/final.mp4',
          ));
      // Denoise alone.
      final denoised = segmentFor(const FixSettings(denoise: 100));
      expect(denoised, contains('format=yuv420p,hqdn3d=12:9:24:18'));
      expect(denoised, isNot(contains('deflicker')));
      expect(denoised, isNot(contains('normalize=')));
      // Auto light alone.
      final lit = segmentFor(const FixSettings(autoLight: true));
      expect(lit, contains('format=yuv420p,normalize=smoothing=100'));
      expect(lit, isNot(contains('hqdn3d')));
      // Flicker alone.
      final steadied = segmentFor(const FixSettings(fixFlicker: true));
      expect(steadied, contains('format=yuv420p,deflicker=size=10'));
      expect(steadied, isNot(contains('hqdn3d')));
    });

    test('the fix reaches the single-clip export too', () {
      // buildSingleClip derives a solo project from the whole
      // one — the fix is a project field, so it rides along.
      final project = twoClipProject().copyWith(fix: fullFix);
      final filter = filterOf(builder.buildSingleClip(
        project: project,
        clip: project.clips.first,
        outputPath: '/out/clip.mp4',
      ));
      expect(filter, contains('format=yuv420p,$fullChain'));
    });
  });
}
