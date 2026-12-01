// clip_fades_test.dart — WAVE 60: Clip Sound Fades (fade one
// clip's own sound in at its start and out at its end).
//
// The model's clamped words (a stored fade longer than the
// played length reads back as the played length), the JSON
// round-trip and its leniency, the state's dealings (one undo
// step per change, the offered lengths only, a split dividing
// the fades by PLAYED end — the first half keeps the fade in,
// the second the fade out, backwards included — and Cut
// Silences pieces born fadeless), the builder's chains (afade
// after the speed stages and the Voice Fix, before the freeze
// pad; byte-identical when off; the silence branches taking
// none), and the Audio panel's two chip rows. The real-ffmpeg
// proof lives in clip_fades_smoke_test.dart.

import 'dart:convert';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/audio_fix.dart';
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
  AudioFix audioFix = const AudioFix(),
  Duration fadeIn = Duration.zero,
  Duration fadeOut = Duration.zero,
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
    audioFix: audioFix,
    fadeInDuration: fadeIn,
    fadeOutDuration: fadeOut,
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
    test('a fresh clip has no fades, stored or applied', () {
      final c = clip();
      expect(c.fadeInDuration, Duration.zero);
      expect(c.fadeOutDuration, Duration.zero);
      expect(c.effectiveFadeIn, Duration.zero);
      expect(c.effectiveFadeOut, Duration.zero);
    });

    test('copyWith sets and clears each fade, keeping the rest',
        () {
      final c = clip(speed: 1.5).copyWith(
        fadeInDuration: const Duration(seconds: 1),
        fadeOutDuration: const Duration(milliseconds: 500),
      );
      expect(c.fadeInDuration, const Duration(seconds: 1));
      expect(c.fadeOutDuration, const Duration(milliseconds: 500));
      expect(c.speed, 1.5);
      // Untouched by a copy that does not mention them.
      expect(
        c.copyWith(speed: 2.0).fadeInDuration,
        const Duration(seconds: 1),
      );
      expect(
        c.copyWith(fadeInDuration: Duration.zero).fadeInDuration,
        Duration.zero,
      );
    });

    test('the JSON round-trip keeps both fades', () {
      final c = clip(
        fadeIn: const Duration(milliseconds: 500),
        fadeOut: const Duration(seconds: 2),
      );
      final back = Clip.fromJson(
        jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>,
      );
      expect(back.fadeInDuration, const Duration(milliseconds: 500));
      expect(back.fadeOutDuration, const Duration(seconds: 2));
      expect(back.toJson(), c.toJson());
    });

    test('legacy JSON without the keys loads with no fades', () {
      // A save from before Sound Fades existed.
      final legacy = clip().toJson()
        ..remove('fadeInUs')
        ..remove('fadeOutUs');
      final back = Clip.fromJson(legacy);
      expect(back.fadeInDuration, Duration.zero);
      expect(back.fadeOutDuration, Duration.zero);
    });

    test('damaged stored fades are pinned into the offered '
        'range', () {
      // Negative: no fade.
      final negative = clip().toJson()..['fadeInUs'] = -500000;
      expect(Clip.fromJson(negative).fadeInDuration, Duration.zero);
      // Past the longest choice: pinned to it.
      final over = clip().toJson()..['fadeOutUs'] = 9000000;
      expect(
        Clip.fromJson(over).fadeOutDuration,
        const Duration(seconds: 2),
      );
    });

    test('the clamp: a fade inside the played length reads '
        'as stored', () {
      // 10 s window at 1x: a 2 s fade fits whole.
      final c = clip(
        fadeIn: const Duration(seconds: 2),
        fadeOut: const Duration(seconds: 1),
      );
      expect(c.effectiveFadeIn, const Duration(seconds: 2));
      expect(c.effectiveFadeOut, const Duration(seconds: 1));
    });

    test('the clamp: a fade longer than the played length '
        'reads as the played length', () {
      // 1 s window: the 2 s fades clamp to the whole second.
      final c = clip(
        trimEndSeconds: 1,
        fadeIn: const Duration(seconds: 2),
        fadeOut: const Duration(seconds: 2),
      );
      expect(c.effectiveFadeIn, const Duration(seconds: 1));
      expect(c.effectiveFadeOut, const Duration(seconds: 1));
      // The stored values themselves are untouched — the
      // clamp is a reading, not a rewrite.
      expect(c.fadeInDuration, const Duration(seconds: 2));
      expect(c.fadeOutDuration, const Duration(seconds: 2));
    });

    test('the clamp measures PLAYED length: speed shrinks '
        'the room a fade has', () {
      // A 4 s window at 2x plays in 2 s: a 2 s fade just
      // fits; at 0.5x the same window plays in 8 s.
      final fast = clip(
        trimEndSeconds: 4,
        speed: 2.0,
        fadeOut: const Duration(seconds: 2),
      );
      expect(fast.playedDuration, const Duration(seconds: 2));
      expect(fast.effectiveFadeOut, const Duration(seconds: 2));
      // A 3 s window at 2x plays in 1.5 s: the 2 s fade
      // clamps to 1.5 s.
      final faster = clip(
        trimEndSeconds: 3,
        speed: 2.0,
        fadeOut: const Duration(seconds: 2),
      );
      expect(
        faster.effectiveFadeOut,
        const Duration(milliseconds: 1500),
      );
    });

    test('the clamp leaves the freeze hold out: the hold is '
        'not fade room', () {
      // 2 s window + 5 s hold: the fades measure over the
      // 2 moving seconds only, never into the hold.
      final c = clip(
        trimEndSeconds: 2,
        freeze: const Duration(seconds: 5),
        fadeOut: const Duration(seconds: 2),
      );
      expect(c.effectiveDuration, const Duration(seconds: 7));
      expect(c.effectiveFadeOut, const Duration(seconds: 2));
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

    test('setClipFadeIn sets the fade in ONE undo step', () {
      final state = stateWith(10);
      final before = jsonEncode(state.project.toJson());
      state.setClipFadeIn(
        state.project.clips.single.id,
        const Duration(seconds: 1),
      );
      expect(
        state.project.clips.single.fadeInDuration,
        const Duration(seconds: 1),
      );
      // One undo returns the project to exactly what it was.
      state.undo();
      expect(jsonEncode(state.project.toJson()), before);
      // And redo brings the fade back.
      state.redo();
      expect(
        state.project.clips.single.fadeInDuration,
        const Duration(seconds: 1),
      );
    });

    test('setClipFadeOut sets the fade in ONE undo step', () {
      final state = stateWith(10);
      final before = jsonEncode(state.project.toJson());
      state.setClipFadeOut(
        state.project.clips.single.id,
        const Duration(milliseconds: 500),
      );
      expect(
        state.project.clips.single.fadeOutDuration,
        const Duration(milliseconds: 500),
      );
      state.undo();
      expect(jsonEncode(state.project.toJson()), before);
      state.redo();
      expect(
        state.project.clips.single.fadeOutDuration,
        const Duration(milliseconds: 500),
      );
    });

    test('the two fades are separate steps and separate '
        'facts', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipFadeIn(id, const Duration(seconds: 1));
      state.setClipFadeOut(id, const Duration(seconds: 2));
      // One undo takes the fade OUT back, leaving the fade in.
      state.undo();
      expect(state.project.clips.single.fadeInDuration,
          const Duration(seconds: 1));
      expect(
          state.project.clips.single.fadeOutDuration, Duration.zero);
    });

    test('setting the fade the clip already has spends no '
        'step', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipFadeIn(id, const Duration(seconds: 2));
      // Already 2 s: a second call must not commit.
      state.setClipFadeIn(id, const Duration(seconds: 2));
      state.undo();
      expect(state.project.clips.single.fadeInDuration, Duration.zero);
      // The next undo is the addClips step — the no-op left
      // nothing of its own behind.
      state.undo();
      expect(state.project.clips, isEmpty);
    });

    test('a length the panel never offered is refused', () {
      final state = stateWith(10);
      final before = jsonEncode(state.project.toJson());
      final id = state.project.clips.single.id;
      state.setClipFadeIn(id, const Duration(seconds: 3));
      state.setClipFadeOut(id, const Duration(milliseconds: 750));
      expect(jsonEncode(state.project.toJson()), before);
    });

    test('the setters on a missing clip are safe no-ops', () {
      final state = stateWith(10);
      final before = jsonEncode(state.project.toJson());
      state.setClipFadeIn('nope', const Duration(seconds: 1));
      state.setClipFadeOut('nope', const Duration(seconds: 1));
      expect(jsonEncode(state.project.toJson()), before);
    });

    test('splitting divides the fades by end: first half '
        'keeps the fade in, second keeps the fade out', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipFadeIn(id, const Duration(seconds: 1));
      state.setClipFadeOut(id, const Duration(seconds: 2));
      state.splitClip(id, const Duration(seconds: 4));
      final halves = state.project.clips;
      expect(halves, hasLength(2));
      // First half: starts where the clip started — the fade
      // in is its beginning; its end is the cut, no fade out.
      expect(halves[0].fadeInDuration, const Duration(seconds: 1));
      expect(halves[0].fadeOutDuration, Duration.zero);
      // Second half: ends where the clip ended — the fade
      // out is its ending; its start is the cut, no fade in.
      expect(halves[1].fadeInDuration, Duration.zero);
      expect(halves[1].fadeOutDuration, const Duration(seconds: 2));
    });

    test('splitting a BACKWARDS clip: the fades follow the '
        'PLAYED ends, not the window ends', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipReversed(id, true);
      state.setClipFadeIn(id, const Duration(seconds: 1));
      state.setClipFadeOut(id, const Duration(seconds: 2));
      state.splitClip(id, const Duration(seconds: 4));
      final halves = state.project.clips;
      expect(halves, hasLength(2));
      // The first half PLAYS first: it is the window's END
      // portion (trimStart 6 s), and it carries the fade in —
      // the played start is where the sound must rise.
      expect(halves[0].trimStart, const Duration(seconds: 6));
      expect(halves[0].fadeInDuration, const Duration(seconds: 1));
      expect(halves[0].fadeOutDuration, Duration.zero);
      // The second half plays last and ends the clip's play:
      // it carries the fade out.
      expect(halves[1].trimEnd, const Duration(seconds: 6));
      expect(halves[1].fadeInDuration, Duration.zero);
      expect(halves[1].fadeOutDuration, const Duration(seconds: 2));
    });

    test('Cut Silences pieces are born fadeless', () {
      final state = stateWith(10);
      final id = state.project.clips.single.id;
      state.setClipFadeIn(id, const Duration(seconds: 1));
      state.setClipFadeOut(id, const Duration(seconds: 2));
      final result = state.cutSilences(id, const [
        SilenceRange(
          start: Duration(seconds: 4),
          end: Duration(seconds: 6),
        ),
      ]);
      expect(result.cut, 1);
      // Three pieces (sound, silence, sound): none carries
      // either of the original's fades.
      expect(state.project.clips, hasLength(3));
      for (final piece in state.project.clips) {
        expect(piece.fadeInDuration, Duration.zero);
        expect(piece.fadeOutDuration, Duration.zero);
      }
    });
  });

  group('builder', () {
    final builder = FfmpegCommandBuilder();

    test('an unfaded clip\u2019s graph is byte-identical to '
        'the pre-wave chain (no afade)', () {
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
      expect(filter, isNot(contains('afade')));
    });

    test('a faded clip: both afades on the plain chain, the '
        'fade out timed to end at the played length', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          fadeIn: const Duration(seconds: 1),
          fadeOut: const Duration(seconds: 1),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains(
          '[0:a]aresample=48000'
          ',aformat=sample_fmts=fltp:channel_layouts=stereo'
          ',afade=t=in:st=0:d=1.000'
          ',afade=t=out:st=3.000:d=1.000[a0];',
        ),
      );
    });

    test('one-sided fades write one afade each', () {
      final inOnly = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          fadeIn: const Duration(milliseconds: 500),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(inOnly, contains(',afade=t=in:st=0:d=0.500[a0];'));
      expect(inOnly, isNot(contains('afade=t=out')));
      final outOnly = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          fadeOut: const Duration(seconds: 2),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(
        outOnly,
        contains(',afade=t=out:st=2.000:d=2.000[a0];'),
      );
      expect(outOnly, isNot(contains('afade=t=in')));
    });

    test('the fades land AFTER the speed\u2019s atempo: they '
        'measure in played time', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          speed: 2.0,
          fadeIn: const Duration(seconds: 1),
          fadeOut: const Duration(seconds: 1),
        )),
        outputPath: '/out/final.mp4',
      ));
      // 4 s at 2x plays in 2 s: the fade out runs 1.000→2.000
      // of PLAYED time, after the tempo stage.
      expect(
        filter,
        contains(
          ',atempo=2'
          ',afade=t=in:st=0:d=1.000'
          ',afade=t=out:st=1.000:d=1.000[a0];',
        ),
      );
    });

    test('the fades land AFTER the Voice Fix and BEFORE the '
        'freeze pad', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          audioFix: AudioFix.voice,
          freeze: const Duration(seconds: 2),
          fadeOut: const Duration(seconds: 1),
        )),
        outputPath: '/out/final.mp4',
      ));
      // The fix's first stage, then the fade, then the pad.
      final fixAt = filter.indexOf('agate=');
      final fadeAt = filter.indexOf('afade=t=out:st=3.000:d=1.000');
      final padAt = filter.indexOf('apad=pad_dur=2.000');
      expect(fixAt, greaterThan(-1));
      expect(fadeAt, greaterThan(fixAt));
      expect(padAt, greaterThan(fadeAt));
    });

    test('a backwards clip\u2019s fades land after areverse '
        'and atempo', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          reversed: true,
          fadeIn: const Duration(seconds: 1),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains(',areverse,afade=t=in:st=0:d=1.000[a0];'),
      );
    });

    test('a curved clip\u2019s fades apply to the joined '
        'pieces\u2019 whole, after their concat', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 6,
          speedCurve: SpeedCurve.heroTime,
          fadeIn: const Duration(milliseconds: 500),
          fadeOut: const Duration(seconds: 2),
        )),
        outputPath: '/out/final.mp4',
      ));
      // Hero Time on 6 s plays 6 s: the fade out runs
      // 4.000→6.000 of the joined track.
      expect(
        filter,
        contains(
          'concat=n=3:v=0:a=1'
          ',afade=t=in:st=0:d=0.500'
          ',afade=t=out:st=4.000:d=2.000[a0];',
        ),
      );
    });

    test('a clip with no audio takes no fades: its generated '
        'silence is untouched', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 4,
          hasAudio: false,
          fadeIn: const Duration(seconds: 1),
          fadeOut: const Duration(seconds: 1),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(filter, contains('anullsrc'));
      expect(filter, isNot(contains('afade')));
    });

    test('a curved silent clip takes no fades either', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 6,
          speedCurve: SpeedCurve.heroTime,
          hasAudio: false,
          fadeIn: const Duration(seconds: 1),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(filter, isNot(contains('afade')));
    });

    test('the builder reads the CLAMPED word: an over-long '
        'fade out starts at 0 and spans the whole clip', () {
      final filter = filterOf(builder.build(
        project: projectOf(clip(
          trimEndSeconds: 1,
          fadeOut: const Duration(seconds: 2),
        )),
        outputPath: '/out/final.mp4',
      ));
      expect(
        filter,
        contains(',afade=t=out:st=0.000:d=1.000[a0];'),
      );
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
    EditorState stateWith(int seconds, {bool hasAudio = true}) {
      final state = EditorState();
      state.addClips([
        state.makeClip(
          sourcePath: '/tmp/test_clip.mp4',
          fileName: 'test_clip.mp4',
          sourceDuration: Duration(seconds: seconds),
          sourceWidth: 1280,
          sourceHeight: 720,
          hasAudio: hasAudio,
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
      // The Audio tool sits far along the line: bring it
      // fully into view before the tap (the noise-fix panel
      // test's habit) so the tap lands on it, not its edge.
      await tester.ensureVisible(toolLabel(label));
      await tester.pump();
      await tester.tap(toolLabel(label));
      await tester.pump();
    }

    testWidgets('Audio panel: the Sound Fades chips set and '
        'clear both fades', (tester) async {
      final state = stateWith(10);
      await openTool(tester, state, 'Audio');
      // The section heading and both row labels.
      final heading = find.text('Sound Fades');
      await tester.scrollUntilVisible(
        heading,
        60,
        scrollable: panelScrollable('audio-panel-scroll'),
      );
      expect(heading, findsOneWidget);
      expect(find.text('Sound fades in'), findsOneWidget);
      expect(find.text('Sound fades out'), findsOneWidget);
      // All four chips stand in each row (None/0.5s/1s/2s,
      // keyed by milliseconds).
      for (final ms in [0, 500, 1000, 2000]) {
        expect(
          find.byKey(ValueKey<String>('audio-fade-in-$ms')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('audio-fade-out-$ms')),
          findsOneWidget,
        );
      }
      // None is selected in both rows to start with.
      expect(
        tester
            .widget<ChoiceChip>(
              find.byKey(
                const ValueKey<String>('audio-fade-in-0'),
              ),
            )
            .selected,
        isTrue,
      );
      // Tap 1s on the fade in: the state carries it and the
      // chip shows it.
      final inChip = find.byKey(
        const ValueKey<String>('audio-fade-in-1000'),
      );
      await tester.scrollUntilVisible(
        inChip,
        60,
        scrollable: panelScrollable('audio-panel-scroll'),
      );
      await tester.tap(inChip);
      await tester.pump();
      expect(
        state.project.clips.single.fadeInDuration,
        const Duration(seconds: 1),
      );
      expect(tester.widget<ChoiceChip>(inChip).selected, isTrue);
      // Tap 2s on the fade out.
      final outChip = find.byKey(
        const ValueKey<String>('audio-fade-out-2000'),
      );
      await tester.scrollUntilVisible(
        outChip,
        60,
        scrollable: panelScrollable('audio-panel-scroll'),
      );
      await tester.tap(outChip);
      await tester.pump();
      expect(
        state.project.clips.single.fadeOutDuration,
        const Duration(seconds: 2),
      );
      expect(tester.widget<ChoiceChip>(outChip).selected, isTrue);
      // Tap None on the fade in: it clears, the fade out
      // stands.
      final inNone = find.byKey(
        const ValueKey<String>('audio-fade-in-0'),
      );
      await tester.scrollUntilVisible(
        inNone,
        60,
        scrollable: panelScrollable('audio-panel-scroll'),
      );
      await tester.tap(inNone);
      await tester.pump();
      expect(state.project.clips.single.fadeInDuration, Duration.zero);
      expect(
        state.project.clips.single.fadeOutDuration,
        const Duration(seconds: 2),
      );
    });

    testWidgets('Audio panel: a clip with no sound gets the '
        'plain-words line, not dead chips', (tester) async {
      final state = stateWith(10, hasAudio: false);
      await openTool(tester, state, 'Audio');
      final line = find.text('This clip has no sound to fade.');
      await tester.scrollUntilVisible(
        line,
        60,
        scrollable: panelScrollable('audio-panel-scroll'),
      );
      expect(line, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('audio-fade-in-1000')),
        findsNothing,
      );
    });
  });
}
