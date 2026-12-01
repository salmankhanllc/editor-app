// my_looks_test.dart — widget tests for v2.2.0 wave 13: the My
// Looks shelf in BOTH Filters panels (save flow: button → name
// dialog → tile appears; apply flow: a tile tap sets the whole
// recipe; delete flow: ✕ → confirm → gone; the missing-LUT apply
// names its gap in plain words), and the Settings "Our promise"
// page (the row exists, and the page shows all six promises plus
// the closing line, exactly as written).

import 'dart:convert';
import 'dart:io';

import 'package:editor/account/account_store.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/looks_store.dart';
import 'package:editor/storage/photo_store.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/legal_screen.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:editor/ui/settings_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// ---- shared video-editor helpers (the widget_test.dart habits) --

// Builds an editor state holding one 10-second clip, so panel
// tests open the screen with a clip already selected.
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts (the file does not
  // need to exist: the preview player fails quietly).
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

// The label of one tool inside the video editor's tool line.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// The Scrollable inside the video tool line.
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// The video Filters panel's own scroll view.
Finder filtersPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('filters-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// Pumps the video editor over the given state and fake store.
Future<void> pumpVideoEditor(
  WidgetTester tester, {
  required EditorState state,
  required MemoryKeyValueStore kv,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        state: state,
        keyValueStore: kv,
        thumbnailService: FakeThumbnailService(),
        filterPreviewService: FakeFilterPreviewService(),
      ),
    ),
  );
  await tester.pump();
}

// Opens the video Filters panel from the tool line.
Future<void> openVideoFilters(WidgetTester tester) async {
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

// Scrolls the video Filters panel until the My Looks save button
// is on screen.
Future<void> scrollToSaveButton(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey<String>('save-this-look')),
    120,
    scrollable: filtersPanelScrollable(),
  );
  await tester.pump();
}

// Pumps a fixed stretch of frames (500ms of fake time) instead of
// pumpAndSettle: the video editor's preview spinner (the fake
// clip never becomes a ready player) and a dialog field's
// blinking cursor both schedule frames forever, so "settle"
// never comes on those screens — a bounded pump is how the
// existing panel tests ride out dialog animations too.
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  // A distinctive recipe the apply tests seed onto the shelf.
  const seededRecipe = FilterSettings(
    preset: VideoFilterPreset.warm,
    intensity: 0.5,
    brightness: 0.2,
  );

  group('video Filters — My Looks', () {
    testWidgets('save flow: grade, button, dialog, tile appears',
        (tester) async {
      // The state and the fake store the shelf writes into.
      final state = seededState();
      final kv = MemoryKeyValueStore();
      await pumpVideoEditor(tester, state: state, kv: kv);
      await openVideoFilters(tester);

      // With a neutral grade the save button is OFF, and the
      // section says why (never just a grey button).
      await scrollToSaveButton(tester);
      final button = tester.widget<OutlinedButton>(
        find.byKey(const ValueKey<String>('save-this-look')),
      );
      expect(button.onPressed, isNull);
      expect(
        find.text('Pick a filter or move a slider first — then '
            'this grade can be saved as a look.'),
        findsOneWidget,
      );
      // The cap is printed where the shelf lives.
      expect(
        find.text('Up to 24 looks are kept. When a new one is '
            'saved past that, the oldest is removed.'),
        findsOneWidget,
      );

      // Give the project a grade (scroll back up, tap Vivid).
      await tester.scrollUntilVisible(
        find.text('Vivid'),
        -120,
        scrollable: filtersPanelScrollable(),
      );
      await tester.tap(find.text('Vivid'));
      await tester.pump();
      expect(state.project.filter.preset, VideoFilterPreset.vivid);

      // The button is live now; tapping it opens the name dialog,
      // prefilled with the first suggested name.
      await scrollToSaveButton(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('save-this-look')),
      );
      await pumpFrames(tester);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, 'My Look 1');

      // Save: the dialog closes and the tile is on the shelf.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Save'),
        ),
      );
      await pumpFrames(tester);
      expect(find.text('My Look 1'), findsOneWidget);
      // And the store really holds the look, with the grade.
      final shelf = await LooksStore(kv).load();
      expect(shelf.single.name, 'My Look 1');
      expect(shelf.single.filter.preset, VideoFilterPreset.vivid);
      expect(tester.takeException(), isNull);
    });

    testWidgets('apply flow: a tile tap sets the whole look, one '
        'undo step back', (tester) async {
      // The fake store, pre-seeded with one saved look.
      final kv = MemoryKeyValueStore();
      await LooksStore(kv).addLook('Golden Test', seededRecipe);
      // The state starts neutral.
      final state = seededState();
      await pumpVideoEditor(tester, state: state, kv: kv);
      await openVideoFilters(tester);

      // Scroll the shelf into view and tap the look's tile.
      await tester.scrollUntilVisible(
        find.text('Golden Test'),
        120,
        scrollable: filtersPanelScrollable(),
      );
      await tester.tap(find.text('Golden Test'));
      await tester.pump();

      // The whole recipe is on the project: preset, intensity
      // and the hand adjustment alike.
      expect(state.project.filter.preset, VideoFilterPreset.warm);
      expect(state.project.filter.intensity, 0.5);
      expect(state.project.filter.brightness, 0.2);
      // One undo takes the apply back (it was a single commit).
      state.undo();
      expect(state.project.filter.preset, VideoFilterPreset.none);
      expect(state.project.filter.brightness, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('delete flow: the ✕ asks, Delete removes the tile',
        (tester) async {
      // The fake store, pre-seeded with one saved look.
      final kv = MemoryKeyValueStore();
      await LooksStore(kv).addLook('Drop Me', seededRecipe);
      await pumpVideoEditor(tester, state: seededState(), kv: kv);
      await openVideoFilters(tester);

      // Scroll to the tile and tap its ✕.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('delete-my-look-Drop Me')),
        120,
        scrollable: filtersPanelScrollable(),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('delete-my-look-Drop Me')),
      );
      await pumpFrames(tester);
      // The confirm names what happens (and what does not).
      expect(find.text('Delete this look?'), findsOneWidget);
      expect(
        find.text('“Drop Me” will be removed from My Looks. '
            'Your projects are not changed.'),
        findsOneWidget,
      );
      // Confirm: the tile is gone and the shelf is empty.
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await pumpFrames(tester);
      expect(find.text('Drop Me'), findsNothing);
      expect(await LooksStore(kv).load(), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a look whose LUT file is gone names the gap and '
        'applies the rest', (tester) async {
      // The fake store, pre-seeded with a look whose LUT file
      // does not exist on this machine (or any phone).
      final kv = MemoryKeyValueStore();
      await LooksStore(kv).addLook(
        'Ghost LUT',
        const FilterSettings(
          lutPath: '/no/such/folder/gone.cube',
          lutName: 'gone.cube',
          brightness: 0.15,
        ),
      );
      // The state starts neutral.
      final state = seededState();
      await pumpVideoEditor(tester, state: state, kv: kv);
      await openVideoFilters(tester);

      // Tap the look's tile.
      await tester.scrollUntilVisible(
        find.text('Ghost LUT'),
        120,
        scrollable: filtersPanelScrollable(),
      );
      await tester.tap(find.text('Ghost LUT'));
      await tester.pump();

      // The gap is NAMED, in the exact plain words...
      expect(
        find.text('This look used a LUT file that is not on this '
            'phone any more — the rest of the look was applied.'),
        findsOneWidget,
      );
      // ...the LUT did NOT silently land (and no substitute grade
      // was invented)...
      expect(state.project.filter.hasLut, isFalse);
      expect(state.project.filter.preset, VideoFilterPreset.none);
      // ...and the rest of the look DID apply.
      expect(state.project.filter.brightness, 0.15);
      expect(tester.takeException(), isNull);
    });
  });

  group('photo Filters — My Looks (the same shelf)', () {
    // The fixture photo and its folder, built once for the group.
    late Directory dir;
    late File photoFile;

    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp('mylooks_photo_');
      // The well-known 1x1 transparent PNG: a decodable image is
      // all the preview needs (the photo_editor_test fixture
      // habit — no ffmpeg dependence for these flows).
      photoFile = File('${dir.path}/photo.png');
      await photoFile.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
          'Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
        ),
      );
    });

    tearDownAll(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    // Pumps the photo editor over the given fake store.
    Future<void> pumpPhoto(
      WidgetTester tester,
      MemoryKeyValueStore kv,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PhotoEditorScreen(
            initialEdit: PhotoEdit(
              sourcePath: photoFile.path,
              sourceWidth: 640,
              sourceHeight: 480,
            ),
            keyValueStore: kv,
            previewService: FakePhotoPreviewService(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Opens the photo tool labelled [label] in the tool line.
    Future<void> openPhotoTool(WidgetTester tester, String label) async {
      final labelFinder = find.descendant(
        of: find.byKey(const ValueKey('photo-tool-line')),
        matching: find.text(label),
      );
      await tester.scrollUntilVisible(
        labelFinder,
        60,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('photo-tool-line')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(labelFinder);
      await tester.pumpAndSettle();
    }

    // The photo Filters panel's own scroll view.
    Finder photoFiltersScrollable() {
      return find
          .descendant(
            of: find.byKey(
              const ValueKey('photo-filters-panel-scroll'),
            ),
            matching: find.byType(Scrollable),
          )
          .first;
    }

    testWidgets('save then apply: the shelf saves the photo grade '
        'and a tap brings it back', (tester) async {
      // The fake store the shelf (and the photo save) write into.
      final kv = MemoryKeyValueStore();
      await pumpPhoto(tester, kv);
      await openPhotoTool(tester, 'Filters');

      // Grade the photo (the Vivid preset tile — scrolled into
      // view first: the Fix section leads the panel since
      // wave 18).
      await tester.scrollUntilVisible(
        find.text('Vivid'),
        60,
        scrollable: photoFiltersScrollable(),
      );
      await tester.tap(find.text('Vivid'));
      await tester.pumpAndSettle();
      expect(
        (await PhotoStore(kv).load())!.filter.preset,
        VideoFilterPreset.vivid,
      );

      // Save the look: scroll to the button, tap, keep the
      // suggested name, Save.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('save-this-look')),
        60,
        scrollable: photoFiltersScrollable(),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('save-this-look')),
      );
      await pumpFrames(tester);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, 'My Look 1');
      // The dialog's Save (the screen's own Save button wears the
      // same words — aim inside the dialog).
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Save'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('My Look 1'), findsOneWidget);
      // The shelf holds the photo's grade.
      final shelf = await LooksStore(kv).load();
      expect(shelf.single.filter.preset, VideoFilterPreset.vivid);

      // Clear the grade with the None tile, then tap the saved
      // look: the recipe comes back whole.
      await tester.scrollUntilVisible(
        find.text('None'),
        -60,
        scrollable: photoFiltersScrollable(),
      );
      await tester.tap(find.text('None'));
      await tester.pumpAndSettle();
      expect(
        (await PhotoStore(kv).load())!.filter.preset,
        VideoFilterPreset.none,
      );
      await tester.scrollUntilVisible(
        find.text('My Look 1'),
        60,
        scrollable: photoFiltersScrollable(),
      );
      await tester.tap(find.text('My Look 1'));
      await tester.pumpAndSettle();
      expect(
        (await PhotoStore(kv).load())!.filter.preset,
        VideoFilterPreset.vivid,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('delete flow: the ✕ asks, Delete removes the tile',
        (tester) async {
      // The fake store, pre-seeded with one saved look (saved
      // "from the video editor" — the shelf is one shelf).
      final kv = MemoryKeyValueStore();
      await LooksStore(kv).addLook('Photo Drop', seededRecipe);
      await pumpPhoto(tester, kv);
      await openPhotoTool(tester, 'Filters');

      // Scroll to the tile and tap its ✕.
      await tester.scrollUntilVisible(
        find.byKey(
          const ValueKey<String>('delete-my-look-Photo Drop'),
        ),
        60,
        scrollable: photoFiltersScrollable(),
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('delete-my-look-Photo Drop'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Delete this look?'), findsOneWidget);
      // Confirm: the tile is gone and the shelf is empty.
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Photo Drop'), findsNothing);
      expect(await LooksStore(kv).load(), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a look whose LUT file is gone names the gap here '
        'too', (tester) async {
      // The fake store, pre-seeded with a gone-LUT look.
      final kv = MemoryKeyValueStore();
      await LooksStore(kv).addLook(
        'Photo Ghost',
        const FilterSettings(
          lutPath: '/no/such/folder/gone.cube',
          lutName: 'gone.cube',
          brightness: 0.15,
        ),
      );
      await pumpPhoto(tester, kv);
      await openPhotoTool(tester, 'Filters');

      // Tap the look's tile.
      await tester.scrollUntilVisible(
        find.text('Photo Ghost'),
        60,
        scrollable: photoFiltersScrollable(),
      );
      await tester.tap(find.text('Photo Ghost'));
      await tester.pumpAndSettle();

      // The same plain words name the gap...
      expect(
        find.text('This look used a LUT file that is not on this '
            'phone any more — the rest of the look was applied.'),
        findsOneWidget,
      );
      // ...the LUT did not land, and the rest of the look did.
      final saved = (await PhotoStore(kv).load())!;
      expect(saved.filter.hasLut, isFalse);
      expect(saved.filter.brightness, 0.15);
      expect(tester.takeException(), isNull);
    });
  });

  group('Settings — Our promise', () {
    testWidgets('the row exists and the page shows all six '
        'promises and the closing line', (tester) async {
      // The fake store the settings stores read.
      final kv = MemoryKeyValueStore();
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            accountStore: AccountStore(kv),
            defaultsStore: DefaultsStore(kv),
            projectLibrary: ProjectLibrary(kv),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The About & legal section's new row (scroll it into view:
      // the settings page is one long list).
      await tester.scrollUntilVisible(
        find.text('Our promise'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Our promise'), findsOneWidget);

      // Open the page (fully on screen first, so the tap lands
      // on the row, not on the list's edge).
      await tester.ensureVisible(find.text('Our promise'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Our promise'));
      await tester.pumpAndSettle();
      expect(find.byType(PromiseScreen), findsOneWidget);

      // Every promise, in its exact words (scrolling the page as
      // needed — a promise off-screen is still a promise kept).
      const expectedLines = [
        'No watermark. Ever.',
        'Your videos and photos leave this app clean — nothing '
            'stamped on them, nothing added at the end.',
        'Your files are yours.',
        'Your projects live on your phone, in a plain form you '
            'can keep. Nothing expires, and nothing is locked.',
        'No account stands in front of your tools.',
        'Everything in this app works without signing in — the '
            'tools are never held back behind an account.',
        'No training on your work.',
        'Your videos and photos are never used to train anything.',
        'If this app ever charges, it will charge for services — '
            'never for your tools, your saves, or your exports.',
        'Rules change forwards only.',
        'If the terms ever change, work you already made keeps '
            'the terms it was made under.',
        'This app was made so people can work easily and earn '
            'honestly. That is the whole business plan.',
      ];
      for (final line in expectedLines) {
        await tester.scrollUntilVisible(
          find.text(line),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(line), findsOneWidget, reason: line);
      }
      expect(tester.takeException(), isNull);
    });
  });
}
