// layout_geometry.dart — the pure pixel maths of the Clipper
// Layout bake (wave 67): given a source frame's size and the
// clip's facecam box (models/facecam_box.dart, fractions of
// the frame), work out every rectangle and height the bake's
// ffmpeg graph needs. No I/O, no ffmpeg — the command builder
// (engine/layout_command.dart) only formats these numbers,
// and the whole file is unit-tested exactly.
//
// THE LAYOUT. The baked file is a tall 1080x1920 frame:
//   * BACKGROUND — the full source frame scaled to FILL
//     1080x1920 (cover), blurred and darkened, so the canvas
//     is never black where the foreground stack does not
//     reach.
//   * TOP — the facecam crop, scaled to the full 1080 width,
//     its height following the crop's own pixel shape (so a
//     face is never stretched), pinned to 320..860 px.
//   * BELOW IT — the full source frame (the gameplay),
//     scaled to the 1080 width, centre-cropped vertically
//     when it would run past the canvas's bottom.
// The stack is TOP-ALIGNED: the seam sits right under the
// cam region, and whatever canvas remains below the gameplay
// (a wide source's gameplay is short) shows the blurred
// background — the stream-layout look this wave copies.
//
// ONE HONEST NOTE on the cam height: it follows the crop's
// PIXEL shape (crop height / crop width), not the raw
// fraction ratio — the fractions measure different axes (w
// of the width, h of the height), so on a 16:9 source the
// default box (30% x 30%) is a 384x216 crop and its true
// shape is 0.5625, not 1.0. Scaling by the fraction ratio
// would stretch every face vertically on a wide source.

import '../models/facecam_box.dart';

// The baked frame's width, in pixels.
const int layoutOutWidth = 1080;

// The baked frame's height, in pixels.
const int layoutOutHeight = 1920;

// The facecam region's shortest allowed height, in output
// pixels: below this the cam strip would be a letterbox slit.
const int layoutCamMinHeight = 320;

// The facecam region's tallest allowed height, in output
// pixels: past this the cam would crowd out the gameplay.
const int layoutCamMaxHeight = 860;

// True when a source is already (nearly) the tall shape the
// bake produces — height/width at or beyond 94% of 16:9
// standing up (16/9 = 1.7778) — so a layout would only
// re-stack a frame that already stacks. The bake refuses
// these in plain words (see layout_service.dart). Unknown
// sizes (0) are NOT tall: they fail later, on their own
// named error, not on this one.
bool layoutIsAlreadyTall(int sourceWidth, int sourceHeight) {
  // An unknown size cannot be judged tall.
  if (sourceWidth <= 0 || sourceHeight <= 0) return false;
  // The standing-up 16:9 ratio, with a 6% tolerance band.
  return sourceHeight / sourceWidth >= (16 / 9) * 0.94;
}

// Everything the bake's command needs, in pixels: the
// facecam crop inside the source, the two stacked regions'
// heights on the tall canvas, and how the gameplay's scaled
// frame is centre-cropped into its region.
class LayoutGeometry {
  // The facecam crop inside the source frame, in source
  // pixels: left, top, width, height.
  final int cropX;
  final int cropY;
  final int cropW;
  final int cropH;

  // The facecam region's height on the tall canvas, in
  // output pixels (the crop scaled to the full width, its
  // height pinned to layoutCamMinHeight..layoutCamMaxHeight
  // and always even, as the encoder's 4:2:0 sampling asks).
  final int camHeight;

  // The gameplay region's height: the canvas below the cam.
  // The gameplay may VISIBLE-fill less than this (see
  // gameVisibleHeight) — the blurred background shows in the
  // remainder — but it may never exceed it.
  final int gameHeight;

  // The full source frame scaled to the canvas's width, in
  // output pixels: the gameplay's natural height before any
  // cropping (always even, matching the scale filter's -2).
  final int gameScaledHeight;

  // How much of the scaled gameplay actually shows: its
  // natural height, or the region's height when the natural
  // height would overflow the canvas.
  final int gameVisibleHeight;

  // The vertical centre-crop offset into the scaled
  // gameplay, in output pixels: half of what the crop
  // removes (0 when nothing is removed).
  final int gameCropY;

  const LayoutGeometry({
    required this.cropX,
    required this.cropY,
    required this.cropW,
    required this.cropH,
    required this.camHeight,
    required this.gameHeight,
    required this.gameScaledHeight,
    required this.gameVisibleHeight,
    required this.gameCropY,
  });

  // The foreground stack's total height on the canvas: the
  // cam region plus the visible gameplay. At most the full
  // canvas; less when the gameplay is short, the blurred
  // background filling the rest below.
  int get stackHeight => camHeight + gameVisibleHeight;
}

// Works out the bake's geometry for a [sourceWidth] x
// [sourceHeight] frame and the clip's [box]. The caller has
// already refused an already-tall or unknown-sized source
// (layoutIsAlreadyTall / the service's size check); the box
// is pinned inside the frame by FacecamBox.clamped before
// it gets here (the state's setter and the JSON read both
// pin it — this function pins again, cheaply, so it is safe
// to call with any box at all).
LayoutGeometry computeLayoutGeometry({
  required int sourceWidth,
  required int sourceHeight,
  required FacecamBox box,
}) {
  // The box, pinned inside the frame (see the note above).
  final pinned = box.clamped();

  // The crop, in source pixels: the fractions against the
  // frame's own axes, rounded — at least 16 px a side, so a
  // sliver box on a small source still crops something real.
  var cropW = (pinned.w * sourceWidth).round();
  var cropH = (pinned.h * sourceHeight).round();
  if (cropW < 16) cropW = 16;
  if (cropH < 16) cropH = 16;
  if (cropW > sourceWidth) cropW = sourceWidth;
  if (cropH > sourceHeight) cropH = sourceHeight;
  // The crop's corner, pinned so the crop stays in frame.
  var cropX = (pinned.x * sourceWidth).round();
  var cropY = (pinned.y * sourceHeight).round();
  if (cropX < 0) cropX = 0;
  if (cropY < 0) cropY = 0;
  if (cropX + cropW > sourceWidth) cropX = sourceWidth - cropW;
  if (cropY + cropH > sourceHeight) cropY = sourceHeight - cropH;

  // The cam region's height: the crop scaled to the full
  // canvas width, keeping the crop's own pixel shape (see
  // the file note), pinned to the allowed band and made
  // even (320 and 860 are both even, so the pin keeps it so).
  var camHeight = (layoutOutWidth * cropH / cropW).round();
  camHeight = camHeight.clamp(layoutCamMinHeight, layoutCamMaxHeight);
  camHeight = (camHeight ~/ 2) * 2;

  // The gameplay region: whatever canvas the cam leaves.
  final gameHeight = layoutOutHeight - camHeight;

  // The gameplay's natural height at the canvas's width,
  // rounded to even — the scale filter's own -2 rounding,
  // mirrored here so the crop maths below matches the graph.
  final gameScaledHeight =
      ((layoutOutWidth * sourceHeight / sourceWidth) / 2).round() * 2;

  // How much gameplay shows, and where its centre-crop
  // starts: the whole frame when it fits the region, the
  // region's middle slice when it does not.
  final gameVisibleHeight =
      gameScaledHeight < gameHeight ? gameScaledHeight : gameHeight;
  final gameCropY = (gameScaledHeight - gameVisibleHeight) ~/ 2;

  return LayoutGeometry(
    cropX: cropX,
    cropY: cropY,
    cropW: cropW,
    cropH: cropH,
    camHeight: camHeight,
    gameHeight: gameHeight,
    gameScaledHeight: gameScaledHeight,
    gameVisibleHeight: gameVisibleHeight,
    gameCropY: gameCropY,
  );
}
