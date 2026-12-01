// export_queue_panel_test.dart — widget tests for the Export
// panel's QUEUE (v2.2.0 wave 36), over the export presets
// panel tests' scaffolding (a fake runner, the gallery test
// double):
//
//   1. Jobs line up from the current selection (a preset job
//      and a plain job), a row's ✕ takes its job back out, and
//      "Export all" runs each job through the single export's
//      own path — the preset job renders the preset's graph
//      and pattern name, the plain job today's export — then
//      empties the queue and speaks the summary.
//   2. The same preset queued twice: the second file of the
//      run wears " (2)" in its Gallery name.
//   3. A job whose render fails STAYS in the queue wearing
//      ffmpeg's real error, the job behind it still runs and
//      saves, and the summary counts one saved, one failed.

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A runner that fails any command whose text carries
// [marker] — with ffmpeg-style real error words — and runs
// everything else exactly like the fake runner (dummy file,
// success). It lets one queued job fail while the jobs around
// it succeed, on the graph the job's preset produces.
class FailOnMarkerRunner extends FakeFfmpegRunner {
  FailOnMarkerRunner(this.marker);

  // The text a failing command must contain (a scale only the
  // failing job's preset asks for).
  final String marker;

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    if (arguments.join(' ').contains(marker)) {
      // The call still counts — the job DID reach the engine.
      calls.add(arguments);
      return ExportResult(
        success: false,
        outputPath: outputPath,
        errorMessage: 'fake ffmpeg boom',
      );
    }
    return super.run(
      arguments,
      outputPath: outputPath,
      totalDuration: totalDuration,
      onProgress: onProgress,
    );
  }
}

void main() {
  // Every call the editor made on the media channel, in order
  // (the export presets panel tests' gallery mock).
  final galleryCalls = <MethodCall>[];

  setUp(() {
    galleryCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('editor/media'),
      (call) async {
        galleryCalls.add(call);
        return switch (call.method) {
          'saveToGallery' =>
            'Movies/Editor/${(call.arguments as Map)['name']}',
          'saveImageToGallery' =>
            'Pictures/Editor/${(call.arguments as Map)['name']}',
          'saveAudioToGallery' =>
            'Music/Editor/${(call.arguments as Map)['name']}',
          'cacheDirPath' => '/tmp/editor-test-cache',
          _ => null,
        };
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('editor/media'),
      null,
    );
  });

  // One ready-to-edit clip on the timeline (the presets panel
  // tests' helper shape).
  Clip makeClip(String path) {
    return Clip(
      id: path,
      sourcePath: path,
      fileName: path.split('/').last,
      sourceDuration: const Duration(seconds: 10),
      trimStart: Duration.zero,
      trimEnd: const Duration(seconds: 2),
      sourceWidth: 1920,
      sourceHeight: 1080,
    );
  }

  // A landscape project in the editor, canvas set to 16:9 —
  // the TikTok built-in's tall canvas then visibly differs
  // from the project's own in the rendered graph.
  EditorState seededLandscapeState() {
    final state = EditorState();
    state.addClips([makeClip('/videos/a.mp4')]);
    state.setCanvas(CanvasPreset.landscape169);
    return state;
  }

  // Pumps the editor over [state] with [runner] and the
  // in-memory kv (the presets panel tests' shape).
  Future<void> pumpEditor(
    WidgetTester tester,
    EditorState state,
    FakeFfmpegRunner runner,
    MemoryKeyValueStore kv,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          runner: runner,
          keyValueStore: kv,
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          scopeService: FakeScopeService(),
        ),
      ),
    );
    await tester.pump();
  }

  // Taps [finder] and pumps (inside a real-async zone, where
  // the fake runner's real timers live) until [target] appears
  // or the deadline passes.
  Future<void> tapAndWait(
    WidgetTester tester,
    Finder finder,
    Finder target,
  ) async {
    await tester.runAsync(() async {
      await tester.tap(finder);
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (tester.any(target) == false &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    await tester.pump();
  }

  // Waits (real-async zone) until [target] exists — the
  // summary line a queue run ends with, a row a queue add
  // lands — then pumps once more so the panel settles.
  Future<void> waitFor(WidgetTester tester, Finder target) async {
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (tester.any(target) == false &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    await tester.pump();
  }

  // The filter graph of the runner's [index]-th command.
  String graphAt(FakeFfmpegRunner runner, int index) {
    final args = runner.calls[index];
    return args[args.indexOf('-filter_complex') + 1];
  }

  // Every display name the gallery was asked to save a video
  // under, in call order.
  List<String> savedVideoNames() {
    return [
      for (final call in galleryCalls)
        if (call.method == 'saveToGallery')
          (call.arguments as Map)['name'] as String,
    ];
  }

  // Waits (real-async zone) until [count] videos have been
  // DELIVERED to the gallery (a render reaching the runner is
  // not the export finishing — see the presets panel tests).
  Future<void> waitForSaves(WidgetTester tester, int count) async {
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (savedVideoNames().length < count &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    await tester.pump();
  }

  // Scrolls the Export panel until [finder] is visible (the
  // presets panel tests' own lookup).
  Future<void> scrollPanelTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(
              const ValueKey<String>('export-panel-scroll'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump();
  }

  // Opens the Export panel the way the presets tests do: the
  // header button exports once (plain) and opens the panel.
  Future<void> openPanel(WidgetTester tester) async {
    await tapAndWait(
      tester,
      find.byKey(const ValueKey<String>('header-export')),
      find.byKey(const ValueKey<String>('post-to-tiktok')),
    );
    await waitForSaves(tester, 1);
  }

  // Today's date stamp, as the preset patterns write it.
  String todayStamp() {
    final today = DateTime.now();
    return '${today.year}${today.month.toString().padLeft(2, '0')}'
        '${today.day.toString().padLeft(2, '0')}';
  }

  testWidgets(
      'jobs line up from the selection, a row ✕ removes its job, '
      'and Export all runs each job through its own preset',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final runner = FakeFfmpegRunner();
    final kv = MemoryKeyValueStore();
    final state = seededLandscapeState();
    await pumpEditor(tester, state, runner, kv);
    await openPanel(tester);
    expect(runner.calls, hasLength(1));

    // Select "For TikTok" and line it up: a row appears
    // wearing the preset's name.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.pump();
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('queue-add')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('queue-add')));
    await tester.pump();
    expect(find.text('Export all (1)'), findsOneWidget);

    // Deselect and line up the plain export too.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.pump();
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('queue-add')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('queue-add')));
    await tester.pump();
    expect(find.text('Plain export'), findsOneWidget);
    expect(find.text('Export all (2)'), findsOneWidget);
    // The queue's promise stands under the section.
    expect(
      find.text(
        'Exports run one by one. Each is saved to your Gallery '
        'with its own name.',
      ),
      findsOneWidget,
    );

    // The plain row's ✕ takes its job back out…
    final plainRow = find.ancestor(
      of: find.text('Plain export'),
      matching: find.byType(Row),
    );
    await tester.tap(
      find.descendant(of: plainRow, matching: find.byIcon(Icons.close)),
    );
    await tester.pump();
    expect(find.text('Plain export'), findsNothing);
    expect(find.text('Export all (1)'), findsOneWidget);

    // …and the plain export lines up again for the run.
    await tester.tap(find.byKey(const ValueKey<String>('queue-add')));
    await tester.pump();
    expect(find.text('Plain export'), findsOneWidget);
    expect(find.text('Export all (2)'), findsOneWidget);

    // Run the queue: both jobs render and save, in line-up
    // order — the TikTok job first, the plain job second.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('queue-export-all')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('queue-export-all')),
    );
    await waitFor(tester, find.text('Done — 2 saved, 0 failed.'));
    await waitForSaves(tester, 3);
    expect(runner.calls, hasLength(3));
    // The TikTok job rendered THROUGH its preset — the tall
    // canvas and the even-out stage — and was named by its
    // pattern, exactly like a hand-tapped preset export.
    expect(graphAt(runner, 1), contains('scale=1080:1920'));
    expect(graphAt(runner, 1), contains('loudnorm'));
    expect(
      savedVideoNames()[1],
      'My_Project_For_TikTok_${todayStamp()}.mp4',
    );
    // The plain job is today's export: the project's own
    // canvas, no loudnorm, the dated name.
    expect(graphAt(runner, 2), contains('scale=1920:1080'));
    expect(graphAt(runner, 2), isNot(contains('loudnorm')));
    expect(savedVideoNames()[2], startsWith('Editor_'));
    // The queue emptied as its jobs finished.
    expect(find.text('Plain export'), findsNothing);
    expect(find.text('Export all (0)'), findsOneWidget);
    // The project itself was never touched by any of it.
    expect(state.project.canvas, CanvasPreset.landscape169);
    expect(state.project.evenOutLoudness, isFalse);
  });

  testWidgets(
      'the same preset queued twice: the run\u2019s second file '
      'wears " (2)"', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final runner = FakeFfmpegRunner();
    final kv = MemoryKeyValueStore();
    await pumpEditor(tester, seededLandscapeState(), runner, kv);
    await openPanel(tester);

    // Select "For TikTok" and line it up TWICE.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.pump();
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('queue-add')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('queue-add')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('queue-add')));
    await tester.pump();
    expect(find.text('Export all (2)'), findsOneWidget);

    // Run: both files land, the second wearing " (2)" before
    // its extension — the pattern names them alike, the run
    // tells them apart.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('queue-export-all')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('queue-export-all')),
    );
    await waitFor(tester, find.text('Done — 2 saved, 0 failed.'));
    await waitForSaves(tester, 3);
    final base = 'My_Project_For_TikTok_${todayStamp()}';
    expect(savedVideoNames()[1], '$base.mp4');
    expect(savedVideoNames()[2], '$base (2).mp4');
  });

  testWidgets(
      'a failing job stays with its real error, the job behind '
      'it still saves, and the summary counts both',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    // The TikTok job's graph — and only its graph — carries
    // the tall scale, so only its render fails.
    final runner = FailOnMarkerRunner('scale=1080:1920');
    final kv = MemoryKeyValueStore();
    await pumpEditor(tester, seededLandscapeState(), runner, kv);
    await openPanel(tester);

    // Line up the failing TikTok job first, the plain job
    // behind it.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.pump();
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('queue-add')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('queue-add')));
    await tester.pump();
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.pump();
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('queue-add')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('queue-add')));
    await tester.pump();
    expect(find.text('Export all (2)'), findsOneWidget);

    // Run the queue and wait for the summary.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('queue-export-all')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('queue-export-all')),
    );
    await waitFor(tester, find.text('Done — 1 saved, 1 failed.'));

    // The failure did NOT stop the run: both jobs reached the
    // engine (the header export plus the two jobs), and the
    // plain job behind the failure still saved.
    expect(runner.calls, hasLength(3));
    expect(savedVideoNames(), hasLength(2));
    expect(savedVideoNames().last, startsWith('Editor_'));

    // The failed job STAYS in the queue, wearing ffmpeg's
    // real error under its row; the saved job is gone.
    expect(find.text('Export all (1)'), findsOneWidget);
    expect(find.text('Plain export'), findsNothing);
    await scrollPanelTo(tester, find.text('fake ffmpeg boom'));
    expect(find.text('fake ffmpeg boom'), findsOneWidget);
  });
}
