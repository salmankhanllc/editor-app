// settings_widget_test.dart — widget tests for the Settings screen:
// opening it from the shell's Me tab, the six sections, the
// create-account → signed-in → sign-out flow, the rule that
// Settings carries NO size/quality choices (they live in the
// editor's Size / Quality tools), and the Settings-wave features
// (edit name, change password, delete account, accent colour,
// auto-save switch, clear cache, What's New, the help and legal
// pages). Everything runs against the in-memory fake store, so no
// platform storage (and no SharedPreferences mock) is involved.

import 'dart:io';

import 'package:editor/account/account_store.dart';
import 'package:editor/main.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/storage/cache_store.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/settings_screen.dart';
import 'package:editor/updates/update_manifest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Pumps the real app wired to [kv] and opens Settings the way a
// user does since the shell wave: the Me tab's Settings row (the
// editor's header gear reaches the same screen, but the app now
// opens on the shell, so the Me tab is the front door).
Future<void> openSettings(WidgetTester tester, MemoryKeyValueStore kv) async {
  // The app, with the fake store handed in at the root. It opens
  // on the shell's Home tab.
  await tester.pumpWidget(EditorApp(keyValueStore: kv));
  await tester.pumpAndSettle();

  // The Me destination in the bottom navigation bar.
  final meTab = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text('Me'),
  );
  expect(meTab, findsOneWidget);
  await tester.tap(meTab);
  await tester.pumpAndSettle();

  // The Me tab's Settings row.
  expect(find.text('Settings'), findsOneWidget);
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
}

// The Settings page's own scroll view (the editor behind it is
// offstage and never scrolls; this is the one the sections live in).
Finder settingsScrollable() {
  return find.descendant(
    of: find.byType(SettingsScreen),
    matching: find.byType(Scrollable),
  );
}

void main() {
  testWidgets(
      'Settings opens with all six sections: Account, Editing '
      'defaults, Appearance, Storage, Help & support, About & legal',
      (tester) async {
    // A fresh fake: signed out, no saved defaults.
    final kv = MemoryKeyValueStore();
    await openSettings(tester, kv);

    // Account section: its header, the two big entry buttons, and
    // the honesty note under the section.
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
    expect(
      find.text('Your account stays on this phone for now.'),
      findsOneWidget,
    );

    // Editing defaults: the header and the auto-save switch —
    // and NO size/quality choices: those live in the editor's
    // Size / Quality tools, so Settings must not repeat them
    // (scrolled into view — a settings page may scroll, unlike
    // the editor).
    await tester.scrollUntilVisible(
      find.text('Editing defaults'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Editing defaults'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Auto-save project'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Auto-save project'), findsOneWidget);
    expect(find.text('Default video size'), findsNothing);
    expect(find.text('Default quality'), findsNothing);

    // Appearance: header and the accent colour line.
    await tester.scrollUntilVisible(
      find.text('Appearance'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.textContaining('Accent colour:'), findsOneWidget);

    // Storage: header, the Clear cache row and the saved-project row.
    await tester.scrollUntilVisible(
      find.text('Storage'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Storage'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Clear cache'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Clear cache'), findsOneWidget);
    expect(find.text('Saved projects'), findsOneWidget);

    // Help & support: header and its four rows.
    await tester.scrollUntilVisible(
      find.text('Help & support'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Help & support'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text("Beginner's Guide"),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text("Beginner's Guide"), findsOneWidget);
    expect(find.text('FAQ & troubleshooting'), findsOneWidget);
    expect(find.text("What's New"), findsOneWidget);
    expect(find.text('Where do my videos go?'), findsOneWidget);
    expect(
      find.textContaining('Movies/Editor'),
      findsWidgets,
    );

    // About & legal: header, the version line, the Updates button
    // (its ONE home in the app) and Terms and Policies.
    await tester.scrollUntilVisible(
      find.text('About & legal'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('About & legal'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Version:'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.textContaining('Version:'), findsOneWidget);
    expect(find.text('Updates'), findsOneWidget);
    expect(find.text('Terms and Policies'), findsOneWidget);
  });

  testWidgets('create-account flow ends signed in; sign out undoes it',
      (tester) async {
    // A fresh fake, and the store's own view of it for cross-checks.
    final kv = MemoryKeyValueStore();
    await openSettings(tester, kv);

    // Open the create form: name, email and password fields appear.
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Name'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Email'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Password'), findsOneWidget);

    // Fill the form in, the way a first-time user would.
    await tester.enterText(
        find.widgetWithText(TextField, 'Name'), 'Sal Tester');
    await tester.enterText(
        find.widgetWithText(TextField, 'Email'), 'sal@example.com');
    await tester.enterText(
        find.widgetWithText(TextField, 'Password'), 'secret123');

    // Submit (the form's own big button carries the same words).
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();

    // The section now greets the user by name, shows the email, and
    // offers Sign out instead of the entry buttons.
    expect(find.text('Signed in as Sal Tester'), findsOneWidget);
    expect(find.text('sal@example.com'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    expect(find.text('Create account'), findsNothing);

    // Sign out returns the section to the signed-out entry buttons.
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Signed in as Sal Tester'), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
  });

  testWidgets('a refused sign-in shows the store\u2019s real reason',
      (tester) async {
    // A fresh fake: no accounts exist, so any sign-in is refused.
    final kv = MemoryKeyValueStore();
    await openSettings(tester, kv);

    // Open the sign-in form (no name field on this one).
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Name'), findsNothing);
    expect(find.widgetWithText(TextField, 'Email'), findsOneWidget);

    // Try to sign in to an account that does not exist.
    await tester.enterText(
        find.widgetWithText(TextField, 'Email'), 'ghost@example.com');
    await tester.enterText(
        find.widgetWithText(TextField, 'Password'), 'secret123');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    // The refusal is on the form, in the store's own words — and
    // the user is still on the form, not signed in.
    expect(find.text('No account found for this email'), findsOneWidget);
    expect(find.textContaining('Signed in as'), findsNothing);
  });

  testWidgets(
      'Settings offers no size or quality choice, and opening it '
      'leaves the stored defaults untouched', (tester) async {
    // A fresh fake: nothing stored yet.
    final kv = MemoryKeyValueStore();
    await openSettings(tester, kv);

    // Scroll the Editing defaults section into view: the header
    // and the auto-save switch are there…
    await tester.scrollUntilVisible(
      find.text('Auto-save project'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Editing defaults'), findsOneWidget);
    expect(find.text('Auto-save project'), findsOneWidget);

    // …but neither size nor quality is chosen here any more —
    // those choices live in the editor's Size / Quality tools,
    // so the section carries no segmented choice control at all.
    expect(find.text('Default video size'), findsNothing);
    expect(find.text('Default quality'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.byWidgetPredicate((w) => w is SegmentedButton),
      ),
      findsNothing,
    );

    // And merely opening Settings wrote nothing: the stored
    // defaults (which still seed new projects, unchanged) hold
    // no size/quality keys written by this screen.
    expect(kv.data.containsKey('defaults.canvas'), isFalse);
    expect(kv.data.containsKey('defaults.quality'), isFalse);
  });

  testWidgets('accent pick re-themes the whole app and persists',
      (tester) async {
    // The full app on a fresh fake store.
    final kv = MemoryKeyValueStore();
    await openSettings(tester, kv);

    // The theme starts from the design cyan (wave 28: the
    // shell theme's primary IS the picked accent itself, not a
    // seed-derived tone — the redesign's themes assign the
    // accent directly).
    final before =
        tester.widget<MaterialApp>(find.byType(MaterialApp)).theme!;
    expect(before.colorScheme.primary, const Color(0xFF00D9C5));

    // Scroll until the Blue swatch itself is built and visible
    // (scrolling only to the section header can stop with the
    // header at the screen's edge and the swatches not yet built),
    // then tap it.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('accent-swatch-Blue')),
      100,
      scrollable: settingsScrollable(),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('accent-swatch-Blue')),
    );
    await tester.pumpAndSettle();

    // The pick persisted under its key, as the decimal ARGB.
    expect(kv.data['defaults.accentArgb'], '${0xFF64B5F6}');
    // The section names the new current colour.
    expect(find.text('Accent colour: Blue'), findsOneWidget);
    // And the whole app re-themed at once: the MaterialApp's
    // (shell) theme primary is now the picked blue itself.
    final after =
        tester.widget<MaterialApp>(find.byType(MaterialApp)).theme!;
    expect(after.colorScheme.primary, const Color(0xFF64B5F6));
  });

  testWidgets('auto-save switch persists and flips the live switch',
      (tester) async {
    // A fresh fake, and a live switch starting ON (as at start-up).
    final kv = MemoryKeyValueStore();
    final liveSwitch = AutoSaveSwitch(true);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: AccountStore(kv),
          defaultsStore: DefaultsStore(kv),
          autoSaveSwitch: liveSwitch,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll the switch into view and turn it off. The tap lands on
    // the Switch itself (the tile's centre can sit at the screen
    // edge right after a scroll).
    await tester.scrollUntilVisible(
      find.text('Auto-save project'),
      100,
      scrollable: settingsScrollable(),
    );
    final autoSaveTile =
        find.widgetWithText(SwitchListTile, 'Auto-save project');
    await tester.ensureVisible(autoSaveTile);
    await tester.pump();
    await tester.tap(
      find.descendant(of: autoSaveTile, matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();

    // The live switch flipped (the next save is gated) AND the
    // choice persisted for the next start.
    expect(liveSwitch.enabled, isFalse);
    expect(kv.data['defaults.autoSave'], 'false');
  });

  testWidgets('edit name renames the greeting', (tester) async {
    // An account created through the store, so Settings opens
    // straight onto the signed-in view.
    final kv = MemoryKeyValueStore();
    final store = AccountStore(kv);
    expect(
      await store.signUp('Old Name', 'user@example.com', 'secret123'),
      isNull,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: store,
          defaultsStore: DefaultsStore(kv),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Signed in as Old Name'), findsOneWidget);

    // Open Edit name, replace the pre-filled name, save.
    await tester.tap(find.text('Edit name'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Name'), 'New Name');
    await tester.tap(find.text('Save name'));
    await tester.pumpAndSettle();

    // The greeting uses the new name, and the store agrees.
    expect(find.text('Signed in as New Name'), findsOneWidget);
    expect((await store.currentUser())?.name, 'New Name');
  });

  testWidgets(
      'change password refuses a wrong current password in plain words',
      (tester) async {
    // Signed in through the store.
    final kv = MemoryKeyValueStore();
    final store = AccountStore(kv);
    expect(
      await store.signUp('User', 'user@example.com', 'secret123'),
      isNull,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: store,
          defaultsStore: DefaultsStore(kv),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open Change password and give a WRONG current password.
    await tester.tap(find.text('Change password'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Current password'), 'not-the-one');
    await tester.enterText(
        find.widgetWithText(TextField, 'New password'), 'brand-new-1');
    await tester.tap(
      find.widgetWithText(ElevatedButton, 'Change password'),
    );
    await tester.pumpAndSettle();

    // The refusal is on the form, in the store's own words, and
    // the old password still signs in (nothing changed).
    expect(find.text('Your current password is wrong'), findsOneWidget);
    await store.signOut();
    expect(await store.signIn('user@example.com', 'secret123'), isNull);
  });

  testWidgets('delete account asks first, then removes and signs out',
      (tester) async {
    // Signed in through the store.
    final kv = MemoryKeyValueStore();
    final store = AccountStore(kv);
    expect(
      await store.signUp('User', 'user@example.com', 'secret123'),
      isNull,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: store,
          defaultsStore: DefaultsStore(kv),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Delete account: the confirm dialog appears FIRST.
    // (ensureVisible centres the button so the tap truly lands.)
    await tester.scrollUntilVisible(
      find.text('Delete account'),
      100,
      scrollable: settingsScrollable(),
    );
    await tester.ensureVisible(find.text('Delete account'));
    await tester.pump();
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    expect(find.text('Delete your account?'), findsOneWidget);
    // Cancelling keeps the account.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Signed in as User'), findsOneWidget);

    // Again, and this time confirm inside the dialog.
    await tester.ensureVisible(find.text('Delete account'));
    await tester.pump();
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Delete account'),
      ),
    );
    await tester.pumpAndSettle();

    // Signed out view, and the store has no such account any more.
    // (The list is scrolled down to where the button was, so scroll
    // the signed-out view's button into the tree first.)
    await tester.scrollUntilVisible(
      find.text('Sign in'),
      -100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Sign in'), findsOneWidget);
    expect(await store.currentUser(), isNull);
    expect(
      await store.signIn('user@example.com', 'secret123'),
      'No account found for this email',
    );
  });

  testWidgets(
      'clear cache asks with the projects promise, empties the '
      'folder, and the row size updates', (tester) async {
    // A real temp cache folder holding one 2 KB "frame" (written
    // synchronously: real async IO streams can stall a widget
    // test's fake-async zone).
    final dir = Directory.systemTemp.createTempSync('cache_test_');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/thumb_test.jpg')
        .writeAsBytesSync(List.filled(2048, 7));

    // Settings over a fresh fake, with the cache store pointed at
    // the temp folder.
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: AccountStore(kv),
          defaultsStore: DefaultsStore(kv),
          cacheStore: CacheStore(cacheDirOverride: dir),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The row shows the measured size: 2 KB.
    await tester.scrollUntilVisible(
      find.text('Clear cache'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('2 KB'), findsOneWidget);

    // Tap the row: the confirm dialog carries the promise.
    await tester.ensureVisible(find.text('Clear cache'));
    await tester.pump();
    await tester.tap(find.text('Clear cache'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('won\u2019t delete your projects'),
      findsOneWidget,
    );

    // Confirm: the folder empties and the row re-reads as 0 B.
    // (The size is matched inside the Clear cache row itself —
    // the saved-project row can also read "0 B".)
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Clear cache'),
      ),
    );
    await tester.pumpAndSettle();
    expect(dir.listSync().isEmpty, isTrue);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Clear cache'),
        matching: find.text('0 B'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      "What's New shows the manifest's notes, and a plain fallback "
      'when there are none', (tester) async {
    // Settings whose What's New loader answers a manifest WITH notes.
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: AccountStore(kv),
          defaultsStore: DefaultsStore(kv),
          manifestLoader: () async => const UpdateManifest(
            version: '9.9.9',
            build: 99,
            notes: 'Brand new things in this version.',
            apkUrl: '',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text("What's New"),
      100,
      scrollable: settingsScrollable(),
    );
    await tester.ensureVisible(find.text("What's New"));
    await tester.pump();
    await tester.tap(find.text("What's New"));
    await tester.pumpAndSettle();
    // The notes are shown, under their own version's heading.
    expect(find.text('What\u2019s new in version 9.9.9'), findsOneWidget);
    expect(
      find.text('Brand new things in this version.'),
      findsOneWidget,
    );

    // Back, then a second screen whose loader has nothing: the
    // fallback line appears instead of a blank page.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          key: const ValueKey<String>('no-notes-settings'),
          accountStore: AccountStore(kv),
          defaultsStore: DefaultsStore(kv),
          manifestLoader: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text("What's New"),
      100,
      scrollable: settingsScrollable(),
    );
    await tester.ensureVisible(find.text("What's New"));
    await tester.pump();
    await tester.tap(find.text("What's New"));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('There are no notes to show right now'),
      findsOneWidget,
    );
  });

  testWidgets('help and legal rows open their pages', (tester) async {
    // A fresh fake store.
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

    // Beginner's Guide opens with its six steps. (The last step
    // sits below the guide's fold, so scroll the guide to it.)
    await tester.scrollUntilVisible(
      find.text("Beginner's Guide"),
      100,
      scrollable: settingsScrollable(),
    );
    await tester.ensureVisible(find.text("Beginner's Guide"));
    await tester.pump();
    await tester.tap(find.text("Beginner's Guide"));
    await tester.pumpAndSettle();
    expect(find.text('Make your first video in six steps.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Export your video'),
      100,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Export your video'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // The FAQ opens with its real questions.
    await tester.scrollUntilVisible(
      find.text('FAQ & troubleshooting'),
      100,
      scrollable: settingsScrollable(),
    );
    await tester.ensureVisible(find.text('FAQ & troubleshooting'));
    await tester.pump();
    await tester.tap(find.text('FAQ & troubleshooting'));
    await tester.pumpAndSettle();
    expect(
      find.text('Where do my finished videos go?'),
      findsOneWidget,
    );
    // The TikTok question stands in the FAQ too (Wave 6), with its
    // three-step answer under it.
    await tester.scrollUntilVisible(
      find.text('How do I post to TikTok?'),
      100,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('How do I post to TikTok?'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Terms and Policies opens the legal list; Terms and Privacy
    // each open their real text.
    await tester.scrollUntilVisible(
      find.text('Terms and Policies'),
      100,
      scrollable: settingsScrollable(),
    );
    await tester.ensureVisible(find.text('Terms and Policies'));
    await tester.pump();
    await tester.tap(find.text('Terms and Policies'));
    await tester.pumpAndSettle();
    expect(find.text('Terms of Service'), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Third-party software notices'), findsOneWidget);
    await tester.tap(find.text('Terms of Service'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your videos are yours'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Privacy Policy'));
    await tester.pumpAndSettle();
    // The honesty line sits down the page; scroll the page to it.
    await tester.scrollUntilVisible(
      find.textContaining('one kind of network call'),
      100,
      scrollable: find.byType(Scrollable),
    );
    expect(
      find.textContaining('one kind of network call'),
      findsOneWidget,
    );
  });

  testWidgets(
      'download my data writes the file and says in plain words '
      'that it was saved when sharing is unavailable',
      (tester) async {
    // Signed in through the store, so the export has an account.
    final kv = MemoryKeyValueStore();
    final store = AccountStore(kv);
    expect(
      await store.signUp('Data User', 'data@example.com', 'secret123'),
      isNull,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: store,
          defaultsStore: DefaultsStore(kv),
          projectLibrary: ProjectLibrary(kv),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Simulate a build whose native side has no share route for
    // files (the channel answers with an error, as an older build
    // would): the fallback message must then appear.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('editor/media'),
      (call) async => throw PlatformException(
        code: 'UNIMPLEMENTED',
        message: 'no share route on this build',
      ),
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('editor/media'),
        null,
      ),
    );

    // Tap the download: the fallback message must appear — and the
    // file must really exist, holding the account's email.
    await tester.ensureVisible(find.text('Download my data'));
    await tester.pump();
    await tester.tap(find.text('Download my data'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('saved as a file inside the app'),
      findsOneWidget,
    );
    final file = File(
      '${Directory.systemTemp.path}/editor_data/editor-my-data.json',
    );
    expect(file.existsSync(), isTrue);
    final contents = file.readAsStringSync();
    expect(contents, contains('data@example.com'));
    expect(contents, isNot(contains('secret123')));
    expect(contents, isNot(contains('passwordHash')));
  });

  testWidgets(
      'the Storage row reports the library truthfully: the count '
      'of the projects really saved, and no delete of its own',
      (tester) async {
    // Two projects in the library before Settings opens.
    final kv = MemoryKeyValueStore();
    final library = ProjectLibrary(kv);
    await library.create(name: 'First Cut');
    await library.create(name: 'Second Cut');

    // Settings pumped directly over the same store (the screen
    // reads the library handed to it at construction).
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: AccountStore(kv),
          defaultsStore: DefaultsStore(kv),
          projectLibrary: library,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll the Storage section into view.
    await tester.scrollUntilVisible(
      find.text('Saved projects'),
      100,
      scrollable: settingsScrollable(),
    );
    // The row names the real count and points at the Library tab
    // for managing projects.
    expect(find.text('Saved projects'), findsOneWidget);
    expect(
      find.text(
        '2 projects — rename, copy or delete them from the '
        'Library tab',
      ),
      findsOneWidget,
    );
    // And the row carries NO delete of its own: deleting is
    // per-project on the Library tab, behind a naming dialog.
    expect(find.text('Delete saved project'), findsNothing);
    expect(find.text('Delete saved projects'), findsNothing);
  });

  testWidgets(
      'the Storage row says plainly when no projects are saved yet',
      (tester) async {
    // An empty library: the row must not invent a project.
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: AccountStore(kv),
          defaultsStore: DefaultsStore(kv),
          projectLibrary: ProjectLibrary(kv),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Saved projects'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('No projects saved yet'), findsOneWidget);
  });
}
