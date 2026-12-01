// overlay_panel_test.dart — the Overlay panel's add → shape
// → remove flow (wave 29), driven through the screen's picker
// seam (HomeScreen.overlayPicker): a fake pick answers a
// canned file, so no platform picker is ever opened. The panel
// stores the pick on the project switched on, the position
// glyphs / size slider / length switch shape it, and "Take
// overlay off" clears the file again (the placement stays).

import 'package:editor/models/motion_track.dart';
import 'package:editor/models/overlay_settings.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Easing;

import 'fakes.dart';

// Builds an editor state holding one 10-second clip (the
// widget tests' seeded state, copied: panels need a clip on
// the timeline, and the Overlay window sliders need a length).
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts.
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

// The Scrollable inside the video tool line (the widget tests'
// helper, copied: taps are aimed inside the line to stay
// unambiguous).
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// One tool's label inside the video tool line.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// Pumps a fixed stretch of frames (500ms of fake time) instead
// of pumpAndSettle: the video editor's preview spinner (the
// fake clip never becomes a ready player) schedules frames
// forever, so "settle" never comes on that screen — the
// existing panel tests' bounded pump, copied.
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// Opens a video tool from the tool line.
Future<void> openTool(WidgetTester tester, String label) async {
  await tester.scrollUntilVisible(
    toolLabel(label),
    120,
    scrollable: toolLineScrollable(),
  );
  await tester.ensureVisible(toolLabel(label));
  await tester.pump();
  await tester.tap(toolLabel(label));
  await pumpFrames(tester);
}

// Scrolls inside a capped panel until [finder] is on screen
// and ready to tap.
Future<void> revealInPanel(
  WidgetTester tester,
  Finder finder,
  String panelKey,
) async {
  // The panel's own scroll view.
  final scrollable = find
      .descendant(
        of: find.byKey(ValueKey<String>(panelKey)),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
  await tester.ensureVisible(finder);
  await pumpFrames(tester);
}

void main() {
  testWidgets('Overlay panel: add through the picker seam, '
      'shape it, take it off', (tester) async {
    // The editor state and the fake pick: one video file.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          overlayPicker: () async => (
            path: '/media/overlay.mp4',
            name: 'overlay.mp4',
            isImage: false,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openTool(tester, 'Overlay');

    // No file yet: the small print and the one Add button.
    expect(
      find.text('One overlay at a time. It sits above your video.'),
      findsOneWidget,
    );
    final addButton = find.byKey(const ValueKey<String>('overlay-add'));
    expect(addButton, findsOneWidget);
    expect(state.project.overlay.isUsed, isFalse);

    // Add: the seam's file lands on the project, switched on.
    await tester.tap(addButton);
    await pumpFrames(tester);
    expect(state.project.overlay.sourcePath, '/media/overlay.mp4');
    expect(state.project.overlay.enabled, isTrue);
    expect(state.project.overlay.isImage, isFalse);
    expect(state.project.overlay.isUsed, isTrue);
    // The panel now shows the file's name and the shaping rows.
    expect(find.text('overlay.mp4'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('overlay-position')),
      findsOneWidget,
    );

    // Position: the top-left glyph moves the overlay, and the
    // words under the row name the new spot.
    final topLeft = find.byIcon(Icons.north_west);
    await revealInPanel(tester, topLeft, 'overlay-panel-scroll');
    await tester.tap(topLeft);
    await pumpFrames(tester);
    expect(state.project.overlay.position, OverlayPosition.topLeft);
    expect(find.text('Position: Top left'), findsOneWidget);

    // Size: a drag right grows the overlay past its 30% start.
    final sizeSlider = find.byKey(const ValueKey<String>('overlay-size'));
    await revealInPanel(tester, sizeSlider, 'overlay-panel-scroll');
    await tester.drag(sizeSlider, const Offset(80, 0));
    await pumpFrames(tester);
    expect(
      state.project.overlay.sizePercent,
      greaterThan(OverlaySettings.sizeDefault),
    );

    // Length: "To the end" starts ON (no stored length). Turn
    // it off and a length is stored — the span the slider was
    // showing (the whole remaining timeline: 10s from t=0).
    final toEnd = find.byKey(const ValueKey<String>('overlay-to-end'));
    await revealInPanel(tester, toEnd, 'overlay-panel-scroll');
    expect(state.project.overlay.durationSeconds, isNull);
    await tester.tap(toEnd);
    await pumpFrames(tester);
    expect(state.project.overlay.durationSeconds, isNotNull);
    expect(
      find.byKey(const ValueKey<String>('overlay-length')),
      findsOneWidget,
    );
    // And back on: the length clears to "to the end" again.
    await tester.tap(toEnd);
    await pumpFrames(tester);
    expect(state.project.overlay.durationSeconds, isNull);

    // Take overlay off: the file goes, the panel returns to
    // its Add state, and the placement choices stay stored.
    final takeOff = find.text('Take overlay off');
    await revealInPanel(tester, takeOff, 'overlay-panel-scroll');
    await tester.tap(takeOff);
    await pumpFrames(tester);
    expect(state.project.overlay.sourcePath, isNull);
    expect(state.project.overlay.enabled, isFalse);
    expect(state.project.overlay.isUsed, isFalse);
    expect(state.project.overlay.position, OverlayPosition.topLeft);
    expect(
      find.byKey(const ValueKey<String>('overlay-add')),
      findsOneWidget,
    );
  });

  testWidgets('Overlay panel: a video overlay offers the '
      'chroma key — switch, colour, strength', (tester) async {
    // The editor state and the fake pick: one video file.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          overlayPicker: () async => (
            path: '/media/overlay.mp4',
            name: 'overlay.mp4',
            isImage: false,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openTool(tester, 'Overlay');
    await tester.tap(find.byKey(const ValueKey<String>('overlay-add')));
    await pumpFrames(tester);
    expect(state.project.overlay.isImage, isFalse);

    // The key's switch stands in the panel, OFF; its controls
    // and its small print are nowhere yet.
    final chromaSwitch =
        find.byKey(const ValueKey<String>('overlay-chroma'));
    await revealInPanel(tester, chromaSwitch, 'overlay-panel-scroll');
    expect(chromaSwitch, findsOneWidget);
    expect(state.project.overlay.chromaEnabled, isFalse);
    expect(
      find.byKey(const ValueKey<String>('overlay-chroma-color')),
      findsNothing,
    );
    expect(
      find.text('Works best on plain green or blue backgrounds.'),
      findsNothing,
    );

    // Switch it on: the colour row, the strength slider and
    // the small print arrive, at the defaults (green, 40).
    await tester.tap(chromaSwitch);
    await pumpFrames(tester);
    expect(state.project.overlay.chromaEnabled, isTrue);
    expect(state.project.overlay.chromaColor, ChromaColor.green);
    expect(state.project.overlay.chromaStrength, 40);
    final colourRow =
        find.byKey(const ValueKey<String>('overlay-chroma-color'));
    await revealInPanel(tester, colourRow, 'overlay-panel-scroll');
    expect(colourRow, findsOneWidget);
    expect(
      find.text('Works best on plain green or blue backgrounds.'),
      findsOneWidget,
    );

    // Colour: the Blue segment stores the blue screen.
    final blue = find.descendant(
      of: colourRow,
      matching: find.text('Blue'),
    );
    await tester.tap(blue);
    await pumpFrames(tester);
    expect(state.project.overlay.chromaColor, ChromaColor.blue);

    // Strength: a drag right raises the stored strength when
    // the finger lifts — and ONE undo brings it back, the
    // one-step-per-drag habit.
    final strength =
        find.byKey(const ValueKey<String>('overlay-chroma-strength'));
    await revealInPanel(tester, strength, 'overlay-panel-scroll');
    await tester.drag(strength, const Offset(80, 0));
    await pumpFrames(tester);
    expect(
      state.project.overlay.chromaStrength,
      greaterThan(40),
    );
    state.undo();
    expect(state.project.overlay.chromaStrength, 40);
    // The colour choice was its own earlier step and stays.
    expect(state.project.overlay.chromaColor, ChromaColor.blue);
  });

  testWidgets('Overlay panel: a photo overlay is never '
      'offered the chroma key', (tester) async {
    // The fake pick answers a PHOTO this time.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          overlayPicker: () async => (
            path: '/media/pic.png',
            name: 'pic.png',
            isImage: true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openTool(tester, 'Overlay');
    await tester.tap(find.byKey(const ValueKey<String>('overlay-add')));
    await pumpFrames(tester);
    expect(state.project.overlay.isImage, isTrue);
    // No switch, no label: a photo has no screen to remove.
    expect(
      find.byKey(const ValueKey<String>('overlay-chroma')),
      findsNothing,
    );
    expect(
      find.text('Remove background (green screen)'),
      findsNothing,
    );
  });

  testWidgets('Overlay panel: the Mix row sets how the '
      'overlay blends (wave 49)', (tester) async {
    // The editor state and the fake pick: one video file.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          overlayPicker: () async => (
            path: '/media/overlay.mp4',
            name: 'overlay.mp4',
            isImage: false,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openTool(tester, 'Overlay');

    // No file yet: no Mix row — the row stands with the
    // other shaping controls, once a file is chosen.
    expect(
      find.byKey(const ValueKey<String>('overlay-blend')),
      findsNothing,
    );

    // Add the file: the row appears, on Normal.
    await tester.tap(find.byKey(const ValueKey<String>('overlay-add')));
    await pumpFrames(tester);
    final mixRow = find.byKey(const ValueKey<String>('overlay-blend'));
    expect(mixRow, findsOneWidget);
    expect(state.project.overlay.blend, OverlayBlend.normal);
    expect(find.text('How it mixes'), findsOneWidget);

    // Multiply: the tap lands on the project.
    final multiply = find.descendant(
      of: mixRow,
      matching: find.text('Multiply'),
    );
    await revealInPanel(tester, multiply, 'overlay-panel-scroll');
    await tester.tap(multiply);
    await pumpFrames(tester);
    expect(state.project.overlay.blend, OverlayBlend.multiply);

    // Screen, then back to Normal: each tap is the stored
    // choice, and nothing else about the overlay moved.
    final screen = find.descendant(
      of: mixRow,
      matching: find.text('Screen'),
    );
    await tester.tap(screen);
    await pumpFrames(tester);
    expect(state.project.overlay.blend, OverlayBlend.screen);
    final normal = find.descendant(
      of: mixRow,
      matching: find.text('Normal'),
    );
    await tester.tap(normal);
    await pumpFrames(tester);
    expect(state.project.overlay.blend, OverlayBlend.normal);
    expect(state.project.overlay.sourcePath, '/media/overlay.mp4');
    expect(state.project.overlay.enabled, isTrue);
  });

  testWidgets('Overlay panel: the Move row writes a track '
      'against the resting centre, Still clears it, and '
      'Make my own seeds a custom track (wave 52)',
      (tester) async {
    // The editor state and the fake pick: one video file.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          overlayPicker: () async => (
            path: '/media/overlay.mp4',
            name: 'overlay.mp4',
            isImage: false,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openTool(tester, 'Overlay');

    // No file yet: no Move row — the row stands with the
    // other shaping controls, once a file is chosen.
    expect(
      find.byKey(const ValueKey<String>('overlay-moves')),
      findsNothing,
    );

    // Add the file: the row appears, with the scope note.
    await tester.tap(find.byKey(const ValueKey<String>('overlay-add')));
    await pumpFrames(tester);
    final moveRow = find.byKey(const ValueKey<String>('overlay-moves'));
    expect(moveRow, findsOneWidget);
    expect(find.text('Move'), findsOneWidget);
    expect(
      find.text("A move replaces the overlay's position "
          'while it is on.'),
      findsOneWidget,
    );
    expect(state.project.overlay.motion, isNull);

    // Slide In — from left: the tap writes the whole track
    // against the overlay's resting centre (the default
    // bottom-right spot: 0.88, 0.88) over its window (the
    // whole 10-second clip, start 0, to the end).
    final slide = find.byKey(
      const ValueKey<String>('overlay-move-slideInLeft'),
    );
    await revealInPanel(tester, slide, 'overlay-panel-scroll');
    await tester.tap(slide);
    await pumpFrames(tester);
    final track = state.project.overlay.motion;
    expect(track, isNotNull);
    expect(track!.custom, isFalse);
    expect(track.keys.length, 2);
    expect(track.keys[0].x, -0.55);
    expect(track.keys[0].y, 0.88);
    expect(track.keys[0].easing, Easing.easeOut);
    expect(track.keys[1].t, 0.6);
    expect(track.keys[1].x, 0.88);
    expect(track.keys[1].y, 0.88);

    // Still: the track is cleared, the file stays.
    final still = find.byKey(
      const ValueKey<String>('overlay-move-still'),
    );
    await revealInPanel(tester, still, 'overlay-panel-scroll');
    await tester.tap(still);
    await pumpFrames(tester);
    expect(state.project.overlay.motion, isNull);
    expect(state.project.overlay.sourcePath, '/media/overlay.mp4');

    // Make my own move: a custom track seeded at the
    // resting centre, its key list standing open.
    final custom = find.byKey(
      const ValueKey<String>('overlay-custom-move'),
    );
    await revealInPanel(tester, custom, 'overlay-panel-scroll');
    await tester.tap(custom);
    await pumpFrames(tester);
    final seeded = state.project.overlay.motion;
    expect(seeded, isNotNull);
    expect(seeded!.custom, isTrue);
    expect(seeded.keys.length, 2);
    expect(seeded.keys[0].x, 0.88);
    expect(seeded.keys[0].y, 0.88);
    expect(seeded.keys[1].t, 10);
    expect(find.text('Your own move — 2 keys.'), findsOneWidget);
  });

  testWidgets('Overlay panel: a cancelled pick changes nothing',
      (tester) async {
    // The seam answers null — the user backed out of the
    // picker.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          overlayPicker: () async => null,
        ),
      ),
    );
    await pumpFrames(tester);
    await openTool(tester, 'Overlay');
    await tester.tap(find.byKey(const ValueKey<String>('overlay-add')));
    await pumpFrames(tester);
    // Still no overlay, and the Add button still stands.
    expect(state.project.overlay, const OverlaySettings());
    expect(
      find.byKey(const ValueKey<String>('overlay-add')),
      findsOneWidget,
    );
  });
}
