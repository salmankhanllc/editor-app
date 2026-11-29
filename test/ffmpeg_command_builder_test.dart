// ffmpeg_command_builder_test.dart — unit tests for the pure-Dart ffmpeg
// command builder. The headline case is the one sal's spec asks for:
// a 2-clip project exported at 9:16, 1080p.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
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
      // 5 export seconds, centre crop back to exactly 1280x720,
      // aspect reset — so the output size never changes.
      expect(
        g,
        contains(
          ",scale=w='iw*(1+0.3*t/5.000)':h='ih*(1+0.3*t/5.000)'"
          ':eval=frame,crop=1080:1920,setsar=1[v0];',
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
}
