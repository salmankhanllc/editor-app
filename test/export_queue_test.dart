// export_queue_test.dart — unit tests for the EXPORT QUEUE
// model (v2.2.0 wave 36): the ordered job list with its cap,
// and the within-a-run name claiming that keeps two same-
// preset files tellable apart in the Gallery.
//
// The panel-side behaviour (jobs rendering through the single
// export's own path, failures staying while the run continues)
// is covered in export_queue_panel_test.dart.

import 'package:editor/models/export_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A job factory with a running counter, so ids never repeat
  // inside one test unless the test wants them to.
  var nextId = 0;
  ExportJob job(String? presetId, [String? label]) {
    nextId++;
    return ExportJob(
      id: 'job-$nextId',
      presetId: presetId,
      label: label ?? presetId ?? 'Plain export',
    );
  }

  group('ExportQueue', () {
    test('jobs run in the order they were added', () {
      final queue = ExportQueue();
      final a = job('builtin-tiktok', 'For TikTok');
      final b = job(null);
      final c = job('builtin-whatsapp', 'For WhatsApp');
      expect(queue.add(a), isTrue);
      expect(queue.add(b), isTrue);
      expect(queue.add(c), isTrue);
      expect(queue.jobs, [a, b, c]);
      expect(queue.length, 3);
      expect(queue.isEmpty, isFalse);
      expect(queue.isFull, isFalse);
    });

    test('the same preset may be queued twice', () {
      final queue = ExportQueue();
      expect(queue.add(job('builtin-tiktok', 'For TikTok')), isTrue);
      expect(queue.add(job('builtin-tiktok', 'For TikTok')), isTrue);
      // Two distinct jobs, told apart by their ids.
      expect(queue.length, 2);
      expect(queue.jobs[0].id, isNot(queue.jobs[1].id));
      expect(queue.jobs[0].presetId, queue.jobs[1].presetId);
    });

    test('the cap refuses the seventh job and changes nothing', () {
      final queue = ExportQueue();
      for (var i = 0; i < ExportQueue.cap; i++) {
        expect(queue.add(job(null)), isTrue, reason: 'job $i');
      }
      expect(queue.isFull, isTrue);
      // The seventh is refused, and the queue stands as it was.
      expect(queue.add(job(null)), isFalse);
      expect(queue.length, ExportQueue.cap);
    });

    test('remove takes exactly the named job out', () {
      final queue = ExportQueue();
      final a = job('builtin-tiktok', 'For TikTok');
      final b = job(null);
      queue.add(a);
      queue.add(b);
      expect(queue.remove(a.id), isTrue);
      expect(queue.jobs, [b]);
      // Removing it again (or an unknown id) is a plain false.
      expect(queue.remove(a.id), isFalse);
      expect(queue.remove('no-such-job'), isFalse);
      expect(queue.jobs, [b]);
    });

    test('clear empties the queue', () {
      final queue = ExportQueue();
      queue.add(job(null));
      queue.add(job('builtin-small', 'Small file'));
      queue.clear();
      expect(queue.isEmpty, isTrue);
      expect(queue.jobs, isEmpty);
    });

    test('the jobs view cannot be mutated from outside', () {
      final queue = ExportQueue();
      queue.add(job(null));
      expect(
        () => queue.jobs.add(job(null)),
        throwsUnsupportedError,
      );
      expect(queue.length, 1);
    });
  });

  group('name claiming within a run', () {
    test('the first claim keeps the name as-is', () {
      final claims = ExportNameClaims();
      expect(claims.claim('My_Project_For_TikTok_20261130.mp4'),
          'My_Project_For_TikTok_20261130.mp4');
    });

    test('later claims of the same name get " (2)", " (3)"', () {
      final claims = ExportNameClaims();
      const name = 'My_Project_For_TikTok_20261130.mp4';
      expect(claims.claim(name), name);
      expect(claims.claim(name),
          'My_Project_For_TikTok_20261130 (2).mp4');
      expect(claims.claim(name),
          'My_Project_For_TikTok_20261130 (3).mp4');
    });

    test('different names are claimed independently', () {
      final claims = ExportNameClaims();
      expect(claims.claim('A.mp4'), 'A.mp4');
      expect(claims.claim('B.mp4'), 'B.mp4');
      expect(claims.claim('A.mp4'), 'A (2).mp4');
      expect(claims.claim('B.mp4'), 'B (2).mp4');
    });

    test('a fresh run starts from the plain name again', () {
      // The counter is per-run: a second run's first claim is
      // not a continuation of the first run's.
      final firstRun = ExportNameClaims();
      firstRun.claim('A.mp4');
      firstRun.claim('A.mp4');
      final secondRun = ExportNameClaims();
      expect(secondRun.claim('A.mp4'), 'A.mp4');
    });

    test('suffixedExportName puts the suffix before the extension', () {
      expect(suffixedExportName('Video.mp4', 1), 'Video.mp4');
      expect(suffixedExportName('Video.mp4', 2), 'Video (2).mp4');
      // Only the FINAL extension is split off.
      expect(
        suffixedExportName('My.Video.v2.mp4', 3),
        'My.Video.v2 (3).mp4',
      );
      // A name with no extension takes the suffix on the end.
      expect(suffixedExportName('Video', 2), 'Video (2)');
    });
  });
}
