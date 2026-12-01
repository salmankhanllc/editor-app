// tool_line_ui_test.dart — widget tests for wave 41 (My Tool
// Line): the Settings page (the Tool line row in Editing
// defaults, the uncheck / re-check / reorder / reset flows
// against the store, and the at-least-four refusal printed
// live), and the editor itself (a saved layout renders exactly
// those tools in that order; no saved layout renders today's
// row exactly).

import 'dart:convert';

import 'package:editor/account/account_store.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/settings/tool_line.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/settings_screen.dart';
import 'package:editor/ui/tool_line_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Builds an editor state holding one 10-second clip (the
// panel tests' seeded state, copied).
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

// Pumps a fixed stretch of frames instead of pumpAndSettle:
// the editor's preview spinner schedules frames forever, so
// "settle" never comes on that screen (the panel tests'
// bounded pump, copied).
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// The tool-line row itself.
Finder toolLine() => find.byKey(const ValueKey<String>('tool-line'));

// The labels standing in the editor's tool line, in order
// (each ToolButton carries exactly one Text: its label).
List<String?> toolLineLabels(WidgetTester tester) {
  return tester
      .widgetList<Text>(
        find.descendant(of: toolLine(), matching: find.byType(Text)),
      )
      .map((text) => text.data)
      .toList();
}

// The Settings page's own scroll view.
Finder settingsScrollable() {
  return find.descendant(
    of: find.byType(SettingsScreen),
    matching: find.byType(Scrollable),
  );
}

// One standing row's checkbox on the Tool line page.
Finder standingCheckbox(String id) {
  return find.descendant(
    of: find.byKey(ValueKey<String>('tool-line-row-$id')),
    matching: find.byType(Checkbox),
  );
}

// One waiting row's checkbox on the Tool line page.
Finder waitingCheckbox(String id) {
  return find.descendant(
    of: find.byKey(ValueKey<String>('tool-line-waiting-$id')),
    matching: find.byType(Checkbox),
  );
}

// The Tool line page's own scroll view (the outer ListView —
// the standing list inside it never scrolls itself).
Finder pageScrollable() {
  return find
      .descendant(
        of: find.byType(ToolLineScreen),
        matching: find.byType(Scrollable),
      )
      .first;
}

// Scrolls the Tool line page until [finder] is on screen and
// ready to tap: the page is taller than the screen (seventeen
// standing rows), so its lower children are not even built
// until the scroll nears them.
Future<void> revealOnPage(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 100, scrollable: pageScrollable());
  await tester.ensureVisible(finder);
  await tester.pump();
}

// Scrolls the Tool line page back UP until [finder] is built,
// then brings it fully into view: scrollUntilVisible only
// ever scrolls down, so a target above the current position
// (the page was just read at its foot) needs these drags.
Future<void> revealAbove(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
    await tester.drag(pageScrollable(), const Offset(0, 300));
    await tester.pump();
  }
  await tester.ensureVisible(finder);
  await tester.pump();
}

// Pumps the Settings screen over [kv] (with the tool-line
// store wired, as both of the app's Settings doors wire it)
// and opens the Tool line page through its Editing defaults
// row, the way a user does.
Future<void> openToolLinePage(WidgetTester tester, MemoryKeyValueStore kv) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(
        accountStore: AccountStore(kv),
        defaultsStore: DefaultsStore(kv),
        toolLineStore: ToolLineStore(kv),
      ),
    ),
  );
  await tester.pumpAndSettle();

  // The Tool line row lives in Editing defaults, under the
  // auto-save switch: scroll it into view and tap it.
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey<String>('settings-tool-line')),
    100,
    scrollable: settingsScrollable(),
  );
  await tester.tap(find.byKey(const ValueKey<String>('settings-tool-line')));
  await tester.pumpAndSettle();
  expect(find.byType(ToolLineScreen), findsOneWidget);
}

void main() {
  group('the Tool line page', () {
    testWidgets('opens from Editing defaults with every tool standing',
        (tester) async {
      // A fresh store: nothing arranged yet.
      final kv = MemoryKeyValueStore();
      await openToolLinePage(tester, kv);

      // Every tool stands in the line (rows are keyed by id),
      // none waits, and Export is not the user's to remove —
      // it is not listed at all.
      for (final tool in editorTools) {
        expect(
          find.byKey(ValueKey<String>('tool-line-row-${tool.id}')),
          findsOneWidget,
          reason: 'standing row: ${tool.id}',
        );
        expect(
          find.byKey(ValueKey<String>('tool-line-waiting-${tool.id}')),
          findsNothing,
        );
      }
      expect(find.text('Not in your line'), findsNothing);
      // The scope note at the page's foot: the photo editor
      // line, word for word (scrolled into view first — the
      // page is taller than the screen).
      await revealOnPage(
        tester,
        find.textContaining("The photo editor's tools stay as they are."),
      );
      expect(
        find.textContaining("The photo editor's tools stay as they are."),
        findsOneWidget,
      );
      // The line is already the usual one: Reset sleeps.
      final reset = tester.widget<OutlinedButton>(
        find.byKey(const ValueKey<String>('tool-line-reset')),
      );
      expect(reset.onPressed, isNull);
    });

    testWidgets('uncheck takes a tool out and persists; '
        'checking it again appends it at the end', (tester) async {
      final kv = MemoryKeyValueStore();
      await openToolLinePage(tester, kv);

      // Take Effects out: tap its tick (scrolled into view
      // first — its row starts below the fold).
      await revealOnPage(tester, standingCheckbox('effects'));
      await tester.tap(standingCheckbox('effects'));
      await tester.pumpAndSettle();

      // It now waits below (scrolled into view — the waiting
      // section sits at the page's foot), and the saved layout
      // agrees.
      await revealOnPage(
        tester,
        find.byKey(const ValueKey<String>('tool-line-waiting-effects')),
      );
      expect(
        find.byKey(const ValueKey<String>('tool-line-waiting-effects')),
        findsOneWidget,
      );
      expect(
        jsonDecode(kv.data[ToolLineStore.layoutKey]!),
        [
          for (final tool in editorTools)
            if (tool.id != 'effects') tool.id,
        ],
      );

      // Put it back: it joins at the END of the line.
      await tester.tap(waitingCheckbox('effects'));
      await tester.pumpAndSettle();
      expect(
        jsonDecode(kv.data[ToolLineStore.layoutKey]!),
        [
          for (final tool in editorTools)
            if (tool.id != 'effects') tool.id,
          'effects',
        ],
      );
      expect(
        find.byKey(const ValueKey<String>('tool-line-row-effects')),
        findsOneWidget,
      );
    });

    testWidgets('the at-least-four rule refuses live and prints why',
        (tester) async {
      // A store already holding a four-tool line.
      final kv = MemoryKeyValueStore();
      kv.data[ToolLineStore.layoutKey] =
          jsonEncode(['trim', 'size', 'text', 'audio']);
      await openToolLinePage(tester, kv);

      // Try to take Trim out: refused — the row stays standing
      // and ticked, and the saved layout is untouched.
      await tester.tap(standingCheckbox('trim'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Checkbox>(standingCheckbox('trim')).value,
        isTrue,
      );
      expect(
        jsonDecode(kv.data[ToolLineStore.layoutKey]!),
        ['trim', 'size', 'text', 'audio'],
      );
      // And the reason is printed on the page (below the
      // waiting section — scrolled into view to read it).
      await revealOnPage(tester, find.text(toolLineMinimumMessage));
      expect(find.text(toolLineMinimumMessage), findsOneWidget);

      // Adding a fifth tool clears the way (and the refusal):
      // now a removal goes through. (The page stands at its
      // foot after reading the refusal, so the Filters row —
      // above — is revealed by scrolling back up.)
      await revealAbove(tester, waitingCheckbox('filters'));
      await tester.tap(waitingCheckbox('filters'));
      await tester.pumpAndSettle();
      expect(find.text(toolLineMinimumMessage), findsNothing);
      await revealAbove(tester, standingCheckbox('trim'));
      await tester.tap(standingCheckbox('trim'));
      await tester.pumpAndSettle();
      expect(
        jsonDecode(kv.data[ToolLineStore.layoutKey]!),
        ['size', 'text', 'audio', 'filters'],
      );
    });

    testWidgets('dragging a handle reorders the line and persists',
        (tester) async {
      // A short five-tool line, so every row is on screen.
      final kv = MemoryKeyValueStore();
      kv.data[ToolLineStore.layoutKey] =
          jsonEncode(['trim', 'size', 'text', 'audio', 'filters']);
      await openToolLinePage(tester, kv);

      // Drag Filters (the last row) up by its handle, past the
      // rows above it, to the front of the line.
      final handle =
          find.byKey(const ValueKey<String>('tool-line-drag-filters'));
      final gesture = await tester.startGesture(tester.getCenter(handle));
      // A small move first so the drag takes hold, then the
      // long move up, in steps the reorder can follow.
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -110));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -110));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -110));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      // The saved order now starts with Filters, and the rows
      // on the page stand in the same order.
      final saved = jsonDecode(kv.data[ToolLineStore.layoutKey]!);
      expect(saved.first, 'filters');
      expect(saved.length, 5);
      final firstRow = find
          .byKey(const ValueKey<String>('tool-line-row-filters'));
      expect(firstRow, findsOneWidget);
    });

    testWidgets('Reset restores the usual line and persists it',
        (tester) async {
      // A store holding a short custom line.
      final kv = MemoryKeyValueStore();
      kv.data[ToolLineStore.layoutKey] =
          jsonEncode(['audio', 'trim', 'text', 'size']);
      await openToolLinePage(tester, kv);

      // Reset is awake (the line is not the usual one): scroll
      // it into view (it sits at the page's foot) and tap it.
      await revealOnPage(
        tester,
        find.byKey(const ValueKey<String>('tool-line-reset')),
      );
      final reset = tester.widget<OutlinedButton>(
        find.byKey(const ValueKey<String>('tool-line-reset')),
      );
      expect(reset.onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey<String>('tool-line-reset')));
      await tester.pumpAndSettle();

      // The saved layout is the default again, every tool
      // stands, and Reset sleeps once more.
      expect(
        jsonDecode(kv.data[ToolLineStore.layoutKey]!),
        ToolLineLayout.defaults.toolIds,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey<String>('tool-line-reset')),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('without a wired store, Settings shows no Tool line row',
        (tester) async {
      // A Settings screen with no tool-line store (a caller
      // that never wired one) must not invent the row.
      final kv = MemoryKeyValueStore();
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            accountStore: AccountStore(kv),
            defaultsStore: DefaultsStore(kv),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Auto-save project'),
        100,
        scrollable: settingsScrollable(),
      );
      expect(
        find.byKey(const ValueKey<String>('settings-tool-line')),
        findsNothing,
      );
    });
  });

  group('the editor\'s tool line', () {
    testWidgets('a saved layout renders exactly those tools, in that order',
        (tester) async {
      // A store holding a five-tool layout in a custom order.
      final kv = MemoryKeyValueStore();
      kv.data[ToolLineStore.layoutKey] =
          jsonEncode(['audio', 'trim', 'text', 'size', 'filters']);
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: seededState(),
            keyValueStore: kv,
            thumbnailService: FakeThumbnailService(),
            filterPreviewService: FakeFilterPreviewService(),
          ),
        ),
      );
      await pumpFrames(tester);

      // The line holds exactly the five tools, in the saved
      // order, with Export pinned after them — and nothing
      // else (six buttons all fit the test surface at once).
      expect(
        toolLineLabels(tester),
        ['Audio', 'Trim', 'Text', 'Size', 'Filters', 'Export'],
      );
    });

    testWidgets('no saved layout renders today\'s row exactly',
        (tester) async {
      // A wide surface, so the whole row builds at once (the
      // row scrolls sideways on a narrow phone instead).
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // A fresh store: no layout was ever saved.
      final kv = MemoryKeyValueStore();
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: seededState(),
            keyValueStore: kv,
            thumbnailService: FakeThumbnailService(),
            filterPreviewService: FakeFilterPreviewService(),
          ),
        ),
      );
      await pumpFrames(tester);

      // Every tool, in the app's order, Export last — the row
      // exactly as it stood before this wave.
      expect(
        toolLineLabels(tester),
        [
          for (final tool in editorTools) tool.label,
          'Export',
        ],
      );
    });

    testWidgets('a layout changed in Settings is in the line on return',
        (tester) async {
      // The editor over a fresh store; the gear opens Settings,
      // where the user takes Effects out of the line; back in
      // the editor, the line has already re-read the layout.
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final kv = MemoryKeyValueStore();
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: seededState(),
            keyValueStore: kv,
            thumbnailService: FakeThumbnailService(),
            filterPreviewService: FakeFilterPreviewService(),
          ),
        ),
      );
      await pumpFrames(tester);
      expect(toolLineLabels(tester), contains('Effects'));

      // The header gear → Settings (a page over the editor).
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      // Into the Tool line page, and take Effects out.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('settings-tool-line')),
        100,
        scrollable: settingsScrollable(),
      );
      await tester.tap(find.byKey(const ValueKey<String>('settings-tool-line')));
      await tester.pumpAndSettle();
      await tester.tap(standingCheckbox('effects'));
      await tester.pumpAndSettle();

      // Back out of both pages, to the editor.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await pumpFrames(tester);

      // The line re-read the layout on return: no Effects, and
      // everything else stands in the app's order.
      expect(
        toolLineLabels(tester),
        [
          for (final tool in editorTools)
            if (tool.id != 'effects') tool.label,
          'Export',
        ],
      );
    });
  });
}
