// photo_command_builder.dart — builds the ONE ffmpeg command that
// turns a PhotoEdit into a finished photo (a JPEG, or a PNG when
// the edit's save format says so), plus the downscaled preview
// variant of the same picture.
//
// Like the video builder, this class is pure Dart: it only produces
// the argument list, so it is unit-tested exactly and the RUNNER
// behind it can change without the builder changing at all.
//
// How the export command works:
//   1. Inputs: the photo, then the title PNG and the sticker PNG
//      (drawn beforehand by title_png.dart at the export's own
//      width) when the edit has them, in that order — and LAST,
//      when a double exposure is active, the second photo (last
//      so the PNG indexes never move).
//   2. The base chain, in order: the Straighten step (a fine
//      rotation, covered and cropped back to the photo's own
//      size — see _straightenPieces); the quarter turns
//      (transpose) and the sideways flip; the canvas shaping — by
//      default the canvas crop (crop-to-fill, centred — the crop
//      numbers are computed HERE, in Dart, from the photo's known
//      size, so the output size is exact and the overlay PNGs can
//      be drawn at the true export width); with a Blur/Colour
//      Background chosen, the photo is instead placed WHOLE in
//      the shape and the leftover space is filled (the video
//      builder's blur composition, or a colour pad) — the
//      finished size is the same either way; then the Fix shelf
//      (denoise + auto light, the stills' chain) cleans the
//      shaped picture; then the colour look — the full filter
//      chain at full intensity, or, below full intensity, the same
//      split/blend composition the video builder uses (graded
//      branch first, adjustments after the blend); and LAST, on
//      the finished frame, the deep-colour shelf (vibrance, the
//      colour mix, the grading, grain, vignette —
//      models/photo_colour.dart), appended to whichever
//      composition produced the frame, so its grain and vignette
//      fall on the picture exactly as it will be saved.
//   3. The double exposure, when one is active: the second photo,
//      scaled to cover the finished frame, blended over the base
//      — spliced HERE, after the whole base chain (the same
//      end-of-composition point the deep-colour shelf uses), so
//      the base photo carries its full grade into the blend and
//      the two photos meet as finished pictures.
//   4. The overlays: one overlay filter per PNG, chained — title
//      first, sticker second — placed with the same expressions
//      the video builder uses (centred horizontally; 6% of the
//      frame height in from the top/bottom edge, or centred).
//      A title's TIMING is ignored: a still has no duration.
//   5. The frame, when one is chosen: ONE pad grown around the
//      finished picture — overlays included — in the frame's
//      colour (see _framePad). It stands last for a reason:
//      the border wraps the whole finished print the way a
//      physical frame wraps a print (words and sticker inside
//      it), its square corners close over the straightened
//      picture's edges, and because it only ever GROWS the
//      canvas around a finished picture, no earlier number —
//      the canvas crop, the overlay PNGs' draw width, the
//      exposure's cover scale — ever has to know it exists.
//      (photoOutputSize stays the PICTURE's size: the finished
//      photo is that plus the border on every side.)
//   6. A final format step and one frame out: yuvj420p (the JPEG
//      colour format) and a high-quality JPEG for a JPG save, or
//      rgb24 and a lossless PNG for a PNG save — the format is
//      the edit's save format, and ffmpeg picks the encoder from
//      the output path's extension, which the save flow names
//      from the same choice.
//
// The preview command is the same base chain (the double
// exposure included) with a scale-down appended and no overlays
// — so what the photo screen shows IS what Save will produce,
// drawn by the very same filters. The frame pads around the
// scaled preview picture too, by the same fraction, so the
// border the screen shows is the border the save will grow.
//
// Both commands are built from the edit's EFFECTIVE form
// (models/photo_edit_steps.dart): a step whose eye is shut in
// the Edits list (wave 47) reads as neutral here, so the
// preview and the Save skip it in exactly the same way — this
// builder is the one place the eyes are honoured, and no
// caller forks the chain to do it. With no eyes shut the
// effective edit IS the edit, and every command stays
// byte-identical to the one from before the Edits list
// existed.

import 'dart:math' as math;

import '../models/background_settings.dart';
import '../models/photo_edit.dart';
import '../models/photo_edit_steps.dart';
import '../models/title_settings.dart';
import 'ffmpeg_command_builder.dart'
    show FfmpegCommandBuilder, TitleOverlay, StickerOverlay;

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

  // Formats a decimal for a filter argument: fixed to [places]
  // decimals first so float dust never reaches the command, then
  // padding zeros stripped (0.174533 stays "0.174533", 1.0600
  // becomes "1.06") — the PhotoColourSettings number habit.
  static String _decimal(double value, int places) {
    // The fixed-decimal text.
    var text = value.toStringAsFixed(places);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    // A value that rounded to zero must print "0", never "-0".
    if (text == '-0') return '0';
    return text;
  }

  // The Straighten step's chain pieces for [edit] — empty when
  // the angle is 0, so every chain then stays byte-identical to
  // the one from before Straighten existed.
  //
  // The step runs FIRST in the composition, on the photo as it
  // was taken (before the quarter turns), and it is THREE
  // filters, not one:
  //   1. rotate=<rad>:fillcolor=black — the fine turn itself.
  //      ffmpeg's rotate keeps the input's frame size by default,
  //      so the turned picture's corners fall outside the frame
  //      and the frame's corners show the fill colour — black,
  //      the same black this chain pads with under the default
  //      Background choice. (A positive angle turns the picture
  //      CLOCKWISE on screen; measured on the real binary — see
  //      PhotoEdit.straighten.)
  //   2. scale=iw*<s>:ih*<s> — a small zoom by the cover factor
  //      s = cos(a) + (long side / short side) * sin(a), computed
  //      HERE from the photo's known size: exactly the factor
  //      that makes the turned picture cover its own frame again.
  //   3. crop=<W>:<H> — back to the photo's own size, centred
  //      (crop's default offsets ARE the centre), so the frame
  //      the rest of the chain sees is exactly the size it has
  //      always seen and no fill wedge survives anywhere: every
  //      downstream number (the turns, the canvas crop, the
  //      output size) is untouched.
  // Measured on the real ffmpeg 8.1.2: a solid red frame turned
  // 10° and run through 1–3 reads red at all four corners, and a
  // horizon drawn 10° off level came back level within 2 pixels
  // across a 640-wide frame.
  //
  // When the photo's size is UNKNOWN (0 — an old save), no cover
  // factor can be computed, so the step is the rotate alone: the
  // frame keeps the photo's size and the corners may show the
  // black fill — the honest fallback, in the chain's own pad
  // colour.
  List<String> _straightenPieces(PhotoEdit edit) {
    // No angle: no step at all (the byte-identical promise).
    if (edit.straighten == 0) return const [];
    // The angle in radians, sign and all (the model documents
    // the direction: positive is clockwise).
    final rad = edit.straighten * math.pi / 180;
    // The rotate itself, with the chain's pad colour as its fill.
    final rotate = 'rotate=${_decimal(rad, 6)}:fillcolor=black';
    // Without a known size there is nothing to compute the cover
    // with: the rotate alone is the step.
    if (edit.sourceWidth <= 0 || edit.sourceHeight <= 0) {
      return [rotate];
    }
    // The cover factor: how far the turned picture must grow to
    // cover its own frame again (the long/short ratio is what a
    // wide photo needs more of than a square one).
    final w = edit.sourceWidth;
    final h = edit.sourceHeight;
    final ratio = math.max(w, h) / math.min(w, h);
    final cover = math.cos(rad).abs() + ratio * math.sin(rad).abs();
    return [
      rotate,
      'scale=iw*${_decimal(cover, 4)}:ih*${_decimal(cover, 4)}',
      'crop=$w:$h',
    ];
  }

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
  // turns, the flip, the canvas shaping and the colour look, in
  // that order. Shared by the export and the preview so the two
  // can never drift apart. Below-full-intensity looks need three
  // statements (split / grade / blend); everything else is one —
  // except the blur Background fill, whose composition adds its
  // own statements before the look either way.
  List<String> _baseStatements(PhotoEdit edit, String outLabel) {
    // The simple comma-chain pieces, in application order.
    final pre = <String>[];
    // The Straighten step FIRST: the fine rotation on the photo
    // as it was taken, covered and cropped back to its own size
    // (see _straightenPieces). Empty at a 0° angle.
    pre.addAll(_straightenPieces(edit));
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
    // The canvas shaping. The finished size comes from
    // photoOutputSize either way; what differs is HOW the photo
    // meets it. The Background fill (blur/colour) replaces the
    // crop only when there IS leftover space to fill: a fixed
    // canvas shape, a known size, and a finished size that
    // differs from the oriented photo. On Original, on an
    // unknown size, or when the photo already has the shape, the
    // crop path below stands untouched — and with the default
    // black background every chain stays byte-identical to the
    // one this builder has always produced.
    final oriented = photoOrientedSize(edit);
    final out = photoOutputSize(edit);
    // True when the finished size differs from the oriented size.
    final differs = oriented.width > 0 &&
        oriented.height > 0 &&
        (out.width != oriented.width || out.height != oriented.height);
    // The fill in force for this edit (black = the crop).
    final fill = differs && edit.canvas != PhotoCanvas.original
        ? edit.background.fill
        : BackgroundFill.black;
    // Statements that run BEFORE the colour look (the blur fill's
    // split and its two branches); empty for the crop/colour paths.
    final head = <String>[];
    if (fill == BackgroundFill.blur) {
      // The blur fill — the video builder's composition: the
      // turned/flipped photo splits; one branch scales to COVER
      // the finished size, crops and blurs into the surround; the
      // other scales to FIT, whole and sharp; the look composition
      // below then opens by overlaying the sharp branch centred
      // on the blurred one.
      final preChain = pre.isEmpty ? '' : '${pre.join(',')},';
      head.add('[0:v]${preChain}split=2[pbg][pfg]');
      head.add(
        '[pbg]scale=${out.width}:${out.height}'
        ':force_original_aspect_ratio=increase'
        ',crop=${out.width}:${out.height}'
        ',gblur=sigma=${FfmpegCommandBuilder.backgroundBlurSigma(out.width)}'
        '[pbgf]',
      );
      head.add(
        '[pfg]scale=${out.width}:${out.height}'
        ':force_original_aspect_ratio=decrease[pfgf]',
      );
      // The turns/flip are spent (they fed the split); the look
      // composition starts from the composed fill, not from [0:v].
      pre.clear();
    } else if (fill == BackgroundFill.colour) {
      // The colour fill: fit the whole photo inside the finished
      // size and pad the leftover with the chosen colour.
      pre.add(
        'scale=${out.width}:${out.height}'
        ':force_original_aspect_ratio=decrease',
      );
      pre.add(
        'pad=${out.width}:${out.height}:(ow-iw)/2:(oh-ih)/2'
        // The settings' own ffmpegColour: the custom My Brand
        // colour when one is chosen, the built-in swatch
        // otherwise (models/background_settings.dart).
        ':color=${edit.background.ffmpegColour}',
      );
    } else if (differs) {
      // The canvas crop, when the finished size differs from the
      // oriented size and the size is known: the exact numbers
      // from photoOutputSize, centred on the oriented picture.
      // (For a fixed shape this is the crop-to-fill; for Original
      // it is at most the one-pixel even guard. A photo already at
      // its finished size gets no crop at all.)
      // The centred crop offsets.
      final x = (oriented.width - out.width) ~/ 2;
      final y = (oriented.height - out.height) ~/ 2;
      pre.add('crop=${out.width}:${out.height}:$x:$y');
    }
    // The Fix shelf's chain for a still (null when no fix stage
    // applies — every statement below then stays byte-identical
    // to the ones this builder has always produced). It rides at
    // the END of the pre chain — after the turns, the flip and
    // the canvas shaping, before the colour look — on every path
    // except the blur fill, whose pre chain fed the split and was
    // cleared above; there it is spliced after the composed frame
    // instead (see the lead below).
    final fixChain = edit.fix.photoChain;
    if (fixChain != null && fill != BackgroundFill.blur) {
      pre.add(fixChain);
    }
    // The pieces as one leading chain ('' when there are none).
    final preChain = pre.isEmpty ? '' : '${pre.join(',')},';
    // The opening of the look composition's first statement: from
    // the photo normally, or from the blur fill's composed frame —
    // with the fix stage spliced onto the composed frame on the
    // blur path (the only path whose lead is a finished picture
    // rather than the pre chain, which already carries the fix).
    final lead = fill == BackgroundFill.blur
        ? '[pbgf][pfgf]overlay=(W-w)/2:(H-h)/2'
            '${fixChain != null ? ',$fixChain' : ''}'
        : '[0:v]$preChain';

    // The colour look, in the pieces the video builder composes
    // the same way: the graded branch (preset or LUT — whichever
    // source holds the grade slot — plus the Character bundle)
    // and the adjustment chain separately, because below full
    // intensity the branch is blended with the original and the
    // adjustments apply after.
    final look = edit.filter;
    final gradedChain = look.gradedChain;
    final adjustChain = look.adjustChain;
    // The deep-colour shelf's chain (null at its defaults), and
    // its splice text: appended to the END of whichever
    // composition below produces the frame — after the crop, the
    // fix and the whole look — so the shelf's grain and vignette
    // apply to the final frame, never to a pre-crop picture the
    // user will not save. Empty at defaults, which keeps every
    // statement below byte-identical to the ones this builder
    // has always produced.
    final colourChain = edit.colour.ffmpegChain;
    final colourSuffix = colourChain != null ? ',$colourChain' : '';
    if (gradedChain != null && look.intensity < 1) {
      // The intensity blend — the video builder's exact
      // composition (verified there against the real ffmpeg):
      // blend's normal mode lays its SECOND input under its first
      // at (1 - all_opacity), so the GRADED branch goes first and
      // all_opacity is the intensity itself. The adjustments then
      // apply after the blend, in full.
      return [
        ...head,
        // The composition opens from the lead (the photo, or the
        // blur fill's composed frame) into the split.
        fill == BackgroundFill.blur
            ? '$lead,split=2[porig][pgrd]'
            : '${lead}split=2[porig][pgrd]',
        '[pgrd]$gradedChain[pprs]',
        '[pprs][porig]blend=all_mode=normal'
            ':all_opacity=${_opacityText(look.intensity)}'
            '${adjustChain != null ? ',$adjustChain' : ''}'
            '$colourSuffix'
            '[$outLabel]',
      ];
    }
    // The plain path: the turns/flip/shaping pieces, then the
    // whole look chain when the look changes anything. A
    // completely neutral edit still emits a chain (the 'null'
    // filter) — the export is always a real re-encode through
    // the graph. The blur fill's plain path is its composed frame
    // plus the look, with no 'null' needed (the overlay is a real
    // filter already).
    final full = look.ffmpegChain;
    if (fill == BackgroundFill.blur) {
      final chain = full != null ? '$lead,$full' : lead;
      return [...head, '$chain$colourSuffix[$outLabel]'];
    }
    final chain = full != null ? '$preChain$full' : pre.join(',');
    return [
      '[0:v]${chain.isEmpty ? 'null' : chain}$colourSuffix[$outLabel]'
    ];
  }

  // The Double Exposure statements: appends to [statements] the
  // splice that blends the second photo (input [inputIndex])
  // over the finished base picture [inLabel], and returns the
  // label the blended picture leaves under ('basex'). The caller
  // adds the input and calls this ONLY while the exposure is
  // active — an inactive exposure adds neither, so the command
  // stays byte-identical to the one from before the feature
  // existed.
  //
  // The splice point is the END of the base composition — after
  // the canvas shaping, the fix, the look and the deep-colour
  // shelf (the position wave 19 set for the finishing work) — so
  // the base photo carries its full grade into the blend and the
  // two photos meet as finished pictures.
  //
  // The blend runs in RGB (both sides converted to gbrp first),
  // NOT in the chain's YUV: the blend modes are defined per
  // colour channel, and in YUV the neutral points are not
  // neutral — a mid-grey's colour planes sit at 128, so multiply
  // with a white photo would compute 128·128/255 ≈ 64 on them
  // and darken + colour-cast every picture (measured on the
  // real binary). In RGB, white IS multiply's neutral and black
  // IS screen's, exactly as the modes promise. The blended
  // picture stays in gbrp for the steps after it: the overlay
  // filter and the final format step convert from it cleanly
  // (both measured).
  String _exposureStatements(
    PhotoEdit edit,
    int inputIndex,
    String inLabel,
    List<String> statements,
  ) {
    // The exposure being spliced (active, by the caller's check).
    final exposure = edit.doubleExposure;
    // The blend itself, in the mode and strength the user chose.
    final blend = 'blend=all_mode=${exposure.blendMode.ffmpegName}'
        ':all_opacity=${_opacityText(exposure.opacity / 100)}';
    // The finished frame's size — the second photo must meet it
    // exactly, since blend works pixel-for-pixel.
    final out = photoOutputSize(edit);
    if (out.width > 0 && out.height > 0) {
      // Scale the second photo to COVER the finished frame, crop
      // it centred to it (the canvas crop-to-fill, for the
      // second photo) and convert it to RGB for the blend.
      statements.add(
        '[$inputIndex:v]scale=${out.width}:${out.height}'
        ':force_original_aspect_ratio=increase'
        ',crop=${out.width}:${out.height},format=gbrp[pexp]',
      );
      // The base converted to RGB under its own label...
      statements.add('[$inLabel]format=gbrp[basef]');
      // ...and the blend over it.
      statements.add('[basef][pexp]$blend[basex]');
    } else {
      // The finished size is unknown (an old save with no size
      // read): scale2ref fits the second photo to the base
      // picture's own decoded size — and converts it to the
      // base's format on the way — and passes the base through
      // for the blend to consume. Both sides then convert to
      // RGB, like the known-size path.
      statements.add('[$inputIndex:v][$inLabel]scale2ref[pexp][pref]');
      statements.add('[pexp]format=gbrp[pexpf]');
      statements.add('[pref]format=gbrp[preff]');
      statements.add('[preff][pexpf]$blend[basex]');
    }
    // The blended picture's label, for the overlays / format
    // step to consume.
    return 'basex';
  }

  // The Frame step's pad filter for [edit] — null when no
  // frame stands, so every command then stays byte-identical
  // to the one from before the frame existed.
  //
  // The thickness is spoken as an ffmpeg EXPRESSION —
  // trunc(min(iw,ih) * fraction) — not a number computed here:
  // the pad then sizes itself off whatever picture reaches it,
  // which is what lets ONE spelling serve the export (the full
  // picture) and the preview (the same picture scaled down)
  // and any photo size, with the border reading the same at
  // every size. Measured on the real ffmpeg 8.1.2: at Medium
  // (0.05) a 400x300 photo grows to 430x330 and a 1000x800
  // photo to 1080x880, the corners exactly the frame colour
  // and the centre the photo's own colour; Thin (0.02) grows
  // the small photo by 6 px a side, Thick (0.10) by 30 px.
  // The grown size stays even whenever the picture was even
  // (the border adds twice the thickness), so the JPEG colour
  // format's 2x2 blocks are never troubled.
  String? _framePad(PhotoEdit edit) {
    // The frame being stood (active, by the caller's check —
    // re-checked here so this helper is safe to call blindly).
    final frame = edit.frame;
    if (!frame.isActive) return null;
    // The thickness expression, evaluated by ffmpeg against
    // the picture the pad receives: the fraction of its
    // smaller side, whole pixels.
    final t = 'trunc(min(iw,ih)*${_decimal(frame.thickness.fraction, 2)})';
    // Grow the canvas by the thickness on every side and set
    // the picture in at (t, t): the leftover ring IS the
    // border, filled with the frame's colour.
    return "pad=w='iw+2*$t':h='ih+2*$t':x='$t':y='$t'"
        ':color=${frame.colour.ffmpegColour}';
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

  // Builds the full ffmpeg argument list for saving [edit] at
  // [outputPath] — a JPEG, or a PNG when the edit's save format
  // says so (the caller names the path's extension from the same
  // choice, which is what makes ffmpeg pick the encoder).
  // [title] carries the drawn title PNG when the edit has a
  // title; [sticker] the drawn sticker PNG when it has a
  // sticker — either, both or neither may be present.
  List<String> build({
    required PhotoEdit edit,
    required String outputPath,
    TitleOverlay? title,
    StickerOverlay? sticker,
  }) {
    // The edit as the export sees it: rested steps neutralized
    // (the header's rule). The photo, the shape maths and the
    // exposure all read this form; the caller's stored edit is
    // never changed.
    final e = effectivePhotoEdit(edit);
    // The photo is input 0; the overlay PNGs follow in order.
    final args = <String>['-y', '-i', e.sourcePath];
    // The overlay PNGs become the inputs right after the photo,
    // title first, sticker second.
    if (title != null) {
      args.addAll(['-i', title.pngPath]);
    }
    if (sticker != null) {
      args.addAll(['-i', sticker.pngPath]);
    }
    // The double exposure's second photo rides as the LAST
    // input (after the overlay PNGs), so the PNG indexes below
    // never move when it is present. An inactive exposure (no
    // photo chosen, or opacity 0) adds no input at all.
    final exposureActive = e.doubleExposure.isActive;
    if (exposureActive) {
      args.addAll(['-i', e.doubleExposure.secondPath!]);
    }
    // Input indexes are simply the order of the -i flags: the
    // photo is 0, the title (when present) is 1, and the sticker
    // is 1 when there is no title, 2 when there is. The second
    // photo follows however many PNGs are present.
    final titleIndex = title == null ? null : 1;
    final stickerIndex = sticker == null ? null : (title == null ? 1 : 2);
    final exposureIndex =
        1 + (title == null ? 0 : 1) + (sticker == null ? 0 : 1);

    // The graph: the base chain first ([base] out)...
    final statements = _baseStatements(e, 'base');
    // ...then the double exposure's blend over the finished
    // base, when one is active...
    var inLabel = 'base';
    if (exposureActive) {
      inLabel = _exposureStatements(e, exposureIndex, inLabel, statements);
    }
    // ...then the overlays chained over it, title first, sticker
    // second; each consumes the previous picture, and the last
    // one hands its picture to the format step as [vpre]. With no
    // overlays the (possibly blended) base chain IS the
    // pre-format picture.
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
    // ...then the frame, when one stands: one pad grown around
    // the finished picture (overlays included — the header's
    // step 5), handing the format step the bordered picture
    // as [vframed]. No frame: no statement, and the command
    // stays byte-identical to the one from before it existed.
    final framePad = _framePad(e);
    if (framePad != null) {
      statements.add('[$inLabel]$framePad[vframed]');
      inLabel = 'vframed';
    }
    // The format step, then out: JPEG's colour format for a JPG
    // save; an RGB step for a PNG save (whose encoder is
    // lossless and takes no quality flag below). (The save
    // format is a property of the delivery, never a step, so
    // the effective edit carries it unchanged.)
    statements.add(
      e.saveFormat == PhotoSaveFormat.png
          ? '[$inLabel]format=rgb24[vout]'
          : '[$inLabel]format=yuvj420p[vout]',
    );

    args
      ..addAll(['-filter_complex', statements.join(';')])
      ..addAll(['-map', '[vout]'])
      // Exactly one frame (the inputs are stills).
      ..addAll(['-frames:v', '1']);
    // A JPG save adds its quality (q:v 2 — near the top of the
    // 1–31 scale). A PNG save adds nothing: lossless needs none.
    if (e.saveFormat == PhotoSaveFormat.jpg) {
      args.addAll(['-q:v', '2']);
    }
    args.add(outputPath);
    return args;
  }

  // Builds the argument list for the photo screen's live preview:
  // the SAME base chain as the export (turns, crop, look), the
  // double exposure's blend when one is active (the preview must
  // show the blend the save will make), then a scale-down to at
  // most [maxWidth] pixels wide (never up), one frame out as a
  // JPEG at [outputPath]. No overlays — the screen draws those
  // itself from the same PNGs the export uses. (The preview is
  // always a JPEG, whatever the save format: it is a screen
  // picture, not the delivery.)
  List<String> buildPreview({
    required PhotoEdit edit,
    required String outputPath,
    int maxWidth = 720,
  }) {
    // The edit as the export sees it (the same effective form
    // build() renders — a rested step is skipped here too, so
    // the preview never shows what the Save would leave out).
    final e = effectivePhotoEdit(edit);
    // The graph: the base chain, the exposure blend when one is
    // active, the scale-down, the format step.
    final statements = _baseStatements(e, 'base');
    // The picture the scale-down consumes: the base, or the
    // blended base when an exposure is spliced over it. The
    // second photo is input 1 here (no PNG inputs ride along).
    var inLabel = 'base';
    final exposureActive = e.doubleExposure.isActive;
    if (exposureActive) {
      inLabel = _exposureStatements(e, 1, inLabel, statements);
    }
    statements.add(
      "[$inLabel]scale=w='min($maxWidth,iw)':h=-2[pscaled]",
    );
    // The frame pads around the scaled preview picture, by the
    // same fraction the export pads the full picture (the pad
    // sizes itself off the picture it receives — see
    // _framePad), so the border on screen is the border the
    // save will grow. No frame: the format step consumes the
    // scaled picture exactly as it always has.
    var scaledLabel = 'pscaled';
    final framePad = _framePad(e);
    if (framePad != null) {
      statements.add('[pscaled]$framePad[pframed]');
      scaledLabel = 'pframed';
    }
    statements.add('[$scaledLabel]format=yuvj420p[vout]');
    return [
      '-y',
      '-i', e.sourcePath,
      // The second photo, when an exposure is active.
      if (exposureActive) ...['-i', e.doubleExposure.secondPath!],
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
