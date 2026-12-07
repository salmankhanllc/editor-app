// wave89_flow_test.dart — WAVE 89's flows: the Hook
// teaser and End card toggles standing in the Make
// Clips sheet (off by default, persisted, handed to
// every render; the End card's gate when the video
// holds nothing to put on a card), and Match a Look
// end to end at the sheet's level — saved looks
// standing in the picker beside the shelf styles,
// picking one hands its built style to the render,
// deleting one removes it (and the standing falls
// back), the kit-precedence note on a look's row,
// and the "Match a look…" push: the match screen
// reads the sheet's own video through the fake
// reader, shows the measured words, saves, and the
// new look stands picked back in the sheet. The
// match screen's own link flow and cap stand here
// too.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_session.dart';
import 'package:editor/engine/look_service.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:editor/storage/look_store.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:editor/ui/look_match_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// One moment for the sheet to find (the wave 88
// harness's own fixture shape).
ClipMoment sheetMoment() {
  return ClipMoment(
    start: const Duration(seconds: 100),
    end: const Duration(seconds: 130),
    peakAt: const Duration(seconds: 110),
    peakDb: -10,
    louderDb: 20,
    score: 80,
    segments: const [
      RecognizedSegment(
        text: 'a big moment',
        start: Duration(seconds: 102),
        end: Duration(seconds: 112),
      ),
    ],
    title: 'a big moment',
  );
}

// A saved look for the picker tests.
SavedLook savedLook(String id) => SavedLook(
      id: id,
      name: 'Look — Coral Reef',
      accentArgb: 0xFF008080,
      grade: null,
      summary: 'Main colour: teal · Tone: neutral',
    );

void main() {
  // Opens the sheet over a launcher button (the flow
  // tests' shape), on a surface tall enough for the
  // whole sheet.
  Future<void> openSheet(
    WidgetTester tester, {
    required FakeDirectClipService service,
    FakeDirectClipSessionStore? store,
    BrandKit? brandKit,
    LookStore? lookStore,
    FakeLookService? lookService,
    FakeLookReferenceFetcher? lookFetcher,
    String? sourceAuthor = 'Aircraft Weekly',
  }) async {
    tester.view.physicalSize = const Size(1080, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  enableDrag: false,
                  builder: (_) => DirectClipsSheet(
                    videoName: 'Big Jets of the World',
                    sourcePath: '/video.mp4',
                    sourceDuration: const Duration(seconds: 3600),
                    sourceWidth: 1920,
                    sourceHeight: 1080,
                    introText: 'Intro words.',
                    service: service,
                    sessionStore: store,
                    brandKit: brandKit,
                    lookStore: lookStore,
                    lookService: lookService,
                    lookReferenceFetcher: lookFetcher,
                    sourceAuthor: sourceAuthor,
                    useLabel: 'Save to Gallery',
                    closeOnUse: false,
                    onUseClip: (_) async {},
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  // Finds the moments (the fake analysis answers at
  // once) so the Make button stands.
  Future<void> findMoments(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
    await tester.pumpAndSettle();
  }

  group('the toggles', () {
    testWidgets('both stand OFF, persist, and ride the render',
        (tester) async {
      final dir = Directory.systemTemp.createTempSync('wave89_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(
        dir,
        analysis: DirectClipAnalysis(
          moments: [sheetMoment()],
          speechFound: true,
          speechNote: null,
        ),
      );
      final store = FakeDirectClipSessionStore();
      await openSheet(tester, service: service, store: store);

      // Both toggles stand, OFF, with their honest
      // lines.
      final teaser = find.byKey(const ValueKey('direct-clips-hook-teaser'));
      final card = find.byKey(const ValueKey('direct-clips-end-card'));
      expect(teaser, findsOneWidget);
      expect(card, findsOneWidget);
      expect(tester.widget<SwitchListTile>(teaser).value, isFalse);
      expect(tester.widget<SwitchListTile>(card).value, isFalse);
      expect(find.textContaining('loudest 2 seconds'), findsOneWidget);
      expect(find.textContaining('grows by those 2 seconds'),
          findsWidgets);

      // Flip both on: the standings are written into
      // the session.
      await findMoments(tester);
      await tester.tap(teaser);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(store.session?.hookTeaser, isTrue);
      expect(store.session?.endCard, isTrue);

      // Make: the render is handed both standings.
      await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
      await tester.pumpAndSettle();
      expect(service.renderHookTeasers, [true]);
      expect(service.renderEndCards, [true]);
    });

    testWidgets('the end card sleeps when the video holds nothing '
        'to put on it', (tester) async {
      final dir = Directory.systemTemp.createTempSync('wave89_sheet2_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir);
      // No channel name, no kit: the card would be an
      // empty black frame.
      await openSheet(tester, service: service, sourceAuthor: null);
      final card = find.byKey(const ValueKey('direct-clips-end-card'));
      expect(card, findsOneWidget);
      expect(tester.widget<SwitchListTile>(card).value, isFalse);
      expect(tester.widget<SwitchListTile>(card).onChanged, isNull);
      expect(
        find.textContaining('Nothing to put on a card'),
        findsOneWidget,
      );
      // The teaser has no such gate: it can stand.
      final teaser = find.byKey(const ValueKey('direct-clips-hook-teaser'));
      expect(tester.widget<SwitchListTile>(teaser).onChanged, isNotNull);
    });

    testWidgets('a restored session brings both toggles back on',
        (tester) async {
      final dir = Directory.systemTemp.createTempSync('wave89_sheet3_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir);
      final store = FakeDirectClipSessionStore(
        session: DirectClipSession(
          sourcePath: '/video.mp4',
          sourceDurationMs: 3600000,
          sourceWidth: 1920,
          sourceHeight: 1080,
          languageTag: 'en',
          hookTeaser: true,
          endCard: true,
          analysis: DirectClipAnalysis(
            moments: [sheetMoment()],
            speechFound: true,
            speechNote: null,
          ),
          count: 3,
          tickedStartsMs: const {},
          titles: const {},
          made: const [],
        ),
      );
      await openSheet(tester, service: service, store: store);
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('direct-clips-hook-teaser')),
            )
            .value,
        isTrue,
      );
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('direct-clips-end-card')),
            )
            .value,
        isTrue,
      );
    });
  });

  group('the saved looks in the picker', () {
    testWidgets('a saved look stands, is picked, and rides the render',
        (tester) async {
      final dir = Directory.systemTemp.createTempSync('wave89_sheet4_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(
        dir,
        analysis: DirectClipAnalysis(
          moments: [sheetMoment()],
          speechFound: true,
          speechNote: null,
        ),
      );
      final lookStore = LookStore(MemoryKeyValueStore());
      await lookStore.add(savedLook('look-1'));
      await openSheet(tester, service: service, lookStore: lookStore);

      // The look's row stands beside the shelf
      // styles, with its measured words, and the
      // match row stands under the shelf.
      final row = find.byKey(const ValueKey('direct-clips-style-look-1'));
      expect(row, findsOneWidget);
      expect(find.text('Look — Coral Reef'), findsOneWidget);
      expect(find.textContaining('Main colour: teal'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('direct-clips-match-look')),
        findsOneWidget,
      );

      // Pick it and make: the render is handed the
      // look's built style (its id, its accent).
      await tester.tap(row);
      await tester.pumpAndSettle();
      await findMoments(tester);
      await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
      await tester.pumpAndSettle();
      expect(service.renderStyles.single?.id, 'look-1');
      expect(service.renderStyles.single?.accentArgb, 0xFF008080);
    });

    testWidgets('deleting the picked look falls back to Classic',
        (tester) async {
      final dir = Directory.systemTemp.createTempSync('wave89_sheet5_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir);
      final lookStore = LookStore(MemoryKeyValueStore());
      await lookStore.add(savedLook('look-1'));
      await openSheet(tester, service: service, lookStore: lookStore);

      // Pick the look, then delete it from its row.
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-style-look-1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-look-delete-look-1')),
      );
      await tester.pumpAndSettle();
      // The row is gone, the shelf is empty, and the
      // Classic row wears the picked mark again.
      expect(
        find.byKey(const ValueKey('direct-clips-style-look-1')),
        findsNothing,
      );
      expect(await lookStore.load(), isEmpty);
      final classic = tester.widget<ListTile>(
        find.byKey(const ValueKey('direct-clips-style-classic')),
      );
      expect(classic.selected, isTrue);
    });

    testWidgets('a look\u2019s row carries the kit note while a kit '
        'stands', (tester) async {
      final dir = Directory.systemTemp.createTempSync('wave89_sheet6_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir);
      final lookStore = LookStore(MemoryKeyValueStore());
      await lookStore.add(savedLook('look-1'));
      await openSheet(
        tester,
        service: service,
        lookStore: lookStore,
        brandKit: const BrandKit(
          accent: BrandColour(name: 'Cyan', argb: 0xFF00E5FF),
        ),
      );
      // The precedence note stands on the look's row:
      // the kit, picked as My Brand, overrides it.
      expect(find.textContaining('overrides this look'), findsOneWidget);
    });

    testWidgets('no look store: no match row, no look rows',
        (tester) async {
      final dir = Directory.systemTemp.createTempSync('wave89_sheet7_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir);
      await openSheet(tester, service: service);
      expect(
        find.byKey(const ValueKey('direct-clips-match-look')),
        findsNothing,
      );
      // The nine shelf styles still stand.
      expect(
        find.byKey(const ValueKey('direct-clips-style-royal')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('direct-clips-style-sport')),
        findsOneWidget,
      );
    });
  });

  group('the match flow', () {
    testWidgets('match the sheet\u2019s own video, save, and the look '
        'stands picked', (tester) async {
      final dir = Directory.systemTemp.createTempSync('wave89_sheet8_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(dir);
      final lookStore = LookStore(MemoryKeyValueStore());
      final lookService = FakeLookService();
      await openSheet(
        tester,
        service: service,
        lookStore: lookStore,
        lookService: lookService,
      );

      // Open the match screen.
      await tester.tap(find.byKey(const ValueKey('direct-clips-match-look')));
      await tester.pumpAndSettle();
      expect(find.byType(LookMatchScreen), findsOneWidget);
      // The honesty line stands before anything runs.
      expect(
        find.textContaining('does not copy the other creator'),
        findsWidgets,
      );

      // Use the video being clipped: the reader is
      // asked about the sheet's own file.
      await tester.tap(find.byKey(const ValueKey('look-match-current')));
      await tester.pumpAndSettle();
      expect(lookService.measureAsks, [('/video.mp4', const Duration(seconds: 3600))]);
      // The measured words stand on the result.
      expect(
        find.byKey(const ValueKey('look-match-summary')),
        findsOneWidget,
      );
      expect(find.textContaining('strong red'), findsWidgets);

      // Save: back in the sheet, the look stands on
      // the shelf and picked.
      await tester.tap(find.byKey(const ValueKey('look-match-save')));
      await tester.pumpAndSettle();
      expect(find.byType(LookMatchScreen), findsNothing);
      final shelf = await lookStore.load();
      expect(shelf, hasLength(1));
      expect(shelf.single.name, 'Look — Big Jets of the World');
      final row = tester.widget<ListTile>(
        find.byKey(ValueKey('direct-clips-style-${shelf.single.id}')),
      );
      expect(row.selected, isTrue);
    });

    testWidgets('the link flow downloads, reads, and names the look '
        'for the fetched video', (tester) async {
      final lookStore = LookStore(MemoryKeyValueStore());
      final lookService = FakeLookService();
      final fetcher = FakeLookReferenceFetcher();
      SavedLook? popped;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    popped = await Navigator.of(context).push<SavedLook>(
                      MaterialPageRoute<SavedLook>(
                        builder: (_) => LookMatchScreen(
                          lookService: lookService,
                          lookStore: lookStore,
                          referenceFetcher: fetcher,
                          currentVideo: const LookReference(
                            filePath: '/video.mp4',
                            title: 'Big Jets of the World',
                            duration: Duration(seconds: 3600),
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('Go'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();

      // Paste the link and fetch: the fetcher is
      // asked with the pasted words, the reader with
      // the landed file.
      await tester.enterText(
        find.byKey(const ValueKey('look-match-link-field')),
        'https://www.youtube.com/watch?v=abc123',
      );
      await tester.tap(find.byKey(const ValueKey('look-match-fetch')));
      await tester.pumpAndSettle();
      expect(fetcher.fetchAsks, ['https://www.youtube.com/watch?v=abc123']);
      expect(lookService.measureAsks.single.$1, '/tmp/fake-reference.mp4');
      // The result names the fetched video as the
      // look's source.
      expect(find.textContaining('A Reference Video'), findsWidgets);

      // Save pops with the look, named for the
      // fetched reference.
      await tester.tap(find.byKey(const ValueKey('look-match-save')));
      await tester.pumpAndSettle();
      expect(popped, isNotNull);
      expect(popped!.name, 'Look — A Reference Video');
      expect(popped!.accentArgb, 0xFFFF0000);
    });

    testWidgets('a failed fetch returns to the choices with its words',
        (tester) async {
      final lookStore = LookStore(MemoryKeyValueStore());
      final fetcher = FakeLookReferenceFetcher()
        ..fetchError = const LookException('That is not a YouTube video link.');
      await tester.pumpWidget(
        MaterialApp(
          home: LookMatchScreen(
            lookService: FakeLookService(),
            lookStore: lookStore,
            referenceFetcher: fetcher,
            currentVideo: const LookReference(
              filePath: '/video.mp4',
              title: 'Big Jets of the World',
              duration: Duration(seconds: 3600),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('look-match-link-field')),
        'https://example.com/nope',
      );
      await tester.tap(find.byKey(const ValueKey('look-match-fetch')));
      await tester.pumpAndSettle();
      // The choices stand again, with the failure's
      // own words over them.
      expect(
        find.byKey(const ValueKey('look-match-error')),
        findsOneWidget,
      );
      expect(find.textContaining('not a YouTube video link'),
          findsWidgets);
      expect(find.byKey(const ValueKey('look-match-current')),
          findsOneWidget);
    });

    testWidgets('a full shelf replaces Save with the plain note',
        (tester) async {
      // Five looks already stand: a sixth cannot be
      // saved, and the result says so instead of a
      // Save button.
      final lookStore = LookStore(MemoryKeyValueStore());
      for (var i = 1; i <= LookStore.maxLooks; i++) {
        await lookStore.add(savedLook('look-$i'));
      }
      await tester.pumpWidget(
        MaterialApp(
          home: LookMatchScreen(
            lookService: FakeLookService(),
            lookStore: lookStore,
            currentVideo: const LookReference(
              filePath: '/video.mp4',
              title: 'Big Jets of the World',
              duration: Duration(seconds: 3600),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('look-match-current')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('look-match-full')), findsOneWidget);
      expect(find.byKey(const ValueKey('look-match-save')), findsNothing);
      expect(find.textContaining('Delete one in the style picker'),
          findsWidgets);
    });
  });
}
