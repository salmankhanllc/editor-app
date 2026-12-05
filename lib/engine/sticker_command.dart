// sticker_command.dart — builds the ffmpeg command of an
// animated sticker render (wave 78): the drawn loop frames
// (PNG stills, one per moment) encoded into ONE animated
// PNG (APNG) file — the placement's picture.
//
// Why APNG and not a video format: the sticker needs a
// REAL alpha channel over the footage, and this ffmpeg's
// WebM codecs (VP8 and VP9) silently flatten alpha on the
// round trip — measured on the real binary before this
// was written (a 60%-alpha test sticker came back fully
// opaque, its blend over a blue scene reading as solid
// colour). APNG keeps every pixel's alpha exactly, loops
// forever (-plays 0), and decodes through the same image
// machinery the app's PNG overlays already ride. The
// export reads the file with -stream_loop, so the loop
// repeats for the placement's whole stretch.
//
// Like every builder in this app, this one is pure Dart:
// it only produces the argument list, so it is unit-tested
// exactly. The drawing and the run live in
// engine/animated_sticker_service.dart; the drawing
// itself is engine/sticker_painter.dart's.

import 'sticker_painter.dart';

// Builds the animated sticker render's ffmpeg arguments.
class StickerCommandBuilder {
  // Creates the builder (const: it holds no state).
  const StickerCommandBuilder();

  // The encode: the frame stills named by [framesPattern]
  // (an ffmpeg image2 pattern, e.g. ".../frame_%03d.png"),
  // read at the sticker frame rate, written as an APNG to
  // [outputPath]. The pixel format is named rgba so the
  // frames' transparency survives untouched (the APNG
  // encoder's own default would negotiate down to a
  // palette — measured: pal8 loses the soft edges).
  List<String> buildEncode({
    required String framesPattern,
    required String outputPath,
  }) {
    return [
      // Overwrite the cache file without asking.
      '-y',
      // The stills arrive at the sticker frame rate (the
      // image2 demuxer's clock — without it the sequence
      // would read at ffmpeg's 25fps default and the loop
      // would run fast).
      '-framerate', '$stickerFps',
      '-i', framesPattern,
      // The animated PNG codec, its alpha kept whole.
      '-c:v', 'apng',
      '-pix_fmt', 'rgba',
      // Loop forever when anything plays the file itself
      // (the export loops it again regardless — see the
      // header).
      '-plays', '0',
      outputPath,
    ];
  }
}
