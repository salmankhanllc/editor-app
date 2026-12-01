// export_name_panel_test.dart — widget tests for the Export
// panel's File name field (wave 69), over the export presets
// panel tests' scaffolding (a fake runner, an in-memory kv)
// with one addition: the mocked "editor/media" channel is a
// FAKE STORAGE — it remembers every name it saved, per kind,
// and answers the saver's galleryNameExists probe from those
// records, so a duplicate name provably gains its " 2"
// through the storage itself, the way a real phone's Gallery
// would answer.
//
//   1. The field stands at the panel's top, pre-filled with
//      the name the app would have used (the dated default's
//      base) and the ".mp4" suffix standing outside the text;
//      the panel's own Export button stands under it.
//   2. A typed name with illegal characters exports under
//      the CLEANED name, and the success line names the
//      actual file saved.
//   3. A field cleared back to empty falls back to the app's
//      default name.
//   4. Exporting the same chosen name again (and again)
//      saves " 2", " 3" — never an overwrite.
//   5. The chosen name is remembered on the project: a fresh
//      editor over the same project opens with the field
//      already holding it, and exports under it.

import 'package:editor/models/clip.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  // Every call the editor made on the media channel, in order.
  final galleryCalls = <MethodCall>[];

  // The fake storage's contents: "kind/name" for every file
  // it has saved (see the file header).
  final storedFiles = <String>{};

  // The channel method that saves a file of each kind — the
  // probe's kind word for the same album.
  const kindBySaveMethod = {
    'saveToGallery': 'video',
    'saveImageToGallery': 'image',
    'saveAudioToGallery': 'audio',
  };

  setUp(() {
    galleryCalls.clear();
    storedFiles.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('editor/media'),
      (call) async {
        galleryCalls.add(call);
        // The existence probe: answered from the records.
        if (call.method == 'galleryNameExists') {
          final args = call.arguments as Map;
          return storedFiles.contains('${args['kind']}/${args['name']}');
        }
        // A save: recorded in the storage, answered with the
        // plausible location for its album.
        final kind = kindBySaveMethod[call.method];
        if (kind != null) {
          final name = (call.arguments as Map)['name'] as String;
          storedFiles.add('$kind/$name');
          return switch (kind) {
            'video' => 'Movies/Editor/$name',
            'image' => 'Pictures/Editor/$name',
            _ => 'Music/Editor/$name',
          };
        }
        if (call.method == 'cacheDirPath') return '/tmp/editor-test-cache';
        return null;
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
  // tests' helper shape): 10 seconds of 1080p source, trimmed
  // to its first 2 seconds.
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

  // A seeded editor state: one clip, nothing else touched.
  EditorState seededState() {
    final state = EditorState();
    state.addClips([makeClip('/videos/a.mp4')]);
    return state;
  }

  // Pumps the editor over [state] with a fake runner and the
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
  // DELIVERED to the gallery, then pumps once more so the
  // panel settles (the presets panel tests' helper).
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

  // Taps [finder] and waits for [count] video saves to land.
  Future<void> tapAndSave(
    WidgetTester tester,
    Finder finder,
    int count,
  ) async {
    await tester.runAsync(() async {
      await tester.tap(finder);
    });
    await waitForSaves(tester, count);
  }

  // The File name field, by its key.
  Finder nameField() =>
      find.byKey(const ValueKey<String>('export-file-name'));

  // The text the File name field currently holds.
  String fieldText(WidgetTester tester) =>
      tester.widget<TextField>(nameField()).controller!.text;

  // Opens the Export panel with one plain export through the
  // header button (the panel opens as the export runs).
  Future<void> openPanelWithExport(WidgetTester tester) async {
    await tapAndSave(
      tester,
      find.byKey(const ValueKey<String>('header-export')),
      1,
    );
  }

  testWidgets('the field stands pre-filled with the default '
      'name and the .mp4 suffix outside the text', (tester) async {
    // A tall phone surface, as on a real device.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final runner = FakeFfmpegRunner();
    await pumpEditor(tester, seededState(), runner, MemoryKeyValueStore());
    await openPanelWithExport(tester);

    // The export that opened the panel used the dated default.
    expect(savedVideoNames().single, startsWith('Editor_'));
    expect(savedVideoNames().single, endsWith('.mp4'));
    // The field stands at the panel's top, labelled, holding
    // exactly that name's base — the name the app would use.
    expect(find.text('File name'), findsOneWidget);
    expect(nameField(), findsOneWidget);
    expect(
      fieldText(tester),
      savedVideoNames().single.replaceAll('.mp4', ''),
    );
    // The extension is NOT part of the text: it stands as the
    // field's quiet suffix.
    final field = tester.widget<TextField>(nameField());
    expect(field.decoration!.suffixText, '.mp4');
    expect(fieldText(tester), isNot(contains('.mp4')));
    // The panel's own Export button stands under the field.
    expect(
      find.byKey(const ValueKey<String>('export-panel-export')),
      findsOneWidget,
    );
    // And the success line names the actual file saved.
    expect(
      find.text(
        'Saved as ${savedVideoNames().single} — look in the '
        'album Movies/Editor',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a typed name with illegal characters exports '
      'under the cleaned name', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final runner = FakeFfmpegRunner();
    await pumpEditor(tester, seededState(), runner, MemoryKeyValueStore());
    await openPanelWithExport(tester);

    // Type a name full of characters no file name may carry.
    await tester.enterText(nameField(), 'My: Video?');
    await tester.pump();
    // Export through the PANEL's own button this time.
    await tapAndSave(
      tester,
      find.byKey(const ValueKey<String>('export-panel-export')),
      2,
    );

    // The file landed under the cleaned name — colon and
    // question mark stripped, the words intact.
    expect(savedVideoNames().last, 'My Video.mp4');
    // The success line names the actual file saved.
    expect(
      find.text(
        'Saved as My Video.mp4 — look in the album Movies/Editor',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a field cleared back to empty falls back to '
      'the default name', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final runner = FakeFfmpegRunner();
    await pumpEditor(tester, seededState(), runner, MemoryKeyValueStore());
    await openPanelWithExport(tester);

    // Choose a name and export under it.
    await tester.enterText(nameField(), 'Beach Reel');
    await tester.pump();
    await tapAndSave(
      tester,
      find.byKey(const ValueKey<String>('export-panel-export')),
      2,
    );
    expect(savedVideoNames().last, 'Beach Reel.mp4');

    // Clear the field and export again: no name chosen is
    // the app's default again (the dated name).
    await tester.enterText(nameField(), '');
    await tester.pump();
    await tapAndSave(
      tester,
      find.byKey(const ValueKey<String>('export-panel-export')),
      3,
    );
    expect(savedVideoNames().last, startsWith('Editor_'));
    expect(savedVideoNames().last, endsWith('.mp4'));
  });

  testWidgets('the same chosen name exported again gains '
      '" 2", then " 3", through the storage', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final runner = FakeFfmpegRunner();
    await pumpEditor(tester, seededState(), runner, MemoryKeyValueStore());
    await openPanelWithExport(tester);

    await tester.enterText(nameField(), 'My Video');
    await tester.pump();
    await tapAndSave(
      tester,
      find.byKey(const ValueKey<String>('export-panel-export')),
      2,
    );
    await tapAndSave(
      tester,
      find.byKey(const ValueKey<String>('export-panel-export')),
      3,
    );
    await tapAndSave(
      tester,
      find.byKey(const ValueKey<String>('export-panel-export')),
      4,
    );

    // The three saves of the chosen name, in order: plain,
    // then suffixed — the earlier files were never
    // overwritten (the fake storage holds all three).
    expect(
      savedVideoNames().sublist(1),
      ['My Video.mp4', 'My Video 2.mp4', 'My Video 3.mp4'],
    );
    expect(storedFiles, contains('video/My Video.mp4'));
    expect(storedFiles, contains('video/My Video 2.mp4'));
    expect(storedFiles, contains('video/My Video 3.mp4'));
  });

  testWidgets('the chosen name is remembered on the project '
      'and greets a reopened editor', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final runner = FakeFfmpegRunner();
    final kv = MemoryKeyValueStore();
    final state = seededState();
    await pumpEditor(tester, state, runner, kv);
    await openPanelWithExport(tester);

    // Type the name and export under it.
    await tester.enterText(nameField(), 'Beach Reel');
    await tester.pump();
    await tapAndSave(
      tester,
      find.byKey(const ValueKey<String>('export-panel-export')),
      2,
    );
    expect(savedVideoNames().last, 'Beach Reel.mp4');
    // The words are remembered ON THE PROJECT (what its save
    // carries), not just in this screen.
    expect(state.project.exportName, 'Beach Reel');

    // A fresh editor over the same project — the reopen the
    // user makes tomorrow: the field already holds the name.
    // (The gallery log is shared across both screens, so the
    // reopening export is waited for past the earlier count.)
    final savesBefore = savedVideoNames().length;
    await pumpEditor(tester, state, runner, kv);
    await tapAndSave(
      tester,
      find.byKey(const ValueKey<String>('header-export')),
      savesBefore + 1,
    );
    expect(fieldText(tester), 'Beach Reel');
    // And it exported under the remembered name — suffixed,
    // because the earlier "Beach Reel.mp4" is in the storage.
    expect(savedVideoNames().last, 'Beach Reel 2.mp4');
  });
}
