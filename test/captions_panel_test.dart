// captions_panel_test.dart — the Captions panel's flow
// (wave 32), driven through the real screen: switch the set
// on, "Add line" opens the line editor — type the words, Save,
// and the line is stored (0–2s, where a first line starts) and
// listed; tapping the row reopens the editor and an edit
// lands; the style segmented controls write the shared style;
// the row's delete button removes the line. The panel's small
// print is asserted word for word — it is the feature's
// promise.

import 'package:editor/models/captions.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Builds an editor state holding one 10-second clip (the
// widget tests' seeded state, copied: panels need a clip on
// the timeline, and the caption windows need a length).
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

// The dialog's Save button (scoped to the dialog: the editor
// screen behind it carries other buttons).
Finder dialogSave() {
  return find.descendant(
    of: find.byType(AlertDialog),
    matching: find.text('Save'),
  );
}

// Scrolls inside the Captions panel until [finder] is on
// screen and ready to tap (the panel tests' helper, copied —
// the style rows sit below the panel's height cap).
Future<void> revealInPanel(WidgetTester tester, Finder finder) async {
  // The panel's own scroll view.
  final scrollable = find
      .descendant(
        of: find.byKey(const ValueKey<String>('captions-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
  await tester.ensureVisible(finder);
  await pumpFrames(tester);
}

void main() {
  testWidgets('Captions panel: switch on, add a line through '
      'the editor, edit it, style it, delete it', (tester) async {
    // The editor state: one 10-second clip, captions untouched.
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
    await openTool(tester, 'Captions');

    // The promise, word for word, and the switch — off, with
    // no Add line button yet (the lines sleep while off).
    expect(
      find.text(
        'Type what is said, and when. Captions are drawn into '
        'the video.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('captions-add-line')),
      findsNothing,
    );
    expect(state.project.captions.enabled, isFalse);

    // Switch on: the stored set turns on and the Add line
    // button appears.
    await tester.tap(
      find.byKey(const ValueKey<String>('captions-enabled')),
    );
    await pumpFrames(tester);
    expect(state.project.captions.enabled, isTrue);
    expect(
      find.byKey(const ValueKey<String>('captions-add-line')),
      findsOneWidget,
    );

    // Add line: the editor dialog opens on the fresh line
    // (empty words, focused field). Type the words and Save.
    await tester.tap(
      find.byKey(const ValueKey<String>('captions-add-line')),
    );
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('caption-edit-text')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('caption-edit-text')),
      'Hello world',
    );
    await tester.tap(dialogSave());
    await pumpFrames(tester);

    // Stored: one line, the typed words, the first line's
    // default window (starts at 0, two seconds long).
    var captions = state.project.captions;
    expect(captions.lines, hasLength(1));
    expect(captions.lines.single.text, 'Hello world');
    expect(captions.lines.single.startSeconds, 0);
    expect(captions.lines.single.endSeconds, 2);

    // The row lists the words and the window as m:ss – m:ss.
    expect(
      find.byKey(const ValueKey<String>('caption-row-0')),
      findsOneWidget,
    );
    expect(find.text('Hello world'), findsOneWidget);
    expect(find.text('0:00.0 – 0:02.0'), findsOneWidget);

    // Tap the row: the editor reopens with the words; change
    // them and Save — the stored line follows.
    await tester.tap(
      find.byKey(const ValueKey<String>('caption-row-0')),
    );
    await pumpFrames(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('caption-edit-text')),
      'Hello again',
    );
    await tester.tap(dialogSave());
    await pumpFrames(tester);
    captions = state.project.captions;
    expect(captions.lines, hasLength(1));
    expect(captions.lines.single.text, 'Hello again');

    // The style row writes the shared style: Large, Plain,
    // Yellow. (The style rows sit below the panel's height
    // cap — each is scrolled into view before its tap.)
    final largeSegment = find.descendant(
      of: find.byKey(const ValueKey<String>('captions-size')),
      matching: find.text('Large'),
    );
    await revealInPanel(tester, largeSegment);
    await tester.tap(largeSegment);
    await pumpFrames(tester);
    expect(state.project.captions.style.size, CaptionSize.large);
    final plainSegment = find.descendant(
      of: find.byKey(const ValueKey<String>('captions-background')),
      matching: find.text('Plain'),
    );
    await revealInPanel(tester, plainSegment);
    await tester.tap(plainSegment);
    await pumpFrames(tester);
    expect(
      state.project.captions.style.background,
      CaptionBackground.plain,
    );
    final yellowSegment = find.descendant(
      of: find.byKey(const ValueKey<String>('captions-colour')),
      matching: find.text('Yellow'),
    );
    await revealInPanel(tester, yellowSegment);
    await tester.tap(yellowSegment);
    await pumpFrames(tester);
    expect(state.project.captions.style.color, TitleColor.yellow);

    // Delete: the row's own button removes the line.
    await revealInPanel(
      tester,
      find.byKey(const ValueKey<String>('caption-delete-0')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('caption-delete-0')),
    );
    await pumpFrames(tester);
    expect(state.project.captions.lines, isEmpty);
    expect(
      find.byKey(const ValueKey<String>('caption-row-0')),
      findsNothing,
    );
  });
}
