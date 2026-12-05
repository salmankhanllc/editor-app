// scene_settings_test.dart — WAVE 79 model proof: the
// 3D Photo Scene's pure decisions — the legal framing
// box every camera key is clamped into, the preset
// tracks written as keyframes (sampled through the
// motion track's own sampler, the way the render's
// expressions mirror it), the parallax rate transform,
// the four style bundles, the spoken duration cap, and
// the limits line's words.

import 'package:editor/models/motion_track.dart';
import 'package:editor/models/scene_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the legal framing box', () {
    test('at the whole photo the centre is pinned to the middle', () {
      // Zoom 1 shows everything: the only legal centre
      // is the photo's centre.
      final box = sceneCentreBox(1);
      expect(box.min, 0.5);
      expect(box.max, 0.5);
    });

    test('the box widens with the zoom', () {
      // At 2x the window is half the photo: the centre
      // may roam the middle half. At the deepest zoom
      // (2.5) the window is 40% wide.
      expect(sceneCentreBox(2).min, 0.25);
      expect(sceneCentreBox(2).max, 0.75);
      expect(sceneCentreBox(2.5).min, closeTo(0.2, 1e-9));
      expect(sceneCentreBox(2.5).max, closeTo(0.8, 1e-9));
    });

    test('a key is clamped into its zoom box on both axes', () {
      // A wild key: zoom past the cap, centre in the
      // corners. The clamp caps the zoom at 2.5 and pins
      // the centre into that zoom's box (0.2..0.8).
      final key = clampSceneCameraKey(
        const MotionKey(t: 1, x: 0, y: 1, scale: 4),
      );
      expect(key.scale, sceneMaxZoom);
      expect(key.x, closeTo(0.2, 1e-9));
      expect(key.y, closeTo(0.8, 1e-9));
      // Time and easing pass through untouched.
      expect(key.t, 1);
    });

    test('a zoom under 1 is lifted to the whole photo', () {
      // Nothing exists outside the photo: a "zoom out
      // past it" key becomes the whole photo, centred.
      final key = clampSceneCameraKey(
        const MotionKey(t: 0, x: 0.3, y: 0.7, scale: 0.5),
      );
      expect(key.scale, 1);
      expect(key.x, 0.5);
      expect(key.y, 0.5);
    });
  });

  group('the preset tracks', () {
    test('Slow Push travels from the whole photo inward', () {
      // Strength 0.5 buys a travel of 0.35: the zoom
      // runs 1 → 1.35, centred throughout.
      final track = scenePresetTrack(
        SceneCameraPreset.slowPush,
        strength: 0.5,
        durationSeconds: 4,
      );
      expect(track.keys.length, 2);
      final start = track.sample(0);
      expect(start.scale, 1);
      expect(start.x, 0.5);
      final end = track.sample(4);
      expect(end.scale, closeTo(1.35, 1e-9));
      expect(end.x, 0.5);
      expect(end.y, 0.5);
      // Halfway, the ease-in-out is at its own halfway:
      // the zoom stands halfway along the travel.
      final mid = track.sample(2);
      expect(mid.scale, closeTo(1.175, 1e-6));
    });

    test('Pull Back is the same span run backwards', () {
      final track = scenePresetTrack(
        SceneCameraPreset.pullBack,
        strength: 0.5,
        durationSeconds: 4,
      );
      expect(track.sample(0).scale, closeTo(1.35, 1e-9));
      expect(track.sample(4).scale, 1);
    });

    test('the pans travel edge to edge at a steady zoom', () {
      // Pan Left: the window starts at the photo's right
      // edge (centre at the box max) and ends at its
      // left, at zoom 1 + 0.6 * travel = 1.21, whose box
      // is (1/(2*1.21), 1 - that) = (0.4132…, 0.5867…).
      final track = scenePresetTrack(
        SceneCameraPreset.panLeft,
        strength: 0.5,
        durationSeconds: 4,
      );
      final zoom = 1 + 0.6 * 0.35;
      final start = track.sample(0);
      expect(start.scale, closeTo(zoom, 1e-9));
      expect(start.x, closeTo(1 - 1 / (2 * zoom), 1e-9));
      final end = track.sample(4);
      expect(end.x, closeTo(1 / (2 * zoom), 1e-9));
      expect(end.y, 0.5);
      // Pan Right is the mirror.
      final right = scenePresetTrack(
        SceneCameraPreset.panRight,
        strength: 0.5,
        durationSeconds: 4,
      );
      expect(right.sample(0).x, closeTo(1 / (2 * zoom), 1e-9));
      expect(right.sample(4).x, closeTo(1 - 1 / (2 * zoom), 1e-9));
    });

    test('Ken Burns pushes while drifting up-left', () {
      final track = scenePresetTrack(
        SceneCameraPreset.kenBurns,
        strength: 0.5,
        durationSeconds: 4,
      );
      final end = track.sample(4);
      expect(end.scale, closeTo(1 + 0.8 * 0.35, 1e-9));
      expect(end.x, 0.42);
      expect(end.y, 0.44);
    });

    test('strength scales the travel, pinned at both ends', () {
      // No strength still moves a little (0.1); full
      // strength travels 0.6; past the ends it pins.
      expect(scenePresetTravel(0), 0.1);
      expect(scenePresetTravel(1), closeTo(0.6, 1e-9));
      expect(scenePresetTravel(2), closeTo(0.6, 1e-9));
      expect(scenePresetTravel(-1), 0.1);
    });

    test('every preset key is legal at every moment', () {
      // The interpolation-safety promise: sampling any
      // preset densely, the view never leaves its box.
      for (final preset in SceneCameraPreset.values) {
        final track = scenePresetTrack(
          preset,
          strength: 1,
          durationSeconds: 5,
        );
        for (var i = 0; i <= 50; i++) {
          final v = track.sample(i / 10);
          final box = sceneCentreBox(v.scale);
          expect(v.x, inInclusiveRange(box.min - 1e-9, box.max + 1e-9),
              reason: '$preset at ${i / 10}s: x ${v.x} at zoom ${v.scale}');
          expect(v.y, inInclusiveRange(box.min - 1e-9, box.max + 1e-9),
              reason: '$preset at ${i / 10}s: y ${v.y} at zoom ${v.scale}');
          expect(v.scale, inInclusiveRange(1, sceneMaxZoom));
        }
      }
    });
  });

  group('recorded tracks', () {
    test('the recorded track wins over the preset, clamped', () {
      // A recorded key outside the box comes back legal.
      const settings = SceneSettings(
        cameraTrack: MotionTrack(
          custom: true,
          keys: [MotionKey(t: 0, x: 0, y: 0, scale: 3)],
        ),
      );
      final track = sceneCameraTrack(settings, 5);
      expect(track.keys.single.scale, sceneMaxZoom);
      expect(track.keys.single.x, closeTo(0.2, 1e-9));
    });

    test('a whole track clamps key by key, keeping its shape', () {
      final track = clampSceneCameraTrack(
        const MotionTrack(keys: [
          MotionKey(t: 0, x: 0.5, y: 0.5, scale: 1),
          MotionKey(t: 2, x: 0.9, y: 0.1, scale: 2),
        ]),
      );
      expect(track.keys.length, 2);
      // The second key at zoom 2: the box is 0.25..0.75.
      expect(track.keys[1].x, 0.75);
      expect(track.keys[1].y, 0.25);
      expect(track.keys[1].t, 2);
    });
  });

  group('parallax', () {
    test('the background rate runs 1 down to 0.45', () {
      expect(sceneBackgroundRate(0), 1);
      expect(sceneBackgroundRate(0.5), closeTo(0.725, 1e-9));
      expect(sceneBackgroundRate(1), closeTo(0.45, 1e-9));
      // Past the ends it pins.
      expect(sceneBackgroundRate(2), closeTo(0.45, 1e-9));
    });

    test('a layer track pulls every key toward rest by the rate', () {
      // A push to 1.35 with a drift to (0.42, 0.44): at
      // rate 0.45 the layer's end is rest + 0.45 of the
      // way there on every channel.
      final track = sceneLayerTrack(
        scenePresetTrack(
          SceneCameraPreset.kenBurns,
          strength: 0.5,
          durationSeconds: 4,
        ),
        0.45,
      );
      final end = track.keys.last;
      expect(end.scale, closeTo(1 + 0.28 * 0.45, 1e-9));
      expect(end.x, closeTo(0.5 + (0.42 - 0.5) * 0.45, 1e-9));
      expect(end.y, closeTo(0.5 + (0.44 - 0.5) * 0.45, 1e-9));
      // Times and easings pass through.
      expect(end.t, 4);
      expect(end.easing, Easing.easeInOut);
    });

    test('the transform commutes with sampling', () {
      // The render's promise: sampling the pulled track
      // at any moment equals pulling the sampled view —
      // so the layer's travel is the rate times the
      // camera's at EVERY moment, not just at the keys.
      final camera = scenePresetTrack(
        SceneCameraPreset.kenBurns,
        strength: 0.8,
        durationSeconds: 6,
      );
      final layer = sceneLayerTrack(camera, 0.45);
      for (final t in [0.0, 1.3, 3.0, 4.7, 6.0]) {
        final c = camera.sample(t);
        final l = layer.sample(t);
        expect(l.scale, closeTo(1 + (c.scale - 1) * 0.45, 1e-9),
            reason: 'scale at $t');
        expect(l.x, closeTo(0.5 + (c.x - 0.5) * 0.45, 1e-9),
            reason: 'x at $t');
        expect(l.y, closeTo(0.5 + (c.y - 0.5) * 0.45, 1e-9),
            reason: 'y at $t');
      }
    });

    test('the blur decision: focus wears the full sigma, depth softens', () {
      // Focus on: the caller's full sigma, whatever the depth.
      expect(
        sceneBackgroundBlurSigma(
          focusPerson: true,
          depth: 0.2,
          focusSigma: 23,
        ),
        23,
      );
      // No focus: depth's own softening, 8 at full depth.
      expect(
        sceneBackgroundBlurSigma(
          focusPerson: false,
          depth: 1,
          focusSigma: 23,
        ),
        8,
      );
      expect(
        sceneBackgroundBlurSigma(
          focusPerson: false,
          depth: 0,
          focusSigma: 23,
        ),
        0,
      );
    });
  });

  group('the styles', () {
    test('each style is a bundle of real control values', () {
      // Documentary: gentle push, depth, focus, no light,
      // the muted grade.
      final doc = sceneStyleSettings(SceneStyle.documentary);
      expect(doc.cameraPreset, SceneCameraPreset.slowPush);
      expect(doc.strength, 0.5);
      expect(doc.depth, 0.6);
      expect(doc.focusPerson, isTrue);
      expect(doc.light, SceneLightKind.none);
      expect(doc.grade, SceneGrade.documentary);
      expect(doc.cameraTrack, isNull);
      // Golden Hour: the drift, the sweep, the warm grade.
      final gold = sceneStyleSettings(SceneStyle.goldenHour);
      expect(gold.cameraPreset, SceneCameraPreset.kenBurns);
      expect(gold.light, SceneLightKind.goldenSweep);
      expect(gold.grade, SceneGrade.goldenHour);
      expect(gold.focusPerson, isTrue);
      // Noir: black-and-white, no light, no focus.
      final noir = sceneStyleSettings(SceneStyle.noir);
      expect(noir.grade, SceneGrade.noir);
      expect(noir.light, SceneLightKind.none);
      expect(noir.focusPerson, isFalse);
      // Clean: pull back, the steady glow, the clean grade.
      final clean = sceneStyleSettings(SceneStyle.clean);
      expect(clean.cameraPreset, SceneCameraPreset.pullBack);
      expect(clean.light, SceneLightKind.warmGlow);
      expect(clean.grade, SceneGrade.clean);
    });
  });

  group('the spoken limits', () {
    test('the duration cap is a minute, and zero is refused', () {
      expect(sceneDurationAllowed(const Duration(seconds: 60)), isTrue);
      expect(sceneDurationAllowed(const Duration(seconds: 61)), isFalse);
      expect(sceneDurationAllowed(Duration.zero), isFalse);
      expect(sceneDurationAllowed(const Duration(seconds: 5)), isTrue);
    });

    test('the limits line speaks the cap, the zoom and the size', () {
      final text = sceneLimitsText(
        duration: const Duration(seconds: 5),
        photoWidth: 800,
        photoHeight: 600,
        hasPerson: true,
      );
      expect(text, contains('5 seconds'));
      expect(text, contains('up to 60'));
      expect(text, contains('2.5\u00d7'));
      // The photo's own size stands next to the advice.
      expect(text, contains('800\u00d7600'));
      expect(text, contains('$sceneRecommendedLongSide or more'));
      // The depth honesty: layer order, not estimation.
      expect(text, contains('Depth comes from the layers'));
    });

    test('the limits line without a person says the scene is one picture',
        () {
      final text = sceneLimitsText(
        duration: const Duration(seconds: 5),
        photoWidth: 0,
        photoHeight: 0,
        hasPerson: false,
      );
      expect(text, contains('moves as one picture'));
      // An unknown size prints no size advice.
      expect(text, isNot(contains('This photo is')));
    });

    test('the outcome note names the landing', () {
      expect(sceneOutcomeNote(inEditor: true), contains('3D scene made'));
      expect(sceneOutcomeNote(inEditor: false), contains('3D scene made'));
    });
  });
}
