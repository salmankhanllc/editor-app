// my_stickers_photo_test.dart — the My Stickers shelf on the
// PHOTO side (wave 39): the photo editor's Sticker panel shows
// the SAME shelf as the video editor's, choosing / adding /
// deleting work the same way over the photo edit, a Save whose
// sticker photo is gone still lands — with the gap named in
// its result line — and a photo EDIT FILE never carries the
// sticker's path (the wave-38 paths-never-travel rule, extended
// to the sticker photo): the writer empties it with a trace
// flag, and the parser drops any path a copied file still
// carries, naming the gap through its flag.
//
// The panel flows run through FakeMyStickersStore and a fake
// picker seam; the Save flow through FakeFfmpegRunner and a
// mocked "editor/media" channel (the photo editor test's
// pattern); the edit-file tests are pure writer/parser calls.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/storage/photo_edit_file.dart';
import 'package:editor/storage/photo_store.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The channel the Save flow talks to (name matches
// media_saver.dart and MainActivity.kt).
const MethodChannel _channel = MethodChannel('editor/media');

void main() {
  // A test binding is required to talk to the mock binary messenger.
  TestWidgetsFlutterBinding.ensureInitialized();

  // Where mock handlers are registered (and cleared after each test).
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    // Remove the mock so no handler leaks into the next test.
    messenger.setMockMethodCallHandler(_channel, null);
  });

  // The fixture photo's folder and file: the well-known 1x1
  // transparent PNG — a decodable image is all the preview and
  // the size maths need (the photo editor test's fixture).
  late Directory dir;
  late File photoFile;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('my_stkr_photo_');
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

  // The photo edit the screen tests open with: the fixture
  // photo, with its size stated (so nothing probes the file).
  PhotoEdit fixtureEdit({StickerSettings? sticker}) => PhotoEdit(
        sourcePath: photoFile.path,
        sourceWidth: 64,
        sourceHeight: 48,
        sticker: sticker ?? const StickerSettings(),
      );

  // Opens the tool labelled [label] in the photo tool line (the
  // photo editor test's helper, mirrored).
  Future<void> openTool(WidgetTester tester, String label) async {
    final toolLabel = find.descendant(
      of: find.byKey(const ValueKey('photo-tool-line')),
      matching: find.text(label),
    );
    await tester.scrollUntilVisible(
      toolLabel,
      60,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('photo-tool-line')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(toolLabel);
    await tester.pumpAndSettle();
  }

  // The photo Sticker panel's own scroll view, via its key.
  Finder stickerPanelScrollable() {
    return find
        .descendant(
          of: find.byKey(
              const ValueKey<String>('photo-sticker-panel-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
  }

  // One shelf path the fake store is seeded with.
  const catPath = '/stickers/sticker_9_cat.png';

  // Pumps the photo editor with the fake shelf (seeded with the
  // cat) and a fake picker answering a dog photo, then opens
  // the Sticker panel and scrolls the shelf into view. The
  // remembered edit is read back through the real PhotoStore
  // seam — the screen's commits land in the handed-in store.
  Future<(MemoryKeyValueStore, FakeMyStickersStore)> pumpPanel(
    WidgetTester tester,
  ) async {
    final kv = MemoryKeyValueStore();
    final store = FakeMyStickersStore([catPath]);
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit(),
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
          myStickersStore: store,
          stickerImagePicker: () async =>
              (path: '/picked/dog.png', name: 'dog.png'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTool(tester, 'Sticker');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('photo-my-stickers-shelf')),
      120,
      scrollable: stickerPanelScrollable(),
    );
    await tester.pumpAndSettle();
    return (kv, store);
  }

  testWidgets('photo panel: choose, add and delete over the '
      'same shelf', (tester) async {
    final (kv, store) = await pumpPanel(tester);

    // The seeded thumbnail stands in the photo panel too.
    expect(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
      findsOneWidget,
    );

    // A tap chooses it as the photo's sticker — read back from
    // the remembered edit the screen commits.
    await tester.tap(
      find.byKey(const ValueKey<String>('my-sticker-$catPath')),
    );
    await tester.pumpAndSettle();
    var saved = await PhotoStore(kv).load();
    expect(saved, isNotNull);
    expect(saved!.sticker.imagePath, catPath);
    expect(saved.sticker.emoji, '');
    expect(saved.sticker.badge, isNull);

    // Add: the pick is copied and chosen in the same step.
    await tester.tap(
      find.byKey(const ValueKey<String>('photo-my-sticker-add')),
    );
    await tester.pumpAndSettle();
    expect(store.imports, [('/picked/dog.png', 'dog.png')]);
    saved = await PhotoStore(kv).load();
    expect(saved!.sticker.imagePath, '/stickers/sticker_1_dog.png');

    // Delete the chosen dog: the edit clears in the same step.
    await tester.tap(
      find.byKey(const ValueKey<String>(
          'my-sticker-delete-/stickers/sticker_1_dog.png')),
    );
    await tester.pumpAndSettle();
    expect(store.removals, ['/stickers/sticker_1_dog.png']);
    saved = await PhotoStore(kv).load();
    expect(saved!.sticker.imagePath, '');
    expect(saved.sticker.hasSticker, isFalse);
  });

  testWidgets('photo Save with a GONE sticker photo still lands '
      'and names the gap', (tester) async {
    // The media channel, mocked: the save succeeds.
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      if (call.method == 'saveImageToGallery') {
        return 'Pictures/Editor/Editor_20261130_120000.jpg';
      }
      return null;
    });

    final runner = FakeFfmpegRunner();
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit(
            sticker: const StickerSettings(
              imagePath: '/stickers/gone_photo.png',
            ),
          ),
          keyValueStore: MemoryKeyValueStore(),
          previewService: FakePhotoPreviewService(),
          runner: runner,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Save and let the real async flow run to its end (the
    // photo editor test's runAsync polling pattern).
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('photo-save')));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find
            .textContaining('sticker photo could not be found')
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    // The render ran, the photo reached the Gallery, no sticker
    // PNG was fed to the command, and the result line names the
    // gap in the photo wording.
    expect(runner.calls, hasLength(1));
    expect(
      runner.calls.single
          .where((a) => a.endsWith('editor_photo_sticker_full.png')),
      isEmpty,
    );
    expect(
      calls.where((c) => c.method == 'saveImageToGallery'),
      hasLength(1),
    );
    expect(
      find.text('Saved to your Gallery — look in the album '
          'Pictures/Editor\n'
          'The sticker photo could not be found, so the photo '
          'was made without it.'),
      findsOneWidget,
    );
  });

  group('photo edit files: the sticker path never travels', () {
    // An edit whose sticker is a photo on the sender's phone.
    PhotoEdit editWithPhotoSticker() => PhotoEdit(
          sourcePath: '/sender/photo.jpg',
          sourceWidth: 640,
          sourceHeight: 480,
          sticker: const StickerSettings(
            imagePath: '/data/app/stickers/sticker_1_cat.png',
          ),
        );

    test('the writer empties the path and leaves the trace flag',
        () {
      final text = buildPhotoEditFileJson('My Edit', editWithPhotoSticker());
      // The sender's sticker path appears NOWHERE in the file.
      expect(text, isNot(contains('sticker_1_cat.png')));
      final parsed = parsePhotoEditFile(text);
      expect(parsed, isNotNull);
      // The gap is flagged, the sticker arrives with no photo,
      // and the rest of the edit is untouched.
      expect(parsed!.hadStickerPhoto, isTrue);
      expect(parsed.edit.sticker.imagePath, '');
      expect(parsed.edit.sticker.hasSticker, isFalse);
    });

    test('a copied file still carrying a path never keeps it', () {
      // A hand-copied file whose sticker map names a sender
      // path outright (no trace flag): the parser drops it.
      final edit = editWithPhotoSticker();
      final doc = jsonDecode(buildPhotoEditFileJson('X', edit)) as Map;
      // Rebuild the payload as a raw sender save would carry it:
      // the full edit map, sticker path and all.
      doc['edit'] = edit.toJson()
        ..remove('sourcePath')
        ..['sourceWidth'] = 0
        ..['sourceHeight'] = 0;
      final parsed = parsePhotoEditFile(jsonEncode(doc));
      expect(parsed, isNotNull);
      expect(parsed!.hadStickerPhoto, isTrue);
      expect(parsed.edit.sticker.imagePath, '');
    });

    test('an emoji-sticker edit file reports no sticker gap', () {
      final edit = PhotoEdit(
        sourcePath: '/sender/photo.jpg',
        sourceWidth: 640,
        sourceHeight: 480,
        sticker: const StickerSettings(emoji: '🔥'),
      );
      final parsed =
          parsePhotoEditFile(buildPhotoEditFileJson('My Edit', edit));
      expect(parsed, isNotNull);
      expect(parsed!.hadStickerPhoto, isFalse);
      expect(parsed.edit.sticker.emoji, '🔥');
    });
  });
}

