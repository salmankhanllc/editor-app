// caption_strip_builder_test.dart — the pre-rendered
// caption strip in the command builder (wave 83): ONE
// animated PNG input in the caption PNGs' slot (capped
// at the project's length, never looped) and ONE
// overlay step in the captions' place, last in the
// chain, with no enable window — the strip's own frames
// carry the timing. The strip and the per-line caption
// list are two spellings of the same words: naming both
// is refused. A build with no strip is untouched (the
// standing captions_builder_test pins those arguments
// byte for byte).

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/overlay_settings.dart';
import 'package:editor/models/placed_sound.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final builder = FfmpegCommandBuilder();

  // One 4-second clip on the 720x1280 portrait canvas
  // (the captions builder test's project).
  Project oneClipProject({List<PlacedSound> sounds = const []}) {
    return Project(
      canvas: CanvasPreset.portrait916,
      quality: ExportQuality.p720,
      sounds: sounds,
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

  // How many inputs stand before [path] in the command
  // (its input index).
  int inputIndexOf(List<String> args, String path) {
    var index = -1;
    for (var i = 0; i + 1 < args.length; i++) {
      if (args[i] == '-i') {
        index++;
        if (args[i + 1] == path) return index;
      }
    }
    return -1;
  }

  group('the strip input', () {
    test('one input in the captions slot, capped at the '
        'project length, never looped', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captionStrip: const CaptionStripOverlay(
          filePath: '/cap/strip.apng',
        ),
      );
      // The strip is input 1, right after the clip: read
      // for the project's whole 4 seconds, with NO -loop
      // before it (the per-line PNGs are looped; the
      // strip must never start its words over).
      final at = args.indexOf('/cap/strip.apng');
      expect(at, greaterThan(args.indexOf('/videos/a.mp4')));
      expect(args.sublist(at - 3, at + 1), [
        '-t',
        '4.000',
        '-i',
        '/cap/strip.apng',
      ]);
      expect(args, isNot(contains('-loop')));
      expect(inputIndexOf(args, '/cap/strip.apng'), 1);
    });

    test('the strip replaces however many lines the list '
        'would have occupied', () {
      // The same project with three caption lines: the
      // sound after them is input 4. With the strip it
      // is input 2 — the whole point of the spelling.
      const sound = PlacedSound(
        id: 's1',
        path: '/sfx/pop.wav',
        name: 'Pop',
        at: Duration(seconds: 1),
        duration: Duration(seconds: 1),
      );
      final withLines = builder.build(
        project: oneClipProject(sounds: const [sound]),
        outputPath: '/out/final.mp4',
        captions: const [
          CaptionOverlay(
            pngPath: '/cap/a.png',
            startSeconds: 0,
            endSeconds: 2,
          ),
          CaptionOverlay(
            pngPath: '/cap/b.png',
            startSeconds: 2,
            endSeconds: 3,
          ),
          CaptionOverlay(
            pngPath: '/cap/c.png',
            startSeconds: 3,
            endSeconds: 4,
          ),
        ],
      );
      expect(inputIndexOf(withLines, '/sfx/pop.wav'), 4);
      expect(graphOf(withLines), contains('[4:a]aresample=48000'));

      final withStrip = builder.build(
        project: oneClipProject(sounds: const [sound]),
        outputPath: '/out/final.mp4',
        captionStrip: const CaptionStripOverlay(
          filePath: '/cap/strip.apng',
        ),
      );
      expect(inputIndexOf(withStrip, '/cap/strip.apng'), 1);
      expect(inputIndexOf(withStrip, '/sfx/pop.wav'), 2);
      expect(graphOf(withStrip), contains('[2:a]aresample=48000'));
    });
  });

  group('the strip step', () {
    test('one overlay step, bottom-centre, no enable '
        'window, shortest like every PNG statement', () {
      final graph = graphOf(builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captionStrip: const CaptionStripOverlay(
          filePath: '/cap/strip.apng',
        ),
      ));
      // The one step: input 1 over the joined video,
      // the captions' standing bottom placement, NO
      // between() — the strip's frames carry the timing.
      expect(
        graph,
        contains('[vjoined][1:v]overlay=x=(W-w)/2:y=H-h-H*0.06'
            ':shortest=1[vout]'),
      );
      expect(graph, isNot(contains('between(t')));
      // And it is the ONLY overlay step: one 'overlay='
      // in the whole graph.
      expect('overlay='.allMatches(graph).length, 1);
    });

    test('topFraction: the band top sits at the named '
        'fraction of the frame height', () {
      final graph = graphOf(builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captionStrip: const CaptionStripOverlay(
          filePath: '/cap/strip.apng',
          topFraction: 0.17,
        ),
      ));
      expect(
        graph,
        contains("[vjoined][1:v]overlay=x=(W-w)/2:y='0.17*H'"
            ':shortest=1[vout]'),
      );
    });

    test('the strip chains AFTER a media overlay, in the '
        'captions place', () {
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
        captionStrip: const CaptionStripOverlay(
          filePath: '/cap/strip.apng',
          topFraction: 0.17,
        ),
      );
      // Input order: clip 0, overlay 1, strip 2.
      expect(inputIndexOf(args, '/cap/strip.apng'), 2);
      final graph = graphOf(args);
      // The strip step reads input 2…
      expect(graph, contains("[2:v]overlay=x=(W-w)/2:y='0.17*H'"));
      // …and runs after the overlay's own step.
      expect(
        graph.indexOf('[ovlimg]overlay'),
        lessThan(graph.indexOf("[2:v]overlay")),
      );
    });
  });

  group('the two spellings', () {
    test('strip and caption lines together are refused', () {
      expect(
        () => builder.build(
          project: oneClipProject(),
          outputPath: '/out/final.mp4',
          captions: const [
            CaptionOverlay(
              pngPath: '/cap/a.png',
              startSeconds: 0,
              endSeconds: 2,
            ),
          ],
          captionStrip: const CaptionStripOverlay(
            filePath: '/cap/strip.apng',
          ),
        ),
        throwsArgumentError,
      );
    });

    test('an empty caption list beside a strip is not a '
        'second spelling', () {
      // The editor's habit of passing its (possibly
      // empty) list unconditionally must not trip the
      // refusal: only a list with lines in it counts.
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captions: const [],
        captionStrip: const CaptionStripOverlay(
          filePath: '/cap/strip.apng',
        ),
      );
      expect(args, contains('/cap/strip.apng'));
    });

    test('no strip: the build is the plain one, byte for '
        'byte', () {
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
      );
      final withNullStrip = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        captionStrip: null,
      );
      expect(withNullStrip, plain);
    });
  });
}
