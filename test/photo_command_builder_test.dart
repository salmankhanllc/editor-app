// photo_command_builder_test.dart — unit tests for the photo
// export command builder (lib/engine/photo_command_builder.dart):
// pure Dart, no ffmpeg run. They pin the graph shapes the real
// export depends on: the neutral re-encode, the filter chain, the
// intensity blend, the turns/flip, the canvas crop numbers (from
// photoOutputSize), and the overlay input bookkeeping for
// title/sticker — alone, together, and absent.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/photo_command_builder.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/double_exposure.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/photo_colour.dart';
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

  group('build: background fill', () {
    // A 4000x3000 landscape photo shaped to 4:5 (2400x3000 out).
    PhotoEdit shaped(BackgroundSettings background) => PhotoEdit(
          sourcePath: '/photos/a.jpg',
          sourceWidth: 4000,
          sourceHeight: 3000,
          canvas: PhotoCanvas.portrait45,
          background: background,
        );

    test('colour fill fits the whole photo and pads the leftover',
        () {
      final graph = graphOf(builder.build(
        edit: shaped(const BackgroundSettings(
          fill: BackgroundFill.colour,
          colour: BackgroundColour.blue,
        )),
        outputPath: '/tmp/out.jpg',
      ));
      // Fit-inside + pad in the swatch's colour — and NO crop.
      expect(
        graph,
        '[0:v]scale=2400:3000:force_original_aspect_ratio=decrease'
        ',pad=2400:3000:(ow-iw)/2:(oh-ih)/2:color=0x1E88E5[base];'
        '[base]format=yuvj420p[vout]',
      );
      expect(graph, isNot(contains('crop=')));
    });

    test('blur fill composes cover-blur behind and fit-sharp in front',
        () {
      final graph = graphOf(builder.build(
        edit: shaped(
          const BackgroundSettings(fill: BackgroundFill.blur),
        ),
        outputPath: '/tmp/out.jpg',
      ));
      // Split, cover branch (sigma 86 at 2400 wide), fit branch,
      // centred overlay — then the format step, as always.
      expect(
        graph,
        '[0:v]split=2[pbg][pfg];'
        '[pbg]scale=2400:3000:force_original_aspect_ratio=increase'
        ',crop=2400:3000,gblur=sigma=86[pbgf];'
        '[pfg]scale=2400:3000:force_original_aspect_ratio=decrease'
        '[pfgf];'
        '[pbgf][pfgf]overlay=(W-w)/2:(H-h)/2[base];'
        '[base]format=yuvj420p[vout]',
      );
    });

    test('blur fill runs the turns before the split', () {
      // Turned once, the 4000x3000 stands 3000x4000; square then
      // finishes at 3000x3000 (sigma 107 at 3000 wide).
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        canvas: PhotoCanvas.square11,
        quarterTurns: 1,
        background: BackgroundSettings(fill: BackgroundFill.blur),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        startsWith(
          '[0:v]transpose=1,split=2[pbg][pfg];'
          '[pbg]scale=3000:3000:force_original_aspect_ratio=increase'
          ',crop=3000:3000,gblur=sigma=107[pbgf];',
        ),
      );
    });

    test('blur fill composes with the intensity blend after it', () {
      // Half-strength vivid over a blur fill: the blend's split
      // continues from the composed frame.
      final edit = shaped(
        const BackgroundSettings(fill: BackgroundFill.blur),
      ).copyWith(
        filter: const FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: 0.5,
        ),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        contains(
          '[pbgf][pfgf]overlay=(W-w)/2:(H-h)/2,split=2[porig][pgrd];'
          '[pgrd]eq=contrast=1.15:saturation=1.45[pprs];'
          '[pprs][porig]blend=all_mode=normal:all_opacity=0.5[base]',
        ),
      );
    });

    test('colour fill applies the look after the pad', () {
      // A full-strength preset rides after the pad, in one chain.
      final edit = shaped(const BackgroundSettings(
        fill: BackgroundFill.colour,
        colour: BackgroundColour.blue,
      )).copyWith(
        filter: const FilterSettings(preset: VideoFilterPreset.vivid),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        contains(
          ':color=0x1E88E5,eq=contrast=1.15:saturation=1.45[base]',
        ),
      );
    });

    test('the black default keeps the crop chain byte-identical', () {
      // The same edit with the default background: the crop graph
      // this builder has always produced.
      final graph = graphOf(builder.build(
        edit: shaped(const BackgroundSettings()),
        outputPath: '/tmp/out.jpg',
      ));
      expect(graph, startsWith('[0:v]crop=2400:3000:800:0[base]'));
      expect(graph, isNot(contains('gblur')));
      expect(graph, isNot(contains('pad=')));
    });

    test('Original canvas ignores the fill — there is no leftover',
        () {
      // Blur chosen but the canvas is the photo's own shape: the
      // legacy neutral chain, untouched.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        background: BackgroundSettings(fill: BackgroundFill.blur),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph, '[0:v]null[base];[base]format=yuvj420p[vout]');
    });

    test('an unknown size gets no fill, whatever the choice', () {
      // Size 0 (an old save): no shape can be computed, so no
      // fill is composed either.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        canvas: PhotoCanvas.square11,
        background: BackgroundSettings(fill: BackgroundFill.blur),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph, isNot(contains('gblur')));
      expect(graph, isNot(contains('split')));
    });

    test('a photo already at its canvas size gets no fill', () {
      // 3000x3000 asked for square with blur chosen: nothing
      // differs, so nothing is composed.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 3000,
        sourceHeight: 3000,
        canvas: PhotoCanvas.square11,
        background: BackgroundSettings(fill: BackgroundFill.blur),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph, startsWith('[0:v]null[base]'));
    });

    test('the preview carries the same fill as the export', () {
      // buildPreview shares the base statements: the blur
      // composition, then the scale-down.
      final graph = graphOf(builder.buildPreview(
        edit: shaped(
          const BackgroundSettings(fill: BackgroundFill.blur),
        ),
        outputPath: '/tmp/p.jpg',
      ));
      expect(graph, contains('gblur=sigma=86'));
      expect(graph, contains("[base]scale=w='min(720,iw)':h=-2[pscaled]"));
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

  group('build: the fix shelf (wave 18)', () {
    // The stills' fix at full dose with auto light: spatial-only
    // denoise, then the plain normalize.
    const stillsFix = FixSettings(denoise: 100, autoLight: true);
    const stillsChain = 'hqdn3d=25:18.75:0:0,normalize';

    test('no fix: the graph is the legacy graph, stage-free', () {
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
      expect(graph, isNot(contains('hqdn3d')));
      expect(graph, isNot(contains('normalize')));
    });

    test('the fix runs before the grade on the plain path', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        filter: FilterSettings(preset: VideoFilterPreset.vivid),
        fix: stillsFix,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]$stillsChain,eq=contrast=1.15:saturation=1.45[base];'
        '[base]format=yuvj420p[vout]',
      );
    });

    test('a fix with no look is the whole base chain', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        fix: stillsFix,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]$stillsChain[base];[base]format=yuvj420p[vout]',
      );
    });

    test('in the intensity blend the fix sits before the split', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        filter: FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: 0.5,
        ),
        fix: stillsFix,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]$stillsChain,split=2[porig][pgrd];'
        '[pgrd]eq=contrast=1.15:saturation=1.45[pprs];'
        '[pprs][porig]blend=all_mode=normal:all_opacity=0.5[base];'
        '[base]format=yuvj420p[vout]',
      );
    });

    test('on the blur fill the fix cleans the composed frame', () {
      // The blur path clears the pre chain (it fed the split), so
      // the fix is spliced after the overlay composition instead.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        canvas: PhotoCanvas.portrait45,
        background: BackgroundSettings(fill: BackgroundFill.blur),
        fix: stillsFix,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        contains(
          '[pbgf][pfgf]overlay=(W-w)/2:(H-h)/2,$stillsChain[base];'
          '[base]format=yuvj420p[vout]',
        ),
      );
    });

    test('the flicker flag never reaches a photo graph', () {
      // Even with the flag set on the edit's fix, a still exports
      // with no deflicker anywhere (a photo has no flicker).
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        fix: FixSettings(denoise: 100, fixFlicker: true),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph, contains('hqdn3d=25:18.75:0:0'));
      expect(graph, isNot(contains('deflicker')));
    });

    test('the preview carries the fix too', () {
      // The preview shares the base statements, so the fix the
      // user sees is the fix the export applies.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        fix: stillsFix,
      );
      final graph = graphOf(
        builder.buildPreview(edit: edit, outputPath: '/tmp/p.jpg'),
      );
      expect(graph, contains('[0:v]$stillsChain[base];'));
    });
  });

  group('build: the deep-colour shelf (wave 19)', () {
    // A shelf touching three stages: vibrance, one mix band and
    // the vignette — its chain in the model's own order.
    const shelf = PhotoColourSettings(
      vibrance: 100,
      mixReds: 50,
      vignette: 100,
    );
    const shelfChain =
        'vibrance=1,huesaturation=colors=r:saturation=0.5,'
        'vignette=angle=PI*0.333333';

    test('no colour: the graph is the legacy graph, stage-free', () {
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
      expect(graph, isNot(contains('vibrance')));
      expect(graph, isNot(contains('huesaturation')));
      expect(graph, isNot(contains('vignette')));
    });

    test('the colour runs after the grade on the plain path', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        filter: FilterSettings(preset: VideoFilterPreset.vivid),
        colour: shelf,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]eq=contrast=1.15:saturation=1.45,$shelfChain[base];'
        '[base]format=yuvj420p[vout]',
      );
    });

    test('a colour shelf with no look rides the null chain', () {
      // The neutral re-encode still passes through the graph, so
      // the shelf splices onto the 'null' filter.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        colour: shelf,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]null,$shelfChain[base];[base]format=yuvj420p[vout]',
      );
    });

    test('the colour runs after the blend in the intensity path', () {
      // Below full intensity the frame is composed by the blend;
      // the shelf lands on the COMPOSED frame, after the blend
      // and after the adjustments that follow it.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        filter: FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: 0.5,
        ),
        colour: shelf,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]split=2[porig][pgrd];'
        '[pgrd]eq=contrast=1.15:saturation=1.45[pprs];'
        '[pprs][porig]blend=all_mode=normal:all_opacity=0.5,'
        '$shelfChain[base];'
        '[base]format=yuvj420p[vout]',
      );
    });

    test('on the blur fill the colour finishes the composed frame', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        canvas: PhotoCanvas.portrait45,
        background: BackgroundSettings(fill: BackgroundFill.blur),
        colour: shelf,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        contains(
          '[pbgf][pfgf]overlay=(W-w)/2:(H-h)/2,$shelfChain[base];'
          '[base]format=yuvj420p[vout]',
        ),
      );
    });

    test('the colour runs after the fix as well as the grade', () {
      // The full order on one edit: fix (pre chain) → grade →
      // colour. The fix chain is the wave-18 stills chain.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        filter: FilterSettings(preset: VideoFilterPreset.vivid),
        fix: FixSettings(denoise: 100, autoLight: true),
        colour: shelf,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]hqdn3d=25:18.75:0:0,normalize,'
        'eq=contrast=1.15:saturation=1.45,$shelfChain[base];'
        '[base]format=yuvj420p[vout]',
      );
    });

    test('the preview carries the colour too', () {
      // The preview shares the base statements, so the colour
      // the user sees is the colour the export applies.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        colour: shelf,
      );
      final graph = graphOf(
        builder.buildPreview(edit: edit, outputPath: '/tmp/p.jpg'),
      );
      expect(graph, contains('[0:v]null,$shelfChain[base];'));
    });
  });

  // The wave-31 finishing pack: Straighten (a fine rotation at
  // the head of the base chain), Double Exposure (a second photo
  // blended over the finished base) and the save format (JPG as
  // always, or PNG). Unused features must leave the command
  // BYTE-IDENTICAL to the ones above — that is pinned here by
  // comparing whole argument lists, not by eyeballing.
  group('straighten', () {
    test('a 10° angle on a known size rotates, covers and crops', () {
      // 10° = 0.174533 rad; the cover factor for a 4:3 photo is
      // cos(10°) + (4/3)·sin(10°) = 1.2163. The crop restores
      // the photo's own 4000x3000, so the canvas maths below it
      // never knows the step happened.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        straighten: 10,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]rotate=0.174533:fillcolor=black,'
        'scale=iw*1.2163:ih*1.2163,crop=4000:3000[base];'
        '[base]format=yuvj420p[vout]',
      );
    });

    test('a negative angle turns the other way, same cover', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        straighten: -10,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        contains('rotate=-0.174533:fillcolor=black,'
            'scale=iw*1.2163:ih*1.2163,crop=4000:3000'),
      );
    });

    test('the step runs before the canvas crop', () {
      // Square canvas on a 4:3 photo: the straighten restores
      // 4000x3000 first, then the standing canvas crop
      // (3000x3000 at x=500) shapes it — the exact order the
      // picture needs (straighten the photo as taken, THEN
      // frame it).
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        canvas: PhotoCanvas.square11,
        straighten: 10,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]rotate=0.174533:fillcolor=black,'
        'scale=iw*1.2163:ih*1.2163,crop=4000:3000,'
        'crop=3000:3000:500:0[base];'
        '[base]format=yuvj420p[vout]',
      );
    });

    test('an unknown size gets the rotate alone', () {
      // No size read (an old save): no cover factor can be
      // computed, so the step is the bare rotate — the honest
      // fallback.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        straighten: 10,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]rotate=0.174533:fillcolor=black[base];'
        '[base]format=yuvj420p[vout]',
      );
    });

    test('a 0° angle adds nothing at all', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(graph, isNot(contains('rotate')));
    });
  });

  group('double exposure', () {
    // The active exposure used across this group: photo B over
    // photo A, Screen at half strength.
    const exposed = PhotoEdit(
      sourcePath: '/photos/a.jpg',
      sourceWidth: 4000,
      sourceHeight: 3000,
      doubleExposure: DoubleExposureSettings(
        secondPath: '/photos/b.jpg',
      ),
    );

    test('the second photo rides last and blends over the base', () {
      final args = builder.build(edit: exposed, outputPath: '/tmp/out.jpg');
      // Inputs: the photo, then the second photo (index 1 — no
      // PNGs present to displace it).
      expect(
        args.sublist(0, 5),
        ['-y', '-i', '/photos/a.jpg', '-i', '/photos/b.jpg'],
      );
      // The blend is spliced after the base chain: the second
      // photo is scaled to cover the finished 4000x3000 and
      // cropped to it, both sides convert to RGB (gbrp — in YUV
      // the modes' neutral colours are not neutral), the blend
      // lands as [basex], and the format step consumes it.
      expect(
        graphOf(args),
        '[0:v]null[base];'
        '[1:v]scale=4000:3000:force_original_aspect_ratio=increase,'
        'crop=4000:3000,format=gbrp[pexp];'
        '[base]format=gbrp[basef];'
        '[basef][pexp]blend=all_mode=screen:all_opacity=0.5[basex];'
        '[basex]format=yuvj420p[vout]',
      );
    });

    test('mode and opacity land in the blend arguments', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        doubleExposure: DoubleExposureSettings(
          secondPath: '/photos/b.jpg',
          blendMode: PhotoBlendMode.multiply,
          opacity: 100,
        ),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        contains('blend=all_mode=multiply:all_opacity=1[basex]'),
      );
    });

    test('the overlays draw over the blended picture', () {
      // With a title AND a sticker the second photo is input 3
      // (the PNG indexes never move), and the title's overlay
      // consumes [basex] — the text sits over BOTH photos.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        doubleExposure: DoubleExposureSettings(
          secondPath: '/photos/b.jpg',
        ),
      );
      final args = builder.build(
        edit: edit,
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
        outputPath: '/tmp/out.jpg',
      );
      // Four inputs, the second photo last.
      expect(
        args.sublist(0, 9),
        [
          '-y',
          '-i', '/photos/a.jpg',
          '-i', '/tmp/title.png',
          '-i', '/tmp/sticker.png',
          '-i', '/photos/b.jpg',
        ],
      );
      final graph = graphOf(args);
      expect(graph, contains('[3:v]scale=4000:3000'));
      expect(
        graph,
        contains('[basex][1:v]overlay=x=(W-w)/2:y=H*0.06[vov0];'
            '[vov0][2:v]overlay=x=(W-w)/2:y=(H-h)/2[vpre]'),
      );
    });

    test('an unknown finished size fits the second photo by ref', () {
      // No size read: scale2ref fits the second photo to the
      // base's own decoded size.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        doubleExposure: DoubleExposureSettings(
          secondPath: '/photos/b.jpg',
        ),
      );
      final graph = graphOf(
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      expect(
        graph,
        '[0:v]null[base];'
        '[1:v][base]scale2ref[pexp][pref];'
        '[pexp]format=gbrp[pexpf];'
        '[pref]format=gbrp[preff];'
        '[preff][pexpf]blend=all_mode=screen:all_opacity=0.5[basex];'
        '[basex]format=yuvj420p[vout]',
      );
    });

    test('inactive exposures leave the command byte-identical', () {
      // The plain command this feature must never disturb.
      const plain = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
      );
      final plainArgs =
          builder.build(edit: plain, outputPath: '/tmp/out.jpg');
      // Opacity 0 with a photo chosen: no input, no fragment.
      const atZero = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        doubleExposure: DoubleExposureSettings(
          secondPath: '/photos/b.jpg',
          opacity: 0,
        ),
      );
      expect(
        builder.build(edit: atZero, outputPath: '/tmp/out.jpg'),
        plainArgs,
      );
      // No photo chosen (mode and strength set): the same.
      const noPhoto = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        doubleExposure: DoubleExposureSettings(
          blendMode: PhotoBlendMode.darken,
          opacity: 80,
        ),
      );
      expect(
        builder.build(edit: noPhoto, outputPath: '/tmp/out.jpg'),
        plainArgs,
      );
      // And the preview is byte-identical too.
      expect(
        builder.buildPreview(edit: atZero, outputPath: '/tmp/p.jpg'),
        builder.buildPreview(edit: plain, outputPath: '/tmp/p.jpg'),
      );
    });

    test('the preview blends too', () {
      // The preview must show the blend the save will make: the
      // second photo rides as its input 1 and the scale-down
      // consumes the blended [basex].
      final args = builder.buildPreview(
        edit: exposed,
        outputPath: '/tmp/p.jpg',
      );
      expect(
        args.sublist(0, 5),
        ['-y', '-i', '/photos/a.jpg', '-i', '/photos/b.jpg'],
      );
      expect(
        graphOf(args),
        '[0:v]null[base];'
        '[1:v]scale=4000:3000:force_original_aspect_ratio=increase,'
        'crop=4000:3000,format=gbrp[pexp];'
        '[base]format=gbrp[basef];'
        '[basef][pexp]blend=all_mode=screen:all_opacity=0.5[basex];'
        "[basex]scale=w='min(720,iw)':h=-2[pscaled];"
        '[pscaled]format=yuvj420p[vout]',
      );
    });
  });

  group('save format', () {
    test('a PNG save switches the format step and drops -q:v', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        saveFormat: PhotoSaveFormat.png,
      );
      final args = builder.build(edit: edit, outputPath: '/tmp/out.png');
      // The RGB format step (PNG carries no JPEG colour format).
      expect(
        graphOf(args),
        '[0:v]null[base];[base]format=rgb24[vout]',
      );
      // No JPEG quality anywhere: PNG is lossless.
      expect(args, isNot(contains('-q:v')));
      // The tail: one frame, then the path (whose .png ending is
      // what makes ffmpeg pick the PNG encoder).
      expect(
        args.sublist(args.length - 5),
        ['-map', '[vout]', '-frames:v', '1', '/tmp/out.png'],
      );
    });

    test('the JPG default is unchanged, quality flag and all', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
      );
      final args = builder.build(edit: edit, outputPath: '/tmp/out.jpg');
      expect(
        graphOf(args),
        '[0:v]null[base];[base]format=yuvj420p[vout]',
      );
      expect(
        args.sublist(args.length - 7),
        ['-map', '[vout]', '-frames:v', '1', '-q:v', '2', '/tmp/out.jpg'],
      );
    });

    test('the preview stays a JPEG whatever the save format', () {
      // The preview is a screen picture, not the delivery: a PNG
      // save does not make the preview a PNG.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        saveFormat: PhotoSaveFormat.png,
      );
      final args = builder.buildPreview(
        edit: edit,
        outputPath: '/tmp/p.jpg',
      );
      expect(graphOf(args), contains('format=yuvj420p[vout]'));
      expect(args, contains('-q:v'));
    });
  });
}
