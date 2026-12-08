// wave92_shots_test.dart — WAVE 92's screenshots,
// from the real screens over the fakes (never
// goldens):
//   - wave-92-settings.png: the Settings AI key
//     section — instructions, the one field, Save
//     + Test, and the privacy lines;
//   - wave-92-sheet.png: the Make Clips sheet with
//     "Moments found by" standing, AI picked, and
//     its honest line;
//   - wave-92-topic.png: the topic search in
//     Meaning mode with the AI's match standing
//     (the fake AI's answer).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/account/account_store.dart';
import 'package:editor/engine/ai_moments.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:editor/ui/settings_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'wave92_sheet_test.dart' as sheet92;

// Loads a bundled font family for the shots (the
// wave 89 helper's shape).
Future<void> loadShotFont(String family, String asset) async {
  final loader = FontLoader(family)..addFont(rootBundle.load(asset));
  await loader.load();
}

// Captures the boundary's picture into ui-shots
// under [name].
Future<void> captureShot(WidgetTester tester, String name) async {
  final shotsDir = Directory('${Directory.current.path}/../ui-shots');
  final boundary = tester.element(
    find.byKey(const ValueKey('shot-boundary')),
  );
  await tester.runAsync(() async {
    final image = await captureImage(boundary);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('${shotsDir.path}/$name')
        .writeAsBytes(bytes!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await loadShotFont('Inter', 'assets/fonts/Inter-Regular.ttf');
    await loadShotFont('Inter', 'assets/fonts/Inter-Medium.ttf');
    await loadShotFont('Inter', 'assets/fonts/Inter-SemiBold.ttf');
    await loadShotFont('Inter', 'assets/fonts/Inter-Bold.ttf');
    await loadShotFont('Anton', 'assets/fonts/Anton-Regular.ttf');
    await loadShotFont('Montserrat', 'assets/fonts/Montserrat-Black.ttf');
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  testWidgets('the settings shot: the AI key section', (tester) async {
    // Tall enough that every section stands in
    // frame at once — no scrolling to hunt.
    tester.view.physicalSize = const Size(1080, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final kv = MemoryKeyValueStore();
    final store = AiKeyStore(kv);
    await store.save('AIza-demo-key-for-the-shot');
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: const ValueKey('shot-boundary'),
          child: SettingsScreen(
            accountStore: AccountStore(kv),
            defaultsStore: DefaultsStore(kv),
            aiKeyStore: store,
            ai: FakeMomentAi(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('settings-ai-key-field')),
      findsOneWidget,
    );
    await captureShot(tester, 'wave-92-settings.png');
  });

  testWidgets('the sheet shots: engine choice + AI topic match',
      (tester) async {
    sheet92.tallView(tester);
    final dir = Directory.systemTemp.createTempSync('wave92_shots_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final service = FakeDirectClipService(
      dir,
      analysis: sheet92.sheetAnalysis(),
    );
    final ai = FakeMomentAi()
      ..topicOutcome = const AiPickOutcome(
        moments: [
          AiPickedMoment(
            start: Duration(seconds: 100),
            end: Duration(seconds: 140),
            title: 'About the business',
          ),
        ],
        dropped: 0,
      );
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: const ValueKey('shot-boundary'),
          child: Scaffold(
            body: DirectClipsSheet(
              videoName: 'Harbour Stories',
              sourcePath: '/video.mp4',
              sourceDuration: const Duration(seconds: 3600),
              sourceWidth: 1920,
              sourceHeight: 1080,
              introText: 'Make clips from this video.',
              service: service,
              sessionStore: FakeDirectClipSessionStore(),
              sourceAuthor: 'Harbour Channel',
              useLabel: 'Use',
              onUseClip: (_) async {},
              closeOnUse: false,
              ai: ai,
              aiApiKey: 'SHOT-KEY',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // AI picked as the engine: the shot stands on
    // the choice + its line.
    await tester.tap(
      find.byKey(const ValueKey('direct-clips-engine-ai')),
    );
    await tester.pumpAndSettle();
    await captureShot(tester, 'wave-92-sheet.png');
    // Then the analysis + a Meaning search: the
    // AI's match stands in the topic section.
    await sheet92.runFind(tester);
    await tester.tap(
      find.byKey(const ValueKey('direct-clips-topic-mode-ai')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('direct-clips-topic-field')),
      'his first business',
    );
    await tester.tap(
      find.byKey(const ValueKey('direct-clips-topic-find')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('direct-clips-topic-ai-match-0')),
      findsOneWidget,
    );
    await captureShot(tester, 'wave-92-topic.png');
  });
}
