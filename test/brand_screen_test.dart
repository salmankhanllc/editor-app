// brand_screen_test.dart — the My Brand screen (wave 20): its
// three sections on an empty kit, the add-a-colour flow (pick a
// built-in, keep or change its name, save), the delete flow with
// its confirm, the title style choice landing in the kit (and
// clearing again), the logo rows' two states driven through the
// picker seam and the fake importer, and the screen's two doors
// — the Settings row (present only when a kit is wired) and the
// Me tab row.

import 'package:editor/account/account_store.dart';
import 'package:editor/main.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:editor/ui/brand_screen.dart';
import 'package:editor/ui/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Pumps the My Brand screen over a fresh in-memory store, with
// the fake logo importer and a picker seam that answers one
// picked file. Returns the store the screen runs over.
Future<BrandStore> pumpBrandScreen(
  WidgetTester tester, {
  MemoryKeyValueStore? kv,
  FakeLogoStore? logoStore,
}) async {
  // The kit store over the given (or a fresh) string store.
  final store = BrandStore(kv ?? MemoryKeyValueStore());
  await tester.pumpWidget(
    MaterialApp(
      home: BrandScreen(
        brandStore: store,
        logoStore: logoStore ?? FakeLogoStore(),
        // The picker seam: one picked logo file, always.
        logoPicker: () async => ('/picked/logo.png', 'logo.png'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

// The brand screen's own scroll view.
Finder brandScrollable() => find.byType(Scrollable).first;

void main() {
  testWidgets('an empty kit shows all three sections honestly',
      (tester) async {
    await pumpBrandScreen(tester);

    // Colours: the empty line and the Add door.
    expect(find.text('Colours'), findsOneWidget);
    expect(find.textContaining('No colours yet.'), findsOneWidget);
    expect(find.byKey(const ValueKey('brand-add-colour')), findsOneWidget);

    // Logo: the empty state and its Set door (scrolled into view).
    await tester.scrollUntilVisible(
      find.text('No logo yet'),
      100,
      scrollable: brandScrollable(),
    );
    expect(find.text('No logo yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('brand-set-logo')), findsOneWidget);

    // Title style: the section and its small print, word for word.
    await tester.scrollUntilVisible(
      find.text(
        'New projects start with this title style. '
        'Projects you already have keep theirs.',
      ),
      100,
      scrollable: brandScrollable(),
    );
    expect(find.text('My title style'), findsOneWidget);
    expect(
      find.text(
        'New projects start with this title style. '
        'Projects you already have keep theirs.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('add a colour: pick a built-in, save, it lists',
      (tester) async {
    final store = await pumpBrandScreen(tester);

    // Open the Add dialog and pick the White candidate.
    await tester.tap(find.byKey(const ValueKey('brand-add-colour')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('brand-candidate-4294967295')),
    );
    await tester.pumpAndSettle();
    // The name field kept the colour's own name.
    final nameField = tester.widget<TextField>(
      find.byKey(const ValueKey('brand-new-colour-name')),
    );
    expect(nameField.controller!.text, 'White');
    // Save: the dialog closes and the colour is in the kit.
    await tester.tap(find.byKey(const ValueKey('brand-new-colour-save')));
    await tester.pumpAndSettle();
    expect(find.text('White'), findsWidgets);
    final kit = await store.load();
    expect(kit.colours, const [
      BrandColour(name: 'White', argb: 0xFFFFFFFF),
    ]);
  });

  testWidgets('delete a colour asks first, then removes it',
      (tester) async {
    // A kit with one colour in it.
    final kv = MemoryKeyValueStore();
    final store = BrandStore(kv);
    await store.addColour(
      const BrandColour(name: 'Sunset', argb: 0xFFEF6C00),
    );
    await pumpBrandScreen(tester, kv: kv);
    expect(find.text('Sunset'), findsOneWidget);

    // The delete button opens the confirm; Remove settles it.
    await tester.tap(
      find.byKey(const ValueKey('brand-delete-colour-4293880832')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Remove Sunset?'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Sunset'), findsNothing);
    expect((await store.load()).colours, isEmpty);
  });

  testWidgets('choosing a title style writes the kit, No style clears',
      (tester) async {
    final store = await pumpBrandScreen(tester);

    // Scroll to the style tiles and choose Golden.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('brand-style-golden')),
      100,
      scrollable: brandScrollable(),
    );
    await tester.ensureVisible(find.byKey(const ValueKey('brand-style-golden')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('brand-style-golden')));
    await tester.pumpAndSettle();
    expect((await store.load()).titleStyleId, 'golden');

    // No style clears the choice again.
    await tester.tap(find.byKey(const ValueKey('brand-style-none')));
    await tester.pumpAndSettle();
    expect((await store.load()).titleStyleId, isNull);
  });

  testWidgets('the logo rows: Set imports through the store, '
      'Remove clears', (tester) async {
    // The fake importer, to prove the ask went through it.
    final logoStore = FakeLogoStore();
    final store = await pumpBrandScreen(tester, logoStore: logoStore);

    // Set: the picker seam's file is imported, and the kit
    // holds the IMPORTED path (never the picker's own).
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('brand-set-logo')),
      100,
      scrollable: brandScrollable(),
    );
    // Fully into view before the tap (wave 84: the Brand
    // colours and Default music sections lengthened the
    // screen, so the scroll now lands with the button at
    // the edge — the style rows' ensureVisible pattern).
    await tester.ensureVisible(
      find.byKey(const ValueKey('brand-set-logo')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('brand-set-logo')));
    await tester.pumpAndSettle();
    expect(logoStore.imports, [('/picked/logo.png', 'logo.png')]);
    expect((await store.load()).logoPath, '/brand/logo_1_logo.png');
    // The row now offers Change and Remove instead of Set.
    expect(find.byKey(const ValueKey('brand-remove-logo')), findsOneWidget);
    expect(find.byKey(const ValueKey('brand-set-logo')), findsNothing);

    // Remove: the kit's logo goes, the empty state returns.
    await tester.tap(find.byKey(const ValueKey('brand-remove-logo')));
    await tester.pumpAndSettle();
    expect((await store.load()).logoPath, isNull);
    expect(find.text('No logo yet'), findsOneWidget);
  });

  testWidgets('Settings carries the My Brand row only when wired',
      (tester) async {
    // A string store and the kit store over it.
    final kv = MemoryKeyValueStore();
    // Wired: the row is there, and it opens the Brand screen.
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: AccountStore(kv),
          defaultsStore: DefaultsStore(kv),
          brandStore: BrandStore(kv),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-my-brand')),
      100,
      // The Settings screen's own scroll view (the settings
      // tests' scoping: an app-level first Scrollable can be a
      // different one).
      scrollable: find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(find.byKey(const ValueKey('settings-my-brand')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-my-brand')));
    await tester.pumpAndSettle();
    expect(find.byType(BrandScreen), findsOneWidget);
    // Back out for the unwired half.
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Unwired: no row anywhere on the screen.
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          accountStore: AccountStore(kv),
          defaultsStore: DefaultsStore(kv),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-my-brand')), findsNothing);
    expect(find.text('My Brand'), findsNothing);
  });

  testWidgets('the My Brand tab opens the Brand screen',
      (tester) async {
    // The real app over an in-memory store (the app shell
    // tests' pump).
    await tester.pumpWidget(EditorApp(
      keyValueStore: MemoryKeyValueStore(),
    ));
    await tester.pumpAndSettle();

    // To the My Brand tab, by its navigation label (wave
    // 85: My Brand is a tab of its own now, no longer a
    // row on a Me tab).
    final brandTab = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('My Brand'),
    );
    await tester.tap(brandTab);
    await tester.pumpAndSettle();

    // The Brand screen stands as the tab itself.
    expect(find.byType(BrandScreen), findsOneWidget);
    expect(find.text('Colours'), findsOneWidget);
  });
}
