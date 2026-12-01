// layout_flow_test.dart — WAVE 67: the Clipper Layout in
// the Trim panel — the Layout row, the setup sheet with its
// draggable facecam box, and the bake that swaps the clip
// onto a tall file: the box remembered as its own undo step,
// the swap one more (the Replace habit), a refusal standing
// in plain words in the sheet and the panel, and nothing
// swapped when a bake is refused.

import 'dart:io';

import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A real 1x1 PNG's bytes: the frame the fake thumbnails hand
// back, so the sheet's stage draws a picture (not the
// placeholder) without any drawn-frame machinery.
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
    dir = await Directory.systemTemp.createTemp('editor_layoutflow_');
    frameFile = File('${dir.path}/frame.png');
    await frameFile.writeAsBytes(_pngBytes);
  });

  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  // A one-clip state: a ten-second 16:9 clip.
  EditorState seededState() {
    final state = EditorState();
    state.addClips([
      state.makeClip(
        sourcePath: '/tmp/test_clip.mp4',
        fileName: 'test_clip.mp4',
        sourceDuration: const Duration(seconds: 10),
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
  // (the fake bake writes a real file), which only completes
  // in runAsync (the feature shots' pattern).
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

  // The Layout button's finder.
  Finder layoutButton() =>
      find.byKey(const ValueKey<String>('trim-layout'));

  // Pumps the editor with the wave-67 seam: [layoutService]
  // answers the bakes.
  Future<void> pumpEditor(
    WidgetTester tester,
    EditorState state, {
    required FakeClipLayoutService layoutService,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService([frameFile]),
          layoutService: layoutService,
          // Every file "exists": the seeded paths are made-up
          // ones, and the open-time missing-files check must
          // not flag them over these flows.
          fileExists: (_) => true,
        ),
      ),
    );
    await tester.pump();
  }

  // Opens the Layout setup sheet from the panel and waits
  // for it (its open awaits the frame extraction).
  Future<void> openSheet(WidgetTester tester) async {
    await revealInTrim(tester, layoutButton());
    await tester.tap(layoutButton());
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('trim-layout-sheet'))),
    );
    await pumpFrames(tester);
  }

  testWidgets('the Layout row stands in the Trim panel',
      (tester) async {
    final state = seededState();
    await pumpEditor(
      tester,
      state,
      layoutService: FakeClipLayoutService(dir),
    );
    await openTrim(tester);
    await revealInTrim(tester, layoutButton());
    expect(layoutButton(), findsOneWidget);
    expect(find.text('Layout\u2026'), findsOneWidget);
    expect(
      find.textContaining('Re-make this clip tall'),
      findsOneWidget,
    );
    // No bake yet: no outcome line stands.
    expect(find.textContaining('Layout made'), findsNothing);
  });

  testWidgets('the sheet shows the frame with the box at '
      'the streamer corner', (tester) async {
    final state = seededState();
    await pumpEditor(
      tester,
      state,
      layoutService: FakeClipLayoutService(dir),
    );
    await openTrim(tester);
    await openSheet(tester);
    // The sheet, its stage box and its readout stand.
    expect(
      find.byKey(const ValueKey<String>('trim-layout-box')),
      findsOneWidget,
    );
    expect(find.text('Camera box: 30% wide, 30% tall'), findsOneWidget);
    // Rest without baking: nothing was asked, nothing moved.
    await tester.tap(find.text('Cancel'));
    await pumpFrames(tester);
    expect(state.project.clips.single.sourcePath, '/tmp/test_clip.mp4');
  });

  testWidgets('a bake swaps the clip onto the tall file, '
      'remembers the dragged box, and undoes in two steps',
      (tester) async {
    final state = seededState();
    final service = FakeClipLayoutService(dir);
    await pumpEditor(tester, state, layoutService: service);
    await openTrim(tester);
    await openSheet(tester);

    // Drag the box right: the placed box is what gets baked
    // and remembered.
    await tester.drag(
      find.byKey(const ValueKey<String>('trim-layout-box')),
      const Offset(60, 0),
    );
    await pumpFrames(tester);

    // Apply: the bake runs (real disk work — poll for the
    // sheet to close).
    await tester.tap(
      find.byKey(const ValueKey<String>('trim-layout-apply')),
    );
    await pumpUntil(
      tester,
      () => !found(
          find.byKey(const ValueKey<String>('trim-layout-sheet'))),
    );
    await pumpFrames(tester);

    // The service was asked once, for the clip's file, with
    // the dragged box.
    expect(service.asks, hasLength(1));
    expect(service.asks.single.$1, '/tmp/test_clip.mp4');
    expect(service.asks.single.$2.x, greaterThan(0.1));

    // The clip now stands on the baked file, with the
    // probe's tall facts; the window rode through whole.
    final clip = state.project.clips.single;
    expect(clip.sourcePath, contains('layout_fake_1'));
    expect(clip.sourceWidth, 1080);
    expect(clip.sourceHeight, 1920);
    expect(clip.trimStart, Duration.zero);
    expect(clip.trimEnd, const Duration(seconds: 10));
    // The box is remembered on the clip.
    expect(clip.facecamBox.x, greaterThan(0.1));
    // The panel says so.
    await revealInTrim(tester, layoutButton());
    expect(
      find.text('Layout made \u2014 this clip now fills a tall frame.'),
      findsOneWidget,
    );

    // Undo one step: the swap is taken back, the box stays.
    state.undo();
    final unswapped = state.project.clips.single;
    expect(unswapped.sourcePath, '/tmp/test_clip.mp4');
    expect(unswapped.sourceWidth, 1280);
    expect(unswapped.facecamBox.x, greaterThan(0.1));
    // Undo another: the box returns to the corner it
    // started at.
    state.undo();
    expect(state.project.clips.single.facecamBox.x, 0.03);
  });

  testWidgets('a refused bake stands in plain words in the '
      'sheet and the panel, and swaps nothing', (tester) async {
    final state = seededState();
    final service = FakeClipLayoutService(
      dir,
      failure: 'This clip is already tall \u2014 no layout needed.',
    );
    await pumpEditor(tester, state, layoutService: service);
    await openTrim(tester);
    await openSheet(tester);

    // Apply: the refusal lands in the sheet, which stays open.
    await tester.tap(
      find.byKey(const ValueKey<String>('trim-layout-apply')),
    );
    await pumpUntil(
      tester,
      () => found(find.text(
          'This clip is already tall \u2014 no layout needed.')),
    );
    expect(
      find.byKey(const ValueKey<String>('trim-layout-sheet')),
      findsOneWidget,
    );
    // Nothing was swapped.
    expect(state.project.clips.single.sourcePath, '/tmp/test_clip.mp4');

    // Rest: the panel carries the same words as its outcome.
    await tester.tap(find.text('Cancel'));
    await pumpFrames(tester);
    await revealInTrim(tester, layoutButton());
    expect(
      find.text('This clip is already tall \u2014 no layout needed.'),
      findsOneWidget,
    );
  });
}
