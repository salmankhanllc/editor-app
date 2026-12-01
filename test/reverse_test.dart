// reverse_test.dart — WAVE 53: Play backwards (reverse a clip).
//
// The model flag and its two standing rules (the 30-second
// length cap and the speed-curve exclusion), the state's
// dealings (one undo step per flip, the cap refusal, a trim
// growing past the cap retiring the flag, split and Cut
// Silences cutting in the direction the clip plays), the
// builder's chains (reverse / areverse in their verified
// positions, byte-identical when off), and the Trim / Speed
// panels' switch and plain-words lines. The real-ffmpeg proof
// lives in reverse_smoke_test.dart.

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
    test('a fresh clip plays forwards and nothing applies', () {
      final c = clip();
      expect(c.reversed, isFalse);
      expect(c.reverseApplies, isFalse);
    });

    test('copyWith sets and clears the flag, keeping the rest', () {
      final c = clip(speed: 1.5).copyWith(reversed: true);
      expect(c.reversed, isTrue);
      expect(c.speed, 1.5);
      expect(c.copyWith(reversed: false).reversed, isFalse);
      // Untouched by a copy that does not mention it.
      expect(c.copyWith(speed: 2.0).reversed, isTrue);
    });

    test('the JSON round-trip keeps the flag', () {
      final c = clip(reversed: true);
      final back = Clip.fromJson(
        jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>,
      );
      expect(back.reversed, isTrue);
      expect(back.toJson(), c.toJson());
    });

    test('legacy JSON without the key loads forwards', () {
      // A save from before Play backwards existed.
      final legacy = clip().toJson()..remove('reversed');
      expect(Clip.fromJson(legacy).reversed, isFalse);
    });

    test('a stored curve retires a stored flag at load', () {
      // The two never stand together in a save this app
      // writes; one that somehow carries both keeps the
      // curve (see Clip.fromJson).
      final both = clip(reversed: true).toJson()
        ..['speedCurve'] = SpeedCurve.heroTime.name;
      final loaded = Clip.fromJson(both);
      expect(loaded.speedCurve, SpeedCurve.heroTime);
      expect(loaded.reversed, isFalse);
    });

    test('reverseApplies: at the cap yes, past it no', () {
      // Exactly 30 seconds of used window: applies.
      expect(
        clip(trimEndSeconds: 30, reversed: true).reverseApplies,
        isTrue,
      );
      // One second past: the flag stands but nothing applies.
      final over = clip(trimEndSeconds: 31, reversed: true);
      expect(over.reversed, isTrue);
      expect(over.reverseApplies, isFalse);
    });

    test('reverseApplies: a standing curve retires it', () {
      final both = clip(
        reversed: true,
        speedCurve: SpeedCurve.heroTime,
      );
      expect(both.reverseApplies, isFalse);
    });

    test('reversing changes no duration', () {
      // The window and the length are untouched by the flag:
      // the clip takes the same timeline room either way.
      expect(
        clip(speed: 2.0, reversed: true).effectiveDuration,
        clip(speed: 2.0).effectiveDuration,
      );
      expect(
        clip(trimEndSeconds: 7, reversed: true).trimLength,
        const Duration(seconds: 7),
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

    test('setClipReversed flips the flag in ONE undo step', () {
      final state = stateWith(10);
      final before = jsonEncode(state.project.toJson());
      state.setClipReversed(state.project.clips.single.id, true);
      expect(state.project.clips.single.reversed, isTrue);
      // One undo returns the project to exactly what it was.
      state.undo();
      expect(jsonEncode(state.project.toJson()), before);
    });

    test('setting the state the clip already has spends no step',
        () {
      final state = stateWith(10);
      state.setClipReversed(state.project.clips.single.id, true);
      // Already backwards: a second call must not commit.
      state.setClipReversed(state.project.clips.single.id, true);
      state.undo();
      expect(state.project.clips.single.reversed, isFalse);
      // The next undo is the addClips step — the no-op left
      // nothing of its own behind.
      state.undo();
      expect(state.project.clips, isEmpty);
    });

    test('setClipReversed on a missing clip is a safe no-op', () {
      final state = stateWith(10);
      final before = jsonEncode(state.project.toJson());
      state.setClipReversed('nope', true);
      expect(jsonEncode(state.project.toJson()), before);
    });

    test('the cap refuses: a 45-second window cannot turn on',
        () {
      final state = stateWith(60);
      // Trim the used window to 45 seconds (past the cap).
      state.setTrim(
        state.project.clips.single.id,
        trimEnd: const Duration(seconds: 45),
      );
      final before = jsonEncode(state.project.toJson());
      state.setClipReversed(state.project.clips.single.id, true);
      // Refused — flag off, and no undo step spent either.
      expect(state.project.clips.single.reversed, isFalse);
      expect(jsonEncode(state.project.toJson()), before);
    });

    test('a window of exactly 30 seconds may turn on', () {
      final state = stateWith(60);
      state.setTrim(
        state.project.clips.single.id,
        trimEnd: const Duration(seconds: 30),
      );
      state.setClipReversed(state.project.clips.single.id, true);
      expect(state.project.clips.single.reversed, isTrue);
    });

    test('turning backwards on retires a speed curve, same step',
        () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setSpeedCurve(id, SpeedCurve.heroTime);
      final before = jsonEncode(state.project.toJson());
      state.setClipReversed(id, true);
      final c = state.project.clips.single;
      expect(c.reversed, isTrue);
      expect(c.speedCurve, SpeedCurve.none);
      // One undo restores both halves of the dealing.
      state.undo();
      expect(jsonEncode(state.project.toJson()), before);
    });

    test('choosing a curve retires backwards; None does not', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipReversed(id, true);
      // Choosing None (not a curve) leaves the flag standing.
      state.setSpeedCurve(id, SpeedCurve.none);
      expect(state.project.clips.single.reversed, isTrue);
      // A real curve retires it, in the same step.
      state.setSpeedCurve(id, SpeedCurve.montage);
      final c = state.project.clips.single;
      expect(c.speedCurve, SpeedCurve.montage);
      expect(c.reversed, isFalse);
    });

    test('a plain speed keeps backwards (they compose)', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipReversed(id, true);
      state.setSpeed(id, 2.0);
      final c = state.project.clips.single;
      expect(c.reversed, isTrue);
      expect(c.speed, 2.0);
    });

    test('a trim growing past the cap retires the flag, same step',
        () {
      final state = stateWith(60);
      final id = state.project.clips.single.id;
      // A 20-second window, backwards on.
      state.setTrim(id, trimEnd: const Duration(seconds: 20));
      state.setClipReversed(id, true);
      final before = jsonEncode(state.project.toJson());
      // Grow the window to 45 seconds: the flag goes off in
      // the SAME undo step as the trim.
      state.setTrim(id, trimEnd: const Duration(seconds: 45));
      final c = state.project.clips.single;
      expect(c.trimLength, const Duration(seconds: 45));
      expect(c.reversed, isFalse);
      state.undo();
      expect(jsonEncode(state.project.toJson()), before);
    });

    test('a trim staying under the cap keeps the flag', () {
      final state = stateWith(60);
      final id = state.project.clips.single.id;
      state.setTrim(id, trimEnd: const Duration(seconds: 20));
      state.setClipReversed(id, true);
      state.setTrim(id, trimEnd: const Duration(seconds: 25));
      expect(state.project.clips.single.reversed, isTrue);
    });

    test('an ignored clip may carry the flag (moot, stored)', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipIgnored(id, true);
      state.setClipReversed(id, true);
      final c = state.project.clips.single;
      expect(c.ignored, isTrue);
      expect(c.reversed, isTrue);
    });

    test('splitting a backwards clip cuts from the window\u2019s '
        'end: the first half takes the later window', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipReversed(id, true);
      // Cut 4 seconds into the EXPORT: in backwards play that
      // is the source window's last 4 seconds.
      state.splitClip(id, const Duration(seconds: 4));
      final halves = state.project.clips;
      expect(halves, hasLength(2));
      // First half (plays first): source 6–10, 4 seconds long.
      expect(halves[0].trimStart, const Duration(seconds: 6));
      expect(halves[0].trimEnd, const Duration(seconds: 10));
      expect(halves[0].effectiveDuration, const Duration(seconds: 4));
      // Second half: source 0–6.
      expect(halves[1].trimStart, Duration.zero);
      expect(halves[1].trimEnd, const Duration(seconds: 6));
      // Both halves keep the flag.
      expect(halves.every((c) => c.reversed), isTrue);
    });

    test('splitting a forwards clip is unchanged', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.splitClip(id, const Duration(seconds: 4));
      final halves = state.project.clips;
      expect(halves[0].trimStart, Duration.zero);
      expect(halves[0].trimEnd, const Duration(seconds: 4));
      expect(halves[1].trimStart, const Duration(seconds: 4));
      expect(halves[1].trimEnd, const Duration(seconds: 10));
    });

    test('Cut Silences on a backwards clip orders its pieces '
        'in the direction the clip plays', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipReversed(id, true);
      // One silence, source 4–6 seconds.
      final result = state.cutSilences(id, const [
        SilenceRange(
          start: Duration(seconds: 4),
          end: Duration(seconds: 6),
        ),
      ]);
      expect(result.cut, 1);
      final pieces = state.project.clips;
      expect(pieces, hasLength(3));
      // Playback order for a backwards clip: the window's end
      // piece first, the silent piece (ignored) in the middle,
      // the window's start piece last — every piece backwards.
      expect(pieces[0].trimStart, const Duration(seconds: 6));
      expect(pieces[0].trimEnd, const Duration(seconds: 10));
      expect(pieces[0].ignored, isFalse);
      expect(pieces[1].trimStart, const Duration(seconds: 4));
      expect(pieces[1].trimEnd, const Duration(seconds: 6));
      expect(pieces[1].ignored, isTrue);
      expect(pieces[2].trimStart, Duration.zero);
      expect(pieces[2].trimEnd, const Duration(seconds: 4));
      expect(pieces[2].ignored, isFalse);
      expect(pieces.every((c) => c.reversed), isTrue);
    });
  });

  group('builder', () {
    final builder = FfmpegCommandBuilder();

    test('a forwards clip\u2019s graph is byte-identical to the '
        'pre-wave chain (no reverse anywhere)', () {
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
      expect(filter, isNot(contains('reverse')));
    });

    test('a backwards clip: reverse after the fit, areverse '
        'before the (absent) tempo — full graph pinned', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(trimEndSeconds: 4, reversed: true)),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        '[0:v]scale=1280:720:force_original_aspect_ratio=decrease'
        ',pad=1280:720:(ow-iw)/2:(oh-ih)/2:color=black'
        ',setsar=1,reverse,fps=30,format=yuv420p[v0];'
        '[0:a]aresample=48000'
        ',aformat=sample_fmts=fltp:channel_layouts=stereo'
        ',areverse[a0];'
        '[v0][a0]concat=n=1:v=1:a=1[vout][aout]',
      );
    });

    test('speed applies AFTER the reverse: reverse, then '
        'setpts; areverse, then atempo', () {
      final filter = filterOf(builder.build(
        project: projectOf(
          clip(trimEndSeconds: 4, speed: 2.0, reversed: true),
        ),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains(',setsar=1,reverse,setpts=PTS/2,fps=30'),
      );
      expect(filter, contains(',areverse,atempo=2[a0]'));
    });

    test('a backwards clip with no audio keeps the plain '
        'generated silence (nothing to reverse)', () {
      final filter = filterOf(builder.build(
        project: projectOf(
          clip(trimEndSeconds: 4, hasAudio: false, reversed: true),
        ),
        outputPath: '/out/final.mp4',
      ));
      expect(filter, contains(',setsar=1,reverse,fps=30'));
      expect(
        filter,
        contains(
          'anullsrc=channel_layout=stereo:sample_rate=48000'
          ',atrim=0:4.000[a0]',
        ),
      );
      expect(filter, isNot(contains('areverse')));
    });

    test('a stored flag over the cap renders forwards '
        '(the builder reads reverseApplies, not the flag)', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(trimEndSeconds: 45, reversed: true)),
        outputPath: '/out/final.mp4',
      ));
      expect(filter, isNot(contains('reverse')));
    });

    test('a curved clip never reverses, even with the flag '
        'stored on it', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 6,
          speedCurve: SpeedCurve.heroTime,
          reversed: true,
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(filter, isNot(contains('reverse')));
      // The curve composition is there instead.
      expect(filter, contains('concat=n=3'));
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

    testWidgets('Trim panel: the Play backwards switch flips '
        'the flag on and off', (tester) async {
      final state = stateWith(10);
      await openTool(tester, state, 'Trim');
      // Scroll the switch into view inside the panel.
      final switchFinder =
          find.byKey(const ValueKey<String>('trim-play-backwards'));
      await tester.scrollUntilVisible(
        switchFinder,
        60,
        scrollable: panelScrollable('trim-panel-scroll'),
      );
      expect(tester.widget<Switch>(switchFinder).value, isFalse);
      await tester.tap(switchFinder);
      await tester.pump();
      expect(state.project.clips.single.reversed, isTrue);
      expect(tester.widget<Switch>(switchFinder).value, isTrue);
      // And back off again.
      await tester.tap(switchFinder);
      await tester.pump();
      expect(state.project.clips.single.reversed, isFalse);
    });

    testWidgets('Trim panel: past the cap the switch is '
        'disabled and the cap line names the used length',
        (tester) async {
      final state = stateWith(60);
      // A 45-second used window: past the 30-second cap.
      state.setTrim(
        state.project.clips.single.id,
        trimEnd: const Duration(seconds: 45),
      );
      await openTool(tester, state, 'Trim');
      final switchFinder =
          find.byKey(const ValueKey<String>('trim-play-backwards'));
      await tester.scrollUntilVisible(
        switchFinder,
        60,
        scrollable: panelScrollable('trim-panel-scroll'),
      );
      expect(tester.widget<Switch>(switchFinder).onChanged, isNull);
      expect(
        find.text('Playing backwards works on clips up to 30 '
            'seconds — this clip\u2019s used part is 45 seconds.'),
        findsOneWidget,
      );
    });

    testWidgets('Trim panel: a curved clip is told the curve '
        'comes off', (tester) async {
      final state = stateWith(10);
      state.setSpeedCurve(
        state.project.clips.single.id,
        SpeedCurve.heroTime,
      );
      await openTool(tester, state, 'Trim');
      final line = find.text('This clip has a speed curve. '
          'Turning Play backwards on takes the curve off — the '
          'two cannot be on together.');
      await tester.scrollUntilVisible(
        line,
        60,
        scrollable: panelScrollable('trim-panel-scroll'),
      );
      expect(line, findsOneWidget);
    });

    testWidgets('Speed panel: a backwards clip is told a curve '
        'turns it off', (tester) async {
      final state = stateWith(10);
      state.setClipReversed(state.project.clips.single.id, true);
      await openTool(tester, state, 'Speed');
      final line = find.text('This clip plays backwards. '
          'Choosing a curve turns Play backwards off — the two '
          'cannot be on together.');
      await tester.scrollUntilVisible(
        line,
        60,
        scrollable: panelScrollable('speed-panel-scroll'),
      );
      expect(line, findsOneWidget);
    });
  });
}
