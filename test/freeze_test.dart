// freeze_test.dart — WAVE 55: Freeze the ending (hold a clip's
// last picture still for a few extra seconds).
//
// The model's duration truth (the hold is added AFTER speed,
// in exactly one place: effectiveDuration = playedDuration +
// freezeDuration), the JSON round-trip and its leniency, the
// state's dealings (one undo step per change, the offered
// lengths only, the freeze staying with the SECOND half on a
// split, Cut Silences refusing a frozen clip), the builder's
// chains (tpad / apad at the end of the segment, byte-identical
// when off), and the Trim panel's chips plus the status line's
// longer total. The real-ffmpeg proof lives in
// freeze_smoke_test.dart.

import 'dart:convert';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/silence_range.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A clip value with the knobs these tests turn.
Clip clip({
  String id = 'a',
  int sourceSeconds = 60,
  int trimStartSeconds = 0,
  int trimEndSeconds = 10,
  double speed = 1.0,
  SpeedCurve speedCurve = SpeedCurve.none,
  bool hasAudio = true,
  bool reversed = false,
  Duration freeze = Duration.zero,
}) {
  return Clip(
    id: id,
    sourcePath: '/videos/$id.mp4',
    fileName: '$id.mp4',
    sourceDuration: Duration(seconds: sourceSeconds),
    trimStart: Duration(seconds: trimStartSeconds),
    trimEnd: Duration(seconds: trimEndSeconds),
    sourceWidth: 1280,
    sourceHeight: 720,
    hasAudio: hasAudio,
    speed: speed,
    speedCurve: speedCurve,
    reversed: reversed,
    freezeDuration: freeze,
  );
}

// A one-clip project on the landscape 720p canvas.
Project projectOf(Clip clip) {
  return Project(
    canvas: CanvasPreset.landscape169,
    quality: ExportQuality.p720,
    clips: [clip],
  );
}

// Reads the -filter_complex argument out of a built command.
String filterOf(List<String> args) =>
    args[args.indexOf('-filter_complex') + 1];

void main() {
  group('model', () {
    test('a fresh clip has no freeze, and its two lengths agree',
        () {
      final c = clip();
      expect(c.freezeDuration, Duration.zero);
      expect(c.effectiveDuration, c.playedDuration);
      expect(c.effectiveDuration, const Duration(seconds: 10));
    });

    test('copyWith sets and clears the freeze, keeping the rest',
        () {
      final c = clip(speed: 1.5)
          .copyWith(freezeDuration: const Duration(seconds: 3));
      expect(c.freezeDuration, const Duration(seconds: 3));
      expect(c.speed, 1.5);
      expect(
        c.copyWith(freezeDuration: Duration.zero).freezeDuration,
        Duration.zero,
      );
      // Untouched by a copy that does not mention it.
      expect(
        c.copyWith(speed: 2.0).freezeDuration,
        const Duration(seconds: 3),
      );
    });

    test('the JSON round-trip keeps the freeze', () {
      final c = clip(freeze: const Duration(seconds: 5));
      final back = Clip.fromJson(
        jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>,
      );
      expect(back.freezeDuration, const Duration(seconds: 5));
      expect(back.toJson(), c.toJson());
    });

    test('legacy JSON without the key loads with no freeze', () {
      // A save from before Freeze existed.
      final legacy = clip().toJson()..remove('freezeUs');
      expect(Clip.fromJson(legacy).freezeDuration, Duration.zero);
    });

    test('a damaged stored freeze is pinned into the offered '
        'range', () {
      // Negative: no hold.
      final negative = clip().toJson()..['freezeUs'] = -2000000;
      expect(Clip.fromJson(negative).freezeDuration, Duration.zero);
      // Past the longest choice: pinned to it.
      final over = clip().toJson()..['freezeUs'] = 9000000;
      expect(
        Clip.fromJson(over).freezeDuration,
        const Duration(seconds: 5),
      );
    });

    test('duration maths: the hold adds AFTER speed, in full',
        () {
      // Plain 1x: 10 s window, 3 s hold.
      final plain = clip(freeze: const Duration(seconds: 3));
      expect(plain.playedDuration, const Duration(seconds: 10));
      expect(plain.effectiveDuration, const Duration(seconds: 13));
      // 2x: the window plays in 5 s, the hold still runs its
      // full 3 s — never halved by the speed.
      final fast = clip(speed: 2.0, freeze: const Duration(seconds: 3));
      expect(fast.playedDuration, const Duration(seconds: 5));
      expect(fast.effectiveDuration, const Duration(seconds: 8));
      // 0.5x: the window plays in 20 s, plus the hold.
      final slow =
          clip(speed: 0.5, freeze: const Duration(seconds: 3));
      expect(slow.playedDuration, const Duration(seconds: 20));
      expect(slow.effectiveDuration, const Duration(seconds: 23));
    });

    test('duration maths: a curve\u2019s sum, then the hold', () {
      // Hero Time on a 6 s window plays 1 + 4 + 1 = 6 s.
      final curved = clip(
        trimEndSeconds: 6,
        speedCurve: SpeedCurve.heroTime,
        freeze: const Duration(seconds: 2),
      );
      expect(curved.playedDuration, const Duration(seconds: 6));
      expect(curved.effectiveDuration, const Duration(seconds: 8));
    });

    test('the backwards flag changes no duration; the hold '
        'still adds', () {
      final back = clip(reversed: true, freeze: const Duration(seconds: 2));
      expect(back.playedDuration, const Duration(seconds: 10));
      expect(back.effectiveDuration, const Duration(seconds: 12));
    });

    test('the project total counts the hold', () {
      final project = projectOf(clip(freeze: const Duration(seconds: 3)));
      expect(project.totalDuration, const Duration(seconds: 13));
    });

    test('an output offset inside the hold maps to the '
        'window\u2019s end', () {
      // 10 s window at 1x with a 3 s hold: export 12 s in is
      // inside the hold — the held frame is the window's last
      // frame, source offset 10 s.
      final c = clip(freeze: const Duration(seconds: 3));
      expect(
        c.sourceOffsetForOutputOffset(const Duration(seconds: 12)),
        const Duration(seconds: 10),
      );
      // Inside the played part the mapping is untouched.
      expect(
        c.sourceOffsetForOutputOffset(const Duration(seconds: 5)),
        const Duration(seconds: 5),
      );
      // At 2x the played part ends at 5 s out; 6 s out is in
      // the hold and maps to the window's end too.
      final fast = clip(speed: 2.0, freeze: const Duration(seconds: 3));
      expect(
        fast.sourceOffsetForOutputOffset(const Duration(seconds: 3)),
        const Duration(seconds: 6),
      );
      expect(
        fast.sourceOffsetForOutputOffset(const Duration(seconds: 6)),
        const Duration(seconds: 10),
      );
    });
  });

  group('state', () {
    // A state holding one clip of [seconds], selected.
    EditorState stateWith(int seconds) {
      final state = EditorState();
      state.addClips([
        state.makeClip(
          sourcePath: '/videos/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: Duration(seconds: seconds),
        ),
      ]);
      return state;
    }

    test('setClipFreeze sets the hold in ONE undo step', () {
      final state = stateWith(10);
      final before = jsonEncode(state.project.toJson());
      state.setClipFreeze(
        state.project.clips.single.id,
        const Duration(seconds: 3),
      );
      expect(
        state.project.clips.single.freezeDuration,
        const Duration(seconds: 3),
      );
      // One undo returns the project to exactly what it was.
      state.undo();
      expect(jsonEncode(state.project.toJson()), before);
      // And redo brings the hold back.
      state.redo();
      expect(
        state.project.clips.single.freezeDuration,
        const Duration(seconds: 3),
      );
    });

    test('setting the hold the clip already has spends no step',
        () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipFreeze(id, const Duration(seconds: 2));
      // Already 2 s: a second call must not commit.
      state.setClipFreeze(id, const Duration(seconds: 2));
      state.undo();
      expect(state.project.clips.single.freezeDuration, Duration.zero);
      // The next undo is the addClips step — the no-op left
      // nothing of its own behind.
      state.undo();
      expect(state.project.clips, isEmpty);
    });

    test('a length the panel never offered is refused', () {
      final state = stateWith(10);
      final before = jsonEncode(state.project.toJson());
      state.setClipFreeze(
        state.project.clips.single.id,
        const Duration(seconds: 4),
      );
      expect(state.project.clips.single.freezeDuration, Duration.zero);
      expect(jsonEncode(state.project.toJson()), before);
    });

    test('setClipFreeze on a missing clip is a safe no-op', () {
      final state = stateWith(10);
      final before = jsonEncode(state.project.toJson());
      state.setClipFreeze('nope', const Duration(seconds: 3));
      expect(jsonEncode(state.project.toJson()), before);
    });

    test('splitting keeps the freeze on the SECOND half only',
        () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipFreeze(id, const Duration(seconds: 3));
      state.splitClip(id, const Duration(seconds: 4));
      final halves = state.project.clips;
      expect(halves, hasLength(2));
      // The first half's end is the cut, not an ending.
      expect(halves[0].freezeDuration, Duration.zero);
      expect(halves[0].effectiveDuration, const Duration(seconds: 4));
      // The second half ends where the clip ended: it holds.
      expect(halves[1].freezeDuration, const Duration(seconds: 3));
      expect(halves[1].effectiveDuration, const Duration(seconds: 9));
      // Joined, the halves take exactly the room the whole
      // clip took.
      expect(
        halves[0].effectiveDuration + halves[1].effectiveDuration,
        const Duration(seconds: 13),
      );
    });

    test('splitting a backwards frozen clip: the freeze stays '
        'with the half that plays last', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipReversed(id, true);
      state.setClipFreeze(id, const Duration(seconds: 3));
      state.splitClip(id, const Duration(seconds: 4));
      final halves = state.project.clips;
      expect(halves, hasLength(2));
      // First half (plays first): the window's end portion,
      // no freeze — its end is the cut.
      expect(halves[0].trimStart, const Duration(seconds: 6));
      expect(halves[0].freezeDuration, Duration.zero);
      // Second half (plays last, ends the clip's play): the
      // freeze is its ending.
      expect(halves[1].trimEnd, const Duration(seconds: 6));
      expect(halves[1].freezeDuration, const Duration(seconds: 3));
    });

    test('a split point aimed into the hold cuts nothing', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipFreeze(id, const Duration(seconds: 3));
      // Aim the split point at 12 s — inside the hold.
      state.selectClip(id);
      state.setSplitOffset(const Duration(seconds: 12));
      final c = state.project.clips.single;
      // The point pins to the moving part's end...
      expect(state.splitOffsetFor(c), const Duration(seconds: 10));
      final before = jsonEncode(state.project.toJson());
      // ...where Split has always declined to cut.
      state.splitClip(id, state.splitOffsetFor(c));
      expect(state.project.clips, hasLength(1));
      expect(jsonEncode(state.project.toJson()), before);
    });

    test('Cut Silences refuses a frozen clip, untouched', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipFreeze(id, const Duration(seconds: 2));
      final before = jsonEncode(state.project.toJson());
      final result = state.cutSilences(id, const [
        SilenceRange(
          start: Duration(seconds: 4),
          end: Duration(seconds: 6),
        ),
      ]);
      expect(result.cut, 0);
      expect(result.tooSmall, 0);
      expect(jsonEncode(state.project.toJson()), before);
    });
  });

  group('builder', () {
    final builder = FfmpegCommandBuilder();

    test('an unfrozen clip\u2019s graph is byte-identical to the '
        'pre-wave chain (no tpad, no apad)', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(trimEndSeconds: 4)),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        '[0:v]scale=1280:720:force_original_aspect_ratio=decrease'
        ',pad=1280:720:(ow-iw)/2:(oh-ih)/2:color=black'
        ',setsar=1,fps=30,format=yuv420p[v0];'
        '[0:a]aresample=48000'
        ',aformat=sample_fmts=fltp:channel_layouts=stereo[a0];'
        '[v0][a0]concat=n=1:v=1:a=1[vout][aout]',
      );
      expect(filter, isNot(contains('tpad')));
      expect(filter, isNot(contains('apad')));
    });

    test('a frozen clip: tpad at the very end of the video '
        'chain, apad at the end of the audio chain', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          freeze: const Duration(seconds: 3),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        '[0:v]scale=1280:720:force_original_aspect_ratio=decrease'
        ',pad=1280:720:(ow-iw)/2:(oh-ih)/2:color=black'
        ',setsar=1,fps=30,format=yuv420p'
        ',tpad=stop_mode=clone:stop_duration=3.000[v0];'
        '[0:a]aresample=48000'
        ',aformat=sample_fmts=fltp:channel_layouts=stereo'
        ',apad=pad_dur=3.000[a0];'
        '[v0][a0]concat=n=1:v=1:a=1[vout][aout]',
      );
    });

    test('a frozen clip at 2x: the hold is NOT halved by the '
        'speed', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          speed: 2.0,
          freeze: const Duration(seconds: 3),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(filter, contains('setpts=PTS/2'));
      expect(filter, contains('stop_duration=3.000'));
      expect(filter, contains('apad=pad_dur=3.000'));
    });

    test('a frozen backwards clip holds its last PLAYED frame: '
        'tpad lands after reverse', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          reversed: true,
          freeze: const Duration(seconds: 2),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(filter.indexOf(',reverse,'), greaterThan(-1));
      expect(
        filter.indexOf('tpad=stop_mode=clone'),
        greaterThan(filter.indexOf(',reverse,')),
      );
      // The audio mirrors it: reversed first, then the pad.
      expect(
        filter.indexOf('apad=pad_dur=2.000'),
        greaterThan(filter.indexOf('areverse')),
      );
    });

    test('a frozen clip with no audio stays on generated '
        'silence, padded to match', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          hasAudio: false,
          freeze: const Duration(seconds: 2),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains(
          'anullsrc=channel_layout=stereo:sample_rate=48000'
          ',atrim=0:4.000,apad=pad_dur=2.000[a0]',
        ),
      );
    });

    test('a frozen curved clip: the pieces play, then the '
        'audio concat is padded', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 6,
          speedCurve: SpeedCurve.heroTime,
          freeze: const Duration(seconds: 2),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(filter, contains('tpad=stop_mode=clone:stop_duration=2.000'));
      expect(
        filter,
        contains('concat=n=3:v=0:a=1,apad=pad_dur=2.000[a0]'),
      );
    });

    test('a frozen curved SILENT clip: one silence spanning '
        'the curve\u2019s sum plus the hold', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 6,
          speedCurve: SpeedCurve.heroTime,
          hasAudio: false,
          freeze: const Duration(seconds: 2),
        )),
        outputPath: '/out/final.mp4',
      ));
      // Hero Time on 6 s plays 6 s; the silence is cut to
      // effectiveDuration = 6 + 2 = 8 s, no separate pad.
      expect(filter, contains(',atrim=0:8.000[a0]'));
      expect(filter, isNot(contains('apad')));
    });
  });

  group('panels', () {
    // The tool line's scrollable (the widget test's shape).
    Finder toolLineScrollable() => find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.byType(Scrollable),
        );

    // One tool's label inside the tool line.
    Finder toolLabel(String label) => find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.text(label),
        );

    // The named panel's own scroll view.
    Finder panelScrollable(String key) => find
        .descendant(
          of: find.byKey(ValueKey<String>(key)),
          matching: find.byType(Scrollable),
        )
        .first;

    // A state holding one clip of [seconds], selected.
    EditorState stateWith(int seconds) {
      final state = EditorState();
      state.addClips([
        state.makeClip(
          sourcePath: '/tmp/test_clip.mp4',
          fileName: 'test_clip.mp4',
          sourceDuration: Duration(seconds: seconds),
          sourceWidth: 1280,
          sourceHeight: 720,
        ),
      ]);
      return state;
    }

    // Pumps the editor and opens the named tool's panel.
    Future<void> openTool(
      WidgetTester tester,
      EditorState state,
      String label,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            thumbnailService: FakeThumbnailService(),
          ),
        ),
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        toolLabel(label),
        120,
        scrollable: toolLineScrollable(),
      );
      await tester.tap(toolLabel(label));
      await tester.pump();
    }

    testWidgets('Trim panel: the Freeze chips set and clear '
        'the hold', (tester) async {
      final state = stateWith(10);
      await openTool(tester, state, 'Trim');
      // The heading and all five chips are in the panel.
      final heading = find.text('Freeze the ending');
      await tester.scrollUntilVisible(
        heading,
        60,
        scrollable: panelScrollable('trim-panel-scroll'),
      );
      expect(heading, findsOneWidget);
      for (final seconds in [0, 1, 2, 3, 5]) {
        expect(
          find.byKey(ValueKey<String>('trim-freeze-$seconds')),
          findsOneWidget,
        );
      }
      // None is selected to start with.
      final noneChip = find.byKey(
        const ValueKey<String>('trim-freeze-0'),
      );
      expect(tester.widget<ChoiceChip>(noneChip).selected, isTrue);
      // Tap 3s: the state carries the hold and the chip shows it.
      final chip3 = find.byKey(
        const ValueKey<String>('trim-freeze-3'),
      );
      await tester.scrollUntilVisible(
        chip3,
        60,
        scrollable: panelScrollable('trim-panel-scroll'),
      );
      await tester.tap(chip3);
      await tester.pump();
      expect(
        state.project.clips.single.freezeDuration,
        const Duration(seconds: 3),
      );
      expect(tester.widget<ChoiceChip>(chip3).selected, isTrue);
      expect(tester.widget<ChoiceChip>(noneChip).selected, isFalse);
      // Tap None: the hold clears.
      await tester.tap(noneChip);
      await tester.pump();
      expect(state.project.clips.single.freezeDuration, Duration.zero);
    });

    testWidgets('the status line shows the longer total once '
        'a freeze is on', (tester) async {
      final state = stateWith(10);
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            thumbnailService: FakeThumbnailService(),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Total length: 10.0s'), findsOneWidget);
      // Freeze the clip's ending for 3 s: the line follows
      // from the model — 10 s of play plus the 3 s hold.
      state.setClipFreeze(
        state.project.clips.single.id,
        const Duration(seconds: 3),
      );
      await tester.pump();
      expect(find.text('Total length: 13.0s'), findsOneWidget);
    });
  });
}
