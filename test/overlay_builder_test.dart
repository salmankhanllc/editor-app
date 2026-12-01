// overlay_builder_test.dart — the picture-in-picture overlay
// in the command builder (wave 29): the extra input (a video
// looped and capped at its window, a photo looped as a still),
// the prepared stream (scaled, RGBA, opacity mixer only below
// solid, timestamps shifted onto the window), the overlay
// statement's five spots and its enable window — WITHOUT the
// :shortest=1 the PNG statements carry (verified against the
// real ffmpeg: a shortest overlay input ends the whole video
// at the overlay's end) — its place AFTER the logo stage, and
// the draft / GIF / measure carrying it too. A build with no
// overlay must contain no trace of one.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/logo_settings.dart';
import 'package:editor/models/motion_track.dart';
import 'package:editor/models/overlay_settings.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final builder = FfmpegCommandBuilder();

  // One 4-second clip on the 720x1280 portrait canvas.
  Project oneClipProject() {
    return Project(
      canvas: CanvasPreset.portrait916,
      quality: ExportQuality.p720,
      clips: const [
        Clip(
          id: 'a',
          sourcePath: '/videos/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: Duration(seconds: 10),
          trimStart: Duration.zero,
          trimEnd: Duration(seconds: 4),
          sourceWidth: 1280,
          sourceHeight: 720,
        ),
      ],
    );
  }

  // The filter graph of a build, for the string checks.
  String graphOf(List<String> args) =>
      args[args.indexOf('-filter_complex') + 1];

  // A video overlay over seconds 1–3 at the bottom right, half
  // the frame wide, solid — the shape most tests vary.
  MediaOverlay videoOverlay({
    OverlayPosition position = OverlayPosition.bottomRight,
    int sizePercent = 50,
    int opacity = 100,
    double startSeconds = 1,
    double? durationSeconds = 2,
    bool chromaEnabled = false,
    ChromaColor chromaColor = ChromaColor.green,
    int chromaStrength = 40,
    OverlayBlend blend = OverlayBlend.normal,
    MotionTrack? motion,
  }) {
    return MediaOverlay(
      filePath: '/media/ov.mp4',
      isImage: false,
      position: position,
      sizePercent: sizePercent,
      opacity: opacity,
      startSeconds: startSeconds,
      durationSeconds: durationSeconds,
      chromaEnabled: chromaEnabled,
      chromaColor: chromaColor,
      chromaStrength: chromaStrength,
      blend: blend,
      motion: motion,
    );
  }

  group('the picture-in-picture overlay', () {
    test('a video overlay adds a looped input capped at its '
        'window, after the clip inputs', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(),
      );
      // The overlay input rides last: looped forever, read for
      // exactly its 2-second window.
      final at = args.indexOf('/media/ov.mp4');
      expect(at, greaterThan(0));
      expect(args.sublist(at - 5, at + 1), [
        '-stream_loop',
        '-1',
        '-t',
        '2.000',
        '-i',
        '/media/ov.mp4',
      ]);
      // Its stream is input 1 (the one clip is input 0).
      final graph = graphOf(args);
      // Scaled to 50% of the 720-wide canvas = 360 px, RGBA, no
      // opacity mixer at full solidity, and shifted so its own
      // first frame lands at t=1 on the project timeline.
      expect(
        graph,
        contains('[1:v]scale=360:-2,format=rgba,'
            'setpts=PTS-STARTPTS+1.000/TB[ovlimg]'),
      );
      expect(graph, isNot(contains('colorchannelmixer')));
      // Bottom right with the 3% margin, enabled only inside
      // its window — and NOT cut short by :shortest=1.
      expect(
        graph,
        contains('[ovlimg]overlay=x=W-w-W*0.03:y=H-h-H*0.03'
            ":enable='between(t,1.000,3.000)'"),
      );
      final statement =
          graph.substring(graph.indexOf('[ovlimg]overlay'));
      expect(statement, isNot(contains('shortest')));
    });

    test('a photo overlay adds a still-looped input', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: const MediaOverlay(
          filePath: '/media/pic.png',
          isImage: true,
          position: OverlayPosition.bottomRight,
          sizePercent: 50,
          opacity: 100,
          startSeconds: 1,
          durationSeconds: 2,
        ),
      );
      // The logo input's shape: looped as one still frame, read
      // for exactly the window.
      final at = args.indexOf('/media/pic.png');
      expect(args.sublist(at - 5, at + 1), [
        '-loop',
        '1',
        '-t',
        '2.000',
        '-i',
        '/media/pic.png',
      ]);
    });

    test('to the end: the window runs to the project end', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(durationSeconds: null),
      );
      // From t=1 to the 4-second end: a 3-second read, and the
      // enable window closes at the project's own end.
      final at = args.indexOf('/media/ov.mp4');
      expect(args[at - 2], '3.000');
      expect(
        graphOf(args),
        contains(":enable='between(t,1.000,4.000)'"),
      );
    });

    test('each spot lands at its own overlay place', () {
      // The expected overlay expressions, one per spot.
      const expected = {
        OverlayPosition.topLeft: 'overlay=x=W*0.03:y=H*0.03',
        OverlayPosition.topRight: 'overlay=x=W-w-W*0.03:y=H*0.03',
        OverlayPosition.center: 'overlay=x=(W-w)/2:y=(H-h)/2',
        OverlayPosition.bottomLeft:
            'overlay=x=W*0.03:y=H-h-H*0.03',
        OverlayPosition.bottomRight:
            'overlay=x=W-w-W*0.03:y=H-h-H*0.03',
      };
      for (final entry in expected.entries) {
        final args = builder.build(
          project: oneClipProject(),
          outputPath: '/out/final.mp4',
          overlay: videoOverlay(position: entry.key),
        );
        expect(graphOf(args), contains('[ovlimg]${entry.value}'),
            reason: 'spot: ${entry.key}');
      }
    });

    test('below solid, the opacity mixer joins the chain', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(opacity: 50),
      );
      // Half-solid: the alpha is halved by the channel mixer,
      // before the timestamp shift.
      expect(
        graphOf(args),
        contains('format=rgba,colorchannelmixer=aa=0.5,'
            'setpts=PTS-STARTPTS+1.000/TB'),
      );
    });

    test('the overlay draws AFTER the logo (and its input '
        'rides after the logo input)', () {
      final args = builder.build(
        project: oneClipProject().copyWith(
          sticker: const StickerSettings(emoji: '🔥'),
        ),
        outputPath: '/out/final.mp4',
        sticker: const StickerOverlay(
          pngPath: '/tmp/sticker.png',
          position: TitlePosition.bottom,
          timing: TitleTiming.wholeVideo,
        ),
        logo: const LogoOverlay(
          filePath: '/brand/logo.png',
          position: LogoPosition.bottomRight,
          sizePercent: 15,
          opacity: 100,
        ),
        overlay: videoOverlay(),
      );
      final graph = graphOf(args);
      // The chain order: sticker, then logo, then the overlay
      // on top of everything.
      final stickerAt = graph.indexOf('[1:v]overlay');
      final logoAt = graph.indexOf('[logoimg]overlay');
      final overlayAt = graph.indexOf('[ovlimg]overlay');
      expect(stickerAt, greaterThanOrEqualTo(0));
      expect(logoAt, greaterThan(stickerAt));
      expect(overlayAt, greaterThan(logoAt));
      // The overlay's step produces the final [vout].
      expect(graph, contains("[ovlimg]overlay"));
      expect(
        graph.substring(overlayAt),
        contains('[vout]'),
      );
      // Inputs keep their order too: logo before overlay.
      expect(
        args.indexOf('/brand/logo.png'),
        lessThan(args.indexOf('/media/ov.mp4')),
      );
      // The overlay is input 3 here (clip, sticker, logo, then
      // the overlay — no music in this project).
      expect(graph, contains('[3:v]scale=360:-2'));
    });

    test('the draft carries the overlay, scaled to the draft '
        'frame', () {
      final args = builder.buildDraft(
        project: oneClipProject(),
        outputPath: '/out/draft.mp4',
        overlay: videoOverlay(),
      );
      // The draft frame is 360 wide: 50% of it is 180 px.
      expect(graphOf(args), contains('[1:v]scale=180:-2'));
      expect(args, contains('/media/ov.mp4'));
    });

    test('the GIF and the measure carry the overlay input', () {
      final gif = builder.buildGif(
        project: oneClipProject(),
        outputPath: '/out/final.gif',
        overlay: videoOverlay(),
      );
      expect(gif, contains('/media/ov.mp4'));
      expect(graphOf(gif), contains('[ovlimg]overlay'));
      final measure = builder.buildAudioMeasure(
        project: oneClipProject(),
        outputPath: '/out/measure.wav',
        overlay: videoOverlay(),
      );
      expect(measure, contains('/media/ov.mp4'));
      expect(graphOf(measure), contains('[ovlimg]overlay'));
    });

    test('chroma on: the key runs at native size, BEFORE the '
        'scale, with despill after it', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(chromaEnabled: true),
      );
      final graph = graphOf(args);
      // The whole preparation, in order: YUV-with-alpha,
      // chromakey at the default strength's similarity
      // (40 → 0.186) with the fixed 0.08 blend, despill for
      // the green fringe, THEN the wave-29 scale/RGBA/shift.
      expect(
        graph,
        contains('[1:v]format=yuva420p,'
            'chromakey=0x00FF00:similarity=0.186:blend=0.08,'
            'despill=type=green,'
            'scale=360:-2,format=rgba,'
            'setpts=PTS-STARTPTS+1.000/TB[ovlimg]'),
      );
      // The ordering pinned by position too: key before scale.
      expect(
        graph.indexOf('chromakey'),
        lessThan(graph.indexOf('scale=360')),
      );
      expect(
        graph.indexOf('despill'),
        lessThan(graph.indexOf('scale=360')),
      );
    });

    test('chroma on blue: the blue key colour and despill '
        'type', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(
          chromaEnabled: true,
          chromaColor: ChromaColor.blue,
        ),
      );
      expect(
        graphOf(args),
        contains('chromakey=0x0000FF:similarity=0.186:'
            'blend=0.08,despill=type=blue,'),
      );
    });

    test('chroma strength spells its measured similarity: '
        '0 → 0.01, 100 → 0.45', () {
      final gentle = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(chromaEnabled: true, chromaStrength: 0),
      );
      expect(graphOf(gentle), contains('similarity=0.01:'));
      final full = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(
          chromaEnabled: true,
          chromaStrength: 100,
        ),
      );
      expect(graphOf(full), contains('similarity=0.45:'));
    });

    test('chroma off (fields set, switch off): the arguments '
        'are byte-identical to no chroma at all', () {
      final off = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(
          chromaEnabled: false,
          chromaColor: ChromaColor.blue,
          chromaStrength: 90,
        ),
      );
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(),
      );
      // The wave-29 pin: no key, no despill, no YUVA format —
      // the same argument list, byte for byte.
      expect(off, plain);
      expect(graphOf(off), isNot(contains('chromakey')));
      expect(graphOf(off), isNot(contains('despill')));
      expect(graphOf(off), isNot(contains('yuva420p')));
    });

    test('blend normal (explicit): the arguments are '
        'byte-identical to the plain overlay, with no trace '
        'of the blend machinery', () {
      final normal = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(blend: OverlayBlend.normal),
      );
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(),
      );
      // The wave-29 statement, byte for byte — and none of
      // the blend span's filters anywhere in the graph.
      expect(normal, plain);
      final graph = graphOf(normal);
      expect(graph, isNot(contains('all_mode')));
      expect(graph, isNot(contains('alphamerge')));
      expect(graph, isNot(contains('extractplanes')));
      expect(graph, isNot(contains('split=3')));
    });

    test('blend multiply: the whole blend step, pinned '
        'span for span', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(blend: OverlayBlend.multiply),
      );
      final graph = graphOf(args);
      // The one step, whole: the overlay prepared unfaded,
      // the base split three ways, the white neutral
      // canvas, the overlay placed on it at the plain
      // path's own spot, the gbrp blend, the alpha mask,
      // and the masked composite over the untouched base —
      // all inside the overlay's window.
      expect(
        graph,
        contains('[1:v]scale=360:-2,format=rgba,'
            'setpts=PTS-STARTPTS+1.000/TB[ovlimg];'
            '[vjoined]split=3[ovlpaint][ovlbase][ovlcomp];'
            '[ovlpaint]format=rgba,'
            'lutrgb=r=255:g=255:b=255,'
            'colorchannelmixer=aa=0[ovlback];'
            '[ovlback][ovlimg]overlay=x=W-w-W*0.03:'
            "y=H-h-H*0.03:enable='between(t,1.000,3.000)'"
            '[ovlcanvas];'
            '[ovlcanvas]split[ovlcv1][ovlcv2];'
            '[ovlcv1]format=gbrp[ovlrgb];'
            '[ovlbase]format=gbrp[ovlbasergb];'
            '[ovlbasergb][ovlrgb]blend=all_mode=multiply,'
            'format=gbrp[ovlblended];'
            '[ovlcv2]format=rgba,extractplanes=a[ovlmask];'
            '[ovlblended][ovlmask]alphamerge,'
            'format=rgba[ovlblendeda];'
            '[ovlcomp][ovlblendeda]overlay=x=0:y=0'
            ":enable='between(t,1.000,3.000)'"
            '[vout]'),
      );
      // The input side is the plain path's: looped, capped
      // at the window, riding last.
      final at = args.indexOf('/media/ov.mp4');
      expect(args.sublist(at - 5, at + 1), [
        '-stream_loop',
        '-1',
        '-t',
        '2.000',
        '-i',
        '/media/ov.mp4',
      ]);
    });

    test('blend screen: the black neutral and the screen '
        'mode', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(blend: OverlayBlend.screen),
      );
      final graph = graphOf(args);
      expect(
        graph,
        contains('[ovlpaint]format=rgba,lutrgb=r=0:g=0:b=0,'
            'colorchannelmixer=aa=0[ovlback]'),
      );
      expect(
        graph,
        contains('blend=all_mode=screen,format=gbrp'),
      );
      // Nothing of multiply's spelling survives.
      expect(graph, isNot(contains('all_mode=multiply')));
      expect(graph, isNot(contains('r=255:g=255:b=255')));
    });

    test('blend with opacity: the dose rides the MASK, and '
        'the prepared overlay stays unfaded', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(
          blend: OverlayBlend.multiply,
          opacity: 50,
        ),
      );
      final graph = graphOf(args);
      // The mask branch carries the half-strength mixer.
      expect(
        graph,
        contains('[ovlcv2]colorchannelmixer=aa=0.5,'
            'format=rgba,extractplanes=a[ovlmask]'),
      );
      // The preparation itself has NO alpha fade (the plain
      // path would put the mixer right after format=rgba —
      // here setpts follows format directly).
      expect(
        graph,
        contains('[1:v]scale=360:-2,format=rgba,'
            'setpts=PTS-STARTPTS+1.000/TB[ovlimg]'),
      );
    });

    test('blend with the key on: the key still runs first, '
        'at native size, before the scale', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(
          blend: OverlayBlend.multiply,
          chromaEnabled: true,
        ),
      );
      final graph = graphOf(args);
      // The wave-30 preparation, whole, in front of the
      // blend span: keyed, despilled, scaled, shifted.
      expect(
        graph,
        contains('[1:v]format=yuva420p,'
            'chromakey=0x00FF00:similarity=0.186:blend=0.08,'
            'despill=type=green,'
            'scale=360:-2,format=rgba,'
            'setpts=PTS-STARTPTS+1.000/TB[ovlimg]'),
      );
      expect(graph, contains('blend=all_mode=multiply'));
    });

    test('blend at a free place: the canvas placement is '
        'the plain path\'s own centre math', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: MediaOverlay(
          filePath: '/media/ov.mp4',
          isImage: false,
          position: OverlayPosition.bottomRight,
          freeX: 0.3,
          freeY: 0.7,
          sizePercent: 50,
          opacity: 100,
          startSeconds: 1,
          durationSeconds: 2,
          blend: OverlayBlend.screen,
        ),
      );
      // The canvas overlay carries the free-place centre
      // expressions — the same strings the plain path's
      // overlay carries (compare the free-place builder
      // tests) — not a second placement math.
      expect(
        graphOf(args),
        contains('[ovlback][ovlimg]overlay=x=0.3*W-w/2:'
            "y=0.7*H-h/2:enable='between(t,1.000,3.000)'"),
      );
    });

    test('no overlay: no input, no step, nothing — the plain '
        'build is untouched', () {
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
      );
      final explicitNull = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: null,
      );
      // Byte-identical arguments, and no trace of the feature.
      expect(explicitNull, plain);
      expect(plain.join(' '), isNot(contains('ovlimg')));
      expect(plain, isNot(contains('-stream_loop')));
      expect(graphOf(plain), isNot(contains('overlay=')));
    });
  });

  group('the overlay move (wave 52)', () {
    // The slide-in's progress expression, as the generator
    // spells it for the standard build (window 1–3, so the
    // window-local clock is (t-1.000) and the travel is
    // 0.6s): named once so the pins below stay readable.
    const slideP = 'min(max(((t-1.000)-0)/0.6,0),1)';
    // The slide-in's x path: parked at -0.55, easing out
    // (the quadratic-out form) to the resting 0.88.
    const slideX = 'if(lt((t-1.000),0.6),'
        '-0.55+1.43*(1-(1-$slideP)*(1-$slideP)),0.88)';

    // The named slide-in, authored the way the panel authors
    // it: against the bottom-right resting centre (0.88,
    // 0.88) over the overlay's 2-second window.
    MotionTrack slideIn() => overlayMoveTrack(
          OverlayMove.slideInLeft,
          centreX: 0.88,
          centreY: 0.88,
          windowSeconds: 2,
        )!;

    test('no move — and an empty track — are byte-identical '
        'to the plain build', () {
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(),
      );
      final emptyTrack = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(motion: const MotionTrack(keys: [])),
      );
      // The model's own reading: an empty track is no track,
      // so nothing about the arguments may change.
      expect(emptyTrack, plain);
      expect(graphOf(plain), isNot(contains('eval=frame')));
    });

    test('a named slide-in: the x path is the sampler\u2019s '
        'maths as an expression, the height stays static', () {
      final graph = graphOf(builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(motion: slideIn()),
      ));
      // The size never changes on a slide, so the
      // preparation is the plain string, untouched.
      expect(
        graph,
        contains('[1:v]scale=360:-2,format=rgba,'
            'setpts=PTS-STARTPTS+1.000/TB[ovlimg]'),
      );
      // The placement: x is the quoted path expression; y
      // is the resting centre's static spelling (the track
      // never moves vertically) — NOT the bottom-right
      // margin math: while a move is on, the track decides.
      expect(
        graph,
        contains("[ovlimg]overlay=x='$slideX*W-w/2'"
            ':y=0.88*H-h/2'
            ":enable='between(t,1.000,3.000)'"),
      );
    });

    test('a move is absolute: the stored spot is not '
        'consulted while one is on', () {
      // The same track over two different stored spots must
      // produce the same placement — the track's keys are
      // the whole story (the reading stated in
      // models/motion_track.dart).
      String placement(OverlayPosition spot) {
        final graph = graphOf(builder.build(
          project: oneClipProject(),
          outputPath: '/out/final.mp4',
          overlay: videoOverlay(position: spot, motion: slideIn()),
        ));
        return graph.substring(graph.indexOf('[ovlimg]overlay'));
      }

      expect(
        placement(OverlayPosition.topLeft),
        placement(OverlayPosition.bottomRight),
      );
    });

    test('a custom left-to-right move: the linear path, '
        'pinned whole', () {
      // A hand-built two-key journey across the middle band.
      const track = MotionTrack(keys: [
        MotionKey(t: 0, x: 0.12, y: 0.12, scale: 1),
        MotionKey(t: 2, x: 0.88, y: 0.12, scale: 1),
      ]);
      final graph = graphOf(builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(motion: track),
      ));
      // Linear easing spells no shaping at all: the bare
      // clamped progress between the two centres.
      expect(
        graph,
        contains("[ovlimg]overlay=x='if(lt((t-1.000),2),"
            '0.12+0.76*min(max(((t-1.000)-0)/2,0),1),0.88)'
            "*W-w/2':y=0.12*H-h/2"
            ":enable='between(t,1.000,3.000)'"),
      );
    });

    test('a grow: the animated scale stands LAST in the '
        'preparation, the centre stays static', () {
      // Grow In authored against the frame's centre.
      final track = overlayMoveTrack(
        OverlayMove.growIn,
        centreX: 0.5,
        centreY: 0.5,
        windowSeconds: 2,
      )!;
      final graph = graphOf(builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(motion: track),
      ));
      // The grow's progress over its half-second, back-out
      // form (the pow spelling of Penner's cubic).
      const growP = 'min(max(((t-1.000)-0)/0.5,0),1)';
      // The preparation turned around: RGBA, shifted, then
      // the animated scale — no format after it (the
      // measured freeze), its width floored at 2.
      expect(
        graph,
        contains('[1:v]format=rgba,'
            'setpts=PTS-STARTPTS+1.000/TB,'
            "scale=w='max(2,360*(if(lt((t-1.000),0.5),"
            '0.3+0.7*(1+2.70158*pow($growP-1,3)'
            '+1.70158*pow($growP-1,2)),1)))'
            "':h=-2:eval=frame[ovlimg]"),
      );
      // The centre never moves on a grow: both axes are the
      // static centre spelling, read against the per-frame
      // w/h — so the patch grows AROUND its centre.
      expect(
        graph,
        contains('[ovlimg]overlay=x=0.5*W-w/2:y=0.5*H-h/2'
            ":enable='between(t,1.000,3.000)'"),
      );
    });

    test('a move under Multiply: the canvas placement '
        'carries the same path expressions', () {
      final graph = graphOf(builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: videoOverlay(
          blend: OverlayBlend.multiply,
          motion: slideIn(),
        ),
      ));
      // The preparation is the blend road's own (unfaded,
      // plain-order — the slide's size never changes).
      expect(
        graph,
        contains('[1:v]scale=360:-2,format=rgba,'
            'setpts=PTS-STARTPTS+1.000/TB[ovlimg]'),
      );
      // The canvas placement: the very expressions the
      // plain path pins above — a moved overlay under a
      // blend travels the identical path.
      expect(
        graph,
        contains("[ovlback][ovlimg]overlay=x='$slideX*W-w/2'"
            ':y=0.88*H-h/2'
            ":enable='between(t,1.000,3.000)'[ovlcanvas]"),
      );
      // And the rest of the blend span stands as pinned in
      // the wave-49 tests: the masked composite still lands
      // at 0,0 over the whole frame.
      expect(graph, contains('blend=all_mode=multiply'));
      expect(
        graph,
        contains('[ovlcomp][ovlblendeda]overlay=x=0:y=0'),
      );
    });
  });
}
