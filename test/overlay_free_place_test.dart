// overlay_free_place_test.dart — the picture-in-picture
// overlay's FREE place (wave 43): the model's stored centre
// (both halves or neither, pinned to 0.05–0.95, JSON
// round-trip and the lenient legacy load), the shared centre
// shelf the named spots seed from, the builder's centre
// expressions (and the named spots' byte-identical strings
// while no free place is stored), and the Overlay panel's
// sliders — set, print, clear by grid tap, clear by button.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/motion_track.dart';
import 'package:editor/models/overlay_settings.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  group('OverlaySettings free place', () {
    test('defaults: no free place, the named spot rules', () {
      const overlay = OverlaySettings();
      expect(overlay.freeX, isNull);
      expect(overlay.freeY, isNull);
      expect(overlay.hasFreePlace, isFalse);
      // The effective centre is the default spot's own.
      expect(
        overlay.effectiveCentre,
        overlayPositionCentre(OverlayPosition.bottomRight),
      );
    });

    test('the named spots sit on the Move shelf itself', () {
      // Every spot's centre IS the matching MovePlace point —
      // the one 3x3 shelf (0.12 / 0.5 / 0.88), never a second
      // grid invented for the overlay.
      expect(
        overlayPositionCentre(OverlayPosition.topLeft),
        (x: MovePlace.topLeft.x, y: MovePlace.topLeft.y),
      );
      expect(
        overlayPositionCentre(OverlayPosition.topRight),
        (x: MovePlace.topRight.x, y: MovePlace.topRight.y),
      );
      expect(
        overlayPositionCentre(OverlayPosition.center),
        (x: MovePlace.centre.x, y: MovePlace.centre.y),
      );
      expect(
        overlayPositionCentre(OverlayPosition.bottomLeft),
        (x: MovePlace.bottomLeft.x, y: MovePlace.bottomLeft.y),
      );
      expect(
        overlayPositionCentre(OverlayPosition.bottomRight),
        (x: MovePlace.bottomRight.x, y: MovePlace.bottomRight.y),
      );
    });

    test('JSON round-trip keeps a free place', () {
      const overlay = OverlaySettings(
        enabled: true,
        sourcePath: '/media/ov.mp4',
        freeX: 0.3,
        freeY: 0.7,
      );
      final back = OverlaySettings.fromJson(overlay.toJson());
      expect(back, overlay);
      expect(back.hasFreePlace, isTrue);
      expect(back.effectiveCentre, (x: 0.3, y: 0.7));
    });

    test('a save with no free keys loads with no free place '
        '(lenient legacy load)', () {
      // A wave-29 save: the full map minus the free keys.
      final json = const OverlaySettings(
        enabled: true,
        sourcePath: '/media/ov.mp4',
      ).toJson()
        ..remove('freeX')
        ..remove('freeY');
      final back = OverlaySettings.fromJson(json);
      expect(back.freeX, isNull);
      expect(back.freeY, isNull);
      expect(back.hasFreePlace, isFalse);
    });

    test('clamped pins the centre to 0.05–0.95 and drops '
        'a NaN half', () {
      const wild = OverlaySettings(freeX: 0, freeY: 1.4);
      final pinned = wild.clamped();
      expect(pinned.freeX, OverlaySettings.freeMin);
      expect(pinned.freeY, OverlaySettings.freeMax);
      // A NaN is no centre at all: the half drops to null.
      expect(
        OverlaySettings(freeX: double.nan).clamped().freeX,
        isNull,
      );
      // Null stays null — no free place is invented.
      expect(const OverlaySettings().clamped().freeX, isNull);
    });

    test('a lone half is no free place: the spot rules', () {
      const half = OverlaySettings(
        position: OverlayPosition.topLeft,
        freeX: 0.3,
      );
      expect(half.hasFreePlace, isFalse);
      expect(
        half.effectiveCentre,
        overlayPositionCentre(OverlayPosition.topLeft),
      );
    });

    test('copyWith: clearFreePlace drops both halves, the '
        'spot and file stay', () {
      const overlay = OverlaySettings(
        enabled: true,
        sourcePath: '/m/ov.mp4',
        position: OverlayPosition.topLeft,
        freeX: 0.3,
        freeY: 0.7,
      );
      final back = overlay.copyWith(clearFreePlace: true);
      expect(back.freeX, isNull);
      expect(back.freeY, isNull);
      expect(back.hasFreePlace, isFalse);
      expect(back.position, OverlayPosition.topLeft);
      expect(back.sourcePath, '/m/ov.mp4');
    });

    test('a free place round-trips through the project JSON',
        () {
      const overlay = OverlaySettings(
        enabled: true,
        sourcePath: '/media/ov.mp4',
        freeX: 0.25,
        freeY: 0.75,
      );
      final project = Project.empty().copyWith(overlay: overlay);
      final back = Project.fromJson(project.toJson());
      expect(back.overlay, overlay);
    });
  });

  group('the builder with a free place', () {
    final builder = FfmpegCommandBuilder();

    // One 4-second clip on the 720x1280 portrait canvas (the
    // overlay builder test's project, copied).
    Project oneClipProject() {
      return Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p720,
        clips: const [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 4),
            sourceWidth: 1280,
            sourceHeight: 720,
          ),
        ],
      );
    }

    // The filter graph of a build, for the string checks.
    String graphOf(List<String> args) =>
        args[args.indexOf('-filter_complex') + 1];

    // A video overlay over seconds 1–3, half the frame wide,
    // solid — at the top-left spot, with a free place when
    // the caller sets one.
    MediaOverlay overlayWith({
      double? freeX,
      double? freeY,
    }) {
      return MediaOverlay(
        filePath: '/media/ov.mp4',
        isImage: false,
        position: OverlayPosition.topLeft,
        freeX: freeX,
        freeY: freeY,
        sizePercent: 50,
        opacity: 100,
        startSeconds: 1,
        durationSeconds: 2,
      );
    }

    test('the centre lands on the stored fractions — the '
        'named spot is not consulted', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: overlayWith(freeX: 0.3, freeY: 0.7),
      );
      final graph = graphOf(args);
      // The motion overlays' centre spelling: the fraction of
      // the frame minus half the drawn size — inside the same
      // window as ever.
      expect(
        graph,
        contains('[ovlimg]overlay=x=0.3*W-w/2:y=0.7*H-h/2'
            ":enable='between(t,1.000,3.000)'"),
      );
      // No trace of the top-left spot the settings also name.
      expect(graph, isNot(contains('overlay=x=W*0.03')));
    });

    test('the pinned corners spell as stored (0.05 / 0.95)',
        () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: overlayWith(freeX: 0.05, freeY: 0.95),
      );
      expect(
        graphOf(args),
        contains('overlay=x=0.05*W-w/2:y=0.95*H-h/2'),
      );
    });

    test('a quarter fraction keeps its decimals (0.125)', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: overlayWith(freeX: 0.125, freeY: 0.5),
      );
      expect(
        graphOf(args),
        contains('overlay=x=0.125*W-w/2:y=0.5*H-h/2'),
      );
    });

    test('a lone half falls back to the named spot, '
        'byte-identical', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: overlayWith(freeX: 0.3),
      );
      // Top left, the wave-29 string exactly.
      expect(
        graphOf(args),
        contains('[ovlimg]overlay=x=W*0.03:y=H*0.03'
            ":enable='between(t,1.000,3.000)'"),
      );
    });

    test('no free place: the spot strings are byte-identical '
        'to wave 29', () {
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        overlay: overlayWith(),
      );
      expect(
        graphOf(args),
        contains('[ovlimg]overlay=x=W*0.03:y=H*0.03'
            ":enable='between(t,1.000,3.000)'"),
      );
    });
  });

  group('the Overlay panel free place', () {
    // Builds an editor state holding one 10-second clip (the
    // overlay panel test's seeded state, copied).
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

    // The Scrollable inside the video tool line.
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

    // Pumps a fixed stretch of frames instead of
    // pumpAndSettle (the panel tests' bounded pump, copied).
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

    // Scrolls inside the capped Overlay panel until [finder]
    // is on screen and ready to use.
    Future<void> revealInPanel(
      WidgetTester tester,
      Finder finder,
    ) async {
      final scrollable = find
          .descendant(
            of: find.byKey(
              const ValueKey<String>('overlay-panel-scroll'),
            ),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
      await tester.ensureVisible(finder);
      await pumpFrames(tester);
    }

    // Pumps the editor with a fake overlay pick (one video
    // file) and opens the Overlay panel with the file added.
    Future<EditorState> openOverlayPanel(WidgetTester tester) async {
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
      await tester.tap(
        find.byKey(const ValueKey<String>('overlay-add')),
      );
      await pumpFrames(tester);
      return state;
    }

    testWidgets('the sliders stand under the spots, seeded '
        'from the spot centre; no free line yet', (tester) async {
      final state = await openOverlayPanel(tester);
      // The default spot is bottom right: no free place.
      expect(state.project.overlay.hasFreePlace, isFalse);
      final across =
          find.byKey(const ValueKey<String>('overlay-free-x'));
      final down = find.byKey(const ValueKey<String>('overlay-free-y'));
      await revealInPanel(tester, across);
      expect(across, findsOneWidget);
      expect(down, findsOneWidget);
      // Seeded from the bottom-right centre on the shelf:
      // both sliders stand at 88%.
      final acrossSlider = tester.widget<Slider>(across);
      final downSlider = tester.widget<Slider>(down);
      expect(acrossSlider.value, closeTo(88, 0.01));
      expect(downSlider.value, closeTo(88, 0.01));
      // Nothing free yet: no state line, no way back offered.
      expect(find.textContaining('Free place — '), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('overlay-free-clear')),
        findsNothing,
      );
    });

    testWidgets('reopening the panel on a stored free place '
        'shows its own numbers at once (wave 47 fix)',
        (tester) async {
      // The overlay carries its free place BEFORE the editor
      // opens — the project-reopen path: no picker tap, no
      // state change after the panel opens to mirror from.
      final state = seededState();
      state.setOverlay(
        const OverlaySettings(
          enabled: true,
          sourcePath: '/media/overlay.mp4',
          freeX: 0.3,
          freeY: 0.7,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService(),
            filterPreviewService: FakeFilterPreviewService(),
          ),
        ),
      );
      await pumpFrames(tester);
      await openTool(tester, 'Overlay');
      final across =
          find.byKey(const ValueKey<String>('overlay-free-x'));
      await revealInPanel(tester, across);
      // Both sliders stand at the STORED place, not at the
      // 88/88 defaults they once kept until a state change.
      expect(
        tester.widget<Slider>(across).value,
        closeTo(30, 0.01),
      );
      expect(
        tester
            .widget<Slider>(
              find.byKey(const ValueKey<String>('overlay-free-y')),
            )
            .value,
        closeTo(70, 0.01),
      );
      expect(
        find.textContaining('Free place — 30% across, 70% down.'),
        findsOneWidget,
      );
      // And a first drag moves only its own axis: Down keeps
      // the stored 70% (the stale axis is never written).
      await tester.drag(across, const Offset(40, 0));
      await pumpFrames(tester);
      expect(state.project.overlay.freeY, closeTo(0.7, 1e-9));
      expect(state.project.overlay.freeX, greaterThan(0.3));
    });

    testWidgets('a drag stores the free place (both halves, '
        'one undo step) and prints the line', (tester) async {
      final state = await openOverlayPanel(tester);
      final across =
          find.byKey(const ValueKey<String>('overlay-free-x'));
      await revealInPanel(tester, across);
      // Drag Across left: the centre moves in from the
      // bottom-right seed; Down stays at the seed's 88%.
      await tester.drag(across, const Offset(-80, 0));
      await pumpFrames(tester);
      final overlay = state.project.overlay;
      expect(overlay.hasFreePlace, isTrue);
      expect(overlay.freeX, lessThan(0.88));
      expect(overlay.freeX, greaterThan(0.05));
      expect(overlay.freeY, closeTo(0.88, 1e-9));
      // The printed line names the stored spot.
      expect(find.textContaining('Free place — '), findsOneWidget);
      expect(
        find.textContaining('across, 88% down.'),
        findsOneWidget,
      );
      // One undo step takes the whole free place back off.
      state.undo();
      expect(state.project.overlay.hasFreePlace, isFalse);
      expect(state.project.overlay.sourcePath, '/media/overlay.mp4');
    });

    testWidgets('Back to the grid drops the free place',
        (tester) async {
      final state = await openOverlayPanel(tester);
      final down = find.byKey(const ValueKey<String>('overlay-free-y'));
      await revealInPanel(tester, down);
      await tester.drag(down, const Offset(-80, 0));
      await pumpFrames(tester);
      expect(state.project.overlay.hasFreePlace, isTrue);
      // The way back stands while a free place is stored.
      final back =
          find.byKey(const ValueKey<String>('overlay-free-clear'));
      await revealInPanel(tester, back);
      await tester.tap(back);
      await pumpFrames(tester);
      expect(state.project.overlay.hasFreePlace, isFalse);
      expect(find.textContaining('Free place — '), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('overlay-free-clear')),
        findsNothing,
      );
      // The named spot never moved: still bottom right.
      expect(
        state.project.overlay.position,
        OverlayPosition.bottomRight,
      );
    });

    testWidgets('tapping a grid spot clears the free place',
        (tester) async {
      final state = await openOverlayPanel(tester);
      final across =
          find.byKey(const ValueKey<String>('overlay-free-x'));
      await revealInPanel(tester, across);
      await tester.drag(across, const Offset(-80, 0));
      await pumpFrames(tester);
      expect(state.project.overlay.hasFreePlace, isTrue);
      // The top-left glyph: the spot takes over AND the free
      // place goes, in the same step (the panel setter's rule).
      final topLeft = find.byIcon(Icons.north_west);
      await revealInPanel(tester, topLeft);
      await tester.tap(topLeft);
      await pumpFrames(tester);
      expect(
        state.project.overlay.position,
        OverlayPosition.topLeft,
      );
      expect(state.project.overlay.hasFreePlace, isFalse);
      expect(find.text('Position: Top left'), findsOneWidget);
    });
  });
}
