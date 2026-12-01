// loud_moments_panel_test.dart — widget tests for the Audio
// panel's Loud moments section (wave 64): the find → list →
// trim flow, driven by the fake in fakes.dart (a finder that
// answers a canned per-second loudness series — the panel
// runs the REAL peak picker over it, so the moments below
// are the picker's own, computed from the series by hand in
// each test's comment).
//
// The helpers below are this file's own copies of
// widget_test.dart's tool-line / panel-scroll finders (the
// files seed the editor the same way and must not import
// each other).

import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A state seeded the way the app's own tests seed it: one
// clip with sound, selected. Sixty seconds by default — a
// loud-moments scan needs room for peaks that do NOT merge.
EditorState seededState({
  Duration length = const Duration(seconds: 60),
  bool hasAudio = true,
}) {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts (the file does
  // not need to exist: the preview player fails quietly and
  // the panels still work).
  final clip = state.makeClip(
    sourcePath: '/tmp/test_clip.mp4',
    fileName: 'test_clip.mp4',
    sourceDuration: length,
    sourceWidth: 1280,
    sourceHeight: 720,
    hasAudio: hasAudio,
  );
  // Put it on the timeline (this also selects it).
  state.addClips([clip]);
  return state;
}

// The loudness series the find tests scan: sixty seconds at
// -45 dB, with a burst at second 5 (-10 dB) and a smaller
// one at second 40 (-15 dB). The median is -45, so the
// picker answers two moments — [2s, 32s] at +35 and
// [37s, 60s] at +30 (the second clamped to the window's
// end) — strongest first.
List<double> loudSeries() {
  // The flat baseline, one value per second.
  final series = List<double>.filled(60, -45);
  // The two bursts.
  series[5] = -10;
  series[40] = -15;
  return series;
}

// The two moment rows the series above produces, in the
// panel's row format (start clock · length · height).
const firstRow = '0:02.0 · 30.0s · +35 dB louder than usual';
const secondRow = '0:37.0 · 23.0s · +30 dB louder than usual';

// The Scrollable inside the tool line, addressed via the
// row's key (widget_test.dart's finder, copied).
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

// Pumps the seeded editor with the given moment finder.
Future<void> pumpEditor(
  WidgetTester tester,
  EditorState state,
  FakeMomentFinder finder,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        state: state,
        thumbnailService: FakeThumbnailService(),
        momentFinder: finder,
      ),
    ),
  );
  await tester.pump();
  await openAudioTool(tester);
}

// Runs the section's scan: scroll to the Find button and tap
// it, then let the (instant) fake's answer land.
Future<void> runFind(WidgetTester tester) async {
  await scrollPanelTo(tester, find.text('Find loud moments'));
  await tester.tap(find.text('Find loud moments'));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('Loud moments: find lists the picked moments '
      'with their starts, lengths and heights', (tester) async {
    // The state is kept so the test can prove the panel asked
    // about the right window.
    final state = seededState();
    // The canned scan: the two-burst series.
    final finder = FakeMomentFinder(series: loudSeries());
    await pumpEditor(tester, state, finder);

    // No list anywhere before the scan runs.
    expect(find.text('Found 2 loud moments'), findsNothing);
    expect(find.text(firstRow), findsNothing);

    // Run the scan.
    await runFind(tester);

    // The panel asked the finder about exactly the clip's
    // used window (the whole 60 seconds, untrimmed).
    expect(finder.asks, [
      ('/tmp/test_clip.mp4', Duration.zero, const Duration(seconds: 60)),
    ]);
    // The count line and both rows, strongest first.
    await scrollPanelTo(tester, find.text('Found 2 loud moments'));
    expect(find.text('Found 2 loud moments'), findsOneWidget);
    expect(find.text(firstRow), findsOneWidget);
    expect(find.text(secondRow), findsOneWidget);
    // The scan alone changed nothing: the trim stands whole.
    expect(state.project.clips.single.trimStart, Duration.zero);
    expect(
      state.project.clips.single.trimEnd,
      const Duration(seconds: 60),
    );
  });

  testWidgets('Loud moments: tapping a moment trims the clip '
      'to it in ONE undo step', (tester) async {
    final state = seededState();
    final finder = FakeMomentFinder(series: loudSeries());
    await pumpEditor(tester, state, finder);
    await runFind(tester);

    // The project as the tap finds it (the scan committed
    // nothing, so this is the seeded project itself).
    final before = state.project;

    // Tap the second moment's row.
    await scrollPanelTo(tester, find.text(secondRow));
    await tester.tap(find.text(secondRow));
    await tester.pump();

    // The trim is the moment's window in source time: the
    // clip was untrimmed, so window-relative and source
    // positions agree — 37s to the file's end.
    final clip = state.project.clips.single;
    expect(clip.trimStart, const Duration(seconds: 37));
    expect(clip.trimEnd, const Duration(seconds: 60));
    // The confirmation line stands in the section, and the
    // list retired with the trim it described.
    await scrollPanelTo(
      tester,
      find.text('Trim set to the loud moment.'),
    );
    expect(find.text('Trim set to the loud moment.'), findsOneWidget);
    expect(find.text(firstRow), findsNothing);
    expect(find.text(secondRow), findsNothing);

    // ONE undo brings back the exact project the tap found —
    // proof the tap spent exactly one undo step.
    state.undo();
    expect(identical(state.project, before), isTrue);
  });

  testWidgets('Loud moments: a flat clip answers with the '
      'plain empty line', (tester) async {
    final state = seededState();
    // The canned scan: sixty seconds at one level — no peak
    // stands above the usual loudness.
    final finder = FakeMomentFinder(
      series: List<double>.filled(60, -45),
    );
    await pumpEditor(tester, state, finder);
    await runFind(tester);

    // The honest empty answer, and no rows.
    await scrollPanelTo(
      tester,
      find.text('No loud moments found in this clip.'),
    );
    expect(
      find.text('No loud moments found in this clip.'),
      findsOneWidget,
    );
    expect(find.textContaining('louder than usual'), findsNothing);
  });

  testWidgets('Loud moments: switching clips retires the '
      'list', (tester) async {
    // Two clips; the scan belongs to the first.
    final state = EditorState();
    final a = state.makeClip(
      sourcePath: '/tmp/a.mp4',
      fileName: 'a.mp4',
      sourceDuration: const Duration(seconds: 60),
      sourceWidth: 1280,
      sourceHeight: 720,
    );
    final b = state.makeClip(
      sourcePath: '/tmp/b.mp4',
      fileName: 'b.mp4',
      sourceDuration: const Duration(seconds: 60),
      sourceWidth: 1280,
      sourceHeight: 720,
    );
    state.addClips([a, b]);
    state.selectClip(a.id);
    final finder = FakeMomentFinder(series: loudSeries());
    await pumpEditor(tester, state, finder);
    await runFind(tester);
    await scrollPanelTo(tester, find.text(firstRow));
    expect(find.text(firstRow), findsOneWidget);

    // Switch to the other clip: the list described clip A's
    // window and must not stand under clip B.
    state.selectClip(b.id);
    await tester.pump();
    expect(find.text(firstRow), findsNothing);
    expect(find.text(secondRow), findsNothing);
    expect(find.text('Found 2 loud moments'), findsNothing);
    // The section itself is live for the new clip.
    await scrollPanelTo(tester, find.text('Find loud moments'));
    expect(find.text('Find loud moments'), findsOneWidget);
  });

  testWidgets('Loud moments: re-trimming the clip retires '
      'the list', (tester) async {
    final state = seededState();
    final finder = FakeMomentFinder(series: loudSeries());
    await pumpEditor(tester, state, finder);
    await runFind(tester);
    await scrollPanelTo(tester, find.text(firstRow));
    expect(find.text(firstRow), findsOneWidget);

    // Re-trim the clip by hand: the moments were measured
    // against the old window and no longer line up.
    state.setTrim(
      state.project.clips.single.id,
      trimStart: const Duration(seconds: 5),
    );
    await tester.pump();
    expect(find.text(firstRow), findsNothing);
    expect(find.text(secondRow), findsNothing);
    expect(find.text('Found 2 loud moments'), findsNothing);
  });

  testWidgets('Loud moments: a failed scan shows ffmpeg\u2019s '
      'real reason', (tester) async {
    final state = seededState();
    // The canned failure, in the real finder's words.
    final finder = FakeMomentFinder(
      error: Exception(
        'ffmpeg could not listen to the clip: no such file',
      ),
    );
    await pumpEditor(tester, state, finder);
    await runFind(tester);
    await tester.pump(const Duration(milliseconds: 800));

    // The snackbar carries the failure's own words.
    expect(
      find.textContaining('Could not listen to this clip'),
      findsOneWidget,
    );
    expect(find.textContaining('no such file'), findsOneWidget);
    // And nothing was trimmed or listed.
    expect(state.project.clips.single.trimStart, Duration.zero);
    expect(find.textContaining('louder than usual'), findsNothing);
  });

  testWidgets('Loud moments: a clip with no sound is refused '
      'in plain words', (tester) async {
    // A clip the probe found no audio track in.
    final state = seededState(hasAudio: false);
    await pumpEditor(tester, state, FakeMomentFinder());

    // The plain answer — and no Find button.
    await scrollPanelTo(tester, find.text('Loud moments'));
    expect(
      find.text('This clip has no sound to check for loud moments.'),
      findsOneWidget,
    );
    expect(find.text('Find loud moments'), findsNothing);
  });
}
