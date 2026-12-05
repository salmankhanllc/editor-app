// scene_light.dart — 3D Photo Scene's light pictures
// (wave 79): the two warm light overlays the render lays
// over the composed scene, drawn by the app itself with
// dart:ui — no bundled art, no download, nothing to
// license (the Wave 70 SFX principle applied to light:
// what the app shows, the app draws).
//
// The two pictures:
//   * Golden Sweep: a soft diagonal band of warm gold,
//     transparent at both sides, drawn on a canvas TWICE
//     the scene's width — the render slides the picture
//     across the frame (engine/scene_command.dart), and
//     the band crossing the scene IS the sweep. Its
//     alpha peaks a little over half: laid over the
//     scene as a plain overlay, the band warms and
//     brightens what it crosses without washing it out.
//   * Warm Glow: a radial pool of warm light centred a
//     little above the frame's middle, at the scene's
//     own size — it rests where it is drawn, so the
//     render overlays it unmoving.
//
// Drawing sits behind an interface, like every service
// in this app: the dart:ui painter below, and a fake in
// the tests, so the bake's flow is exercised without a
// canvas.

import 'dart:io';
import 'dart:ui' as ui;

import '../models/scene_settings.dart';

/// What every scene light painter must be able to do.
abstract class SceneLightRenderer {
  /// Draws the light picture for [kind] at
  /// [width]x[height] pixels (the caller passes twice
  /// the canvas width for the sweep — see the header —
  /// and the canvas size for the glow) and writes it as
  /// a PNG at [outputPath]. [SceneLightKind.none] is
  /// never asked for: no light, no picture.
  Future<void> render({
    required SceneLightKind kind,
    required int width,
    required int height,
    required String outputPath,
  });
}

/// Picks the platform's painter: the dart:ui one (it
/// draws the same on every platform the app runs on).
SceneLightRenderer createDefaultSceneLightRenderer() {
  return const DartUiSceneLightRenderer();
}

/// The production painter: dart:ui gradients on a
/// recorder, encoded to PNG the title_png way.
class DartUiSceneLightRenderer implements SceneLightRenderer {
  const DartUiSceneLightRenderer();

  // The warm gold both pictures are made of (a deep
  // afternoon amber). The sweep's band peaks at 55%
  // opacity, the glow's pool at 45% (see the header for
  // why: an overlay, not a wash).
  static const ui.Color _gold = ui.Color(0xFFFFB84D);

  @override
  Future<void> render({
    required SceneLightKind kind,
    required int width,
    required int height,
    required String outputPath,
  }) async {
    // The drawing, on its recorder.
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    // The picture's own rectangle.
    final rect = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    switch (kind) {
      case SceneLightKind.goldenSweep:
        // The band: a linear gradient running diagonally
        // (down as it runs right, so the crossing light
        // rakes like late sun through a window), clear at
        // both ends, gold at its heart. The band's heart
        // sits at the picture's centre, so the render's
        // travel (from just off one edge to just off the
        // other — scene_command.dart) crosses it fully.
        final paint = ui.Paint()
          ..shader = ui.Gradient.linear(
            ui.Offset(width * 0.18, -height * 0.25),
            ui.Offset(width * 0.82, height * 1.25),
            [
              _gold.withValues(alpha: 0),
              _gold.withValues(alpha: 0.55),
              _gold.withValues(alpha: 0),
            ],
            const [0.0, 0.5, 1.0],
          )
          ..style = ui.PaintingStyle.fill;
        canvas.drawRect(rect, paint);
      case SceneLightKind.warmGlow:
        // The pool: a radial gradient centred a little
        // above the middle (where a scene's subject
        // usually rests), gold at its heart fading to
        // clear at three-quarters of the width.
        final centre = ui.Offset(width * 0.5, height * 0.42);
        final paint = ui.Paint()
          ..shader = ui.Gradient.radial(
            centre,
            width * 0.75,
            [
              _gold.withValues(alpha: 0.45),
              _gold.withValues(alpha: 0.18),
              _gold.withValues(alpha: 0),
            ],
            const [0.0, 0.55, 1.0],
          )
          ..style = ui.PaintingStyle.fill;
        canvas.drawRect(rect, paint);
      case SceneLightKind.none:
        // Never asked for (see the interface): drawing
        // nothing would write a clear picture, which the
        // caller never requests — the case stands only so
        // the switch is whole.
        break;
    }
    // Rasterise and encode, the title_png way.
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    // Release the drawing resources now the bytes are out.
    image.dispose();
    picture.dispose();
    if (byteData == null) {
      throw StateError('Could not encode the light picture.');
    }
    // Write the PNG where the render can read it.
    await File(outputPath).writeAsBytes(byteData.buffer.asUint8List());
  }
}
