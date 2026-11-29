// photo_editor_test.dart — widget tests for the photo editor:
// the Edit Photo card on Home opens the photo editor (resuming a
// remembered edit), the photo screen's tools and panels render,
// small phones (320x568, 360x640) lay every panel out without an
// overflow, and the Save flow — through the fake runner and a
// mocked media channel — lands on the exact Gallery wording and
// offers Share.
//
// Real ffmpeg is used ONLY to generate the fixture photo in
// setUpAll (the same tools the smoke tests use); everything the
// tests exercise is faked or mocked.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/photo_edit.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/storage/photo_store.dart';
import 'package:editor/ui/app_shell.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // The fixture photo and its folder, built once for the file.
  late Directory dir;
  late File photoFile;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('photo_widget_');
    // A real 64x48 JPEG from ffmpeg's test pattern when ffmpeg is
    // here; otherwise the well-known 1x1 transparent PNG bytes —
    // either way the file is a decodable image, which is all the
    // preview needs.
    final jpg = File('${dir.path}/photo.jpg');
    final gen = await Process.run('/usr/bin/ffmpeg', [
      '-y',
      '-f', 'lavfi', '-i', 'testsrc2=duration=1:size=64x48:rate=1',
      '-frames:v', '1',
      '-q:v', '2',
      jpg.path,
    ]).catchError((_) => ProcessResult(0, 1, '', ''));
    if (gen.exitCode == 0 && await jpg.exists()) {
      photoFile = jpg;
    } else {
      photoFile = File('${dir.path}/photo.png');
      await photoFile.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
          'Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
        ),
      );
    }
  });

  tearDownAll(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  // The photo edit the screen tests open with: the fixture photo,
  // with its size stated (so nothing has to probe the file).
  PhotoEdit fixtureEdit() => PhotoEdit(
        sourcePath: photoFile.path,
        sourceWidth: 640,
        sourceHeight: 480,
      );

  // Pumps the photo editor screen directly, with fakes everywhere.
  Future<void> pumpPhotoScreen(
    WidgetTester tester, {
    Size? surfaceSize,
    FakeFfmpegRunner? runner,
  }) async {
    if (surfaceSize != null) {
      tester.view.physicalSize = surfaceSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit(),
          keyValueStore: MemoryKeyValueStore(),
          previewService: FakePhotoPreviewService(),
          runner: runner,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Opens the tool labelled [label] in the photo tool line. The
  // label is looked up INSIDE the tool line only: panels carry
  // some of the same words (the Text panel has its own "Size"
  // row), and a bare text search would match both.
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

  testWidgets('Home Edit Photo card opens the photo editor', (tester) async {
    // A remembered photo edit, seeded through the real store —
    // the card must resume it (the picker's fresh-photo path is
    // the platform picker's own, not exercised here).
    final kv = MemoryKeyValueStore();
    await PhotoStore(kv).save(fixtureEdit());

    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          keyValueStore: kv,
          autoSaveSwitch: AutoSaveSwitch(true),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          photoPreviewService: FakePhotoPreviewService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The card is there with its plain words...
    expect(find.byKey(const ValueKey('home-edit-photo')), findsOneWidget);
    expect(find.text('Edit Photo'), findsWidgets);
    // ...and tapping it opens the photo editor screen.
    await tester.tap(find.byKey(const ValueKey('home-edit-photo')));
    await tester.pumpAndSettle();
    expect(find.byType(PhotoEditorScreen), findsOneWidget);
    // Its own furniture: the Save button and the five tools.
    expect(find.byKey(const ValueKey('photo-save')), findsOneWidget);
    expect(find.text('Filters'), findsOneWidget);
    expect(find.text('Turn'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('photo tools and panels render their contents',
      (tester) async {
    await pumpPhotoScreen(tester);

    // Filters: the preset grid on tiles + the sliders' words.
    await openTool(tester, 'Filters');
    expect(find.text('None'), findsOneWidget);
    expect(find.text('Vivid'), findsOneWidget);
    expect(find.text('Golden Hour'), findsOneWidget);
    expect(find.text('Brightness'), findsOneWidget);
    expect(find.text('Warmth'), findsOneWidget);
    expect(find.text('Reset sliders'), findsOneWidget);

    // Text: the field and the choice rows (the segments label
    // themselves, exactly like the video Text panel), no timing.
    await openTool(tester, 'Text');
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Top'), findsOneWidget);
    expect(find.text('Light Blue'), findsOneWidget);
    expect(find.text('Outline'), findsOneWidget);
    expect(find.text('Start'), findsNothing);

    // Sticker: emoji and the graphic badges.
    await openTool(tester, 'Sticker');
    expect(find.text('❤️'), findsOneWidget);
    expect(find.text('🔥'), findsOneWidget);
    expect(find.text('SUBSCRIBE'), findsOneWidget);
    expect(find.text('● REC'), findsOneWidget);

    // Size: the canvas choices + the plain crop line + the
    // finished size line.
    await openTool(tester, 'Size');
    expect(find.text('Original'), findsOneWidget);
    expect(find.text('1:1'), findsOneWidget);
    expect(find.text('4:5'), findsOneWidget);
    expect(
      find.text('The photo is cropped in the middle to fit the '
          'shape. “Original” keeps the photo’s own shape.'),
      findsOneWidget,
    );
    expect(find.text('Saved photo: 640 × 480'), findsOneWidget);

    // Turn: the three controls and the plain state line.
    await openTool(tester, 'Turn');
    expect(find.text('Left'), findsOneWidget);
    expect(find.text('Right'), findsOneWidget);
    expect(find.text('Flip'), findsOneWidget);
    expect(
      find.text('The photo is the way it was taken.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning updates the state line and the saved size',
      (tester) async {
    await pumpPhotoScreen(tester);
    // Turn right once: the state line says so...
    await openTool(tester, 'Turn');
    await tester.tap(find.text('Right'));
    await tester.pumpAndSettle();
    expect(
      find.text('The photo is turned 90° right.'),
      findsOneWidget,
    );
    // ...and the Size panel's finished size swaps with the turn
    // (640x480 standing becomes 480x640).
    await openTool(tester, 'Size');
    expect(find.text('Saved photo: 480 × 640'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(320, 568), Size(360, 640)]) {
    testWidgets('photo panels fit a ${size.width.toInt()}x'
        '${size.height.toInt()} screen', (tester) async {
      await pumpPhotoScreen(tester, surfaceSize: size);
      // Every panel opens clean on the small screen.
      for (final label in ['Filters', 'Text', 'Sticker', 'Size', 'Turn']) {
        await openTool(tester, label);
        expect(
          tester.takeException(),
          isNull,
          reason: 'the $label panel overflowed at $size',
        );
      }
    });
  }

  testWidgets('Save flow lands the photo in Pictures/Editor',
      (tester) async {
    // The media channel, mocked: records its calls and answers
    // the save with the Gallery location, like the real side.
    const channel = MethodChannel('editor/media');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'saveImageToGallery') {
        return 'Pictures/Editor/Editor_20261129_120000.jpg';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final runner = FakeFfmpegRunner();
    await pumpPhotoScreen(tester, runner: runner);

    // Tap Save and let the REAL async flow (file write + channel)
    // run to its end: runAsync steps out of the fake-async zone
    // while polling for the success text.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('photo-save')));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find
            .text('Saved to your Gallery — look in the album '
                'Pictures/Editor')
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    // The exact success wording, the Share button, and the calls:
    // the export ran once, the Gallery save was asked for, and no
    // video method was touched.
    expect(
      find.text('Saved to your Gallery — look in the album '
          'Pictures/Editor'),
      findsOneWidget,
    );
    expect(runner.calls, hasLength(1));
    expect(
      calls.where((c) => c.method == 'saveImageToGallery'),
      hasLength(1),
    );
    expect(calls.where((c) => c.method == 'saveVideoToGallery'), isEmpty);

    // Share offers the same photo through the share method.
    await tester.tap(find.text('Share photo'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'shareImage'), hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
