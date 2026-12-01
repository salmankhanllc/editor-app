// project_takes_test.dart — Takes (wave 48): named snapshots
// of the whole project, kept in the project's own list in the
// library, and gone back to from the editor.
//
// Three levels, like the wave-12 history tests they stand
// beside: the library's takes list itself (naming, the cap and
// its eviction, restore with its "Before going back" safety
// take, delete, duplication leaving takes behind), the editor
// state's wholesale replacement a restore lands through, and
// the editor → Takes screen flow end to end.
//
// The lenient decode behind every entry looks at the REAL
// disk, so clip tests create real (tiny, empty) files in a
// temp directory — only their existence matters.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/project_takes_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A small project with one real 10-second clip and a title, so
// saves have something to prove and takes have facts to show.
Project projectWith(String clipPath, {String title = ''}) {
  return Project(
    title: TitleSettings(text: title),
    clips: [
      Clip(
        id: 'clip-1',
        sourcePath: clipPath,
        fileName: 'a.mp4',
        sourceDuration: const Duration(seconds: 10),
        trimStart: Duration.zero,
        trimEnd: const Duration(seconds: 10),
      ),
    ],
  );
}

// Pumps a fixed stretch of frames instead of pumpAndSettle:
// the video editor's preview spinner (the fake clips never
// become a ready player) schedules frames forever, so "settle"
// never comes on that screen — the panel tests' bounded pump,
// copied.
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// Pumps until [finder] matches nothing (or the bound runs
// out): a popped route's exit animation keeps its screen in
// the tree for a while after the pop — and the work behind a
// dialog's confirm only starts once its own exit finishes —
// so "gone" is polled, not assumed after a fixed stretch.
Future<void> pumpUntilGone(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 40 && finder.evaluate().isNotEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  // A fresh fake store and library per test.
  late MemoryKeyValueStore kv;
  late ProjectLibrary library;
  // The temp folder holding the tests' real clip files.
  late Directory dir;
  // Two real (empty) clip files: two projects' footage.
  late String fileA;
  late String fileB;

  setUp(() async {
    kv = MemoryKeyValueStore();
    library = ProjectLibrary(kv);
    dir = await Directory.systemTemp.createTemp('editor_takes_');
    fileA = await File('${dir.path}/a.mp4').create().then((f) => f.path);
    fileB = await File('${dir.path}/b.mp4').create().then((f) => f.path);
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  group('the library takes list', () {
    test('takes are named in order, counted per project, and '
        'two projects never mix', () async {
      // Two projects, each with its own footage.
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'A'),
      );
      final b = await library.create(
        name: 'B',
        project: projectWith(fileB, title: 'B'),
      );

      // A takes two versions; B takes one of its own.
      expect(
        await library.saveTake(
          a.id,
          projectJson: projectWith(fileA, title: 'A1').toJson(),
        ),
        'Take 1',
      );
      expect(
        await library.saveTake(
          a.id,
          projectJson: projectWith(fileA, title: 'A2').toJson(),
        ),
        'Take 2',
      );
      expect(
        await library.saveTake(
          b.id,
          projectJson: projectWith(fileB, title: 'B1').toJson(),
        ),
        'Take 1',
      );

      // A's list: newest first, its own versions only.
      final aTakes = await library.takes(a.id);
      expect(aTakes.map((t) => t.note), ['Take 2', 'Take 1']);
      expect(aTakes.first.project.title.text, 'A2');
      expect(aTakes.last.project.title.text, 'A1');
      // B's list: its own first take, nothing of A's.
      final bTakes = await library.takes(b.id);
      expect(bTakes.single.note, 'Take 1');
      expect(bTakes.single.project.title.text, 'B1');
    });

    test('takes survive a fresh library over the same store '
        '(an app restart)', () async {
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'A'),
      );
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'Kept').toJson(),
        savedAt: DateTime(2026, 11, 30, 20, 41),
      );

      // A brand-new library over the same strings — the next
      // launch's view of the phone.
      final reopened = ProjectLibrary(kv);
      final takes = await reopened.takes(a.id);
      expect(takes.single.note, 'Take 1');
      expect(takes.single.savedAt, DateTime(2026, 11, 30, 20, 41));
      expect(takes.single.project.title.text, 'Kept');
    });

    test('saving a take never touches the stored payload', () async {
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'Standing'),
      );
      // The payload exactly as stored, before any take.
      final payloadBefore = kv.data['project.${a.id}'];

      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'Other').toJson(),
      );

      // Byte for byte the same payload: takes live in their own
      // list, never inside the project's JSON.
      expect(kv.data['project.${a.id}'], payloadBefore);
      expect(
        jsonEncode((await library.load(a.id))!.toJson()),
        jsonEncode(projectWith(fileA, title: 'Standing').toJson()),
      );
    });

    test('the numbering continues past a deleted take', () async {
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'A'),
      );
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'A1').toJson(),
      );
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'A2').toJson(),
      );
      // Delete Take 1, then save again: the new take is Take 3,
      // never a second "Take 2" standing beside the first.
      final take1 = (await library.takes(a.id))
          .firstWhere((t) => t.note == 'Take 1');
      await library.deleteTake(a.id, take1);
      expect(
        await library.saveTake(
          a.id,
          projectJson: projectWith(fileA, title: 'A3').toJson(),
        ),
        'Take 3',
      );
      expect(
        (await library.takes(a.id)).map((t) => t.note),
        ['Take 3', 'Take 2'],
      );
    });

    test('the cap: the 11th take removes the oldest one',
        () async {
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'A'),
      );
      // Eleven takes, a minute apart.
      for (var i = 1; i <= 11; i++) {
        await library.saveTake(
          a.id,
          projectJson: projectWith(fileA, title: 'V$i').toJson(),
          savedAt: DateTime(2026, 11, 30, 10, i),
        );
      }
      // Ten stand: Take 1 is gone, Take 2 is the oldest left,
      // Take 11 heads the list.
      final takes = await library.takes(a.id);
      expect(takes, hasLength(ProjectLibrary.takesLimit));
      expect(takes.first.note, 'Take 11');
      expect(takes.last.note, 'Take 2');
      expect(takes.map((t) => t.note), isNot(contains('Take 1')));
    });

    test('the auto "Before going back" takes count toward the '
        'cap and outlive ordinary ones', () async {
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'A'),
      );
      // Nine ordinary takes.
      for (var i = 1; i <= 9; i++) {
        await library.saveTake(
          a.id,
          projectJson: projectWith(fileA, title: 'V$i').toJson(),
          savedAt: DateTime(2026, 11, 30, 10, i),
        );
      }
      // A restore: the auto take brings the list to the cap.
      final take1 = (await library.takes(a.id))
          .firstWhere((t) => t.note == 'Take 1');
      await library.restoreTake(
        a.id,
        take1,
        currentJson: projectWith(fileA, title: 'Current').toJson(),
        savedAt: DateTime(2026, 11, 30, 20, 41),
      );
      var takes = await library.takes(a.id);
      expect(takes, hasLength(10));
      expect(takes.first.note, 'Before going back — 8:41 pm');

      // One more ordinary take: the list stays at the cap, the
      // AUTO take survives, and the oldest ORDINARY take goes.
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'New').toJson(),
      );
      takes = await library.takes(a.id);
      expect(takes, hasLength(10));
      expect(
        takes.map((t) => t.note),
        contains('Before going back — 8:41 pm'),
      );
      expect(takes.map((t) => t.note), isNot(contains('Take 1')));
      expect(takes.map((t) => t.note), contains('Take 2'));
    });

    test('restoreTake returns the exact earlier project value '
        'and keeps the present as an auto take', () async {
      // The project as it stands: titled "Now".
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'Now'),
      );
      // A take of an earlier version: titled "Then".
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'Then').toJson(),
      );
      final entry = (await library.takes(a.id)).single;

      // Go back, at a known time.
      final restored = await library.restoreTake(
        a.id,
        entry,
        currentJson: projectWith(fileA, title: 'Now').toJson(),
        savedAt: DateTime(2026, 11, 30, 20, 41),
      );
      expect(restored, isTrue);

      // The stored project IS the take now, field for field.
      expect(
        jsonEncode((await library.load(a.id))!.toJson()),
        jsonEncode(projectWith(fileA, title: 'Then').toJson()),
      );
      // And the way it stood was kept first, as a take in the
      // same list — so this restore can itself be gone back from.
      final takes = await library.takes(a.id);
      expect(takes.first.note, 'Before going back — 8:41 pm');
      expect(takes.first.project.title.text, 'Now');
      expect(takes.last.note, 'Take 1');
    });

    test('restoreTake without a live payload keeps the stored '
        'one as the auto take', () async {
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'Stored'),
      );
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'Then').toJson(),
      );
      final entry = (await library.takes(a.id)).single;

      // No currentJson: the stored payload is the present.
      expect(await library.restoreTake(a.id, entry), isTrue);
      final takes = await library.takes(a.id);
      expect(takes.first.note, startsWith('Before going back — '));
      expect(takes.first.project.title.text, 'Stored');
      expect((await library.load(a.id))!.title.text, 'Then');
    });

    test('restoreTake for an unknown id changes nothing',
        () async {
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'Now'),
      );
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'Then').toJson(),
      );
      final entry = (await library.takes(a.id)).single;

      // A project the index does not know: refuse, touch nothing.
      expect(
        await library.restoreTake('no-such-project', entry),
        isFalse,
      );
      expect((await library.load(a.id))!.title.text, 'Now');
      expect(await library.takes(a.id), hasLength(1));
    });

    test('deleteTake removes only the named take', () async {
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'A'),
      );
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'A1').toJson(),
        savedAt: DateTime(2026, 11, 30, 10, 1),
      );
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'A2').toJson(),
        savedAt: DateTime(2026, 11, 30, 10, 2),
      );
      // Delete the newer one (the list's head).
      final head = (await library.takes(a.id)).first;
      await library.deleteTake(a.id, head);

      // Take 1 stands alone; the project itself never moved.
      final takes = await library.takes(a.id);
      expect(takes.single.note, 'Take 1');
      expect((await library.load(a.id))!.title.text, 'A');
    });

    test('duplicate copies the project but NOT its takes',
        () async {
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'A'),
      );
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'A1').toJson(),
      );
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'A2').toJson(),
      );

      // The copy: the same project, a fresh past.
      final copy = await library.duplicate(a.id);
      expect(copy, isNotNull);
      expect((await library.load(copy!.id))!.title.text, 'A');
      expect(await library.takes(copy.id), isEmpty);
      // The source keeps its takes.
      expect(await library.takes(a.id), hasLength(2));
    });

    test('delete removes the takes with the project', () async {
      final a = await library.create(
        name: 'A',
        project: projectWith(fileA, title: 'A'),
      );
      await library.saveTake(
        a.id,
        projectJson: projectWith(fileA, title: 'A1').toJson(),
      );
      expect(await library.takes(a.id), hasLength(1));
      await library.delete(a.id);
      // The takes are gone — key and all.
      expect(await library.takes(a.id), isEmpty);
      expect(kv.data.containsKey('project.${a.id}.takes'), isFalse);
    });

    test('corrupt takes are skipped; sound ones still list',
        () async {
      final a = await library.create(name: 'A');
      // A hand-damaged takes list: a number, a take with an
      // unreadable date, and one sound take.
      kv.data['project.${a.id}.takes'] = jsonEncode([
        42,
        {
          'savedAt': 'not a date at all',
          'note': 'Broken date',
          'project': Project.empty().toJson(),
        },
        {
          'savedAt': DateTime(2026, 11, 30, 20, 41).toIso8601String(),
          'note': 'Take 1',
          'project': projectWith(fileA, title: 'Sound').toJson(),
        },
      ]);
      final takes = await library.takes(a.id);
      expect(takes.single.note, 'Take 1');
      expect(takes.single.project.title.text, 'Sound');
    });
  });

  group('EditorState.replaceProject (the restore landing)', () {
    test('the value swaps, both stacks clear, the selection '
        'clears, and the auto-save is told', () {
      // A state that has edited twice and undone once: an undo
      // step AND a redo step both stand, and a clip is selected.
      final told = <Project>[];
      final state = EditorState(onProjectChanged: told.add);
      state.addClips([
        state.makeClip(
          sourcePath: '/media/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: const Duration(seconds: 5),
        ),
      ]);
      state.setCanvas(CanvasPreset.square11);
      state.undo();
      expect(state.canUndo, isTrue);
      expect(state.canRedo, isTrue);
      expect(state.selectedClipId, isNotNull);

      // A take goes back: the whole project is replaced.
      final restored = projectWith('/media/a.mp4', title: 'Then');
      state.replaceProject(restored);

      // The restored project stands, exactly...
      expect(state.project.title.text, 'Then');
      expect(state.project.clips.single.id, 'clip-1');
      // ...with a fresh state's clean slate: nothing to undo or
      // redo (the edits belonged to the replaced project), and
      // nothing selected.
      expect(state.canUndo, isFalse);
      expect(state.canRedo, isFalse);
      expect(state.selectedClipId, isNull);
      // The auto-save heard the restored project.
      expect(told.last.title.text, 'Then');
    });

    test('clip numbering continues past the restored clips, '
        'and never goes backward', () {
      final state = EditorState();
      // The restored project carries clip-7: the next made clip
      // is clip-8, never a reused id.
      state.replaceProject(Project(clips: [
        Clip(
          id: 'clip-7',
          sourcePath: '/media/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: const Duration(seconds: 5),
          trimStart: Duration.zero,
          trimEnd: const Duration(seconds: 5),
        ),
      ]));
      expect(
        state
            .makeClip(
              sourcePath: '/media/b.mp4',
              fileName: 'b.mp4',
              sourceDuration: const Duration(seconds: 5),
            )
            .id,
        'clip-8',
      );
      // A later restore carrying only clip-2 does not rewind
      // the counter either: ids are never reused.
      state.replaceProject(Project(clips: [
        Clip(
          id: 'clip-2',
          sourcePath: '/media/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: const Duration(seconds: 5),
          trimStart: Duration.zero,
          trimEnd: const Duration(seconds: 5),
        ),
      ]));
      expect(
        state
            .makeClip(
              sourcePath: '/media/c.mp4',
              fileName: 'c.mp4',
              sourceDuration: const Duration(seconds: 5),
            )
            .id,
        'clip-9',
      );
    });
  });

  group('the editor Takes flow', () {
    // Seeds the store with one project ('Beach Trip', one real
    // clip, titled as given) and builds the editor state over
    // it the way the shell does — the auto-save wired into the
    // project's own slot.
    Future<({ProjectSummary summary, EditorState state})> seedEditor(
      String title,
    ) async {
      final summary = await library.create(
        name: 'Beach Trip',
        project: projectWith(fileA, title: title),
      );
      final state = EditorState(
        initialProject: await library.load(summary.id),
        onProjectChanged: (changed) =>
            unawaited(library.save(summary.id, changed)),
      );
      return (summary: summary, state: state);
    }

    // Pumps the editor the way the shell pushes it (the fake
    // media services, every file present so the wave-44 notice
    // stays out of these tests).
    Future<void> pumpEditor(
      WidgetTester tester, {
      required EditorState state,
      required String? projectId,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            keyValueStore: kv,
            projectId: projectId,
            projectName: 'Beach Trip',
            thumbnailService: FakeThumbnailService(),
            filterPreviewService: FakeFilterPreviewService(),
            fileExists: (_) => true,
          ),
        ),
      );
      await pumpFrames(tester);
    }

    // Opens the Takes screen from the editor's header.
    Future<void> openTakes(WidgetTester tester) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('header-takes')),
      );
      await pumpFrames(tester);
      expect(find.byType(ProjectTakesScreen), findsOneWidget);
    }

    testWidgets('the header carries Takes only with a project id',
        (tester) async {
      final seeded = await seedEditor('Now');

      // With the id: the button stands.
      await pumpEditor(tester, state: seeded.state, projectId: seeded.summary.id);
      expect(
        find.byKey(const ValueKey<String>('header-takes')),
        findsOneWidget,
      );

      // Without one (a standalone editor): no button — there is
      // no library slot to keep takes for.
      await pumpEditor(tester, state: seeded.state, projectId: null);
      expect(
        find.byKey(const ValueKey<String>('header-takes')),
        findsNothing,
      );
    });

    testWidgets('the Takes screen opens on the honest empty '
        'state, with the cap printed', (tester) async {
      final seeded = await seedEditor('Now');
      await pumpEditor(tester, state: seeded.state, projectId: seeded.summary.id);
      await openTakes(tester);

      expect(find.text('Beach Trip'), findsOneWidget);
      expect(find.textContaining('Up to 10 takes are kept'), findsOneWidget);
      expect(
        find.text(
          'No takes yet. Tap Save a take to keep this version '
          'of your project — you can come back to it any time.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('takes-save')),
        findsOneWidget,
      );
    });

    testWidgets('Save a take keeps the live project, names it, '
        'and lists it with its facts', (tester) async {
      final seeded = await seedEditor('Now');
      await pumpEditor(tester, state: seeded.state, projectId: seeded.summary.id);
      await openTakes(tester);

      // Save one take of the project as it stands.
      await tester.tap(find.byKey(const ValueKey<String>('takes-save')));
      await pumpFrames(tester);

      // The saved line says its name; the row stands with the
      // take's facts (one clip, ten seconds).
      expect(find.text('Take 1 saved.'), findsOneWidget);
      expect(find.text('Take 1'), findsOneWidget);
      expect(find.textContaining('1 clip · 10.0s total'), findsOneWidget);
      // The store agrees — and what was kept is the LIVE
      // project (titled "Now").
      final takes = await library.takes(seeded.summary.id);
      expect(takes.single.note, 'Take 1');
      expect(takes.single.project.title.text, 'Now');

      // A second save counts on: Take 2 heads the list.
      await tester.tap(find.byKey(const ValueKey<String>('takes-save')));
      await pumpFrames(tester);
      expect(find.text('Take 2'), findsOneWidget);
      expect(
        (await library.takes(seeded.summary.id)).map((t) => t.note),
        ['Take 2', 'Take 1'],
      );
    });

    testWidgets('go back: confirm, the editor becomes the take, '
        'and the present is kept as a take', (tester) async {
      final seeded = await seedEditor('Now');
      // A take of the earlier version, saved before the editor
      // opened: titled "Then", portrait canvas.
      await library.saveTake(
        seeded.summary.id,
        projectJson: projectWith(fileA, title: 'Then').toJson(),
        savedAt: DateTime(2026, 11, 30, 20, 41),
      );
      await pumpEditor(tester, state: seeded.state, projectId: seeded.summary.id);
      // An edit in the editor, so the restore has something to
      // retire: the canvas goes square (an undo step stands).
      seeded.state.setCanvas(CanvasPreset.square11);
      expect(seeded.state.canUndo, isTrue);

      await openTakes(tester);
      // The take's row, then its Go back.
      expect(find.text('Take 1'), findsOneWidget);
      await tester.tap(find.text('Go back'));
      await pumpFrames(tester);

      // The confirm dialog says what will happen, plainly —
      // including that the present will be kept as a take.
      expect(find.text('Go back to this take?'), findsOneWidget);
      expect(
        find.textContaining('will be saved as a take too'),
        findsOneWidget,
      );
      // Confirm, in the dialog (the row's button shares the words).
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Go back'),
        ),
      );
      // The restore lands and the screen pops — its exit
      // animation keeps it in the tree a while, so poll for gone.
      await pumpUntilGone(tester, find.byType(ProjectTakesScreen));
      await pumpFrames(tester);

      // Back in the editor, which now holds the take: its title
      // and its portrait canvas, with a clean undo slate.
      expect(find.byType(ProjectTakesScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(seeded.state.project.title.text, 'Then');
      expect(seeded.state.project.canvas, CanvasPreset.portrait916);
      expect(seeded.state.canUndo, isFalse);

      // The store agrees: the payload is the take, and the way
      // the project stood (titled "Now", square) was kept first
      // as an automatic take.
      expect((await library.load(seeded.summary.id))!.title.text, 'Then');
      final takes = await library.takes(seeded.summary.id);
      expect(takes, hasLength(2));
      expect(takes.first.note, startsWith('Before going back — '));
      expect(takes.first.project.title.text, 'Now');
      expect(takes.first.project.canvas, CanvasPreset.square11);
      expect(takes.last.note, 'Take 1');
    });

    testWidgets('delete: confirm, the take goes, the project '
        'stays', (tester) async {
      final seeded = await seedEditor('Now');
      await library.saveTake(
        seeded.summary.id,
        projectJson: projectWith(fileA, title: 'Then').toJson(),
        savedAt: DateTime(2026, 11, 30, 20, 41),
      );
      await pumpEditor(tester, state: seeded.state, projectId: seeded.summary.id);
      await openTakes(tester);
      expect(find.text('Take 1'), findsOneWidget);

      // The row's delete button (scoped to the Takes screen:
      // the editor under it has a Delete tool wearing the same
      // icon), then the dialog's Delete.
      await tester.tap(
        find.descendant(
          of: find.byType(ProjectTakesScreen),
          matching: find.byIcon(Icons.delete_outline),
        ),
      );
      await pumpFrames(tester);
      expect(find.text('Delete this take?'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Delete'),
        ),
      );
      // The dialog closes, the take is removed, the list
      // reloads without it.
      await pumpUntilGone(tester, find.byType(AlertDialog));
      await pumpFrames(tester);

      // The list is back to its empty state, the store agrees,
      // and the project itself never moved.
      expect(find.text('Take 1'), findsNothing);
      expect(find.textContaining('No takes yet.'), findsOneWidget);
      expect(await library.takes(seeded.summary.id), isEmpty);
      expect(seeded.state.project.title.text, 'Now');
      expect((await library.load(seeded.summary.id))!.title.text, 'Now');
    });
  });
}
