// noise_fix_panel_test.dart — widget tests for the Audio
// panel's Noise Fix section (wave 23): the two steps and the
// preview, driven by the fakes in fakes.dart (a measurer that
// answers a canned floor, a renderer that answers a canned
// path), with the share sheet's platform channel mocked so the
// hand-off can complete inside a test.
//
// The helpers below are this file's own copies of widget_test.
// dart's tool-line / panel-scroll finders (the two files seed
// the editor the same way and must not import each other).

import 'package:editor/models/audio_fix.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A state seeded the way the app's own tests seed it: one
// 10-second clip with sound, selected.
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts (the file does not
  // need to exist: the preview player fails quietly and the
  // panels still work).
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

// The Scrollable inside the tool line, addressed via the row's
// key (widget_test.dart's finder, copied).
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// The label of one tool inside the tool line.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// The Audio panel's own scroll view, addressed via its key.
Finder audioPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('audio-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// Opens the Audio tool from the tool line.
Future<void> openAudioTool(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    toolLabel('Audio'),
    120,
    scrollable: toolLineScrollable(),
  );
  await tester.ensureVisible(toolLabel('Audio'));
  await tester.pump();
  await tester.tap(toolLabel('Audio'));
  await tester.pump();
}

// Scrolls the Audio panel until [finder] is visible.
Future<void> scrollPanelTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    60,
    scrollable: audioPanelScrollable(),
  );
  await tester.pump();
}

// Mocks the media channel so MediaSaver.shareFile succeeds and
// records its calls (method name + path).
List<MethodCall> mockShareChannel(WidgetTester tester) {
  // The calls the channel receives, in order.
  final calls = <MethodCall>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('editor/media'),
    (call) async {
      calls.add(call);
      return null;
    },
  );
  return calls;
}

void main() {
  testWidgets('Noise Fix: measure stores the floor on the '
      'clip\u2019s fix in one undo step and prints it',
      (tester) async {
    // The state is kept so the test can prove the panel writes
    // into it, not just paints widgets.
    final state = seededState();
    // The canned measurement: a -48 dB floor.
    final measurer = FakeNoiseFloorMeasurer(floorDb: -48);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          noiseFloorMeasurer: measurer,
        ),
      ),
    );
    await tester.pump();
    await openAudioTool(tester);

    // The section: header, scope, the tip (no floor yet) and
    // the Measure button — and no floor line anywhere.
    await scrollPanelTo(tester, find.text('Noise Fix'));
    expect(find.text('Noise Fix'), findsOneWidget);
    expect(
      find.text(
        'Tip: Measure the noise first — the fix works better '
        'when it knows your noise.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Noise floor:'), findsNothing);
    expect(
      state.project.clips.single.audioFix.noiseFloorDb,
      isNull,
    );

    // Run the measurement.
    await scrollPanelTo(tester, find.text('Measure the noise'));
    await tester.tap(find.text('Measure the noise'));
    await tester.pump();
    await tester.pump();

    // The panel asked about exactly the clip's used window.
    expect(measurer.asks, [
      ('/tmp/test_clip.mp4', Duration.zero, const Duration(seconds: 10)),
    ]);
    // The floor is stored on the clip's fix, and ONLY the
    // floor: the dose and every Voice Fix stage are untouched.
    final fix = state.project.clips.single.audioFix;
    expect(fix.noiseFloorDb, -48);
    expect(fix.noiseAmount, 0);
    expect(fix, const AudioFix(noiseFloorDb: -48));

    // The printed line, in the section's own words, and the
    // tip retired (step 1 is done).
    await scrollPanelTo(
      tester,
      find.textContaining('Noise floor:'),
    );
    expect(
      find.text(
        'Noise floor: −48 dB (the quietest half-second of '
        'this clip)',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Tip: Measure the noise first'),
      findsNothing,
    );

    // ONE undo step takes the measurement back off — the clip
    // itself (an earlier commit) stays.
    state.undo();
    await tester.pump();
    expect(state.project.clips, hasLength(1));
    expect(
      state.project.clips.single.audioFix.noiseFloorDb,
      isNull,
    );
  });

  testWidgets('Noise Fix: the Amount slider writes the dose '
      'into the clip\u2019s fix on drag end', (tester) async {
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          noiseFloorMeasurer: FakeNoiseFloorMeasurer(),
        ),
      ),
    );
    await tester.pump();
    await openAudioTool(tester);

    // The Amount slider row (the Voice Fix slider shape: the
    // label's row holds the slider).
    final amountSlider = find.descendant(
      of: find.ancestor(
        of: find.text('Amount'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Slider),
    );
    await scrollPanelTo(tester, amountSlider);
    expect(state.project.clips.single.audioFix.noiseAmount, 0);

    // Drag it right: the dose lands in the stored fix (one
    // commit at the drag's end), the floor untouched.
    await tester.drag(amountSlider, const Offset(120, 0));
    await tester.pump();
    final fix = state.project.clips.single.audioFix;
    expect(fix.noiseAmount, greaterThan(0));
    expect(fix.noiseFloorDb, isNull);
    // And the compiled stage follows the stored dose.
    expect(fix.noiseChain, contains('afftdn=nr='));
  });

  testWidgets('Noise Fix: Hear what\u2019s removed gates at '
      'dose 0, then renders and shares', (tester) async {
    final state = seededState();
    // The renderer fake and the share channel mock.
    final renderer = FakeNoiseResidualService();
    final shareCalls = mockShareChannel(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          noiseFloorMeasurer: FakeNoiseFloorMeasurer(),
          noiseResidualService: renderer,
        ),
      ),
    );
    await tester.pump();
    await openAudioTool(tester);

    // At dose 0: the tap answers in plain words and nothing is
    // rendered or shared.
    await scrollPanelTo(tester, find.text('Hear what\u2019s removed'));
    await tester.tap(find.text('Hear what\u2019s removed'));
    await tester.pump();
    await scrollPanelTo(
      tester,
      find.textContaining('Set an Amount above zero first'),
    );
    expect(
      find.text(
        'Set an Amount above zero first — at zero, nothing is '
        'removed.',
      ),
      findsOneWidget,
    );
    expect(renderer.asks, isEmpty);
    expect(shareCalls, isEmpty);

    // Give the clip a dose and a floor (the two steps done),
    // then tap again: the renderer is asked about THIS clip,
    // and the finished file goes to the share sheet.
    final clipId = state.selectedClip!.id;
    state.setAudioFix(
      clipId,
      const AudioFix(noiseAmount: 60, noiseFloorDb: -48),
    );
    await tester.pump();
    await scrollPanelTo(tester, find.text('Hear what\u2019s removed'));
    await tester.tap(find.text('Hear what\u2019s removed'));
    await tester.pump();
    await tester.pump();
    expect(renderer.asks.single.id, clipId);
    expect(shareCalls, hasLength(1));
    expect(shareCalls.single.method, 'shareFile');
    expect(
      shareCalls.single.arguments['path'],
      '/cache/noise_removed_fake.wav',
    );
    await scrollPanelTo(
      tester,
      find.textContaining('Made a short clip of just the'),
    );
    expect(
      find.text(
        'Made a short clip of just the removed noise — open '
        'it from the share sheet to listen.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Noise Fix: a failed measurement shows the real '
      'reason', (tester) async {
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          noiseFloorMeasurer: FakeNoiseFloorMeasurer(
            error: Exception('ffmpeg could not listen'),
          ),
        ),
      ),
    );
    await tester.pump();
    await openAudioTool(tester);

    await scrollPanelTo(tester, find.text('Measure the noise'));
    await tester.tap(find.text('Measure the noise'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    // The snackbar carries the failure's own words, and no
    // floor was stored.
    expect(
      find.textContaining('Could not listen to this clip'),
      findsOneWidget,
    );
    expect(
      state.project.clips.single.audioFix.noiseFloorDb,
      isNull,
    );
  });

  testWidgets('Noise Fix: an ignored clip is refused in plain '
      'words', (tester) async {
    final state = seededState();
    state.setClipIgnored(state.selectedClip!.id, true);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          noiseFloorMeasurer: FakeNoiseFloorMeasurer(),
        ),
      ),
    );
    await tester.pump();
    await openAudioTool(tester);

    await scrollPanelTo(tester, find.text('Noise Fix'));
    expect(
      find.text(
        'This clip is ignored — restore it in the Trim panel '
        'before fixing its noise.',
      ),
      findsOneWidget,
    );
    expect(find.text('Measure the noise'), findsNothing);
    expect(find.text('Hear what\u2019s removed'), findsNothing);
  });

  testWidgets('Noise Fix: a clip with no sound says so',
      (tester) async {
    // A clip the probe found no audio track in.
    final state = EditorState();
    final clip = state.makeClip(
      sourcePath: '/tmp/quiet.mp4',
      fileName: 'quiet.mp4',
      sourceDuration: const Duration(seconds: 10),
      sourceWidth: 1280,
      sourceHeight: 720,
      hasAudio: false,
    );
    state.addClips([clip]);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          noiseFloorMeasurer: FakeNoiseFloorMeasurer(),
        ),
      ),
    );
    await tester.pump();
    await openAudioTool(tester);

    await scrollPanelTo(tester, find.text('Noise Fix'));
    // The section's own gate sentence — its own verb, the way
    // Cut Silences says "no sound to check" beside Voice Fix's
    // "no sound to fix".
    expect(find.text('This clip has no sound to measure.'), findsOneWidget);
    expect(find.text('Measure the noise'), findsNothing);
  });
}
