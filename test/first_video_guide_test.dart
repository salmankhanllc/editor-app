// first_video_guide_test.dart — the guided first run
// (wave 46): Home's "Make your first video" card, the
// editor's step lines, and the Beginner's Guide note that
// points at the card.
//
// The rules under test, exactly as shipped:
//   * The card stands on Home ONLY while the library is
//     empty — library non-empty is the whole rule (no flag,
//     no dismissal state).
//   * Its Start button runs the ordinary New Video flow:
//     a project is created and the editor opens on it.
//   * In the editor, while the open project is the user's
//     ONLY project and no export has happened, the status
//     area carries one step line: step 1 while the project
//     is empty, steps 2–3 once it holds a clip.
//   * A second project existing, or the persisted
//     'guided.done' flag (set when a first main export
//     saves), ends the guidance for good.
//   * The Beginner's Guide opens with a note pointing at
//     the card, in the card's own words.

import 'package:editor/main.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/help_center_screen.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// The two step lines, in the app's exact words.
const _step1Line = 'Step 1 — add your clips with the Add Video button below.';
const _step2Line = 'Step 2 — try Filters or Text below. '
    'Step 3 — Export at the top when you are ready.';

// The channel the export's Gallery save talks to (name
// matches media_saver.dart and MainActivity.kt).
const MethodChannel _mediaChannel = MethodChannel('editor/media');

// Seeds a memory store's library with [count] empty
// projects and answers the store. (Only the COUNT matters
// to the guidance; the payloads are plain empty projects.)
Future<MemoryKeyValueStore> seedLibrary(int count) async {
  // The store and the library over it.
  final kv = MemoryKeyValueStore();
  final library = ProjectLibrary(kv);
  for (var i = 0; i < count; i++) {
    await library.create(
      name: 'Project ${i + 1}',
      project: Project.empty(),
    );
  }
  return kv;
}

// An editor state holding one clip (the tiktok test's
// shape): the file need not exist — the fake services never
// read it and the preview player fails quietly.
EditorState oneClipState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts.
  final clip = state.makeClip(
    sourcePath: '/tmp/first_video_clip.mp4',
    fileName: 'first_video_clip.mp4',
    sourceDuration: const Duration(seconds: 4),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // Put it on the timeline (this also selects it).
  state.addClips([clip]);
  return state;
}

// Pumps the editor directly over [kv] with [state], the
// fake media services, and an everything-exists file seam
// (so the wave-44 notice stays out of these tests' way),
// then gives the screen's fire-and-forget loads a few
// bounded pumps to land. Plain pumps, never pumpAndSettle:
// a clip's preview player keeps the tree unsettled forever.
Future<void> pumpEditor(
  WidgetTester tester, {
  required MemoryKeyValueStore kv,
  required EditorState state,
  FakeFfmpegRunner? runner,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        state: state,
        keyValueStore: kv,
        thumbnailService: FakeThumbnailService(),
        filterPreviewService: FakeFilterPreviewService(),
        fileExists: (_) => true,
        runner: runner,
      ),
    ),
  );
  // The loads land within a few frames.
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// Pumps the whole app (the shell) over [kv] with the fake
// media services and lets its first loads land.
Future<void> pumpShell(
  WidgetTester tester,
  MemoryKeyValueStore kv,
) async {
  await tester.pumpWidget(EditorApp(
    keyValueStore: kv,
    thumbnailService: FakeThumbnailService(),
    filterPreviewService: FakeFilterPreviewService(),
  ));
  await tester.pumpAndSettle();
}

void main() {
  // A test binding is required to talk to the mock binary
  // messenger (the export test's Gallery save).
  TestWidgetsFlutterBinding.ensureInitialized();

  // Where mock handlers are registered (cleared after use).
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    // Remove the mock so no handler leaks into the next test.
    messenger.setMockMethodCallHandler(_mediaChannel, null);
  });

  testWidgets('the card stands on Home while the library is empty',
      (tester) async {
    // A brand-new user's store: no projects at all.
    final kv = MemoryKeyValueStore();
    await pumpShell(tester, kv);

    // The card stands, with its three steps in order and
    // the Start button.
    expect(
      find.byKey(const ValueKey<String>('home-first-video-card')),
      findsOneWidget,
    );
    expect(find.text('Make your first video'), findsOneWidget);
    expect(find.text('Add your clips'), findsOneWidget);
    expect(find.text('Make it look good'), findsOneWidget);
    expect(find.text('Save your video'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('home-first-video-start')),
      findsOneWidget,
    );
    expect(find.text('Start'), findsOneWidget);
    // The honest empty line still stands under Recent
    // projects — the card replaced nothing.
    expect(
      find.text('No projects yet — your videos will appear here.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the card never shows once a project exists',
      (tester) async {
    // One project in the library: a user who has started.
    final kv = await seedLibrary(1);
    await pumpShell(tester, kv);

    // No card, no Start button of the card's.
    expect(
      find.byKey(const ValueKey<String>('home-first-video-card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('home-first-video-start')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Start creates the project and opens the editor on it',
      (tester) async {
    // A brand-new user's store.
    final kv = MemoryKeyValueStore();
    await pumpShell(tester, kv);

    // Tap the card's Start: the ordinary New Video flow.
    await tester.tap(
      find.byKey(const ValueKey<String>('home-first-video-start')),
    );
    await tester.pumpAndSettle();

    // The editor is open...
    expect(find.byType(HomeScreen), findsOneWidget);
    // ...on the one project the flow created...
    expect((await ProjectLibrary(kv).list()).length, 1);
    // ...and the guided run is live in there: the project
    // is the user's only one and still empty, so step 1
    // stands under the status line.
    expect(
      find.byKey(const ValueKey<String>('first-video-guide-line')),
      findsOneWidget,
    );
    expect(find.text(_step1Line), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('step 1 stands while the only project is empty',
      (tester) async {
    // One library project; the editor opens on an empty one.
    final kv = await seedLibrary(1);
    await pumpEditor(tester, kv: kv, state: EditorState());

    // The guide line stands with step 1's words — beside
    // the status line's own empty-project words, which are
    // untouched.
    expect(
      find.byKey(const ValueKey<String>('first-video-guide-line')),
      findsOneWidget,
    );
    expect(find.text(_step1Line), findsOneWidget);
    expect(
      find.text('No clips yet — add a video to start.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('steps 2 and 3 stand once the only project has a clip',
      (tester) async {
    // One library project; the editor's project holds a clip.
    final kv = await seedLibrary(1);
    await pumpEditor(tester, kv: kv, state: oneClipState());

    // The step line has moved on: steps 2–3, and step 1 is gone.
    expect(
      find.byKey(const ValueKey<String>('first-video-guide-line')),
      findsOneWidget,
    );
    expect(find.text(_step2Line), findsOneWidget);
    expect(find.text(_step1Line), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a second project ends the guidance', (tester) async {
    // Two library projects: the open one is not the only one.
    final kv = await seedLibrary(2);
    await pumpEditor(tester, kv: kv, state: EditorState());

    // No guide line, either wording.
    expect(
      find.byKey(const ValueKey<String>('first-video-guide-line')),
      findsNothing,
    );
    expect(find.text(_step1Line), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no library project means no guidance either',
      (tester) async {
    // A standalone editor over an empty store (the pre-shell
    // shape): there is no "only project" to guide through.
    final kv = MemoryKeyValueStore();
    await pumpEditor(tester, kv: kv, state: EditorState());

    expect(
      find.byKey(const ValueKey<String>('first-video-guide-line')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the done flag ends the guidance', (tester) async {
    // One library project, but a first export already
    // happened on some earlier open.
    final kv = await seedLibrary(1);
    await kv.setString('guided.done', '1');
    await pumpEditor(tester, kv: kv, state: oneClipState());

    // No guide line, either wording.
    expect(
      find.byKey(const ValueKey<String>('first-video-guide-line')),
      findsNothing,
    );
    expect(find.text(_step2Line), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a first export sets the done flag for good',
      (tester) async {
    // The Gallery save always succeeds (the tiktok test's
    // mock shape); everything else answers null.
    messenger.setMockMethodCallHandler(_mediaChannel, (call) async {
      if (call.method == 'saveToGallery') {
        return 'Movies/Editor/Editor_20261130_120000.mp4';
      }
      return null;
    });

    // One library project; the editor's project holds a clip.
    final kv = await seedLibrary(1);
    await pumpEditor(
      tester,
      kv: kv,
      state: oneClipState(),
      runner: FakeFfmpegRunner(),
    );
    // Before the export, the guided run is live.
    expect(find.text(_step2Line), findsOneWidget);
    expect(await kv.getString('guided.done'), isNull);

    // Run the export through the header Export button and
    // let the real async flow (fake render + mocked save)
    // run to its end, polling in real async like the other
    // export-flow tests.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey<String>('header-export')));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find
            .textContaining('Saved to your Gallery')
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pump();
    await tester.pump();

    // The export landed, in plain words...
    expect(find.textContaining('Saved to your Gallery'), findsWidgets);
    // ...and the flag is persisted: the run is done.
    expect(await kv.getString('guided.done'), '1');

    // A later open over the same store shows no guidance,
    // even with the project still the only one.
    await pumpEditor(tester, kv: kv, state: oneClipState());
    expect(
      find.byKey(const ValueKey<String>('first-video-guide-line')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets("the Beginner's Guide opens by pointing at the card",
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: BeginnersGuideScreen()),
    );
    await tester.pump();

    // The note stands near the top, in the card's own words.
    expect(find.text('New here? Start on the Home screen'), findsOneWidget);
    expect(
      find.textContaining('1. Add your clips, 2. Make it look good, '
          '3. Save your video.'),
      findsOneWidget,
    );
    // The guide itself is unchanged below the note.
    expect(find.text('Make your first video in six steps.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
