// small_screen_test.dart — the small-screen hunt (Final QA wave).
//
// The B2 lesson: a panel overflowed on short screens and only testing
// caught it — the Text and Audio panels were fixed by capping their
// height with an internal scroll view while the editor page itself
// never scrolls. This file is the permanent guard for that lesson:
// it pumps the editor at the two smallest phone sizes we support
// (320×568 and 360×640) with two clips on the timeline and opens
// EVERY tool panel in turn — Trim, Size, Filters, Speed, Transition,
// Text, Audio, Quality — plus the Export panel's busy state (its
// result state cannot complete inside a widget test; the test file
// explains why, and asserts the height cap that keeps it safe),
// asserting after each step that no layout exception (in practice: a
// RenderFlex overflow) was thrown.
// The Settings screen (signed out and signed in) and the Updates
// screen get the same treatment at 320×568: those pages may scroll,
// but nothing on them may overflow either.
//
// The QA wave (pre-v2.1.0) extends the sweep: Settings at 360×640
// too, and every Settings SUB-screen — the Help Center, the
// Beginner's Guide, the FAQ, Terms and Policies with its Terms
// and Privacy pages, and What's New — at BOTH sizes, scrolled to
// the bottom, since a sub-screen is exactly where a long line of
// beginner text would overflow unnoticed. (The third-party
// notices page itself stays untested, as in the Settings wave:
// its licence loading is asynchronous and flaky under the test
// binding; its ROW is asserted here instead.)

import 'package:editor/account/account_store.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/help_center_screen.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/legal_screen.dart';
import 'package:editor/ui/settings_screen.dart';
import 'package:editor/ui/updates_screen.dart';
import 'package:editor/ui/whats_new_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Builds an editor state holding two clips (10s and 8s), the way the
// import flow would have produced them — the files do not need to
// exist: the preview player fails quietly and the panels still work.
EditorState twoClipState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // Two clips built from made-up probe facts.
  final first = state.makeClip(
    sourcePath: '/tmp/test_clip.mp4',
    fileName: 'test_clip.mp4',
    sourceDuration: const Duration(seconds: 10),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  final second = state.makeClip(
    sourcePath: '/tmp/test_clip_2.mp4',
    fileName: 'test_clip_2.mp4',
    sourceDuration: const Duration(seconds: 8),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // Put both on the timeline (this also selects the first).
  state.addClips([first, second]);
  return state;
}

// The Scrollable inside the tool line, addressed via the row's key
// (same helper as widget_test.dart — each test file keeps its own).
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// The label of one tool inside the tool line. A tool's name can also
// appear as a panel header, so taps are aimed inside the tool line
// itself to stay unambiguous.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// Points the test view at [size] (logical pixels, ratio 1.0) and
// registers the reset so later tests get the default view back.
void useScreen(WidgetTester tester, Size size) {
  // Physical size at ratio 1.0 = the logical size we want.
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  // Restore the default view when this test ends.
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

// Opens one tool's panel from the tool line: scrolls the row until
// the tool is fully in view (far-right tools can stop half off the
// edge after scrollUntilVisible — ensureVisible finishes the job),
// taps it, and lets the panel paint.
Future<void> openTool(WidgetTester tester, String label) async {
  await tester.scrollUntilVisible(
    toolLabel(label),
    120,
    scrollable: toolLineScrollable(),
  );
  await tester.ensureVisible(toolLabel(label));
  await tester.pump();
  await tester.tap(toolLabel(label));
  await tester.pump();
}

void main() {
  // The two smallest phone sizes this app must survive.
  for (final size in [const Size(320, 568), const Size(360, 640)]) {
    testWidgets('editor: every panel fits at ${size.width}×${size.height}',
        (tester) async {
      // Shrink the stage to the small phone.
      useScreen(tester, size);
      // The editor, with two clips already on the timeline.
      await tester.pumpWidget(
        MaterialApp(home: HomeScreen(state: twoClipState(), thumbnailService: FakeThumbnailService())),
      );
      await tester.pump();
      // The plain editor (preview + timeline + tool line) must fit.
      expect(tester.takeException(), isNull,
          reason: 'editor with no panel open at $size');

      // Every tool panel in turn: open it, let it paint, and require
      // a clean layout. Opening one panel while another is open
      // switches straight over — the harshest transition there is.
      for (final tool in [
        'Trim',
        'Size',
        'Filters',
        'Effects',
        'Speed',
        'Transition',
        'Text',
        'Sticker',
        'Audio',
        'Quality',
      ]) {
        await openTool(tester, tool);
        expect(tester.takeException(), isNull,
            reason: '$tool panel at $size');
      }

      // The Export panel, busy state: tapping Export starts a real
      // render of the two fake clips (their files do not exist, so
      // the render is doomed — but the busy panel paints first).
      await openTool(tester, 'Export');
      expect(find.textContaining('Exporting'), findsOneWidget);
      expect(tester.takeException(), isNull,
          reason: 'Export panel (exporting) at $size');

      // Burn off the zero-length timer Process.start leaves behind
      // in the test's fake-async zone: elapsing fake time fires it,
      // so the test does not end with a pending timer.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));

      // The Export RESULT state cannot be reached inside a widget
      // test: the render runs as a real process whose completion the
      // test's fake-async zone never delivers (verified by probe —
      // the same runner completes fine in the engine smoke tests,
      // which run outside testWidgets). The result state's layout is
      // instead safe by construction: its text is the one unbounded
      // content in the editor, so the panel caps its height with an
      // internal scroll view like the other tall panels — assert
      // that protective scroll view is in place.
      expect(
        find.byKey(const ValueKey<String>('export-panel-scroll')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull,
          reason: 'Export panel (capped) at $size');
    });
  }

  testWidgets('Settings fits at 320×568, signed out and signed in',
      (tester) async {
    // Shrink the stage to the smallest phone.
    useScreen(tester, const Size(320, 568));

    // Signed out: a fresh store (no accounts, no saved defaults).
    final kvOut = MemoryKeyValueStore();
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: AccountStore(kvOut),
          defaultsStore: DefaultsStore(kvOut),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'Settings signed out');
    // Scroll to the very bottom so the Defaults segmented buttons
    // and the App section lay out at this width too.
    await tester.scrollUntilVisible(find.text('Updates'), 100);
    await tester.pump();
    expect(tester.takeException(), isNull,
        reason: 'Settings signed out, scrolled to the bottom');

    // Signed in: create the account through the store first (the
    // same call the Create account form makes), so the screen opens
    // straight onto the signed-in view.
    final kvIn = MemoryKeyValueStore();
    final store = AccountStore(kvIn);
    final signUpError =
        await store.signUp('Test User', 'test@example.com', 'secret123');
    expect(signUpError, isNull);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          // A key the signed-out screen above did not have: without
          // it Flutter would reuse that screen's state (same widget
          // type in the same slot) and never re-read the account.
          key: const ValueKey<String>('signed-in-settings'),
          accountStore: store,
          defaultsStore: DefaultsStore(kvIn),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The signed-in view is the one on screen.
    expect(find.text('Signed in as Test User'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'Settings signed in');
  });

  testWidgets('Updates fits at 320×568', (tester) async {
    // Shrink the stage to the smallest phone.
    useScreen(tester, const Size(320, 568));
    // The Updates screen on its own (its version read fails quietly
    // in tests — the error line it then shows must fit too).
    await tester.pumpWidget(const MaterialApp(home: UpdatesScreen()));
    await tester.pumpAndSettle();
    // The screen's one big action is there and nothing overflowed.
    expect(find.text('Check for updates'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'Updates at 320×568');
  });

  // The QA wave's extension: Settings at the second size, and
  // every Settings sub-screen at both sizes, each scrolled to
  // its bottom so the last rows lay out too.
  for (final size in [const Size(320, 568), const Size(360, 640)]) {
    testWidgets('Settings and its sub-screens fit at '
        '${size.width}×${size.height}', (tester) async {
      // Shrink the stage to the small phone.
      useScreen(tester, size);

      // Pumps one screen, scrolls it to the bottom (when it
      // scrolls), and requires a clean layout throughout.
      Future<void> checkScreen(Widget screen, String name) async {
        await tester.pumpWidget(MaterialApp(home: screen));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$name at $size');
        // Scroll to the very bottom, if the screen scrolls: the
        // last rows must lay out at this size too.
        final scrollable = find.byType(Scrollable);
        if (scrollable.evaluate().isNotEmpty) {
          await tester.fling(
            scrollable.first,
            const Offset(0, -400),
            800,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull,
              reason: '$name scrolled at $size');
        }
      }

      // Settings itself at this size (signed out is its longest
      // shape: both entry buttons and all six sections).
      final kv = MemoryKeyValueStore();
      await checkScreen(
        SettingsScreen(
          accountStore: AccountStore(kv),
          defaultsStore: DefaultsStore(kv),
        ),
        'Settings',
      );

      // The Help Center doorway, then the two screens behind it.
      await checkScreen(const HelpCenterScreen(), 'Help Center');
      await checkScreen(const BeginnersGuideScreen(), "Beginner's Guide");
      await checkScreen(const FaqScreen(), 'FAQ');

      // Terms and Policies: the list, then the Terms and Privacy
      // pages behind its rows (the notices page is the one
      // documented exception — see this file's header).
      await checkScreen(
        const LegalScreen(versionLabel: '2.1.0 (build 5)'),
        'Terms and Policies',
      );
      expect(find.text('Third-party software notices'), findsOneWidget);
      await tester.tap(find.text('Terms of Service'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull,
          reason: 'Terms of Service at $size');
      // Its text runs long; scroll it to the end as well.
      await tester.fling(
        find.byType(Scrollable).first,
        const Offset(0, -400),
        800,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull,
          reason: 'Terms of Service scrolled at $size');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull,
          reason: 'Privacy Policy at $size');

      // What's New with no manifest to read: its fallback line
      // must fit like everything else.
      await checkScreen(
        WhatsNewScreen(
          versionLabel: '2.1.0 (build 5)',
          loadManifest: () async => null,
        ),
        "What's New",
      );
    });
  }
}
