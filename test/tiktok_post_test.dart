// tiktok_post_test.dart — widget tests for the "Post to TikTok"
// button in the Export panel (Wave 6 of v2.2.0; sal's order
// 2026-11-29: people make videos in the app and post them DIRECTLY
// to TikTok).
//
// The flow under test: a finished export shows Share video and Post
// to TikTok side by side. Tapping Post to TikTok asks the phone
// (through the mocked "editor/media" channel) which TikTok build is
// installed —
//   * one is installed  -> the video is handed straight to that
//     app (shareVideoToPackage) and the plain share sheet is never
//     opened;
//   * none is installed -> the plain-words note is shown and the
//     ordinary share sheet (shareVideo) opens instead.
// The export itself runs through FakeFfmpegRunner (dummy bytes, no
// real render), the same seam the photo editor's save-flow test
// uses; the real async flow is driven with runAsync polling, again
// like the photo editor test.

import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The channel the whole flow talks to (name matches
// media_saver.dart and MainActivity.kt).
const MethodChannel _channel = MethodChannel('editor/media');

// Builds an editor state holding one clip, the way the import flow
// would have produced it — the file does not need to exist: the
// fake runner never reads it and the preview player fails quietly.
EditorState oneClipState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts.
  final clip = state.makeClip(
    sourcePath: '/tmp/tiktok_test_clip.mp4',
    fileName: 'tiktok_test_clip.mp4',
    sourceDuration: const Duration(seconds: 4),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // Put it on the timeline (this also selects it).
  state.addClips([clip]);
  return state;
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

  // Installs the mock Android side for one test: the Gallery save
  // always succeeds, and [installedPackages] says which TikTok
  // builds the installed-check reports. Every call is recorded in
  // the returned list for assertions.
  List<MethodCall> mockMediaSide({required Set<String> installedPackages}) {
    // Every channel call the app makes, in order.
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'saveToGallery':
          // The export's delivery step: answer a Gallery location.
          return 'Movies/Editor/Editor_20261129_120000.mp4';
        case 'isPackageInstalled':
          // The TikTok check: installed only if this test says so.
          return installedPackages.contains(call.arguments['package']);
        case 'shareVideoToPackage':
          // The targeted hand-over: TikTok opened with the video.
          return true;
        default:
          // shareVideo and anything else: success, nothing to say.
          return null;
      }
    });
    return calls;
  }

  // Pumps the editor with a fake export engine, runs a full export
  // through the header Export button, and waits (in real async,
  // like the photo editor's save-flow test) until the Post to
  // TikTok button stands in the Export panel.
  Future<void> pumpEditorAndExport(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: oneClipState(),
          runner: FakeFfmpegRunner(),
          thumbnailService: FakeThumbnailService(),
        ),
      ),
    );
    await tester.pump();
    // Tap Export and let the REAL async flow (fake render + mocked
    // Gallery save) run to its end: runAsync steps out of the
    // fake-async zone while polling for the TikTok button.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey<String>('header-export')));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find
            .byKey(const ValueKey<String>('post-to-tiktok'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    // Plain pumps, never pumpAndSettle: the preview player for the
    // fake clip keeps the tree unsettled forever (the same reason
    // widget_test.dart pumps this screen by hand).
    await tester.pump();
    await tester.pump();
  }

  // Taps the Post to TikTok button and lets the flow's channel
  // round-trips and any snackbar entrance finish painting — again
  // with bounded plain pumps instead of pumpAndSettle (see above).
  Future<void> tapPostToTikTok(WidgetTester tester) async {
    // The button sits under Share in the panel's scroll view.
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('post-to-tiktok')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('post-to-tiktok')));
    // The mocked channel answers at once; a few pumps flush the
    // futures and paint the result (a snackbar, on the fallback).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  // The calls of one channel method, in order.
  List<MethodCall> callsNamed(List<MethodCall> calls, String method) =>
      calls.where((c) => c.method == method).toList();

  testWidgets('a finished export shows Share video and Post to TikTok',
      (tester) async {
    mockMediaSide(installedPackages: const {});
    await pumpEditorAndExport(tester);

    // The export succeeded in plain words...
    expect(
      find.textContaining(RegExp(
          r'^Saved as Editor_.+\.mp4 — look in the album '
          r'Movies/Editor$')),
      findsOneWidget,
    );
    // ...and both ways out of the app stand under the result: the
    // ordinary share sheet and the direct TikTok hand-over.
    expect(find.text('Share video'), findsOneWidget);
    expect(find.text('Post to TikTok'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'with TikTok installed, the video goes straight to TikTok',
      (tester) async {
    final calls = mockMediaSide(
      installedPackages: const {'com.zhiliaoapp.musically'},
    );
    await pumpEditorAndExport(tester);

    // The path the export produced (the Gallery save was handed the
    // same path — the TikTok hand-over must use exactly that file).
    final exportedPath =
        callsNamed(calls, 'saveToGallery').single.arguments['path'];

    // Tap Post to TikTok and let the channel round-trips finish.
    await tapPostToTikTok(tester);

    // The video was handed to the global TikTok build, once, with
    // the exported file itself.
    final handOvers = callsNamed(calls, 'shareVideoToPackage');
    expect(handOvers, hasLength(1));
    expect(handOvers.single.arguments['package'], 'com.zhiliaoapp.musically');
    expect(handOvers.single.arguments['path'], exportedPath);
    // The plain share sheet was never opened, and no "not found"
    // note was shown — TikTok opened, the post continues there.
    expect(callsNamed(calls, 'shareVideo'), isEmpty);
    expect(find.textContaining('TikTok app not found'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the regional TikTok build is used when it is the one '
      'installed', (tester) async {
    final calls = mockMediaSide(
      installedPackages: const {'com.ss.android.ugc.trill'},
    );
    await pumpEditorAndExport(tester);

    await tapPostToTikTok(tester);

    // Both builds were asked about (in the preference order) and
    // the hand-over went to the regional one.
    final checks = callsNamed(calls, 'isPackageInstalled');
    expect(
      checks.map((c) => c.arguments['package']),
      ['com.zhiliaoapp.musically', 'com.ss.android.ugc.trill'],
    );
    final handOvers = callsNamed(calls, 'shareVideoToPackage');
    expect(handOvers, hasLength(1));
    expect(
      handOvers.single.arguments['package'],
      'com.ss.android.ugc.trill',
    );
    expect(callsNamed(calls, 'shareVideo'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'with no TikTok installed, the note shows and the share sheet '
      'opens instead', (tester) async {
    final calls = mockMediaSide(installedPackages: const {});
    await pumpEditorAndExport(tester);

    // The path the export produced — the fallback shares that file.
    final exportedPath =
        callsNamed(calls, 'saveToGallery').single.arguments['path'];

    await tapPostToTikTok(tester);

    // No targeted hand-over was even attempted...
    expect(callsNamed(calls, 'shareVideoToPackage'), isEmpty);
    // ...the plain-words note explains why the share list opened...
    expect(
      find.text('TikTok app not found — pick it from the share list '
          'or install TikTok'),
      findsOneWidget,
    );
    // ...and the ordinary share sheet got the exported file, once.
    final shares = callsNamed(calls, 'shareVideo');
    expect(shares, hasLength(1));
    expect(shares.single.arguments['path'], exportedPath);
    expect(tester.takeException(), isNull);

    // Burn off the snackbar's auto-dismiss timer so the test does
    // not end with a pending timer (the small-screen test's trick).
    await tester.pump(const Duration(seconds: 5));
  });
}
