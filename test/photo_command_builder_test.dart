// photo_command_builder_test.dart — unit tests for the photo
// export command builder (lib/engine/photo_command_builder.dart):
// pure Dart, no ffmpeg run. They pin the graph shapes the real
// export depends on: the neutral re-encode, the filter chain, the
// intensity blend, the turns/flip, the canvas crop numbers (from
// photoOutputSize), and the overlay input bookkeeping for
// title/sticker — alone, together, and absent.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/photo_command_builder.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const builder = PhotoCommandBuilder();

  // The filter graph of a built command.
  String graphOf(List<String> args) =>
      args[args.indexOf('-filter_complex') + 1];

  group('photoOutputSize', () {
    // A 4000x3000 landscape photo to crop from.
    PhotoEdit landscape(PhotoCanvas canvas) => PhotoEdit(
          sourcePath: '/p.jpg',
          sourceWidth: 4000,
          sourceHeight: 3000,
          canvas: canvas,
        );

    test('original keeps the photo size', () {
      expect(
        photoOutputSize(landscape(PhotoCanvas.original)),
        (width: 4000, height: 3000),
      );
    });

    test('original even-guards an odd size', () {
      // 641x481: one pixel off each odd edge, nothing more.
      const edit = PhotoEdit(
        sourcePath: '/p.jpg',
        sourceWidth: 641,
        sourceHeight: 481,
      );
      expect(photoOutputSize(edit), (width: 640, height: 480));
    });

    test('square crops the width of a landscape photo', () {
      // 4000x3000 → the height binds: 3000x3000.
      expect(
        photoOutputSize(landscape(PhotoCanvas.square11)),
        (width: 3000, height: 3000),
      );
    });

    test('4:5 crops to 2400x3000', () {
      expect(
        photoOutputSize(landscape(PhotoCanvas.portrait45)),
        (width: 2400, height: 3000),
      );
    });

    test('9:16 crops to an even 1686x3000', () {
      // 3000 * 9 / 16 = 1687.5 → 1687, made even → 1686.
      expect(
        photoOutputSize(landscape(PhotoCanvas.portrait916)),
        (width: 1686, height: 3000),
      );
    });

    test('16:9 crops the height of a landscape photo', () {
      // 4000x3000 → the width binds: 4000x2250.
      expect(
        photoOutputSize(landscape(PhotoCanvas.landscape169)),
        (width: 4000, height: 2250),
      );
    });

    test('quarter turns swap the size before cropping', () {
      // Turned once, the 4000x3000 stands 3000x4000; square then
      // crops the height: 3000x3000.
      const edit = PhotoEdit(
        sourcePath: '/p.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        canvas: PhotoCanvas.square11,
        quarterTurns: 1,
      );
      expect(photoOrientedSize(edit), (width: 3000, height: 4000));
      expect(photoOutputSize(edit), (width: 3000, height: 3000));
    });

    test('an unknown size stays unknown', () {
      // No size read (0): nothing computed, nothing guessed.
      const edit = PhotoEdit(
        sourcePath: '/p.jpg',
        canvas: PhotoCanvas.square11,
      );
      expect(photoOutputSize(edit), (width: 0, height: 0));
    });
  });

  group('build: the base graph', () {
    test('a neutral edit is a plain re-encode through the graph', () {
      // No look, no shape, no turns: the 'null' chain, the format
      // step, one frame out as a quality JPEG — and no overlay.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
      );
      final args = builder.build(edit: edit, outputPath: '/tmp/out.jpg');
      expect(args.first, '-y');
      expect(args[1], '-i');
      expect(args[2], '/photos/a.jpg');
      expect(
        graphOf(args),
        '[0:v]null[base];[base]format=yuvj420p[vout]',
      );
      expect(args.sublist(args.length - 7, args.length - 1),
          ['-map', '[vout]', '-frames:v', '1', '-q:v', '2']);
      expect(args.last, '/tmp/out.jpg');
      expect(graphOf(args).contains('overlay'), isFalse);
    });

    test('a full-intensity preset appends its chain', () {
      // Vivid at full strength: the preset chain in the base.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        filter: FilterSettings(preset: VideoFilterPreset.vivid),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph,
          '[0:v]eq=contrast=1.15:saturation=1.45[base];'
          '[base]format=yuvj420p[vout]');
    });

    test('adjustments alone append the adjust chain', () {
      // No preset, brightness moved: the eq of the sliders only.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        filter: FilterSettings(brightness: 0.1),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph,
          '[0:v]eq=brightness=0.1:contrast=1:saturation=1[base];'
          '[base]format=yuvj420p[vout]');
    });

    test('below full intensity the preset is blended', () {
      // Vivid at half strength: the video builder's composition —
      // split, grade one branch, blend at the intensity.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        filter: FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: 0.5,
        ),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph,
          '[0:v]split=2[porig][pgrd];'
          '[pgrd]eq=contrast=1.15:saturation=1.45[pprs];'
          '[pprs][porig]blend=all_mode=normal:all_opacity=0.5[base];'
          '[base]format=yuvj420p[vout]');
    });

    test('the blend applies adjustments after it', () {
      // Half-strength vivid + warmth: the colorbalance rides
      // after the blend, in full.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        filter: FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: 0.5,
          warmth: 50,
        ),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        contains(
          'blend=all_mode=normal:all_opacity=0.5,'
          'colorbalance=rs=0.25:bs=-0.25[base]',
        ),
      );
    });

    test('quarter turns and flip lead the chain', () {
      // One turn right: transpose=1. Two: two transposes. Three:
      // transpose=2. The flip follows the turns.
      String graphFor(int turns, {bool flip = false}) => graphOf(
            builder.build(
              edit: PhotoEdit(
                sourcePath: '/photos/a.jpg',
                sourceWidth: 4000,
                sourceHeight: 3000,
                quarterTurns: turns,
                flipH: flip,
              ),
              outputPath: '/tmp/out.jpg',
            ),
          );
      expect(graphFor(1), startsWith('[0:v]transpose=1[base]'));
      expect(
        graphFor(2),
        startsWith('[0:v]transpose=1,transpose=1[base]'),
      );
      expect(graphFor(3), startsWith('[0:v]transpose=2[base]'));
      expect(
        graphFor(1, flip: true),
        startsWith('[0:v]transpose=1,hflip[base]'),
      );
      expect(graphFor(0, flip: true), startsWith('[0:v]hflip[base]'));
    });

    test('the canvas crop carries the exact centred numbers', () {
      // 4000x3000 into 4:5: crop 2400x3000 at x=800, y=0.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        canvas: PhotoCanvas.portrait45,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph, startsWith('[0:v]crop=2400:3000:800:0[base]'));
    });

    test('a photo already at its canvas size gets no crop', () {
      // 3000x3000 asked for square: nothing to crop.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 3000,
        sourceHeight: 3000,
        canvas: PhotoCanvas.square11,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph, startsWith('[0:v]null[base]'));
    });

    test('an unknown size gets no crop, whatever the canvas', () {
      // Size 0 (an old save): the shape cannot be computed, so
      // the export keeps the photo's own shape rather than guess.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        canvas: PhotoCanvas.square11,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph.contains('crop'), isFalse);
    });
  });

  group('build: overlays', () {
    // A plain edit to lay overlays over.
    const edit = PhotoEdit(
      sourcePath: '/photos/a.jpg',
      sourceWidth: 4000,
      sourceHeight: 3000,
    );

    test('title only: input 1, overlaid on the base', () {
      final args = builder.build(
        edit: edit,
        outputPath: '/tmp/out.jpg',
        title: const TitleOverlay(
          pngPath: '/tmp/title.png',
          position: TitlePosition.bottom,
          timing: TitleTiming.wholeVideo,
        ),
      );
      // The PNG is the second input.
      expect(args[3], '-i');
      expect(args[4], '/tmp/title.png');
      // Bottom placement: the H-h-6% expression, into [vpre].
      expect(
        graphOf(args),
        '[0:v]null[base];'
        '[base][1:v]overlay=x=(W-w)/2:y=H-h-H*0.06[vpre];'
        '[vpre]format=yuvj420p[vout]',
      );
    });

    test('sticker only: input 1 as well', () {
      final args = builder.build(
        edit: edit,
        outputPath: '/tmp/out.jpg',
        sticker: const StickerOverlay(
          pngPath: '/tmp/sticker.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
        ),
      );
      // With no title, the sticker PNG takes input 1.
      expect(args[4], '/tmp/sticker.png');
      expect(
        graphOf(args),
        '[0:v]null[base];'
        '[base][1:v]overlay=x=(W-w)/2:y=H*0.06[vpre];'
        '[vpre]format=yuvj420p[vout]',
      );
    });

    test('title and sticker chain in order, inputs 1 and 2', () {
      final args = builder.build(
        edit: edit,
        outputPath: '/tmp/out.jpg',
        title: const TitleOverlay(
          pngPath: '/tmp/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
        ),
        sticker: const StickerOverlay(
          pngPath: '/tmp/sticker.png',
          position: TitlePosition.center,
          timing: TitleTiming.wholeVideo,
        ),
      );
      // Inputs in order: photo, title, sticker.
      expect(args[2], '/photos/a.jpg');
      expect(args[4], '/tmp/title.png');
      expect(args[6], '/tmp/sticker.png');
      // The title lands first ([vov0]), the sticker over it.
      expect(
        graphOf(args),
        '[0:v]null[base];'
        '[base][1:v]overlay=x=(W-w)/2:y=H*0.06[vov0];'
        '[vov0][2:v]overlay=x=(W-w)/2:y=(H-h)/2[vpre];'
        '[vpre]format=yuvj420p[vout]',
      );
    });
  });

  group('buildPreview', () {
    test('the preview is the base chain plus a scale-down', () {
      // Vivid + square crop, previewed: the same crop and chain
      // as the export, then scale to at most 720 wide.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        canvas: PhotoCanvas.square11,
        filter: FilterSettings(preset: VideoFilterPreset.vivid),
      );
      final args = builder.buildPreview(
        edit: edit,
        outputPath: '/tmp/preview.jpg',
      );
      expect(
        graphOf(args),
        '[0:v]crop=3000:3000:500:0,eq=contrast=1.15:saturation=1.45'
        '[base];'
        "[base]scale=w='min(720,iw)':h=-2[pscaled];"
        '[pscaled]format=yuvj420p[vout]',
      );
      // One frame out, at preview quality.
      expect(args.sublist(args.length - 7, args.length - 1),
          ['-map', '[vout]', '-frames:v', '1', '-q:v', '4']);
      expect(args.last, '/tmp/preview.jpg');
    });

    test('the preview never upscales a small photo', () {
      // The scale expression caps at the input width (min).
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 320,
        sourceHeight: 240,
      );
      final graph = graphOf(
        builder.buildPreview(edit: edit, outputPath: '/tmp/p.jpg'),
      );
      expect(graph, contains("scale=w='min(720,iw)':h=-2"));
    });
  });
}
