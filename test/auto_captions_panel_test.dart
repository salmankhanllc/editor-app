// auto_captions_panel_test.dart — WAVE 68: the Auto
// captions flow, driven through the real screen with the
// fake listener: open the Captions panel, tap Auto
// captions, pick a language, Start — the heard cues land on
// the project as Clipper-look caption lines with their word
// timings, and the sheet closes with its announcement. The
// replace choice, the cancel and the named failure are
// driven the same way, and each leaves the stored captions
// exactly as it found them unless the listen finished.

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Builds an editor state holding one 10-second clip (the
// widget tests' seeded state, copied from the captions
// panel test: panels need a clip on the timeline).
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

// The segments the fake listener hears: one run of speech,
// three words with the recogniser's own timings.
const heardSegments = [
  RecognizedSegment(
    text: 'hello brave world',
    start: Duration.zero,
    end: Duration(seconds: 3),
    words: [
      RecognizedWord(
        word: 'hello',
        start: Duration.zero,
        end: Duration(seconds: 1),
      ),
      RecognizedWord(
        word: 'brave',
        start: Duration(seconds: 1),
        end: Duration(seconds: 2),
      ),
      RecognizedWord(
        word: 'world',
        start: Duration(seconds: 2),
        end: Duration(seconds: 3),
      ),
    ],
  ),
];

// The Scrollable inside the video tool line (the panel
// tests' helper, copied).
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

// Pumps a fixed stretch of frames (500ms of fake time)
// instead of pumpAndSettle: the editor's preview spinner
// schedules frames forever, so "settle" never comes on that
// screen — the panel tests' bounded pump, copied.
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

// Pumps the editor open on [state] with [recognizer] as its
// listener, and opens the Captions panel.
Future<void> openCaptionsPanel(
  WidgetTester tester,
  EditorState state,
  CaptionRecognizer recognizer,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        state: state,
        keyValueStore: MemoryKeyValueStore(),
        thumbnailService: FakeThumbnailService(),
        filterPreviewService: FakeFilterPreviewService(),
        captionRecognizer: recognizer,
      ),
    ),
  );
  await pumpFrames(tester);
  await openTool(tester, 'Captions');
}

// Opens the Auto captions sheet from the panel and waits
// for it to stand.
Future<void> openSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('captions-auto')));
  await pumpFrames(tester);
  expect(
    find.byKey(const ValueKey<String>('auto-captions-sheet')),
    findsOneWidget,
  );
}

// Scrolls inside the Captions panel until [finder] is on
// screen and ready to tap (the captions panel test's
// helper, copied — the style rows sit below the panel's
// height cap).
Future<void> revealInPanel(WidgetTester tester, Finder finder) async {
  // The panel's own scroll view.
  final scrollable = find
      .descendant(
        of: find.byKey(const ValueKey<String>('captions-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
  await tester.ensureVisible(finder);
  await pumpFrames(tester);
}

void main() {
  testWidgets('Auto captions: pick a language, listen, and '
      'the cues are stored in the Clipper look', (tester) async {
    // The editor state: one 10-second clip, captions untouched.
    final state = seededState();
    // The fake listener with its canned hearing.
    final recognizer = FakeCaptionRecognizer(segments: heardSegments);
    await openCaptionsPanel(tester, state, recognizer);
    await openSheet(tester);

    // The sheet stands: the promise, the clip's name, the
    // language picker with English chosen, and no replace
    // switch (there is nothing to replace yet).
    expect(
      find.text(
        'Cutroom listens to the selected clip on this phone '
        'and writes the captions for you. Nothing is uploaded.',
      ),
      findsOneWidget,
    );
    expect(find.text('Selected clip: test_clip.mp4'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('auto-captions-replace')),
      findsNothing,
    );
    final englishChip = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey<String>('auto-captions-language-english')),
    );
    expect(englishChip.selected, isTrue);

    // Pick Urdu: the chip takes the choice.
    await tester.tap(
      find.byKey(const ValueKey<String>('auto-captions-language-urdu')),
    );
    await pumpFrames(tester);
    final urduChip = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey<String>('auto-captions-language-urdu')),
    );
    expect(urduChip.selected, isTrue);

    // Start: the listen runs, the sheet closes, and the
    // announcement stands.
    await tester.tap(
      find.byKey(const ValueKey<String>('auto-captions-start')),
    );
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('auto-captions-sheet')),
      findsNothing,
    );
    expect(
      find.text(
        'Auto captions made 1 line. Tap any line to fix a word.',
      ),
      findsOneWidget,
    );

    // The ask: the clip's file, its whole used window (the
    // trim is the full 10 seconds), in Urdu.
    expect(recognizer.asks, hasLength(1));
    final ask = recognizer.asks.single;
    expect(ask.$1, '/tmp/test_clip.mp4');
    expect(ask.$2, Duration.zero);
    expect(ask.$3, const Duration(seconds: 10));
    expect(ask.$4, CaptionLanguage.urdu);

    // The stored captions: switched on, in the Clipper
    // look, one cue with the heard words and their timings.
    final captions = state.project.captions;
    expect(captions.enabled, isTrue);
    expect(captions.style.look, CaptionLook.clipper);
    expect(captions.lines, hasLength(1));
    final cue = captions.lines.single;
    expect(cue.text, 'hello brave world');
    expect(cue.startSeconds, 0);
    expect(cue.endSeconds, 3);
    expect(
      cue.words,
      const [
        CaptionWord(text: 'hello', startSeconds: 0, endSeconds: 1),
        CaptionWord(text: 'brave', startSeconds: 1, endSeconds: 2),
        CaptionWord(text: 'world', startSeconds: 2, endSeconds: 3),
      ],
    );
  });

  testWidgets('Auto captions: existing captions stay unless '
      'Replace is turned on', (tester) async {
    // The editor state with one hand-typed line already
    // standing.
    final state = seededState();
    state.setCaptions(
      const CaptionSettings(
        enabled: true,
        lines: [
          CaptionLine(startSeconds: 5, endSeconds: 7, text: 'old words'),
        ],
      ),
    );
    final recognizer = FakeCaptionRecognizer(segments: heardSegments);
    await openCaptionsPanel(tester, state, recognizer);
    await openSheet(tester);

    // The replace choice stands, off, with its meaning in
    // plain words.
    expect(
      find.byKey(const ValueKey<String>('auto-captions-replace')),
      findsOneWidget,
    );
    expect(
      find.text(
        'Off: your current captions stay, and the new ones '
        'are added with them.',
      ),
      findsOneWidget,
    );

    // Listen without replacing: the old line stays and the
    // new cue joins it (stored sorted — the cue at 0 first).
    await tester.tap(
      find.byKey(const ValueKey<String>('auto-captions-start')),
    );
    await pumpFrames(tester);
    var lines = state.project.captions.lines;
    expect(lines, hasLength(2));
    expect(lines[0].text, 'hello brave world');
    expect(lines[1].text, 'old words');

    // Again, this time with Replace on: only the new cue
    // stands afterwards.
    await openSheet(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('auto-captions-replace')),
    );
    await pumpFrames(tester);
    expect(
      find.text(
        'Your current captions will be replaced by the new ones.',
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('auto-captions-start')),
    );
    await pumpFrames(tester);
    lines = state.project.captions.lines;
    expect(lines, hasLength(1));
    expect(lines.single.text, 'hello brave world');
  });

  testWidgets('Auto captions: Cancel stops the listen and '
      'leaves the captions untouched', (tester) async {
    // The editor state: one clip, captions untouched.
    final state = seededState();
    // The fake listener hangs until cancelled, reporting
    // half progress first.
    final recognizer = FakeCaptionRecognizer(
      progress: const [0.5],
      waitForCancel: true,
    );
    await openCaptionsPanel(tester, state, recognizer);
    await openSheet(tester);

    // Start: the listen hangs — the progress bar stands at
    // half and the Cancel button is the way out.
    await tester.tap(
      find.byKey(const ValueKey<String>('auto-captions-start')),
    );
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('auto-captions-progress')),
      findsOneWidget,
    );
    expect(find.text('Listening… 50%'), findsOneWidget);

    // Cancel: the listen answers as cancelled, the sheet
    // says so in plain words, and Start stands ready again.
    await tester.tap(
      find.byKey(const ValueKey<String>('auto-captions-cancel')),
    );
    await pumpFrames(tester);
    expect(recognizer.cancelCalls, 1);
    expect(
      find.text(
        'Listening was cancelled — your captions were not changed.',
      ),
      findsOneWidget,
    );
    final start = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('auto-captions-start')),
    );
    expect(start.onPressed, isNotNull);

    // Nothing was stored: the captions are as they were.
    expect(state.project.captions.enabled, isFalse);
    expect(state.project.captions.lines, isEmpty);
  });

  testWidgets('Auto captions: a named failure is shown and '
      'nothing is stored', (tester) async {
    // The editor state: one clip, captions untouched.
    final state = seededState();
    // The fake listener fails with the not-downloaded
    // failure, in its plain words.
    final recognizer = FakeCaptionRecognizer(
      error: const CaptionRecognitionException(
        'languageNotDownloaded',
        'Urdu is not downloaded on this phone. Cutroom never '
        'downloads language packs — you can add Urdu in '
        'Android\u2019s speech settings, then try again.',
      ),
    );
    await openCaptionsPanel(tester, state, recognizer);
    await openSheet(tester);

    // Start in Urdu: the failure stands in the sheet, word
    // for word, and the sheet stays open to read it.
    await tester.tap(
      find.byKey(const ValueKey<String>('auto-captions-language-urdu')),
    );
    await pumpFrames(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('auto-captions-start')),
    );
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('auto-captions-sheet')),
      findsOneWidget,
    );
    expect(
      find.text(
        'Urdu is not downloaded on this phone. Cutroom never '
        'downloads language packs — you can add Urdu in '
        'Android\u2019s speech settings, then try again.',
      ),
      findsOneWidget,
    );
    // Nothing was stored.
    expect(state.project.captions.enabled, isFalse);
    expect(state.project.captions.lines, isEmpty);
  });

  testWidgets('Auto captions: a sped-up clip is refused in '
      'plain words', (tester) async {
    // The editor state: one clip at 2x speed.
    final state = EditorState();
    state.addClips([
      const Clip(
        id: 'fast',
        sourcePath: '/tmp/fast.mp4',
        fileName: 'fast.mp4',
        sourceDuration: Duration(seconds: 10),
        trimStart: Duration.zero,
        trimEnd: Duration(seconds: 10),
        speed: 2.0,
      ),
    ]);
    final recognizer = FakeCaptionRecognizer(segments: heardSegments);
    await openCaptionsPanel(tester, state, recognizer);
    await openSheet(tester);

    // The gate stands and Start is disabled — the listener
    // is never asked.
    expect(
      find.text(
        'Set the clip to plain 1x speed to make captions from it.',
      ),
      findsOneWidget,
    );
    final start = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('auto-captions-start')),
    );
    expect(start.onPressed, isNull);
    expect(recognizer.asks, isEmpty);
  });

  testWidgets('Captions panel: the Style choice writes the '
      'look and sleeps the standard rows under Clipper', (tester) async {
    // The editor state with captions already on (the style
    // rows live in the enabled section).
    final state = seededState();
    state.setCaptions(const CaptionSettings(enabled: true));
    final recognizer = FakeCaptionRecognizer();
    await openCaptionsPanel(tester, state, recognizer);

    // Standard stands: the background and colour rows are
    // there, as they have always been.
    expect(
      find.byKey(const ValueKey<String>('captions-background')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('captions-colour')),
      findsOneWidget,
    );

    // Choose Clipper in the Style row: the look is stored,
    // the note stands, and the standard rows sleep.
    final clipperSegment = find.descendant(
      of: find.byKey(const ValueKey<String>('captions-look')),
      matching: find.text('Clipper'),
    );
    await revealInPanel(tester, clipperSegment);
    await tester.tap(clipperSegment);
    await pumpFrames(tester);
    expect(state.project.captions.style.look, CaptionLook.clipper);
    expect(
      find.text(
        'Clipper style: white capitals with a black outline. '
        'The word being spoken turns yellow.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('captions-background')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('captions-colour')),
      findsNothing,
    );

    // Back to Standard: the rows return.
    final standardSegment = find.descendant(
      of: find.byKey(const ValueKey<String>('captions-look')),
      matching: find.text('Standard'),
    );
    await revealInPanel(tester, standardSegment);
    await tester.tap(standardSegment);
    await pumpFrames(tester);
    expect(state.project.captions.style.look, CaptionLook.standard);
    expect(
      find.byKey(const ValueKey<String>('captions-background')),
      findsOneWidget,
    );
  });
}
