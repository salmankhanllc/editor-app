// polish_test.dart — tests for v2.2.0 wave 50: ONE-TAP POLISH.
// The recipe (models/polish_recipe.dart) composes existing
// settings only — Bright Clean at 90%, Sharpen 15 and Warmth 5
// as absolute values, the flicker fix on, loudness even-out
// on — and lands as ONE undo step (EditorState.applyPolish)
// after a confirm sheet that lists the changes in plain words
// and names any grade it replaces. These tests pin: the
// recipe's constants and composition, the single-undo-step
// landing from a plain project and from a graded one, the
// sheet's replace line appearing only when a grade exists,
// the result line's parts, and polish on an empty project.

import 'dart:convert';

import 'package:editor/models/clip.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/polish_recipe.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// One ten-second clip value, for the state tests' projects.
Clip oneClip() => const Clip(
      id: 'clip-1',
      sourcePath: '/media/clip.mp4',
      fileName: 'clip.mp4',
      sourceDuration: Duration(seconds: 10),
      trimStart: Duration.zero,
      trimEnd: Duration(seconds: 10),
      sourceWidth: 1280,
      sourceHeight: 720,
    );

// A project as plain JSON text, for exact before/after
// comparisons (the models carry no == of their own).
String projectJson(Project project) => jsonEncode(project.toJson());

void main() {
  group('PolishRecipe', () {
    test('the doses are the named constants', () {
      expect(PolishRecipe.preset, VideoFilterPreset.brightClean);
      expect(PolishRecipe.intensity, 0.9);
      expect(PolishRecipe.sharpen, 15);
      expect(PolishRecipe.warmth, 5);
      expect(PolishRecipe.evenOutLoudness, isTrue);
    });

    test('filterFor replaces only what the recipe names', () {
      // A look with a grade, a Character dose and other
      // adjustments moved: the recipe takes the grade slot,
      // the intensity, Sharpen and Warmth — and nothing else.
      const current = FilterSettings(
        preset: VideoFilterPreset.goldenHour,
        intensity: 0.5,
        character: 0.4,
        brightness: 0.2,
        contrast: 1.2,
        sharpen: 40,
        warmth: -10,
        tint: 25,
      );
      final next = PolishRecipe.filterFor(current);
      expect(next.preset, VideoFilterPreset.brightClean);
      expect(next.lutPath, isNull);
      expect(next.intensity, 0.9);
      expect(next.sharpen, 15);
      expect(next.warmth, 5);
      // Untouched by the recipe: carried over exactly.
      expect(next.character, 0.4);
      expect(next.brightness, 0.2);
      expect(next.contrast, 1.2);
      expect(next.tint, 25);
    });

    test('filterFor clears a loaded LUT out of the grade slot', () {
      const current = FilterSettings(
        lutPath: '/luts/my.cube',
        lutName: 'My LUT',
      );
      final next = PolishRecipe.filterFor(current);
      expect(next.hasLut, isFalse);
      expect(next.lutName, '');
      expect(next.preset, VideoFilterPreset.brightClean);
    });

    test('fixFor turns the flicker fix on and keeps the rest', () {
      const current = FixSettings(denoise: 30, autoLight: true);
      final next = PolishRecipe.fixFor(current);
      expect(next.fixFlicker, isTrue);
      expect(next.denoise, 30);
      expect(next.autoLight, isTrue);
    });

    test('replacedLookName names a grade, or nothing', () {
      // No grade at all: nothing would be replaced.
      expect(PolishRecipe.replacedLookName(const FilterSettings()),
          isNull);
      // A Character dose alone is not a grade (the recipe
      // leaves Character standing).
      expect(
        PolishRecipe.replacedLookName(
          const FilterSettings(character: 0.5),
        ),
        isNull,
      );
      // A preset: its panel label.
      expect(
        PolishRecipe.replacedLookName(
          const FilterSettings(preset: VideoFilterPreset.goldenHour),
        ),
        'Golden Hour',
      );
      // A LUT: its own name — or plain words when it has none.
      expect(
        PolishRecipe.replacedLookName(
          const FilterSettings(
            lutPath: '/luts/my.cube',
            lutName: 'My LUT',
          ),
        ),
        'My LUT',
      );
      expect(
        PolishRecipe.replacedLookName(
          const FilterSettings(lutPath: '/luts/my.cube'),
        ),
        'your imported LUT',
      );
    });

    test('the result line names every part of the recipe', () {
      expect(
        PolishRecipe.resultLine,
        'Polish added: Bright Clean look · Sharpen a little · '
        'A touch warmer · Flicker fix · Sound evened out.',
      );
      // The change list speaks the same parts to the sheet.
      expect(PolishRecipe.changeLines, hasLength(5));
      expect(
        PolishRecipe.changeLines.first,
        'Look — Bright Clean, at 90%',
      );
    });
  });

  group('EditorState.applyPolish', () {
    test('a plain project lands the recipe exactly', () {
      final state = EditorState(
        initialProject: Project(clips: [oneClip()]),
      );
      state.applyPolish();
      final project = state.project;
      expect(project.filter.preset, VideoFilterPreset.brightClean);
      expect(project.filter.intensity, 0.9);
      expect(project.filter.sharpen, 15);
      expect(project.filter.warmth, 5);
      expect(project.fix.fixFlicker, isTrue);
      expect(project.evenOutLoudness, isTrue);
      // The clip itself is untouched.
      expect(project.clips, hasLength(1));
    });

    test('a graded project keeps what the recipe does not name',
        () {
      final state = EditorState(
        initialProject: Project(
          clips: [oneClip()],
          filter: const FilterSettings(
            preset: VideoFilterPreset.goldenHour,
            intensity: 0.5,
            character: 0.4,
            brightness: 0.2,
            sharpen: 40,
            warmth: -10,
          ),
          fix: const FixSettings(denoise: 30),
        ),
      );
      state.applyPolish();
      final project = state.project;
      // Replaced by the recipe.
      expect(project.filter.preset, VideoFilterPreset.brightClean);
      expect(project.filter.intensity, 0.9);
      expect(project.filter.sharpen, 15);
      expect(project.filter.warmth, 5);
      expect(project.fix.fixFlicker, isTrue);
      expect(project.evenOutLoudness, isTrue);
      // Carried over untouched.
      expect(project.filter.character, 0.4);
      expect(project.filter.brightness, 0.2);
      expect(project.fix.denoise, 30);
    });

    test('ONE undo takes the whole polish back, exactly', () {
      // A graded project, held as the before-picture.
      final before = Project(
        clips: [oneClip()],
        filter: const FilterSettings(
          preset: VideoFilterPreset.goldenHour,
          intensity: 0.5,
          brightness: 0.2,
        ),
        fix: const FixSettings(denoise: 30),
      );
      final state = EditorState(initialProject: before);
      // No history yet: the starting project is not a step.
      expect(state.canUndo, isFalse);
      state.applyPolish();
      // Exactly one step was spent...
      expect(state.canUndo, isTrue);
      state.undo();
      // ...and it restores the pre-polish project byte for
      // byte, leaving the history empty again.
      expect(projectJson(state.project), projectJson(before));
      expect(state.canUndo, isFalse);
    });

    test('an empty project takes the polish too', () {
      // The settings are project-level: no clips are needed
      // for them to land (the panel test below pins that the
      // Filters panel opens and offers Polish while empty).
      final state = EditorState(initialProject: Project.empty());
      state.applyPolish();
      expect(
        state.project.filter.preset,
        VideoFilterPreset.brightClean,
      );
      expect(state.project.fix.fixFlicker, isTrue);
      expect(state.project.evenOutLoudness, isTrue);
      expect(state.project.isEmpty, isTrue);
    });
  });

  group('the Filters panel Polish flow', () {
    // Builds an editor state holding one 10-second clip (the
    // my_looks_test seed), optionally with a grade applied.
    EditorState seededState({bool graded = false}) {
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
      if (graded) {
        state.setFilterPreset(VideoFilterPreset.goldenHour);
      }
      return state;
    }

    // The label of one tool inside the tool line.
    Finder toolLabel(String label) => find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.text(label),
        );

    // The Scrollable inside the tool line.
    Finder toolLineScrollable() => find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.byType(Scrollable),
        );

    // Pumps the video editor over the given state.
    Future<void> pumpVideoEditor(
      WidgetTester tester,
      EditorState state,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService(),
            filterPreviewService: FakeFilterPreviewService(),
          ),
        ),
      );
      await tester.pump();
    }

    // Opens the Filters panel from the tool line.
    Future<void> openFilters(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        toolLabel('Filters'),
        120,
        scrollable: toolLineScrollable(),
      );
      await tester.ensureVisible(toolLabel('Filters'));
      await tester.pump();
      await tester.tap(toolLabel('Filters'));
      await tester.pump();
    }

    // Pumps a fixed stretch of frames instead of
    // pumpAndSettle: the preview spinner never settles on the
    // fake clips (the panel tests' own shape).
    Future<void> pumpFrames(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    // Taps the Polish button and lets the confirm sheet open.
    Future<void> tapPolish(WidgetTester tester) async {
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('polish-button')),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('polish-button')),
      );
      await pumpFrames(tester);
    }

    testWidgets('plain project: no replace line; confirming '
        'lands the recipe and the result line', (tester) async {
      final state = seededState();
      await pumpVideoEditor(tester, state);
      await openFilters(tester);

      // The Polish section stands at the panel's top.
      expect(
        find.byKey(const ValueKey<String>('polish-button')),
        findsOneWidget,
      );

      await tapPolish(tester);
      // The sheet lists the changes in plain words...
      expect(find.text('Polish will add:'), findsOneWidget);
      expect(
        find.text('• Look — Bright Clean, at 90%'),
        findsOneWidget,
      );
      expect(find.text('• Sound — evened out'), findsOneWidget);
      // ...carries the undo promise...
      expect(
        find.textContaining('Undo takes the whole polish back'),
        findsOneWidget,
      );
      // ...and NO replace warning: a plain project has no
      // grade to lose.
      expect(find.textContaining('This will replace'), findsNothing);

      // Confirm inside the sheet.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Polish it'),
        ),
      );
      await pumpFrames(tester);

      // The recipe landed on the project...
      expect(
        state.project.filter.preset,
        VideoFilterPreset.brightClean,
      );
      expect(state.project.filter.intensity, 0.9);
      expect(state.project.fix.fixFlicker, isTrue);
      expect(state.project.evenOutLoudness, isTrue);
      // ...and the panel says what was added, in full.
      final message = tester.widget<Text>(
        find.byKey(const ValueKey<String>('polish-message')),
      );
      expect(message.data, PolishRecipe.resultLine);
    });

    testWidgets('graded project: the sheet names the look it '
        'replaces; Not now changes nothing', (tester) async {
      final state = seededState(graded: true);
      await pumpVideoEditor(tester, state);
      await openFilters(tester);
      await tapPolish(tester);

      // The replace line names the standing grade.
      expect(
        find.text(
          'This will replace your current look (Golden Hour).',
        ),
        findsOneWidget,
      );

      // Back out: the project keeps its grade, untouched.
      await tester.tap(find.text('Not now'));
      await pumpFrames(tester);
      expect(
        state.project.filter.preset,
        VideoFilterPreset.goldenHour,
      );
      expect(state.project.evenOutLoudness, isFalse);
      expect(
        find.byKey(const ValueKey<String>('polish-message')),
        findsNothing,
      );
    });

    testWidgets('empty project: the panel opens and polish '
        'applies its settings', (tester) async {
      // No clips at all — the settings are project-level, so
      // the tap still has honest work to do.
      final state = EditorState();
      await pumpVideoEditor(tester, state);
      await openFilters(tester);
      await tapPolish(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Polish it'),
        ),
      );
      await pumpFrames(tester);
      expect(
        state.project.filter.preset,
        VideoFilterPreset.brightClean,
      );
      expect(state.project.fix.fixFlicker, isTrue);
      expect(state.project.evenOutLoudness, isTrue);
    });
  });
}
