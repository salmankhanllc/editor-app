// photo_edit_file_ui_test.dart — widget tests for wave 38's
// Edit file row in the photo editor: "Save edit as file" writes
// the whole edit through the share service and hands the file
// to the share sheet; "Open an edit file" lays a picked file's
// edit over the CURRENT photo (its path and size stay) with the
// applied line — or the named gap lines for a LUT / double
// exposure the file could not carry, or the one refusal line
// for a foreign file; "Use this edit on another photo" (Replay)
// moves the whole edit onto a new photo, settings untouched.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/double_exposure.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/photo_edit_file.dart';
import 'package:editor/storage/photo_store.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The media channel the share sheet rides on.
const MethodChannel _mediaChannel = MethodChannel('editor/media');

// The edit the screen opens with: a warm look and a title, on
// the fixture photo.
const openingFilter = FilterSettings(
  preset: VideoFilterPreset.warm,
  intensity: 0.5,
);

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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, null);
  });

  // The fixture photos and their folder, built once.
  late Directory dir;
  late File photoFile;
  late File otherPhotoFile;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('editfile_ui_');
    // The well-known 1x1 transparent PNG (the house fixture).
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
      'Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
    );
    photoFile = File('${dir.path}/photo.png');
    await photoFile.writeAsBytes(bytes);
    otherPhotoFile = File('${dir.path}/other.png');
    await otherPhotoFile.writeAsBytes(bytes);
  });

  tearDownAll(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  // Pumps the photo editor with the wave-38 seams in place.
  Future<void> pumpPhoto(
    WidgetTester tester, {
    required MemoryKeyValueStore kv,
    required FakePhotoEditShareService share,
    Future<String?> Function()? photoEditFilePicker,
    Future<String?> Function()? anotherPhotoPicker,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: PhotoEdit(
            sourcePath: photoFile.path,
            sourceWidth: 640,
            sourceHeight: 480,
            filter: openingFilter,
          ),
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          photoEditShareService: share,
          photoEditFilePicker: photoEditFilePicker,
          anotherPhotoPicker: anotherPhotoPicker,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('save: the button writes the edit and opens the '
      'share sheet', (tester) async {
    final kv = MemoryKeyValueStore();
    final share = FakePhotoEditShareService();
    await pumpPhoto(tester, kv: kv, share: share);

    // The row's save button is there from the start.
    final saveButton =
        find.byKey(const ValueKey<String>('save-edit-as-file'));
    expect(saveButton, findsOneWidget);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    // The name dialog opens, prefilled with the default.
    expect(find.text('Save edit as file'), findsWidgets);
    expect(find.text('My Edit'), findsOneWidget);
    // The dialog's Save button (the header's Save pill wears the
    // same words — scope the tap to the dialog).
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.pumpAndSettle();

    // The edit was written under the default name and handed to
    // the share sheet — and the written text is a real edit file
    // carrying the screen's current look.
    expect(share.written, hasLength(1));
    expect(share.written.single.$1, 'My Edit');
    expect(share.written.single.$2.filter.preset, VideoFilterPreset.warm);
    expect(shareCalls, [share.lastWrittenPath]);
    final parsed = parsePhotoEditFile(share.texts[share.lastWrittenPath]!);
    expect(parsed, isNotNull);
    expect(parsed!.edit.filter.preset, VideoFilterPreset.warm);
    expect(tester.takeException(), isNull);
  });

  testWidgets('open: a picked edit file lands on the CURRENT '
      'photo with the applied line', (tester) async {
    final kv = MemoryKeyValueStore();
    final share = FakePhotoEditShareService();
    // The received file: a vivid look and a title, from another
    // phone's photo.
    const sentEdit = PhotoEdit(
      sourcePath: '/sender/photos/theirs.jpg',
      sourceWidth: 2000,
      sourceHeight: 1000,
      filter: FilterSettings(preset: VideoFilterPreset.vivid, tint: 25),
      title: TitleSettings(text: 'Sent Title'),
    );
    share.texts['/picked/sent.editorphoto.json'] =
        buildPhotoEditFileJson('Sent Edit', sentEdit);
    await pumpPhoto(
      tester,
      kv: kv,
      share: share,
      photoEditFilePicker: () async => '/picked/sent.editorphoto.json',
    );

    await tester.tap(find.byKey(const ValueKey<String>('open-edit-file')));
    await tester.pumpAndSettle();

    // The applied line, exactly.
    expect(find.text('Edit applied.'), findsOneWidget);
    // The remembered edit is now the file's edit — on THIS
    // photo, with THIS photo's size: the file's photo facts
    // never landed.
    final saved = await PhotoStore(kv).load();
    expect(saved, isNotNull);
    expect(saved!.sourcePath, photoFile.path);
    expect(saved.sourceWidth, 640);
    expect(saved.sourceHeight, 480);
    expect(saved.filter.preset, VideoFilterPreset.vivid);
    expect(saved.filter.tint, 25);
    expect(saved.title.text, 'Sent Title');
    expect(tester.takeException(), isNull);
  });

  testWidgets('open: a LUT edit names the LUT gap', (tester) async {
    final kv = MemoryKeyValueStore();
    final share = FakePhotoEditShareService();
    // The received file: graded through a LUT on the sender's
    // phone.
    const lutEdit = PhotoEdit(
      sourcePath: '/sender/photos/film.jpg',
      filter: FilterSettings(
        lutPath: '/sender/luts/warm.cube',
        lutName: 'warm.cube',
        intensity: 0.8,
      ),
    );
    share.texts['/picked/lut.editorphoto.json'] =
        buildPhotoEditFileJson('Film Edit', lutEdit);
    await pumpPhoto(
      tester,
      kv: kv,
      share: share,
      photoEditFilePicker: () async => '/picked/lut.editorphoto.json',
    );

    await tester.tap(find.byKey(const ValueKey<String>('open-edit-file')));
    await tester.pumpAndSettle();

    // The LUT line, exactly; the rest of the edit applied.
    expect(find.text(photoEditFileLutNote), findsOneWidget);
    final saved = await PhotoStore(kv).load();
    expect(saved!.filter.hasLut, isFalse);
    expect(saved.filter.intensity, 0.8);
    expect(tester.takeException(), isNull);
  });

  testWidgets('open: an exposure edit names the exposure gap',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final share = FakePhotoEditShareService();
    // The received file: a double exposure on the sender's
    // phone.
    const exposureEdit = PhotoEdit(
      sourcePath: '/sender/photos/base.jpg',
      doubleExposure: DoubleExposureSettings(
        secondPath: '/sender/photos/sky.jpg',
        blendMode: PhotoBlendMode.lighten,
        opacity: 60,
      ),
    );
    share.texts['/picked/exp.editorphoto.json'] =
        buildPhotoEditFileJson('Exposure Edit', exposureEdit);
    await pumpPhoto(
      tester,
      kv: kv,
      share: share,
      photoEditFilePicker: () async => '/picked/exp.editorphoto.json',
    );

    await tester.tap(find.byKey(const ValueKey<String>('open-edit-file')));
    await tester.pumpAndSettle();

    // The exposure line, exactly; the exposure arrived switched
    // off with its mode and strength kept.
    expect(find.text(photoEditFileExposureNote), findsOneWidget);
    final saved = await PhotoStore(kv).load();
    expect(saved!.doubleExposure.secondPath, isNull);
    expect(saved.doubleExposure.blendMode, PhotoBlendMode.lighten);
    expect(saved.doubleExposure.opacity, 60);
    expect(tester.takeException(), isNull);
  });

  testWidgets('open: a foreign file is refused in the one plain '
      'line', (tester) async {
    final kv = MemoryKeyValueStore();
    final share = FakePhotoEditShareService();
    share.texts['/picked/foreign.json'] = '{"hello": "world"}';
    await pumpPhoto(
      tester,
      kv: kv,
      share: share,
      photoEditFilePicker: () async => '/picked/foreign.json',
    );

    await tester.tap(find.byKey(const ValueKey<String>('open-edit-file')));
    await tester.pumpAndSettle();

    // The refusal line, exactly; and the refusal wrote nothing
    // — the remembered edit was never replaced (the screen only
    // saves on a change, and a refusal changes nothing).
    expect(find.text(notAPhotoEditFileMessage), findsOneWidget);
    expect(await PhotoStore(kv).load(), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('replay: the whole edit moves onto another photo',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final share = FakePhotoEditShareService();
    await pumpPhoto(
      tester,
      kv: kv,
      share: share,
      anotherPhotoPicker: () async => otherPhotoFile.path,
    );

    // The flow measures the picked photo by really decoding it
    // (decodePhotoSize) — real IO, so the tap runs inside
    // runAsync with a pump loop until the line lands (the
    // collage tests' pattern for real futures in a widget test).
    await tester.runAsync(() async {
      await tester.tap(
        find.byKey(const ValueKey<String>('use-edit-on-another-photo')),
      );
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find
            .text('Same edit, new photo.')
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    // The line says what happened, the info row names the new
    // photo, and the remembered edit sits on the new photo with
    // every setting kept.
    expect(find.text('Same edit, new photo.'), findsOneWidget);
    expect(find.text('other.png'), findsOneWidget);
    final saved = await PhotoStore(kv).load();
    expect(saved, isNotNull);
    expect(saved!.sourcePath, otherPhotoFile.path);
    expect(saved.filter.preset, VideoFilterPreset.warm);
    expect(saved.filter.intensity, 0.5);
    expect(tester.takeException(), isNull);
  });
}
