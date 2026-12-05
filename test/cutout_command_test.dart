// cutout_command_test.dart — WAVE 73: Person Cutout's
// ffmpeg argument lists, pinned exactly: the frame
// extraction, the all-person mask, the still's reading
// copy, and the composites (alphamerge of the mask into
// the source's alpha, over the blurred scene / a flat
// colour / another photo). The graphs ARE the feature —
// a changed label or a dropped scale would silently
// change what lands on the timeline, so every list is
// asserted whole or by its exact graph string.

import 'package:editor/engine/cutout_command.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/cutout_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const builder = CutoutCommandBuilder();

  // The graph an argument list carries (the value after
  // -filter_complex).
  String graphOf(List<String> args) =>
      args[args.indexOf('-filter_complex') + 1];

  group('the all-person mask', () {
    test('is one white lavfi frame at the read size', () {
      expect(
        builder.buildWhiteMask(
          width: 720,
          height: 404,
          outputPath: '/w/white.png',
        ),
        [
          '-f', 'lavfi',
          '-i', 'color=c=white:size=720x404',
          '-frames:v', '1',
          '/w/white.png',
        ],
      );
    });
  });

  group('the frame extraction', () {
    test('windows the source, reads at the rate and read size', () {
      expect(
        builder.buildFrameExtraction(
          sourcePath: '/v/clip.mp4',
          windowStart: const Duration(seconds: 5),
          windowLength: const Duration(seconds: 20),
          frameRate: 10,
          readWidth: 720,
          readHeight: 404,
          framesPattern: '/w/f%04d.jpg',
        ),
        [
          '-ss', '5.000',
          '-i', '/v/clip.mp4',
          '-t', '20.000',
          '-an',
          '-vf', 'fps=10,scale=720:404',
          '-q:v', '3',
          '/w/f%04d.jpg',
        ],
      );
    });
  });

  group('the video composite', () {
    // The shared ask: a 1280x720 clip, its window at
    // 5s..25s, masks read at 10 fps.
    List<String> composite(CutoutSettings settings) =>
        builder.buildComposite(
          sourcePath: '/v/clip.mp4',
          windowStart: const Duration(seconds: 5),
          windowLength: const Duration(seconds: 20),
          maskPattern: '/w/m%04d.png',
          frameRate: 10,
          sourceWidth: 1280,
          sourceHeight: 720,
          settings: settings,
          outputPath: '/w/out.mp4',
        );

    test('blur: the scene split, blurred, the person over it', () {
      final args = composite(const CutoutSettings());
      // The graph: split for the blur branch (sigma 46 =
      // the Background fill's own for 1280 wide), the mask
      // scaled to the full frame and merged into the
      // alpha, the overlay on top.
      expect(
        graphOf(args),
        '[0:v]split=2[va][vb];'
        '[va]format=rgba[fgmain];'
        '[vb]gblur=sigma=46,setsar=1[bg];'
        '[1:v]scale=1280:720,format=gray[mask];'
        '[fgmain][mask]alphamerge[fg];'
        '[bg][fg]overlay=0:0:shortest=1,format=yuv420p,setsar=1[outv]',
      );
      // The whole list around the graph.
      expect(args, [
        '-ss', '5.000',
        '-i', '/v/clip.mp4',
        '-framerate', '10',
        '-i', '/w/m%04d.png',
        '-filter_complex', graphOf(args),
        '-map', '[outv]',
        '-map', '0:a?',
        '-c:v', 'libx264',
        '-preset', 'veryfast',
        '-crf', '18',
        '-c:a', 'aac',
        '-b:a', '160k',
        '-t', '20.000',
        '-movflags', '+faststart',
        '/w/out.mp4',
      ]);
    });

    test('colour: a generated flat background in the swatch colour',
        () {
      final args = composite(const CutoutSettings(
        kind: CutoutBackgroundKind.colour,
        colour: BackgroundColour.blue,
      ));
      expect(
        graphOf(args),
        '[0:v]format=rgba[fgmain];'
        '[1:v]scale=1280:720,format=gray[mask];'
        '[fgmain][mask]alphamerge[fg];'
        'color=c=0x1E88E5:size=1280x720[bg];'
        '[bg][fg]overlay=0:0:shortest=1,format=yuv420p,setsar=1[outv]',
      );
      // No third input for a generated background.
      expect(args.where((a) => a == '-i').length, 2);
    });

    test('image: the picked photo looped and covering the frame',
        () {
      final args = composite(const CutoutSettings(
        kind: CutoutBackgroundKind.image,
        imagePath: '/photos/bg.jpg',
      ));
      expect(
        graphOf(args),
        '[0:v]format=rgba[fgmain];'
        '[1:v]scale=1280:720,format=gray[mask];'
        '[fgmain][mask]alphamerge[fg];'
        '[2:v]scale=1280:720:force_original_aspect_ratio=increase,'
        'crop=1280:720,setsar=1[bg];'
        '[bg][fg]overlay=0:0:shortest=1,format=yuv420p,setsar=1[outv]',
      );
      // The photo is the third input, looped as a still.
      final loopAt = args.indexOf('-loop');
      expect(args[loopAt + 1], '1');
      expect(args[loopAt + 2], '-i');
      expect(args[loopAt + 3], '/photos/bg.jpg');
    });
  });

  group('the still reading copy', () {
    test('scales the photo to the read size as one JPEG', () {
      expect(
        builder.buildStillReadCopy(
          photoPath: '/p/photo.jpg',
          readWidth: 720,
          readHeight: 404,
          outputPath: '/w/read.jpg',
        ),
        [
          '-i', '/p/photo.jpg',
          '-vf', 'scale=720:404',
          '-frames:v', '1',
          '-q:v', '3',
          '/w/read.jpg',
        ],
      );
    });
  });

  group('the still composite', () {
    // The shared ask: a 1280x720 photo and its mask.
    List<String> still(CutoutSettings settings) =>
        builder.buildStillComposite(
          photoPath: '/p/photo.jpg',
          maskPath: '/w/mask.png',
          width: 1280,
          height: 720,
          settings: settings,
          outputPath: '/w/out.png',
        );

    test('colour: the person over the flat swatch colour', () {
      final args = still(const CutoutSettings(
        kind: CutoutBackgroundKind.colour,
        colour: BackgroundColour.red,
      ));
      expect(args, [
        '-i', '/p/photo.jpg',
        '-i', '/w/mask.png',
        '-filter_complex',
        '[0:v]format=rgba[fgmain];'
            '[1:v]scale=1280:720,format=gray[mask];'
            '[fgmain][mask]alphamerge[fg];'
            'color=c=0xE53935:size=1280x720[bg];'
            '[bg][fg]overlay=0:0,format=rgb24,setsar=1[outv]',
        '-map', '[outv]',
        '-frames:v', '1',
        '/w/out.png',
      ]);
    });

    test('blur: the photo split and blurred behind the person', () {
      expect(
        graphOf(still(const CutoutSettings())),
        '[0:v]split=2[va][vb];'
        '[va]format=rgba[fgmain];'
        '[vb]gblur=sigma=46,setsar=1[bg];'
        '[1:v]scale=1280:720,format=gray[mask];'
        '[fgmain][mask]alphamerge[fg];'
        '[bg][fg]overlay=0:0,format=rgb24,setsar=1[outv]',
      );
    });

    test('image: the other photo covering the frame, no loop', () {
      final args = still(const CutoutSettings(
        kind: CutoutBackgroundKind.image,
        imagePath: '/photos/bg.jpg',
      ));
      expect(
        graphOf(args),
        '[0:v]format=rgba[fgmain];'
        '[1:v]scale=1280:720,format=gray[mask];'
        '[fgmain][mask]alphamerge[fg];'
        '[2:v]scale=1280:720:force_original_aspect_ratio=increase,'
        'crop=1280:720,setsar=1[bg];'
        '[bg][fg]overlay=0:0,format=rgb24,setsar=1[outv]',
      );
      // A still needs no loop: the photo is read once.
      expect(args.contains('-loop'), isFalse);
      expect(args.where((a) => a == '-i').length, 3);
    });
  });
}
