// overlay_settings_test.dart — the picture-in-picture overlay
// model (wave 29): the defaults (off, no file), the JSON
// round-trip (including a null "to the end" length), the
// lenient legacy load (a project save with no 'overlay' key),
// the range pinning, the window maths, and the state's
// one-undo-step setter.

import 'package:editor/models/motion_track.dart';
import 'package:editor/models/overlay_settings.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OverlaySettings', () {
    test('defaults: off, no file, bottom right, 30%, solid, '
        'from zero, to the end', () {
      const overlay = OverlaySettings();
      expect(overlay.enabled, isFalse);
      expect(overlay.sourcePath, isNull);
      expect(overlay.isImage, isFalse);
      expect(overlay.position, OverlayPosition.bottomRight);
      expect(overlay.sizePercent, 30);
      expect(overlay.opacity, 100);
      expect(overlay.startSeconds, 0);
      expect(overlay.durationSeconds, isNull);
      // Off and fileless: never used.
      expect(overlay.isUsed, isFalse);
    });

    test('isUsed needs both the switch and a file', () {
      // On with a file: used.
      expect(
        const OverlaySettings(enabled: true, sourcePath: '/m/ov.mp4')
            .isUsed,
        isTrue,
      );
      // On without a file: not used.
      expect(const OverlaySettings(enabled: true).isUsed, isFalse);
      // A file without the switch: not used.
      expect(
        const OverlaySettings(sourcePath: '/m/ov.mp4').isUsed,
        isFalse,
      );
    });

    test('JSON round-trip keeps every field', () {
      const overlay = OverlaySettings(
        enabled: true,
        sourcePath: '/media/ov.mp4',
        isImage: false,
        position: OverlayPosition.topLeft,
        sizePercent: 45,
        opacity: 60,
        startSeconds: 1.5,
        durationSeconds: 2.25,
      );
      final back = OverlaySettings.fromJson(overlay.toJson());
      expect(back, overlay);
    });

    test('JSON round-trip keeps a null length null (to the end)',
        () {
      const overlay = OverlaySettings(
        enabled: true,
        sourcePath: '/media/pic.png',
        isImage: true,
      );
      final json = overlay.toJson();
      expect(json['durationSeconds'], isNull);
      final back = OverlaySettings.fromJson(json);
      expect(back, overlay);
      expect(back.durationSeconds, isNull);
    });

    test('an empty map loads as the defaults (lenient load)', () {
      expect(
        OverlaySettings.fromJson(const {}),
        const OverlaySettings(),
      );
      // An unknown position name falls back to the default spot.
      expect(
        OverlaySettings.fromJson(const {'position': 'somewhere'})
            .position,
        OverlayPosition.bottomRight,
      );
    });

    test('clamped pins every range', () {
      const wild = OverlaySettings(
        sizePercent: 200,
        opacity: 150,
        startSeconds: -5,
        durationSeconds: 0.01,
      );
      final pinned = wild.clamped();
      expect(pinned.sizePercent, OverlaySettings.sizeMax);
      expect(pinned.opacity, 100);
      expect(pinned.startSeconds, 0);
      expect(pinned.durationSeconds, OverlaySettings.durationMin);
      // The low ends pin too, and a null length stays null.
      expect(
        const OverlaySettings(sizePercent: 1).clamped().sizePercent,
        OverlaySettings.sizeMin,
      );
      expect(
        const OverlaySettings().clamped().durationSeconds,
        isNull,
      );
    });

    test('endSeconds: start + length, pinned to the video end',
        () {
      // A plain window.
      expect(
        const OverlaySettings(startSeconds: 2, durationSeconds: 3)
            .endSeconds(10),
        5,
      );
      // To the end: the video's own end.
      expect(
        const OverlaySettings(startSeconds: 2).endSeconds(10),
        10,
      );
      // A length running past the end stops at the end.
      expect(
        const OverlaySettings(startSeconds: 8, durationSeconds: 20)
            .endSeconds(10),
        10,
      );
    });

    test('chroma defaults: off, green, strength 40', () {
      const overlay = OverlaySettings();
      expect(overlay.chromaEnabled, isFalse);
      expect(overlay.chromaColor, ChromaColor.green);
      expect(overlay.chromaStrength, 40);
      expect(
        overlay.chromaStrength,
        OverlaySettings.chromaStrengthDefault,
      );
    });

    test('chroma fields round-trip through JSON', () {
      const overlay = OverlaySettings(
        enabled: true,
        sourcePath: '/media/ov.mp4',
        chromaEnabled: true,
        chromaColor: ChromaColor.blue,
        chromaStrength: 75,
      );
      final back = OverlaySettings.fromJson(overlay.toJson());
      expect(back, overlay);
      expect(back.chromaColor, ChromaColor.blue);
      expect(back.chromaStrength, 75);
    });

    test('a save with no chroma keys loads the key off, green, '
        '40 (lenient legacy load)', () {
      // A wave-29 save: the full map minus the chroma keys.
      final json = const OverlaySettings(
        enabled: true,
        sourcePath: '/media/ov.mp4',
      ).toJson()
        ..remove('chromaEnabled')
        ..remove('chromaColor')
        ..remove('chromaStrength');
      final back = OverlaySettings.fromJson(json);
      expect(back.chromaEnabled, isFalse);
      expect(back.chromaColor, ChromaColor.green);
      expect(back.chromaStrength, 40);
      // An unknown screen colour falls back to green.
      expect(
        OverlaySettings.fromJson(const {'chromaColor': 'pink'})
            .chromaColor,
        ChromaColor.green,
      );
    });

    test('blend defaults to Normal, plain as it always was',
        () {
      const overlay = OverlaySettings();
      expect(overlay.blend, OverlayBlend.normal);
      // The panel's words for the three choices.
      expect(OverlayBlend.normal.label, 'Normal');
      expect(OverlayBlend.multiply.label, 'Multiply');
      expect(OverlayBlend.screen.label, 'Screen');
    });

    test('blend round-trips through JSON', () {
      for (final blend in OverlayBlend.values) {
        final overlay = OverlaySettings(
          enabled: true,
          sourcePath: '/media/ov.mp4',
          blend: blend,
        );
        final back = OverlaySettings.fromJson(overlay.toJson());
        expect(back, overlay);
        expect(back.blend, blend);
      }
    });

    test('a save with no blend key loads Normal, and an '
        'unknown mix falls back to Normal (lenient legacy '
        'load)', () {
      // A wave-43 save: the full map minus the blend key.
      final json = const OverlaySettings(
        enabled: true,
        sourcePath: '/media/ov.mp4',
        blend: OverlayBlend.multiply,
      ).toJson()
        ..remove('blend');
      expect(
        OverlaySettings.fromJson(json).blend,
        OverlayBlend.normal,
      );
      // An unknown mix name falls back to plain Normal.
      expect(
        OverlaySettings.fromJson(const {'blend': 'overlay'})
            .blend,
        OverlayBlend.normal,
      );
    });

    test('clamped carries the blend through untouched', () {
      expect(
        const OverlaySettings(blend: OverlayBlend.screen)
            .clamped()
            .blend,
        OverlayBlend.screen,
      );
    });

    test('clamped pins the chroma strength to 0–100', () {
      expect(
        const OverlaySettings(chromaStrength: 250)
            .clamped()
            .chromaStrength,
        OverlaySettings.chromaStrengthMax,
      );
      expect(
        const OverlaySettings(chromaStrength: -5)
            .clamped()
            .chromaStrength,
        OverlaySettings.chromaStrengthMin,
      );
    });

    test('the similarity line: 0 → 0.01, 40 → 0.186, '
        '100 → 0.45 (the measured cap)', () {
      // The floor is the filter's own near-nothing value.
      expect(OverlaySettings.chromaSimilarityFor(0), 0.01);
      // The default strength lands in the band measured to
      // key both pure and imperfect screens cleanly.
      expect(
        OverlaySettings.chromaSimilarityFor(40),
        closeTo(0.186, 1e-9),
      );
      // The cap is the strongest pull measured to leave a
      // saturated non-screen colour whole (erosion began at
      // similarity 0.52 in the ffmpeg measurement).
      expect(
        OverlaySettings.chromaSimilarityFor(100),
        closeTo(0.45, 1e-9),
      );
    });

    test('copyWith: clearSource drops the file, clearDuration '
        'restores to-the-end', () {
      const overlay = OverlaySettings(
        enabled: true,
        sourcePath: '/m/ov.mp4',
        durationSeconds: 2,
      );
      final noFile = overlay.copyWith(clearSource: true);
      expect(noFile.sourcePath, isNull);
      expect(noFile.enabled, isTrue);
      final toEnd = overlay.copyWith(clearDuration: true);
      expect(toEnd.durationSeconds, isNull);
      expect(toEnd.sourcePath, '/m/ov.mp4');
    });

    // The wave-52 motion track: a small authored slide to
    // ride the round-trips.
    const moveTrack = MotionTrack(keys: [
      MotionKey(t: 0, x: -0.55, y: 0.88, scale: 1, easing: Easing.easeOut),
      MotionKey(t: 0.6, x: 0.88, y: 0.88, scale: 1),
    ]);

    test('the motion track defaults to none', () {
      expect(const OverlaySettings().motion, isNull);
      // And no-move writes the key as null (the shape never
      // depends on the choice).
      expect(const OverlaySettings().toJson()['motion'], isNull);
    });

    test('the motion track survives the JSON round-trip', () {
      const overlay = OverlaySettings(
        enabled: true,
        sourcePath: '/media/ov.mp4',
        motion: moveTrack,
      );
      final back = OverlaySettings.fromJson(overlay.toJson());
      expect(back, overlay);
      expect(back.motion!.keys.length, 2);
      expect(back.motion!.keys[0].easing, Easing.easeOut);
      expect(back.motion!.keys[1].x, 0.88);
    });

    test('a save with no motion key loads with no move', () {
      // A pre-wave-52 save: the full overlay map minus the
      // key.
      final json = const OverlaySettings(enabled: true).toJson()
        ..remove('motion');
      expect(OverlaySettings.fromJson(json).motion, isNull);
    });

    test('a damaged motion key loads as no move, never a crash', () {
      // Not a map at all.
      final junk = const OverlaySettings(enabled: true).toJson()
        ..['motion'] = 'a slide, honestly';
      expect(OverlaySettings.fromJson(junk).motion, isNull);
      // A map whose keys list is empty reads as no track
      // (MotionTrack.fromJson's own leniency).
      final empty = const OverlaySettings(enabled: true).toJson()
        ..['motion'] = {'custom': false, 'keys': <dynamic>[]};
      expect(OverlaySettings.fromJson(empty).motion, isNull);
    });

    test('copyWith sets the track, keeps it, and clearMotion '
        'removes it', () {
      const plain = OverlaySettings(enabled: true);
      final moved = plain.copyWith(motion: moveTrack);
      expect(moved.motion, isNotNull);
      // Untouched by an unrelated copy.
      expect(moved.copyWith(opacity: 50).motion, isNotNull);
      // Cleared only by the flag.
      expect(moved.copyWith(clearMotion: true).motion, isNull);
    });

    test('clamped carries the track through untouched', () {
      const overlay = OverlaySettings(motion: moveTrack);
      final clamped = overlay.clamped();
      expect(clamped.motion!.keys.length, 2);
      expect(clamped.motion!.keys[0].x, -0.55);
    });

    test('equality tells two different tracks apart', () {
      const a = OverlaySettings(motion: moveTrack);
      const b = OverlaySettings(
        motion: MotionTrack(keys: [
          MotionKey(t: 0, x: 0.12, y: 0.12, scale: 1),
        ]),
      );
      expect(a, isNot(b));
      // The same track, separately built, compares equal
      // (the comparison rides the stored JSON text).
      expect(
        a,
        const OverlaySettings(
          motion: MotionTrack(keys: [
            MotionKey(
              t: 0,
              x: -0.55,
              y: 0.88,
              scale: 1,
              easing: Easing.easeOut,
            ),
            MotionKey(t: 0.6, x: 0.88, y: 0.88, scale: 1),
          ]),
        ),
      );
      expect(a.hashCode, a.copyWith().hashCode);
    });
  });

  group('Project overlay key', () {
    test('round-trips through the project JSON', () {
      const overlay = OverlaySettings(
        enabled: true,
        sourcePath: '/media/ov.mp4',
        position: OverlayPosition.center,
        sizePercent: 50,
        startSeconds: 1,
        durationSeconds: 2,
      );
      final project = Project.empty().copyWith(overlay: overlay);
      final back = Project.fromJson(project.toJson());
      expect(back.overlay, overlay);
    });

    test('a save with no overlay key loads with no overlay', () {
      // A pre-wave-29 save: the full project map minus the key.
      final json = Project.empty().toJson()..remove('overlay');
      final back = Project.fromJson(json);
      expect(back.overlay, const OverlaySettings());
    });

    test('a project carries the overlay\u2019s move through JSON', () {
      // The whole-project round-trip, track included (wave
      // 52): the move is part of the overlay's save, so the
      // project save carries it without a key of its own.
      const overlay = OverlaySettings(
        enabled: true,
        sourcePath: '/media/ov.mp4',
        motion: MotionTrack(keys: [
          MotionKey(t: 0, x: 0.12, y: 0.5, scale: 1),
          MotionKey(t: 2, x: 0.88, y: 0.5, scale: 1),
        ]),
      );
      final project = Project.empty().copyWith(overlay: overlay);
      final back = Project.fromJson(project.toJson());
      expect(back.overlay, overlay);
      expect(back.overlay.motion!.keys.length, 2);
    });
  });

  group('EditorState.setOverlay', () {
    test('commits in one undo step, pinned to the ranges', () {
      final state = EditorState();
      state.setOverlay(
        const OverlaySettings(
          enabled: true,
          sourcePath: '/m/ov.mp4',
          sizePercent: 500,
        ),
      );
      // Stored — and pinned on the way in.
      expect(state.project.overlay.isUsed, isTrue);
      expect(
        state.project.overlay.sizePercent,
        OverlaySettings.sizeMax,
      );
      // One undo returns to no overlay.
      state.undo();
      expect(state.project.overlay, const OverlaySettings());
    });
  });
}
