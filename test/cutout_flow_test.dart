// cutout_flow_test.dart — WAVE 73 flow proofs for Person
// Cutout in the video editor, over the REAL EditorState
// and the REAL HomeScreen with the cutout seam faked
// (test/fakes.dart's FakePersonCutoutService):
//
//   * the Person Cutout row stands in the Trim panel
//     under Layout, with its plain-words caption;
//   * a bake lands as a NEW clip right after the original
//     (the original untouched, the new clip selected) and
//     ONE undo takes it off;
//   * the background choices ride to the bake — the colour
//     kind, and the photo kind only after its pick (the
//     Make button stays disabled without one);
//   * a refused bake stands in the sheet and then in the
//     panel, and adds nothing; a cancelled bake closes the
//     sheet and says so;
//   * a clip whose used part is longer than the printed
//     3-minute limit blocks the sheet with the trim-first
//     words (the fence law: the cap is spoken, never
//     silent);
//   * EditorState.insertClipAfter itself: placement,
//     selection, one undo step, and a miss that spends
//     nothing.
//
// The pattern mirrors test/layout_flow_test.dart.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/cutout_service.dart';
import 'package:editor/models/cutout_settings.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A real 1x1 PNG's bytes: the frame the fake thumbnails
// hand back, so the sheet's stage draws a picture (not
// the placeholder).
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
    dir = await Directory.systemTemp.createTemp('editor_cutoutflow_');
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

  // The Person Cutout button's finder.
  Finder cutoutButton() =>
      find.byKey(const ValueKey<String>('trim-cutout'));

  // The sheet's finder.
  Finder sheet() => find.byKey(const ValueKey<String>('cutout-sheet'));

  // Pumps the editor with the wave-73 seam: [cutout]
  // answers the bakes, [cutoutImagePicker] the background
  // photo picks.
  Future<void> pumpEditor(
    WidgetTester tester,
    EditorState state, {
    required FakePersonCutoutService cutout,
    Future<String?> Function()? cutoutImagePicker,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService([frameFile]),
          cutoutService: cutout,
          cutoutImagePicker: cutoutImagePicker,
          // Every file "exists": the seeded paths are
          // made-up ones, and the open-time missing-files
          // check must not flag them over these flows.
          fileExists: (_) => true,
        ),
      ),
    );
    await tester.pump();
  }

  // Opens the cutout sheet from the panel and waits for
  // it (its open awaits the frame extraction).
  Future<void> openSheet(WidgetTester tester) async {
    await revealInTrim(tester, cutoutButton());
    await tester.tap(cutoutButton());
    await pumpUntil(tester, () => found(sheet()));
    await pumpFrames(tester);
  }

  // Taps something inside the sheet, scrolling the
  // sheet's own content first: with the swatch row or a
  // refusal standing, the buttons can sit below the
  // sheet's fold on a short screen.
  Future<void> tapInSheet(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await pumpFrames(tester);
    await tester.tap(target);
    await pumpFrames(tester);
  }

  // The Make button's finder.
  Finder makeButton() =>
      find.byKey(const ValueKey<String>('cutout-make'));

  testWidgets('the Person Cutout row stands in the Trim panel',
      (tester) async {
    final state = seededState();
    await pumpEditor(tester, state, cutout: FakePersonCutoutService(dir));
    await openTrim(tester);
    await revealInTrim(tester, cutoutButton());
    expect(cutoutButton(), findsOneWidget);
    expect(find.text('Person Cutout\u2026'), findsOneWidget);
    expect(
      find.textContaining('Keep the person, replace the background'),
      findsOneWidget,
    );
    // No bake yet: no outcome line stands.
    expect(
      find.byKey(const ValueKey<String>('trim-cutout-message')),
      findsNothing,
    );
  });

  testWidgets('a bake adds a NEW clip right after the original, '
      'selected, and one undo takes it off', (tester) async {
    final state = seededState();
    final cutout = FakePersonCutoutService(dir);
    await pumpEditor(tester, state, cutout: cutout);
    await openTrim(tester);
    await openSheet(tester);

    // The sheet stands with its honesty lines: the intro
    // and the printed limits (the fence law).
    expect(
      find.textContaining('Keeps the person in this clip'),
      findsOneWidget,
    );
    expect(
      find.textContaining('nothing is uploaded'),
      findsOneWidget,
    );
    expect(find.textContaining('up to 3 minutes'), findsOneWidget);
    expect(find.textContaining('720 wide'), findsOneWidget);

    // Make the cutout (the default: blurred background).
    await tapInSheet(tester, makeButton());
    await pumpUntil(tester, () => !found(sheet()));
    await pumpFrames(tester);

    // The bake was asked once, about the seeded clip, with
    // the blur choice.
    expect(cutout.videoAsks, hasLength(1));
    expect(cutout.videoAsks.single.$1, '/tmp/test_clip.mp4');
    expect(cutout.videoAsks.single.$2.kind, CutoutBackgroundKind.blur);

    // The project: the original untouched first, the new
    // clip right after it, selected.
    expect(state.project.clips, hasLength(2));
    expect(state.project.clips[0].sourcePath, '/tmp/test_clip.mp4');
    final added = state.project.clips[1];
    expect(added.sourcePath, contains('cutout_fake_1'));
    expect(state.selectedClip?.id, added.id);

    // The outcome stands in the panel.
    await revealInTrim(
      tester,
      find.byKey(const ValueKey<String>('trim-cutout-message')),
    );
    expect(
      find.text('Person cutout made — a new clip was added '
          'after this one.'),
      findsOneWidget,
    );

    // ONE undo takes the new clip off.
    state.undo();
    expect(state.project.clips, hasLength(1));
    expect(state.project.clips.single.sourcePath, '/tmp/test_clip.mp4');
  });

  testWidgets('the colour choice rides to the bake', (tester) async {
    final state = seededState();
    final cutout = FakePersonCutoutService(dir);
    await pumpEditor(tester, state, cutout: cutout);
    await openTrim(tester);
    await openSheet(tester);

    // Choose Colour in the sheet's segmented choice.
    await tester.tap(
      find.descendant(of: sheet(), matching: find.text('Colour')),
    );
    await pumpFrames(tester);
    await tapInSheet(tester, makeButton());
    await pumpUntil(tester, () => cutout.videoAsks.isNotEmpty);
    await pumpFrames(tester);

    // The bake was asked for a solid colour background.
    expect(cutout.videoAsks.single.$2.kind, CutoutBackgroundKind.colour);
  });

  testWidgets('the photo background needs its pick before Make '
      'wakes, then rides to the bake', (tester) async {
    final state = seededState();
    final cutout = FakePersonCutoutService(dir);
    await pumpEditor(
      tester,
      state,
      cutout: cutout,
      cutoutImagePicker: () async => '/photos/bg.jpg',
    );
    await openTrim(tester);
    await openSheet(tester);

    // Choose Photo: with no photo picked yet, Make stays
    // disabled and the pick button stands.
    await tester.tap(
      find.descendant(of: sheet(), matching: find.text('Photo')),
    );
    await pumpFrames(tester);
    final makeWidget = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('cutout-make')),
    );
    expect(makeWidget.onPressed, isNull);

    // Pick the background photo: its name stands and Make
    // wakes.
    await tapInSheet(
      tester,
      find.byKey(const ValueKey<String>('cutout-pick-image')),
    );
    expect(find.text('bg.jpg'), findsOneWidget);
    final awakeButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('cutout-make')),
    );
    expect(awakeButton.onPressed, isNotNull);

    await tapInSheet(tester, makeButton());
    await pumpUntil(tester, () => cutout.videoAsks.isNotEmpty);
    await pumpFrames(tester);
    expect(cutout.videoAsks.single.$2.kind, CutoutBackgroundKind.image);
    expect(cutout.videoAsks.single.$2.imagePath, '/photos/bg.jpg');
  });

  testWidgets('a refused bake stands in the sheet and then in '
      'the panel, and adds nothing', (tester) async {
    final state = seededState();
    final cutout = FakePersonCutoutService(
      dir,
      failure: const CutoutException(
        'No person was found in the used part of this clip, '
        'so there is nothing to cut out.',
      ),
    );
    await pumpEditor(tester, state, cutout: cutout);
    await openTrim(tester);
    await openSheet(tester);

    await tapInSheet(tester, makeButton());
    await pumpUntil(
      tester,
      () => found(find.text('No person was found in the used '
          'part of this clip, so there is nothing to cut out.')),
    );
    // The sheet stayed open with the refusal standing.
    expect(sheet(), findsOneWidget);

    // Close it: the panel carries the same words, and the
    // project is unchanged.
    await tapInSheet(tester, find.text('Close'));
    await pumpFrames(tester);
    await revealInTrim(
      tester,
      find.byKey(const ValueKey<String>('trim-cutout-message')),
    );
    expect(
      find.text('No person was found in the used part of this '
          'clip, so there is nothing to cut out.'),
      findsOneWidget,
    );
    expect(state.project.clips, hasLength(1));
  });

  testWidgets('a cancelled bake closes the sheet and says so',
      (tester) async {
    final state = seededState();
    final cutout = FakePersonCutoutService(dir, cancelSelf: true);
    await pumpEditor(tester, state, cutout: cutout);
    await openTrim(tester);
    await openSheet(tester);

    await tapInSheet(tester, makeButton());
    await pumpUntil(tester, () => !found(sheet()));
    await pumpFrames(tester);
    await revealInTrim(
      tester,
      find.byKey(const ValueKey<String>('trim-cutout-message')),
    );
    expect(
      find.text('Person cutout cancelled — nothing was changed.'),
      findsOneWidget,
    );
    expect(state.project.clips, hasLength(1));
  });

  testWidgets('a used part over the limit blocks the sheet with '
      'the trim-first words', (tester) async {
    // A five-minute used part: over the printed 3-minute
    // limit, so the sheet opens blocked.
    final state = seededState(seconds: 300);
    final cutout = FakePersonCutoutService(dir);
    await pumpEditor(tester, state, cutout: cutout);
    await openTrim(tester);
    await openSheet(tester);

    // The block stands with its words, Make is disabled,
    // and no bake is ever asked.
    expect(
      find.textContaining('longer than the 3 minutes'),
      findsOneWidget,
    );
    final makeWidget = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('cutout-make')),
    );
    expect(makeWidget.onPressed, isNull);
    expect(cutout.videoAsks, isEmpty);
  });

  // The state operation itself, without the screen.
  group('EditorState.insertClipAfter', () {
    // A state holding two made clips, a and b.
    EditorState twoClipState() {
      final state = EditorState();
      state.addClips([
        state.makeClip(
          sourcePath: '/tmp/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: const Duration(seconds: 5),
          sourceWidth: 640,
          sourceHeight: 360,
        ),
        state.makeClip(
          sourcePath: '/tmp/b.mp4',
          fileName: 'b.mp4',
          sourceDuration: const Duration(seconds: 5),
          sourceWidth: 640,
          sourceHeight: 360,
        ),
      ]);
      return state;
    }

    test('inserts right after the named clip and selects it', () {
      final state = twoClipState();
      final first = state.project.clips[0];
      final added = state.makeClip(
        sourcePath: '/tmp/new.mp4',
        fileName: 'new.mp4',
        sourceDuration: const Duration(seconds: 5),
        sourceWidth: 640,
        sourceHeight: 360,
      );
      state.insertClipAfter(first.id, added);
      expect(
        state.project.clips.map((c) => c.sourcePath).toList(),
        ['/tmp/a.mp4', '/tmp/new.mp4', '/tmp/b.mp4'],
      );
      expect(state.selectedClip?.id, added.id);
    });

    test('one undo removes the inserted clip', () {
      final state = twoClipState();
      final last = state.project.clips[1];
      state.insertClipAfter(
        last.id,
        state.makeClip(
          sourcePath: '/tmp/new.mp4',
          fileName: 'new.mp4',
          sourceDuration: const Duration(seconds: 5),
          sourceWidth: 640,
          sourceHeight: 360,
        ),
      );
      expect(state.project.clips, hasLength(3));
      state.undo();
      expect(
        state.project.clips.map((c) => c.sourcePath).toList(),
        ['/tmp/a.mp4', '/tmp/b.mp4'],
      );
    });

    test('a miss spends no history and changes nothing', () {
      final state = twoClipState();
      final couldUndo = state.canUndo;
      state.insertClipAfter(
        'no-such-clip',
        state.makeClip(
          sourcePath: '/tmp/new.mp4',
          fileName: 'new.mp4',
          sourceDuration: const Duration(seconds: 5),
          sourceWidth: 640,
          sourceHeight: 360,
        ),
      );
      expect(state.project.clips, hasLength(2));
      expect(state.canUndo, couldUndo);
    });
  });

  // A guard that the insert does not disturb project
  // serialization: both clips survive a JSON round trip in
  // order.
  test('the project JSON keeps both clips after an insert', () {
    final state = seededState();
    final original = state.project.clips.single;
    state.insertClipAfter(
      original.id,
      state.makeClip(
        sourcePath: '/files/cutout/cutout-1.mp4',
        fileName: 'cutout-1.mp4',
        sourceDuration: const Duration(seconds: 10),
        sourceWidth: 1280,
        sourceHeight: 720,
      ),
    );
    final decoded = jsonDecode(jsonEncode(state.project.toJson()))
        as Map<String, dynamic>;
    final clips = decoded['clips'] as List<dynamic>;
    expect(clips, hasLength(2));
    expect(
      (clips[1] as Map<String, dynamic>)['sourcePath'],
      '/files/cutout/cutout-1.mp4',
    );
  });
}
