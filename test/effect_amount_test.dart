// effect_amount_test.dart — the Effect Amount dose (wave 33):
// Clip.effectAmount as a stored field (round-trip, lenient
// legacy load, range pinning), ClipEffect.chainForAmount's
// per-effect scaling, and EditorState.setEffectAmount's
// clamp + one-undo-step + no-op habits.

import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:flutter_test/flutter_test.dart';

// A plain clip with the given dose stored.
Clip clipWithAmount(int amount) {
  return Clip(
    id: 'a',
    sourcePath: '/videos/a.mp4',
    fileName: 'a.mp4',
    sourceDuration: const Duration(seconds: 10),
    trimStart: Duration.zero,
    trimEnd: const Duration(seconds: 5),
    effect: ClipEffect.vignette,
    effectAmount: amount,
  );
}

void main() {
  group('Clip.effectAmount storage', () {
    test('defaults to 100 (full strength)', () {
      // A clip built without the field — every pre-Amount call
      // site — is at full strength.
      const clip = Clip(
        id: 'a',
        sourcePath: '/videos/a.mp4',
        fileName: 'a.mp4',
        sourceDuration: Duration(seconds: 10),
        trimStart: Duration.zero,
        trimEnd: Duration(seconds: 5),
      );
      expect(clip.effectAmount, 100);
    });

    test('round-trips through JSON with its effect', () {
      final restored = Clip.fromJson(clipWithAmount(40).toJson());
      expect(restored.effectAmount, 40);
      expect(restored.effect, ClipEffect.vignette);
    });

    test('a legacy save without the key loads at 100', () {
      // Saves written before the Amount slider existed carry
      // no 'effectAmount' key; their effects were all applied
      // at full strength.
      final json = clipWithAmount(40).toJson()..remove('effectAmount');
      expect(Clip.fromJson(json).effectAmount, 100);
    });

    test('a stored value outside 0–100 is pinned back in', () {
      final high = clipWithAmount(40).toJson()..['effectAmount'] = 250;
      expect(Clip.fromJson(high).effectAmount, 100);
      final low = clipWithAmount(40).toJson()..['effectAmount'] = -5;
      expect(Clip.fromJson(low).effectAmount, 0);
    });
  });

  group('ClipEffect dose', () {
    test('isDoseable names exactly the four strength effects', () {
      expect(ClipEffect.vignette.isDoseable, isTrue);
      expect(ClipEffect.softBlur.isDoseable, isTrue);
      expect(ClipEffect.extraSharp.isDoseable, isTrue);
      expect(ClipEffect.slowZoom.isDoseable, isTrue);
      expect(ClipEffect.none.isDoseable, isFalse);
      expect(ClipEffect.mirror.isDoseable, isFalse);
      expect(ClipEffect.negative.isDoseable, isFalse);
    });

    test('amount 100 returns the chain exactly as always spelled',
        () {
      // The byte-identity pin: full dose IS the legacy chain.
      for (final effect in ClipEffect.values) {
        expect(effect.chainForAmount(100), effect.chain,
            reason: '$effect at 100');
      }
    });

    test('amount 50 halves each doseable parameter', () {
      expect(ClipEffect.vignette.chainForAmount(50),
          'vignette=PI*0.125');
      expect(
          ClipEffect.softBlur.chainForAmount(50), 'gblur=sigma=0.75');
      expect(ClipEffect.extraSharp.chainForAmount(50),
          'unsharp=7:7:0.75:7:7:0.0');
    });

    test('amount 0 empties every doseable static chain', () {
      expect(ClipEffect.vignette.chainForAmount(0), '');
      expect(ClipEffect.softBlur.chainForAmount(0), '');
      expect(ClipEffect.extraSharp.chainForAmount(0), '');
    });

    test('the binary effects return their chain at any dose', () {
      // Mirror and Negative are on/off: the dose never reaches
      // them, not even 0.
      for (final amount in [0, 30, 100]) {
        expect(ClipEffect.mirror.chainForAmount(amount), 'hflip');
        expect(ClipEffect.negative.chainForAmount(amount), 'negate');
      }
    });

    test('slow zoom and none have no static chain at any dose',
        () {
      // Slow Zoom's chain is animated — the builder composes it
      // from the dose; None is nothing to apply.
      for (final amount in [0, 50, 100]) {
        expect(ClipEffect.slowZoom.chainForAmount(amount), '');
        expect(ClipEffect.none.chainForAmount(amount), '');
      }
    });
  });

  group('setEffectAmount', () {
    // A state holding one clip, built as an initial project so
    // the undo history starts empty.
    EditorState stateWith(Clip clip) {
      return EditorState(initialProject: Project(clips: [clip]));
    }

    test('stores the amount on the named clip, as one undo step',
        () {
      final state = stateWith(clipWithAmount(100));
      state.setEffectAmount('a', 40);
      expect(state.project.clips[0].effectAmount, 40);
      // One Undo takes the whole change back.
      state.undo();
      expect(state.project.clips[0].effectAmount, 100);
    });

    test('the stored amount is clamped to 0–100', () {
      final state = stateWith(clipWithAmount(50));
      state.setEffectAmount('a', 250);
      expect(state.project.clips[0].effectAmount, 100);
      state.setEffectAmount('a', -5);
      expect(state.project.clips[0].effectAmount, 0);
    });

    test('setting the amount the clip already has spends no undo '
        'step', () {
      final state = stateWith(clipWithAmount(100));
      // A fresh clip is at 100: setting 100 again must not push
      // an undo entry (a drag that ends where it started).
      state.setEffectAmount('a', 100);
      expect(state.canUndo, isFalse);
      // And a missing clip is ignored quietly, like the other
      // per-clip setters.
      state.setEffectAmount('nope', 40);
      expect(state.canUndo, isFalse);
    });
  });
}
