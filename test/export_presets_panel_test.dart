// export_presets_panel_test.dart — widget tests for the Export
// panel's PRESETS row (v2.2.0 wave 27), over a fake runner and
// the gallery test double (the export_shelf_test scaffolding):
//
//   1. The row shows the three built-in chips and the delta
//      promise in plain words; with nothing selected, an export
//      is exactly today's export — the project's own canvas, no
//      loudnorm, the dated file name.
//   2. Selecting "For TikTok" and exporting again renders
//      THROUGH the preset: the tall canvas and the even-out
//      stage in the command, the file named by the preset's
//      pattern — while the PROJECT's own settings stay exactly
//      as they were. Deselecting restores today's export.
//   3. "Save current as preset" captures the panel's current
//      choices into a stored user preset (chip appears, the
//      store holds it, the new preset is selected), and a long
//      press on the user chip deletes it after a confirm —
//      while the built-ins, being data, are still all there.

import 'dart:convert';

import 'package:editor/models/clip.dart';
import 'package:editor/models/export_preset.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/export_preset_store.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  // Every call the editor made on the media channel, in order.
  final galleryCalls = <MethodCall>[];

  // The gallery channel mock (the export shelf tests' shape):
  // every save succeeds and answers a plausible location for
  // its album — the saver treats a missing answer as a failed
  // save, so the location strings matter — and each call is
  // recorded for the assertions below.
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

  // One ready-to-edit clip on the timeline (the export shelf
  // tests' own helper shape): 10 seconds of 1080p source,
  // trimmed to its first 2 seconds.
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

  // A landscape project in the editor, canvas set to 16:9: the
  // TikTok built-in's tall canvas then visibly differs from the
  // project's own (the seeded default is already 9:16, which
  // would make the preset's effect invisible in the graph).
  EditorState seededLandscapeState() {
    final state = EditorState();
    final clip = makeClip('/videos/a.mp4');
    state.addClips([clip]);
    // Landscape canvas: the project's own export is 1920x1080.
    state.setCanvas(CanvasPreset.landscape169);
    return state;
  }

  // Pumps the editor over [state] with a fake runner and the
  // in-memory kv (the preset store reads and writes it).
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
          // The canned preview services, like every other panel
          // test: without them the timeline cards would run REAL
          // ffmpeg extractions and leave real timers pending.
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          scopeService: FakeScopeService(),
          // No projectName: the {project} token falls back to
          // the panel's standing "My Project" label.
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

  // Waits (real-async zone) until the runner has seen [count]
  // commands, then pumps once more so the panel settles.
  Future<void> waitForCalls(
    WidgetTester tester,
    FakeFfmpegRunner runner,
    int count,
  ) async {
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (runner.calls.length < count &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    await tester.pump();
  }

  // Waits (real-async zone) until [count] videos have been
  // DELIVERED to the gallery. A render reaching the runner is
  // not the export finishing — the save lands after the render
  // completes, and the name assertions below must not read the
  // PREVIOUS export's save by racing ahead of it.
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

  // Pumps in small steps until [finder] exists (dialogues and
  // other overlays) — pumpAndSettle never settles on this
  // screen (the preview's position timer keeps frames coming),
  // so overlays are waited for by polling instead.
  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 60 && !tester.any(finder); i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  // Scrolls the Export panel until [finder] is visible. The
  // scrollable is the Scrollable INSIDE the keyed panel view
  // (the export shelf tests' own lookup — the key sits on the
  // SingleChildScrollView, which is not itself a Scrollable).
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

  testWidgets(
      'selecting For TikTok exports through the preset and leaves '
      'the project untouched', (tester) async {
    // A tall phone surface, as on a real device.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final runner = FakeFfmpegRunner();
    final kv = MemoryKeyValueStore();
    final state = seededLandscapeState();
    await pumpEditor(tester, state, runner, kv);

    // Open the Export panel with one plain export (the header
    // button exports AND opens the panel in one tap).
    await tapAndWait(
      tester,
      find.byKey(const ValueKey<String>('header-export')),
      find.byKey(const ValueKey<String>('post-to-tiktok')),
    );
    await waitForSaves(tester, 1);
    expect(runner.calls, hasLength(1));
    // Today's export, exactly: the project's own landscape
    // canvas, no loudnorm, the dated file name.
    expect(graphAt(runner, 0), contains('scale=1920:1080'));
    expect(graphAt(runner, 0), isNot(contains('loudnorm')));
    expect(savedVideoNames().single, startsWith('Editor_'));
    expect(savedVideoNames().single, endsWith('.mp4'));

    // The Presets row: the three built-in chips, the delta
    // promise, and the save-current door.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    expect(find.text('Presets'), findsOneWidget);
    expect(find.text('For TikTok'), findsOneWidget);
    expect(find.text('For WhatsApp'), findsOneWidget);
    expect(find.text('Small file'), findsOneWidget);
    expect(
      find.text(
        'A preset changes only this export — your project keeps '
        'its own settings.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('save-export-preset')),
      findsOneWidget,
    );

    // Select the TikTok built-in and export again through the
    // header button.
    await tester.tap(
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.pump();
    await tapAndWait(
      tester,
      find.byKey(const ValueKey<String>('header-export')),
      find.byKey(const ValueKey<String>('post-to-tiktok')),
    );
    await waitForCalls(tester, runner, 2);
    await waitForSaves(tester, 2);
    // The preset's export: the tall canvas and the even-out
    // stage in the command...
    expect(graphAt(runner, 1), contains('scale=1080:1920'));
    expect(graphAt(runner, 1), contains('loudnorm'));
    // ...and the file named by the preset's pattern:
    // {project}_{preset}_{date} with the panel's fallback
    // project name and today's date.
    final today = DateTime.now();
    final stamp =
        '${today.year}${today.month.toString().padLeft(2, '0')}'
        '${today.day.toString().padLeft(2, '0')}';
    expect(
      savedVideoNames().last,
      'My_Project_For_TikTok_$stamp.mp4',
    );
    // The PROJECT kept its own settings through all of it.
    expect(state.project.canvas, CanvasPreset.landscape169);
    expect(state.project.quality, ExportQuality.p1080);
    expect(state.project.evenOutLoudness, isFalse);

    // Deselect (tap the same chip again) and export once more:
    // today's export is back, byte for byte in shape.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('export-preset-builtin-tiktok')),
    );
    await tester.pump();
    await tapAndWait(
      tester,
      find.byKey(const ValueKey<String>('header-export')),
      find.byKey(const ValueKey<String>('post-to-tiktok')),
    );
    await waitForCalls(tester, runner, 3);
    await waitForSaves(tester, 3);
    expect(graphAt(runner, 2), contains('scale=1920:1080'));
    expect(graphAt(runner, 2), isNot(contains('loudnorm')));
    expect(savedVideoNames().last, startsWith('Editor_'));
  });

  testWidgets(
      'save current as preset stores the panel choices; long-press '
      'deletes the user preset', (tester) async {
    // A tall phone surface, as on a real device.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final runner = FakeFfmpegRunner();
    final kv = MemoryKeyValueStore();
    final state = seededLandscapeState();
    await pumpEditor(tester, state, runner, kv);

    // Open the Export panel.
    await tapAndWait(
      tester,
      find.byKey(const ValueKey<String>('header-export')),
      find.byKey(const ValueKey<String>('post-to-tiktok')),
    );

    // Open the save dialog: the name is prefilled with the
    // suggestion, the pattern with the default pattern.
    await scrollPanelTo(
      tester,
      find.byKey(const ValueKey<String>('save-export-preset')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('save-export-preset')),
    );
    await pumpUntil(tester, find.text('Save as preset'));
    expect(find.text('Save as preset'), findsOneWidget);
    final nameField = tester.widget<TextField>(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ).first,
    );
    expect(nameField.controller!.text, 'My Preset 1');
    final patternField = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('preset-pattern-field')),
    );
    expect(
      patternField.controller!.text,
      ExportPreset.defaultFilenamePattern,
    );

    // Type an unknown token into the pattern: the warning line
    // appears under the field, in the promised words.
    await tester.enterText(
      find.byKey(const ValueKey<String>('preset-pattern-field')),
      '{project}_{mystery}',
    );
    await tester.pump();
    expect(
      find.text(
        'Unknown word in braces: {mystery} — it will stay in '
        'the name as-is.',
      ),
      findsOneWidget,
    );

    // Restore a sound pattern, name the preset, and save.
    await tester.enterText(
      find.byKey(const ValueKey<String>('preset-pattern-field')),
      ExportPreset.defaultFilenamePattern,
    );
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ).first,
      'Reels Preset',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Save'),
      ),
    );
    // The store write lands asynchronously; wait for the chip.
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (tester.any(find.text('Reels Preset')) == false &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    await tester.pump();
    expect(find.text('Reels Preset'), findsOneWidget);

    // The store really holds it — with the panel's CURRENT
    // choices captured: the landscape canvas as a size, the
    // project's 1080p quality, its even-out (off).
    final saved = jsonDecode(kv.data[ExportPresetStore.presetsKey]!)
        as List<dynamic>;
    expect(saved, hasLength(1));
    final entry = saved.single as Map<String, dynamic>;
    expect(entry['name'], 'Reels Preset');
    expect(entry['canvasSize'], {'width': 1920, 'height': 1080});
    expect(entry['quality'], 'p1080');
    expect(entry['evenOutLoudness'], isFalse);
    expect(
      entry['filenamePattern'],
      ExportPreset.defaultFilenamePattern,
    );

    // Long-press the user chip: the delete confirm appears...
    await scrollPanelTo(tester, find.text('Reels Preset'));
    await tester.longPress(find.text('Reels Preset'));
    await pumpUntil(tester, find.text('Delete this preset?'));
    expect(find.text('Delete this preset?'), findsOneWidget);
    // ...and confirming removes the chip and empties the store,
    // while the three built-ins remain (they are data).
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Delete'),
      ),
    );
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (tester.any(find.text('Reels Preset')) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    await tester.pump();
    expect(find.text('Reels Preset'), findsNothing);
    final after = jsonDecode(kv.data[ExportPresetStore.presetsKey]!)
        as List<dynamic>;
    expect(after, isEmpty);
    expect(find.text('For TikTok'), findsOneWidget);
  });
}
