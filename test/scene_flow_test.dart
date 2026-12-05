// scene_flow_test.dart — WAVE 79 flow proofs for the
// 3D Photo Scene, over the REAL EditorState, the REAL
// HomeScreen and the REAL EditorApp shell, with the
// scene seam faked (test/fakes.dart's
// FakePhotoSceneService):
//
//   * the 3D Photo Scene row stands in the Trim panel
//     under Person Cutout, with its plain-words caption;
//   * a bake lands as a NEW clip right after the
//     original (the original untouched, the new clip
//     selected) and ONE undo takes it off — the frame
//     was grabbed at the used window's start, probed,
//     and the probe's mask rode into the bake;
//   * with no person found, the sheet says so, Depth
//     and Focus stand off with their reason, and the
//     bake runs without a mask;
//   * a refused bake stands in the sheet and then in
//     the panel, and adds nothing;
//   * a clip whose used part is longer than the printed
//     1-minute limit blocks the sheet with the
//     trim-first words (the fence law: the cap is
//     spoken, never silent);
//   * the Photo to Video door's scene choice opens the
//     same sheet over the picked photo, and a landed
//     bake becomes a new project holding the scene,
//     opened in the editor.
//
// The patterns mirror test/cutout_flow_test.dart and
// test/photo_video_flow_test.dart.

import 'dart:io';

import 'package:editor/engine/scene_service.dart';
import 'package:editor/main.dart';
import 'package:editor/models/scene_settings.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A real 1x1 PNG's bytes: the frame the fake thumbnails
// hand back, so stages draw a picture (not the
// placeholder), and the door's picked photo.
const List<int> _pngBytes = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00,
  0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01,
  0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F,
  0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00,
  0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

void main() {
  // The scratch folder for the fake bakes and the frame,
  // removed when the file is done.
  late Directory dir;
  // The frame file the fake thumbnails serve.
  late File frameFile;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('editor_sceneflow_');
    frameFile = File('${dir.path}/frame.png');
    await frameFile.writeAsBytes(_pngBytes);
  });

  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  // A one-clip state: a ten-second 16:9 clip (or longer
  // when [seconds] says so).
  EditorState seededState({int seconds = 10}) {
    final state = EditorState();
    state.addClips([
      state.makeClip(
        sourcePath: '/tmp/test_clip.mp4',
        fileName: 'test_clip.mp4',
        sourceDuration: Duration(seconds: seconds),
        sourceWidth: 1280,
        sourceHeight: 720,
      ),
    ]);
    return state;
  }

  // The Scrollable inside the video tool line.
  Finder toolLineScrollable() => find.descendant(
        of: find.byKey(const ValueKey<String>('tool-line')),
        matching: find.byType(Scrollable),
      );

  // One tool's label inside the video tool line.
  Finder toolLabel(String label) => find.descendant(
        of: find.byKey(const ValueKey<String>('tool-line')),
        matching: find.text(label),
      );

  // Pumps a fixed stretch of frames (the seeded editor's
  // preview spinner never settles).
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  // Steps out of the fake-async zone and polls until
  // [condition] holds — the flows here do real disk work
  // (the fake bake writes a real file), which only
  // completes in runAsync (the feature shots' pattern).
  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() condition, {
    int tries = 160,
  }) async {
    await tester.runAsync(() async {
      for (var i = 0; i < tries; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (condition()) return;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pump();
  }

  // True when [finder] currently matches anything.
  bool found(Finder finder) => finder.evaluate().isNotEmpty;

  // Opens the Trim tool from the tool line.
  Future<void> openTrim(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      toolLabel('Trim'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Trim'));
    await tester.pump();
    await tester.tap(toolLabel('Trim'));
    await pumpFrames(tester);
  }

  // Scrolls inside the Trim panel until [finder] shows.
  Future<void> revealInTrim(WidgetTester tester, Finder finder) async {
    final scrollable = find
        .descendant(
          of: find.byKey(const ValueKey<String>('trim-panel-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
    await tester.ensureVisible(finder);
    await pumpFrames(tester);
  }

  // The Scene button's finder.
  Finder sceneButton() => find.byKey(const ValueKey<String>('trim-scene'));

  // The sheet's finder.
  Finder sheet() => find.byKey(const ValueKey<String>('scene-sheet'));

  // The Make button's finder.
  Finder makeButton() => find.byKey(const ValueKey<String>('scene-make'));

  // Pumps the editor with the wave-79 seam faked.
  Future<void> pumpEditor(
    WidgetTester tester,
    EditorState state, {
    required FakePhotoSceneService scene,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService([frameFile]),
          sceneService: scene,
          // Every file "exists": the seeded paths are
          // made-up ones, and the open-time missing-files
          // check must not flag them over these flows.
          fileExists: (_) => true,
        ),
      ),
    );
    await tester.pump();
  }

  // Opens the scene sheet from the panel and waits for
  // it and for its probe to land (the probe's line then
  // stands in the sheet).
  Future<void> openSheet(WidgetTester tester) async {
    await revealInTrim(tester, sceneButton());
    await tester.tap(sceneButton());
    await pumpUntil(tester, () => found(sheet()));
    // The probe lands a beat after the sheet stands.
    await pumpUntil(
      tester,
      () => found(find.textContaining('A person was found')) ||
          found(find.textContaining('No person was found')),
    );
    await pumpFrames(tester);
  }

  // Taps something inside the sheet, scrolling the
  // sheet's own content first.
  Future<void> tapInSheet(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await pumpFrames(tester);
    await tester.tap(target);
    await pumpFrames(tester);
  }

  testWidgets('the 3D Photo Scene row stands in the Trim panel',
      (tester) async {
    final state = seededState();
    await pumpEditor(tester, state, scene: FakePhotoSceneService(dir));
    await openTrim(tester);
    await revealInTrim(tester, sceneButton());
    expect(sceneButton(), findsOneWidget);
    expect(find.text('3D Photo Scene\u2026'), findsOneWidget);
    expect(
      find.textContaining('Film this clip\u2019s first frame'),
      findsOneWidget,
    );
    // No bake yet: no outcome line stands.
    expect(
      find.byKey(const ValueKey<String>('trim-scene-message')),
      findsNothing,
    );
  });

  testWidgets('a bake adds a NEW clip right after the original, '
      'selected, and one undo takes it off', (tester) async {
    final state = seededState();
    final scene = FakePhotoSceneService(dir);
    await pumpEditor(tester, state, scene: scene);
    await openTrim(tester);
    await openSheet(tester);

    // The sheet stands with its honesty lines: the intro,
    // the found-person line, and the printed limits.
    expect(
      find.textContaining('Turns this clip\u2019s first frame'),
      findsOneWidget,
    );
    expect(find.textContaining('A person was found'), findsOneWidget);
    expect(find.textContaining('up to 60'), findsOneWidget);
    expect(
      find.textContaining('Depth comes from the layers'),
      findsOneWidget,
    );
    // The probe ran on the grabbed frame, which was
    // grabbed at the used window's start.
    expect(scene.grabAsks.length, 1);
    expect(scene.grabAsks.single.$1, '/tmp/test_clip.mp4');
    expect(scene.grabAsks.single.$2, Duration.zero);
    expect(scene.probeAsks.length, 1);

    // Make: the bake runs and the sheet closes on it.
    await tapInSheet(tester, makeButton());
    await pumpUntil(tester, () => scene.renderAsks.isNotEmpty);
    await pumpUntil(tester, () => !found(sheet()));

    // The bake was asked for the clip's canvas and used
    // window, with the probe's mask handed in.
    final ask = scene.renderAsks.single;
    expect(ask.$2, isA<SceneSettings>());
    expect(ask.$3, isTrue);

    // The timeline: the original, then the scene, the
    // new clip selected.
    expect(state.project.clips.length, 2);
    expect(state.project.clips.first.sourcePath, '/tmp/test_clip.mp4');
    expect(
      state.selectedClip?.sourcePath,
      state.project.clips[1].sourcePath,
    );
    // The panel's outcome line says the scene was made.
    await revealInTrim(
      tester,
      find.byKey(const ValueKey<String>('trim-scene-message')),
    );
    expect(
      find.textContaining('3D scene made'),
      findsOneWidget,
    );
    // ONE undo takes the new clip off.
    state.undo();
    await pumpFrames(tester);
    expect(state.project.clips.length, 1);
  });

  testWidgets('with no person found, Depth and Focus stand off '
      'and the bake runs without a mask', (tester) async {
    final state = seededState();
    final scene = FakePhotoSceneService(dir, personFound: false);
    await pumpEditor(tester, state, scene: scene);
    await openTrim(tester);
    await openSheet(tester);

    // The sheet says nobody was found, and the Depth
    // section stands off with its reason — no Depth
    // slider stands.
    expect(find.textContaining('No person was found'), findsWidgets);
    expect(
      find.textContaining('Depth and Focus are off for this photo'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('scene-depth')),
      findsNothing,
    );
    // Make still works: the scene moves as one picture.
    await tapInSheet(tester, makeButton());
    await pumpUntil(tester, () => scene.renderAsks.isNotEmpty);
    await pumpUntil(tester, () => !found(sheet()));
    expect(scene.renderAsks.single.$3, isFalse);
    expect(state.project.clips.length, 2);
  });

  testWidgets('a refused bake stands in the sheet and the panel, '
      'and adds nothing', (tester) async {
    final state = seededState();
    final scene = FakePhotoSceneService(
      dir,
      failure: const SceneException('The scene could not be made.'),
    );
    await pumpEditor(tester, state, scene: scene);
    await openTrim(tester);
    await openSheet(tester);

    await tapInSheet(tester, makeButton());
    await pumpUntil(tester, () => scene.renderAsks.isNotEmpty);
    await pumpFrames(tester);
    // The sheet stays open, the reason standing in it
    // (the panel behind carries the same words, so the
    // expectation is scoped to the sheet).
    expect(found(sheet()), isTrue);
    expect(
      find.descendant(
        of: sheet(),
        matching: find.textContaining('The scene could not be made.'),
      ),
      findsOneWidget,
    );
    // Close the sheet by hand: the panel carries the
    // same words, and nothing was added.
    await tapInSheet(
      tester,
      find.descendant(of: sheet(), matching: find.text('Close')),
    );
    await pumpUntil(tester, () => !found(sheet()));
    expect(state.project.clips.length, 1);
    await revealInTrim(
      tester,
      find.byKey(const ValueKey<String>('trim-scene-message')),
    );
    expect(
      find.textContaining('The scene could not be made.'),
      findsOneWidget,
    );
  });

  testWidgets('a clip past the printed minute blocks the sheet '
      'with the trim-first words', (tester) async {
    // A 90-second clip: its used part runs past the cap.
    final state = seededState(seconds: 90);
    final scene = FakePhotoSceneService(dir);
    await pumpEditor(tester, state, scene: scene);
    await openTrim(tester);
    await openSheet(tester);

    // The block stands in the sheet, and Make is off.
    expect(
      find.textContaining('longer than the 1 minute a scene works on'),
      findsOneWidget,
    );
    final make = tester.widget<FilledButton>(makeButton());
    expect(make.onPressed, isNull);
    // Nothing was baked.
    expect(scene.renderAsks, isEmpty);
  });

  testWidgets('the door\u2019s scene choice makes a project holding '
      'the scene and opens the editor', (tester) async {
    // The picked photo: a real PNG named like a camera
    // photo, in its own scratch folder. (Created with
    // the SYNC call: inside a widget test's fake-async
    // zone, an awaited real-async createTemp would
    // never complete — the photo-video flow's habit.)
    final doorDir = Directory.systemTemp.createTempSync('scene_door_');
    addTearDown(() => doorDir.deleteSync(recursive: true));
    final photo = File('${doorDir.path}/IMG_3001.png')
      ..writeAsBytesSync(_pngBytes);
    final scene = FakePhotoSceneService(doorDir);
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(EditorApp(
      keyValueStore: kv,
      thumbnailService: FakeThumbnailService(),
      filterPreviewService: FakeFilterPreviewService(),
      sceneService: scene,
      photoVideoPicker: () async => photo.path,
    ));
    await tester.pumpAndSettle();

    // Open the Photo to Video door and choose the scene.
    // (No pumpAndSettle after the tap: the door decodes
    // the photo's size with real async work, which only
    // completes inside pumpUntil's runAsync polling —
    // the photo-video flow's own habit.)
    await tester.ensureVisible(
      find.byKey(const ValueKey('home-photo-to-video')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-photo-to-video')));
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey('photo-video-make'))),
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('photo-video-scene')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('photo-video-scene')));

    // The scene sheet stands over the photo; its probe
    // lands (the fake finds a person).
    await pumpUntil(tester, () => found(sheet()));
    await pumpUntil(
      tester,
      () => found(find.textContaining('A person was found')),
    );
    // Make: the bake runs, the sheet closes, and the
    // editor opens on the new project.
    await tapInSheet(tester, makeButton());
    await pumpUntil(tester, () => found(find.byType(HomeScreen)));
    expect(find.byType(HomeScreen), findsOneWidget);

    // The bake was asked for the picked photo itself, at
    // the door's default length (5 seconds).
    expect(scene.renderAsks.length, 1);
    expect(scene.renderAsks.single.$1, photo.path);
    // The library holds the new project, named from the
    // photo, with the one scene clip.
    final library = ProjectLibrary(kv);
    final summaries = await library.list();
    expect(summaries.length, 1);
    expect(summaries.single.name, 'IMG_3001');
    final project = await library.load(summaries.single.id);
    expect(project, isNotNull);
    expect(project!.clips.length, 1);
    expect(
      project.clips.single.sourcePath,
      contains('scene_fake_1'),
    );
  });
}
