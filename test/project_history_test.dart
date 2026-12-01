// project_history_test.dart — Project History (wave 12, the
// Attic): the Library menu's two new actions, the History
// screen's list and empty state, the restore flow end to end,
// and the editor-close rule — a visit that changed the project
// keeps the state it opened with; a visit that changed nothing
// keeps nothing.

import 'dart:io';

import 'package:editor/main.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/project_history_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Pumps the real app over [kv] (a fresh fake when omitted), with
// the fake media services, and lets the shell's first loads land.
Future<MemoryKeyValueStore> pumpShell(
  WidgetTester tester, {
  MemoryKeyValueStore? kv,
}) async {
  // The store the app will run over.
  final store = kv ?? MemoryKeyValueStore();
  await tester.pumpWidget(EditorApp(
    keyValueStore: store,
    thumbnailService: FakeThumbnailService(),
    filterPreviewService: FakeFilterPreviewService(),
  ));
  await tester.pumpAndSettle();
  return store;
}

// Taps one destination in the bottom navigation bar, by its label.
Future<void> goToTab(WidgetTester tester, String label) async {
  // The label inside the NavigationBar (unambiguous).
  final destination = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
  expect(destination, findsOneWidget, reason: 'tab: $label');
  await tester.tap(destination);
  await tester.pumpAndSettle();
}

// Seeds the library with one project holding one real 10-second
// clip, the way a user's saved work looks. The clip's file is a
// real (empty) temp file — the library's lenient load drops
// clips whose files are gone, so a fake path would silently
// empty the project.
Future<ProjectSummary> seedProject(
  WidgetTester tester,
  MemoryKeyValueStore kv, {
  String name = 'Beach Trip',
}) async {
  // The temp stand-in for the user's video.
  final dir = Directory.systemTemp.createTempSync('editor_hist_');
  addTearDown(() => dir.deleteSync(recursive: true));
  final video = File('${dir.path}/beach.mp4')..writeAsBytesSync([]);
  // The project: one clip, ten seconds.
  final project = Project(clips: [
    Clip(
      id: 'clip-1',
      sourcePath: video.path,
      fileName: 'beach.mp4',
      sourceDuration: const Duration(seconds: 10),
      trimStart: Duration.zero,
      trimEnd: const Duration(seconds: 10),
    ),
  ]);
  return ProjectLibrary(kv).create(name: name, project: project);
}

// Opens the seeded project's Library menu.
Future<void> openMenu(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
}

// Opens the seeded project in the editor, from its Library row.
Future<void> openEditorFromLibrary(WidgetTester tester) async {
  // The row is a ListTile (Home's recents cards are not), which
  // keeps the finder unambiguous with all four tabs built.
  await tester.tap(
    find.descendant(
      of: find.byType(ListTile),
      matching: find.text('Beach Trip'),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(HomeScreen), findsOneWidget);
}

// Taps the editor's back button (scoped to an app bar: the tool
// line's Move Left tool wears the same arrow icon).
Future<void> tapEditorBack(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AppBar),
      matching: find.byIcon(Icons.arrow_back),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(HomeScreen), findsNothing);
}

void main() {
  group('formatHistoryDateTime', () {
    test('an evening reads in the plain shape', () {
      expect(
        formatHistoryDateTime(DateTime(2026, 11, 29, 20, 41)),
        '29 Nov, 8:41 pm',
      );
    });

    test('midnight and noon both read as 12', () {
      expect(
        formatHistoryDateTime(DateTime(2026, 1, 3, 0, 5)),
        '3 Jan, 12:05 am',
      );
      expect(
        formatHistoryDateTime(DateTime(2026, 1, 3, 12, 0)),
        '3 Jan, 12:00 pm',
      );
    });

    test('a morning pads its minutes', () {
      expect(
        formatHistoryDateTime(DateTime(2026, 6, 7, 9, 3)),
        '7 Jun, 9:03 am',
      );
    });
  });

  testWidgets('the Library menu offers Save this moment and History',
      (tester) async {
    final kv = MemoryKeyValueStore();
    await seedProject(tester, kv);
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Library');

    // The menu carries the two new actions beside the old ones.
    await openMenu(tester);
    expect(find.text('Save this moment'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('Save this moment keeps a moment and says so',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final summary = await seedProject(tester, kv);
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Library');

    // Menu → Save this moment.
    await openMenu(tester);
    await tester.tap(find.text('Save this moment'));
    await tester.pumpAndSettle();

    // The plain confirmation line shows...
    expect(
      find.text('This moment is saved — find it in History.'),
      findsOneWidget,
    );
    // ...and the moment really is in the store, noted by hand.
    final moments = await ProjectLibrary(kv).history(summary.id);
    expect(moments.length, 1);
    expect(moments.single.note, ProjectLibrary.noteSavedByHand);
    expect(moments.single.project.clips.length, 1);
  });

  testWidgets('the History screen lists moments with their facts',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final summary = await seedProject(tester, kv);
    // One kept moment of the project as it stands, at a known time.
    final library = ProjectLibrary(kv);
    final project = await library.load(summary.id);
    await library.addHistoryEntry(
      summary.id,
      projectJson: project!.toJson(),
      note: ProjectLibrary.noteSavedByHand,
      savedAt: DateTime(2026, 11, 29, 20, 41),
    );
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Library');

    // Menu → History.
    await openMenu(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectHistoryScreen), findsOneWidget);

    // The project's name, the printed limit, and the moment: its
    // date in the plain shape, its note, its clips and length.
    expect(find.text('Beach Trip'), findsOneWidget);
    expect(
      find.textContaining('saved moments are kept here'),
      findsOneWidget,
    );
    expect(find.text('29 Nov, 8:41 pm'), findsOneWidget);
    expect(find.textContaining('Saved by hand'), findsOneWidget);
    expect(find.textContaining('1 clip · 10.0s total'), findsOneWidget);
    expect(find.text('Restore'), findsOneWidget);
  });

  testWidgets('the History screen empty state tells the truth',
      (tester) async {
    final kv = MemoryKeyValueStore();
    await seedProject(tester, kv);
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Library');

    // Menu → History, on a project with nothing kept yet.
    await openMenu(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectHistoryScreen), findsOneWidget);
    expect(
      find.text(
        'No saved moments yet. They appear here when you leave '
        'the editor after changing a project, or when you tap '
        'Save this moment.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('restore flow: confirm, put back, and say so',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final summary = await seedProject(tester, kv);
    final library = ProjectLibrary(kv);
    // The project as it stands: retitled "Now", square canvas.
    final standing = (await library.load(summary.id))!.copyWith(
      canvas: CanvasPreset.square11,
      title: const TitleSettings(text: 'Now'),
    );
    await library.save(summary.id, standing);
    // An earlier moment of it: landscape, titled "Then".
    await library.addHistoryEntry(
      summary.id,
      projectJson: standing.copyWith(
        canvas: CanvasPreset.landscape169,
        title: const TitleSettings(text: 'Then'),
      ).toJson(),
      note: ProjectLibrary.noteSavedByHand,
      savedAt: DateTime(2026, 11, 29, 20, 41),
    );
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Library');

    // Menu → History → the moment's Restore.
    await openMenu(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();

    // The confirm dialog says what will happen, plainly.
    expect(find.text('Restore this version?'), findsOneWidget);
    expect(
      find.text(
        'This will replace the project as it is now. '
        'The way it is now will be kept in History too.',
      ),
      findsOneWidget,
    );
    // Confirm, in the dialog (the list's Restore buttons share
    // the word, so the finder is scoped to the dialog).
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Restore'),
      ),
    );
    await tester.pumpAndSettle();

    // Back on the Library list, with the plain line saying which
    // version is back.
    expect(find.byType(ProjectHistoryScreen), findsNothing);
    expect(
      find.text('Restored the version from 29 Nov, 8:41 pm.'),
      findsOneWidget,
    );
    // The store agrees: the project IS the moment now...
    final loaded = await library.load(summary.id);
    expect(loaded!.canvas, CanvasPreset.landscape169);
    expect(loaded.title.text, 'Then');
    // ...and the way it stood was kept first, so this restore
    // can itself be undone from the same list.
    final moments = await library.history(summary.id);
    expect(moments.first.note, ProjectLibrary.noteBeforeRestore);
    expect(moments.first.project.title.text, 'Now');
  });

  testWidgets(
      'leaving the editor after a change keeps the opening moment',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final summary = await seedProject(tester, kv);
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Library');

    // Open the project, then let a change land in its slot the
    // way the editor's own auto-save lands it (a committed edit
    // is, to the store, exactly this save).
    await openEditorFromLibrary(tester);
    final library = ProjectLibrary(kv);
    final opening = await library.load(summary.id);
    await library.save(
      summary.id,
      opening!.copyWith(title: const TitleSettings(text: 'Changed')),
    );

    // Leave the editor.
    await tapEditorBack(tester);

    // The visit kept the OPENING state as a moment: the project
    // as it was when the visit began (no title), noted as such —
    // while the project itself keeps the change.
    final moments = await library.history(summary.id);
    expect(moments.length, 1);
    expect(moments.single.note, ProjectLibrary.noteBeforeVisit);
    expect(moments.single.project.title.text, '');
    expect(moments.single.project.clips.length, 1);
    expect((await library.load(summary.id))!.title.text, 'Changed');
  });

  testWidgets('leaving the editor with no change keeps nothing',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final summary = await seedProject(tester, kv);
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Library');

    // Open and leave without touching anything.
    await openEditorFromLibrary(tester);
    await tapEditorBack(tester);

    // No moment: a copy of exactly what the project still is
    // would only be noise in the list.
    expect(await ProjectLibrary(kv).history(summary.id), isEmpty);
  });
}
