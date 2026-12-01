// replace_clip_test.dart — WAVE 57: Replace a clip — swap a
// clip's video file for another one while keeping everything
// the user did to it.
//
// The audit these tests pin: a clip's facts split in two —
// SOURCE facts (path, name, source duration, pixel size,
// has-audio) come from the file and change in a swap; EDIT
// facts (id, place on the timeline, trim window, speed and
// curve, Play backwards, freeze, ignored, effect and amount,
// Voice Fix) are the user's work and ride through untouched,
// the window aside — and the window only moves by the clamp
// dealing: pulled in to fit a shorter new file, in the two
// grades the state documents, with the panel saying so in
// plain words. Around that core: one undo step restores the
// old source AND window byte-for-byte, a probe failure
// changes nothing and says why in the import flow's words,
// the filmstrip cache follows the new source (its key is
// built from the path — proven through behaviour, not by
// reading the key), and the wave-44 missing-files check
// reads the NEW path off the swapped project.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/project_files_check.dart';
import 'package:editor/engine/thumbnail_service.dart';
import 'package:editor/models/audio_fix.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A clip with every EDIT fact set to a distinctive value, so
// a swap that quietly dropped or reset any one of them fails
// a test: a 2s–8s window of a 60-second file, played at 1.5x
// backwards with a 3-second freeze, a dosed Vignette and a
// Voice Fix. (Backwards + a plain speed stand together; only
// a curve excludes backwards, and this clip has none.)
Clip richClip({String id = 'a'}) {
  return Clip(
    id: id,
    sourcePath: '/videos/$id-old.mp4',
    fileName: '$id-old.mp4',
    sourceDuration: const Duration(seconds: 60),
    trimStart: const Duration(seconds: 2),
    trimEnd: const Duration(seconds: 8),
    sourceWidth: 1280,
    sourceHeight: 720,
    hasAudio: true,
    speed: 1.5,
    effect: ClipEffect.vignette,
    effectAmount: 40,
    audioFix: const AudioFix(
      gateOn: true,
      gateThresholdDb: -40,
      noiseAmount: 30,
      compOn: true,
      compRatio: 4,
      eqLow: 2,
      eqMid: 3,
      eqHigh: 1,
    ),
    reversed: true,
    freezeDuration: const Duration(seconds: 3),
  );
}

// A plain clip over a [sourceSeconds]-long file, windowed
// [startSeconds]–[endSeconds] — the clamp tests' fixture.
Clip windowClip({
  String id = 'a',
  int sourceSeconds = 60,
  int startSeconds = 0,
  int endSeconds = 10,
  bool reversed = false,
}) {
  return Clip(
    id: id,
    sourcePath: '/videos/$id.mp4',
    fileName: '$id.mp4',
    sourceDuration: Duration(seconds: sourceSeconds),
    trimStart: Duration(seconds: startSeconds),
    trimEnd: Duration(seconds: endSeconds),
    sourceWidth: 1280,
    sourceHeight: 720,
    reversed: reversed,
  );
}

void main() {
  group('state: the swap keeps the edit, changes the source', () {
    test('every edit fact rides through; every source fact is the '
        'new file\'s; id and timeline place stand', () {
      final state = EditorState();
      final a = richClip(id: 'a');
      final b = richClip(id: 'b');
      state.addClips([a, b]);

      final clamped = state.replaceClipSource(
        'a',
        sourcePath: '/videos/a-new.mp4',
        fileName: 'a-new.mp4',
        sourceDuration: const Duration(seconds: 90),
        sourceWidth: 1920,
        sourceHeight: 1080,
        hasAudio: false,
      );

      // The new file is longer than the kept window: nothing
      // had to be pulled in.
      expect(clamped, isFalse);
      // Timeline place and the other clip are untouched.
      expect(state.project.clips.map((c) => c.id), ['a', 'b']);
      expect(state.project.clips[1].toJson(), b.toJson());

      final after = state.project.clips[0];
      // The identity stands.
      expect(after.id, 'a');
      // The SOURCE facts are the new file's.
      expect(after.sourcePath, '/videos/a-new.mp4');
      expect(after.fileName, 'a-new.mp4');
      expect(after.sourceDuration, const Duration(seconds: 90));
      expect(after.sourceWidth, 1920);
      expect(after.sourceHeight, 1080);
      expect(after.hasAudio, isFalse);
      // Every EDIT fact is exactly what it was.
      expect(after.trimStart, a.trimStart);
      expect(after.trimEnd, a.trimEnd);
      expect(after.speed, a.speed);
      expect(after.speedCurve, a.speedCurve);
      expect(after.effect, a.effect);
      expect(after.effectAmount, a.effectAmount);
      expect(after.audioFix.toJson(), a.audioFix.toJson());
      expect(after.ignored, a.ignored);
      expect(after.reversed, a.reversed);
      expect(after.freezeDuration, a.freezeDuration);
      // And the backwards play still applies over the kept
      // window (6 s, inside the cap) on the new file.
      expect(after.reverseApplies, isTrue);
    });

    test('one undo step restores the old source AND window '
        'byte-for-byte', () {
      final state = EditorState();
      // A window that WILL clamp, so the undo must restore
      // both halves of the swap, not just the path.
      state.addClips([
        windowClip(startSeconds: 40, endSeconds: 55),
      ]);
      final before = jsonEncode(state.project.toJson());

      state.replaceClipSource(
        'a',
        sourcePath: '/videos/short.mp4',
        fileName: 'short.mp4',
        sourceDuration: const Duration(seconds: 30),
      );
      expect(jsonEncode(state.project.toJson()), isNot(before));

      // ONE undo: the project is exactly what it was.
      state.undo();
      expect(jsonEncode(state.project.toJson()), before);
      // And redo re-applies the whole swap in one step.
      state.redo();
      final redone = state.project.clips.single;
      expect(redone.sourcePath, '/videos/short.mp4');
      expect(redone.trimStart, Duration.zero);
      expect(redone.trimEnd, const Duration(seconds: 30));
    });

    test('an unknown clip id is a no-op and spends no undo step',
        () {
      final state = EditorState();
      state.addClips([windowClip()]);
      final before = jsonEncode(state.project.toJson());

      expect(
        state.replaceClipSource(
          'no-such-clip',
          sourcePath: '/videos/x.mp4',
          fileName: 'x.mp4',
          sourceDuration: const Duration(seconds: 10),
        ),
        isFalse,
      );
      expect(jsonEncode(state.project.toJson()), before);
      // The one undo step on the stack is still the addClips:
      // undoing lands on the empty project, proving the miss
      // committed nothing.
      state.undo();
      expect(state.project.clips, isEmpty);
    });

    test('the split point is retired to the middle by a swap', () {
      final state = EditorState();
      state.addClips([
        windowClip(startSeconds: 0, endSeconds: 20),
      ]);
      final clip = state.project.clips.single;
      // A point set well off the middle of the 20 s window.
      state.setSplitOffset(const Duration(seconds: 3));
      expect(
        state.splitOffsetFor(clip),
        const Duration(seconds: 3),
      );

      state.replaceClipSource(
        'a',
        sourcePath: '/videos/other.mp4',
        fileName: 'other.mp4',
        sourceDuration: const Duration(seconds: 40),
      );
      // The point belonged to the old file's window: it falls
      // back to the (new) window's middle, the selection-
      // change habit.
      final now = state.project.clips.single;
      expect(state.splitOffsetFor(now), now.playedDuration ~/ 2);
    });
  });

  group('state: the clamp dealing', () {
    test('only the end overhangs: the end pulls in, the start '
        'stands', () {
      final state = EditorState();
      state.addClips([
        windowClip(startSeconds: 40, endSeconds: 55),
      ]);
      final clamped = state.replaceClipSource(
        'a',
        sourcePath: '/videos/mid.mp4',
        fileName: 'mid.mp4',
        sourceDuration: const Duration(seconds: 50),
      );
      expect(clamped, isTrue);
      final after = state.project.clips.single;
      expect(after.trimStart, const Duration(seconds: 40));
      expect(after.trimEnd, const Duration(seconds: 50));
      expect(after.sourceDuration, const Duration(seconds: 50));
    });

    test('the start lands past the new end too: the window '
        'becomes the whole new file', () {
      final state = EditorState();
      state.addClips([
        windowClip(startSeconds: 40, endSeconds: 55),
      ]);
      final clamped = state.replaceClipSource(
        'a',
        sourcePath: '/videos/short.mp4',
        fileName: 'short.mp4',
        sourceDuration: const Duration(seconds: 30),
      );
      expect(clamped, isTrue);
      final after = state.project.clips.single;
      expect(after.trimStart, Duration.zero);
      expect(after.trimEnd, const Duration(seconds: 30));
    });

    test('a window that fits stands exactly as it was', () {
      final state = EditorState();
      state.addClips([
        windowClip(startSeconds: 2, endSeconds: 8),
      ]);
      final clamped = state.replaceClipSource(
        'a',
        sourcePath: '/videos/long.mp4',
        fileName: 'long.mp4',
        sourceDuration: const Duration(seconds: 90),
      );
      expect(clamped, isFalse);
      final after = state.project.clips.single;
      expect(after.trimStart, const Duration(seconds: 2));
      expect(after.trimEnd, const Duration(seconds: 8));
    });

    test('a clamping that would leave a sliver pulls the start '
        'back to the 100 ms floor', () {
      final state = EditorState();
      // A window ending at 55 s whose start sits 10 ms before
      // the new file's 50 s end once the end pulls in — a
      // 10 ms used part, under setTrim's floor.
      state.addClips([
        Clip(
          id: 'a',
          sourcePath: '/videos/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: const Duration(seconds: 60),
          trimStart: const Duration(milliseconds: 49990),
          trimEnd: const Duration(seconds: 55),
          sourceWidth: 1280,
          sourceHeight: 720,
        ),
      ]);
      final clamped = state.replaceClipSource(
        'a',
        sourcePath: '/videos/fifty.mp4',
        fileName: 'fifty.mp4',
        sourceDuration: const Duration(seconds: 50),
      );
      expect(clamped, isTrue);
      final after = state.project.clips.single;
      expect(after.trimEnd, const Duration(seconds: 50));
      expect(
        after.trimStart,
        const Duration(seconds: 50) -
            const Duration(milliseconds: 100),
      );
      expect(after.trimLength, const Duration(milliseconds: 100));
    });

    test('a window that already stood under the floor is the '
        'user\'s own and is not pulled when nothing clamps', () {
      final state = EditorState();
      // A 40 ms piece (a split can leave one) in a 60 s file.
      state.addClips([
        Clip(
          id: 'a',
          sourcePath: '/videos/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: const Duration(seconds: 60),
          trimStart: const Duration(milliseconds: 49960),
          trimEnd: const Duration(seconds: 50),
          sourceWidth: 1280,
          sourceHeight: 720,
        ),
      ]);
      // The new file is LONGER: nothing overhangs, nothing is
      // pulled — the short piece stands as the user left it.
      final clamped = state.replaceClipSource(
        'a',
        sourcePath: '/videos/longer.mp4',
        fileName: 'longer.mp4',
        sourceDuration: const Duration(seconds: 90),
      );
      expect(clamped, isFalse);
      final after = state.project.clips.single;
      expect(after.trimStart, const Duration(milliseconds: 49960));
      expect(after.trimEnd, const Duration(seconds: 50));
    });
  });

  group('state: Play backwards re-judges itself over the new window',
      () {
    test('a stored flag over a too-long window stays stored, '
        'unapplied, until a swap pulls the window inside the cap',
        () {
      final state = EditorState();
      // A backwards clip whose 45 s window stands over the
      // 30 s cap (a state the setters refuse, but a stored
      // save can carry): the flag stands, the export does
      // not reverse — the model's own word.
      state.addClips([
        windowClip(endSeconds: 45, reversed: true),
      ]);
      var clip = state.project.clips.single;
      expect(clip.reversed, isTrue);
      expect(clip.reverseApplies, isFalse);

      // A swap onto a 40 s file clamps the window to 40 s:
      // still over the cap, still unapplied, flag untouched.
      state.replaceClipSource(
        'a',
        sourcePath: '/videos/forty.mp4',
        fileName: 'forty.mp4',
        sourceDuration: const Duration(seconds: 40),
      );
      clip = state.project.clips.single;
      expect(clip.reversed, isTrue);
      expect(clip.trimLength, const Duration(seconds: 40));
      expect(clip.reverseApplies, isFalse);

      // A swap onto a 25 s file pulls the window inside the
      // cap: the SAME stored flag now applies — no second
      // mechanism judged anything; reverseApplies re-read
      // itself over the window as it stands.
      state.replaceClipSource(
        'a',
        sourcePath: '/videos/twentyfive.mp4',
        fileName: 'twentyfive.mp4',
        sourceDuration: const Duration(seconds: 25),
      );
      clip = state.project.clips.single;
      expect(clip.reversed, isTrue);
      expect(clip.trimLength, const Duration(seconds: 25));
      expect(clip.reverseApplies, isTrue);
    });
  });

  group('wave 44: the missing-files check reads the new path', () {
    test('after a swap the check names the new path, never the '
        'old one', () {
      final state = EditorState();
      state.addClips([windowClip()]);
      // Only the replacement file is on the phone.
      bool exists(String path) => path == '/media/new.mp4';

      // Before the swap: Clip 1's file (the old path) is gone.
      expect(
        missingProjectFiles(state.project, fileExists: exists),
        [
          const ProjectFileRef(
            label: 'Clip 1',
            path: '/videos/a.mp4',
          ),
        ],
      );

      state.replaceClipSource(
        'a',
        sourcePath: '/media/new.mp4',
        fileName: 'new.mp4',
        sourceDuration: const Duration(seconds: 20),
      );

      // The project's one clip reference IS the new path…
      expect(
        projectFileRefs(state.project),
        [
          const ProjectFileRef(
            label: 'Clip 1',
            path: '/media/new.mp4',
          ),
        ],
      );
      // …and the check finds nothing missing: the old path no
      // longer appears anywhere in it.
      expect(
        missingProjectFiles(state.project, fileExists: exists),
        isEmpty,
      );
    });
  });

  group('thumbnails: the filmstrip follows the new source', () {
    test('a replaced source re-extracts under a new cache key; '
        'the old file\'s frames are never served for it',
        () async {
      final dir =
          await Directory.systemTemp.createTemp('editor_replace_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      // A runner that writes dummy frame bytes and records
      // every ask, behind the REAL thumbnail service and its
      // REAL cache key.
      final runner = FakeFfmpegRunner();
      final service = FfmpegThumbnailService(
        runner: runner,
        cacheDirOverride: Directory('${dir.path}/cache'),
      );
      // The same clip (same id, same window) over two files —
      // the before and after of a replace.
      Clip over(String path) => Clip(
            id: 'a',
            sourcePath: path,
            fileName: path.split('/').last,
            sourceDuration: const Duration(seconds: 10),
            trimStart: const Duration(seconds: 1),
            trimEnd: const Duration(seconds: 5),
            sourceWidth: 640,
            sourceHeight: 360,
          );

      // The old source extracts four frames, each read from
      // the old file.
      final oldFrames = await service.thumbnailsFor(over('/media/old.mp4'));
      expect(oldFrames, hasLength(4));
      expect(runner.calls, hasLength(4));
      for (final call in runner.calls) {
        expect(call[call.indexOf('-i') + 1], '/media/old.mp4');
      }

      // The replaced source MISSES the cache (its key carries
      // the new path): four fresh extractions, each reading
      // the NEW file, landing in different cache files.
      final newFrames =
          await service.thumbnailsFor(over('/media/new.mp4'));
      expect(newFrames, hasLength(4));
      expect(runner.calls, hasLength(8));
      for (final call in runner.calls.sublist(4)) {
        expect(call[call.indexOf('-i') + 1], '/media/new.mp4');
      }
      expect(
        newFrames.map((f) => f.path),
        isNot(oldFrames.map((f) => f.path)),
      );

      // And a repeat ask for the new source is served from
      // ITS cache — no third extraction.
      final again = await service.thumbnailsFor(over('/media/new.mp4'));
      expect(runner.calls, hasLength(8));
      expect(again.map((f) => f.path), newFrames.map((f) => f.path));
    });
  });

  group('panel: the pick flows', () {
    // A one-clip state, the widget tests' seeded shape: a
    // ten-second clip, windowed by the test that needs one.
    EditorState seededState() {
      final state = EditorState();
      state.addClips([
        state.makeClip(
          sourcePath: '/tmp/test_clip.mp4',
          fileName: 'test_clip.mp4',
          sourceDuration: const Duration(seconds: 10),
          sourceWidth: 1280,
          sourceHeight: 720,
        ),
      ]);
      return state;
    }

    // The Scrollable inside the video tool line.
    Finder toolLineScrollable() => find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.byType(Scrollable),
        );

    // One tool's label inside the video tool line.
    Finder toolLabel(String label) => find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.text(label),
        );

    // Pumps a fixed stretch of frames (the seeded editor's
    // preview spinner never settles — the feature shots'
    // shape).
    Future<void> pumpFrames(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    // Opens the Trim tool from the tool line.
    Future<void> openTrim(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        toolLabel('Trim'),
        120,
        scrollable: toolLineScrollable(),
      );
      await tester.ensureVisible(toolLabel('Trim'));
      await tester.pump();
      await tester.tap(toolLabel('Trim'));
      await pumpFrames(tester);
    }

    // Scrolls inside the Trim panel until [finder] shows (the
    // feature shots' reveal shape).
    Future<void> revealInTrim(
      WidgetTester tester,
      Finder finder,
    ) async {
      final scrollable = find
          .descendant(
            of: find.byKey(const ValueKey<String>('trim-panel-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
      await tester.ensureVisible(finder);
      await pumpFrames(tester);
    }

    // The Replace button's finder.
    Finder replaceButton() =>
        find.byKey(const ValueKey<String>('trim-replace-clip'));

    // Pumps the editor with the wave-57 seams: [probe] answers
    // the facts, [pick] is what the replace picker hands back
    // (null = the user cancelled).
    Future<void> pumpEditor(
      WidgetTester tester,
      EditorState state, {
      required FakeMediaProbe probe,
      required ReplaceClipPick? pick,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            thumbnailService: FakeThumbnailService(),
            mediaProbe: probe,
            replaceClipPicker: () async => pick,
            // Every file "exists": the seeded paths are made-up
            // ones, and the open-time missing-files check must
            // not flag them over these flows.
            fileExists: (_) => true,
          ),
        ),
      );
      await tester.pump();
    }

    // Lets a shown SnackBar finish and leave, so no timer is
    // left pending when the test ends.
    Future<void> drainSnackBar(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await pumpFrames(tester);
    }

    testWidgets('the Replace row stands in the Trim panel',
        (tester) async {
      final state = seededState();
      await pumpEditor(tester, state, probe: FakeMediaProbe(), pick: null);
      await openTrim(tester);
      await revealInTrim(tester, replaceButton());
      expect(replaceButton(), findsOneWidget);
      expect(
        find.text('Replace this clip\u2019s video\u2026'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Swap the video file but keep'),
        findsOneWidget,
      );
      // No swap yet: no outcome line stands.
      expect(find.text('Clip replaced.'), findsNothing);
    });

    testWidgets('picking a fitting video swaps the source, keeps '
        'the edit, and says "Clip replaced."', (tester) async {
      final state = seededState();
      // An edit fact standing before the swap: a 1.5x speed.
      final id = state.project.clips.single.id;
      state.setSpeed(id, 1.5);
      final probe = FakeMediaProbe(
        facts: {
          '/media/new.mp4': const MediaInfo(
            duration: Duration(seconds: 90),
            width: 1920,
            height: 1080,
            hasAudio: false,
          ),
        },
      );
      await pumpEditor(
        tester,
        state,
        probe: probe,
        pick: (path: '/media/new.mp4', name: 'new.mp4'),
      );
      await openTrim(tester);
      await revealInTrim(tester, replaceButton());
      await tester.tap(replaceButton());
      await pumpFrames(tester);

      // The pick was probed before anything moved.
      expect(probe.asks, ['/media/new.mp4']);
      // The source facts are the new file's…
      final clip = state.project.clips.single;
      expect(clip.sourcePath, '/media/new.mp4');
      expect(clip.fileName, 'new.mp4');
      expect(clip.sourceDuration, const Duration(seconds: 90));
      expect(clip.sourceWidth, 1920);
      expect(clip.sourceHeight, 1080);
      expect(clip.hasAudio, isFalse);
      // …the edit facts stand (the speed, the whole window)…
      expect(clip.speed, 1.5);
      expect(clip.trimStart, Duration.zero);
      expect(clip.trimEnd, const Duration(seconds: 10));
      // …and the panel says so, naming the new file as the
      // selected clip.
      expect(find.text('Clip replaced.'), findsOneWidget);
      expect(find.text('Selected: new.mp4'), findsOneWidget);
    });

    testWidgets('a shorter video pulls the used part in and the '
        'panel says so', (tester) async {
      final state = seededState();
      // The used part is the clip's last four seconds.
      final id = state.project.clips.single.id;
      state.setTrim(id, trimStart: const Duration(seconds: 6));
      final probe = FakeMediaProbe(
        facts: {
          '/media/shorter.mp4': const MediaInfo(
            duration: Duration(seconds: 8),
            width: 1280,
            height: 720,
            hasAudio: true,
          ),
        },
      );
      await pumpEditor(
        tester,
        state,
        probe: probe,
        pick: (path: '/media/shorter.mp4', name: 'shorter.mp4'),
      );
      await openTrim(tester);
      await revealInTrim(tester, replaceButton());
      await tester.tap(replaceButton());
      await pumpFrames(tester);

      // The end pulled in to the new length; the start stands.
      final clip = state.project.clips.single;
      expect(clip.trimStart, const Duration(seconds: 6));
      expect(clip.trimEnd, const Duration(seconds: 8));
      // The pulled-in outcome line, in plain words.
      expect(
        find.text(
          'The new video is shorter, so this clip\u2019s used '
          'part was pulled in to fit.',
        ),
        findsOneWidget,
      );
      expect(find.text('Clip replaced.'), findsNothing);
    });

    testWidgets('an unreadable pick changes nothing and says why, '
        'with the real reason', (tester) async {
      final state = seededState();
      final before = jsonEncode(state.project.toJson());
      final probe = FakeMediaProbe(
        failures: {
          '/media/broken.mp4':
              Exception('ffprobe could not read the file'),
        },
      );
      await pumpEditor(
        tester,
        state,
        probe: probe,
        pick: (path: '/media/broken.mp4', name: 'broken.mp4'),
      );
      await openTrim(tester);
      await revealInTrim(tester, replaceButton());
      await tester.tap(replaceButton());
      await pumpFrames(tester);

      // The refusal carries the prober's own words, not a
      // generic "failed" (LESSONS rule 3, the import flow's
      // error shape).
      expect(
        find.textContaining('Could not use broken.mp4 for this clip:'),
        findsOneWidget,
      );
      expect(
        find.textContaining('ffprobe could not read the file'),
        findsOneWidget,
      );
      // NOTHING changed: the project is byte-for-byte what it
      // was, and no outcome line stands.
      expect(jsonEncode(state.project.toJson()), before);
      expect(find.text('Clip replaced.'), findsNothing);
      await drainSnackBar(tester);
    });

    testWidgets('a cancelled pick probes nothing and changes '
        'nothing', (tester) async {
      final state = seededState();
      final before = jsonEncode(state.project.toJson());
      final probe = FakeMediaProbe();
      await pumpEditor(tester, state, probe: probe, pick: null);
      await openTrim(tester);
      await revealInTrim(tester, replaceButton());
      await tester.tap(replaceButton());
      await pumpFrames(tester);
      expect(probe.asks, isEmpty);
      expect(jsonEncode(state.project.toJson()), before);
      expect(find.text('Clip replaced.'), findsNothing);
    });
  });
}
