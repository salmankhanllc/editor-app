// look_sharing_ui_test.dart — widget tests for wave 35's look
// sharing in BOTH Filters panels (the shelves are one shelf, so
// both wear the same words): each tile's share button writes the
// look out through the share service and hands the file to the
// share sheet; "Bring in a look" lands a picked look file on the
// shelf with the saved line, names the gap for a LUT look, and
// refuses a foreign file with the one plain line.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/look_file.dart';
import 'package:editor/storage/looks_store.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The media channel the share sheet rides on.
const MethodChannel _mediaChannel = MethodChannel('editor/media');

// A recipe the seeded shelf look carries.
const seededRecipe = FilterSettings(
  preset: VideoFilterPreset.warm,
  intensity: 0.5,
  brightness: 0.2,
);

// The look the bring-in tests "receive" from another phone.
const sentLook = SavedLook(
  name: 'Sent Look',
  filter: FilterSettings(
    preset: VideoFilterPreset.vivid,
    character: 0.3,
    tint: 25,
  ),
);

// ---- shared helpers (the my_looks_test.dart habits) -------------

// Pumps a fixed stretch of frames instead of pumpAndSettle: the
// video editor's preview spinner schedules frames forever, so
// "settle" never comes on that screen.
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// Builds an editor state holding one 10-second clip, so panel
// tests open the screen with a clip already selected.
EditorState seededState() {
  final state = EditorState();
  final clip = state.makeClip(
    sourcePath: '/tmp/test_clip.mp4',
    fileName: 'test_clip.mp4',
    sourceDuration: const Duration(seconds: 10),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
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

// Opens the video Filters panel from the tool line.
Future<void> openVideoFilters(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    toolLabel('Filters'),
    120,
    scrollable: find.descendant(
      of: find.byKey(const ValueKey<String>('tool-line')),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.ensureVisible(toolLabel('Filters'));
  await tester.pump();
  await tester.tap(toolLabel('Filters'));
  await tester.pump();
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

// Scrolls the video Filters panel until [finder] is on screen.
Future<void> scrollPanelTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    120,
    scrollable: filtersPanelScrollable(),
  );
  await tester.pump();
}

void main() {
  // The share calls the media channel received, per test.
  final shareCalls = <String>[];

  setUp(() {
    shareCalls.clear();
    // The media channel: record shareFile, answer success.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, (call) async {
      if (call.method == 'shareFile') {
        shareCalls.add((call.arguments as Map)['path'] as String);
      }
      return null;
    });
  });

  tearDown(() {
    // Unmock the channel again.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, null);
  });

  group('video Filters — look sharing', () {
    // Pumps the video editor with the sharing seams in place.
    Future<void> pumpVideo(
      WidgetTester tester, {
      required MemoryKeyValueStore kv,
      required FakeLookShareService share,
      Future<String?> Function()? lookFilePicker,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: seededState(),
            keyValueStore: kv,
            thumbnailService: FakeThumbnailService(),
            filterPreviewService: FakeFilterPreviewService(),
            lookShareService: share,
            lookFilePicker: lookFilePicker,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('share: the tile button writes the look and '
        'opens the share sheet', (tester) async {
      // A shelf holding one look, and the fake share service.
      final kv = MemoryKeyValueStore();
      await LooksStore(kv).addLook('Shelf Look', seededRecipe);
      final share = FakeLookShareService();
      await pumpVideo(tester, kv: kv, share: share);
      await openVideoFilters(tester);
      await pumpFrames(tester);

      // The tile wears a share button named for its look.
      final shareButton =
          find.byKey(const ValueKey<String>('share-my-look-Shelf Look'));
      await scrollPanelTo(tester, shareButton);
      expect(shareButton, findsOneWidget);

      // Tap it: the look is written and the written file is what
      // the share sheet is handed.
      await tester.tap(shareButton);
      await pumpFrames(tester);
      expect(share.written, hasLength(1));
      expect(share.written.single.name, 'Shelf Look');
      expect(shareCalls, [share.lastWrittenPath]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('bring in: a picked look file lands on the shelf '
        'with the saved line', (tester) async {
      // An empty shelf; the picker answers a planted look file.
      final kv = MemoryKeyValueStore();
      final share = FakeLookShareService();
      share.texts['/picked/sent.editorlook.json'] =
          buildLookFileJson(sentLook);
      await pumpVideo(
        tester,
        kv: kv,
        share: share,
        lookFilePicker: () async => '/picked/sent.editorlook.json',
      );
      await openVideoFilters(tester);
      await pumpFrames(tester);

      // The button is there even on an empty shelf.
      final bringIn =
          find.byKey(const ValueKey<String>('bring-in-a-look'));
      await scrollPanelTo(tester, bringIn);
      await tester.tap(bringIn);
      await pumpFrames(tester);

      // The look is on the shelf (tile + store) and the result
      // line says so, in the saved line's exact words.
      expect(find.text('Sent Look'), findsOneWidget);
      expect(
        find.text('Saved the look “Sent Look”.'),
        findsOneWidget,
      );
      final shelf = await LooksStore(kv).load();
      expect(shelf.single.name, 'Sent Look');
      expect(
        jsonEncode(shelf.single.filter.toJson()),
        jsonEncode(sentLook.filter.toJson()),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('bring in: a LUT look names the gap it left '
        'behind', (tester) async {
      // The received file grades through a LUT (name recorded,
      // path emptied by the writer, as a real send would be).
      const lutLook = SavedLook(
        name: 'Filmy',
        filter: FilterSettings(
          lutPath: '/sender/luts/filmy.cube',
          lutName: 'filmy.cube',
          intensity: 0.7,
        ),
      );
      final kv = MemoryKeyValueStore();
      final share = FakeLookShareService();
      share.texts['/picked/filmy.editorlook.json'] =
          buildLookFileJson(lutLook);
      await pumpVideo(
        tester,
        kv: kv,
        share: share,
        lookFilePicker: () async => '/picked/filmy.editorlook.json',
      );
      await openVideoFilters(tester);
      await pumpFrames(tester);

      final bringIn =
          find.byKey(const ValueKey<String>('bring-in-a-look'));
      await scrollPanelTo(tester, bringIn);
      await tester.tap(bringIn);
      await pumpFrames(tester);

      // The result line is the LUT line, and the saved look
      // carries no LUT — the rest of it landed.
      expect(find.text(lookFileLutNote), findsOneWidget);
      final shelf = await LooksStore(kv).load();
      expect(shelf.single.name, 'Filmy');
      expect(shelf.single.filter.hasLut, isFalse);
      expect(shelf.single.filter.intensity, 0.7);
      expect(tester.takeException(), isNull);
    });

    testWidgets('bring in: a foreign file is refused in the one '
        'plain line', (tester) async {
      // The picker answers a file that is not an Editor look.
      final kv = MemoryKeyValueStore();
      final share = FakeLookShareService();
      share.texts['/picked/nope.json'] =
          '{"app":"OtherApp","kind":"look","version":1}';
      await pumpVideo(
        tester,
        kv: kv,
        share: share,
        lookFilePicker: () async => '/picked/nope.json',
      );
      await openVideoFilters(tester);
      await pumpFrames(tester);

      final bringIn =
          find.byKey(const ValueKey<String>('bring-in-a-look'));
      await scrollPanelTo(tester, bringIn);
      await tester.tap(bringIn);
      await pumpFrames(tester);

      // The refusal line, exactly; the shelf stays empty.
      expect(find.text(notALookFileMessage), findsOneWidget);
      expect(await LooksStore(kv).load(), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('photo Filters — look sharing (the same shelf)', () {
    // The fixture photo and its folder, built once for the group.
    late Directory dir;
    late File photoFile;

    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp('lookshare_photo_');
      // The well-known 1x1 transparent PNG (the my_looks_test
      // fixture habit).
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

    // Pumps the photo editor with the sharing seams in place.
    Future<void> pumpPhoto(
      WidgetTester tester, {
      required MemoryKeyValueStore kv,
      required FakeLookShareService share,
      Future<String?> Function()? lookFilePicker,
    }) async {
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
            lookShareService: share,
            lookFilePicker: lookFilePicker,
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

    testWidgets('share: the tile button writes the look and '
        'opens the share sheet', (tester) async {
      // A shelf holding one look, and the fake share service.
      final kv = MemoryKeyValueStore();
      await LooksStore(kv).addLook('Shelf Look', seededRecipe);
      final share = FakeLookShareService();
      await pumpPhoto(tester, kv: kv, share: share);
      await openPhotoTool(tester, 'Filters');

      // The tile wears a share button named for its look.
      final shareButton =
          find.byKey(const ValueKey<String>('share-my-look-Shelf Look'));
      await tester.scrollUntilVisible(
        shareButton,
        120,
        scrollable: photoFiltersScrollable(),
      );
      await tester.pump();
      expect(shareButton, findsOneWidget);

      // Tap it: the look is written and handed to the sheet.
      await tester.tap(shareButton);
      await pumpFrames(tester);
      expect(share.written, hasLength(1));
      expect(share.written.single.name, 'Shelf Look');
      expect(shareCalls, [share.lastWrittenPath]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('bring in: a picked look file lands on the shelf '
        'with the saved line', (tester) async {
      // An empty shelf; the picker answers a planted look file.
      final kv = MemoryKeyValueStore();
      final share = FakeLookShareService();
      share.texts['/picked/sent.editorlook.json'] =
          buildLookFileJson(sentLook);
      await pumpPhoto(
        tester,
        kv: kv,
        share: share,
        lookFilePicker: () async => '/picked/sent.editorlook.json',
      );
      await openPhotoTool(tester, 'Filters');

      final bringIn =
          find.byKey(const ValueKey<String>('bring-in-a-look'));
      await tester.scrollUntilVisible(
        bringIn,
        120,
        scrollable: photoFiltersScrollable(),
      );
      await tester.pump();
      await tester.tap(bringIn);
      await pumpFrames(tester);

      // The look is on the shelf and the line says so.
      expect(find.text('Sent Look'), findsOneWidget);
      expect(
        find.text('Saved the look “Sent Look”.'),
        findsOneWidget,
      );
      final shelf = await LooksStore(kv).load();
      expect(shelf.single.name, 'Sent Look');
      expect(tester.takeException(), isNull);
    });

    testWidgets('bring in: a foreign file is refused in the one '
        'plain line', (tester) async {
      // The picker answers a file that is not an Editor look.
      final kv = MemoryKeyValueStore();
      final share = FakeLookShareService();
      share.texts['/picked/nope.json'] = 'not a look file at all';
      await pumpPhoto(
        tester,
        kv: kv,
        share: share,
        lookFilePicker: () async => '/picked/nope.json',
      );
      await openPhotoTool(tester, 'Filters');

      final bringIn =
          find.byKey(const ValueKey<String>('bring-in-a-look'));
      await tester.scrollUntilVisible(
        bringIn,
        120,
        scrollable: photoFiltersScrollable(),
      );
      await tester.pump();
      await tester.tap(bringIn);
      await pumpFrames(tester);

      // The refusal line, exactly; the shelf stays empty.
      expect(find.text(notALookFileMessage), findsOneWidget);
      expect(await LooksStore(kv).load(), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
