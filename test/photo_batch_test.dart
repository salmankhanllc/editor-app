// photo_batch_test.dart — unit tests for wave 42's batch
// runner (engine/photo_batch.dart): the per-photo edit
// composition (only the base photo swaps), the run order, the
// Gallery naming and its collision suffixes, a failure naming
// its photo and never stopping the run, cancel stopping
// between photos, the 20-photo cap and its trim count, and the
// summary line's exact words. The render and Gallery seams are
// fakes — no photo is ever rendered here.

import 'package:editor/engine/photo_batch.dart';
import 'package:editor/models/double_exposure.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

// A fake batch seam pair: records every render ask (the edit it
// was handed) and every Gallery save (output path + name), and
// can be told to fail renders or saves for chosen photos. The
// "render" answers a made-up temp path per photo.
class FakeBatchSeams {
  // The edits renderOne was handed, in order.
  final List<PhotoEdit> renders = [];

  // The (outputPath, displayName) pairs saveOne was handed.
  final List<(String, String)> saves = [];

  // Source paths whose RENDER fails.
  final Set<String> renderFailures = {};

  // Gallery names whose SAVE fails.
  final Set<String> saveFailures = {};

  // Called inside each render (after recording) — a test uses
  // it to raise the cancel flag mid-run.
  void Function(PhotoEdit edit)? onRender;

  // The render seam: record, run the hook, fail or answer.
  Future<String> renderOne(PhotoEdit edit) async {
    renders.add(edit);
    onRender?.call(edit);
    if (renderFailures.contains(edit.sourcePath)) {
      throw Exception('fake render boom');
    }
    // A made-up finished file per photo.
    return '/tmp/batch_${renders.length}.jpg';
  }

  // The save seam: record, fail or answer.
  Future<void> saveOne(String outputPath, String displayName) async {
    saves.add((outputPath, displayName));
    if (saveFailures.contains(displayName)) {
      throw Exception('fake gallery boom');
    }
  }

  // A runner over these seams.
  PhotoBatchRunner get runner =>
      PhotoBatchRunner(renderOne: renderOne, saveOne: saveOne);
}

// The base edit the batch applies: a LUT grade, a title, a
// photo sticker and a double exposure — every part that must
// ride onto each photo untouched.
const baseEdit = PhotoEdit(
  sourcePath: '/photos/current.jpg',
  sourceWidth: 800,
  sourceHeight: 600,
  filter: FilterSettings(
    lutPath: '/app/luts/film.cube',
    lutName: 'film.cube',
    intensity: 0.7,
  ),
  title: TitleSettings(text: 'Trip'),
  sticker: StickerSettings(imagePath: '/app/stickers/logo.png'),
  doubleExposure: DoubleExposureSettings(
    secondPath: '/photos/sky.jpg',
    opacity: 50,
  ),
);

// A target list from bare paths (sizes 100x80 unless a test
// builds its own).
List<PhotoBatchTarget> targetsOf(List<String> paths) => [
      for (final path in paths)
        PhotoBatchTarget(path: path, width: 100, height: 80),
    ];

void main() {
  group('edit composition', () {
    test('only the base photo swaps — look, exposure, sticker '
        'and LUT all stay', () {
      final edit = PhotoBatchRunner.editFor(
        baseEdit,
        const PhotoBatchTarget(path: '/pics/a.jpg', width: 40, height: 30),
      );
      // The base identity is the target's.
      expect(edit.sourcePath, '/pics/a.jpg');
      expect(edit.sourceWidth, 40);
      expect(edit.sourceHeight, 30);
      // Everything else is the current edit, untouched: the
      // LUT grade (from its stored path), the title, the photo
      // sticker, the double exposure's second photo.
      expect(edit.filter.lutPath, '/app/luts/film.cube');
      expect(edit.filter.intensity, 0.7);
      expect(edit.title.text, 'Trip');
      expect(edit.sticker.imagePath, '/app/stickers/logo.png');
      expect(edit.doubleExposure.secondPath, '/photos/sky.jpg');
      // And the JSON maps agree everywhere except the base
      // identity keys.
      final a = baseEdit.toJson();
      final b = edit.toJson();
      for (final key in a.keys) {
        if (key == 'sourcePath' ||
            key == 'sourceWidth' ||
            key == 'sourceHeight') {
          continue;
        }
        expect(b[key], a[key], reason: 'key $key changed');
      }
    });
  });

  group('run order and progress', () {
    test('photos render in pick order, each composed from the '
        'base edit, progress speaks as each starts', () async {
      final seams = FakeBatchSeams();
      final progress = <(int, int)>[];
      final summary = await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf(['/p/1.jpg', '/p/2.jpg', '/p/3.jpg']),
        onProgress: (current, total) => progress.add((current, total)),
      );
      // Pick order, base settings on every render.
      expect(
        seams.renders.map((e) => e.sourcePath),
        ['/p/1.jpg', '/p/2.jpg', '/p/3.jpg'],
      );
      expect(
        seams.renders.every((e) => e.filter.lutPath == '/app/luts/film.cube'),
        isTrue,
      );
      // Progress: (1,3), (2,3), (3,3).
      expect(progress, [(1, 3), (2, 3), (3, 3)]);
      // All saved, none trimmed, not cancelled.
      expect(summary.savedCount, 3);
      expect(summary.failedNames, isEmpty);
      expect(summary.cancelled, isFalse);
      expect(summary.trimmedCount, 0);
      expect(summary.summaryLine, 'Done — 3 saved.');
    });
  });

  group('gallery naming', () {
    test('the source name plus " (Editor)", in the save '
        'format\'s ending', () async {
      final seams = FakeBatchSeams();
      await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf(['/dcim/IMG_2041.jpg', '/dcim/beach.png']),
      );
      expect(
        seams.saves.map((s) => s.$2),
        ['IMG_2041 (Editor).jpg', 'beach (Editor).jpg'],
      );
    });

    test('a PNG batch saves .png names', () async {
      final seams = FakeBatchSeams();
      await seams.runner.run(
        baseEdit: baseEdit.copyWith(saveFormat: PhotoSaveFormat.png),
        targets: targetsOf(['/dcim/IMG_2041.jpg']),
      );
      expect(seams.saves.single.$2, 'IMG_2041 (Editor).png');
    });

    test('same-named photos from different folders get (2), '
        '(3) — and a .jpg/.png pair finishing alike collides '
        'too', () async {
      final seams = FakeBatchSeams();
      final summary = await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf(['/a/IMG.jpg', '/b/IMG.jpg', '/c/IMG.png']),
      );
      expect(
        seams.saves.map((s) => s.$2),
        ['IMG (Editor).jpg', 'IMG (Editor) (2).jpg', 'IMG (Editor) (3).jpg'],
      );
      expect(
        summary.items.map((i) => i.galleryName),
        ['IMG (Editor).jpg', 'IMG (Editor) (2).jpg', 'IMG (Editor) (3).jpg'],
      );
    });

    test('photoBatchGalleryName edge cases', () {
      // No ending: the mark and the format ending are added.
      expect(
        photoBatchGalleryName('/p/photo', PhotoSaveFormat.jpg),
        'photo (Editor).jpg',
      );
      // Several dots: only the last is the ending.
      expect(
        photoBatchGalleryName('/p/my.photo.01.png', PhotoSaveFormat.jpg),
        'my.photo.01 (Editor).jpg',
      );
      // Windows separators read the same way.
      expect(
        photoBatchGalleryName(r'C:\pics\IMG.jpg', PhotoSaveFormat.png),
        'IMG (Editor).png',
      );
    });
  });

  group('failures', () {
    test('a failed render names its photo and the batch '
        'continues', () async {
      final seams = FakeBatchSeams();
      seams.renderFailures.add('/p/2.jpg');
      final summary = await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf(['/p/1.jpg', '/p/2.jpg', '/p/3.jpg']),
      );
      // All three were attempted; the third still saved.
      expect(seams.renders, hasLength(3));
      expect(seams.saves.map((s) => s.$2),
          ['1 (Editor).jpg', '3 (Editor).jpg']);
      expect(summary.savedCount, 2);
      expect(summary.failedNames, ['2.jpg']);
      expect(summary.items[1].saved, isFalse);
      expect(summary.items[1].error, contains('fake render boom'));
      expect(summary.items[1].galleryName, isNull);
      expect(
        summary.summaryLine,
        'Done — 2 saved, 1 could not be done: 2.jpg.',
      );
    });

    test('a failed Gallery save counts the same way', () async {
      final seams = FakeBatchSeams();
      seams.saveFailures.add('2 (Editor).jpg');
      final summary = await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf(['/p/1.jpg', '/p/2.jpg', '/p/3.jpg']),
      );
      expect(summary.savedCount, 2);
      expect(summary.failedNames, ['2.jpg']);
      expect(summary.items[1].error, contains('fake gallery boom'));
    });

    test('the summary names at most three failures, then '
        'counts the rest', () async {
      final seams = FakeBatchSeams();
      seams.renderFailures
          .addAll(['/p/a.jpg', '/p/b.jpg', '/p/c.jpg', '/p/d.jpg', '/p/e.jpg']);
      final summary = await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf(
            ['/p/a.jpg', '/p/b.jpg', '/p/c.jpg', '/p/d.jpg', '/p/e.jpg']),
      );
      expect(summary.savedCount, 0);
      expect(
        summary.summaryLine,
        'Done — 0 saved, 5 could not be done: a.jpg, b.jpg, '
        'c.jpg and 2 more.',
      );
    });

    test('exactly three failures are all named, with no '
        '"and more"', () async {
      final seams = FakeBatchSeams();
      seams.renderFailures.addAll(['/p/a.jpg', '/p/b.jpg', '/p/c.jpg']);
      final summary = await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf(['/p/a.jpg', '/p/b.jpg', '/p/c.jpg']),
      );
      expect(
        summary.summaryLine,
        'Done — 0 saved, 3 could not be done: a.jpg, b.jpg, c.jpg.',
      );
    });
  });

  group('cancel', () {
    test('cancel raised during a photo stops the run after '
        'it — the rest never start', () async {
      final seams = FakeBatchSeams();
      var cancel = false;
      // The first render raises the flag (the user tapped
      // Cancel while it ran).
      seams.onRender = (edit) => cancel = true;
      final summary = await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf(['/p/1.jpg', '/p/2.jpg', '/p/3.jpg']),
        shouldCancel: () => cancel,
      );
      // Only the first photo was worked on — and it SAVED
      // (cancel stops between photos, never mid-photo).
      expect(seams.renders, hasLength(1));
      expect(summary.items, hasLength(1));
      expect(summary.cancelled, isTrue);
      expect(summary.summaryLine, 'Stopped — 1 saved.');
    });

    test('a stopped run still names the failures before it',
        () async {
      final seams = FakeBatchSeams();
      var renders = 0;
      var cancel = false;
      seams.renderFailures.add('/p/1.jpg');
      seams.onRender = (edit) {
        renders++;
        if (renders == 2) cancel = true;
      };
      final summary = await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf(['/p/1.jpg', '/p/2.jpg', '/p/3.jpg']),
        shouldCancel: () => cancel,
      );
      expect(summary.items, hasLength(2));
      expect(summary.cancelled, isTrue);
      expect(
        summary.summaryLine,
        'Stopped — 1 saved, 1 could not be done: 1.jpg.',
      );
    });
  });

  group('the cap', () {
    test('only the first 20 photos are taken; the trim is '
        'counted for the printed line', () async {
      final seams = FakeBatchSeams();
      final progress = <(int, int)>[];
      final summary = await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf([for (var i = 1; i <= 25; i++) '/p/$i.jpg']),
        onProgress: (current, total) => progress.add((current, total)),
      );
      // Twenty worked on, in order; five trimmed.
      expect(seams.renders, hasLength(photoBatchCap));
      expect(seams.renders.last.sourcePath, '/p/20.jpg');
      expect(summary.trimmedCount, 5);
      expect(summary.savedCount, 20);
      // Progress totals speak the capped count.
      expect(progress.last, (20, 20));
      // The printed line itself.
      expect(photoBatchTrimmedLine, 'Only the first 20 photos were taken.');
    });

    test('exactly 20 photos trim nothing', () async {
      final seams = FakeBatchSeams();
      final summary = await seams.runner.run(
        baseEdit: baseEdit,
        targets: targetsOf([for (var i = 1; i <= 20; i++) '/p/$i.jpg']),
      );
      expect(summary.trimmedCount, 0);
      expect(summary.savedCount, 20);
    });
  });
}
