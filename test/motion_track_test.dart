// motion_track_test.dart — unit tests for the keyframe motion
// model (lib/models/motion_track.dart): the easing shelf's maths
// at known points, the track's sampling, the JSON round-trips and
// legacy loads, the named Moves' documented keys, and the motion
// field's home on the title and sticker settings.

import 'package:editor/models/motion_track.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('easing shelf', () {
    test('every easing starts at 0 and ends at 1', () {
      for (final easing in Easing.values) {
        // closeTo, not exact: the polynomial forms land within
        // float dust of the exact endpoints (backOut's constants
        // sum to 2.2e-16 off zero).
        expect(easing.apply(0), closeTo(0, 1e-9),
            reason: '${easing.name} at 0');
        expect(easing.apply(1), closeTo(1, 1e-9),
            reason: '${easing.name} at 1');
      }
    });

    test('inputs are clamped to the unit interval', () {
      for (final easing in Easing.values) {
        expect(easing.apply(-0.5), closeTo(0, 1e-9),
            reason: easing.name);
        expect(easing.apply(1.5), closeTo(1, 1e-9),
            reason: easing.name);
      }
    });

    test('linear is the identity', () {
      expect(Easing.linear.apply(0.25), 0.25);
      expect(Easing.linear.apply(0.5), 0.5);
    });

    test('easeIn starts slow: the midpoint is a quarter', () {
      expect(Easing.easeIn.apply(0.5), 0.25);
    });

    test('easeOut starts fast: the midpoint is three quarters', () {
      // The brief's pin: easeOut(0.5) is well past the halfway
      // value — the move covers most of its distance early.
      expect(Easing.easeOut.apply(0.5), 0.75);
      expect(Easing.easeOut.apply(0.5), greaterThan(0.5));
    });

    test('easeInOut is symmetric through the midpoint', () {
      expect(Easing.easeInOut.apply(0.5), 0.5);
      // First half accelerating: below the line.
      expect(Easing.easeInOut.apply(0.25), 0.125);
      // Second half braking: above the line.
      expect(Easing.easeInOut.apply(0.75), 0.875);
    });

    test('backOut overshoots past 1 mid-way, then settles', () {
      // The classic Penner point for the standard constants.
      expect(Easing.backOut.apply(0.5), closeTo(1.0876975, 1e-6));
      expect(Easing.backOut.apply(0.5), greaterThan(1));
    });

    test('bounceOut bounces through its shelf at known points', () {
      // First bounce segment: a plain parabola to 1 at 1/2.75.
      expect(Easing.bounceOut.apply(0.2), closeTo(0.3025, 1e-9));
      // Second segment: the first bounce's floor, 0.75.
      expect(Easing.bounceOut.apply(0.5), closeTo(0.765625, 1e-9));
      // The final segment's floor is 0.984375.
      expect(Easing.bounceOut.apply(0.95), greaterThan(0.98));
      expect(Easing.bounceOut.apply(0.95), lessThan(1));
    });
  });

  group('track sampling', () {
    // A two-key track: from the canvas centre at scale 1 to the
    // top-left quarter at scale 2, over 2 seconds.
    const track = MotionTrack(keys: [
      MotionKey(t: 0, x: 0.5, y: 0.5, scale: 1, easing: Easing.linear),
      MotionKey(t: 2, x: 0.25, y: 0.25, scale: 2, easing: Easing.linear),
    ]);

    test('before the first key, the first key holds', () {
      final s = track.sample(-1);
      expect(s.x, 0.5);
      expect(s.y, 0.5);
      expect(s.scale, 1);
    });

    test('after the last key, the last key holds', () {
      final s = track.sample(9);
      expect(s.x, 0.25);
      expect(s.y, 0.25);
      expect(s.scale, 2);
    });

    test('between keys, the values lerp', () {
      final s = track.sample(1);
      expect(s.x, 0.375);
      expect(s.y, 0.375);
      expect(s.scale, 1.5);
    });

    test('the FROM key\u2019s easing bends the segment', () {
      // The same span with easeOut on the first key: at the
      // halfway TIME the value is three quarters of the way —
      // visibly different from the linear midpoint.
      const eased = MotionTrack(keys: [
        MotionKey(t: 0, x: 0.5, y: 0.5, scale: 1, easing: Easing.easeOut),
        MotionKey(t: 2, x: 0.25, y: 0.25, scale: 2),
      ]);
      final s = eased.sample(1);
      expect(s.x, 0.5 + (0.25 - 0.5) * 0.75);
      expect(s.scale, 1 + (2 - 1) * 0.75);
      expect(s.x, isNot(0.375));
    });

    test('a single key holds everywhere', () {
      const single = MotionTrack(keys: [
        MotionKey(t: 0.4, x: 0.3, y: 0.7, scale: 1.4),
      ]);
      expect(single.sample(0).x, 0.3);
      expect(single.sample(0.4).scale, 1.4);
      expect(single.sample(10).y, 0.7);
    });

    test('an empty track samples as the identity placement', () {
      const empty = MotionTrack(keys: []);
      expect(empty.hasMotion, isFalse);
      final s = empty.sample(1);
      expect(s.x, 0.5);
      expect(s.y, 0.5);
      expect(s.scale, 1);
    });

    test('out-of-order keys sample in time order', () {
      const shuffled = MotionTrack(keys: [
        MotionKey(t: 2, x: 0.25, y: 0.25, scale: 2),
        MotionKey(t: 0, x: 0.5, y: 0.5, scale: 1),
      ]);
      expect(shuffled.sample(1).x, 0.375);
    });
  });

  group('JSON', () {
    test('a key round-trips, easing name included', () {
      const key = MotionKey(
        t: 0.6,
        x: 0.25,
        y: 0.75,
        scale: 1.5,
        easing: Easing.bounceOut,
      );
      final back = MotionKey.fromJson(key.toJson());
      expect(back.t, 0.6);
      expect(back.x, 0.25);
      expect(back.y, 0.75);
      expect(back.scale, 1.5);
      expect(back.easing, Easing.bounceOut);
    });

    test('a track round-trips key for key', () {
      const track = MotionTrack(keys: [
        MotionKey(t: 0, x: -0.55, y: 0.12, scale: 1, easing: Easing.easeOut),
        MotionKey(t: 0.6, x: 0.5, y: 0.12, scale: 1),
      ]);
      final back = MotionTrack.fromJson(track.toJson());
      expect(back, isNotNull);
      expect(back!.keys.length, 2);
      expect(back.keys[0].x, -0.55);
      expect(back.keys[0].easing, Easing.easeOut);
      expect(back.keys[1].t, 0.6);
    });

    test('a null or malformed track reads as no motion', () {
      expect(MotionTrack.fromJson(null), isNull);
      expect(MotionTrack.fromJson('junk'), isNull);
      expect(MotionTrack.fromJson(const <String, dynamic>{}), isNull);
      expect(
        MotionTrack.fromJson(const {
          'keys': ['junk'],
        }),
        isNull,
      );
    });

    test('an unknown easing name falls back to linear', () {
      final key = MotionKey.fromJson(const {
        't': 0.0,
        'x': 0.5,
        'y': 0.5,
        'scale': 1.0,
        'easing': 'wobble',
      });
      expect(key.easing, Easing.linear);
    });
  });

  group('the window maths', () {
    test('whole video is the video\u2019s own length', () {
      expect(titleWindowSeconds(TitleTiming.wholeVideo, 8), 8);
      expect(titleWindowSeconds(TitleTiming.wholeVideo, 0), 0);
    });

    test('the first-seconds windows cap at the video length', () {
      expect(titleWindowSeconds(TitleTiming.first3s, 10), 3);
      expect(titleWindowSeconds(TitleTiming.first3s, 2), 2);
      expect(titleWindowSeconds(TitleTiming.first5s, 4), 4);
    });

    test('the step is a tenth of a second for short windows', () {
      expect(motionSampleStep(6), 0.1);
      expect(motionSampleCount(6), 60);
    });

    test('long windows widen the step to cap at 120 frames', () {
      // A 60-second window would need 600 frames at 0.1s.
      expect(motionSampleStep(60), 0.5);
      expect(motionSampleCount(60), 120);
    });
  });

  group('named title moves', () {
    // The top position's centre, from the shared mapping.
    final top = titlePositionCentre(TitlePosition.top);

    test('the position mapping matches the overlay anchors', () {
      expect(top.x, 0.5);
      expect(top.y, 0.12);
      final center = titlePositionCentre(TitlePosition.center);
      expect(center.x, 0.5);
      expect(center.y, 0.5);
      final bottom = titlePositionCentre(TitlePosition.bottom);
      expect(bottom.x, 0.5);
      expect(bottom.y, 0.88);
    });

    test('still clears the track', () {
      expect(
        titleMoveTrack(
          TitleMove.still,
          position: TitlePosition.top,
          windowSeconds: 6,
        ),
        isNull,
      );
    });

    test('slide in from left starts off-canvas and lands at rest', () {
      final track = titleMoveTrack(
        TitleMove.slideInLeft,
        position: TitlePosition.top,
        windowSeconds: 6,
      )!;
      expect(track.keys.length, 2);
      // Off-canvas left: the centre is more than half a canvas
      // beyond the left edge.
      expect(track.keys[0].t, 0);
      expect(track.keys[0].x, -0.55);
      expect(track.keys[0].y, top.y);
      expect(track.keys[0].easing, Easing.easeOut);
      // Landed at the resting centre after 0.6s.
      expect(track.keys[1].t, 0.6);
      expect(track.keys[1].x, top.x);
      expect(track.keys[1].y, top.y);
      expect(track.keys[1].scale, 1);
    });

    test('slide in from bottom starts below the canvas', () {
      final track = titleMoveTrack(
        TitleMove.slideInBottom,
        position: TitlePosition.center,
        windowSeconds: 6,
      )!;
      expect(track.keys[0].y, 1.55);
      expect(track.keys[0].x, 0.5);
      expect(track.keys[1].t, 0.6);
      expect(track.keys[1].y, 0.5);
    });

    test('grow in scales from 0.3 with the back-out overshoot', () {
      final track = titleMoveTrack(
        TitleMove.growIn,
        position: TitlePosition.bottom,
        windowSeconds: 6,
      )!;
      expect(track.keys[0].scale, 0.3);
      expect(track.keys[0].easing, Easing.backOut);
      expect(track.keys[1].t, 0.5);
      expect(track.keys[1].scale, 1);
      // It never moves: both keys sit at the resting centre.
      expect(track.keys[0].x, track.keys[1].x);
      expect(track.keys[0].y, track.keys[1].y);
    });

    test('slide out leaves over the window\u2019s last 0.6 seconds', () {
      final track = titleMoveTrack(
        TitleMove.slideOutRight,
        position: TitlePosition.top,
        windowSeconds: 5,
      )!;
      // At rest until the last 0.6s...
      expect(track.keys[0].t, 5 - 0.6);
      expect(track.keys[0].x, top.x);
      expect(track.keys[0].easing, Easing.easeIn);
      // ...then off-canvas right at the window's end.
      expect(track.keys[1].t, 5);
      expect(track.keys[1].x, 1.55);
    });

    test('slide out on a very short window starts at once', () {
      final track = titleMoveTrack(
        TitleMove.slideOutRight,
        position: TitlePosition.top,
        windowSeconds: 0.4,
      )!;
      expect(track.keys[0].t, 0);
      expect(track.keys[1].t, 0.4);
    });

    test('float bobs up 3% of the height and comes back', () {
      final track = titleMoveTrack(
        TitleMove.float,
        position: TitlePosition.center,
        windowSeconds: 4,
      )!;
      expect(track.keys.length, 3);
      expect(track.keys[0].t, 0);
      expect(track.keys[0].y, 0.5);
      expect(track.keys[1].t, 2);
      expect(track.keys[1].y, 0.5 - 0.03);
      expect(track.keys[1].easing, Easing.easeInOut);
      expect(track.keys[2].t, 4);
      expect(track.keys[2].y, 0.5);
    });

    test('a zero-length window collapses every key to t=0', () {
      final track = titleMoveTrack(
        TitleMove.slideInLeft,
        position: TitlePosition.top,
        windowSeconds: 0,
      )!;
      for (final key in track.keys) {
        expect(key.t, 0);
      }
    });
  });

  group('named sticker moves', () {
    test('pop in scales from 0.3 with back-out over 0.45s', () {
      final track = stickerMoveTrack(
        StickerMove.popIn,
        position: TitlePosition.bottom,
        windowSeconds: 6,
      )!;
      expect(track.keys[0].scale, 0.3);
      expect(track.keys[0].easing, Easing.backOut);
      expect(track.keys[1].t, 0.45);
      expect(track.keys[1].scale, 1);
    });

    test('slide in from bottom and float mirror the title moves', () {
      final slide = stickerMoveTrack(
        StickerMove.slideInBottom,
        position: TitlePosition.top,
        windowSeconds: 6,
      )!;
      expect(slide.keys[0].y, 1.55);
      expect(slide.keys[1].t, 0.6);
      final bob = stickerMoveTrack(
        StickerMove.float,
        position: TitlePosition.center,
        windowSeconds: 4,
      )!;
      expect(bob.keys.length, 3);
      expect(bob.keys[1].y, 0.5 - 0.03);
    });

    test('still clears the track', () {
      expect(
        stickerMoveTrack(
          StickerMove.still,
          position: TitlePosition.top,
          windowSeconds: 6,
        ),
        isNull,
      );
    });
  });

  group('named overlay moves', () {
    // An overlay resting at a free place, off the title's
    // shelf: the moves author against THIS centre (wave 52 —
    // the track stays absolute, the resting centre is the
    // anchor it is authored from).
    const cx = 0.3;
    const cy = 0.7;

    test('still clears the track', () {
      expect(
        overlayMoveTrack(
          OverlayMove.still,
          centreX: cx,
          centreY: cy,
          windowSeconds: 6,
        ),
        isNull,
      );
    });

    test('slide in from left parks off-canvas at the resting height', () {
      final track = overlayMoveTrack(
        OverlayMove.slideInLeft,
        centreX: cx,
        centreY: cy,
        windowSeconds: 6,
      )!;
      expect(track.keys.length, 2);
      // Parked off-canvas left, at the RESTING height — not
      // the title shelf's.
      expect(track.keys[0].t, 0);
      expect(track.keys[0].x, -0.55);
      expect(track.keys[0].y, cy);
      expect(track.keys[0].easing, Easing.easeOut);
      // Landed at the resting centre after 0.6s.
      expect(track.keys[1].t, 0.6);
      expect(track.keys[1].x, cx);
      expect(track.keys[1].y, cy);
      expect(track.keys[1].scale, 1);
    });

    test('slide in from bottom parks below the resting column', () {
      final track = overlayMoveTrack(
        OverlayMove.slideInBottom,
        centreX: cx,
        centreY: cy,
        windowSeconds: 6,
      )!;
      expect(track.keys[0].x, cx);
      expect(track.keys[0].y, 1.55);
      expect(track.keys[1].t, 0.6);
      expect(track.keys[1].x, cx);
      expect(track.keys[1].y, cy);
    });

    test('grow in scales from 0.3 with the back-out overshoot', () {
      final track = overlayMoveTrack(
        OverlayMove.growIn,
        centreX: cx,
        centreY: cy,
        windowSeconds: 6,
      )!;
      expect(track.keys[0].scale, 0.3);
      expect(track.keys[0].easing, Easing.backOut);
      expect(track.keys[1].t, 0.5);
      expect(track.keys[1].scale, 1);
      // It never moves: both keys sit at the resting centre.
      expect(track.keys[0].x, cx);
      expect(track.keys[0].y, cy);
      expect(track.keys[1].x, cx);
      expect(track.keys[1].y, cy);
    });

    test('slide out leaves over the window\u2019s last 0.6 seconds', () {
      final track = overlayMoveTrack(
        OverlayMove.slideOutRight,
        centreX: cx,
        centreY: cy,
        windowSeconds: 5,
      )!;
      // At rest until the last 0.6s...
      expect(track.keys[0].t, 5 - 0.6);
      expect(track.keys[0].x, cx);
      expect(track.keys[0].easing, Easing.easeIn);
      // ...then off-canvas right at the window's end.
      expect(track.keys[1].t, 5);
      expect(track.keys[1].x, 1.55);
      expect(track.keys[1].y, cy);
    });

    test('float bobs up 3% of the height and comes back', () {
      final track = overlayMoveTrack(
        OverlayMove.float,
        centreX: cx,
        centreY: cy,
        windowSeconds: 4,
      )!;
      expect(track.keys.length, 3);
      expect(track.keys[0].t, 0);
      expect(track.keys[0].y, cy);
      expect(track.keys[1].t, 2);
      expect(track.keys[1].y, cy - 0.03);
      expect(track.keys[1].easing, Easing.easeInOut);
      expect(track.keys[2].t, 4);
      expect(track.keys[2].y, cy);
    });

    test('key times clamp into a short window', () {
      // A 0.3s window: the slide-in's 0.6s travel lands at
      // the window's end, never past it.
      final track = overlayMoveTrack(
        OverlayMove.slideInLeft,
        centreX: cx,
        centreY: cy,
        windowSeconds: 0.3,
      )!;
      expect(track.keys[0].t, 0);
      expect(track.keys[1].t, 0.3);
      // And the sampler still walks the whole journey.
      expect(track.sample(0.3).x, cx);
    });

    test('the custom seed rests at an arbitrary centre', () {
      // The overlay's seed (wave 52): two still keys at the
      // given centre, marked custom — the title seed's shape
      // at a point no title position names.
      final seed = customMoveSeedAtCentre(
        centreX: cx,
        centreY: cy,
        windowSeconds: 4,
      );
      expect(seed.custom, isTrue);
      expect(seed.keys.length, 2);
      expect(seed.keys[0].t, 0);
      expect(seed.keys[0].x, cx);
      expect(seed.keys[0].y, cy);
      expect(seed.keys[0].scale, 1);
      expect(seed.keys[1].t, 4);
      expect(seed.keys[1].x, cx);
      expect(seed.keys[1].y, cy);
    });
  });

  group('the settings carry the track', () {
    // A small authored track to ride the round-trips.
    const track = MotionTrack(keys: [
      MotionKey(t: 0, x: -0.55, y: 0.12, scale: 1, easing: Easing.easeOut),
      MotionKey(t: 0.6, x: 0.5, y: 0.12, scale: 1),
    ]);

    test('a title\u2019s track survives the JSON round-trip', () {
      const title = TitleSettings(text: 'Hi', motion: track);
      final back = TitleSettings.fromJson(title.toJson());
      expect(back.motion, isNotNull);
      expect(back.motion!.keys.length, 2);
      expect(back.motion!.keys[0].easing, Easing.easeOut);
    });

    test('a title without a track writes null and loads null', () {
      const title = TitleSettings(text: 'Hi');
      expect(title.toJson()['motion'], isNull);
      expect(TitleSettings.fromJson(title.toJson()).motion, isNull);
    });

    test('a legacy title (no motion key at all) loads with none', () {
      final back = TitleSettings.fromJson(const {'text': 'Hi'});
      expect(back.motion, isNull);
    });

    test('copyWith sets, keeps and clears the track', () {
      const title = TitleSettings(text: 'Hi');
      final moved = title.copyWith(motion: track);
      expect(moved.motion, isNotNull);
      // An unrelated copy keeps the track.
      expect(moved.copyWith(text: 'Yo').motion, isNotNull);
      // The clearing copy drops it.
      expect(moved.copyWith(clearMotion: true).motion, isNull);
    });

    test('a sticker\u2019s track survives the JSON round-trip', () {
      const sticker = StickerSettings(emoji: '🔥', motion: track);
      final back = StickerSettings.fromJson(sticker.toJson());
      expect(back.motion, isNotNull);
      expect(back.motion!.keys[1].t, 0.6);
      // A legacy sticker save (an emoji, no motion key at all —
      // fromJson has always required the emoji) loads still.
      expect(
        StickerSettings.fromJson(const {'emoji': '🔥'}).motion,
        isNull,
      );
      expect(sticker.copyWith(clearMotion: true).motion, isNull);
    });

    test('a whole project carries both tracks through JSON', () {
      final project = Project(
        clips: const [],
        title: const TitleSettings(text: 'Hi', motion: track),
        sticker: const StickerSettings(emoji: '🔥', motion: track),
      );
      final back = Project.fromJson(project.toJson());
      expect(back.title.motion!.keys.length, 2);
      expect(back.sticker.motion!.keys.length, 2);
    });
  });
}
