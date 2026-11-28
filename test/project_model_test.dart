// project_model_test.dart — unit tests for the Project/Clip math:
// total duration and canvas sizes. Pure Dart, no files or devices needed.

import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

// Builds a clip with simple numbers so the expected math is obvious.
Clip fakeClip(
  String id, {
  required int sourceSeconds,
  int trimStartSec = 0,
  int? trimEndSec,
  int width = 0,
  int height = 0,
}) {
  return Clip(
    id: id,
    sourcePath: '/fake/$id.mp4',
    fileName: '$id.mp4',
    sourceDuration: Duration(seconds: sourceSeconds),
    trimStart: Duration(seconds: trimStartSec),
    trimEnd: Duration(seconds: trimEndSec ?? sourceSeconds),
    sourceWidth: width,
    sourceHeight: height,
  );
}

void main() {
  group('Clip', () {
    test('effective duration is trimEnd minus trimStart', () {
      final clip = fakeClip('a', sourceSeconds: 10, trimStartSec: 2, trimEndSec: 7);
      expect(clip.effectiveDuration, const Duration(seconds: 5));
    });
  });

  group('Project total duration', () {
    test('sums the used part of every clip', () {
      final project = Project(clips: [
        fakeClip('a', sourceSeconds: 10, trimStartSec: 0, trimEndSec: 4),
        fakeClip('b', sourceSeconds: 8, trimStartSec: 3, trimEndSec: 8),
        fakeClip('c', sourceSeconds: 6),
      ]);
      // 4 + 5 + 6 = 15 seconds.
      expect(project.totalDuration, const Duration(seconds: 15));
    });

    test('empty project has zero duration', () {
      expect(Project.empty().totalDuration, Duration.zero);
      expect(Project.empty().isEmpty, isTrue);
    });
  });

  group('Project canvas sizes', () {
    test('9:16 follows quality', () {
      const p1080 = Project(clips: [], canvas: CanvasPreset.portrait916);
      expect(p1080.canvasSize(), (width: 1080, height: 1920));
      const p720 = Project(
        clips: [],
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
      );
      expect(p720.canvasSize(), (width: 720, height: 1280));
    });

    test('16:9 and 1:1 follow quality', () {
      const land = Project(clips: [], canvas: CanvasPreset.landscape169);
      expect(land.canvasSize(), (width: 1920, height: 1080));
      const square = Project(
        clips: [],
        canvas: CanvasPreset.square11,
        quality: ExportQuality.p720,
      );
      expect(square.canvasSize(), (width: 720, height: 720));
    });

    test('original uses the first clip size, else falls back to 1280x720',
        () {
      final withClip = Project(clips: [
        fakeClip('a', sourceSeconds: 5, width: 640, height: 360),
      ], canvas: CanvasPreset.original);
      expect(withClip.canvasSize(), (width: 640, height: 360));

      const noClip = Project(clips: [], canvas: CanvasPreset.original);
      expect(noClip.canvasSize(), (width: 1280, height: 720));
    });
  });
}
