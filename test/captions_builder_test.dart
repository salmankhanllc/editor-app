// captions_builder_test.dart — the manual captions in the
// command builder (wave 32): each line's PNG becomes an input
// looped for the project's whole length, AFTER every other
// input, and one overlay step per line at the bottom of the
// frame with the line's own enable window — the captions
// chained LAST, over even the picture-in-picture overlay.
// Windows are pinned to the video (a straddling end pulled
// back, a line outside the video dropped), and captions off —
// null, an empty list, or a list whose lines all fall outside
// the video — leaves the arguments BYTE-IDENTICAL to a build
// from before captions existed. The draft, GIF and measure
// commands carry the captions too.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/overlay_settings.dart';
import 'package:editor/models/project.dart';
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

  // One caption PNG over the given window.
  CaptionOverlay caption(String path, double start, double end) =>
      CaptionOverlay(pngPath: path, startSeconds: start, endSeconds: end);

  group('captions off', () {
    test('null captions: byte-identical to the plain build', () {
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
      );
      final withNull = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captions: null,
      );
      expect(withNull, plain);
    });

    test('an empty caption list: byte-identical too', () {
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
      );
      final withEmpty = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captions: const [],
      );
      expect(withEmpty, plain);
    });

    test('lines entirely outside the video leave no trace', () {
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
      );
      // Starts past the 4-second end…
      final pastEnd = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captions: [caption('/cap/late.png', 5, 6)],
      );
      expect(pastEnd, plain);
      // …and a zero-length window at the very start.
      final zeroLength = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captions: [caption('/cap/zero.png', 0, 0)],
      );
      expect(zeroLength, plain);
    });
  });

  group('captions on', () {
    test('each line adds a looped input after the clip inputs, '
        'in order', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captions: [
          caption('/cap/a.png', 1, 3),
          caption('/cap/b.png', 2.5, 4),
        ],
      );
      // The first caption's input: looped for the project's
      // whole 4 seconds, right after the clip input.
      final atA = args.indexOf('/cap/a.png');
      expect(atA, greaterThan(args.indexOf('/videos/a.mp4')));
      expect(args.sublist(atA - 5, atA + 1), [
        '-loop',
        '1',
        '-t',
        '4.000',
        '-i',
        '/cap/a.png',
      ]);
      // The second caption's input follows the first's.
      final atB = args.indexOf('/cap/b.png');
      expect(atB, greaterThan(atA));
      expect(args.sublist(atB - 5, atB + 1), [
        '-loop',
        '1',
        '-t',
        '4.000',
        '-i',
        '/cap/b.png',
      ]);
    });

    test('one overlay step per line, bottom-centre, with the '
        "line's own window", () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captions: [
          caption('/cap/a.png', 1, 3),
          caption('/cap/b.png', 2.5, 4),
        ],
      );
      final graph = graphOf(args);
      // The first line: input 1 (the clip is input 0), drawn
      // from [vjoined], bottom-centre (the title's Bottom
      // placement), enabled only inside 1–3s, :shortest=1
      // like every PNG statement.
      expect(
        graph,
        contains('[vjoined][1:v]overlay=x=(W-w)/2:y=H-h-H*0.06'
            ":enable='between(t,1.000,3.000)':shortest=1"),
      );
      // The second line: input 2, chained after the first,
      // enabled inside 2.5–4s, and writing the final [vout].
      expect(
        graph,
        contains('[2:v]overlay=x=(W-w)/2:y=H-h-H*0.06'
            ":enable='between(t,2.500,4.000)':shortest=1[vout]"),
      );
    });

    test('a window straddling the end is pulled back to it', () {
      final graph = graphOf(builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captions: [caption('/cap/a.png', 3, 9)],
      ));
      expect(graph, contains("between(t,3.000,4.000)"));
    });

    test('topFraction (wave 80): the line top sits at the named '
        'fraction of the frame height', () {
      final graph = graphOf(builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captions: const [
          CaptionOverlay(
            pngPath: '/cap/a.png',
            startSeconds: 1,
            endSeconds: 3,
            topFraction: 0.17,
          ),
        ],
      ));
      // The top-pinned spelling replaces the standing
      // bottom placement: a Direct Clip's captions stand
      // just under its title. The window is unchanged.
      expect(
        graph,
        contains('[vjoined][1:v]overlay=x=(W-w)/2:y=\'0.17*H\''
            ":enable='between(t,1.000,3.000)':shortest=1"),
      );
    });

    test('the captions chain AFTER a media overlay', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: const MediaOverlay(
          filePath: '/media/ov.mp4',
          isImage: false,
          position: OverlayPosition.bottomRight,
          sizePercent: 50,
          opacity: 100,
          startSeconds: 0,
          durationSeconds: 4,
        ),
        captions: [caption('/cap/a.png', 1, 3)],
      );
      // Input order: clip 0, overlay 1, caption 2.
      expect(args.indexOf('/cap/a.png'),
          greaterThan(args.indexOf('/media/ov.mp4')));
      final graph = graphOf(args);
      // The caption step reads input 2…
      expect(graph, contains('[2:v]overlay=x=(W-w)/2'));
      // …and it runs after the overlay's own step (the overlay
      // statement's [ovlimg] label appears earlier in the
      // graph than the caption's window).
      expect(
        graph.indexOf('[ovlimg]overlay'),
        lessThan(graph.indexOf('between(t,1.000,3.000)')),
      );
    });
  });

  group('the derived commands carry the captions', () {
    test('the draft', () {
      final args = builder.buildDraft(
        project: oneClipProject(),
        outputPath: '/out/draft.mp4',
        captions: [caption('/cap/a.png', 1, 3)],
      );
      expect(args, contains('/cap/a.png'));
      expect(graphOf(args), contains("between(t,1.000,3.000)"));
    });

    test('the GIF', () {
      final args = builder.buildGif(
        project: oneClipProject(),
        outputPath: '/out/final.gif',
        captions: [caption('/cap/a.png', 1, 3)],
      );
      expect(args, contains('/cap/a.png'));
      expect(graphOf(args), contains("between(t,1.000,3.000)"));
    });

    test('the sound measure', () {
      final args = builder.buildAudioMeasure(
        project: oneClipProject(),
        outputPath: '/out/measure.wav',
        captions: [caption('/cap/a.png', 1, 3)],
      );
      // The caption input rides into the measured graph (its
      // picture is sunk like the rest).
      expect(args, contains('/cap/a.png'));
      expect(graphOf(args), contains("between(t,1.000,3.000)"));
    });
  });
}
