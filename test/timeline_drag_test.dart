// timeline_drag_test.dart — Wave 24: drag-to-reorder on the
// timeline strip. Two halves:
//
//   * The STATE contract the drag relies on: EditorState.moveClip
//     is one commit (one undo step) however far the clip travels,
//     spends no undo step on a same-index or out-of-range move,
//     keeps the selection on the clip (selection is stored by id),
//     treats ignored clips as ordinary cargo, and leaves a
//     structural template plan's fill exactly as it found it —
//     fullness is derived from the clip count, which a reorder
//     never changes, and the next added clip still fills (and is
//     fitted to) the next slot.
//
//   * The WIDGET behaviour: a long-press picks a card up, the
//     cards it crosses shift one stride to show the gap at the
//     hovered slot, the drop commits the new order (first→last
//     and last→first), a drop back on the home slot and a drag
//     released off the strip both change nothing and spend no
//     undo step, tap-to-select still works through the drag
//     wrappers, and the Move Left / Move Right tools still move
//     the selected clip exactly as before.

import 'package:editor/models/project.dart';
import 'package:editor/models/structural_template.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A state pre-loaded with three 10-second clips (a, b, c), added
// in ONE addClips call — so the whole load is exactly one undo
// step, which the no-undo-step assertions below count on.
EditorState loadedState() {
  final state = EditorState();
  state.addClips([
    for (final name in ['a', 'b', 'c'])
      state.makeClip(
        sourcePath: '/tmp/$name.mp4',
        fileName: '$name.mp4',
        sourceDuration: const Duration(seconds: 10),
      ),
  ]);
  return state;
}

// The file names on the timeline, in order — the one fact most
// assertions below are about.
List<String> names(EditorState state) =>
    [for (final clip in state.project.clips) clip.fileName];

// Pumps the editor screen over [state] with the no-frames
// thumbnail fake, so every card wears its plain icon look (the
// look whose text — "1. a.mp4" — the finders below aim at).
Future<void> pumpEditor(WidgetTester tester, EditorState state) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        state: state,
        thumbnailService: FakeThumbnailService(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

// The card showing [fileName], whichever number it currently
// wears ("1. a.mp4" today, "3. a.mp4" after a reorder).
Finder cardOf(String fileName) => find.textContaining(fileName);

// Picks the card at [centre] up: presses and holds past the
// long-press deadline (500 ms), so the drag — not a tap, not the
// strip's sideways scroll — owns the gesture from here on. The
// caller moves and releases the returned gesture.
Future<TestGesture> pickUpCard(WidgetTester tester, Offset centre) async {
  final gesture = await tester.startGesture(centre);
  // Hold still until the long press fires and the card lifts.
  await tester.pump(const Duration(milliseconds: 600));
  return gesture;
}

// The label of one tool inside the tool line (the widget_test
// helper's shape): a tool's name can also appear elsewhere, so
// taps are aimed inside the line itself.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// The Scrollable inside the tool line, for scrollUntilVisible.
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

void main() {
  group('moveClip: the drag-reorder contract', () {
    test('a move is exactly one undo step, however far it goes',
        () {
      final state = loadedState();
      state.moveClip(0, 2);
      expect(names(state), ['b.mp4', 'c.mp4', 'a.mp4']);
      // ONE undo restores the exact previous order…
      state.undo();
      expect(names(state), ['a.mp4', 'b.mp4', 'c.mp4']);
      // …and the next undo is the load itself: the move spent
      // exactly one step, not one per slot crossed.
      state.undo();
      expect(state.project.clips, isEmpty);
      expect(state.canUndo, isFalse);
    });

    test('same-index and out-of-range moves are no-ops that '
        'spend no undo step', () {
      final state = loadedState();
      state.moveClip(1, 1); // dropped back home
      state.moveClip(-1, 0);
      state.moveClip(0, 3); // one past the end
      state.moveClip(0, -1);
      state.moveClip(3, 0); // from one past the end
      expect(names(state), ['a.mp4', 'b.mp4', 'c.mp4']);
      // The only undoable step is still the load.
      state.undo();
      expect(state.project.clips, isEmpty);
      expect(state.canUndo, isFalse);
    });

    test('selection follows the clip, not the slot', () {
      final state = loadedState();
      // Select the last clip, then move clips across it both ways.
      final c = state.project.clips[2];
      state.selectClip(c.id);
      state.moveClip(0, 2); // a jumps over c to the end
      expect(names(state), ['b.mp4', 'c.mp4', 'a.mp4']);
      expect(state.selectedClipId, c.id);
      expect(state.selectedClip?.fileName, 'c.mp4');
      state.moveClip(2, 0); // and back across it
      expect(names(state), ['a.mp4', 'b.mp4', 'c.mp4']);
      expect(state.selectedClipId, c.id);
    });

    test('an ignored clip reorders like any clip and stays '
        'ignored', () {
      final state = loadedState();
      final b = state.project.clips[1];
      state.setClipIgnored(b.id, true);
      // Move another clip across the ignored one…
      state.moveClip(0, 2);
      expect(names(state), ['b.mp4', 'c.mp4', 'a.mp4']);
      expect(state.project.clips[0].ignored, isTrue);
      // …then move the ignored clip itself.
      state.moveClip(0, 2);
      expect(names(state), ['c.mp4', 'a.mp4', 'b.mp4']);
      expect(state.project.clips[2].ignored, isTrue);
    });

    test('a reorder under an unfilled template plan leaves the '
        'fill exactly as it was', () {
      // A Beat Cuts project (slots 1.2 / 0.8 / 0.8 / 1.6 / 0.8 /
      // 2.4 seconds) with its first two slots filled.
      final template =
          structuralTemplates.firstWhere((t) => t.id == 'beat-cuts');
      final state = EditorState(
        initialProject: template.seedProject(Project.empty()),
      );
      void addOne() {
        state.addClips([
          state.makeClip(
            sourcePath: '/tmp/clip.mp4',
            fileName: 'clip.mp4',
            sourceDuration: const Duration(seconds: 10),
          ),
        ]);
      }

      addOne();
      addOne();
      // The plan's own words for two clips in: slot 3 is next.
      String? planLine() => state.project.templatePlan
          ?.statusLineFor(state.project.clips.length);
      expect(planLine(), 'Clip 3 of 6 — about 0.8 seconds');
      // The fitted trims as they landed (slot 1 = 1.2s, slot 2 =
      // 0.8s).
      expect(state.project.clips[0].trimLength,
          const Duration(milliseconds: 1200));
      expect(state.project.clips[1].trimLength,
          const Duration(milliseconds: 800));

      // Reorder the two filled clips: the trims travel WITH their
      // clips (the trim was fitted when the clip landed — a move
      // never re-fits, exactly as Move Left / Right behave)…
      state.moveClip(0, 1);
      expect(state.project.clips[0].trimLength,
          const Duration(milliseconds: 800));
      expect(state.project.clips[1].trimLength,
          const Duration(milliseconds: 1200));
      // …and the plan's fill is untouched: fullness is the clip
      // count, which a reorder never changes.
      expect(planLine(), 'Clip 3 of 6 — about 0.8 seconds');

      // The next added clip still fills the NEXT slot and is
      // fitted to it (slot 3 = 0.8s).
      addOne();
      expect(state.project.clips.length, 3);
      expect(state.project.clips[2].trimLength,
          const Duration(milliseconds: 800));
    });
  });

  group('drag-to-reorder on the strip', () {
    testWidgets('dragging the first card to the last slot moves '
        'the clip, in one undo step', (tester) async {
      final state = loadedState();
      await pumpEditor(tester, state);

      // Card centres, taken before anything moves (the strip's
      // slots are fixed: 120-wide cards, 8-wide separators).
      final aCentre = tester.getCenter(cardOf('a.mp4'));
      // Where b's card starts, for the live-shift check.
      final bBefore = tester.getTopLeft(cardOf('b.mp4'));

      final gesture = await pickUpCard(tester, aCentre);
      // Slide right one slot at a time, so each slot under the
      // pointer gets its turn as the hovered one.
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();

      // Mid-drag, nothing is committed yet…
      expect(names(state), ['a.mp4', 'b.mp4', 'c.mp4']);
      // …but b's card has shifted one stride left, showing the
      // gap where a will land (the pointer is over c's slot).
      final bDuring = tester.getTopLeft(cardOf('b.mp4'));
      expect(bDuring.dx, closeTo(bBefore.dx - 128, 0.1));

      // Drop on the last slot.
      await gesture.up();
      await tester.pump();
      await tester.pump();

      expect(names(state), ['b.mp4', 'c.mp4', 'a.mp4']);
      // The card texts renumber to the new order.
      expect(find.text('1. b.mp4'), findsOneWidget);
      expect(find.text('2. c.mp4'), findsOneWidget);
      expect(find.text('3. a.mp4'), findsOneWidget);
      // Selection followed the dragged clip (a was selected by
      // the load): the id never changed hands.
      expect(state.selectedClip?.fileName, 'a.mp4');
      // One undo restores the exact previous order.
      state.undo();
      expect(names(state), ['a.mp4', 'b.mp4', 'c.mp4']);
    });

    testWidgets('dragging the last card to the first slot moves '
        'the clip to the front', (tester) async {
      final state = loadedState();
      await pumpEditor(tester, state);

      // Where the first slot's card sits, before anything moves.
      final firstSlotTopLeft = tester.getTopLeft(cardOf('a.mp4'));
      final cCentre = tester.getCenter(cardOf('c.mp4'));

      final gesture = await pickUpCard(tester, cCentre);
      await gesture.moveBy(const Offset(-128, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-128, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump();

      expect(names(state), ['c.mp4', 'a.mp4', 'b.mp4']);
      expect(find.text('1. c.mp4'), findsOneWidget);
      // c's card now sits where the first slot's card sat — bar
      // the border difference: a's card was the selected one (a
      // 3-wide border since wave 28's design; it was 2-wide
      // before) and c's is not (1-wide), which moves the text
      // inside by exactly that difference.
      expect(
        tester.getTopLeft(cardOf('c.mp4')).dx,
        closeTo(firstSlotTopLeft.dx, 2.5),
      );
    });

    testWidgets('dropping a card back on its own slot changes '
        'nothing and spends no undo step', (tester) async {
      final state = loadedState();
      await pumpEditor(tester, state);

      final bCentre = tester.getCenter(cardOf('b.mp4'));
      final gesture = await pickUpCard(tester, bCentre);
      // A small slide that never leaves b's own slot (the slot is
      // 120 wide; its centre ± 40 stays inside it).
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump();

      expect(names(state), ['a.mp4', 'b.mp4', 'c.mp4']);
      // No undo step was spent: one undo still reaches the load.
      state.undo();
      expect(state.project.clips, isEmpty);
    });

    testWidgets('releasing a drag off the strip cancels it: no '
        'reorder, no undo step', (tester) async {
      final state = loadedState();
      await pumpEditor(tester, state);

      final aCentre = tester.getCenter(cardOf('a.mp4'));
      final gesture = await pickUpCard(tester, aCentre);
      // Across one slot (the hover registers)…
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();
      // …then up off the strip entirely, over the preview, and
      // let go where no slot can accept the drop.
      await gesture.moveBy(const Offset(0, -250));
      await tester.pump();
      await gesture.up();
      // Let the cancelled drag's ghost fly back home (~300 ms).
      // Bounded pumps, not pumpAndSettle: with clips loaded the
      // preview player keeps the frame schedule alive forever in
      // tests, so pumpAndSettle can never settle on this screen.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(names(state), ['a.mp4', 'b.mp4', 'c.mp4']);
      // Cancelled drags spend nothing: one undo reaches the load.
      state.undo();
      expect(state.project.clips, isEmpty);
    });

    testWidgets('an ignored clip in the middle rides along, and '
        'can itself be dragged', (tester) async {
      final state = loadedState();
      // Ignore the middle clip before the screen opens.
      state.setClipIgnored(state.project.clips[1].id, true);
      await pumpEditor(tester, state);

      // The ignored look is on the strip.
      expect(find.text('Ignored'), findsOneWidget);

      // Drag a across the ignored b, to the last slot.
      var gesture =
          await pickUpCard(tester, tester.getCenter(cardOf('a.mp4')));
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump();

      expect(names(state), ['b.mp4', 'c.mp4', 'a.mp4']);
      expect(state.project.clips[0].ignored, isTrue);
      expect(find.text('Ignored'), findsOneWidget);

      // Now drag the ignored clip itself (it leads the strip) to
      // the last slot: it moves like any clip and stays ignored.
      gesture =
          await pickUpCard(tester, tester.getCenter(cardOf('b.mp4')));
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump();

      expect(names(state), ['c.mp4', 'a.mp4', 'b.mp4']);
      expect(state.project.clips[2].ignored, isTrue);
      expect(find.text('Ignored'), findsOneWidget);
    });

    testWidgets('selection follows the clip when another clip is '
        'dragged across it', (tester) async {
      final state = loadedState();
      await pumpEditor(tester, state);

      // Tap c's card to select it — a quick tap still selects
      // through the drag wrappers (it never starts a drag).
      await tester.tap(cardOf('c.mp4'));
      await tester.pump();
      final cId = state.project.clips[2].id;
      expect(state.selectedClipId, cId);

      // Drag a from the front to the back, across the selected c.
      final gesture =
          await pickUpCard(tester, tester.getCenter(cardOf('a.mp4')));
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump();

      expect(names(state), ['b.mp4', 'c.mp4', 'a.mp4']);
      // The selection never moved slots — it stayed on c.
      expect(state.selectedClipId, cId);
      expect(state.selectedClip?.fileName, 'c.mp4');
    });

    testWidgets('a drag on a template project reorders and the '
        'plan line keeps its place', (tester) async {
      // Beat Cuts with two of its six slots filled.
      final template =
          structuralTemplates.firstWhere((t) => t.id == 'beat-cuts');
      final state = EditorState(
        initialProject: template.seedProject(Project.empty()),
      );
      for (final name in ['x', 'y']) {
        state.addClips([
          state.makeClip(
            sourcePath: '/tmp/$name.mp4',
            fileName: '$name.mp4',
            sourceDuration: const Duration(seconds: 10),
          ),
        ]);
      }
      await pumpEditor(tester, state);

      // The status line counts the fill, before the drag…
      expect(find.textContaining('Clip 3 of 6'), findsOneWidget);

      final gesture =
          await pickUpCard(tester, tester.getCenter(cardOf('x.mp4')));
      await gesture.moveBy(const Offset(128, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump();

      // …the two clips swapped (their fitted trims travelled:
      // slot 1's 1.2s clip now sits second)…
      expect(names(state), ['y.mp4', 'x.mp4']);
      expect(state.project.clips[0].trimLength,
          const Duration(milliseconds: 800));
      expect(state.project.clips[1].trimLength,
          const Duration(milliseconds: 1200));
      // …and the plan line still counts two filled slots.
      expect(find.textContaining('Clip 3 of 6'), findsOneWidget);
    });

    testWidgets('Move Left and Move Right still move the '
        'selected clip', (tester) async {
      final state = loadedState();
      await pumpEditor(tester, state);

      // Select the middle clip by tapping its card.
      await tester.tap(cardOf('b.mp4'));
      await tester.pump();
      expect(state.selectedClip?.fileName, 'b.mp4');

      // Move Left: b swaps with the clip before it.
      await tester.scrollUntilVisible(
        toolLabel('Move Left'),
        120,
        scrollable: toolLineScrollable(),
      );
      await tester.tap(toolLabel('Move Left'));
      await tester.pump();
      expect(names(state), ['b.mp4', 'a.mp4', 'c.mp4']);
      // The selection stayed on b (now first).
      expect(state.selectedClip?.fileName, 'b.mp4');

      // Move Right: b swaps back.
      await tester.scrollUntilVisible(
        toolLabel('Move Right'),
        120,
        scrollable: toolLineScrollable(),
      );
      await tester.tap(toolLabel('Move Right'));
      await tester.pump();
      expect(names(state), ['a.mp4', 'b.mp4', 'c.mp4']);
      expect(state.selectedClip?.fileName, 'b.mp4');
    });
  });
}
