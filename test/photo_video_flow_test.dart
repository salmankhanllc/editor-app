// photo_video_flow_test.dart — the Photo to Video door's flow
// through the real shell, over fakes: Home's card → the
// choices sheet (its small print, the length and movement
// chips) → Make video → the fake renderer is asked for exactly
// those choices → a project named from the photo, holding the
// one rendered clip on the bucketed canvas, exists in the
// library — and the editor is open on it.
//
// The flow does real disk work (the photo's size is decoded
// from the real file; the fake renderer writes a real file),
// so it is driven with runAsync polling: tap, then pump in
// real time until the flow's result is on screen (the package
// UI test's pattern).

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/photo_video_builder.dart';
import 'package:editor/main.dart';
import 'package:editor/models/project.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A real 1×1 PNG, so the picked photo decodes in the test
// engine (its size is read by the door's flow).
final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
  '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

// Steps out of the fake-async zone (runAsync) and pumps while
// polling until [condition] holds — the package UI test's
// pattern, for flows that do real disk work.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int tries = 160,
}) async {
  // Poll inside runAsync, where real futures can complete.
  await tester.runAsync(() async {
    for (var i = 0; i < tries; i++) {
      // Let the tree paint whatever the flow produced so far.
      await tester.pump(const Duration(milliseconds: 50));
      if (condition()) return;
      // A real breath for the disk work to run in.
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });
  // One last plain pump for the final state.
  await tester.pump();
}

// True when [finder] currently matches anything.
bool found(Finder finder) => finder.evaluate().isNotEmpty;

// Opens the Photo to Video door and waits for its sheet.
// (Since wave 46 the first-video card stands above the
// doors on an empty library, so the door is scrolled into
// view before the tap — the shell tests' habit.)
Future<void> openPhotoToVideoDoor(WidgetTester tester) async {
  // Scroll the door into view, then tap it.
  await tester.ensureVisible(
    find.byKey(const ValueKey('home-photo-to-video')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('home-photo-to-video')));
  // The sheet arrives after the photo's size is decoded
  // from the real file — real disk work, so poll for it.
  await pumpUntil(
    tester,
    () => found(find.byKey(const ValueKey('photo-video-make'))),
  );
}

void main() {
  testWidgets('sheet choices create a one-clip project and open the editor',
      (tester) async {
    // A scratch folder: the photo, and the fake renders' home.
    final dir = Directory.systemTemp.createTempSync('editor_pvflow_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // The picked photo: a real PNG named like a camera photo.
    final photo = File('${dir.path}/IMG_2041.png')
      ..writeAsBytesSync(_pngBytes);
    // The seams: the fake renderer and the picker answering
    // the photo.
    final service = FakePhotoToVideoService(dir);
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(EditorApp(
      keyValueStore: kv,
      thumbnailService: FakeThumbnailService(),
      filterPreviewService: FakeFilterPreviewService(),
      photoVideoService: service,
      photoVideoPicker: () async => photo.path,
    ));
    await tester.pumpAndSettle();

    // Home shows both new doors.
    expect(find.byKey(const ValueKey('home-make-collage')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-photo-to-video')), findsOneWidget);

    // Open the door: the sheet arrives (the photo's size is
    // decoded from the real file first — real disk work, so
    // the helper polls for the sheet).
    await openPhotoToVideoDoor(tester);
    // The sheet names the photo and carries its small print.
    expect(find.text('IMG_2041'), findsOneWidget);
    expect(
      find.text('Makes a new project with this photo as a video clip. '
          'Add music and titles in the editor.'),
      findsOneWidget,
    );

    // Choose 10 seconds and Slow Zoom, then Make video. (The
    // sheet's content is a touch taller than the sheet on this
    // short test surface, so each control is scrolled into
    // view first — the same scroll a thumb would do.)
    await tester
        .ensureVisible(find.byKey(const ValueKey('photo-video-length-10')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('photo-video-length-10')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
        find.byKey(const ValueKey('photo-video-movement-slowZoom')));
    await tester.pumpAndSettle();
    await tester.tap(
        find.byKey(const ValueKey('photo-video-movement-slowZoom')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('photo-video-make')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('photo-video-make')));
    // The editor opens on the new project (the render and the
    // library write are real disk work — poll for the editor).
    await pumpUntil(tester, () => found(find.byType(HomeScreen)));
    expect(find.byType(HomeScreen), findsOneWidget);

    // The renderer was asked for exactly the sheet's choices
    // on the picked photo.
    expect(service.asks.length, 1);
    expect(service.asks.single.$1, photo.path);
    expect(service.asks.single.$2, const Duration(seconds: 10));
    expect(service.asks.single.$3, PhotoVideoMovement.slowZoom);

    // The library holds the new project, named from the photo,
    // with the one rendered clip on the bucketed canvas.
    final library = ProjectLibrary(kv);
    final summaries = await library.list();
    expect(summaries.length, 1);
    expect(summaries.single.name, 'IMG_2041');
    final project = await library.load(summaries.single.id);
    expect(project, isNotNull);
    expect(project!.canvas, CanvasPreset.portrait916);
    expect(project.clips.length, 1);
    // The clip IS the rendered file, at its probed facts.
    final clip = project.clips.single;
    expect(clip.sourcePath, '${dir.path}/IMG_2041_fake.mp4');
    expect(clip.fileName, 'IMG_2041_fake.mp4');
    expect(clip.sourceDuration, const Duration(seconds: 10));
    expect(clip.sourceWidth, 1080);
    expect(clip.sourceHeight, 1920);
    expect(clip.hasAudio, isTrue);
  });

  testWidgets('the sheet offers the Camera move words — all seven moves',
      (tester) async {
    // A scratch folder and the picked photo.
    final dir = Directory.systemTemp.createTempSync('editor_pvflow_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photo = File('${dir.path}/IMG_7.png')..writeAsBytesSync(_pngBytes);
    // The seams.
    final service = FakePhotoToVideoService(dir);
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(EditorApp(
      keyValueStore: kv,
      thumbnailService: FakeThumbnailService(),
      filterPreviewService: FakeFilterPreviewService(),
      photoVideoService: service,
      photoVideoPicker: () async => photo.path,
    ));
    await tester.pumpAndSettle();

    // Open the door and wait for the sheet.
    await openPhotoToVideoDoor(tester);

    // The section speaks the wave-45 words: the "Camera move"
    // heading and one chip per move, each carrying its exact
    // label (the chips live in the sheet's scroll view, so
    // each is scrolled into view before it is read — the
    // first test's habit).
    expect(find.text('Camera move'), findsOneWidget);
    const words = {
      'still': 'Still',
      'slowZoom': 'Zoom in',
      'zoomOut': 'Zoom out',
      'panLeft': 'Pan left',
      'panRight': 'Pan right',
      'panUp': 'Pan up',
      'panDown': 'Pan down',
    };
    for (final entry in words.entries) {
      final chip =
          find.byKey(ValueKey('photo-video-movement-${entry.key}'));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      expect(chip, findsOneWidget);
      expect(
        find.descendant(of: chip, matching: find.text(entry.value)),
        findsOneWidget,
      );
    }

    // Picking a pan asks the renderer for exactly that move.
    await tester.tap(
        find.byKey(const ValueKey('photo-video-movement-panRight')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('photo-video-make')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('photo-video-make')));
    await pumpUntil(tester, () => found(find.byType(HomeScreen)));
    expect(service.asks.single.$3, PhotoVideoMovement.panRight);
  });

  testWidgets('backing out of the sheet makes nothing', (tester) async {
    // A scratch folder and the picked photo.
    final dir = Directory.systemTemp.createTempSync('editor_pvflow_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photo = File('${dir.path}/IMG_9.png')..writeAsBytesSync(_pngBytes);
    // The seams.
    final service = FakePhotoToVideoService(dir);
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(EditorApp(
      keyValueStore: kv,
      thumbnailService: FakeThumbnailService(),
      filterPreviewService: FakeFilterPreviewService(),
      photoVideoService: service,
      photoVideoPicker: () async => photo.path,
    ));
    await tester.pumpAndSettle();

    // Open the door, then tap Not now (scrolled into view
    // first — see the test above).
    await openPhotoToVideoDoor(tester);
    await tester.ensureVisible(find.text('Not now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    // The sheet really closed.
    expect(find.byKey(const ValueKey('photo-video-make')), findsNothing);

    // No render was asked for and no project was created.
    expect(service.asks, isEmpty);
    expect(await ProjectLibrary(kv).list(), isEmpty);
    expect(find.byType(HomeScreen), findsNothing);
  });
}
