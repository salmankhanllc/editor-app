// project_model_test.dart — unit tests for the Project/Clip math:
// total duration and canvas sizes. Pure Dart, no files or devices needed.

import 'package:editor/models/audio_fix.dart';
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
  bool ignored = false,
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
    ignored: ignored,
  );
}

void main() {
  group('Clip', () {
    test('effective duration is trimEnd minus trimStart', () {
      final clip = fakeClip('a', sourceSeconds: 10, trimStartSec: 2, trimEndSec: 7);
      expect(clip.effectiveDuration, const Duration(seconds: 5));
    });
  });

  group('Clip speed curves', () {
    // A 6-second window with the given curve laid over it.
    Clip curved(SpeedCurve curve) => fakeClip('c', sourceSeconds: 6)
        .copyWith(speedCurve: curve);

    test('no curve: no segments, and the offset map is the old formula',
        () {
      final clip = fakeClip('a', sourceSeconds: 10).copyWith(speed: 2.0);
      expect(clip.speedSegments, isNull);
      // The pre-curve mapping exactly: output offset × speed.
      expect(clip.sourceOffsetForOutputOffset(const Duration(seconds: 2)),
          const Duration(seconds: 4));
    });

    test('hero time pieces: 2x / 0.5x / 2x thirds summing to the window',
        () {
      final clip = curved(SpeedCurve.heroTime);
      final pieces = clip.speedSegments!;
      expect(pieces.length, 3);
      expect(pieces[0].start, Duration.zero);
      expect(pieces[0].end, const Duration(seconds: 2));
      expect(pieces[0].factor, 2.0);
      expect(pieces[1].start, const Duration(seconds: 2));
      expect(pieces[1].end, const Duration(seconds: 4));
      expect(pieces[1].factor, 0.5);
      expect(pieces[2].start, const Duration(seconds: 4));
      // The last piece ends exactly at the window's end.
      expect(pieces[2].end, const Duration(seconds: 6));
      expect(pieces[2].factor, 2.0);
      // 2/2 + 2/0.5 + 2/2 = 1 + 4 + 1 = the whole window again.
      expect(clip.effectiveDuration, const Duration(seconds: 6));
    });

    test('every curve\'s effective duration is its pieces\' sum', () {
      // Montage quarters (2, 0.5, 2, 0.5) over 6s:
      // 1.5/2 + 1.5/0.5 + 1.5/2 + 1.5/0.5 = 0.75+3+0.75+3 = 7.5s.
      expect(curved(SpeedCurve.montage).effectiveDuration,
          const Duration(milliseconds: 7500));
      // Bullet Time (0–0.3 @2, 0.3–0.7 @0.5, 0.7–1 @2):
      // 1.8/2 + 2.4/0.5 + 1.8/2 = 0.9 + 4.8 + 0.9 = 6.6s.
      expect(curved(SpeedCurve.bulletTime).effectiveDuration,
          const Duration(milliseconds: 6600));
      // Jump Cut fifths (2, 1, 2, 1, 2):
      // 0.6 + 1.2 + 0.6 + 1.2 + 0.6 = 4.2s.
      expect(curved(SpeedCurve.jumpCut).effectiveDuration,
          const Duration(milliseconds: 4200));
      // Fast In thirds (2, 1.5, 1): 1 + 1.333… + 2 = 4.333…s.
      expect(curved(SpeedCurve.fastIn).effectiveDuration,
          const Duration(microseconds: 4333333));
      // Fast Out thirds (1, 1.5, 2): 2 + 1.333… + 1 = 4.333…s.
      expect(curved(SpeedCurve.fastOut).effectiveDuration,
          const Duration(microseconds: 4333333));
    });

    test('the output→source offset map walks the pieces', () {
      final clip = curved(SpeedCurve.heroTime);
      // Hero Time output layout: out 0–1 ↔ src 0–2 (2x),
      // out 1–5 ↔ src 2–4 (0.5x), out 5–6 ↔ src 4–6 (2x).
      expect(clip.sourceOffsetForOutputOffset(Duration.zero),
          Duration.zero);
      expect(
          clip.sourceOffsetForOutputOffset(
              const Duration(milliseconds: 500)),
          const Duration(seconds: 1));
      expect(clip.sourceOffsetForOutputOffset(const Duration(seconds: 3)),
          const Duration(seconds: 3));
      expect(
          clip.sourceOffsetForOutputOffset(
              const Duration(milliseconds: 5500)),
          const Duration(seconds: 5));
      expect(clip.sourceOffsetForOutputOffset(const Duration(seconds: 6)),
          const Duration(seconds: 6));
      // Past the end clamps to the window's end.
      expect(clip.sourceOffsetForOutputOffset(const Duration(seconds: 9)),
          const Duration(seconds: 6));
    });

    test('the curve survives JSON; a legacy clip loads with none', () {
      final clip = curved(SpeedCurve.bulletTime);
      final restored = Clip.fromJson(clip.toJson());
      expect(restored.speedCurve, SpeedCurve.bulletTime);
      // A save from before curves existed has no key at all.
      final legacyJson = clip.toJson()..remove('speedCurve');
      expect(Clip.fromJson(legacyJson).speedCurve, SpeedCurve.none);
      // copyWith can clear the curve explicitly (the state's
      // setSpeed relies on exactly this).
      expect(
        clip.copyWith(speedCurve: SpeedCurve.none).speedCurve,
        SpeedCurve.none,
      );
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

    test('ignored clips count for nothing in the total', () {
      final project = Project(clips: [
        fakeClip('a', sourceSeconds: 10, trimStartSec: 0, trimEndSec: 4),
        fakeClip('b',
            sourceSeconds: 8, trimStartSec: 3, trimEndSec: 8, ignored: true),
        fakeClip('c', sourceSeconds: 6),
      ]);
      // 4 + (5 ignored) + 6 = 10 seconds — but the ignored clip is
      // still ON the timeline.
      expect(project.totalDuration, const Duration(seconds: 10));
      expect(project.clips.length, 3);
      expect(project.isEmpty, isFalse);
    });
  });

  group('Clip ignored state', () {
    test('clips start out not ignored; copyWith flips the flag', () {
      final clip = fakeClip('a', sourceSeconds: 10);
      expect(clip.ignored, isFalse);
      expect(clip.copyWith(ignored: true).ignored, isTrue);
      expect(clip.copyWith(ignored: true).copyWith(ignored: false).ignored,
          isFalse);
    });

    test('the flag survives JSON; a legacy clip loads not ignored',
        () {
      final clip = fakeClip('a', sourceSeconds: 10, ignored: true);
      final restored = Clip.fromJson(clip.toJson());
      expect(restored.ignored, isTrue);
      // A save from before the Ignore state existed has no key at
      // all — its clips were all kept.
      final legacyJson = clip.toJson()..remove('ignored');
      expect(Clip.fromJson(legacyJson).ignored, isFalse);
    });

    test('a project JSON round trip keeps every clip\'s flag', () {
      final project = Project(clips: [
        fakeClip('a', sourceSeconds: 10),
        fakeClip('b', sourceSeconds: 8, ignored: true),
      ]);
      final restored = Project.fromJson(project.toJson());
      expect(restored.clips[0].ignored, isFalse);
      expect(restored.clips[1].ignored, isTrue);
      expect(restored.totalDuration, const Duration(seconds: 10));
    });

    test('the chosen export name survives a round trip (wave 69)',
        () {
      // The File name field's remembered words ride the save
      // exactly as typed, Urdu and all.
      final project = Project(
        clips: [fakeClip('a', sourceSeconds: 10)],
        exportName: 'میری ویڈیو',
      );
      final restored = Project.fromJson(project.toJson());
      expect(restored.exportName, 'میری ویڈیو');
    });

    test('a legacy project JSON loads with no export name', () {
      // Saves written before the File name field existed
      // carry no 'exportName' key: the project loads with no
      // name chosen, exactly as it was saved.
      final project = Project(clips: [
        fakeClip('a', sourceSeconds: 10),
      ]);
      final json = project.toJson()..remove('exportName');
      expect(Project.fromJson(json).exportName, '');
    });
  });

  group('Project JSON and the Voice Fix', () {
    test('a clip\u2019s fix survives a whole-project round trip',
        () {
      // A project whose clip carries the Voice Memo preset:
      // saving and loading the project brings the fix back.
      final project = Project(clips: [
        fakeClip('a', sourceSeconds: 10)
            .copyWith(audioFix: AudioFix.voiceMemo),
      ]);
      final restored = Project.fromJson(project.toJson());
      expect(restored.clips.single.audioFix, AudioFix.voiceMemo);
    });

    test('a legacy project JSON loads every clip unfixed', () {
      // The same project saved before wave 9: its clip JSON has
      // no 'audioFix' key at all. Stripping the key from a fresh
      // save reproduces that file exactly.
      final project = Project(clips: [
        fakeClip('a', sourceSeconds: 10),
      ]);
      final json = project.toJson();
      ((json['clips'] as List).single as Map).remove('audioFix');
      final restored = Project.fromJson(json);
      expect(restored.clips.single.audioFix, const AudioFix());
      expect(restored.clips.single.audioFix.isUsed, isFalse);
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
