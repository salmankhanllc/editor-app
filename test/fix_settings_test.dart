// fix_settings_test.dart — unit tests for the Fix shelf model
// (lib/models/fix_settings.dart) and its two carriers (Project
// and PhotoEdit): the chain spellings, the dose mapping, the
// JSON round-trips and the lenient legacy loads. The chains are
// pinned as exact strings — they are the contract the builders
// splice into every export, and their numbers were measured
// against the real ffmpeg before being chosen (see the model).

import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FixSettings chains', () {
    test('the default fix is unused and chainless on both media', () {
      const fix = FixSettings();
      expect(fix.denoise, 0);
      expect(fix.autoLight, isFalse);
      expect(fix.fixFlicker, isFalse);
      expect(fix.isUsed, isFalse);
      expect(fix.isUsedForPhoto, isFalse);
      expect(fix.ffmpegChain, isNull);
      expect(fix.photoChain, isNull);
    });

    test('the full video chain runs flicker, denoise, light in order',
        () {
      const fix = FixSettings(
        denoise: 100,
        autoLight: true,
        fixFlicker: true,
      );
      expect(
        fix.ffmpegChain,
        'deflicker=size=10,hqdn3d=12:9:24:18,normalize=smoothing=100',
      );
    });

    test('the video denoise mapping scales all four strengths', () {
      // Half dose: every strength halves (chroma at three
      // quarters of luma, temporal at twice the spatial).
      expect(
        const FixSettings(denoise: 50).ffmpegChain,
        'hqdn3d=6:4.5:12:9',
      );
      // A quarter dose keeps the same proportions.
      expect(
        const FixSettings(denoise: 25).ffmpegChain,
        'hqdn3d=3:2.25:6:4.5',
      );
    });

    test('the photo denoise mapping is spatial only, capped at 25',
        () {
      expect(
        const FixSettings(denoise: 100).photoChain,
        'hqdn3d=25:18.75:0:0',
      );
      expect(
        const FixSettings(denoise: 50).photoChain,
        'hqdn3d=12.5:9.375:0:0',
      );
    });

    test('auto light alone: smoothed on video, plain on a still', () {
      const fix = FixSettings(autoLight: true);
      expect(fix.ffmpegChain, 'normalize=smoothing=100');
      expect(fix.photoChain, 'normalize');
    });

    test('flicker is video-only: the photo chain ignores the flag',
        () {
      const fix = FixSettings(fixFlicker: true);
      // The fix IS used — for video…
      expect(fix.isUsed, isTrue);
      expect(fix.ffmpegChain, 'deflicker=size=10');
      // …but a still cannot use it at all.
      expect(fix.isUsedForPhoto, isFalse);
      expect(fix.photoChain, isNull);
      // And with other stages on, no deflicker leaks into the
      // photo chain either.
      const mixed = FixSettings(
        denoise: 100,
        autoLight: true,
        fixFlicker: true,
      );
      expect(
        mixed.photoChain,
        'hqdn3d=25:18.75:0:0,normalize',
      );
    });

    test('clamped pins the dose into the slider range', () {
      expect(const FixSettings(denoise: 250).clamped().denoise, 100);
      expect(const FixSettings(denoise: -5).clamped().denoise, 0);
      expect(const FixSettings(denoise: 40).clamped().denoise, 40);
    });

    test('equality and copyWith behave like the other models', () {
      const fix = FixSettings(denoise: 30, autoLight: true);
      expect(fix, const FixSettings(denoise: 30, autoLight: true));
      expect(fix.copyWith(denoise: 60),
          const FixSettings(denoise: 60, autoLight: true));
      expect(fix.copyWith(fixFlicker: true).fixFlicker, isTrue);
      expect(fix.copyWith(), fix);
    });
  });

  group('FixSettings JSON', () {
    test('a full fix round-trips exactly', () {
      const fix = FixSettings(
        denoise: 70,
        autoLight: true,
        fixFlicker: true,
      );
      expect(FixSettings.fromJson(fix.toJson()), fix);
    });

    test('an empty map loads the default fix (the legacy shape)',
        () {
      expect(FixSettings.fromJson(const {}), const FixSettings());
    });

    test('a partial map loads with the rest at defaults', () {
      expect(
        FixSettings.fromJson(const {'denoise': 40}),
        const FixSettings(denoise: 40),
      );
    });
  });

  group('the fix on its carriers', () {
    test('a project round trip keeps the fix', () {
      const fix = FixSettings(
        denoise: 55,
        autoLight: true,
        fixFlicker: true,
      );
      final project = Project(clips: const [], fix: fix);
      final restored = Project.fromJson(project.toJson());
      expect(restored.fix, fix);
    });

    test('a legacy project JSON (no fix key) loads unfixed', () {
      // A save from before the Fix shelf existed: stripping the
      // key from a fresh save reproduces that file exactly.
      final project = Project(clips: const []);
      final json = project.toJson()..remove('fix');
      final restored = Project.fromJson(json);
      expect(restored.fix, const FixSettings());
      expect(restored.fix.isUsed, isFalse);
    });

    test('a photo edit round trip keeps the fix', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/beach.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        fix: FixSettings(denoise: 80, autoLight: true),
      );
      final back = PhotoEdit.fromJson(edit.toJson());
      expect(back.fix, edit.fix);
    });

    test('a legacy photo JSON (no fix key) loads unfixed', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/beach.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
      );
      final json = edit.toJson()..remove('fix');
      final back = PhotoEdit.fromJson(json);
      expect(back.fix, const FixSettings());
    });

    test('a photo edit with a fix is not neutral; flicker alone is',
        () {
      const denoised = PhotoEdit(
        sourcePath: '/photos/beach.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        fix: FixSettings(denoise: 10),
      );
      expect(denoised.isNeutral, isFalse);
      // The flicker flag alone changes no still: still neutral.
      const flickerOnly = PhotoEdit(
        sourcePath: '/photos/beach.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        fix: FixSettings(fixFlicker: true),
      );
      expect(flickerOnly.isNeutral, isTrue);
    });
  });
}
