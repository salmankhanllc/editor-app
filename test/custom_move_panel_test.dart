// custom_move_panel_test.dart — the "Make my own" key
// editor's flow (wave 37), driven through the real screen in
// BOTH panels: the button seeds a custom track from the
// item's position (the line prints, the button becomes
// "Edit my move"); "Add a key" opens the key editor — place
// and easing chosen there land on the stored key; a row tap
// reopens the editor and an edit lands; deletes run down to
// one key and stop; a named Move replaces the custom track
// and folds the section away. Helpers are the panel tests'
// own, copied (the captions panel test's scaffolding).

import 'package:editor/models/motion_track.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Easing;

import 'fakes.dart';

// Builds an editor state holding one 10-second clip (the
// panel tests' seeded state, copied) — so the title's and
// sticker's whole-video window is 10 seconds.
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

// The Scrollable inside the video tool line (taps are aimed
// inside the line to stay unambiguous).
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

// Pumps a fixed stretch of frames (500ms of fake time)
// instead of pumpAndSettle: the editor's preview spinner
// schedules frames forever, so "settle" never comes — the
// panel tests' bounded pump, copied.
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

// Pumps the real editor screen over the fakes (the captions
// panel test's construction).
Future<void> pumpEditor(WidgetTester tester, EditorState state) async {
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
}

// Scrolls inside the named panel until [finder] is on screen
// and ready to tap (the Movement section sits deep in both
// panels, below their height caps).
Future<void> revealInPanel(
  WidgetTester tester,
  String panelScrollKey,
  Finder finder,
) async {
  // The panel's own scroll view.
  final scrollable = find
      .descendant(
        of: find.byKey(ValueKey<String>(panelScrollKey)),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
  await tester.ensureVisible(finder);
  await pumpFrames(tester);
}

// The dialog's Save button (scoped to the dialog: the editor
// screen behind it carries other buttons).
Finder dialogSave() {
  return find.descendant(
    of: find.byType(AlertDialog),
    matching: find.text('Save'),
  );
}

// One place glyph inside the key editor's grid (scoped to
// the dialog: the panels behind carry their own icons).
Finder dialogPlace(IconData icon) {
  return find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byIcon(icon),
  );
}

// The key editor's title (scoped to the dialog: the panel
// behind it carries an "Add a key" button of the same words).
Finder dialogTitle(String title) {
  return find.descendant(
    of: find.byType(AlertDialog),
    matching: find.text(title),
  );
}

// Scrolls the key editor's own scroll view until [finder]
// shows (the dialog's lower controls — the easing chips — sit
// below its fold on a short screen).
Future<void> revealInDialog(WidgetTester tester, Finder finder) async {
  // The dialog's scroll view.
  final scrollable = find
      .descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(finder, 60, scrollable: scrollable);
  await tester.ensureVisible(finder);
  await pumpFrames(tester);
}

void main() {
  testWidgets('Text panel: Make my own seeds a custom track '
      'from the title\u2019s position', (tester) async {
    // One 10-second clip and a plain title (top, whole video —
    // so the seed's window is 10s and its place is Top).
    final state = seededState();
    state.setTitle(const TitleSettings(text: 'Hello'));
    await pumpEditor(tester, state);
    await openTool(tester, 'Text');

    // The button waits under the Movement section, reading
    // "Make my own move"; no custom line yet.
    final seedButton =
        find.byKey(const ValueKey<String>('title-custom-move'));
    await revealInPanel(tester, 'text-panel-scroll', seedButton);
    expect(find.text('Make my own move'), findsOneWidget);
    expect(find.textContaining('Your own move'), findsNothing);

    // Tap it: the seed lands — a custom track, two keys at the
    // window's ends, both resting at the title's Top centre.
    await tester.tap(seedButton);
    await pumpFrames(tester);
    final motion = state.project.title.motion;
    expect(motion, isNotNull);
    expect(motion!.custom, isTrue);
    expect(motion.keys.length, 2);
    expect(motion.keys[0].t, 0);
    expect(motion.keys[0].x, 0.5);
    expect(motion.keys[0].y, 0.12);
    expect(motion.keys[1].t, 10);
    expect(motion.keys[1].x, 0.5);
    expect(motion.keys[1].y, 0.12);
    // The title's words are untouched by the seed.
    expect(state.project.title.text, 'Hello');

    // The section now says whose move this is, the button
    // became "Edit my move", and both seed keys are listed in
    // words.
    expect(find.text('Your own move — 2 keys.'), findsOneWidget);
    expect(find.text('Edit my move'), findsOneWidget);
    expect(find.text('0.0s · Top · Linear · 100%'), findsOneWidget);
    expect(find.text('10.0s · Top · Linear · 100%'), findsOneWidget);

    // "Edit my move" folds the key list away and back — the
    // line stays, the rows come and go.
    await tester.tap(
      find.byKey(const ValueKey<String>('title-custom-move')),
    );
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('title-custom-key-0')),
      findsNothing,
    );
    expect(find.text('Your own move — 2 keys.'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('title-custom-move')),
    );
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('title-custom-key-0')),
      findsOneWidget,
    );

    // ONE undo takes the whole seed back.
    state.undo();
    expect(state.project.title.motion, isNull);
  });

  testWidgets('Text panel: add a key through the editor, edit '
      'it, delete down to one', (tester) async {
    // Seed a custom track through the button first.
    final state = seededState();
    state.setTitle(const TitleSettings(text: 'Hello'));
    await pumpEditor(tester, state);
    await openTool(tester, 'Text');
    final seedButton =
        find.byKey(const ValueKey<String>('title-custom-move'));
    await revealInPanel(tester, 'text-panel-scroll', seedButton);
    await tester.tap(seedButton);
    await pumpFrames(tester);
    expect(state.project.title.motion!.keys.length, 2);

    // Add a key: the editor opens on a fresh key at the
    // window's middle (5.0s), resting at the title's place.
    final addButton =
        find.byKey(const ValueKey<String>('title-custom-key-add'));
    await revealInPanel(tester, 'text-panel-scroll', addButton);
    await tester.tap(addButton);
    await pumpFrames(tester);
    expect(dialogTitle('Add a key'), findsOneWidget);
    expect(find.text('5.0s'), findsOneWidget);
    expect(find.text('Place: Top'), findsOneWidget);

    // Choose Bottom right on the grid and Ease Out among the
    // easings, then Save. (The chips sit below the dialog's
    // fold — the dialog scrolls to them first.)
    await tester.tap(dialogPlace(Icons.south_east));
    await pumpFrames(tester);
    expect(find.text('Place: Bottom right'), findsOneWidget);
    final easeOutChip =
        find.byKey(const ValueKey<String>('motion-key-easing-easeOut'));
    await revealInDialog(tester, easeOutChip);
    await tester.tap(easeOutChip);
    await pumpFrames(tester);
    await tester.tap(dialogSave());
    await pumpFrames(tester);

    // Stored: three keys; the new one sits sorted in the
    // middle with exactly the chosen place and easing.
    var motion = state.project.title.motion!;
    expect(motion.keys.length, 3);
    expect(motion.keys[1].t, 5);
    expect(motion.keys[1].x, 0.88);
    expect(motion.keys[1].y, 0.88);
    expect(motion.keys[1].scale, 1);
    expect(motion.keys[1].easing, Easing.easeOut);
    expect(find.text('Your own move — 3 keys.'), findsOneWidget);
    expect(
      find.text('5.0s · Bottom right · Ease Out · 100%'),
      findsOneWidget,
    );

    // Edit it: tap its row (the middle row, in time order),
    // move it to Top, Save — the stored key follows.
    final middleRow =
        find.byKey(const ValueKey<String>('title-custom-key-1'));
    await revealInPanel(tester, 'text-panel-scroll', middleRow);
    await tester.tap(middleRow);
    await pumpFrames(tester);
    expect(dialogTitle('Edit a key'), findsOneWidget);
    expect(find.text('Place: Bottom right'), findsOneWidget);
    await tester.tap(dialogPlace(Icons.north));
    await pumpFrames(tester);
    await tester.tap(dialogSave());
    await pumpFrames(tester);
    motion = state.project.title.motion!;
    expect(motion.keys.length, 3);
    expect(motion.keys[1].t, 5);
    expect(motion.keys[1].x, 0.5);
    expect(motion.keys[1].y, 0.12);
    // Its easing rode through the edit untouched.
    expect(motion.keys[1].easing, Easing.easeOut);
    expect(find.text('5.0s · Top · Ease Out · 100%'), findsOneWidget);

    // Delete down to one: two taps on the first row's delete
    // (each delete re-sorts the rows), then no delete remains
    // — a track keeps at least one key.
    final firstDelete = find.byKey(
      const ValueKey<String>('title-custom-key-delete-0'),
    );
    await revealInPanel(tester, 'text-panel-scroll', firstDelete);
    await tester.tap(firstDelete);
    await pumpFrames(tester);
    expect(state.project.title.motion!.keys.length, 2);
    await tester.tap(
      find.byKey(const ValueKey<String>('title-custom-key-delete-0')),
    );
    await pumpFrames(tester);
    motion = state.project.title.motion!;
    expect(motion.keys.length, 1);
    expect(motion.custom, isTrue);
    expect(find.text('Your own move — 1 key.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('title-custom-key-delete-0')),
      findsNothing,
    );
  });

  testWidgets('Text panel: a named Move replaces the custom '
      'track', (tester) async {
    // Seed a custom track through the button.
    final state = seededState();
    state.setTitle(const TitleSettings(text: 'Hello'));
    await pumpEditor(tester, state);
    await openTool(tester, 'Text');
    final seedButton =
        find.byKey(const ValueKey<String>('title-custom-move'));
    await revealInPanel(tester, 'text-panel-scroll', seedButton);
    await tester.tap(seedButton);
    await pumpFrames(tester);
    expect(state.project.title.motion!.custom, isTrue);

    // Pick Slide In — from left: the named track replaces the
    // custom one wholesale (the flag clears with it), and the
    // section folds back to its seed button.
    final slideIn = find.byKey(
      const ValueKey<String>('title-move-slideInLeft'),
    );
    await revealInPanel(tester, 'text-panel-scroll', slideIn);
    await tester.tap(slideIn);
    await pumpFrames(tester);
    final motion = state.project.title.motion;
    expect(motion, isNotNull);
    expect(motion!.custom, isFalse);
    expect(motion.keys[0].x, -0.55);
    expect(motion.keys[0].easing, Easing.easeOut);
    expect(find.textContaining('Your own move'), findsNothing);
    expect(find.text('Make my own move'), findsOneWidget);
  });

  testWidgets('Sticker panel: Make my own seeds from the '
      'sticker\u2019s position; a named Move clears it',
      (tester) async {
    // One 10-second clip; the sticker starts empty.
    final state = seededState();
    await pumpEditor(tester, state);
    await openTool(tester, 'Sticker');
    // Choose an emoji (the movement needs a sticker to move).
    await tester.tap(find.text('🔥'));
    await pumpFrames(tester);
    expect(state.project.sticker.hasSticker, isTrue);

    // Seed: the sticker rests at the bottom, so its keys sit
    // at the bottom centre, the window's two ends.
    final seedButton =
        find.byKey(const ValueKey<String>('sticker-custom-move'));
    await revealInPanel(tester, 'sticker-panel-scroll', seedButton);
    await tester.tap(seedButton);
    await pumpFrames(tester);
    var motion = state.project.sticker.motion;
    expect(motion, isNotNull);
    expect(motion!.custom, isTrue);
    expect(motion.keys.length, 2);
    expect(motion.keys[0].t, 0);
    expect(motion.keys[0].x, 0.5);
    expect(motion.keys[0].y, 0.88);
    expect(motion.keys[1].t, 10);
    expect(find.text('Your own move — 2 keys.'), findsOneWidget);
    expect(
      find.text('0.0s · Bottom · Linear · 100%'),
      findsOneWidget,
    );

    // Add a key and save it as it opens (the window's middle,
    // the sticker's own place): three keys, the middle one at
    // 5s on the bottom centre.
    final addButton = find.byKey(
      const ValueKey<String>('sticker-custom-key-add'),
    );
    await revealInPanel(tester, 'sticker-panel-scroll', addButton);
    await tester.tap(addButton);
    await pumpFrames(tester);
    expect(dialogTitle('Add a key'), findsOneWidget);
    await tester.tap(dialogSave());
    await pumpFrames(tester);
    motion = state.project.sticker.motion!;
    expect(motion.keys.length, 3);
    expect(motion.keys[1].t, 5);
    expect(motion.keys[1].x, 0.5);
    expect(motion.keys[1].y, 0.88);
    expect(find.text('Your own move — 3 keys.'), findsOneWidget);

    // Pop In replaces the custom track with the named one.
    final popIn = find.byKey(
      const ValueKey<String>('sticker-move-popIn'),
    );
    await revealInPanel(tester, 'sticker-panel-scroll', popIn);
    await tester.tap(popIn);
    await pumpFrames(tester);
    motion = state.project.sticker.motion;
    expect(motion, isNotNull);
    expect(motion!.custom, isFalse);
    expect(motion.keys[0].scale, 0.3);
    expect(motion.keys[0].easing, Easing.backOut);
    expect(find.textContaining('Your own move'), findsNothing);
    expect(find.text('Make my own move'), findsOneWidget);
  });
}
