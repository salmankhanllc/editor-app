// settings_widget_test.dart — widget tests for the Settings screen
// (Wave C): the header's Settings button, the three sections, the
// create-account → signed-in → sign-out flow, and defaults taps
// persisting. Everything runs against the in-memory fake store, so
// no platform storage (and no SharedPreferences mock) is involved.

import 'package:editor/main.dart';
import 'package:editor/ui/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Pumps the real app wired to [kv] and opens Settings from the
// header, the way a user does.
Future<void> openSettings(WidgetTester tester, MemoryKeyValueStore kv) async {
  // The app, with the fake store handed in at the root.
  await tester.pumpWidget(EditorApp(keyValueStore: kv));
  await tester.pump();

  // The header's Settings button (icon + label, next to Updates).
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
  testWidgets('Settings opens with Account, Defaults and App sections',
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

    // Defaults section: header and both labelled choices (scrolled
    // into view — a settings page may scroll, unlike the editor).
    await tester.scrollUntilVisible(
      find.text('Defaults'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Defaults'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Default video size'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Default video size'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Default quality'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('Default quality'), findsOneWidget);

    // App section: header, the version line, and the Updates button.
    await tester.scrollUntilVisible(
      find.text('App'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.text('App'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Version:'),
      100,
      scrollable: settingsScrollable(),
    );
    expect(find.textContaining('Version:'), findsOneWidget);
    expect(find.text('Updates'), findsOneWidget);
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

  testWidgets('defaults taps in Settings persist to the store',
      (tester) async {
    // A fresh fake: nothing stored yet.
    final kv = MemoryKeyValueStore();
    await openSettings(tester, kv);

    // Bring the size choice into view and pick 16:9.
    await tester.scrollUntilVisible(
      find.text('16:9'),
      100,
      scrollable: settingsScrollable(),
    );
    await tester.tap(find.text('16:9'));
    await tester.pumpAndSettle();

    // The choice was saved under its key, by enum name.
    expect(kv.data['defaults.canvas'], 'landscape169');

    // Pick 720p as the quality and check that save too.
    await tester.scrollUntilVisible(
      find.text('720p'),
      100,
      scrollable: settingsScrollable(),
    );
    await tester.tap(find.text('720p'));
    await tester.pumpAndSettle();
    expect(kv.data['defaults.quality'], 'p720');
  });
}
