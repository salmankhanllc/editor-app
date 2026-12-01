// library_search_test.dart — wave 59: find a project fast.
// The Library gains a search field (filters by name as the
// user types, case-insensitive, partial matches count) and a
// sort choice (Newest first / Oldest first / Name A–Z) that is
// remembered across restarts while the search text is not.
// Searching and sorting are a VIEW: the stored library — the
// index string and every payload — must come through them
// byte-identical, and a row action taken from a filtered view
// must land on the project the row names (identity by id).

import 'dart:convert';

import 'package:editor/main.dart';
import 'package:editor/models/project.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/app_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// The search field and the sort choice, addressed by their keys.
const searchKey = ValueKey<String>('library-search');
const searchClearKey = ValueKey<String>('library-search-clear');
const sortKey = ValueKey<String>('library-sort');

// Pumps the real app over [kv], with the fake media services,
// and lets the shell's first loads land (the app_shell_test
// pattern).
Future<void> pumpShell(WidgetTester tester, MemoryKeyValueStore kv) async {
  await tester.pumpWidget(EditorApp(
    keyValueStore: kv,
    thumbnailService: FakeThumbnailService(),
    filterPreviewService: FakeFilterPreviewService(),
  ));
  await tester.pumpAndSettle();
}

// Taps one destination in the bottom navigation bar, by its
// label (the app_shell_test pattern).
Future<void> goToTab(WidgetTester tester, String label) async {
  final destination = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
  expect(destination, findsOneWidget, reason: 'tab: $label');
  await tester.tap(destination);
  await tester.pumpAndSettle();
}

// Seeds the library with projects whose names and last-change
// times are exactly the ones given, by writing the stored
// index and payloads directly (ProjectLibrary.create stamps
// "now", which cannot express a chosen order). Each project's
// last change is [ageSeconds] before the moment of seeding —
// ages keep the seeded dates near now, so the lists' relative
// dates read "Today" as a real library's would. Each payload
// is an empty project: the rows list by name and date, and the
// payload only adds the "total" line.
void seedDatedProjects(
  MemoryKeyValueStore kv,
  List<({String id, String name, int ageSeconds})> projects,
) {
  // The moment the ages count back from.
  final now = DateTime.now().millisecondsSinceEpoch;
  // The index, in the stored shape ProjectSummary.toJson writes.
  kv.data['projects.index'] = jsonEncode([
    for (final project in projects)
      {
        'id': project.id,
        'name': project.name,
        'createdAt': now - project.ageSeconds * 1000,
        'updatedAt': now - project.ageSeconds * 1000,
      },
  ]);
  // Each project's payload under its own key.
  for (final project in projects) {
    kv.data['project.${project.id}'] =
        jsonEncode(Project.empty().toJson());
  }
}

// The names of the project rows currently on screen, in
// top-to-bottom order. (Row titles are Text widgets; the search
// field's own text is not, so typed words never pose as a row.)
List<String> visibleRowNames(WidgetTester tester, List<String> names) {
  // Each standing name with its height on screen.
  final standing = <({String name, double dy})>[];
  for (final name in names) {
    // This name's row title, when it stands.
    final finder = find.text(name);
    if (finder.evaluate().isEmpty) continue;
    standing.add((name: name, dy: tester.getTopLeft(finder).dy));
  }
  // Top to bottom is the list's order.
  standing.sort((a, b) => a.dy.compareTo(b.dy));
  return [for (final row in standing) row.name];
}

// Picks an order from the sort choice, by its label.
Future<void> chooseSort(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(sortKey));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('search filters by name — case-insensitive, partial',
      (tester) async {
    // Three projects, newest change first: Beach Trip, Beach
    // Day, Mountain Hike.
    final kv = MemoryKeyValueStore();
    seedDatedProjects(kv, [
      (id: 'p1', name: 'Beach Trip', ageSeconds: 0),
      (id: 'p2', name: 'Beach Day', ageSeconds: 60),
      (id: 'p3', name: 'Mountain Hike', ageSeconds: 120),
    ]);
    await pumpShell(tester, kv);
    await goToTab(tester, 'Library');

    // The search field and the sort choice stand, and the whole
    // list shows, newest first.
    expect(find.byKey(searchKey), findsOneWidget);
    expect(find.byKey(sortKey), findsOneWidget);
    const names = ['Beach Trip', 'Beach Day', 'Mountain Hike'];
    expect(visibleRowNames(tester, names), names);

    // Uppercase words still match (case never matters).
    await tester.enterText(find.byKey(searchKey), 'BEACH');
    await tester.pumpAndSettle();
    expect(
      visibleRowNames(tester, names),
      ['Beach Trip', 'Beach Day'],
    );
    expect(find.text('Mountain Hike'), findsNothing);

    // A partial word matches too.
    await tester.enterText(find.byKey(searchKey), 'each');
    await tester.pumpAndSettle();
    expect(
      visibleRowNames(tester, names),
      ['Beach Trip', 'Beach Day'],
    );

    // A word only one name holds narrows the list to it.
    await tester.enterText(find.byKey(searchKey), 'trip');
    await tester.pumpAndSettle();
    expect(visibleRowNames(tester, names), ['Beach Trip']);
  });

  testWidgets('no match says so plainly; clearing brings the list back',
      (tester) async {
    final kv = MemoryKeyValueStore();
    seedDatedProjects(kv, [
      (id: 'p1', name: 'Beach Trip', ageSeconds: 0),
      (id: 'p2', name: 'Beach Day', ageSeconds: 60),
      (id: 'p3', name: 'Mountain Hike', ageSeconds: 120),
    ]);
    await pumpShell(tester, kv);
    await goToTab(tester, 'Library');

    // Words no project holds: the no-match line names them...
    await tester.enterText(find.byKey(searchKey), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text("No projects match 'zzz'."), findsOneWidget);
    // ...and the empty-library state does NOT stand in for it.
    expect(
      find.text('No projects yet — start your first video.'),
      findsNothing,
    );

    // One tap on the clear button: the field empties and the
    // whole list is back.
    await tester.tap(find.byKey(searchClearKey));
    await tester.pumpAndSettle();
    expect(find.text("No projects match 'zzz'."), findsNothing);
    expect(
      tester.widget<TextField>(find.byKey(searchKey)).controller!.text,
      '',
    );
    expect(
      visibleRowNames(
        tester,
        ['Beach Trip', 'Beach Day', 'Mountain Hike'],
      ),
      ['Beach Trip', 'Beach Day', 'Mountain Hike'],
    );
  });

  testWidgets('the sort choice orders the list three ways',
      (tester) async {
    // Names and dates chosen so the three orders all differ:
    // newest = Zebra, apple, Mango; oldest = the reverse;
    // A–Z (case folded) = apple, Mango, Zebra.
    final kv = MemoryKeyValueStore();
    seedDatedProjects(kv, [
      (id: 'p1', name: 'Zebra', ageSeconds: 0),
      (id: 'p2', name: 'apple', ageSeconds: 60),
      (id: 'p3', name: 'Mango', ageSeconds: 120),
    ]);
    await pumpShell(tester, kv);
    await goToTab(tester, 'Library');
    const names = ['Zebra', 'apple', 'Mango'];

    // The standing order: newest first.
    expect(visibleRowNames(tester, names), ['Zebra', 'apple', 'Mango']);

    // Oldest first reverses it, and the choice is written to
    // the store under its key, as the enum's name.
    await chooseSort(tester, 'Oldest first');
    expect(visibleRowNames(tester, names), ['Mango', 'apple', 'Zebra']);
    expect(kv.data['library.sort'], 'oldestFirst');

    // Name A–Z folds case: "apple" leads the capitals.
    await chooseSort(tester, 'Name A–Z');
    expect(visibleRowNames(tester, names), ['apple', 'Mango', 'Zebra']);
    expect(kv.data['library.sort'], 'nameAZ');

    // And back to newest first.
    await chooseSort(tester, 'Newest first');
    expect(visibleRowNames(tester, names), ['Zebra', 'apple', 'Mango']);
    expect(kv.data['library.sort'], 'newestFirst');
  });

  testWidgets('the sort is remembered across a restart; the search is not',
      (tester) async {
    final kv = MemoryKeyValueStore();
    seedDatedProjects(kv, [
      (id: 'p1', name: 'Zebra', ageSeconds: 0),
      (id: 'p2', name: 'apple', ageSeconds: 60),
      (id: 'p3', name: 'Mango', ageSeconds: 120),
    ]);
    await pumpShell(tester, kv);
    await goToTab(tester, 'Library');

    // Choose Oldest first, and leave a search standing.
    await chooseSort(tester, 'Oldest first');
    await tester.enterText(find.byKey(searchKey), 'zeb');
    await tester.pumpAndSettle();
    expect(visibleRowNames(tester, ['Zebra', 'apple', 'Mango']), ['Zebra']);

    // A restart: the app leaves the screen entirely (pumping
    // the same app again would keep the old widgets' state —
    // a restart does not), then a fresh app opens over the
    // same store.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await pumpShell(tester, kv);
    await goToTab(tester, 'Library');

    // The sort choice survived (the dropdown stands on it, and
    // the order is oldest first)...
    expect(
      tester.widget<DropdownButton<LibrarySort>>(find.byKey(sortKey)).value,
      LibrarySort.oldestFirst,
    );
    expect(
      visibleRowNames(tester, ['Zebra', 'apple', 'Mango']),
      ['Mango', 'apple', 'Zebra'],
    );
    // ...but the search did not: the field is empty and the
    // whole list shows.
    expect(
      tester.widget<TextField>(find.byKey(searchKey)).controller!.text,
      '',
    );
  });

  testWidgets('searching and sorting never touch the stored library',
      (tester) async {
    final kv = MemoryKeyValueStore();
    seedDatedProjects(kv, [
      (id: 'p1', name: 'Zebra', ageSeconds: 0),
      (id: 'p2', name: 'apple', ageSeconds: 60),
      (id: 'p3', name: 'Mango', ageSeconds: 120),
    ]);
    // The stored project data, exactly as seeded: the index
    // string and every payload string.
    final indexBefore = kv.data['projects.index'];
    final payloadsBefore = {
      for (final id in ['p1', 'p2', 'p3']) id: kv.data['project.$id'],
    };
    await pumpShell(tester, kv);
    await goToTab(tester, 'Library');

    // Search, clear, and run through every sort order.
    await tester.enterText(find.byKey(searchKey), 'a');
    await tester.pumpAndSettle();
    await chooseSort(tester, 'Name A–Z');
    await chooseSort(tester, 'Oldest first');
    await tester.tap(find.byKey(searchClearKey));
    await tester.pumpAndSettle();

    // The stored library is byte-identical: the view never
    // wrote to it. (The sort choice's own key is the one new
    // key, and it is not project data.)
    expect(kv.data['projects.index'], indexBefore);
    for (final id in ['p1', 'p2', 'p3']) {
      expect(kv.data['project.$id'], payloadsBefore[id], reason: id);
    }
    // And the library still reads newest first — its own
    // standing order, untouched by the view's.
    expect(
      (await ProjectLibrary(kv).list()).map((s) => s.name).toList(),
      ['Zebra', 'apple', 'Mango'],
    );
  });

  testWidgets('delete under a filter removes the row the user picked',
      (tester) async {
    // Two apples and a banana. Newest first the apples stand
    // Apple Two, Apple One; filtered to "apple", the SECOND
    // visible row is Apple One — the one this test deletes.
    final kv = MemoryKeyValueStore();
    seedDatedProjects(kv, [
      (id: 'a1', name: 'Apple One', ageSeconds: 120),
      (id: 'b1', name: 'Banana', ageSeconds: 60),
      (id: 'a2', name: 'Apple Two', ageSeconds: 0),
    ]);
    await pumpShell(tester, kv);
    await goToTab(tester, 'Library');

    // Filter to the apples: two rows stand.
    await tester.enterText(find.byKey(searchKey), 'apple');
    await tester.pumpAndSettle();
    const names = ['Apple One', 'Apple Two', 'Banana'];
    expect(visibleRowNames(tester, names), ['Apple Two', 'Apple One']);

    // The second visible row's menu → Delete.
    await tester.tap(find.byIcon(Icons.more_vert).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    // The confirm dialog names the row's own project — Apple
    // One, not the row above it. (Scoped to the dialog: the
    // row behind it carries the same name.)
    expect(find.text('Delete this project?'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('Apple One'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    // The store agrees: Apple One is gone; Apple Two and
    // Banana remain, untouched.
    expect(
      (await ProjectLibrary(kv).list()).map((s) => s.name).toList(),
      ['Apple Two', 'Banana'],
    );
    // The filtered view now shows only Apple Two...
    expect(visibleRowNames(tester, names), ['Apple Two']);
    // ...and clearing the search shows the two survivors.
    await tester.tap(find.byKey(searchClearKey));
    await tester.pumpAndSettle();
    expect(visibleRowNames(tester, names), ['Apple Two', 'Banana']);
  });

  testWidgets('an empty library has no search and keeps its empty state',
      (tester) async {
    // A fresh store: no projects at all.
    final kv = MemoryKeyValueStore();
    await pumpShell(tester, kv);
    await goToTab(tester, 'Library');

    // No search field, no sort choice — nothing to search.
    expect(find.byKey(searchKey), findsNothing);
    expect(find.byKey(sortKey), findsNothing);
    // The empty state is exactly the one that always stood.
    expect(find.text('Your projects live here.'), findsOneWidget);
    expect(
      find.text('No projects yet — start your first video.'),
      findsOneWidget,
    );
  });
}
