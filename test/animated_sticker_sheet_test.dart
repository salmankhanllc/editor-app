// animated_sticker_sheet_test.dart — widget tests for the
// Sticker panel's Animated stickers section and its studio
// sheet (wave 78): the section standing in the panel, the
// sheet opening, a text sticker composed and placed at the
// playhead through the fake service (and listed, then
// removed), a picture-shelf placement, a stage drag
// landing as a free centre, the empty-words refusal, and a
// failed render naming its real reason. All services are
// the fakes from fakes.dart — nothing renders for real.
//
// The tool-line / panel helpers are this file's own copies
// of sfx_library_panel_test.dart's (the files seed the
// editor the same way and must not import each other).

import 'dart:io';

import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A state seeded the way the app's own tests seed it: one
// 60-second clip with sound, selected, playhead at its start.
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts.
  final clip = state.makeClip(
    sourcePath: '/tmp/test_clip.mp4',
    fileName: 'test_clip.mp4',
    sourceDuration: const Duration(seconds: 60),
    sourceWidth: 1280,
    sourceHeight: 720,
    hasAudio: true,
  );
  // Put it on the timeline (this also selects it).
  state.addClips([clip]);
  return state;
}

// The Scrollable inside the tool line, addressed via the
// row's key.
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// The label of one tool inside the tool line.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// The Sticker panel's own scroll view, addressed via its key.
Finder stickerPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('sticker-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// Opens the Sticker tool from the tool line.
Future<void> openStickerTool(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    toolLabel('Sticker'),
    120,
    scrollable: toolLineScrollable(),
  );
  await tester.ensureVisible(toolLabel('Sticker'));
  await tester.pump();
  await tester.tap(toolLabel('Sticker'));
  await tester.pump();
}

// Scrolls the Sticker panel until [finder] is visible.
Future<void> scrollPanelTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    60,
    scrollable: stickerPanelScrollable(),
  );
  await tester.pump();
}

// The sheet's controls scrollable (the first Scrollable
// inside the sheet — the placed list's own comes later).
Finder sheetScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('animated-sticker-sheet')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// Scrolls the sheet's controls until [finder] is visible.
Future<void> scrollSheetTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    60,
    scrollable: sheetScrollable(),
  );
  // ensureVisible as well: scrollUntilVisible can stop
  // with the target level with the viewport's edge under
  // the sheet's fixed stage band, where a tap would land
  // on the band instead of the target.
  await tester.ensureVisible(finder);
  await tester.pump();
}

// Lets the sheet's async flows (fake renders and copies)
// land: a few plain pumps drain the microtask queue the
// fakes complete on. (Never pumpAndSettle here: the
// stage's preview clock repeats forever by design.)
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  // A temp folder for the fakes' dummy files, per test.
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sticker_sheet_');
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  // Pumps the seeded editor with the wave-78 fake and
  // opens the Sticker panel. Answers the pieces a test
  // asserts on.
  Future<({EditorState state, FakeAnimatedStickerService service})>
      pumpEditor(
    WidgetTester tester, {
    FakeAnimatedStickerService? service,
  }) async {
    // The review phone's surface (the feature shots'
    // habit): the sheet's shelves need a phone's height,
    // not the stubby default test surface.
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // The pieces under test.
    final state = seededState();
    final stickerService =
        service ?? FakeAnimatedStickerService(dir);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          mediaProbe: FakeMediaProbe(),
          animatedStickerService: stickerService,
          fileExists: (_) => true,
        ),
      ),
    );
    await tester.pump();
    await openStickerTool(tester);
    return (state: state, service: stickerService);
  }

  // Opens the studio sheet from the panel.
  Future<void> openStudio(WidgetTester tester) async {
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('sticker-animated-open')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('sticker-animated-open')),
    );
    await settle(tester);
  }

  testWidgets('the panel section stands and the sheet opens',
      (tester) async {
    // The seeded editor, Sticker panel open.
    await pumpEditor(tester);
    // The section is there, telling the truth: none placed.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('sticker-animated-open')),
    );
    expect(find.text('Animated stickers'), findsOneWidget);
    expect(find.text('None placed yet.'), findsOneWidget);
    // The studio opens as a sheet.
    await openStudio(tester);
    expect(
      find.byKey(const ValueKey<String>('animated-sticker-sheet')),
      findsOneWidget,
    );
    expect(find.text('On this video (0)'), findsOneWidget);
  });

  testWidgets('a text sticker is composed, placed and removed',
      (tester) async {
    // The seeded editor and its fake service.
    final rig = await pumpEditor(tester);
    await openStudio(tester);
    // Type the words.
    final field =
        find.byKey(const ValueKey<String>('sticker-words-field'));
    await scrollSheetTo(tester, field);
    await tester.enterText(field, 'WOW');
    await tester.pump();
    // Pick the Stamp style.
    final stamp =
        find.byKey(const ValueKey<String>('sticker-style-stamp'));
    await scrollSheetTo(tester, stamp);
    await tester.tap(stamp);
    await tester.pump();
    // Add it at the playhead.
    final add = find.byKey(const ValueKey<String>('sticker-add'));
    await scrollSheetTo(tester, add);
    await tester.tap(add);
    await settle(tester);
    // The state holds the placement: the words, the style,
    // a placed copy as its file, at the playhead (the
    // seeded editor's playhead sits mid-clip — wherever it
    // is, the placement must land exactly there).
    expect(rig.state.project.animatedStickers, hasLength(1));
    final placed = rig.state.project.animatedStickers.single;
    expect(placed.spec.text, 'WOW');
    expect(placed.spec.style.name, 'stamp');
    expect(placed.renderPath, contains('/placed/'));
    // The seeded editor's playhead stands at the selected
    // clip's middle (the preview's standing frame): 30 s
    // into the 60 s clip.
    expect(placed.at, const Duration(seconds: 30));
    // The service was asked once to render, once to copy.
    expect(rig.service.renderAsks, hasLength(1));
    expect(rig.service.copyAsks, hasLength(1));
    // The sheet lists it and says what happened, naming
    // the placement's own moment.
    expect(find.text('On this video (1)'), findsOneWidget);
    final clock =
        '${placed.at.inMinutes}:${(placed.at.inSeconds % 60).toString().padLeft(2, '0')}';
    expect(find.text('"WOW" added at $clock.'), findsOneWidget);
    // Remove it from the sheet's list: the state follows.
    await tester.tap(
      find.byKey(ValueKey<String>('sticker-remove-${placed.id}')),
    );
    await settle(tester);
    expect(rig.state.project.animatedStickers, isEmpty);
    expect(find.text('On this video (0)'), findsOneWidget);
  });

  testWidgets('a picture-shelf sticker places from its tile',
      (tester) async {
    // The seeded editor.
    final rig = await pumpEditor(tester);
    await openStudio(tester);
    // Switch to Pictures and pick the heart.
    final pictures =
        find.byKey(const ValueKey<String>('sticker-shelf-pictures'));
    await scrollSheetTo(tester, pictures);
    await tester.tap(pictures);
    await tester.pump();
    final heart =
        find.byKey(const ValueKey<String>('sticker-graphic-heart'));
    await scrollSheetTo(tester, heart);
    await tester.tap(heart);
    await tester.pump();
    // Add it.
    final add = find.byKey(const ValueKey<String>('sticker-add'));
    await scrollSheetTo(tester, add);
    await tester.tap(add);
    await settle(tester);
    // The placement is the heart graphic.
    expect(rig.state.project.animatedStickers, hasLength(1));
    expect(
      rig.state.project.animatedStickers.single.spec.graphic.name,
      'heart',
    );
  });

  testWidgets('a stage drag lands as the placement free centre',
      (tester) async {
    // The seeded editor.
    final rig = await pumpEditor(tester);
    await openStudio(tester);
    // Words first (a sticker to place).
    final field =
        find.byKey(const ValueKey<String>('sticker-words-field'));
    await scrollSheetTo(tester, field);
    await tester.enterText(field, 'LOOK');
    await tester.pump();
    // Drag on the stage: the sticker follows the finger.
    final stage = find.byKey(const ValueKey<String>('sticker-stage'));
    await tester.ensureVisible(stage);
    await tester.pump();
    await tester.drag(stage, const Offset(60, 30));
    await settle(tester);
    // Add it: the placement carries a free centre, not a
    // preset's.
    final add = find.byKey(const ValueKey<String>('sticker-add'));
    await scrollSheetTo(tester, add);
    await tester.tap(add);
    await settle(tester);
    final placed = rig.state.project.animatedStickers.single;
    expect(placed.hasFreePlace, isTrue);
    expect(placed.centerX, isNot(0.5));
  });

  testWidgets('empty words are refused in plain words', (tester) async {
    // The seeded editor.
    final rig = await pumpEditor(tester);
    await openStudio(tester);
    // Add with nothing typed: the refusal, no placement,
    // and the service was never asked.
    final add = find.byKey(const ValueKey<String>('sticker-add'));
    await scrollSheetTo(tester, add);
    await tester.tap(add);
    await settle(tester);
    expect(find.text('Type your words first.'), findsOneWidget);
    expect(rig.state.project.animatedStickers, isEmpty);
    expect(rig.service.renderAsks, isEmpty);
  });

  testWidgets('a failed render names its real reason', (tester) async {
    // The seeded editor with a failing fake service.
    final rig = await pumpEditor(
      tester,
      service: FakeAnimatedStickerService(
        dir,
        failure: 'no room on this phone',
      ),
    );
    await openStudio(tester);
    // Words, then Add: the sheet speaks the service's own
    // words and places nothing.
    final field =
        find.byKey(const ValueKey<String>('sticker-words-field'));
    await scrollSheetTo(tester, field);
    await tester.enterText(field, 'WOW');
    await tester.pump();
    final add = find.byKey(const ValueKey<String>('sticker-add'));
    await scrollSheetTo(tester, add);
    await tester.tap(add);
    await settle(tester);
    expect(
      find.text('Could not make the sticker: no room on this phone'),
      findsOneWidget,
    );
    expect(rig.state.project.animatedStickers, isEmpty);
  });
}
