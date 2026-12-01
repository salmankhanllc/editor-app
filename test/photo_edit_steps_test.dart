// photo_edit_steps_test.dart — unit tests for the photo
// edit's STEPS (wave 47): the Edits list's contents and order
// from a built edit (models/photo_edit_steps.dart), the eye
// (a rested step is skipped by the ONE chain builder — in the
// export AND the preview — while its values stay stored, and
// waking it restores the command byte-for-byte), removal (the
// step's values back to neutral), and the eyes' journeys:
// the edit's own JSON, the wave-38 edit file's round-trip,
// and a Replay (an edit file laid over another photo) that
// honours a step saved OFF.

import 'dart:convert';

import 'package:editor/engine/photo_command_builder.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/double_exposure.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/photo_colour.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/photo_edit_steps.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/photo_edit_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const builder = PhotoCommandBuilder();

  // The filter graph of a built command.
  String graphOf(List<String> args) =>
      args[args.indexOf('-filter_complex') + 1];

  // A loaded edit: one step of almost every kind, so the list
  // test can pin the contents AND the chain order together.
  PhotoEdit loadedEdit() => const PhotoEdit(
        sourcePath: '/photos/beach.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        filter: FilterSettings(
          preset: VideoFilterPreset.goldenHour,
          brightness: 0.1,
          highlights: 30,
          blackPoint: 20,
        ),
        fix: FixSettings(denoise: 40, autoLight: true),
        colour: PhotoColourSettings(vibrance: 25, mixReds: 30, grain: 40),
        title: TitleSettings(text: 'Beach Day'),
        sticker: StickerSettings(emoji: '🔥'),
        canvas: PhotoCanvas.portrait45,
        quarterTurns: 1,
        straighten: -10,
        doubleExposure: DoubleExposureSettings(
          secondPath: '/photos/second.jpg',
          opacity: 70,
        ),
      );

  group('the step list', () {
    test('a loaded edit lists its steps in chain order, '
        'with their labels', () {
      // Steps and labels together: the enum order IS the
      // chain's application order (straighten first, the
      // overlays last).
      expect(
        photoEditSteps(loadedEdit()),
        [
          (step: PhotoEditStep.straighten, label: 'Straighten -10°'),
          (step: PhotoEditStep.turn, label: 'Turned right'),
          (step: PhotoEditStep.size, label: 'Size 4:5'),
          (step: PhotoEditStep.denoise, label: 'Denoise 40'),
          (step: PhotoEditStep.autoLight, label: 'Auto light'),
          (step: PhotoEditStep.filter, label: 'Filter: Golden Hour'),
          (step: PhotoEditStep.levels, label: 'Levels'),
          (step: PhotoEditStep.brightness, label: 'Brightness +10'),
          (step: PhotoEditStep.highlights, label: 'Highlights +30'),
          (step: PhotoEditStep.vibrance, label: 'Vibrance +25'),
          (step: PhotoEditStep.colourMix, label: 'Colour Mix'),
          (step: PhotoEditStep.grain, label: 'Grain 40'),
          (step: PhotoEditStep.doubleExposure, label: 'Double Exposure'),
          (step: PhotoEditStep.text, label: 'Text: Beach Day'),
          (step: PhotoEditStep.sticker, label: 'Sticker: 🔥'),
        ],
      );
    });

    test('a plain edit carries no steps at all', () {
      expect(
        photoEditSteps(const PhotoEdit(sourcePath: '/photos/plain.jpg')),
        isEmpty,
      );
    });

    test('the label variants: flip, background fill, LUT, '
        'character alone, badge and photo stickers', () {
      // Turn with a flip, a blurred size, a LUT grade: each
      // label names its own shape of the step.
      const turned = PhotoEdit(
        sourcePath: '/p.jpg',
        quarterTurns: 2,
        flipH: true,
        canvas: PhotoCanvas.square11,
        background: BackgroundSettings(fill: BackgroundFill.blur),
        filter: FilterSettings(
          lutPath: '/luts/sunset.cube',
          lutName: 'sunset.cube',
        ),
        sticker: StickerSettings(badge: StickerBadge.subscribe),
      );
      expect(
        photoEditSteps(turned).map((e) => e.label),
        [
          'Turned around · Flipped',
          'Size 1:1 · Blur background',
          'Filter: sunset.cube',
          'Sticker: SUBSCRIBE',
        ],
      );
      // Character with no grade is its own step (and no Filter
      // step stands); a photo sticker names its kind.
      const characterOnly = PhotoEdit(
        sourcePath: '/p.jpg',
        filter: FilterSettings(character: 0.6),
        sticker: StickerSettings(imagePath: '/stickers/cat.png'),
      );
      expect(
        photoEditSteps(characterOnly).map((e) => e.label),
        ['Character 60%', 'Sticker: Photo'],
      );
    });
  });

  group('the eye (effective edit + the one chain builder)', () {
    // The Golden Hour grade's chain head (the preset's own
    // spelling, from the filter model).
    const gradeChain = 'colorbalance=rs=0.15:gs=0.05:bs=-0.15';

    test('eye OFF filter: the grade leaves the built chain, '
        'the adjustments stay, the stored values do not move', () {
      final edit = loadedEdit();
      final rested = edit.copyWith(
        disabledSteps: {PhotoEditStep.filter},
      );
      // The stored edit still carries the grade, untouched —
      // only the eye set changed.
      expect(rested.filter.preset, VideoFilterPreset.goldenHour);
      expect(rested.isStepDisabled(PhotoEditStep.filter), isTrue);

      // The built export: no grade chain anywhere, but the
      // brightness eq (a separate step) still applies.
      final graph = graphOf(builder.build(
        edit: rested,
        outputPath: '/tmp/out.jpg',
      ));
      expect(graph, isNot(contains(gradeChain)));
      expect(graph, contains('eq=brightness=0.1:contrast=1:saturation=1'));
      // The preview command skips it the same way (the ONE
      // builder serves both).
      final previewGraph = graphOf(builder.buildPreview(
        edit: rested,
        outputPath: '/tmp/preview.jpg',
      ));
      expect(previewGraph, isNot(contains(gradeChain)));
      expect(
        previewGraph,
        contains('eq=brightness=0.1:contrast=1:saturation=1'),
      );
    });

    test('eye back ON restores the command byte-for-byte', () {
      final edit = loadedEdit();
      // Rest then wake: the set empties, and the built command
      // is the very one the unrested edit builds.
      final woken = edit
          .copyWith(disabledSteps: {PhotoEditStep.filter})
          .copyWith(disabledSteps: const {});
      expect(
        builder.build(edit: woken, outputPath: '/tmp/out.jpg'),
        builder.build(edit: edit, outputPath: '/tmp/out.jpg'),
      );
      // And an edit with no eyes shut IS itself in effective
      // form (the identity the byte-identical promise rides on).
      expect(identical(effectivePhotoEdit(edit), edit), isTrue);
    });

    test('eye OFF brightness removes exactly its term from '
        'the shared eq', () {
      // Brightness and contrast share ONE eq filter: resting
      // brightness zeroes its term and leaves contrast's.
      const edit = PhotoEdit(
        sourcePath: '/p.jpg',
        sourceWidth: 100,
        sourceHeight: 100,
        filter: FilterSettings(brightness: 0.1, contrast: 1.2),
      );
      final awake = graphOf(builder.build(
        edit: edit,
        outputPath: '/tmp/out.jpg',
      ));
      expect(
        awake,
        contains('eq=brightness=0.1:contrast=1.2:saturation=1'),
      );
      final rested = graphOf(builder.build(
        edit: edit.copyWith(disabledSteps: {PhotoEditStep.brightness}),
        outputPath: '/tmp/out.jpg',
      ));
      expect(
        rested,
        contains('eq=brightness=0:contrast=1.2:saturation=1'),
      );
    });

    test('a rested step builds exactly the command of the '
        'same edit with the step never applied', () {
      // The equivalence the whole design rides on, per step:
      // eye-off == neutralized, for the chain steps whose
      // neutralization is a plain value change.
      final edit = loadedEdit();
      for (final step in [
        PhotoEditStep.straighten,
        PhotoEditStep.turn,
        PhotoEditStep.size,
        PhotoEditStep.denoise,
        PhotoEditStep.autoLight,
        PhotoEditStep.filter,
        PhotoEditStep.levels,
        PhotoEditStep.highlights,
        PhotoEditStep.vibrance,
        PhotoEditStep.colourMix,
        PhotoEditStep.grain,
      ]) {
        final rested = builder.build(
          edit: edit.copyWith(disabledSteps: {step}),
          outputPath: '/tmp/out.jpg',
        );
        final neverApplied = builder.build(
          edit: photoEditStepNeutralized(edit, step),
          outputPath: '/tmp/out.jpg',
        );
        expect(rested, neverApplied, reason: 'step: $step');
        // And resting really changed the command (the step
        // was carrying something).
        expect(
          rested,
          isNot(builder.build(edit: edit, outputPath: '/tmp/out.jpg')),
          reason: 'step: $step',
        );
      }
    });

    test('eye OFF double exposure: the second photo leaves '
        'the inputs entirely', () {
      final edit = loadedEdit();
      // Awake: two photo inputs (the photo, the second photo).
      final awake = builder.build(edit: edit, outputPath: '/tmp/out.jpg');
      expect(awake.where((a) => a == '-i').length, 2);
      expect(graphOf(awake), contains('blend=all_mode=screen'));
      // Rested: one input, no blend — the exposure is gone
      // from the command, not merely faded.
      final rested = builder.build(
        edit: edit.copyWith(
          disabledSteps: {PhotoEditStep.doubleExposure},
        ),
        outputPath: '/tmp/out.jpg',
      );
      expect(rested.where((a) => a == '-i').length, 1);
      expect(graphOf(rested), isNot(contains('blend=')));
    });

    test('eye OFF text/sticker: the effective edit carries '
        'no overlay for the screen to draw', () {
      // The builder takes its overlay PNGs from the caller;
      // the caller (the photo screen's render core) decides
      // from the effective edit — this pins that decision's
      // input: rested overlays read as absent there.
      final rested = effectivePhotoEdit(loadedEdit().copyWith(
        disabledSteps: {PhotoEditStep.text, PhotoEditStep.sticker},
      ));
      expect(rested.title.hasTitle, isFalse);
      expect(rested.sticker.hasSticker, isFalse);
      // The stored edit still holds both, ready to wake.
      final stored = loadedEdit();
      expect(stored.title.hasTitle, isTrue);
      expect(stored.sticker.hasSticker, isTrue);
    });
  });

  group('removal (neutralize)', () {
    test('remove resets the step and drops it from the list; '
        'the rest of the edit is untouched', () {
      final edit = loadedEdit();
      final removed = photoEditStepNeutralized(
        edit,
        PhotoEditStep.brightness,
      );
      // The value is back at neutral...
      expect(removed.filter.brightness, 0);
      // ...its neighbours are exactly as they were...
      expect(removed.filter.highlights, 30);
      expect(removed.filter.preset, VideoFilterPreset.goldenHour);
      expect(removed.straighten, -10);
      // ...and the step no longer lists.
      expect(
        photoEditSteps(removed).map((e) => e.step),
        isNot(contains(PhotoEditStep.brightness)),
      );
      // The list is otherwise the same list, one row shorter.
      expect(
        photoEditSteps(removed).length,
        photoEditSteps(edit).length - 1,
      );
    });

    test('remove the grade: preset AND LUT both go', () {
      const edit = PhotoEdit(
        sourcePath: '/p.jpg',
        filter: FilterSettings(
          lutPath: '/luts/sunset.cube',
          lutName: 'sunset.cube',
          brightness: 0.1,
        ),
      );
      final removed = photoEditStepNeutralized(
        edit,
        PhotoEditStep.filter,
      );
      expect(removed.filter.hasLut, isFalse);
      expect(removed.filter.preset, VideoFilterPreset.none);
      expect(removed.filter.gradeChain, isNull);
      // The adjustment beside it survives the removal.
      expect(removed.filter.brightness, 0.1);
    });
  });

  group('the eyes in JSON and files', () {
    test('disabledSteps round-trip through the edit JSON, '
        'in enum order', () {
      final edit = loadedEdit().copyWith(
        disabledSteps: {PhotoEditStep.text, PhotoEditStep.filter},
      );
      // Spelled in the enum's order whatever order they were
      // shut in (filter stands before text in the chain).
      expect(edit.toJson()['disabledSteps'], ['filter', 'text']);
      final back = PhotoEdit.fromJson(
        (jsonDecode(jsonEncode(edit.toJson())) as Map)
            .cast<String, dynamic>(),
      );
      expect(
        back.disabledSteps,
        {PhotoEditStep.filter, PhotoEditStep.text},
      );
    });

    test('an old save has no eyes; unknown step names are '
        'skipped, never fatal', () {
      // No key at all (every save from before wave 47).
      final old = PhotoEdit.fromJson({'sourcePath': '/p.jpg'});
      expect(old.disabledSteps, isEmpty);
      // A list with a stranger in it: the known step loads,
      // the stranger is skipped.
      final mixed = PhotoEdit.fromJson({
        'sourcePath': '/p.jpg',
        'disabledSteps': ['filter', 'hologram', 42],
      });
      expect(mixed.disabledSteps, {PhotoEditStep.filter});
      // A value of the wrong shape reads as no shut eyes.
      final wrongShape = PhotoEdit.fromJson({
        'sourcePath': '/p.jpg',
        'disabledSteps': 'filter',
      });
      expect(wrongShape.disabledSteps, isEmpty);
    });

    test('the edit file round-trips the eyes (wave 38)', () {
      // An edit saved out as a file keeps its shut eyes — and
      // the values they rest (the file is the whole recipe).
      final edit = loadedEdit().copyWith(
        disabledSteps: {PhotoEditStep.filter},
      );
      final parsed = parsePhotoEditFile(
        buildPhotoEditFileJson('Rested Grade', edit),
      );
      expect(parsed, isNotNull);
      expect(parsed!.edit.disabledSteps, {PhotoEditStep.filter});
      expect(
        parsed.edit.filter.preset,
        VideoFilterPreset.goldenHour,
      );
    });

    test('Replay honours a step saved OFF', () {
      // The sender's edit: the grade rested. The file travels,
      // is laid over ANOTHER photo (Replay's own move: the
      // receiver's path and size over the parsed edit), and
      // the render built for that photo skips the grade —
      // while a step left awake (brightness) still applies.
      final sent = loadedEdit().copyWith(
        disabledSteps: {PhotoEditStep.filter},
      );
      final parsed = parsePhotoEditFile(
        buildPhotoEditFileJson('Replayed', sent),
      )!;
      final replayed = parsed.edit.copyWith(
        sourcePath: '/photos/other.jpg',
        sourceWidth: 2000,
        sourceHeight: 1000,
      );
      final graph = graphOf(builder.build(
        edit: replayed,
        outputPath: '/tmp/out.jpg',
      ));
      expect(
        graph,
        isNot(contains('colorbalance=rs=0.15:gs=0.05:bs=-0.15')),
      );
      expect(
        graph,
        contains('eq=brightness=0.1:contrast=1:saturation=1'),
      );
      // The replayed edit still HOLDS the grade (its eye is
      // simply shut): waking it on the new photo is possible.
      expect(replayed.filter.preset, VideoFilterPreset.goldenHour);
      expect(
        replayed.isStepDisabled(PhotoEditStep.filter),
        isTrue,
      );
    });

    test('Replay of a rested double exposure: no second '
        'input rides along', () {
      // Two rules meet here and both must hold on the
      // receiver: the exposure's PHOTO never travels (the
      // wave-38 file rule — the parsed exposure is switched
      // off), and the rested eye itself survives the journey
      // in the file, so the step stays rested on the new
      // photo even once a new second photo is chosen there.
      final sent = loadedEdit().copyWith(
        disabledSteps: {PhotoEditStep.doubleExposure},
      );
      final parsed = parsePhotoEditFile(
        buildPhotoEditFileJson('Replayed', sent),
      )!;
      final replayed = parsed.edit.copyWith(
        sourcePath: '/photos/other.jpg',
        sourceWidth: 2000,
        sourceHeight: 1000,
      );
      final args = builder.build(
        edit: replayed,
        outputPath: '/tmp/out.jpg',
      );
      expect(args.where((a) => a == '-i').length, 1);
      expect(graphOf(args), isNot(contains('blend=')));
      // The eye itself travelled, even though the photo could
      // not: the step is still rested on the receiver's edit.
      expect(
        replayed.isStepDisabled(PhotoEditStep.doubleExposure),
        isTrue,
      );
    });
  });
}
