// export_shelf_test.dart — widget tests for the Export shelf
// (wave 14 of v2.2.0): the draft / GIF / audio-only buttons in
// the Export panel and the "Export this clip" button in the Trim
// panel.
//
// The flows under test run through FakeFfmpegRunner (dummy bytes,
// no real render — its recorded argument lists are asserted, so
// the panel is proven to ask the builder for the right command)
// and a mocked "editor/media" channel (the recorded calls prove
// each file was delivered through the right saver under the
// right kind of name). The real async flows are driven with
// runAsync polling, like the TikTok test.

import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The channel the whole flow talks to (name matches
// media_saver.dart and MainActivity.kt).
const MethodChannel _channel = MethodChannel('editor/media');

// Builds an editor state holding one clip of [seconds] seconds,
// the way the import flow would have produced it — the file does
// not need to exist: the fake runner never reads it and the
// preview player fails quietly.
EditorState seededState({int seconds = 10}) {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts.
  final clip = state.makeClip(
    sourcePath: '/tmp/shelf_test_clip.mp4',
    fileName: 'shelf_test_clip.mp4',
    sourceDuration: Duration(seconds: seconds),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // Put it on the timeline (this also selects it).
  state.addClips([clip]);
  return state;
}

// The Scrollable inside the tool line, addressed via the row's
// key (the screen has several Scrollables; the default lookup
// would be ambiguous).
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// The label of one tool inside the tool line. A tool's name can
// also appear as a panel header, so taps aim inside the line.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// The Export panel's own scroll view, addressed via its key.
Finder exportPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('export-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// The Trim panel's own scroll view, addressed via its key.
Finder trimPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('trim-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

void main() {
  // A test binding is required to talk to the mock binary messenger.
  TestWidgetsFlutterBinding.ensureInitialized();

  // Where mock handlers are registered (and cleared after each test).
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    // Remove the mock so no handler leaks into the next test.
    messenger.setMockMethodCallHandler(_channel, null);
  });

  // Installs the mock Android side for one test: every save
  // succeeds and answers a plausible location for its album.
  // Every call is recorded in the returned list for assertions.
  List<MethodCall> mockMediaSide() {
    // Every channel call the app makes, in order.
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'saveToGallery':
          // A video delivery (export, draft, or single clip).
          return 'Movies/Editor/${call.arguments['name']}';
        case 'saveImageToGallery':
          // A picture delivery (here: the GIF export).
          return 'Pictures/Editor/${call.arguments['name']}';
        case 'saveAudioToGallery':
          // The audio-only delivery.
          return 'Music/Editor/${call.arguments['name']}';
        default:
          // Shares and anything else: success, nothing to say.
          return null;
      }
    });
    return calls;
  }

  // Taps [tapTarget], then polls (in real async, like the TikTok
  // test) until [waitTarget] stands on screen — the shape every
  // export flow here needs, because the render + save chain runs
  // on real futures the fake-async zone cannot advance.
  Future<void> tapAndWait(
    WidgetTester tester,
    Finder tapTarget,
    Finder waitTarget,
  ) async {
    await tester.runAsync(() async {
      await tester.tap(tapTarget);
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (waitTarget.evaluate().isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    // One last pump in the test zone so the found state settles.
    await tester.pump();
  }

  // Pumps the editor with the fake engine and runs a full main
  // export, ending with the Export panel open and its Share /
  // Post to TikTok buttons standing (the shelf lives under them).
  Future<FakeFfmpegRunner> pumpEditorAndExport(
    WidgetTester tester, {
    int seconds = 10,
  }) async {
    // The fake engine, kept for its recorded argument lists.
    final runner = FakeFfmpegRunner();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: seededState(seconds: seconds),
          runner: runner,
          thumbnailService: FakeThumbnailService(),
        ),
      ),
    );
    await tester.pump();
    // The main export, through the header button.
    await tapAndWait(
      tester,
      find.byKey(const ValueKey<String>('header-export')),
      find.byKey(const ValueKey<String>('post-to-tiktok')),
    );
    return runner;
  }

  testWidgets('Export panel: the shelf stands under the main export '
      'with its small print', (tester) async {
    mockMediaSide();
    await pumpEditorAndExport(tester);

    // The three shelf buttons, found by scrolling the panel.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('export-draft')),
      60,
      scrollable: exportPanelScrollable(),
    );
    expect(find.text('Export draft (fast, half size)'), findsOneWidget);
    // The draft's small print, exactly as promised.
    expect(
      find.text(
        'Half size and faster — for checking and sharing quickly. '
        'Use Export for the final video.',
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('export-gif')),
      60,
      scrollable: exportPanelScrollable(),
    );
    expect(find.text('Export as GIF'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('export-audio-only')),
      60,
      scrollable: exportPanelScrollable(),
    );
    expect(find.text('Save audio only'), findsOneWidget);
    // The audio shelf's small print.
    expect(
      find.text(
        'Just the sound — the music and everything mixed in '
        '— saved as an audio file in the Music/Editor album.',
      ),
      findsOneWidget,
    );
    // A 10-second project never meets the GIF cap: no warning.
    expect(
      find.text('GIFs are short — only the first 20 seconds are used.'),
      findsNothing,
    );
  });

  testWidgets('Export panel: a long project is told about the GIF '
      'cap before export', (tester) async {
    mockMediaSide();
    // A 30-second project: past the GIF's 20-second cap.
    await pumpEditorAndExport(tester, seconds: 30);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('export-gif')),
      60,
      scrollable: exportPanelScrollable(),
    );
    // The limit is printed on the shelf, before any GIF export.
    expect(
      find.text('GIFs are short — only the first 20 seconds are used.'),
      findsOneWidget,
    );
  });

  testWidgets('Export draft: renders halved + ultrafast and saves '
      'under a Draft name', (tester) async {
    final calls = mockMediaSide();
    final runner = await pumpEditorAndExport(tester);
    // The main export already used the runner once.
    expect(runner.calls.length, 1);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('export-draft')),
      60,
      scrollable: exportPanelScrollable(),
    );
    await tapAndWait(
      tester,
      find.byKey(const ValueKey<String>('export-draft')),
      find.text(
        'Draft saved to your Gallery — look in the album Movies/Editor',
      ),
    );

    // The draft render was asked for: the fastest preset, and the
    // fit at half the project's 1080x1920 canvas.
    expect(runner.calls.length, 2);
    final draftArgs = runner.calls[1];
    expect(draftArgs, containsAllInOrder(['-preset', 'ultrafast']));
    final graph = draftArgs[draftArgs.indexOf('-filter_complex') + 1];
    expect(graph, contains('scale=540:960'));
    // It was delivered as a video, under a Draft name.
    final saves = calls.where((c) => c.method == 'saveToGallery').toList();
    expect(saves.length, 2);
    final draftName = saves[1].arguments['name'] as String;
    expect(draftName, startsWith('Editor_Draft_'));
    expect(draftName, endsWith('.mp4'));
    // And the result box says where it went.
    expect(
      find.text(
        'Draft saved to your Gallery — look in the album Movies/Editor',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Export as GIF: palettised render, saved as a .gif '
      'through the image route', (tester) async {
    final calls = mockMediaSide();
    final runner = await pumpEditorAndExport(tester);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('export-gif')),
      60,
      scrollable: exportPanelScrollable(),
    );
    await tapAndWait(
      tester,
      find.byKey(const ValueKey<String>('export-gif')),
      find.text(
        'GIF saved to your Gallery — look in the album Pictures/Editor',
      ),
    );

    // The GIF render was asked for: the palette stage is in its
    // graph and only the GIF stream is mapped.
    expect(runner.calls.length, 2);
    final gifArgs = runner.calls[1];
    final graph = gifArgs[gifArgs.indexOf('-filter_complex') + 1];
    expect(graph, contains('palettegen'));
    expect(graph, contains('paletteuse'));
    expect(gifArgs, containsAllInOrder(['-map', '[gifout]']));
    // Delivered through the IMAGE save, under a .gif name.
    final imageSaves =
        calls.where((c) => c.method == 'saveImageToGallery').toList();
    expect(imageSaves.length, 1);
    expect(
      imageSaves.single.arguments['name'] as String,
      endsWith('.gif'),
    );
    // A GIF is not a video: the Share / Post to TikTok buttons
    // are NOT pointed at it — they left with the new export.
    expect(
      find.byKey(const ValueKey<String>('post-to-tiktok')),
      findsNothing,
    );
  });

  testWidgets('Save audio only: the audio graph, saved as an .m4a '
      'to the Music album', (tester) async {
    final calls = mockMediaSide();
    final runner = await pumpEditorAndExport(tester);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('export-audio-only')),
      60,
      scrollable: exportPanelScrollable(),
    );
    await tapAndWait(
      tester,
      find.byKey(const ValueKey<String>('export-audio-only')),
      find.text('Audio saved — look in the album Music/Editor'),
    );

    // The audio-only render was asked for: AAC out, the picture
    // sunk, only the audio label mapped.
    expect(runner.calls.length, 2);
    final audioArgs = runner.calls[1];
    final graph = audioArgs[audioArgs.indexOf('-filter_complex') + 1];
    expect(graph, contains('[vout]nullsink'));
    expect(audioArgs, containsAllInOrder(['-c:a', 'aac']));
    expect(audioArgs, containsAllInOrder(['-map', '[aout]']));
    expect(audioArgs, isNot(contains('[vout]')));
    // Delivered through the audio save, under an Audio .m4a name.
    final audioSaves =
        calls.where((c) => c.method == 'saveAudioToGallery').toList();
    expect(audioSaves.length, 1);
    final audioName = audioSaves.single.arguments['name'] as String;
    expect(audioName, startsWith('Editor_Audio_'));
    expect(audioName, endsWith('.m4a'));
    // The result box names the Music album.
    expect(
      find.text('Audio saved — look in the album Music/Editor'),
      findsOneWidget,
    );
  });

  testWidgets('Trim panel: Export this clip renders the one clip '
      'and says what rides along', (tester) async {
    final calls = mockMediaSide();
    // The fake engine, kept for its recorded argument lists.
    final runner = FakeFfmpegRunner();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: seededState(),
          runner: runner,
          thumbnailService: FakeThumbnailService(),
        ),
      ),
    );
    await tester.pump();

    // Open the Trim tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Trim'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Trim'));
    await tester.pump();
    await tester.tap(toolLabel('Trim'));
    await tester.pump();

    // The button and its small print, at the panel's foot.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('export-this-clip')),
      60,
      scrollable: trimPanelScrollable(),
    );
    expect(find.text('Export this clip'), findsOneWidget);
    expect(
      find.textContaining('Just this clip, with its own fixes'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Title, sticker and music are not included.'),
      findsOneWidget,
    );

    // Tap it: the render reports in the Export panel.
    await tapAndWait(
      tester,
      find.byKey(const ValueKey<String>('export-this-clip')),
      find.text(
        'Clip saved to your Gallery — look in the album Movies/Editor',
      ),
    );

    // Exactly one render, with exactly ONE input — the clip alone.
    expect(runner.calls.length, 1);
    final clipArgs = runner.calls.single;
    expect(clipArgs.where((a) => a == '-i').length, 1);
    expect(clipArgs, contains('/tmp/shelf_test_clip.mp4'));
    // Delivered as a video, under a Clip name.
    final saves = calls.where((c) => c.method == 'saveToGallery').toList();
    expect(saves.length, 1);
    final clipName = saves.single.arguments['name'] as String;
    expect(clipName, startsWith('Editor_Clip_'));
    expect(clipName, endsWith('.mp4'));
  });
}
