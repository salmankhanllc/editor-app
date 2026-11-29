// photo_command_builder.dart — builds the ONE ffmpeg command that
// turns a PhotoEdit into a finished JPEG, plus the downscaled
// preview variant of the same picture.
//
// Like the video builder, this class is pure Dart: it only produces
// the argument list, so it is unit-tested exactly and the RUNNER
// behind it can change without the builder changing at all.
//
// How the export command works:
//   1. Inputs: the photo, then the title PNG and the sticker PNG
//      (drawn beforehand by title_png.dart at the export's own
//      width) when the edit has them, in that order.
//   2. The base chain, in order: the quarter turns (transpose) and
//      the sideways flip; the canvas crop (crop-to-fill, centred —
//      the crop numbers are computed HERE, in Dart, from the
//      photo's known size, so the output size is exact and the
//      overlay PNGs can be drawn at the true export width); then
//      the colour look — the full filter chain at full intensity,
//      or, below full intensity, the same split/blend composition
//      the video builder uses (graded branch first, adjustments
//      after the blend).
//   3. The overlays: one overlay filter per PNG, chained — title
//      first, sticker second — placed with the same expressions
//      the video builder uses (centred horizontally; 6% of the
//      frame height in from the top/bottom edge, or centred).
//      A title's TIMING is ignored: a still has no duration.
//   4. A final format step (yuvj420p, the JPEG colour format) and
//      one frame out as a high-quality JPEG.
//
// The preview command is the same base chain with a scale-down
// appended and no overlays — so what the photo screen shows IS
// what Save will produce, drawn by the very same filters.

import '../models/photo_edit.dart';
import '../models/title_settings.dart';
import 'ffmpeg_command_builder.dart' show TitleOverlay, StickerOverlay;

// The photo's size after its quarter turns are applied (an odd
// number of turns swaps width and height).
({int width, int height}) photoOrientedSize(PhotoEdit edit) {
  return edit.quarterTurns.isOdd
      ? (width: edit.sourceHeight, height: edit.sourceWidth)
      : (width: edit.sourceWidth, height: edit.sourceHeight);
}

// The finished photo's exact size: the oriented size, centre-
// cropped to the chosen canvas shape when there is one. Sizes are
// made EVEN (down a pixel when odd and over 2): JPEG's colour
// format subsamples in 2x2 blocks and cannot hold an odd size —
// that guard applies to the Original canvas too, where it crops
// at most one pixel off an edge. An unknown source size (0) comes
// back as-is: no crop is ever guessed from nothing.
({int width, int height}) photoOutputSize(PhotoEdit edit) {
  // The size after turning.
  final oriented = photoOrientedSize(edit);
  // No known size: nothing can be computed or cropped.
  if (oriented.width <= 0 || oriented.height <= 0) return oriented;
  // Down to even, when that loses at most a pixel and leaves a
  // real size (a dimension of 2 or less is left exactly as-is).
  int evenDown(int v) => v > 2 && v.isOdd ? v - 1 : v;
  // The Original canvas: the photo's own shape, even-guarded.
  if (edit.canvas == PhotoCanvas.original) {
    return (
      width: evenDown(oriented.width),
      height: evenDown(oriented.height),
    );
  }
  // The shape as a fraction (e.g. 4/5).
  final aw = edit.canvas.aspectWidth;
  final ah = edit.canvas.aspectHeight;
  // Which side binds: compare width/height with aw/ah by cross-
  // multiplication, so no floating point is involved. Too wide →
  // the height stays and the width is cropped; otherwise the
  // width stays and the height is cropped.
  int cropW;
  int cropH;
  if (oriented.width * ah > oriented.height * aw) {
    cropH = oriented.height;
    cropW = (oriented.height * aw) ~/ ah;
  } else {
    cropW = oriented.width;
    cropH = (oriented.width * ah) ~/ aw;
  }
  return (width: evenDown(cropW), height: evenDown(cropH));
}

class PhotoCommandBuilder {
  // The builder is stateless — one const instance serves everyone.
  const PhotoCommandBuilder();

  // Formats a 0.0–1.0 opacity for the blend filter the way the
  // video builder formats volumes: at most two decimals, no
  // trailing-zero dust (0.5 -> "0.5", 1 -> "1").
  static String _opacityText(double value) {
    // Pin the value to the range the filter model promises.
    final v = value.clamp(0.0, 1.0).toDouble();
    // Two decimals at most, then strip the padding zeros and a
    // possibly orphaned decimal point.
    var text = v.toStringAsFixed(2);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text;
  }

  // The base chain statements: [0:v] in, [outLabel] out — the
  // turns, the flip, the canvas crop and the colour look, in that
  // order. Shared by the export and the preview so the two can
  // never drift apart. Below-full-intensity looks need three
  // statements (split / grade / blend); everything else is one.
  List<String> _baseStatements(PhotoEdit edit, String outLabel) {
    // The simple comma-chain pieces, in application order.
    final pre = <String>[];
    // The quarter turns: one transpose per 90° to the right;
    // 180° is two of them; 270° right is one transpose the other
    // way (transpose=2 turns counter-clockwise).
    switch (edit.quarterTurns % 4) {
      case 1:
        pre.add('transpose=1');
      case 2:
        pre.add('transpose=1');
        pre.add('transpose=1');
      case 3:
        pre.add('transpose=2');
    }
    // The sideways flip, after the turns.
    if (edit.flipH) pre.add('hflip');
    // The canvas crop, when the finished size differs from the
    // oriented size and the size is known: the exact numbers
    // from photoOutputSize, centred on the oriented picture.
    // (For a fixed shape this is the crop-to-fill; for Original
    // it is at most the one-pixel even guard. A photo already at
    // its finished size gets no crop at all.)
    final oriented = photoOrientedSize(edit);
    final out = photoOutputSize(edit);
    if (oriented.width > 0 &&
        oriented.height > 0 &&
        (out.width != oriented.width || out.height != oriented.height)) {
      // The centred crop offsets.
      final x = (oriented.width - out.width) ~/ 2;
      final y = (oriented.height - out.height) ~/ 2;
      pre.add('crop=${out.width}:${out.height}:$x:$y');
    }
    // The pieces as one leading chain ('' when there are none).
    final preChain = pre.isEmpty ? '' : '${pre.join(',')},';

    // The colour look, in the pieces the video builder composes
    // the same way: the preset chain and the adjustment chain
    // separately, because below full intensity the preset is
    // blended with the original and the adjustments apply after.
    final look = edit.filter;
    final presetChain = look.presetChain;
    final adjustChain = look.adjustChain;
    if (presetChain != null && look.intensity < 1) {
      // The intensity blend — the video builder's exact
      // composition (verified there against the real ffmpeg):
      // blend's normal mode lays its SECOND input under its first
      // at (1 - all_opacity), so the GRADED branch goes first and
      // all_opacity is the intensity itself. The adjustments then
      // apply after the blend, in full.
      return [
        '[0:v]${preChain}split=2[porig][pgrd]',
        '[pgrd]$presetChain[pprs]',
        '[pprs][porig]blend=all_mode=normal'
            ':all_opacity=${_opacityText(look.intensity)}'
            '${adjustChain != null ? ',$adjustChain' : ''}'
            '[$outLabel]',
      ];
    }
    // The plain path: the turns/flip/crop pieces, then the whole
    // look chain when the look changes anything. A completely
    // neutral edit still emits a chain (the 'null' filter) — the
    // export is always a real re-encode through the graph.
    final full = look.ffmpegChain;
    final chain = full != null ? '$preChain$full' : pre.join(',');
    return ['[0:v]${chain.isEmpty ? 'null' : chain}[$outLabel]'];
  }

  // The overlay filter statement that puts one PNG (input
  // [pngIndex]) over the picture [inLabel] and names the result
  // [outLabel] — the video builder's placement expressions,
  // unchanged: centred horizontally; near the top, centred, or
  // near the bottom. (No enable window and no shortest: a still
  // has exactly one frame on both sides.)
  String _overlayStatement({
    required String inLabel,
    required int pngIndex,
    required TitlePosition position,
    required String outLabel,
  }) {
    // The vertical placement expression for the chosen position.
    final y = switch (position) {
      TitlePosition.top => 'H*0.06',
      TitlePosition.center => '(H-h)/2',
      TitlePosition.bottom => 'H-h-H*0.06',
    };
    return '[$inLabel][$pngIndex:v]overlay=x=(W-w)/2:y=$y[$outLabel]';
  }

  // Builds the full ffmpeg argument list for saving [edit] as a
  // JPEG at [outputPath]. [title] carries the drawn title PNG when
  // the edit has a title; [sticker] the drawn sticker PNG when it
  // has a sticker — either, both or neither may be present.
  List<String> build({
    required PhotoEdit edit,
    required String outputPath,
    TitleOverlay? title,
    StickerOverlay? sticker,
  }) {
    // The photo is input 0; the overlay PNGs follow in order.
    final args = <String>['-y', '-i', edit.sourcePath];
    // The overlay PNGs become the inputs right after the photo,
    // title first, sticker second.
    if (title != null) {
      args.addAll(['-i', title.pngPath]);
    }
    if (sticker != null) {
      args.addAll(['-i', sticker.pngPath]);
    }
    // Input indexes are simply the order of the -i flags: the
    // photo is 0, the title (when present) is 1, and the sticker
    // is 1 when there is no title, 2 when there is.
    final titleIndex = title == null ? null : 1;
    final stickerIndex = sticker == null ? null : (title == null ? 1 : 2);

    // The graph: the base chain first ([base] out)...
    final statements = _baseStatements(edit, 'base');
    // ...then the overlays chained over it, title first, sticker
    // second; each consumes the previous picture, and the last
    // one hands its picture to the format step as [vpre]. With no
    // overlays the base chain IS the pre-format picture.
    var inLabel = 'base';
    // The overlays to lay down, in order.
    final overlays = <(int, TitlePosition)>[
      if (title != null) (titleIndex!, title.position),
      if (sticker != null) (stickerIndex!, sticker.position),
    ];
    for (var k = 0; k < overlays.length; k++) {
      // This overlay's input index and placement.
      final (pngIndex, position) = overlays[k];
      // The last overlay names [vpre]; earlier ones get working
      // labels for the next overlay to consume.
      final outLabel = k == overlays.length - 1 ? 'vpre' : 'vov$k';
      statements.add(_overlayStatement(
        inLabel: inLabel,
        pngIndex: pngIndex,
        position: position,
        outLabel: outLabel,
      ));
      inLabel = outLabel;
    }
    // The format step: JPEG's colour format, then out.
    statements.add('[$inLabel]format=yuvj420p[vout]');

    args
      ..addAll(['-filter_complex', statements.join(';')])
      ..addAll(['-map', '[vout]'])
      // Exactly one frame (the inputs are stills), at high JPEG
      // quality (q:v 2 — near the top of the 1–31 scale).
      ..addAll(['-frames:v', '1', '-q:v', '2'])
      ..add(outputPath);
    return args;
  }

  // Builds the argument list for the photo screen's live preview:
  // the SAME base chain as the export (turns, crop, look), then a
  // scale-down to at most [maxWidth] pixels wide (never up), one
  // frame out as a JPEG at [outputPath]. No overlays — the screen
  // draws those itself from the same PNGs the export uses.
  List<String> buildPreview({
    required PhotoEdit edit,
    required String outputPath,
    int maxWidth = 720,
  }) {
    // The graph: the base chain, the scale-down, the format step.
    final statements = _baseStatements(edit, 'base');
    statements.add(
      "[base]scale=w='min($maxWidth,iw)':h=-2[pscaled]",
    );
    statements.add('[pscaled]format=yuvj420p[vout]');
    return [
      '-y',
      '-i', edit.sourcePath,
      '-filter_complex', statements.join(';'),
      '-map', '[vout]',
      '-frames:v', '1',
      // Preview quality can be a notch lower than the export's —
      // it is a screen picture, re-rendered on every change.
      '-q:v', '4',
      outputPath,
    ];
  }
}
