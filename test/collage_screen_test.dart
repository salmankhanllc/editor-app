// collage_screen_test.dart — the Collage door's flow, end to
// end over fakes: photos are added through the picker seam
// (several at once, then topped up), removed with their ✕, the
// Grid stays out of reach until 4 photos and says why, removing
// a photo from a grid falls back to Side by side, the gap and
// background choices reach the preview asks, and Save renders
// once and lands the collage in Pictures/Editor through the
// mocked media channel.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/collage.dart';
import 'package:editor/ui/collage_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A real 1×1 PNG, so the thumbnails and the preview decode as
// actual pictures in the test engine.
final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
  '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

// Writes [count] tiny real PNG photos into a fresh temp folder
// and returns their paths.
List<String> makePhotos(Directory dir, int count) {
  // The photos, in order.
  final paths = <String>[];
  for (var i = 0; i < count; i++) {
    // This photo's file.
    final file = File('${dir.path}/photo$i.png')
      ..writeAsBytesSync(_pngBytes);
    paths.add(file.path);
  }
  return paths;
}

// A picker that answers the queued pick lists in order, then
// nothing (a cancelled picker).
class QueuePicker {
  // The pick lists still to answer, in order.
  final List<List<String>> _queue;

  QueuePicker(this._queue);

  // The seam the screen calls.
  Future<List<String>> call() async =>
      _queue.isEmpty ? const [] : _queue.removeAt(0);
}

void main() {
  // The media channel, mocked per test below.
  const channel = MethodChannel('editor/media');

  // Pumps the collage screen over the given seams and lets it
  // settle.
  Future<void> pumpCollage(
    WidgetTester tester, {
    required QueuePicker picker,
    required FakeCollagePreviewService previews,
    required FakeFfmpegRunner runner,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: CollageScreen(
        previewService: previews,
        runner: runner,
        photoPicker: picker.call,
      ),
    ));
    await tester.pumpAndSettle();
  }

  // Scrolls [finder] into view (the screen scrolls under the
  // preview), taps it, and lets the tap's flow settle.
  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 120);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('add, remove, grid gating and save flow', (tester) async {
    // The media channel: records its calls and answers the
    // image save with the Gallery location, like the real side.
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

    // The seams: a picker answering 3 photos, then 2 more; a
    // preview service with a canned picture; a fake runner.
    final scratch = Directory.systemTemp.createTempSync('editor_col_');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final photos = makePhotos(scratch, 5);
    final cannedPreview = File('${scratch.path}/preview.png')
      ..writeAsBytesSync(_pngBytes);
    final picker = QueuePicker([
      photos.sublist(0, 3),
      photos.sublist(3, 5),
    ]);
    final previews = FakeCollagePreviewService(cannedPreview);
    final runner = FakeFfmpegRunner();
    await pumpCollage(tester, picker: picker, previews: previews, runner: runner);

    // Empty: the instruction shows and Save is out of reach.
    expect(find.text('Add at least 2 photos to make a collage.'),
        findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
              find.byKey(const ValueKey('collage-save')))
          .onPressed,
      isNull,
    );

    // Add: the picker answers 3 photos at once.
    await tester.tap(find.byKey(const ValueKey('collage-add-photo')));
    await tester.pumpAndSettle();
    expect(find.text('Photos (3 of 4)'), findsOneWidget);
    expect(find.byKey(const ValueKey('collage-remove-2')), findsOneWidget);
    // The preview was asked for, with the 3 photos.
    expect(previews.asks.last.photoPaths.length, 3);
    // The Grid is out of reach and says why; tapping it changes
    // nothing.
    expect(find.text('Grid needs 4 photos.'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('collage-layout-grid')));
    expect(previews.asks.last.layout, CollageLayout.sideBySide);

    // Remove the first photo: 2 remain.
    await tester.tap(find.byKey(const ValueKey('collage-remove-0')));
    await tester.pumpAndSettle();
    expect(find.text('Photos (2 of 4)'), findsOneWidget);
    expect(previews.asks.last.photoPaths.length, 2);

    // Top up: the picker answers 2 more — but only 2 fit... the
    // collage had room for exactly 2, so both land.
    await tester.tap(find.byKey(const ValueKey('collage-add-photo')));
    await tester.pumpAndSettle();
    expect(find.text('Photos (4 of 4)'), findsOneWidget);
    // The Add tile is gone at 4, and the Grid's line with it.
    expect(find.byKey(const ValueKey('collage-add-photo')), findsNothing);
    expect(find.text('Grid needs 4 photos.'), findsNothing);

    // The Grid is reachable now.
    await tapVisible(tester, find.byKey(const ValueKey('collage-layout-grid')));
    expect(previews.asks.last.layout, CollageLayout.grid);

    // The background choice reaches the preview asks.
    await tapVisible(tester, find.byKey(const ValueKey('collage-bg-black')));
    expect(previews.asks.last.background, CollageBackground.black);

    // Save: one render, then the Gallery save through the
    // channel, with the photo save's exact success wording.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('collage-save')));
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
    expect(
      find.text(
          'Saved to your Gallery — look in the album Pictures/Editor'),
      findsOneWidget,
    );
    // Exactly one render, of the grid on black.
    expect(runner.calls.length, 1);
    expect(runner.calls.single, contains('color=c=0x000000:s=1600x1600'));
    // The Gallery save was asked once, under a dated Editor_
    // .jpg name.
    final saves =
        calls.where((c) => c.method == 'saveImageToGallery').toList();
    expect(saves.length, 1);
    final name = (saves.single.arguments as Map)['name'] as String;
    expect(name, startsWith('Editor_'));
    expect(name, endsWith('.jpg'));
    // The Share button is offered for the saved collage.
    expect(find.byKey(const ValueKey('collage-share')), findsOneWidget);
  });

  testWidgets('removing a photo from a grid falls back to Side by side',
      (tester) async {
    // The seams: a picker answering all 4 photos at once.
    final scratch = Directory.systemTemp.createTempSync('editor_col_');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final photos = makePhotos(scratch, 4);
    final picker = QueuePicker([photos]);
    final previews = FakeCollagePreviewService();
    await pumpCollage(
      tester,
      picker: picker,
      previews: previews,
      runner: FakeFfmpegRunner(),
    );

    // Add the 4 and choose the Grid.
    await tester.tap(find.byKey(const ValueKey('collage-add-photo')));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const ValueKey('collage-layout-grid')));
    expect(previews.asks.last.layout, CollageLayout.grid);

    // Remove one: the layout falls back in the same change, so
    // the screen never sits in a state it cannot render.
    await tester.tap(find.byKey(const ValueKey('collage-remove-1')));
    await tester.pumpAndSettle();
    expect(previews.asks.last.photoPaths.length, 3);
    expect(previews.asks.last.layout, CollageLayout.sideBySide);
  });

  testWidgets('the gap slider reaches the preview asks', (tester) async {
    // The seams: a picker answering 2 photos.
    final scratch = Directory.systemTemp.createTempSync('editor_col_');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final photos = makePhotos(scratch, 2);
    final previews = FakeCollagePreviewService();
    await pumpCollage(
      tester,
      picker: QueuePicker([photos]),
      previews: previews,
      runner: FakeFfmpegRunner(),
    );

    // Add the photos; the default gap is 16.
    await tester.tap(find.byKey(const ValueKey('collage-add-photo')));
    await tester.pumpAndSettle();
    expect(previews.asks.last.gap, 16);
    expect(find.text('16 px'), findsWidgets);

    // Drag the slider: the settings follow, and the preview is
    // asked again with a different gap.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('collage-gap-slider')),
      120,
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('collage-gap-slider')),
      const Offset(80, 0),
    );
    await tester.pumpAndSettle();
    expect(previews.asks.last.gap, isNot(16));
  });
}
