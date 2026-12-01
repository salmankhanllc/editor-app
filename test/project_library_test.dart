// project_library_test.dart — the ProjectLibrary (shell wave):
// CRUD over the in-memory fake, newest-first listing, the lenient
// load the old single-project store had, and the one-time
// MIGRATION that turns the pre-library single save (key
// "project.current") into a library project named "My Project".
//
// The lenient load's missing-file check looks at the REAL disk,
// so clip tests create real (tiny, empty) files in a temp
// directory — only their existence matters.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/storage/project_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // A fresh fake per test: no state leaks between tests.
  late MemoryKeyValueStore kv;
  // The library over that fake.
  late ProjectLibrary library;

  setUp(() {
    kv = MemoryKeyValueStore();
    library = ProjectLibrary(kv);
  });

  // A small project with one clip at [clipPath] and a couple of
  // non-default settings, so saves have something to prove.
  Project sampleProject(String clipPath) {
    return Project(
      canvas: CanvasPreset.landscape169,
      transition: TransitionKind.dissolve,
      title: const TitleSettings(text: 'Hello'),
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

  // Creates a real empty file standing in for a video and returns
  // its path (only existence matters to the store).
  Future<String> realFile(Directory dir, String name) async {
    final file = File('${dir.path}/$name');
    await file.create();
    return file.path;
  }

  group('CRUD', () {
    test('create lists the project and load returns its payload',
        () async {
      // Create with an explicit payload.
      final summary = await library.create(
        name: 'Beach Trip',
        project: Project(
          clips: const [],
          canvas: CanvasPreset.square11,
          filter: const FilterSettings(preset: VideoFilterPreset.warm),
        ),
      );
      // The list shows exactly it, under the given name.
      final listed = await library.list();
      expect(listed.length, 1);
      expect(listed.single.id, summary.id);
      expect(listed.single.name, 'Beach Trip');
      // And the payload round-trips.
      final loaded = await library.load(summary.id);
      expect(loaded, isNotNull);
      expect(loaded!.canvas, CanvasPreset.square11);
      expect(loaded.filter.preset, VideoFilterPreset.warm);
    });

    test('create with no project stores an empty project', () async {
      final summary = await library.create();
      final loaded = await library.load(summary.id);
      expect(loaded, isNotNull);
      expect(loaded!.clips, isEmpty);
      // The default name is the friendly one.
      expect(summary.name, 'My Project');
    });

    test('list is newest first by updatedAt', () async {
      // A hand-written index with known dates (payloads are not
      // needed for listing): the order must follow updatedAt, not
      // the stored order.
      kv.data['projects.index'] = jsonEncode([
        {'id': 'a', 'name': 'A', 'createdAt': 1000, 'updatedAt': 1000},
        {'id': 'b', 'name': 'B', 'createdAt': 1000, 'updatedAt': 3000},
        {'id': 'c', 'name': 'C', 'createdAt': 1000, 'updatedAt': 2000},
      ]);
      final listed = await library.list();
      expect([for (final s in listed) s.id], ['b', 'c', 'a']);
    });

    test('save replaces the payload and bumps updatedAt', () async {
      // An entry with an old, known updatedAt.
      kv.data['projects.index'] = jsonEncode([
        {'id': 'x', 'name': 'Old', 'createdAt': 1000, 'updatedAt': 1000},
      ]);
      kv.data['project.x'] =
          jsonEncode(Project.empty().toJson());
      // Save a changed project into the slot.
      await library.save(
        'x',
        Project(clips: const [], canvas: CanvasPreset.square11),
      );
      // The payload is the new project...
      final loaded = await library.load('x');
      expect(loaded!.canvas, CanvasPreset.square11);
      // ...and the date moved past the hand-written one, while the
      // name and creation date stayed.
      final listed = await library.list();
      expect(listed.single.updatedAt.millisecondsSinceEpoch,
          greaterThan(1000));
      expect(listed.single.name, 'Old');
      expect(listed.single.createdAt.millisecondsSinceEpoch, 1000);
    });

    test('save with an unknown id adds the project to the index',
        () async {
      // The editor's slot is normally created first, but a save
      // must never be lost just because the index lacks the id.
      await library.save('ghost', Project.empty());
      final listed = await library.list();
      expect(listed.single.id, 'ghost');
      expect(listed.single.name, 'My Project');
      expect(await library.load('ghost'), isNotNull);
    });

    test('rename changes the name and keeps the payload', () async {
      final summary = await library.create(
        name: 'Before',
        project: Project(
          clips: const [],
          canvas: CanvasPreset.square11,
        ),
      );
      await library.rename(summary.id, 'After');
      final listed = await library.list();
      expect(listed.single.name, 'After');
      expect(
        (await library.load(summary.id))!.canvas,
        CanvasPreset.square11,
      );
    });

    test('a blank rename is refused', () async {
      final summary = await library.create(name: 'Keep Me');
      await library.rename(summary.id, '   ');
      expect((await library.list()).single.name, 'Keep Me');
    });

    test('duplicate copies the payload under a new id and name',
        () async {
      final summary = await library.create(
        name: 'Original',
        project: Project(
          clips: const [],
          canvas: CanvasPreset.square11,
          transition: TransitionKind.pixelize,
        ),
      );
      final copy = await library.duplicate(summary.id);
      expect(copy, isNotNull);
      expect(copy!.id, isNot(summary.id));
      expect(copy.name, 'Original copy');
      // The copy's payload is the source's, field for field.
      final copied = await library.load(copy.id);
      expect(copied!.canvas, CanvasPreset.square11);
      expect(copied.transition, TransitionKind.pixelize);
      // Both projects are listed now.
      expect((await library.list()).length, 2);
    });

    test('duplicate of an unknown id returns null', () async {
      expect(await library.duplicate('nope'), isNull);
      expect(await library.list(), isEmpty);
    });

    test('delete removes the payload and the index entry', () async {
      final summary = await library.create(name: 'Doomed');
      await library.delete(summary.id);
      expect(await library.list(), isEmpty);
      expect(await library.load(summary.id), isNull);
      // The payload key itself is gone from the store.
      expect(kv.data.containsKey('project.${summary.id}'), isFalse);
    });

    test('load of an unknown id returns null, never a crash',
        () async {
      expect(await library.load('missing'), isNull);
    });

    test('a corrupt payload loads as null, never a crash', () async {
      final summary = await library.create(name: 'Broken');
      kv.data['project.${summary.id}'] = 'not json {';
      expect(await library.load(summary.id), isNull);
      // The entry itself still lists (the shell shows it by name).
      expect((await library.list()).single.name, 'Broken');
    });
  });

  group('total size (the Settings Storage row reads this)', () {
    test('an empty library measures zero bytes', () async {
      expect(await library.totalSizeBytes(), 0);
    });

    test('the total is every payload\'s stored size added up',
        () async {
      // Two projects; the expected total is computed from the
      // stored payload strings themselves, so the test pins the
      // DEFINITION (UTF-8 length of what is stored), not a guess.
      final one = await library.create(name: 'One');
      final two = await library.create(name: 'Two');
      final expected = utf8
              .encode(kv.data['project.${one.id}']!)
              .length +
          utf8.encode(kv.data['project.${two.id}']!).length;
      expect(await library.totalSizeBytes(), expected);
      expect(expected, greaterThan(0));
      // Deleting a project shrinks the total by its payload.
      await library.delete(one.id);
      expect(
        await library.totalSizeBytes(),
        utf8.encode(kv.data['project.${two.id}']!).length,
      );
    });

    test('a payload missing behind the index counts as zero',
        () async {
      // Damage the store by hand: the index still lists the
      // project but its payload is gone. Measuring must not throw.
      final summary = await library.create(name: 'Ghost');
      kv.data.remove('project.${summary.id}');
      expect(await library.totalSizeBytes(), 0);
      expect((await library.list()).single.name, 'Ghost');
    });
  });

  group('lenient load', () {
    test('a clip whose file is gone drops out; settings survive',
        () async {
      // One real file, one path that does not exist.
      final dir = await Directory.systemTemp.createTemp('editor_lib_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final real = await realFile(dir, 'a.mp4');
      final gone = '${dir.path}/deleted.mp4';
      // A project with both clips.
      final twoClips = Project(
        transition: TransitionKind.pixelize,
        clips: [
          Clip(
            id: 'clip-1',
            sourcePath: real,
            fileName: 'a.mp4',
            sourceDuration: const Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 10),
          ),
          Clip(
            id: 'clip-2',
            sourcePath: gone,
            fileName: 'gone.mp4',
            sourceDuration: const Duration(seconds: 5),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 5),
          ),
        ],
      );
      final summary =
          await library.create(name: 'Mixed', project: twoClips);
      final loaded = await library.load(summary.id);
      expect(loaded, isNotNull);
      // Only the surviving clip is on the timeline...
      expect(loaded!.clips.length, 1);
      expect(loaded.clips.single.sourcePath, real);
      // ...and the settings came through untouched.
      expect(loaded.transition, TransitionKind.pixelize);
    });
  });

  group('migration of the old single save', () {
    test('the legacy save becomes "My Project" and the key moves',
        () async {
      // A real clip file, so the migrated project keeps its clip.
      final dir = await Directory.systemTemp.createTemp('editor_mig_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final real = await realFile(dir, 'a.mp4');
      // The OLD app's save, written the old way (ProjectStore).
      final oldStore = ProjectStore(kv);
      await oldStore.save(sampleProject(real));
      expect(kv.data.containsKey('project.current'), isTrue);

      // The first library read performs the migration.
      final listed = await library.list();
      expect(listed.length, 1);
      expect(listed.single.name, 'My Project');
      // The work itself moved: clip and settings intact.
      final loaded = await library.load(listed.single.id);
      expect(loaded, isNotNull);
      expect(loaded!.clips.single.sourcePath, real);
      expect(loaded.canvas, CanvasPreset.landscape169);
      expect(loaded.title.text, 'Hello');
      // The old key is gone — one source of truth.
      expect(kv.data.containsKey('project.current'), isFalse);

      // A second read does not migrate again or duplicate.
      expect((await library.list()).length, 1);
    });

    test('no legacy save: the library simply starts empty', () async {
      expect(await library.list(), isEmpty);
      // And creating works straight away afterwards.
      await library.create(name: 'First');
      expect((await library.list()).single.name, 'First');
    });

    test('a corrupt legacy save starts empty and never crashes',
        () async {
      kv.data['project.current'] = 'this is not json {';
      expect(await library.list(), isEmpty);
      // The library is fully usable afterwards.
      final summary = await library.create(name: 'Fresh');
      expect((await library.load(summary.id)), isNotNull);
    });

    test('an existing library is never overwritten by a legacy save',
        () async {
      // The library has begun (one project created)...
      await library.create(name: 'Library Project');
      // ...and THEN a stale legacy key appears (it cannot happen
      // in the real upgrade, but the guard is the contract: the
      // index wins).
      kv.data['project.current'] =
          jsonEncode(sampleProject('/videos/a.mp4').toJson());
      final listed = await library.list();
      expect(listed.length, 1);
      expect(listed.single.name, 'Library Project');
    });
  });

  group('history (the Attic: saved moments)', () {
    // A moment's stored shape, built by hand the way
    // addHistoryEntry stores it — for the tests that seed or
    // damage the history key directly.
    Map<String, dynamic> momentMap(
      Project project, {
      required DateTime savedAt,
      String note = 'Saved by hand',
    }) {
      return {
        'savedAt': savedAt.toIso8601String(),
        'note': note,
        'project': project.toJson(),
      };
    }

    test('a project with no history kept lists no moments',
        () async {
      // A fresh project: no history key exists at all.
      final summary = await library.create(name: 'Fresh');
      expect(await library.history(summary.id), isEmpty);
      // And an unknown id reads the same, never an error.
      expect(await library.history('missing'), isEmpty);
    });

    test('added moments list newest first, with notes and payloads',
        () async {
      final summary = await library.create(name: 'Moments');
      // Two moments, kept oldest-then-newest.
      await library.addHistoryEntry(
        summary.id,
        projectJson: Project(
          clips: const [],
          canvas: CanvasPreset.square11,
        ).toJson(),
        note: 'Saved by hand',
        savedAt: DateTime(2026, 11, 28, 9, 0),
      );
      await library.addHistoryEntry(
        summary.id,
        projectJson: Project(
          clips: const [],
          canvas: CanvasPreset.landscape169,
        ).toJson(),
        note: 'From before your last visit',
        savedAt: DateTime(2026, 11, 29, 20, 41),
      );
      final moments = await library.history(summary.id);
      expect(moments.length, 2);
      // Newest leads, with its date, note and payload intact.
      expect(moments.first.savedAt, DateTime(2026, 11, 29, 20, 41));
      expect(moments.first.note, 'From before your last visit');
      expect(moments.first.project.canvas, CanvasPreset.landscape169);
      expect(moments.last.project.canvas, CanvasPreset.square11);
    });

    test('the cap keeps the newest 10 moments and drops the oldest',
        () async {
      final summary = await library.create(name: 'Busy');
      // Eleven moments, told apart by their title text.
      for (var i = 1; i <= 11; i++) {
        await library.addHistoryEntry(
          summary.id,
          projectJson: Project(
            clips: const [],
            title: TitleSettings(text: 'Moment $i'),
          ).toJson(),
          note: 'Saved by hand',
          savedAt: DateTime(2026, 11, 29, 10, i),
        );
      }
      final moments = await library.history(summary.id);
      expect(moments.length, ProjectLibrary.historyLimit);
      // The newest survived at the front; moment 1 is gone.
      expect(moments.first.project.title.text, 'Moment 11');
      expect(moments.last.project.title.text, 'Moment 2');
      expect(
        moments.any((m) => m.project.title.text == 'Moment 1'),
        isFalse,
      );
    });

    test('snapshotCurrent keeps the payload as it stands now',
        () async {
      // A project standing at square.
      final summary = await library.create(
        name: 'Standing',
        project: Project(clips: const [], canvas: CanvasPreset.square11),
      );
      // Keep this moment by hand.
      expect(
        await library.snapshotCurrent(
          summary.id,
          note: ProjectLibrary.noteSavedByHand,
        ),
        isTrue,
      );
      // The project moves on to landscape.
      await library.save(
        summary.id,
        Project(clips: const [], canvas: CanvasPreset.landscape169),
      );
      // The kept moment still holds the square it was taken at.
      final moments = await library.history(summary.id);
      expect(moments.length, 1);
      expect(moments.single.note, 'Saved by hand');
      expect(moments.single.project.canvas, CanvasPreset.square11);
    });

    test('snapshotCurrent with no payload keeps nothing', () async {
      // No such project: nothing to keep, and no history appears.
      expect(
        await library.snapshotCurrent(
          'ghost',
          note: ProjectLibrary.noteSavedByHand,
        ),
        isFalse,
      );
      expect(await library.history('ghost'), isEmpty);
      expect(kv.data.containsKey('project.ghost.history'), isFalse);
    });

    test(
        'restore puts the moment back and keeps the present first',
        () async {
      // The project as it stands now: square, titled "Now".
      final summary = await library.create(
        name: 'Restorable',
        project: Project(
          clips: const [],
          canvas: CanvasPreset.square11,
          title: const TitleSettings(text: 'Now'),
        ),
      );
      // An earlier moment of it: landscape, titled "Then".
      await library.addHistoryEntry(
        summary.id,
        projectJson: Project(
          clips: const [],
          canvas: CanvasPreset.landscape169,
          title: const TitleSettings(text: 'Then'),
        ).toJson(),
        note: 'Saved by hand',
        savedAt: DateTime(2026, 11, 29, 20, 41),
      );
      final moment = (await library.history(summary.id)).single;
      // Hand the index an old updatedAt, so the restore's bump is
      // observable (the create and the restore land in the same
      // second otherwise).
      kv.data['projects.index'] = jsonEncode([
        {
          'id': summary.id,
          'name': 'Restorable',
          'createdAt': 1000,
          'updatedAt': 1000,
        },
      ]);

      // Put the moment back.
      expect(await library.restoreHistoryEntry(summary.id, moment),
          isTrue);

      // The project IS the moment now.
      final loaded = await library.load(summary.id);
      expect(loaded!.canvas, CanvasPreset.landscape169);
      expect(loaded.title.text, 'Then');
      // The restore moved the project's updatedAt past the old one.
      final listed = await library.list();
      expect(
        listed.single.updatedAt.millisecondsSinceEpoch,
        greaterThan(1000),
      );
      // And the present was kept FIRST: the newest moment is the
      // pre-restore one, holding "Now" — the restore is undoable.
      final moments = await library.history(summary.id);
      expect(moments.first.note, ProjectLibrary.noteBeforeRestore);
      expect(moments.first.project.title.text, 'Now');
      expect(moments.first.project.canvas, CanvasPreset.square11);
    });

    test('restore for an unknown id changes nothing', () async {
      // A well-formed moment in hand, but no such project.
      final entry = ProjectHistoryEntry.tryParse(momentMap(
        Project(clips: const [], canvas: CanvasPreset.square11),
        savedAt: DateTime(2026, 11, 29, 20, 41),
      ));
      expect(entry, isNotNull);
      expect(await library.restoreHistoryEntry('ghost', entry!),
          isFalse);
      // Nothing was written: no payload, no history, no index entry.
      expect(kv.data.containsKey('project.ghost'), isFalse);
      expect(kv.data.containsKey('project.ghost.history'), isFalse);
      expect(await library.list(), isEmpty);
    });

    test('delete removes the history with the project', () async {
      final summary = await library.create(name: 'Doomed');
      await library.snapshotCurrent(
        summary.id,
        note: ProjectLibrary.noteSavedByHand,
      );
      expect(await library.history(summary.id), hasLength(1));
      await library.delete(summary.id);
      // The moments are gone — key and all.
      expect(await library.history(summary.id), isEmpty);
      expect(
        kv.data.containsKey('project.${summary.id}.history'),
        isFalse,
      );
    });

    test('corrupt moments are skipped; sound ones still list',
        () async {
      final summary = await library.create(name: 'Mixed Past');
      // A hand-damaged history: a number, a moment with an
      // unreadable date, a moment whose payload is not an object,
      // and one sound moment.
      kv.data['project.${summary.id}.history'] = jsonEncode([
        42,
        {
          'savedAt': 'not a date at all',
          'note': 'Broken date',
          'project': Project.empty().toJson(),
        },
        {
          'savedAt': DateTime(2026, 11, 29, 20, 41).toIso8601String(),
          'note': 'Broken payload',
          'project': 42,
        },
        momentMap(
          Project(
            clips: const [],
            canvas: CanvasPreset.landscape169,
          ),
          savedAt: DateTime(2026, 11, 29, 20, 41),
          note: 'The sound one',
        ),
      ]);
      final moments = await library.history(summary.id);
      expect(moments.length, 1);
      expect(moments.single.note, 'The sound one');
      expect(moments.single.project.canvas, CanvasPreset.landscape169);
    });

    test('a wholly corrupt history reads as no moments', () async {
      final summary = await library.create(name: 'Smashed Past');
      // Not JSON at all, then JSON that is not a list: both read
      // as an empty history, never as a crash.
      kv.data['project.${summary.id}.history'] = 'this is not json {';
      expect(await library.history(summary.id), isEmpty);
      kv.data['project.${summary.id}.history'] = '{"moments": []}';
      expect(await library.history(summary.id), isEmpty);
      // And keeping a new moment works over the damage.
      expect(
        await library.snapshotCurrent(
          summary.id,
          note: ProjectLibrary.noteSavedByHand,
        ),
        isTrue,
      );
      expect(await library.history(summary.id), hasLength(1));
    });

    test(
        'a moment decodes leniently: a gone clip drops out, '
        'settings survive', () async {
      // A moment whose clip file does not exist: its stated facts
      // are the facts a restore would give — no clip, settings on.
      final summary = await library.create(name: 'Faded Past');
      await library.addHistoryEntry(
        summary.id,
        projectJson: Project(
          transition: TransitionKind.pixelize,
          clips: [
            Clip(
              id: 'clip-1',
              sourcePath: '/no/such/file.mp4',
              fileName: 'gone.mp4',
              sourceDuration: const Duration(seconds: 5),
              trimStart: Duration.zero,
              trimEnd: const Duration(seconds: 5),
            ),
          ],
        ).toJson(),
        note: 'Saved by hand',
      );
      final moment = (await library.history(summary.id)).single;
      expect(moment.project.clips, isEmpty);
      expect(moment.project.transition, TransitionKind.pixelize);
    });
  });

  group('damaged index (QA wave: the app must open cleanly)', () {
    test('an index that is not JSON reads as an empty library',
        () async {
      kv.data['projects.index'] = 'this is not json {';
      expect(await library.list(), isEmpty);
      expect(await library.totalSizeBytes(), 0);
      // And the library is fully usable afterwards.
      final summary = await library.create(name: 'Fresh Start');
      expect((await library.list()).single.id, summary.id);
    });

    test('an index that is JSON but not a list reads as empty',
        () async {
      kv.data['projects.index'] = '{"projects": "somewhere else"}';
      expect(await library.list(), isEmpty);
    });

    test(
        'damaged entries drop out; the one good entry still lists',
        () async {
      // A hand-damaged index: a number, a word, an entry with no
      // id (it could never be opened), and one proper entry.
      final good = await library.create(name: 'Good One');
      kv.data['projects.index'] = jsonEncode([
        42,
        'a stray string',
        {'name': 'No Id At All'},
        {
          'id': good.id,
          'name': 'Good One',
          'createdAt': good.createdAt.millisecondsSinceEpoch,
          'updatedAt': good.updatedAt.millisecondsSinceEpoch,
        },
      ]);
      final listed = await library.list();
      expect(listed.length, 1);
      expect(listed.single.name, 'Good One');
      // The good project's payload still loads through it.
      expect(await library.load(good.id), isNotNull);
    });
  });
}
