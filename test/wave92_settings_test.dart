// wave92_settings_test.dart — WAVE 92's Settings
// section, over a memory key-value store and the
// fake AI:
//   * the section stands only when the store and
//     picker are handed in (a bare Settings screen
//     shows no AI section);
//   * its instructions and the two privacy lines
//     stand as written (verbatim-true);
//   * Save persists the ONE key (and an emptied
//     field removes it); the saved key loads back
//     into the field on a fresh open;
//   * Test key reports each outcome in its own
//     plain words.

import 'package:editor/account/account_store.dart';
import 'package:editor/engine/ai_moments.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/ui/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Pumps the Settings screen with the given AI
// wiring (or none).
Future<void> pumpSettings(
  WidgetTester tester, {
  AiKeyStore? aiKeyStore,
  FakeMomentAi? ai,
}) async {
  tester.view.physicalSize = const Size(1080, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final kv = MemoryKeyValueStore();
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(
        accountStore: AccountStore(kv),
        defaultsStore: DefaultsStore(kv),
        aiKeyStore: aiKeyStore,
        ai: ai,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('no store handed in: no AI section', (tester) async {
    await pumpSettings(tester);
    expect(
      find.byKey(const ValueKey('settings-ai-key-field')),
      findsNothing,
    );
    expect(find.text('AI key (optional)'), findsNothing);
  });

  testWidgets(
      'the section: instructions, the field, and the privacy lines '
      'verbatim', (tester) async {
    final ai = FakeMomentAi();
    final store = AiKeyStore(MemoryKeyValueStore());
    await pumpSettings(tester, aiKeyStore: store, ai: ai);
    expect(find.text('AI key (optional)'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('settings-ai-key-field')),
      findsOneWidget,
    );
    // How to get a free key, no card.
    expect(find.textContaining('aistudio.google.com'), findsOneWidget);
    expect(find.textContaining('needs no bank card'), findsOneWidget);
    // The two privacy lines, exactly as promised.
    expect(
      find.text(
        'Your key stays on this phone. When AI is '
        'on, the video\u2019s words (its transcript) '
        'are sent to Google — videos themselves are '
        'never sent.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'On Google\u2019s free tier, Google may use '
        'sent text to improve its products.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('save persists the one key; an emptied field removes it',
      (tester) async {
    final ai = FakeMomentAi();
    final kv = MemoryKeyValueStore();
    final store = AiKeyStore(kv);
    await pumpSettings(tester, aiKeyStore: store, ai: ai);
    await tester.enterText(
      find.byKey(const ValueKey('settings-ai-key-field')),
      'MY-KEY-1',
    );
    await tester.tap(find.byKey(const ValueKey('settings-ai-key-save')));
    await tester.pumpAndSettle();
    expect(await store.load(), 'MY-KEY-1');
    expect(find.text('Key saved on this phone.'), findsOneWidget);
    // Saving again replaces the one key (no list).
    await tester.enterText(
      find.byKey(const ValueKey('settings-ai-key-field')),
      'MY-KEY-2',
    );
    await tester.tap(find.byKey(const ValueKey('settings-ai-key-save')));
    await tester.pumpAndSettle();
    expect(await store.load(), 'MY-KEY-2');
    // An emptied field removes it.
    await tester.enterText(
      find.byKey(const ValueKey('settings-ai-key-field')),
      '',
    );
    await tester.tap(find.byKey(const ValueKey('settings-ai-key-save')));
    await tester.pumpAndSettle();
    expect(await store.load(), '');
  });

  testWidgets('a saved key loads back into the field', (tester) async {
    final store = AiKeyStore(MemoryKeyValueStore());
    await store.save('STORED-KEY');
    await pumpSettings(tester, aiKeyStore: store, ai: FakeMomentAi());
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('settings-ai-key-field')),
    );
    expect(field.controller?.text, 'STORED-KEY');
  });

  testWidgets('test key: each outcome in its own words', (tester) async {
    final ai = FakeMomentAi();
    final store = AiKeyStore(MemoryKeyValueStore());
    await pumpSettings(tester, aiKeyStore: store, ai: ai);
    await tester.enterText(
      find.byKey(const ValueKey('settings-ai-key-field')),
      'SOME-KEY',
    );
    // Works.
    ai.keyCheck = AiKeyCheck.works;
    await tester.tap(find.byKey(const ValueKey('settings-ai-key-test')));
    await tester.pumpAndSettle();
    expect(ai.testedKeys, ['SOME-KEY']);
    expect(find.text('The key works.'), findsOneWidget);
    // Not accepted.
    ai.keyCheck = AiKeyCheck.invalidKey;
    await tester.tap(find.byKey(const ValueKey('settings-ai-key-test')));
    await tester.pumpAndSettle();
    expect(
      find.text('That key was not accepted — check it and try again.'),
      findsOneWidget,
    );
    // Quota.
    ai.keyCheck = AiKeyCheck.quotaReached;
    await tester.tap(find.byKey(const ValueKey('settings-ai-key-test')));
    await tester.pumpAndSettle();
    expect(find.textContaining('free limit is reached'), findsOneWidget);
    // Unreachable.
    ai.keyCheck = AiKeyCheck.unreachable;
    await tester.tap(find.byKey(const ValueKey('settings-ai-key-test')));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be reached'), findsOneWidget);
  });
}
