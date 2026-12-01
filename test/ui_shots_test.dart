// ui_shots_test.dart — the design screenshots.
//
// Wave 28 (2026-11-30): the approved CapCut + Edits design is
// implemented across both worlds, and this test is the camera
// that proves it on the REAL app: it loads the real bundled
// Inter font and Material Icons (golden tests otherwise render
// with a placeholder font), seeds two projects, and captures
// five screens at a phone size (390x844 logical,
// devicePixelRatio 2) into test/goldens/: the light Home, the
// dark Editor, the Editor with its Filters panel, the light
// Settings, and the Editor's Export panel after a (fake) render.
// The PNGs are copied to ~/workspace/editor-app/ui-shots/ with
// plain names (new-home.png, new-editor.png,
// new-editor-filters.png, new-settings.png, new-export.png) for
// the owner's review.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/main.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/app_theme.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/settings_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// The folder holding this test's generated media (a drawn frame
// for thumbnails/previews, and the clips' stand-in files).
late final Directory shotDir;

// The drawn frame handed to the fake thumbnail/preview services.
late final File frameFile;

// Loads the bundled Inter weights and the Material Icons font
// into the test engine, so screenshots show the app's real type
// and glyphs instead of the test font's boxes.
Future<void> loadDesignFonts() async {
  // Inter: the four bundled weights, under their family name.
  final inter = FontLoader('Inter');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
  }
  await inter.load();
  // Material Icons: the font behind every Icons.* glyph.
  final icons = FontLoader('MaterialIcons');
  icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

// Draws one colourful 640x360 frame (gradient, circles, a white
// band) and writes it as a PNG the fake services can hand back.
Future<File> drawFrameFile() async {
  // The offscreen canvas the frame is drawn on.
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 640, 360));
  // The base gradient: deep blue into teal.
  final base = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(0, 0),
      const Offset(640, 360),
      const [Color(0xFF2743A6), Color(0xFF0E7C86)],
    );
  canvas.drawRect(const Rect.fromLTWH(0, 0, 640, 360), base);
  // A warm sun disc, top right.
  canvas.drawCircle(
    const Offset(520, 90),
    56,
    Paint()..color = const Color(0xFFFFB74D),
  );
  // A coral hill band along the bottom.
  canvas.drawCircle(
    const Offset(120, 390),
    190,
    Paint()..color = const Color(0xFFE86A5E),
  );
  // A soft white card in the middle, like a subject in frame.
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(230, 110, 180, 140),
      const Radius.circular(18),
    ),
    Paint()..color = const Color(0xFFF5F5F7),
  );
  // Finish the drawing and rasterise it.
  final picture = recorder.endRecording();
  final image = await picture.toImage(640, 360);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  // The PNG file the fakes will serve.
  final file = File('${shotDir.path}/frame.png');
  await file.writeAsBytes(bytes!.buffer.asUint8List());
  return file;
}

// Seeds one project with one real (empty) clip file, the way the
// shell tests do — the library drops clips whose files are gone,
// so the file must exist even though nothing plays it here.
Future<void> seedShotProject(
  MemoryKeyValueStore kv, {
  required String name,
  required String fileName,
}) async {
  // The clip's stand-in file.
  final video = File('${shotDir.path}/$fileName')..writeAsBytesSync([]);
  // One twelve-second clip on the timeline.
  final project = Project(clips: [
    Clip(
      id: 'clip-$fileName',
      sourcePath: video.path,
      fileName: fileName,
      sourceDuration: const Duration(seconds: 12),
      trimStart: Duration.zero,
      trimEnd: const Duration(seconds: 12),
    ),
  ]);
  await ProjectLibrary(kv).create(name: name, project: project);
}

// The label of one tool inside the editor's tool line.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// The Scrollable inside the editor's tool line.
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// Gives the engine real time to decode the frame PNG (image
// decoding is real-async work the fake test clock cannot do),
// then paints the decoded pictures.
Future<void> letImagesDecode(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pump();
}

void main() {
  // The binding must exist before rootBundle and FontLoader run.
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // This test's scratch folder, removed when the file is done.
    shotDir = await Directory.systemTemp.createTemp('editor_ui_shots_');
    addTearDown(() => shotDir.deleteSync(recursive: true));
    // Real fonts first (the drawn frame does not need them, but
    // every capture below does).
    await loadDesignFonts();
    // The shared frame for thumbnails and filter previews.
    frameFile = await drawFrameFile();
  });

  testWidgets('Wave 28 design screenshots: Home, Editor, Filters, Settings',
      (tester) async {
    // The review phone: 390x844 logical points at 2x.
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Two seeded projects, newest last-created first on Home.
    final kv = MemoryKeyValueStore();
    await seedShotProject(kv, name: 'Beach Trip', fileName: 'beach.mp4');
    await seedShotProject(kv, name: 'Mountain Reel', fileName: 'mountain.mp4');

    // The real app over the fake store and media services.
    await tester.pumpWidget(EditorApp(
      keyValueStore: kv,
      thumbnailService: FakeThumbnailService([frameFile]),
      filterPreviewService: FakeFilterPreviewService(frameFile),
    ));
    await tester.pumpAndSettle();

    // ---- Home -------------------------------------------------
    // The greeting, the primary card and both recents are here.
    expect(find.text('New Video'), findsWidgets);
    expect(find.text('Mountain Reel'), findsOneWidget);
    expect(find.text('Beach Trip'), findsOneWidget);
    await letImagesDecode(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ui-home.png'),
    );

    // ---- Editor ----------------------------------------------
    // Open the newest project from the recents row.
    await tester.ensureVisible(find.text('Mountain Reel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mountain Reel'));
    // Timed pumps, not pumpAndSettle: the preview player cannot
    // initialise in the test environment and its loading spinner
    // animates forever (the app's real "loading" state).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Total length: 12.0s'), findsOneWidget);
    await letImagesDecode(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ui-editor.png'),
    );

    // ---- Editor with the Filters panel open -------------------
    await tester.scrollUntilVisible(
      toolLabel('Filters'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Filters'));
    await tester.pump();
    await tester.tap(toolLabel('Filters'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Let the tap's ink highlight fade fully before the
    // capture, so the screenshot shows the tool line as it
    // rests (the highlight is a transient press effect, not
    // part of the design).
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The panel header and its first preset names are on screen.
    expect(find.text('Vivid'), findsOneWidget);
    await letImagesDecode(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ui-editor-filters-panel.png'),
    );

    // ---- Settings ---------------------------------------------
    // Back to the shell, then Me -> Settings.
    final backButton = find.descendant(
      of: find.byType(AppBar),
      matching: find.byIcon(Icons.arrow_back),
    );
    await tester.tap(backButton);
    await tester.pumpAndSettle();
    final meTab = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Me'),
    );
    await tester.tap(meTab);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Account'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ui-settings.png'),
    );
  });

  testWidgets('Wave 28 design screenshot: Export panel', (tester) async {
    // The same review phone as the main capture.
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // The media channel the export's save step talks to: every
    // save succeeds and answers a plausible Gallery location
    // (the export_shelf_test mock, trimmed to what this flow
    // calls).
    const channel = MethodChannel('editor/media');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'saveToGallery') {
        return 'Movies/Editor/${call.arguments['name']}';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    // One twelve-second clip on the timeline, built the way the
    // import flow builds it (the clip file does not need to
    // exist: the fake runner never reads it).
    final state = EditorState();
    final clip = state.makeClip(
      sourcePath: '${shotDir.path}/beach.mp4',
      fileName: 'beach.mp4',
      sourceDuration: const Duration(seconds: 12),
      sourceWidth: 1280,
      sourceHeight: 720,
    );
    state.addClips([clip]);
    // The project remembers a chosen export name (wave 69):
    // the panel's File name field and the success line both
    // speak it, which keeps this capture's words FIXED — the
    // dated default they would otherwise show changes every
    // second and could never match a stored golden.
    state.setExportName('Beach Day');

    // The editor pumped the way the shell pushes it: wrapped in
    // the dark editor theme, with the fake engine.
    await tester.pumpWidget(
      MaterialApp(
        // No debug banner ribbon — the real app turns it off
        // too, and the ribbon is not part of the design.
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            runner: FakeFfmpegRunner(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService: FakeFilterPreviewService(frameFile),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Run the export from the header pill and wait (in real
    // async — the render + save chain runs on real futures)
    // for the panel's FULLY RESTED state: the Share button
    // stands AND the busy flag has cleared, which the Presets
    // chips show by becoming tappable again. (The Share button
    // can appear a beat before the busy flag clears; a capture
    // taken in that beat shows the chips still dimmed and the
    // golden then depends on machine load — the race this wait
    // exists to remove.)
    bool exportRested() {
      // The Share button stands once the export has landed.
      if (find.text('Share video').evaluate().isEmpty) return false;
      // A built-in preset chip, tappable only while no export
      // is running.
      final chipFinder =
          find.byKey(const ValueKey<String>('export-preset-builtin-tiktok'));
      if (chipFinder.evaluate().isEmpty) return false;
      final chip = tester.widget<ChoiceChip>(chipFinder);
      return chip.onSelected != null;
    }

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey<String>('header-export')));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (exportRested()) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pump();
    expect(find.text('Share video'), findsOneWidget);
    expect(exportRested(), isTrue);
    // A short settle for the layout itself before the capture.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await letImagesDecode(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ui-export.png'),
    );
  });
}
