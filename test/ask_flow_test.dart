// ask_flow_test.dart — WAVE 77: Ask routing, driven
// through the real editor and the real shell with the
// fake seams.
//
// The editor half: the header's Ask button opens the
// sheet; a confirmed job lands in the REAL flow —
// the Perfect Cuts sheet stands, the Auto Captions
// sheet stands, the Auto SFX sheet stands, the
// Captions and Audio panels open — and Undo runs in
// place against the real state. A job whose flow
// cannot run (Perfect Cuts with no clip selected)
// speaks its refusal instead of opening nothing.
//
// The ride-in half: an intent handed to the editor
// as it opens (the Home shell's route for project
// jobs) runs without the sheet being touched.
//
// The shell half: Home's Ask door opens the sheet;
// PlayCut routes straight to the Clipper screen, and
// a project job with no project yet stands with its
// reason instead of a "Do it".

import 'dart:io';

import 'package:editor/main.dart';
import 'package:editor/models/ask_commands.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/clipper_screen.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Pumps a fixed stretch of frames instead of
// pumpAndSettle (the panel tests' bounded pump: the
// editor's preview spinner never settles).
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// An editor state holding one 40-second clip,
// selected, with captions standing inside it (the
// Perfect Cuts tests' seed, mirrored).
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts.
  final clip = state.makeClip(
    sourcePath: '/tmp/test_clip.mp4',
    fileName: 'test_clip.mp4',
    sourceDuration: const Duration(seconds: 40),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // Put it on the timeline (this also selects it).
  state.addClips([clip]);
  // The captions, as Auto Captions would have stored
  // them.
  state.setCaptions(
    const CaptionSettings(
      enabled: true,
      lines: [
        CaptionLine(
          startSeconds: 2,
          endSeconds: 5,
          text: 'welcome back to the channel everyone',
        ),
      ],
    ),
  );
  return state;
}

// Pumps the editor open on [state] with the fake
// seams every Ask flow needs.
Future<void> openEditor(
  WidgetTester tester,
  EditorState state,
  Directory fakeDir, {
  AskIntent? initialAskIntent,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        state: state,
        keyValueStore: MemoryKeyValueStore(),
        thumbnailService: FakeThumbnailService(),
        filterPreviewService: FakeFilterPreviewService(),
        silenceFinder: FakeSilenceFinder(),
        captionRecognizer: FakeCaptionRecognizer(),
        momentFinder: FakeMomentFinder(
          series: List<double>.filled(20, -30),
        ),
        sfxService: FakeSfxService(fakeDir),
        fileExists: (_) => true,
        initialAskIntent: initialAskIntent,
      ),
    ),
  );
  await pumpFrames(tester);
}

// Opens the editor's Ask sheet from its header
// button.
Future<void> openAsk(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('header-ask')));
  await pumpFrames(tester);
  expect(find.byKey(const ValueKey<String>('ask-sheet')), findsOneWidget);
}

// Types [text] into the sheet, asks, and confirms
// with Do it.
Future<void> askAndDo(WidgetTester tester, String text) async {
  await tester.enterText(
    find.byKey(const ValueKey<String>('ask-input')),
    text,
  );
  await tester.tap(find.byKey(const ValueKey<String>('ask-submit')));
  await pumpFrames(tester);
  // The confirm card stands (the flow tests only ask
  // for runnable jobs).
  expect(find.byKey(const ValueKey<String>('ask-match')), findsOneWidget);
  // Do it — scrolled into view first: the card can
  // stand below the sheet's fold.
  final doIt = find.byKey(const ValueKey<String>('ask-do-it'));
  await tester.scrollUntilVisible(
    doIt,
    80,
    scrollable: find
        .descendant(
          of: find.byKey(const ValueKey<String>('ask-sheet')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(doIt);
  await tester.pump();
  await tester.tap(doIt);
  await pumpFrames(tester);
  // The sheet is gone — the real flow owns the
  // screen now.
  expect(find.byKey(const ValueKey<String>('ask-sheet')), findsNothing);
}

void main() {
  // A temp folder for the sound fakes' dummy files.
  late Directory fakeDir;
  setUp(() {
    fakeDir = Directory.systemTemp.createTempSync('ask_flow_');
  });
  tearDown(() {
    fakeDir.deleteSync(recursive: true);
  });

  testWidgets('Ask routes "remove the pauses" into the real '
      'Perfect Cuts sheet', (tester) async {
    await openEditor(tester, seededState(), fakeDir);
    await openAsk(tester);
    await askAndDo(tester, 'remove the pauses');
    // The real review sheet stands.
    expect(
      find.byKey(const ValueKey<String>('perfect-cuts-sheet')),
      findsOneWidget,
    );
  });

  testWidgets('Ask routes "add captions" into the real Auto '
      'Captions sheet', (tester) async {
    await openEditor(tester, seededState(), fakeDir);
    await openAsk(tester);
    await askAndDo(tester, 'add captions');
    // The real listening sheet stands.
    expect(
      find.byKey(const ValueKey<String>('auto-captions-sheet')),
      findsOneWidget,
    );
  });

  testWidgets('Ask routes "sounds at the good moments" into '
      'the real Auto SFX sheet', (tester) async {
    await openEditor(tester, seededState(), fakeDir);
    await openAsk(tester);
    await askAndDo(tester, 'put sounds at the good moments');
    // The real review sheet stands.
    expect(
      find.byKey(const ValueKey<String>('auto-sfx-sheet')),
      findsOneWidget,
    );
  });

  testWidgets('Ask routes "edit the captions" into the Captions '
      'panel and "make it louder" into the Audio panel',
      (tester) async {
    await openEditor(tester, seededState(), fakeDir);
    // Captions first.
    await openAsk(tester);
    await askAndDo(tester, 'edit the captions');
    expect(
      find.byKey(const ValueKey<String>('captions-panel-scroll')),
      findsOneWidget,
    );
    // Then volume: the Audio panel replaces it.
    await openAsk(tester);
    await askAndDo(tester, 'make it louder');
    expect(
      find.byKey(const ValueKey<String>('audio-panel-scroll')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('captions-panel-scroll')),
      findsNothing,
    );
  });

  testWidgets('Ask runs Undo in place against the real state',
      (tester) async {
    // The seeded state: the captions edit stands to
    // be undone.
    final state = seededState();
    expect(state.project.captions.enabled, isTrue);
    await openEditor(tester, state, fakeDir);
    await openAsk(tester);
    // Ask for the undo and do it: in place, so the
    // sheet stays and reports.
    await tester.enterText(
      find.byKey(const ValueKey<String>('ask-input')),
      'undo that',
    );
    await tester.tap(find.byKey(const ValueKey<String>('ask-submit')));
    await pumpFrames(tester);
    final doIt = find.byKey(const ValueKey<String>('ask-do-it'));
    await tester.ensureVisible(doIt);
    await tester.pump();
    await tester.tap(doIt);
    await pumpFrames(tester);
    // The outcome stands in the sheet, and the real
    // state lost its last change (the captions).
    expect(find.byKey(const ValueKey<String>('ask-status')), findsOneWidget);
    expect(find.textContaining('Undone'), findsOneWidget);
    expect(state.project.captions.enabled, isFalse);
    expect(state.canRedo, isTrue);
  });

  testWidgets('Ask speaks its refusal when the flow cannot run: '
      'Perfect Cuts with no clip selected', (tester) async {
    // An empty editor: nothing is selected.
    await openEditor(tester, EditorState(), fakeDir);
    await openAsk(tester);
    await askAndDo(tester, 'remove the pauses');
    // No sheet opened; the refusal stands as a
    // snackbar in plain words.
    expect(
      find.byKey(const ValueKey<String>('perfect-cuts-sheet')),
      findsNothing,
    );
    expect(
      find.text('Select a clip on the timeline first \u2014 '
          'Perfect Cuts reviews the selected clip.'),
      findsOneWidget,
    );
  });

  testWidgets('an intent riding in from Home runs as the editor '
      'opens', (tester) async {
    // The shell's route: the editor opens with the
    // intent, no sheet is touched.
    await openEditor(
      tester,
      seededState(),
      fakeDir,
      initialAskIntent: AskIntent.perfectCuts,
    );
    // The real review sheet stands on its own.
    expect(
      find.byKey(const ValueKey<String>('perfect-cuts-sheet')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('ask-sheet')), findsNothing);
  });

  // Pumps the real app (the Clipper tests' shape) and
  // opens Home's Ask sheet from its door.
  Future<void> openShellAsk(WidgetTester tester) async {
    await tester.pumpWidget(EditorApp(
      keyValueStore: MemoryKeyValueStore(),
      thumbnailService: FakeThumbnailService(),
      filterPreviewService: FakeFilterPreviewService(),
      clipperSource: FakeClipperSource(fakeDir),
    ));
    await tester.pumpAndSettle();
    // Home carries the Ask door.
    await tester.ensureVisible(find.byKey(const ValueKey('home-ask')));
    await tester.pumpAndSettle();
    expect(find.text('Say the job in plain words'), findsOneWidget);
    // Open the door: the sheet stands in the shell.
    await tester.tap(find.byKey(const ValueKey('home-ask')));
    await pumpFrames(tester);
    expect(find.byKey(const ValueKey<String>('ask-sheet')), findsOneWidget);
  }

  testWidgets('on Home, a project job with no project yet stands '
      'with its reason', (tester) async {
    await openShellAsk(tester);
    // The Perfect Cuts row: choosing it shows the
    // reason instead of a Do it.
    final perfectRow =
        find.byKey(const ValueKey<String>('ask-command-perfectCuts'));
    await tester.scrollUntilVisible(
      perfectRow,
      80,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey<String>('ask-sheet')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(perfectRow);
    await tester.pump();
    await tester.tap(perfectRow);
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('ask-unavailable')),
      findsOneWidget,
    );
    expect(find.textContaining('You have no project yet'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('ask-do-it')), findsNothing);
  });

  testWidgets('on Home, Ask routes PlayCut to the Clipper screen',
      (tester) async {
    await openShellAsk(tester);
    // Ask for a clip from a link and do it.
    await tester.enterText(
      find.byKey(const ValueKey<String>('ask-input')),
      'clip a video from a link',
    );
    await tester.tap(find.byKey(const ValueKey<String>('ask-submit')));
    await pumpFrames(tester);
    // The confirm card stands, naming PlayCut.
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('ask-match-line')))
          .data,
      contains('PlayCut'),
    );
    // Do it — scrolled into view first: the card can
    // stand below the sheet's fold.
    final doIt = find.byKey(const ValueKey<String>('ask-do-it'));
    await tester.scrollUntilVisible(
      doIt,
      80,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey<String>('ask-sheet')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(doIt);
    await tester.pump();
    await tester.tap(doIt);
    await pumpFrames(tester);
    // The Clipper screen itself opened.
    expect(find.byType(ClipperScreen), findsOneWidget);
  });
}
