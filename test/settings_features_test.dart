// settings_features_test.dart — unit tests for the Settings
// wave's store-level features, all against the in-memory fake:
// change password (wrong current password refused; the right one
// re-keys the account), edit name, delete account, the Download
// my data file's contents (including its saved-projects summary,
// read from the project library — the QA wave repointed it there
// from the removed single-save key), and the auto-save gate the
// Settings toggle controls (off ⇒ the editor's edits never reach
// the project library).

import 'dart:convert';
import 'dart:io';

import 'package:editor/account/account_store.dart';
import 'package:editor/account/data_export.dart';
import 'package:editor/models/project.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/project_library.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // A fresh fake per test: no state leaks between tests.
  late MemoryKeyValueStore kv;
  // The account store over that fake.
  late AccountStore accounts;

  setUp(() {
    kv = MemoryKeyValueStore();
    accounts = AccountStore(kv);
  });

  // Signs the standard test user up (and in) through the store.
  Future<void> signUpUser() async {
    final error =
        await accounts.signUp('Test User', 'user@example.com', 'secret123');
    expect(error, isNull);
  }

  group('change password', () {
    test('a wrong current password is refused and nothing changes',
        () async {
      await signUpUser();
      // The refusal, in the store's plain words.
      final error =
          await accounts.changePassword('not-the-password', 'new-secret');
      expect(error, 'Your current password is wrong');
      // The old password still signs in; the new one does not.
      await accounts.signOut();
      expect(await accounts.signIn('user@example.com', 'secret123'), isNull);
      await accounts.signOut();
      expect(
        await accounts.signIn('user@example.com', 'new-secret'),
        'Wrong password',
      );
    });

    test('the right current password re-keys the account', () async {
      await signUpUser();
      // Correct current + a long-enough new password: success.
      expect(await accounts.changePassword('secret123', 'new-secret'),
          isNull);
      // Still signed in afterwards (the session survives).
      expect((await accounts.currentUser())?.email, 'user@example.com');
      // The NEW password signs in; the OLD one is now wrong.
      await accounts.signOut();
      expect(await accounts.signIn('user@example.com', 'new-secret'), isNull);
      await accounts.signOut();
      expect(
        await accounts.signIn('user@example.com', 'secret123'),
        'Wrong password',
      );
    });

    test('a too-short new password is refused', () async {
      await signUpUser();
      expect(
        await accounts.changePassword('secret123', 'short'),
        'Password must be at least 6 characters',
      );
    });

    test('signed out, there is nothing to re-key', () async {
      expect(
        await accounts.changePassword('whatever1', 'new-secret'),
        'You are not signed in',
      );
    });
  });

  group('edit name', () {
    test('renames the signed-in account; email and password stay',
        () async {
      await signUpUser();
      expect(await accounts.updateName('  Renamed User  '), isNull);
      // Trimmed, and it is the greeting name now.
      expect((await accounts.currentUser())?.name, 'Renamed User');
      // Sign-in is untouched by the rename.
      await accounts.signOut();
      expect(await accounts.signIn('user@example.com', 'secret123'), isNull);
    });

    test('an empty name is refused', () async {
      await signUpUser();
      expect(await accounts.updateName('   '), 'Please enter your name');
      expect((await accounts.currentUser())?.name, 'Test User');
    });
  });

  group('delete account', () {
    test('removes the account and signs out; other accounts stay',
        () async {
      // Two accounts; the second is the signed-in one.
      expect(
        await accounts.signUp('First', 'first@example.com', 'secret123'),
        isNull,
      );
      expect(
        await accounts.signUp('Second', 'second@example.com', 'secret123'),
        isNull,
      );
      // Delete the signed-in (second) account.
      await accounts.deleteCurrentAccount();
      // Signed out, and the deleted account is really gone.
      expect(await accounts.currentUser(), isNull);
      expect(
        await accounts.signIn('second@example.com', 'secret123'),
        'No account found for this email',
      );
      // The other account is untouched.
      expect(await accounts.signIn('first@example.com', 'secret123'), isNull);
    });
  });

  group('download my data', () {
    test(
        'the file holds the account email, the settings and the '
        'saved-projects summary — and never the password, its '
        'salt or its hash', () async {
      await signUpUser();
      // Two projects in the LIBRARY (where projects live now)
      // and non-default choices, to be exported too.
      final library = ProjectLibrary(kv);
      await library.create(name: 'Birthday Video');
      await library.create(name: 'Trip Cut');
      await DefaultsStore(kv).save(const EditorDefaults(
        canvas: CanvasPreset.landscape169,
        quality: ExportQuality.p720,
        autoSave: false,
        accentArgb: 0xFF64B5F6,
      ));
      // A temp folder for the export file.
      final dir = await Directory.systemTemp.createTemp('data_export_');
      addTearDown(() => dir.delete(recursive: true));
      final exporter = DataExporter(
        accountStore: accounts,
        defaultsStore: DefaultsStore(kv),
        projectLibrary: library,
        directory: dir,
      );

      // The written file, read back as text.
      final file = await exporter.writeFile();
      final text = await file.readAsString();
      // It parses as JSON and carries the public facts.
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      final account = decoded['account'] as Map<String, dynamic>;
      expect(account['email'], 'user@example.com');
      expect(account['name'], 'Test User');
      final settings = decoded['settings'] as Map<String, dynamic>;
      expect(settings['videoSize'], 'landscape169');
      expect(settings['autoSaveProject'], isFalse);
      // The projects ride as a SUMMARY: the count and each
      // project's name and dates — not the projects themselves.
      final saved = decoded['savedProjects'] as Map<String, dynamic>;
      expect(saved['count'], 2);
      final exported =
          (saved['projects'] as List).cast<Map<String, dynamic>>();
      expect(
        exported.map((p) => p['name']),
        containsAll(['Birthday Video', 'Trip Cut']),
      );
      for (final project in exported) {
        // Both dates ride along as readable ISO strings.
        expect(project['created'], isA<String>());
        expect(project['lastChanged'], isA<String>());
      }
      // The old dead-key field is gone for good.
      expect(decoded.containsKey('savedProject'), isFalse);
      // The secrets are nowhere in the file: not the plain
      // password, and none of the stored credential fields.
      expect(text, isNot(contains('secret123')));
      expect(text, isNot(contains('passwordHash')));
      expect(text, isNot(contains('"salt"')));
    });

    test(
        'signed out with an empty library, the export still works: '
        'null account, zero projects', () async {
      // No sign-up, no projects: the exporter must not fail.
      final dir = await Directory.systemTemp.createTemp('data_export_');
      addTearDown(() => dir.delete(recursive: true));
      final exporter = DataExporter(
        accountStore: accounts,
        defaultsStore: DefaultsStore(kv),
        projectLibrary: ProjectLibrary(kv),
        directory: dir,
      );
      final decoded =
          jsonDecode(await exporter.buildJson()) as Map<String, dynamic>;
      expect(decoded['account'], isNull);
      // An empty library exports as an honest zero, not as null.
      final saved = decoded['savedProjects'] as Map<String, dynamic>;
      expect(saved['count'], 0);
      expect(saved['projects'], isEmpty);
    });

    test('with no library handed in, the projects field is null',
        () async {
      // A caller without a library exports "no project
      // information" rather than failing the whole download.
      final dir = await Directory.systemTemp.createTemp('data_export_');
      addTearDown(() => dir.delete(recursive: true));
      final exporter = DataExporter(
        accountStore: accounts,
        defaultsStore: DefaultsStore(kv),
        directory: dir,
      );
      final decoded =
          jsonDecode(await exporter.buildJson()) as Map<String, dynamic>;
      expect(decoded['savedProjects'], isNull);
    });

    test(
        'a pre-library single save is counted in the export (the '
        'library migration runs on the read)', () async {
      // The old app's save, written under its legacy key exactly
      // as the pre-library app wrote it.
      kv.data['project.current'] =
          jsonEncode(const Project(clips: []).toJson());
      final dir = await Directory.systemTemp.createTemp('data_export_');
      addTearDown(() => dir.delete(recursive: true));
      final exporter = DataExporter(
        accountStore: accounts,
        defaultsStore: DefaultsStore(kv),
        projectLibrary: ProjectLibrary(kv),
        directory: dir,
      );
      final decoded =
          jsonDecode(await exporter.buildJson()) as Map<String, dynamic>;
      // The migrated project shows up as "My Project", count 1 —
      // the export reports the projects the user actually has.
      final saved = decoded['savedProjects'] as Map<String, dynamic>;
      expect(saved['count'], 1);
      final exported =
          (saved['projects'] as List).cast<Map<String, dynamic>>();
      expect(exported.single['name'], 'My Project');
    });
  });

  group('the auto-save gate (the wiring the shell installs)', () {
    // Builds an editor state wired EXACTLY like the app shell
    // wires it (ui/app_shell.dart): the project is created in the
    // library first, and every project change saves into that
    // project's slot through the shared switch. Returns the state
    // and the project's library id.
    Future<(EditorState, String)> gatedState(
      AutoSaveSwitch gate,
      ProjectLibrary library,
    ) async {
      // The shell creates the library entry before opening the
      // editor, so the slot exists from the start.
      final summary = await library.create(name: 'Gate Test');
      final state = EditorState(
        onProjectChanged: (project) {
          if (!gate.enabled) return;
          // Fire-and-forget, like the shell; the tests flush the
          // queue before asserting (see flushSaves).
          library.save(summary.id, project);
        },
      );
      return (state, summary.id);
    }

    // Lets the fire-and-forget saves land: the fake store completes
    // on microtasks alone, so one trip around the event loop drains
    // every pending save chain.
    Future<void> flushSaves() =>
        Future<void>.delayed(Duration.zero);

    test('switch on: an edit reaches the project library', () async {
      // Gate ON, library over the fake.
      final gate = AutoSaveSwitch(true);
      final library = ProjectLibrary(kv);
      final (state, id) = await gatedState(gate, library);
      // One real edit (a canvas change commits a new project).
      state.setCanvas(CanvasPreset.landscape169);
      await flushSaves();
      // The save landed in the project's slot.
      final loaded = await library.load(id);
      expect(loaded, isNotNull);
      expect(loaded!.canvas, CanvasPreset.landscape169);
    });

    test('switch off: the library slot receives NO save', () async {
      // Gate OFF from the start (the Settings toggle's doing).
      final gate = AutoSaveSwitch(false);
      final library = ProjectLibrary(kv);
      final (state, id) = await gatedState(gate, library);
      // Edits still happen — the editor works — ...
      state.setCanvas(CanvasPreset.landscape169);
      state.setQuality(ExportQuality.p720);
      expect(state.project.canvas, CanvasPreset.landscape169);
      await flushSaves();
      // ... but the slot still holds the project exactly as it was
      // created: neither edit was written over it.
      final loaded = await library.load(id);
      expect(loaded, isNotNull);
      expect(loaded!.canvas, CanvasPreset.portrait916);
      expect(loaded.quality, ExportQuality.p1080);
    });

    test('flipping the switch mid-session gates the NEXT save',
        () async {
      // Start ON: one edit saves into the slot.
      final gate = AutoSaveSwitch(true);
      final library = ProjectLibrary(kv);
      final (state, id) = await gatedState(gate, library);
      state.setCanvas(CanvasPreset.landscape169);
      await flushSaves();
      expect((await library.load(id))!.canvas, CanvasPreset.landscape169);
      // Flip OFF (the toggle), edit again: the slot keeps the last
      // SAVED project — the gate is live, not a start-up read.
      gate.enabled = false;
      state.setCanvas(CanvasPreset.square11);
      await flushSaves();
      expect((await library.load(id))!.canvas, CanvasPreset.landscape169);
    });
  });
}
