// collage_command_builder.dart — builds the ONE ffmpeg command
// that turns a CollageSettings into a finished JPEG, plus the
// downscaled preview variant of the same picture.
//
// Like the photo builder, this class is pure Dart: it only
// produces the argument list, so it is unit-tested exactly and
// the RUNNER behind it can change without the builder changing.
//
// How the command works:
//   1. Inputs: the photos (2–4), then ONE extra input — an
//      ffmpeg colour source in the gap colour, at the exact
//      canvas size (models/collage.dart owns the geometry).
//      The canvas is a real input rather than a pad trick so
//      the gaps are the colour source showing through where no
//      cell covers it: the gap width and colour are then exact
//      by construction, not by arithmetic on pads.
//   2. Each photo is shaped to its cell: scaled to COVER the
//      cell (force_original_aspect_ratio=increase) and centre-
//      cropped to the cell's exact size — crop-to-fill, the
//      photo editor's own rule for fixed shapes.
//   3. The cells are overlaid onto the canvas one by one at
//      their exact positions, chained.
//   4. A final format step (yuvj420p, the JPEG colour format)
//      and one frame out as a high-quality JPEG — the photo
//      export's own settings.
//
// The preview command is the same graph with a scale-down
// appended — so what the collage screen shows IS what Save will
// produce, drawn by the very same filters (the photo preview's
// rule, reused).

import '../models/collage.dart';

class CollageCommandBuilder {
  // The builder is stateless — one const instance serves everyone.
  const CollageCommandBuilder();

  // The graph statements for [settings], ending with the
  // finished collage labelled [vpre]: the per-photo cell chains,
  // the canvas preparation, and the overlay chain. Shared by the
  // export and the preview so the two can never drift apart.
  // Callers guarantee settings.canRender (the geometry throws
  // for a count the layout cannot hold).
  List<String> _graphStatements(CollageSettings settings) {
    // The exact cells for this collage (the geometry also
    // validates the count for the layout).
    final cells = collageCells(
      layout: settings.layout,
      count: settings.photoPaths.length,
      gap: settings.gap,
    );
    // The statements, in the order they consume each other.
    final statements = <String>[];
    // Each photo shaped to its cell: cover-scale, centre-crop,
    // square pixels.
    for (var i = 0; i < settings.photoPaths.length; i++) {
      // This photo's cell.
      final cell = cells[i];
      statements.add(
        '[$i:v]scale=${cell.width}:${cell.height}'
        ':force_original_aspect_ratio=increase'
        ',crop=${cell.width}:${cell.height},setsar=1[cell$i]',
      );
    }
    // The canvas: the colour source (the input right after the
    // photos) brought to the JPEG colour format the cells ride
    // in, so the overlays blend like with like.
    final canvasIndex = settings.photoPaths.length;
    statements.add('[$canvasIndex:v]format=yuvj420p[canvas]');
    // The cells laid over the canvas in order, each overlay
    // consuming the previous picture; the last one is the
    // finished collage.
    var inLabel = 'canvas';
    for (var i = 0; i < settings.photoPaths.length; i++) {
      // This cell's position on the canvas.
      final cell = cells[i];
      // The last overlay names [vpre]; earlier ones get working
      // labels for the next overlay to consume.
      final outLabel =
          i == settings.photoPaths.length - 1 ? 'vpre' : 'cov$i';
      statements.add(
        '[$inLabel][cell$i]overlay=x=${cell.x}:y=${cell.y}[$outLabel]',
      );
      inLabel = outLabel;
    }
    return statements;
  }

  // The input arguments shared by the export and the preview:
  // the photos in order, then the colour source at the exact
  // canvas size in the gap colour.
  List<String> _inputArgs(CollageSettings settings) {
    // The exact canvas size the colour source is generated at.
    final canvas = collageCanvasSize(settings.layout);
    return [
      '-y',
      // One input per photo, in cell order.
      for (final path in settings.photoPaths) ...['-i', path],
      // The gap-colour canvas: an endless colour stream (the
      // output takes exactly one frame of it).
      '-f', 'lavfi',
      '-i',
      'color=c=${settings.background.ffmpegColour}'
          ':s=${canvas.width}x${canvas.height}',
    ];
  }

  // Builds the full ffmpeg argument list for saving [settings]
  // as a JPEG at [outputPath].
  List<String> build({
    required CollageSettings settings,
    required String outputPath,
  }) {
    // The graph: the shared collage graph, then the format step.
    final statements = _graphStatements(settings);
    statements.add('[vpre]format=yuvj420p[vout]');
    return [
      ..._inputArgs(settings),
      '-filter_complex', statements.join(';'),
      '-map', '[vout]',
      // Exactly one frame, at the photo export's high JPEG
      // quality (q:v 2).
      '-frames:v', '1', '-q:v', '2',
      outputPath,
    ];
  }

  // Builds the argument list for the collage screen's live
  // preview: the SAME graph as the export, then a scale-down to
  // at most [maxWidth] pixels wide (never up), one frame out as
  // a JPEG at [outputPath].
  List<String> buildPreview({
    required CollageSettings settings,
    required String outputPath,
    int maxWidth = 720,
  }) {
    // The graph: the shared collage graph, the scale-down, the
    // format step.
    final statements = _graphStatements(settings);
    statements.add(
      "[vpre]scale=w='min($maxWidth,iw)':h=-2[pscaled]",
    );
    statements.add('[pscaled]format=yuvj420p[vout]');
    return [
      ..._inputArgs(settings),
      '-filter_complex', statements.join(';'),
      '-map', '[vout]',
      '-frames:v', '1',
      // Preview quality a notch lower than the export's — it is
      // a screen picture, re-rendered on every change.
      '-q:v', '4',
      outputPath,
    ];
  }
}
