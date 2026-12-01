// custom_move_test.dart — unit tests for the CUSTOM MOVE
// model work (wave 37, lib/models/motion_track.dart): the
// track's custom flag (round-trip + legacy load), the seed a
// "Make my own move" tap writes, the 9-point place grid and
// its naming, and the byte-identity pins — a custom track
// samples exactly like a named one with the same keys, and a
// named track's JSON is unchanged by the flag's arrival, so
// export arguments (baked from samples) cannot move.

import 'package:editor/models/motion_track.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the custom flag', () {
    test('a plain track is not custom, and neither is a named move', () {
      // The constructor's default.
      expect(const MotionTrack(keys: []).custom, isFalse);
      // The title's named factories write non-custom tracks.
      final slide = titleMoveTrack(
        TitleMove.slideInLeft,
        position: TitlePosition.top,
        windowSeconds: 6,
      )!;
      expect(slide.custom, isFalse);
      // And the sticker's.
      final pop = stickerMoveTrack(
        StickerMove.popIn,
        position: TitlePosition.bottom,
        windowSeconds: 6,
      )!;
      expect(pop.custom, isFalse);
    });

    test('a custom track round-trips with its flag and keys', () {
      const track = MotionTrack(
        custom: true,
        keys: [
          MotionKey(t: 0, x: 0.5, y: 0.12, scale: 1),
          MotionKey(t: 3, x: 0.88, y: 0.88, scale: 1.5, easing: Easing.easeOut),
          MotionKey(t: 6, x: 0.5, y: 0.12, scale: 1),
        ],
      );
      final back = MotionTrack.fromJson(track.toJson());
      expect(back, isNotNull);
      expect(back!.custom, isTrue);
      expect(back.keys.length, 3);
      expect(back.keys[1].x, 0.88);
      expect(back.keys[1].easing, Easing.easeOut);
    });

    test('a named track round-trips still not custom', () {
      final named = titleMoveTrack(
        TitleMove.float,
        position: TitlePosition.center,
        windowSeconds: 4,
      )!;
      final back = MotionTrack.fromJson(named.toJson());
      expect(back, isNotNull);
      expect(back!.custom, isFalse);
      expect(back.keys.length, named.keys.length);
    });

    test('a legacy track (no custom key at all) loads not custom', () {
      // A save from before wave 37: keys, and nothing else.
      final back = MotionTrack.fromJson(const {
        'keys': [
          {'t': 0.0, 'x': 0.5, 'y': 0.12, 'scale': 1.0, 'easing': 'linear'},
          {'t': 0.6, 'x': 0.5, 'y': 0.12, 'scale': 1.0, 'easing': 'linear'},
        ],
      });
      expect(back, isNotNull);
      expect(back!.custom, isFalse);
      expect(back.keys.length, 2);
    });

    test('the settings carry the flag through their round-trips', () {
      // A title whose track is custom keeps it through JSON.
      const seed = MotionTrack(
        custom: true,
        keys: [MotionKey(t: 0, x: 0.5, y: 0.88, scale: 1)],
      );
      const title = TitleSettings(text: 'Hi', motion: seed);
      expect(TitleSettings.fromJson(title.toJson()).motion!.custom, isTrue);
      // And a sticker's.
      const sticker = StickerSettings(emoji: '🔥', motion: seed);
      expect(
        StickerSettings.fromJson(sticker.toJson()).motion!.custom,
        isTrue,
      );
      // A legacy title save whose motion map has no custom key
      // loads with a non-custom track.
      final legacy = TitleSettings.fromJson(const {
        'text': 'Hi',
        'motion': {
          'keys': [
            {'t': 0.0, 'x': 0.5, 'y': 0.12, 'scale': 1.0},
          ],
        },
      });
      expect(legacy.motion, isNotNull);
      expect(legacy.motion!.custom, isFalse);
    });
  });

  group('the seed', () {
    test('two keys, the window\u2019s ends, at the position\u2019s centre', () {
      final seed = customMoveSeed(
        position: TitlePosition.bottom,
        windowSeconds: 10,
      );
      expect(seed.custom, isTrue);
      expect(seed.keys.length, 2);
      // The window's start, resting at the bottom centre.
      expect(seed.keys[0].t, 0);
      expect(seed.keys[0].x, 0.5);
      expect(seed.keys[0].y, 0.88);
      expect(seed.keys[0].scale, 1);
      // The window's end, the same rest — a still.
      expect(seed.keys[1].t, 10);
      expect(seed.keys[1].x, 0.5);
      expect(seed.keys[1].y, 0.88);
      // A still: sampling anywhere gives the resting centre.
      final s = seed.sample(5);
      expect(s.x, 0.5);
      expect(s.y, 0.88);
      expect(s.scale, 1);
    });

    test('the seed follows the position: top rests at the top centre', () {
      final seed = customMoveSeed(
        position: TitlePosition.top,
        windowSeconds: 3,
      );
      expect(seed.keys[0].y, 0.12);
      expect(seed.keys[1].t, 3);
      // The seed's place is a grid point (the middle column).
      expect(movePlaceAt(seed.keys[0].x, seed.keys[0].y), MovePlace.top);
    });

    test('a zero-length window collapses both keys to t=0, safely', () {
      final seed = customMoveSeed(
        position: TitlePosition.center,
        windowSeconds: 0,
      );
      expect(seed.keys.length, 2);
      expect(seed.keys[0].t, 0);
      expect(seed.keys[1].t, 0);
      // The sampler's zero-span guard: no crash, the rest holds.
      expect(seed.sample(0).x, 0.5);
    });
  });

  group('the place grid', () {
    test('the middle column IS the named positions\u2019 mapping', () {
      // The grid's top/centre/bottom are titlePositionCentre's
      // own values — one shelf, not two.
      for (final position in TitlePosition.values) {
        final centre = titlePositionCentre(position);
        final place = switch (position) {
          TitlePosition.top => MovePlace.top,
          TitlePosition.center => MovePlace.centre,
          TitlePosition.bottom => MovePlace.bottom,
        };
        expect(place.x, centre.x, reason: position.name);
        expect(place.y, centre.y, reason: position.name);
      }
    });

    test('the corners apply the same shelf to the x axis', () {
      expect(MovePlace.topLeft.x, 0.12);
      expect(MovePlace.topLeft.y, 0.12);
      expect(MovePlace.topRight.x, 0.88);
      expect(MovePlace.bottomLeft.y, 0.88);
      expect(MovePlace.bottomRight.x, 0.88);
      expect(MovePlace.bottomRight.y, 0.88);
      expect(MovePlace.left.x, 0.12);
      expect(MovePlace.left.y, 0.5);
      expect(MovePlace.right.x, 0.88);
      expect(MovePlace.centre.x, 0.5);
      expect(MovePlace.centre.y, 0.5);
    });

    test('a key on a grid point is named by it', () {
      expect(movePlaceName(0.5, 0.12), 'Top');
      expect(movePlaceName(0.5, 0.5), 'Centre');
      expect(movePlaceName(0.5, 0.88), 'Bottom');
      expect(movePlaceName(0.12, 0.12), 'Top left');
      expect(movePlaceName(0.88, 0.88), 'Bottom right');
      expect(movePlaceName(0.12, 0.5), 'Left');
      expect(movePlaceAt(0.88, 0.12), MovePlace.topRight);
    });

    test('a key off the grid is a Custom place', () {
      // A slide's off-canvas park.
      expect(movePlaceName(-0.55, 0.12), 'Custom place');
      expect(movePlaceAt(-0.55, 0.12), isNull);
      // The float's 3% bob above the centre.
      expect(movePlaceName(0.5, 0.47), 'Custom place');
      // Halfway between two columns matches neither.
      expect(movePlaceName(0.31, 0.5), 'Custom place');
    });

    test('the nearest place is the dialog\u2019s honest fallback', () {
      // Just off the bottom-right corner: still its nearest.
      expect(nearestMovePlace(0.9, 0.95), MovePlace.bottomRight);
      // An off-canvas park's nearest is the edge it slid from.
      expect(nearestMovePlace(-0.55, 0.12), MovePlace.topLeft);
      // A grid point's nearest is itself.
      expect(nearestMovePlace(0.5, 0.5), MovePlace.centre);
    });
  });

  group('byte-identity pins', () {
    test('the custom flag never reaches the sampler', () {
      // The same keys, flagged and not: the export bakes its
      // frames from sample() alone (home_screen's
      // _renderOverlays), so identical samples are identical
      // export arguments.
      const keys = [
        MotionKey(t: 0, x: 0.12, y: 0.12, scale: 1, easing: Easing.easeOut),
        MotionKey(t: 2, x: 0.88, y: 0.88, scale: 1.6, easing: Easing.easeInOut),
        MotionKey(t: 5, x: 0.5, y: 0.5, scale: 1),
      ];
      const plain = MotionTrack(keys: keys);
      const custom = MotionTrack(keys: keys, custom: true);
      for (var t = 0.0; t <= 5.0; t += 0.25) {
        final a = plain.sample(t);
        final b = custom.sample(t);
        expect(b.x, a.x, reason: 'x at $t');
        expect(b.y, a.y, reason: 'y at $t');
        expect(b.scale, a.scale, reason: 'scale at $t');
      }
    });

    test('a named move\u2019s JSON is unchanged by the flag\u2019s arrival', () {
      // The track a named Move writes today, re-read and
      // re-written: the maps are deep-equal, so a project saved
      // before wave 37 and re-saved after it carries the same
      // motion — and bakes the same frames.
      final named = titleMoveTrack(
        TitleMove.slideInLeft,
        position: TitlePosition.top,
        windowSeconds: 6,
      )!;
      final roundTripped = MotionTrack.fromJson(named.toJson())!;
      expect(roundTripped.toJson(), named.toJson());
      // Sample-for-sample identical across the window.
      for (var t = 0.0; t <= 6.0; t += 0.3) {
        final a = named.sample(t);
        final b = roundTripped.sample(t);
        expect(b.x, a.x, reason: 'x at $t');
        expect(b.y, a.y, reason: 'y at $t');
        expect(b.scale, a.scale, reason: 'scale at $t');
      }
    });
  });
}
