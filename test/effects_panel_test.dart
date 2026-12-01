// effects_panel_test.dart — the Effects panel's Amount slider
// (wave 33): a doseable effect (Vignette) offers the slider
// under the effect cards and a drag lands in the state on
// release as one undo step; a binary effect (Mirror) offers
// no slider and prints instead that it has no strength.

import 'package:editor/models/clip_effect.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Builds an editor state holding one 10-second clip (the
// widget tests' seeded state, copied: panels need a clip on
// the timeline).
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts.
  final clip = state.makeClip(
    sourcePath: '/tmp/test_clip.mp4',
    fileName: 'test_clip.mp4',
    sourceDuration: const Duration(seconds: 10),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // Put it on the timeline (this also selects it).
  state.addClips([clip]);
  return state;
}

// The Scrollable inside the video tool line (the widget tests'
// helper, copied: taps are aimed inside the line to stay
// unambiguous).
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// One tool's label inside the video tool line.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// Pumps a fixed stretch of frames (500ms of fake time) instead
// of pumpAndSettle: the video editor's preview spinner (the
// fake clip never becomes a ready player) schedules frames
// forever, so "settle" never comes on that screen — the
// existing panel tests' bounded pump, copied.
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// Opens a video tool from the tool line.
Future<void> openTool(WidgetTester tester, String label) async {
  await tester.scrollUntilVisible(
    toolLabel(label),
    120,
    scrollable: toolLineScrollable(),
  );
  await tester.ensureVisible(toolLabel(label));
  await tester.pump();
  await tester.tap(toolLabel(label));
  await pumpFrames(tester);
}

// Scrolls inside a capped panel until [finder] is on screen
// and ready to tap.
Future<void> revealInPanel(
  WidgetTester tester,
  Finder finder,
  String panelKey,
) async {
  // The panel's own scroll view.
  final scrollable = find
      .descendant(
        of: find.byKey(ValueKey<String>(panelKey)),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
  await tester.ensureVisible(finder);
  await pumpFrames(tester);
}

// The Amount slider's finder, shared by both tests.
Finder amountSlider() => find.byKey(const ValueKey<String>('effect-amount'));

void main() {
  testWidgets('Effects panel: Vignette offers the Amount slider '
      'and a drag lands as one undo step', (tester) async {
    final state = seededState();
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
    await pumpFrames(tester);
    await openTool(tester, 'Effects');

    // No effect chosen yet: no slider, no note.
    expect(state.project.clips.single.effect, ClipEffect.none);
    expect(amountSlider(), findsNothing);
    expect(
      find.text('This effect is on or off — it has no strength.'),
      findsNothing,
    );

    // Choose Vignette: the slider arrives at full strength.
    await tester.tap(find.text('Vignette'));
    await pumpFrames(tester);
    expect(state.project.clips.single.effect, ClipEffect.vignette);
    await revealInPanel(tester, amountSlider(), 'effects-panel-scroll');
    expect(amountSlider(), findsOneWidget);
    expect(find.text('Amount: 100%'), findsOneWidget);

    // Drag left: the stored amount drops when the finger
    // lifts — and ONE undo brings the full strength back,
    // the one-step-per-drag habit.
    await tester.drag(amountSlider(), const Offset(-80, 0));
    await pumpFrames(tester);
    final dosed = state.project.clips.single.effectAmount;
    expect(dosed, lessThan(100));
    expect(dosed, greaterThan(0));
    state.undo();
    expect(state.project.clips.single.effectAmount, 100);
    // The effect choice was its own earlier step and stays.
    expect(state.project.clips.single.effect, ClipEffect.vignette);
  });

  testWidgets('Effects panel: Mirror prints the no-strength note '
      'and offers no slider', (tester) async {
    final state = seededState();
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
    await pumpFrames(tester);
    await openTool(tester, 'Effects');

    // Choose Mirror: the note stands where the slider would
    // have been, and there is no slider.
    await tester.tap(find.text('Mirror'));
    await pumpFrames(tester);
    expect(state.project.clips.single.effect, ClipEffect.mirror);
    final note = find.text(
      'This effect is on or off — it has no strength.',
    );
    await revealInPanel(tester, note, 'effects-panel-scroll');
    expect(note, findsOneWidget);
    expect(amountSlider(), findsNothing);
  });
}
