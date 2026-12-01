// brand_builder_test.dart — the My Brand wave in the command
// builders: the logo overlay's input and filter steps (each
// corner, the size scaling, the opacity mixer only below solid),
// the logo's place AFTER the sticker stage, the draft following
// the same road, and the background's brand colour reaching the
// pad in both builders. A build with no logo must contain no
// trace of one — the pre-wave args are pinned by the existing
// builder tests, which stay green beside these.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/photo_command_builder.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/logo_settings.dart';
import 'package:editor/models/photo_edit.dart';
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
  String graphOf(List<String> args) => args[args.indexOf('-filter_complex') + 1];

  group('the logo overlay', () {
    test('adds a looped image input after the clip inputs', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        logo: const LogoOverlay(
          filePath: '/brand/logo.png',
          position: LogoPosition.bottomRight,
          sizePercent: 25,
          opacity: 100,
        ),
      );
      // The logo input rides after the one clip input, looped
      // for the project's whole 4 seconds.
      final at = args.indexOf('/brand/logo.png');
      expect(at, greaterThan(0));
      expect(args.sublist(at - 5, at + 1), [
        '-loop',
        '1',
        '-t',
        '4.000',
        '-i',
        '/brand/logo.png',
      ]);
      // Scaled to 25% of the 720-wide canvas = 180 px wide, and
      // NO opacity mixer at full solidity.
      final graph = graphOf(args);
      expect(graph, contains('scale=180:-2,format=rgba'));
      expect(graph, isNot(contains('colorchannelmixer')));
      // Bottom right, with the 3% margin on both axes.
      expect(
        graph,
        contains('overlay=x=W-w-W*0.03:y=H-h-H*0.03'),
      );
    });

    test('each corner lands at its own overlay spot', () {
      // The expected overlay expressions, one per corner.
      const expected = {
        LogoPosition.topLeft: 'overlay=x=W*0.03:y=H*0.03',
        LogoPosition.topRight: 'overlay=x=W-w-W*0.03:y=H*0.03',
        LogoPosition.bottomLeft: 'overlay=x=W*0.03:y=H-h-H*0.03',
        LogoPosition.bottomRight:
            'overlay=x=W-w-W*0.03:y=H-h-H*0.03',
      };
      for (final entry in expected.entries) {
        final args = builder.build(
          project: oneClipProject(),
          outputPath: '/out/final.mp4',
          logo: LogoOverlay(
            filePath: '/brand/logo.png',
            position: entry.key,
            sizePercent: 15,
            opacity: 100,
          ),
        );
        expect(graphOf(args), contains(entry.value),
            reason: 'corner: ${entry.key}');
      }
    });

    test('below solid, the opacity mixer joins the logo chain', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        logo: const LogoOverlay(
          filePath: '/brand/logo.png',
          position: LogoPosition.topLeft,
          sizePercent: 15,
          opacity: 50,
        ),
      );
      // Half-solid: the alpha is halved by the channel mixer.
      expect(
        graphOf(args),
        contains('format=rgba,colorchannelmixer=aa=0.5'),
      );
    });

    test('the logo draws AFTER the sticker', () {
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
      );
      final graph = graphOf(args);
      // The overlay chain draws the sticker first (its overlay
      // reads the joined picture) and the logo LAST: the logo's
      // overlay statement comes after the sticker's, and it is
      // the step that produces the final [vout] picture.
      final stickerAt = graph.indexOf('[1:v]overlay');
      final logoAt = graph.indexOf('[logoimg]overlay');
      expect(stickerAt, greaterThanOrEqualTo(0));
      expect(logoAt, greaterThan(stickerAt));
      expect(graph, contains('[logoimg]overlay=x=W-w-W*0.03:'
          'y=H-h-H*0.03:shortest=1[vout]'));
    });

    test('the draft carries the logo, scaled to the draft frame', () {
      final args = builder.buildDraft(
        project: oneClipProject(),
        outputPath: '/out/draft.mp4',
        logo: const LogoOverlay(
          filePath: '/brand/logo.png',
          position: LogoPosition.bottomRight,
          sizePercent: 25,
          opacity: 100,
        ),
      );
      // The draft frame is 360 wide: 25% of it is 90 px.
      expect(graphOf(args), contains('scale=90:-2,format=rgba'));
      expect(args, contains('/brand/logo.png'));
    });

    test('no logo: no input, no step, nothing', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
      );
      expect(args.join(' '), isNot(contains('logo')));
      expect(graphOf(args), isNot(contains('logoimg')));
    });
  });

  group('the background brand colour', () {
    test('the video builder pads with the custom colour', () {
      // A landscape clip on the portrait canvas, colour fill
      // with a brand colour chosen.
      final project = oneClipProject().copyWith(
        background: const BackgroundSettings(
          fill: BackgroundFill.colour,
          customArgb: 0xFF33691E,
        ),
      );
      final args = builder.build(project: project, outputPath: '/o.mp4');
      expect(graphOf(args), contains('color=0x33691E'));
    });

    test('the photo builder pads with the custom colour', () {
      // A 640x480 photo on the 9:16 canvas, colour fill with a
      // brand colour chosen.
      const edit = PhotoEdit(
        sourcePath: '/photos/p.jpg',
        sourceWidth: 640,
        sourceHeight: 480,
        canvas: PhotoCanvas.portrait916,
        background: BackgroundSettings(
          fill: BackgroundFill.colour,
          customArgb: 0xFF33691E,
        ),
      );
      final args = const PhotoCommandBuilder().build(
        edit: edit,
        outputPath: '/out/p.png',
      );
      expect(args.join(' '), contains('color=0x33691E'));
    });
  });
}
