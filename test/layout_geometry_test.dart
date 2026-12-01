// layout_geometry_test.dart — WAVE 67: the Clipper Layout
// geometry is pure maths with exact answers: the facecam
// crop inside the source, the cam region's pinned height,
// the gameplay's scaled height and centre-crop — for wide,
// square and portrait sources — plus the already-tall rule
// and the facecam box's own pinning and JSON habits.

import 'package:editor/engine/layout_geometry.dart';
import 'package:editor/models/facecam_box.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('computeLayoutGeometry', () {
    test('a 16:9 source with the default box', () {
      // The headline case: 1280x720, box at 3%/3%, 30%x30%.
      final g = computeLayoutGeometry(
        sourceWidth: 1280,
        sourceHeight: 720,
        box: FacecamBox.defaultBox,
      );
      // The crop: the fractions against the frame's own axes.
      expect(g.cropX, 38); // 0.03 x 1280 = 38.4, rounded
      expect(g.cropY, 22); // 0.03 x 720 = 21.6, rounded
      expect(g.cropW, 384); // 0.30 x 1280
      expect(g.cropH, 216); // 0.30 x 720
      // The cam region: the crop scaled to 1080 wide, keeping
      // the crop's pixel shape — 1080 x 216/384 = 607.5, made
      // even = 608, inside the 320..860 band.
      expect(g.camHeight, 608);
      // The gameplay: the whole frame at 1080 wide is 608
      // tall — it fits its 1312 region whole, no crop.
      expect(g.gameHeight, 1312);
      expect(g.gameScaledHeight, 608);
      expect(g.gameVisibleHeight, 608);
      expect(g.gameCropY, 0);
      // The stack: 608 + 608, the blurred background filling
      // the 704 px below it.
      expect(g.stackHeight, 1216);
    });

    test('a tall cam box pins the cam height at the band top', () {
      // A box covering most of the frame's height: its shape
      // would make a 1822 px cam region — pinned to 860.
      final g = computeLayoutGeometry(
        sourceWidth: 1280,
        sourceHeight: 720,
        box: const FacecamBox(x: 0.03, y: 0.03, w: 0.30, h: 0.90),
      );
      expect(g.cropH, 648);
      expect(g.camHeight, layoutCamMaxHeight);
      expect(g.gameHeight, 1920 - 860);
      // The gameplay still fits whole under it.
      expect(g.gameVisibleHeight, 608);
      expect(g.stackHeight, 860 + 608);
    });

    test('a wide flat cam box pins the cam height at the band '
        'bottom', () {
      // A letterbox cam strip: its shape would make a 68 px
      // cam region — pinned to 320.
      final g = computeLayoutGeometry(
        sourceWidth: 1280,
        sourceHeight: 720,
        box: const FacecamBox(x: 0.03, y: 0.03, w: 0.90, h: 0.10),
      );
      expect(g.cropW, 1152);
      expect(g.cropH, 72);
      expect(g.camHeight, layoutCamMinHeight);
    });

    test('a 4:3 source: the gameplay keeps its whole frame', () {
      final g = computeLayoutGeometry(
        sourceWidth: 1440,
        sourceHeight: 1080,
        box: FacecamBox.defaultBox,
      );
      expect(g.cropW, 432);
      expect(g.cropH, 324);
      // 1080 x 324/432 = 810 exactly.
      expect(g.camHeight, 810);
      // The gameplay at 1080 wide is 810 tall; its region is
      // 1110 — the whole frame shows.
      expect(g.gameScaledHeight, 810);
      expect(g.gameVisibleHeight, 810);
      expect(g.gameCropY, 0);
      expect(g.stackHeight, 1620);
    });

    test('a square source: the gameplay is centre-cropped '
        'into its region', () {
      final g = computeLayoutGeometry(
        sourceWidth: 1000,
        sourceHeight: 1000,
        box: FacecamBox.defaultBox,
      );
      expect(g.cropW, 300);
      expect(g.cropH, 300);
      // A square crop at full width would be 1080 tall —
      // pinned to 860.
      expect(g.camHeight, 860);
      // The gameplay at 1080 wide is 1080 tall; its region is
      // 1060, so 20 px are cropped, 10 from the top.
      expect(g.gameScaledHeight, 1080);
      expect(g.gameVisibleHeight, 1060);
      expect(g.gameCropY, 10);
      // The stack fills the canvas exactly.
      expect(g.stackHeight, 1920);
    });

    test('a 3:4 portrait source: the gameplay is cropped '
        'deeper', () {
      final g = computeLayoutGeometry(
        sourceWidth: 960,
        sourceHeight: 1280,
        box: FacecamBox.defaultBox,
      );
      expect(g.cropW, 288);
      expect(g.cropH, 384);
      expect(g.camHeight, 860);
      // The gameplay at 1080 wide is 1440 tall; 380 px are
      // cropped, 190 from the top.
      expect(g.gameScaledHeight, 1440);
      expect(g.gameVisibleHeight, 1060);
      expect(g.gameCropY, 190);
      expect(g.stackHeight, 1920);
    });

    test('a box hanging off the corner is pinned in first', () {
      // A box placed past the bottom-right: pinned to 0.7/0.7
      // by the box's own clamping before any pixel maths.
      final g = computeLayoutGeometry(
        sourceWidth: 1280,
        sourceHeight: 720,
        box: const FacecamBox(x: 0.9, y: 0.9, w: 0.30, h: 0.30),
      );
      expect(g.cropX, 896); // 0.7 x 1280
      expect(g.cropY, 504); // 0.7 x 720
      expect(g.cropX + g.cropW, lessThanOrEqualTo(1280));
      expect(g.cropY + g.cropH, lessThanOrEqualTo(720));
    });
  });

  group('layoutIsAlreadyTall', () {
    test('the tall shapes refuse', () {
      // Exactly 9:16 standing up.
      expect(layoutIsAlreadyTall(1080, 1920), isTrue);
      expect(layoutIsAlreadyTall(720, 1280), isTrue);
      // Inside the 6% tolerance band (1.70 >= 1.671).
      expect(layoutIsAlreadyTall(1000, 1700), isTrue);
    });

    test('everything else bakes', () {
      // Just outside the band (1.667 < 1.671).
      expect(layoutIsAlreadyTall(1080, 1800), isFalse);
      // Landscape and square and mild portrait.
      expect(layoutIsAlreadyTall(1280, 720), isFalse);
      expect(layoutIsAlreadyTall(1000, 1000), isFalse);
      expect(layoutIsAlreadyTall(960, 1280), isFalse);
      // Unknown sizes are not judged tall.
      expect(layoutIsAlreadyTall(0, 0), isFalse);
      expect(layoutIsAlreadyTall(0, 1920), isFalse);
    });
  });

  group('FacecamBox', () {
    test('the default is the streamer corner', () {
      expect(FacecamBox.defaultBox.x, 0.03);
      expect(FacecamBox.defaultBox.y, 0.03);
      expect(FacecamBox.defaultBox.w, 0.30);
      expect(FacecamBox.defaultBox.h, 0.30);
    });

    test('clamped pins the size, then the position', () {
      // Too big: the size pins to the whole frame, the
      // position to its only possible place.
      final big = const FacecamBox(x: 0.5, y: 0.5, w: 2, h: 2).clamped();
      expect(big.w, 1.0);
      expect(big.h, 1.0);
      expect(big.x, 0.0);
      expect(big.y, 0.0);
      // Too small: the size pins to the sheet's minimum.
      final small =
          const FacecamBox(x: 0.5, y: 0.5, w: 0.01, h: 0.01).clamped();
      expect(small.w, FacecamBox.minSize);
      expect(small.h, FacecamBox.minSize);
      // Off the edge: the position pins so the box fits.
      final off = const FacecamBox(x: 0.95, y: -0.2, w: 0.3, h: 0.3)
          .clamped();
      expect(off.x, 0.7);
      expect(off.y, 0.0);
    });

    test('JSON round-trips, and a legacy or mangled map '
        'loads pinned', () {
      // Round trip.
      const box = FacecamBox(x: 0.1, y: 0.2, w: 0.4, h: 0.25);
      final back = FacecamBox.fromJson(box.toJson());
      expect(back.x, 0.1);
      expect(back.y, 0.2);
      expect(back.w, 0.4);
      expect(back.h, 0.25);
      // A mangled map: a missing field takes the default, a
      // wild one is pinned.
      final mangled = FacecamBox.fromJson(const {'x': 5.0, 'w': 0.5});
      expect(mangled.w, 0.5);
      expect(mangled.x, 0.5); // pinned: 1 - w
      expect(mangled.y, FacecamBox.defaultBox.y);
      expect(mangled.h, FacecamBox.defaultBox.h);
    });

    test('a clip carries the box through JSON, defaulting '
        'when the key is absent', () {
      // The lenient read lives on Clip.fromJson; the full
      // clip round trip is pinned in the model tests — here
      // the box key alone.
      final json = FacecamBox.defaultBox.toJson();
      expect(json.keys, containsAll(['x', 'y', 'w', 'h']));
    });
  });
}
