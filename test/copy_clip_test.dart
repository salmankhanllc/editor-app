// copy_clip_test.dart — WAVE 61: Copy a clip — duplicate
// the selected clip right after itself on the timeline, with
// every setting it carries.
//
// The dealings these tests pin: the copy is the original in
// every stored fact except its id (a fresh one, minted the
// splitClip way), it lands IMMEDIATELY after the original,
// and the whole tap is one undo step. The selection moves
// onto the copy when the copied clip was the selected one
// (and stays put when it was not), and the split point never
// rides onto the copy: it stays with the original clip —
// retired to the middle when the selection moves away from
// that clip, standing untouched when it does not. An ignored
// clip copies as ignored and adds no time; a plain copy
// grows the total by exactly its own length. The builder
// reads clips, not ids, so a copy alone builds the very
// command the original alone builds.

import 'dart:convert';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/audio_fix.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A clip with every EDIT fact set to a distinctive value, so
// a copy that quietly dropped or reset any one of them fails
// a test: a 2s–8s window of a 60-second file, played at 1.5x
// backwards with a 3-second freeze, 1s/2s sound fades, a
// dosed Vignette and a Voice Fix. (Backwards + a plain speed
// stand together; only a curve excludes backwards, and this
// clip has none.)
Clip richClip({String id = 'a', bool ignored = false}) {
  return Clip(
    id: id,
    sourcePath: '/videos/$id.mp4',
    fileName: '$id.mp4',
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
    ignored: ignored,
    reversed: true,
    freezeDuration: const Duration(seconds: 3),
    fadeInDuration: const Duration(seconds: 1),
    fadeOutDuration: const Duration(seconds: 2),
  );
}

// A plain clip over a [sourceSeconds]-long file, used whole.
Clip plainClip({String id = 'a', int sourceSeconds = 10}) {
  return Clip(
    id: id,
    sourcePath: '/videos/$id.mp4',
    fileName: '$id.mp4',
    sourceDuration: Duration(seconds: sourceSeconds),
    trimStart: Duration.zero,
    trimEnd: Duration(seconds: sourceSeconds),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
}

// A one-clip project on the landscape 720p canvas (the
// builder tests' shape).
Project projectOf(Clip clip) {
  return Project(
    canvas: CanvasPreset.landscape169,
    quality: ExportQuality.p720,
    clips: [clip],
  );
}

void main() {
  group('state: the copy itself', () {
    test('the copy lands immediately after its original, '
        'under a fresh id, and the selection moves onto it',
        () {
      final state = EditorState();
      state.addClips([
        plainClip(id: 'a'),
        plainClip(id: 'b'),
        plainClip(id: 'c'),
      ]);
      // The user is working on the middle clip.
      state.selectClip('b');

      state.copyClip('b');

      // Four clips: the copy stands between b and c.
      final ids = state.project.clips.map((c) => c.id).toList();
      expect(ids, hasLength(4));
      expect(ids[0], 'a');
      expect(ids[1], 'b');
      expect(ids[3], 'c');
      // The copy's id is fresh: not the original's, not any
      // other clip's, and minted in the house pattern.
      final copyId = ids[2];
      expect(copyId, isNot('b'));
      expect(ids.toSet(), hasLength(4));
      expect(copyId, matches(RegExp(r'^clip-\d+$')));
      // The selection moved onto the copy.
      expect(state.selectedClipId, copyId);
      expect(state.selectedClip?.id, copyId);
    });

    test('copying the last clip puts the copy at the end',
        () {
      final state = EditorState();
      state.addClips([plainClip(id: 'a'), plainClip(id: 'b')]);

      state.copyClip('b');

      final ids = state.project.clips.map((c) => c.id).toList();
      expect(ids, hasLength(3));
      expect(ids[0], 'a');
      expect(ids[1], 'b');
      expect(ids[2], isNot('b'));
    });

    test('the copy\'s stored JSON differs from the '
        'original\'s ONLY in id', () {
      final state = EditorState();
      final original = richClip(id: 'a');
      state.addClips([original]);

      state.copyClip('a');

      final clips = state.project.clips;
      expect(clips, hasLength(2));
      // Same clip back: the original itself is untouched.
      expect(clips[0].toJson(), original.toJson());
      // The copy: every stored field the same but the id.
      final copyJson = clips[1].toJson();
      final originalJson = clips[0].toJson();
      expect(copyJson['id'], isNot(originalJson['id']));
      copyJson.remove('id');
      originalJson.remove('id');
      expect(copyJson, originalJson);
    });

    test('an ignored clip copies as ignored and adds no '
        'time; a plain copy grows the total by its own '
        'length', () {
      // The ignored copy: the flag rides through, and the
      // total — which counts no time for ignored clips —
      // does not move.
      final ignoredState = EditorState();
      ignoredState.addClips([richClip(id: 'a', ignored: true)]);
      final ignoredTotal = ignoredState.project.totalDuration;
      ignoredState.copyClip('a');
      expect(ignoredState.project.clips, hasLength(2));
      expect(ignoredState.project.clips[1].ignored, isTrue);
      expect(ignoredState.project.totalDuration, ignoredTotal);

      // The plain copy: the total grows by exactly the
      // copy's effective length (window ÷ speed + freeze).
      final state = EditorState();
      final clip = richClip(id: 'a');
      state.addClips([clip]);
      final before = state.project.totalDuration;
      expect(before, clip.effectiveDuration);
      state.copyClip('a');
      expect(
        state.project.totalDuration,
        before + clip.effectiveDuration,
      );
    });

    test('one undo step removes the copy and restores the '
        'project byte-for-byte; redo brings the copy back',
        () {
      final state = EditorState();
      state.addClips([richClip(id: 'a'), plainClip(id: 'b')]);
      final before = jsonEncode(state.project.toJson());

      state.copyClip('a');
      expect(state.project.clips, hasLength(3));
      expect(jsonEncode(state.project.toJson()), isNot(before));
      // The copy as it stood, for the redo comparison.
      final copiedJson = jsonEncode(state.project.toJson());

      // ONE undo: the project is exactly what it was.
      state.undo();
      expect(jsonEncode(state.project.toJson()), before);
      expect(state.canRedo, isTrue);

      // Redo re-applies the copy as it stood, byte-for-byte.
      // (The SELECTION is transient state, not part of the
      // snapshot: the undo's fallback moved it, and redo does
      // not promise it back — the standing undo habit.)
      state.redo();
      expect(state.project.clips, hasLength(3));
      expect(jsonEncode(state.project.toJson()), copiedJson);
    });

    test('an unknown clip id is a no-op and spends no undo '
        'step', () {
      final state = EditorState();
      state.addClips([plainClip(id: 'a')]);
      final before = jsonEncode(state.project.toJson());

      state.copyClip('no-such-clip');

      expect(jsonEncode(state.project.toJson()), before);
      // The one undo step on the stack is still the
      // addClips: undoing lands on the empty project,
      // proving the miss spent nothing.
      state.undo();
      expect(state.project.clips, isEmpty);
    });
  });

  group('state: the split point', () {
    test('the split point does not ride onto the copy: '
        'copying the selected clip retires it to the middle',
        () {
      final state = EditorState();
      final clip = plainClip(id: 'a');
      state.addClips([clip]);
      // A split point set on the selected (only) clip.
      state.setSplitOffset(const Duration(seconds: 3));
      expect(state.splitOffsetFor(clip),
          const Duration(seconds: 3));

      state.copyClip('a');

      // The selection is the copy, and ITS split point is
      // the middle of the used part — where Split has
      // always cut a fresh selection — not the original's
      // stored 3 seconds.
      final copy = state.selectedClip!;
      expect(copy.id, isNot('a'));
      expect(
        state.splitOffsetFor(copy),
        copy.playedDuration ~/ 2,
      );
      expect(
        state.splitOffsetFor(copy),
        isNot(const Duration(seconds: 3)),
      );
    });

    test('copying a clip that is not selected leaves the '
        'selection and its split point standing', () {
      final state = EditorState();
      final a = plainClip(id: 'a');
      state.addClips([a, plainClip(id: 'b')]);
      // The user is working on a, with a split point set.
      state.selectClip('a');
      state.setSplitOffset(const Duration(seconds: 3));
      expect(state.splitOffsetFor(a), const Duration(seconds: 3));

      state.copyClip('b');

      // The selection never moved, and the point still
      // stands against the clip it was set on.
      expect(state.selectedClipId, 'a');
      expect(state.splitOffsetFor(state.project.clips[0]),
          const Duration(seconds: 3));
      // The copy of b still landed after b.
      expect(state.project.clips, hasLength(3));
      expect(state.project.clips[1].id, 'b');
    });
  });

  group('builder', () {
    test('a copy alone builds exactly the original\'s '
        'command (the builder reads clips, not ids)', () {
      final builder = FfmpegCommandBuilder();
      final state = EditorState();
      // A backwards, frozen, faded clip: if any stage of
      // the graph secretly keyed off the clip's id, the two
      // commands would part ways here.
      state.addClips([richClip(id: 'a')]);
      state.copyClip('a');
      final original = state.project.clips[0];
      final copy = state.project.clips[1];

      final originalArgs = builder.build(
        project: projectOf(original),
        outputPath: '/out/final.mp4',
      );
      final copyArgs = builder.build(
        project: projectOf(copy),
        outputPath: '/out/final.mp4',
      );

      expect(copyArgs, originalArgs);
    });
  });

  group('panel: the Copy button', () {
    // A one-clip state, the widget tests' seeded shape: a
    // ten-second clip.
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

    // Scrolls inside the Trim panel until [finder] shows
    // (the feature shots' reveal shape).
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

    // The Copy button's finder.
    Finder copyButton() =>
        find.byKey(const ValueKey<String>('trim-copy-clip'));

    testWidgets('the button stands in the Trim panel and '
        'one tap lands the copy on the timeline', (tester) async {
      final state = seededState();
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            thumbnailService: FakeThumbnailService(),
            // Every file "exists": the seeded paths are
            // made-up ones, and the open-time missing-files
            // check must not flag them over this flow.
            fileExists: (_) => true,
          ),
        ),
      );
      await tester.pump();
      await openTrim(tester);

      // The button stands in the panel, beside Replace.
      await revealInTrim(tester, copyButton());
      expect(copyButton(), findsOneWidget);
      expect(find.text('Copy this clip'), findsOneWidget);

      // One tap: the copy is made.
      await tester.tap(copyButton());
      await pumpFrames(tester);

      // The state carries two clips, the selection on the
      // copy, and the timeline shows both cards — numbered
      // by position, the standing habit, so the copy reads
      // as clip 2 of the same file.
      expect(state.project.clips, hasLength(2));
      expect(
        state.selectedClipId,
        state.project.clips[1].id,
      );
      expect(find.text('1. test_clip.mp4'), findsOneWidget);
      expect(find.text('2. test_clip.mp4'), findsOneWidget);
    });
  });
}
