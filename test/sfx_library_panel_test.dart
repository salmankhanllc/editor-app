// sfx_library_panel_test.dart — widget tests for the Audio
// panel's Sound effects section and its library sheet
// (wave 70): the section standing in the panel, the sheet's
// shelves / search / rows, preview through the fake player,
// Add placing a sound at the playhead (and the panel listing
// it, removable), the My Sounds add-your-own flow, and a
// failed render naming its reason. All services are the
// fakes from fakes.dart — nothing renders, nothing sounds.
//
// The tool-line / panel helpers are this file's own copies
// of loud_moments_panel_test.dart's (the files seed the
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

// The Audio panel's own scroll view, addressed via its key.
Finder audioPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('audio-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// Opens the Audio tool from the tool line.
Future<void> openAudioTool(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    toolLabel('Audio'),
    120,
    scrollable: toolLineScrollable(),
  );
  await tester.ensureVisible(toolLabel('Audio'));
  await tester.pump();
  await tester.tap(toolLabel('Audio'));
  await tester.pump();
}

// Scrolls the Audio panel until [finder] is visible.
Future<void> scrollPanelTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    60,
    scrollable: audioPanelScrollable(),
  );
  await tester.pump();
}

// Lets the sheet's async flows (fake renders, copies, shelf
// writes) land: a few plain pumps drain the microtask queue
// the fakes complete on.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

// The library sheet's list scrollable.
Finder sheetScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('sfx-library-sheet')),
        matching: find.byType(Scrollable),
      )
      .first;
}

void main() {
  // A temp folder for the fakes' dummy files, per test.
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sfx_panel_');
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  // Pumps the seeded editor with the wave-70 fakes and opens
  // the Audio panel. Answers the pieces a test asserts on.
  Future<
      ({
        EditorState state,
        FakeSfxService sfx,
        FakeMySoundsStore mine,
        FakeSfxPreviewPlayer player,
      })> pumpEditor(
    WidgetTester tester, {
    FakeSfxService? sfx,
    FakeMySoundsStore? mine,
    SfxPickAnswer? pick,
  }) async {
    // The pieces under test.
    final state = seededState();
    final sfxService = sfx ?? FakeSfxService(dir);
    final mineStore = mine ?? FakeMySoundsStore(dir);
    final player = FakeSfxPreviewPlayer();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          mediaProbe: FakeMediaProbe(),
          sfxService: sfxService,
          mySoundsStore: mineStore,
          sfxPreviewPlayerFactory: () => player,
          sfxSoundPicker: pick == null
              ? null
              : () async => (path: pick.path, name: pick.name),
        ),
      ),
    );
    await tester.pump();
    await openAudioTool(tester);
    return (
      state: state,
      sfx: sfxService,
      mine: mineStore,
      player: player,
    );
  }

  // Opens the library sheet from the panel.
  Future<void> openLibrary(WidgetTester tester) async {
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('audio-sfx-browse')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('audio-sfx-browse')),
    );
    await settle(tester);
  }

  testWidgets('the Audio panel carries the Sound effects '
      'section with an empty placed list', (tester) async {
    await pumpEditor(tester);
    // Scroll to the section: its header, its honesty line and
    // the Browse button stand; nothing is placed yet.
    await scrollPanelTo(tester, find.text('Sound effects'));
    expect(find.text('Sound effects'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('audio-sfx-browse')),
      findsOneWidget,
    );
    expect(find.text('No sound effects placed yet.'), findsOneWidget);
  });

  testWidgets('the library opens on All with names and '
      'lengths standing', (tester) async {
    await pumpEditor(tester);
    await openLibrary(tester);
    // The sheet stands: search field, the honesty line, the
    // first effect with its length.
    expect(
      find.byKey(const ValueKey<String>('sfx-library-sheet')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('sfx-search')),
      findsOneWidget,
    );
    expect(find.text('Whoosh'), findsOneWidget);
    expect(find.text('0.7s'), findsOneWidget);
    // The shelves stand as chips.
    expect(find.text('Transitions'), findsOneWidget);
    expect(find.text('My Sounds'), findsOneWidget);
  });

  testWidgets('category chips and search narrow the list',
      (tester) async {
    await pumpEditor(tester);
    await openLibrary(tester);
    // The Hits shelf: Impact Boom stands, Whoosh is gone.
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-chip-hits'),
    ));
    await settle(tester);
    expect(find.text('Impact Boom'), findsOneWidget);
    expect(find.text('Whoosh'), findsNothing);
    // Back to All, then search for "whoo": the two whooshes.
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-chip-all'),
    ));
    await settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('sfx-search')),
      'whoo',
    );
    await settle(tester);
    expect(find.text('Whoosh'), findsOneWidget);
    expect(find.text('Fast Whoosh'), findsOneWidget);
    expect(find.text('Impact Boom'), findsNothing);
    // A search matching nothing says so.
    await tester.enterText(
      find.byKey(const ValueKey<String>('sfx-search')),
      'zzzz',
    );
    await settle(tester);
    expect(find.textContaining('No sounds match'), findsOneWidget);
  });

  testWidgets('Add places the sound at the playhead; the '
      'panel lists it and Remove takes it back', (tester) async {
    // The pieces, kept for assertions.
    final rig = await pumpEditor(tester);
    await openLibrary(tester);
    // The Fun shelf, for Pop (its first row).
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-chip-fun'),
    ));
    await settle(tester);
    // Add Pop.
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-add-pop'),
    ));
    await settle(tester);
    // The outcome line names the sound and the moment. The
    // moment is the playhead as the app's frame conversion
    // reads it: with no live preview player in the test
    // world, that is the selected clip's middle — 0:30 of
    // the 60-second clip (on a phone the live player answers
    // with the bar's true position).
    expect(find.text('Pop added at 0:30.'), findsOneWidget);
    // The state holds the placement: Pop at the playhead,
    // pointing at the placement's OWN copy (not the library
    // render).
    expect(rig.state.project.sounds.length, 1);
    final placed = rig.state.project.sounds.single;
    expect(placed.name, 'Pop');
    expect(placed.at, const Duration(seconds: 30));
    expect(placed.path, contains('placed'));
    expect(rig.sfx.copyAsks.length, 1);
    // Close the sheet: the panel lists the placement with a
    // Remove button.
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-close'),
    ));
    await settle(tester);
    expect(find.text('Pop · at 0:30.0'), findsOneWidget);
    // Remove takes it back out.
    await scrollPanelTo(
      tester,
      find.byKey(ValueKey<String>('audio-sfx-remove-${placed.id}')),
    );
    await tester.tap(find.byKey(
      ValueKey<String>('audio-sfx-remove-${placed.id}'),
    ));
    await tester.pump();
    expect(rig.state.project.sounds, isEmpty);
    expect(find.text('No sound effects placed yet.'), findsOneWidget);
  });

  testWidgets('preview renders through the service and '
      'toggles the player', (tester) async {
    // The pieces, kept for assertions.
    final rig = await pumpEditor(tester);
    await openLibrary(tester);
    // Play Whoosh: the service renders it, the player plays
    // the rendered file, the button turns to Stop.
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-play-whoosh'),
    ));
    await settle(tester);
    expect(rig.sfx.renderAsks.single.id, 'whoosh');
    expect(rig.player.playAsks.single, contains('whoosh.wav'));
    final button = tester.widget<IconButton>(find.byKey(
      const ValueKey<String>('sfx-play-whoosh'),
    ));
    expect(button.icon, isA<Icon>());
    expect((button.icon as Icon).icon, Icons.stop);
    // Tapping again stops it.
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-play-whoosh'),
    ));
    await settle(tester);
    expect(rig.player.stopCalls, 1);
  });

  testWidgets('My Sounds: add your own shelves the pick, '
      'Add places a copy, remove confirms first',
      (tester) async {
    // The pieces, with a canned pick answering.
    final rig = await pumpEditor(
      tester,
      pick: (path: '/picked/tone.mp3', name: 'tone.mp3'),
    );
    await openLibrary(tester);
    // The My Sounds shelf: the chip is the last in its
    // scrolling row — bring it into view before tapping.
    await tester.ensureVisible(find.byKey(
      const ValueKey<String>('sfx-chip-mine'),
    ));
    await tester.pump();
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-chip-mine'),
    ));
    await settle(tester);
    // Add your own: the pick is probed (the fake probe's six
    // seconds) and shelved.
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-add-own'),
    ));
    await settle(tester);
    expect(rig.mine.addAsks.length, 1);
    expect(rig.mine.addAsks.single.$2, 'tone.mp3');
    expect(find.text('tone.mp3'), findsOneWidget);
    expect(find.text('6.0s'), findsOneWidget);
    // Add it to the project: the placement copies the SHELF's
    // copy (the service saw the stored path), never the pick.
    final storedPath = rig.mine.entries.single.path;
    await tester.tap(find.byKey(
      ValueKey<String>('sfx-add-mine-$storedPath'),
    ));
    await settle(tester);
    expect(rig.sfx.copyAsks.single, storedPath);
    expect(rig.state.project.sounds.single.name, 'tone.mp3');
    expect(find.text('tone.mp3 added at 0:30.'), findsOneWidget);
    // Remove asks first; confirming drops the shelf entry —
    // the placement in the project stands untouched.
    await tester.tap(find.byKey(
      ValueKey<String>('sfx-remove-mine-$storedPath'),
    ));
    await settle(tester);
    expect(find.text('Remove this sound?'), findsOneWidget);
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-remove-confirm'),
    ));
    await settle(tester);
    expect(rig.mine.removeAsks.single, storedPath);
    expect(find.text('tone.mp3'), findsNothing);
    expect(rig.state.project.sounds.length, 1);
  });

  testWidgets('a failed render names its reason in the sheet',
      (tester) async {
    // A service whose renders fail with these words.
    await pumpEditor(
      tester,
      sfx: FakeSfxService(dir, failure: 'the render broke'),
    );
    await openLibrary(tester);
    // Add Whoosh: the sheet says why, in the open.
    await tester.tap(find.byKey(
      const ValueKey<String>('sfx-add-whoosh'),
    ));
    await settle(tester);
    expect(find.textContaining('the render broke'), findsOneWidget);
  });
}

// One canned own-sound pick for the panel tests.
typedef SfxPickAnswer = ({String path, String name});
