// direct_clips_home_test.dart — WAVE 80: the editor's
// own Make Clips entry (the Trim panel section), over
// the REAL EditorState and HomeScreen with the Direct
// Clips seam faked.
//
// Proves: the Make Clips row stands in the Trim panel
// under 3D Photo Scene with its plain-words caption;
// the sheet opens over the selected clip's whole
// SOURCE video; a made clip the user adds lands as a
// NEW clip right after the selected one (the original
// untouched) in ONE undo step; and the panel's outcome
// line reports the visit honestly.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A real 1x1 PNG's bytes: the frame the fake thumbnails
// hand back, so stages draw a picture (not the
// placeholder).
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
  // The scratch folder for the fake renders, removed
  // when the file is done.
  late Directory dir;
  // The frame file the fake thumbnails serve.
  late File frameFile;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('editor_dc_home_');
    frameFile = File('${dir.path}/frame.png');
    await frameFile.writeAsBytes(_pngBytes);
  });

  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  // A one-clip state: a ten-minute video as one clip.
  EditorState seededState() {
    final state = EditorState();
    state.addClips([
      state.makeClip(
        sourcePath: '/tmp/test_video.mp4',
        fileName: 'test_video.mp4',
        sourceDuration: const Duration(seconds: 600),
        sourceWidth: 1920,
        sourceHeight: 1080,
      ),
    ]);
    return state;
  }

  // One spoken moment for the sheet to list.
  DirectClipAnalysis oneMoment() {
    return DirectClipAnalysis(
      moments: [
        ClipMoment(
          start: const Duration(seconds: 100),
          end: const Duration(seconds: 130),
          peakAt: const Duration(seconds: 110),
          peakDb: -10,
          louderDb: 20,
          score: 80,
          segments: const [
            RecognizedSegment(
              text: 'the big moment lands here',
              start: Duration(seconds: 102),
              end: Duration(seconds: 112),
            ),
          ],
          title: 'the big moment lands here',
        ),
      ],
      speechFound: true,
      speechNote: null,
    );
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
  // (the fake render writes a real file), which only
  // completes in runAsync (the scene flow's pattern).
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

  // The Make Clips button's finder.
  Finder clipsButton() =>
      find.byKey(const ValueKey<String>('trim-direct-clips'));

  // The sheet's finder.
  Finder sheet() => find.byKey(const ValueKey<String>('direct-clips-sheet'));

  // Pumps the editor with the wave-80 seam faked.
  Future<void> pumpEditor(
    WidgetTester tester,
    EditorState state, {
    required FakeDirectClipService service,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService([frameFile]),
          directClipService: service,
          // Every file "exists": the seeded paths are
          // made-up ones, and the open-time missing-files
          // check must not flag them over these flows.
          fileExists: (_) => true,
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the Make Clips row stands in the Trim panel',
      (tester) async {
    final state = seededState();
    await pumpEditor(
      tester,
      state,
      service: FakeDirectClipService(dir, analysis: oneMoment()),
    );
    await openTrim(tester);
    await revealInTrim(tester, clipsButton());
    expect(clipsButton(), findsOneWidget);
    expect(find.text('Make Clips\u2026'), findsOneWidget);
    expect(
      find.textContaining('Find this video\u2019s strongest moments'),
      findsOneWidget,
    );
    // No visit yet: no outcome line stands.
    expect(
      find.byKey(const ValueKey<String>('trim-direct-clips-message')),
      findsNothing,
    );
  });

  testWidgets('a made clip lands after the selected one, one undo step',
      (tester) async {
    final state = seededState();
    final service = FakeDirectClipService(dir, analysis: oneMoment());
    await pumpEditor(tester, state, service: service);
    await openTrim(tester);
    await revealInTrim(tester, clipsButton());
    // Open the sheet and run the whole flow.
    await tester.tap(clipsButton());
    await pumpUntil(tester, () => found(sheet()));
    // Let the sheet's slide-in finish before tapping
    // inside it (a mid-animation tap can land on the
    // scrim — the scene flow's lesson).
    await pumpFrames(tester);
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('direct-clips-find')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('direct-clips-find')));
    await pumpFrames(tester);
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('direct-clips-row-0'))),
    );
    // The analysis was asked about the clip's whole
    // SOURCE file and its full length.
    expect(service.analyseAsks.single.$1, '/tmp/test_video.mp4');
    expect(service.analyseAsks.single.$2, const Duration(seconds: 600));
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('direct-clips-make')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('direct-clips-make')));
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('direct-clips-use-0'))),
    );
    // Wave 82: the clip has ALREADY landed — the sheet
    // tells the home the moment a clip is made, so a
    // finished clip stands in the project even if the
    // visit is interrupted before any Use tap.
    expect(state.project.clips, hasLength(2));
    expect(state.project.clips[1].sourcePath, contains('dc_fake_'));
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('direct-clips-use-0')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('direct-clips-use-0')));
    await pumpFrames(tester);
    // The landing: a NEW clip right after the original,
    // over the made file; the original untouched — and
    // the Use tap did NOT land a second copy.
    expect(state.project.clips, hasLength(2));
    expect(state.project.clips.first.sourcePath, '/tmp/test_video.mp4');
    expect(state.project.clips[1].sourcePath, contains('dc_fake_'));
    expect(state.project.clips[1].sourceWidth, 1080);
    expect(state.project.clips[1].sourceHeight, 1920);
    // ONE undo takes the added clip off.
    state.undo();
    expect(state.project.clips, hasLength(1));
    // Close the sheet: the outcome line reports the add.
    await tester.tap(find.text('Close'));
    await pumpUntil(tester, () => !found(sheet()));
    await revealInTrim(
      tester,
      find.byKey(const ValueKey<String>('trim-direct-clips-message')),
    );
    expect(find.text('Added 1 clip after this one.'), findsOneWidget);
  });
}
