// my_stickers_panel_test.dart — widget tests for the My
// Stickers shelf in the video editor's Sticker panel (wave 39):
// the shelf's thumbnails stand in the panel, a tap chooses a
// photo as the project's sticker, "Add a sticker photo" copies
// a pick onto the shelf and chooses it in the same step, a
// tile's ✕ (or a long-press) removes the copy — clearing the
// project in the same step when the removed photo was its
// sticker — and choosing an emoji or a badge afterwards
// clears the photo (one slot, one sticker, three kinds).
//
// Everything runs through FakeMyStickersStore and a fake
// picker seam: no platform picker, no app storage, no channel.

import 'package:editor/models/sticker_settings.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// Builds an editor state holding one clip (the widget test's
// seeding — the file does not need to exist).
EditorState seededState() {
  final state = EditorState();
  final clip = state.makeClip(
    sourcePath: '/tmp/my_sticker_panel_clip.mp4',
    fileName: 'my_sticker_panel_clip.mp4',
    sourceDuration: const Duration(seconds: 10),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  state.addClips([clip]);
  return state;
}

// The Scrollable inside the tool line, addressed via the row's
// key (the widget test's helper, mirrored).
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


// Pumps a bounded number of frames so pending microtask flows
// (the fake store's answers, the panel's setStates) land —
// pumpAndSettle is not used on this screen: its preview never
// fully settles (the widget test's habit is plain pumps).
Future<void> settleFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  // One shelf path the fake store is seeded with.
  const catPath = '/stickers/sticker_9_cat.png';

  // Pumps the editor with the fake shelf (seeded with the cat)
  // and a fake picker that answers a dog photo, then opens the
  // Sticker panel and scrolls the shelf into view.
  Future<(EditorState, FakeMyStickersStore)> pumpPanel(
    WidgetTester tester,
  ) async {
    final state = seededState();
    final store = FakeMyStickersStore([catPath]);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          keyValueStore: MemoryKeyValueStore(),
          myStickersStore: store,
          stickerImagePicker: () async =>
              (path: '/picked/dog.png', name: 'dog.png'),
        ),
      ),
    );
    await settleFrames(tester);
    // Open the Sticker tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Sticker'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Sticker'));
    await tester.pump();
    await tester.tap(toolLabel('Sticker'));
    await settleFrames(tester);
    // The shelf stands below the badges: scroll it into view.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('my-stickers-shelf')),
      120,
      scrollable: stickerPanelScrollable(),
    );
    await settleFrames(tester);
    return (state, store);
  }

  testWidgets('the shelf stands in the panel and a tap chooses '
      'the photo', (tester) async {
    final (state, _) = await pumpPanel(tester);

    // The seeded thumbnail and the add button stand in the panel.
    expect(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('my-sticker-add')),
      findsOneWidget,
    );
    // The printed cap rule.
    expect(find.textContaining('Up to 24 sticker photos'),
        findsOneWidget);

    // A tap chooses the photo as the project's sticker.
    await tester.tap(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
    );
    await settleFrames(tester);
    expect(state.project.sticker.imagePath, catPath);
    expect(state.project.sticker.emoji, '');
    expect(state.project.sticker.badge, isNull);
    expect(state.project.sticker.hasSticker, isTrue);
  });

  testWidgets('Add a sticker photo copies the pick onto the '
      'shelf and chooses it', (tester) async {
    final (state, store) = await pumpPanel(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('my-sticker-add')),
    );
    await settleFrames(tester);

    // The store was asked to copy the pick (path + name).
    expect(store.imports, [('/picked/dog.png', 'dog.png')]);
    // The project's sticker is the STORED copy, never the
    // picker's path.
    expect(
      state.project.sticker.imagePath,
      '/stickers/sticker_1_dog.png',
    );
    // And its thumbnail now stands at the shelf's front.
    expect(
      find.byKey(const ValueKey<String>(
          'my-sticker-/stickers/sticker_1_dog.png')),
      findsOneWidget,
    );
  });

  testWidgets('deleting the chosen photo clears the project in '
      'the same step', (tester) async {
    final (state, store) = await pumpPanel(tester);

    // Choose the cat, then delete it through its ✕.
    await tester.tap(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
    );
    await settleFrames(tester);
    expect(state.project.sticker.imagePath, catPath);
    await tester.tap(
      find.byKey(
          const ValueKey<String>('my-sticker-delete-$catPath')),
    );
    await settleFrames(tester);

    // The store removed it, the tile is gone, and the project
    // no longer points at the deleted copy.
    expect(store.removals, [catPath]);
    expect(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
      findsNothing,
    );
    expect(state.project.sticker.imagePath, '');
    expect(state.project.sticker.hasSticker, isFalse);
  });

  testWidgets('a long-press removes a copy too, and deleting an '
      'unchosen photo leaves the sticker alone', (tester) async {
    final (state, store) = await pumpPanel(tester);

    // Choose the cat first.
    await tester.tap(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
    );
    await settleFrames(tester);
    // Add the dog (it becomes the chosen one)...
    await tester.tap(
      find.byKey(const ValueKey<String>('my-sticker-add')),
    );
    await settleFrames(tester);
    expect(
      state.project.sticker.imagePath,
      '/stickers/sticker_1_dog.png',
    );
    // ...then long-press the CAT tile: it leaves the shelf, and
    // the dog — the actual sticker — is untouched.
    await tester.longPress(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
    );
    await settleFrames(tester);
    expect(store.removals, [catPath]);
    expect(
      state.project.sticker.imagePath,
      '/stickers/sticker_1_dog.png',
    );
  });

  testWidgets('choosing an emoji or a badge afterwards clears '
      'the photo', (tester) async {
    final (state, _) = await pumpPanel(tester);

    // Choose the photo.
    await tester.tap(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
    );
    await settleFrames(tester);
    expect(state.project.sticker.imagePath, catPath);

    // An emoji replaces it (the panel scrolls back up first).
    await tester.scrollUntilVisible(
      find.text('🔥'),
      120,
      scrollable: stickerPanelScrollable(),
    );
    await tester.tap(find.text('🔥'));
    await settleFrames(tester);
    expect(state.project.sticker.emoji, '🔥');
    expect(state.project.sticker.imagePath, '');

    // Choose the photo again, then a badge replaces it.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
      120,
      scrollable: stickerPanelScrollable(),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
    );
    await settleFrames(tester);
    expect(state.project.sticker.imagePath, catPath);
    await tester.scrollUntilVisible(
      find.text('SUBSCRIBE'),
      120,
      scrollable: stickerPanelScrollable(),
    );
    await tester.tap(find.text('SUBSCRIBE'));
    await settleFrames(tester);
    expect(state.project.sticker.badge, StickerBadge.subscribe);
    expect(state.project.sticker.imagePath, '');
  });
}
