// brand_kit_test.dart — WAVE 84: the My Brand kit grows
// its working half — the two jobbed colours (primary /
// accent), the logo's default placing, and the default
// music track — and the pieces land where they are worn:
// the store round-trips and reads leniently, the logo
// import survives its source file's deletion, the Direct
// Clips service wears the kit (logo input once, accent in
// the title and captions, the track in the mix) and
// renders byte-for-byte the plain graph without one, and
// the Make Clips sheet's "Use my brand" switch hands the
// kit to the batch only while it stands on.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/title_png.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/models/logo_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:editor/storage/logo_store.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  group('the wave-84 kit in the store', () {
    test('a full kit round-trips: jobs, placing, track', () async {
      // A fresh in-memory store and the kit store over it.
      final kv = MemoryKeyValueStore();
      final store = BrandStore(kv);
      // A kit with every wave-84 piece set.
      const kit = BrandKit(
        colours: [BrandColour(name: 'Sunset', argb: 0xFFEF6C00)],
        logoPath: '/brand/logo_1_logo.png',
        titleStyleId: 'golden',
        primary: BrandColour(name: 'Deep green', argb: 0xFF33691E),
        accent: BrandColour(name: 'Cyan', argb: 0xFF00E5FF),
        logoPosition: LogoPosition.topLeft,
        logoSizePercent: 25,
        logoOpacity: 60,
        musicPath: '/sfx/custom/track.mp3',
        musicName: 'track.mp3',
      );
      await store.save(kit);
      // What loads back is the kit that was saved, field
      // for field.
      final loaded = await store.load();
      expect(loaded.colours, kit.colours);
      expect(loaded.logoPath, kit.logoPath);
      expect(loaded.titleStyleId, kit.titleStyleId);
      expect(loaded.primary, kit.primary);
      expect(loaded.accent, kit.accent);
      expect(loaded.logoPosition, LogoPosition.topLeft);
      expect(loaded.logoSizePercent, 25);
      expect(loaded.logoOpacity, 60);
      expect(loaded.musicPath, '/sfx/custom/track.mp3');
      expect(loaded.musicName, 'track.mp3');
      expect(loaded.hasWearableBrand, isTrue);
    });

    test('a wave-20 save loads with the new pieces unset',
        () async {
      // The old shape: only the three original keys.
      final kv = MemoryKeyValueStore();
      await kv.setString(
        'brand.kit',
        jsonEncode({
          'colours': [
            {'name': 'Sunset', 'argb': 0xFFEF6C00},
          ],
          'logoPath': '/brand/logo_1_logo.png',
          'titleStyleId': 'golden',
        }),
      );
      final kit = await BrandStore(kv).load();
      // The old pieces stand; the new ones read as their
      // defaults — no jobs, the standing placing, no track.
      expect(kit.colours, hasLength(1));
      expect(kit.logoPath, '/brand/logo_1_logo.png');
      expect(kit.primary, isNull);
      expect(kit.accent, isNull);
      expect(kit.logoPosition, LogoPosition.bottomRight);
      expect(kit.logoSizePercent, LogoSettings.sizeDefault);
      expect(kit.logoOpacity, 100);
      expect(kit.musicPath, isNull);
      expect(kit.musicName, '');
    });

    test('damaged new pieces drop or clamp, never break the kit',
        () async {
      // A kit whose new pieces are damaged every way: a
      // jobbed colour of the wrong shape, an unknown
      // corner, numbers out of range, a blank track path.
      final kv = MemoryKeyValueStore();
      await kv.setString(
        'brand.kit',
        jsonEncode({
          'colours': [
            {'name': 'Good', 'argb': 0xFF112233},
          ],
          'primary': 'not a colour',
          'accent': {'name': 'Half'},
          'logoPosition': 'somewhereElse',
          'logoSizePercent': 99,
          'logoOpacity': -5,
          'musicPath': '   ',
          'musicName': 42,
        }),
      );
      final kit = await BrandStore(kv).load();
      // The shelf colour survives; the jobs read unset;
      // the placing is pinned into its ranges; the track
      // reads unset with no name.
      expect(kit.colours, hasLength(1));
      expect(kit.primary, isNull);
      expect(kit.accent, isNull);
      expect(kit.logoPosition, LogoPosition.bottomRight);
      expect(kit.logoSizePercent, LogoSettings.sizeMax);
      expect(kit.logoOpacity, 0);
      expect(kit.musicPath, isNull);
      expect(kit.musicName, '');
    });

    test('the setters write their piece and keep the rest',
        () async {
      final store = BrandStore(MemoryKeyValueStore());
      await store.addColour(
        const BrandColour(name: 'Sunset', argb: 0xFFEF6C00),
      );
      // Each job set in turn; the shelf colour stands
      // through all of it.
      await store.setPrimary(
        const BrandColour(name: 'Deep green', argb: 0xFF33691E),
      );
      await store.setAccent(
        const BrandColour(name: 'Cyan', argb: 0xFF00E5FF),
      );
      // An out-of-range placing is pinned at the door.
      await store.setLogoPlacement(
        position: LogoPosition.topRight,
        sizePercent: 99,
        opacity: 45,
      );
      await store.setMusic('/sfx/custom/track.mp3', 'track.mp3');
      var kit = await store.load();
      expect(kit.colours, hasLength(1));
      expect(kit.primary!.argb, 0xFF33691E);
      expect(kit.accent!.argb, 0xFF00E5FF);
      expect(kit.logoPosition, LogoPosition.topRight);
      expect(kit.logoSizePercent, LogoSettings.sizeMax);
      expect(kit.logoOpacity, 45);
      expect(kit.musicPath, '/sfx/custom/track.mp3');
      expect(kit.musicName, 'track.mp3');
      expect(kit.hasWearableBrand, isTrue);
      // Clearing each job returns it to unset, the rest
      // standing.
      await store.setPrimary(null);
      await store.setAccent(null);
      await store.setMusic(null, '');
      kit = await store.load();
      expect(kit.primary, isNull);
      expect(kit.accent, isNull);
      expect(kit.musicPath, isNull);
      expect(kit.musicName, '');
      expect(kit.hasWearableBrand, isFalse);
      expect(kit.colours, hasLength(1));
    });

    test('hasWearableBrand: any one wearable piece is enough',
        () {
      // Nothing wearable: colours and a title style do
      // not dress a clip.
      expect(
        const BrandKit(
          colours: [BrandColour(name: 'Sunset', argb: 0xFFEF6C00)],
          titleStyleId: 'golden',
        ).hasWearableBrand,
        isFalse,
      );
      // Each piece alone turns it on.
      expect(
        const BrandKit(logoPath: '/brand/logo.png').hasWearableBrand,
        isTrue,
      );
      expect(
        const BrandKit(
          accent: BrandColour(name: 'Cyan', argb: 0xFF00E5FF),
        ).hasWearableBrand,
        isTrue,
      );
      expect(
        const BrandKit(musicPath: '/sfx/track.mp3').hasWearableBrand,
        isTrue,
      );
    });

    testWidgets('the imported logo survives its source '
        'being deleted', (tester) async {
      // A widget test, not a plain one: the production
      // importer asks the platform channel for the files
      // folder, and only a live binding answers it (with
      // no handler here, the answer is "no answer" — the
      // importer's cue to fall back to the system temp
      // folder, still the app's own copy, never the
      // source's path). The file work is real, so it runs
      // inside runAsync.
      final outcome = await tester.runAsync(() async {
        // A scratch folder holding the "gallery" original.
        final dir = await Directory.systemTemp.createTemp(
          'brand_kit_logo_',
        );
        final source = File('${dir.path}/my logo.png');
        await source.writeAsBytes(const [1, 2, 3, 4]);
        // Import it the production way.
        final storedPath = await AppLogoStore().importLogo(
          source.path,
          'my logo.png',
        );
        // The original goes away, the way a picker cache
        // (or a tidied gallery) would take it.
        await source.delete();
        final sourceGone = !await source.exists();
        // The kit keeps the STORED path, and it stands.
        final store = BrandStore(MemoryKeyValueStore());
        await store.setLogoPath(storedPath);
        final kit = await store.load();
        final storedStands =
            kit.logoPath != null && await File(kit.logoPath!).exists();
        // Clean the scratch (the stored copy goes too —
        // its point is proven).
        await dir.delete(recursive: true);
        final stored = File(storedPath);
        if (await stored.exists()) await stored.delete();
        return (
          storedPath: storedPath,
          sourcePath: source.path,
          sourceGone: sourceGone,
          kitPath: kit.logoPath,
          storedStands: storedStands,
        );
      });
      // runAsync types its result as nullable; the
      // callback always returns.
      final o = outcome!;
      expect(o.storedPath, isNot(o.sourcePath));
      expect(o.sourceGone, isTrue);
      expect(o.kitPath, o.storedPath);
      expect(o.storedStands, isTrue);
    });
  });

  group('the service wears the kit', () {
    // The scratch folder every service here writes into.
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('brand_kit_dc_');
    });
    tearDown(() async {
      await dir.delete(recursive: true);
    });

    // One heard segment inside the moment's window (the
    // service tests' canned speech): five timed words.
    RecognizedSegment heard() {
      return RecognizedSegment(
        text: 'we scored the winning goal',
        start: const Duration(seconds: 47),
        end: const Duration(seconds: 58),
        words: [
          for (var i = 0; i < 5; i++)
            RecognizedWord(
              word: ['we', 'scored', 'the', 'winning', 'goal'][i],
              start: Duration(seconds: 47 + i * 2),
              end: Duration(seconds: 49 + i * 2),
            ),
        ],
      );
    }

    // The spoken moment the renders stand on (40–70 of
    // the source, the heard words inside it).
    ClipMoment spokenMoment() {
      return ClipMoment(
        start: const Duration(seconds: 40),
        end: const Duration(seconds: 70),
        peakAt: const Duration(seconds: 50),
        peakDb: -10,
        louderDb: 20,
        score: 65,
        segments: [heard()],
        title: '',
      );
    }

    // The export call among a render's runner calls: the
    // one carrying the filter graph (the service tests'
    // own finder). Since wave 89's strip-recipe
    // correction the strip encode carries a graph too —
    // it ends at its .apng, the export at the clip, which
    // is what tells them apart.
    List<String> exportCallOf(FakeFfmpegRunner runner) {
      return runner.calls.firstWhere(
        (args) =>
            args.contains('-filter_complex') &&
            args.last.endsWith('.mp4'),
      );
    }

    // The inputs of an argument list, in order.
    List<String> inputsOf(List<String> args) {
      return [
        for (var i = 0; i + 1 < args.length; i++)
          if (args[i] == '-i') args[i + 1],
      ];
    }

    testWidgets('a branded render: logo once, track in the '
        'mix, accent in the title and the lit words',
        (tester) async {
      // The kit's files, standing in the scratch folder:
      // a logo and a track (their bytes never matter to
      // the fake runner — only that they exist).
      final logoFile = File('${dir.path}/logo.png')
        ..writeAsBytesSync(const [1, 2, 3]);
      final musicFile = File('${dir.path}/track.mp3')
        ..writeAsBytesSync(const [4, 5, 6]);
      // The kit the sheet would hand in.
      final kit = BrandKit(
        logoPath: logoFile.path,
        logoPosition: LogoPosition.topLeft,
        logoSizePercent: 25,
        logoOpacity: 60,
        accent: const BrandColour(name: 'Cyan', argb: 0xFF00E5FF),
        musicPath: musicFile.path,
        musicName: 'track.mp3',
      );
      // The service over fakes, with the recording
      // renderer watching the accent hand-offs.
      final runner = FakeFfmpegRunner();
      final renderer = RecordingTitleRenderer();
      final service = AppDirectClipService(
        runner: runner,
        probe: FakeMediaProbe(),
        momentFinder: FakeMomentFinder(
          series: List<double>.filled(120, -30),
        ),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        titleRenderer: renderer,
        filesDirPath: () async => dir.path,
      );
      final made = await tester.runAsync(
        () => service.render(
          sourcePath: '/video.mp4',
          sourceWidth: 1920,
          sourceHeight: 1080,
          sourceDuration: const Duration(seconds: 120),
          moment: spokenMoment(),
          title: 'The goal',
          token: DirectClipToken(),
          onProgress: (_, _) {},
          brandKit: kit,
        ),
      );
      expect(File(made!.filePath).existsSync(), isTrue);

      // The export's inputs: the source, the title, the
      // strip, the logo and the track — the logo and the
      // track exactly once each.
      final exportArgs = exportCallOf(runner);
      final inputs = inputsOf(exportArgs);
      expect(inputs.where((path) => path == logoFile.path),
          hasLength(1));
      expect(inputs.where((path) => path == musicFile.path),
          hasLength(1));
      // The graph: the logo's own step, in its corner at
      // its size and solidity (25% of the 1080-wide
      // canvas = 270 px; 60% solid = aa=0.6).
      final graph =
          exportArgs[exportArgs.indexOf('-filter_complex') + 1];
      expect(graph, contains('[logoimg]overlay'));
      expect(graph, contains('scale=270:-2'));
      expect(graph, contains('colorchannelmixer=aa=0.6'));
      // The accent hand-offs: the title was drawn with
      // the kit's accent, and every caption state too.
      expect(renderer.titleAccents, [0xFF00E5FF]);
      expect(renderer.captionHighlights, isNotEmpty);
      expect(
        renderer.captionHighlights,
        everyElement(0xFF00E5FF),
      );
    });

    testWidgets('no kit: the plain graph, no accent handed in',
        (tester) async {
      // The same render with no kit at all.
      final runner = FakeFfmpegRunner();
      final renderer = RecordingTitleRenderer();
      final service = AppDirectClipService(
        runner: runner,
        probe: FakeMediaProbe(),
        momentFinder: FakeMomentFinder(
          series: List<double>.filled(120, -30),
        ),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        titleRenderer: renderer,
        filesDirPath: () async => dir.path,
      );
      final made = await tester.runAsync(
        () => service.render(
          sourcePath: '/video.mp4',
          sourceWidth: 1920,
          sourceHeight: 1080,
          sourceDuration: const Duration(seconds: 120),
          moment: spokenMoment(),
          title: 'The goal',
          token: DirectClipToken(),
          onProgress: (_, _) {},
        ),
      );
      expect(File(made!.filePath).existsSync(), isTrue);
      // The inputs are the standing three (source, title,
      // strip) — no logo input, no music input, no logo
      // step in the graph.
      final exportArgs = exportCallOf(runner);
      expect(inputsOf(exportArgs), hasLength(3));
      final graph =
          exportArgs[exportArgs.indexOf('-filter_complex') + 1];
      expect(graph, isNot(contains('logoimg')));
      // No accent was handed to any drawing: the standing
      // yellow stands.
      expect(renderer.titleAccents, [null]);
      expect(renderer.captionHighlights, isNotEmpty);
      expect(renderer.captionHighlights, everyElement(null));
    });

    testWidgets('a kit whose files have left the phone is '
        'skipped, never fatal', (tester) async {
      // A kit naming a logo and a track that do not exist.
      const kit = BrandKit(
        logoPath: '/gone/logo.png',
        musicPath: '/gone/track.mp3',
        musicName: 'track.mp3',
      );
      final runner = FakeFfmpegRunner();
      final service = AppDirectClipService(
        runner: runner,
        probe: FakeMediaProbe(),
        momentFinder: FakeMomentFinder(
          series: List<double>.filled(120, -30),
        ),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        filesDirPath: () async => dir.path,
      );
      final made = await tester.runAsync(
        () => service.render(
          sourcePath: '/video.mp4',
          sourceWidth: 1920,
          sourceHeight: 1080,
          sourceDuration: const Duration(seconds: 120),
          moment: spokenMoment(),
          title: 'The goal',
          token: DirectClipToken(),
          onProgress: (_, _) {},
          brandKit: kit,
        ),
      );
      // The clip still lands, and its export names
      // neither vanished file.
      expect(File(made!.filePath).existsSync(), isTrue);
      final inputs = inputsOf(exportCallOf(runner));
      expect(inputs, hasLength(3));
      expect(inputs.where((path) => path.startsWith('/gone')),
          isEmpty);
    });
  });

  group('the sheet\u2019s My Brand style (wave 85)', () {
    // A moment standing at [startSec] for 30 seconds,
    // spoken (the flow tests' shape).
    ClipMoment momentAt(int startSec) {
      return ClipMoment(
        start: Duration(seconds: startSec),
        end: Duration(seconds: startSec + 30),
        peakAt: Duration(seconds: startSec + 10),
        peakDb: -10,
        louderDb: 20,
        score: 80,
        segments: [
          RecognizedSegment(
            text: 'a big moment',
            start: Duration(seconds: startSec + 2),
            end: Duration(seconds: startSec + 12),
          ),
        ],
        title: 'a big moment',
      );
    }

    // Opens the sheet over a launcher button (the flow
    // tests' shape), with the given kit handed in.
    Future<void> openSheet(
      WidgetTester tester, {
      required FakeDirectClipService service,
      BrandKit? brandKit,
    }) async {
      // A tall phone surface, so the whole sheet stands
      // on screen at once.
      tester.view.physicalSize = const Size(1080, 2800);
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
                      videoName: 'video.mp4',
                      sourcePath: '/video.mp4',
                      sourceDuration: const Duration(seconds: 3600),
                      sourceWidth: 1920,
                      sourceHeight: 1080,
                      introText: 'Intro words.',
                      service: service,
                      brandKit: brandKit,
                      useLabel: 'Add to project',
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

    // Steps out of the fake-async zone and pumps while
    // polling until [condition] holds (the flow tests'
    // pattern, for the fake service's real disk work).
    Future<void> pumpUntil(
      WidgetTester tester,
      bool Function() condition,
    ) async {
      await tester.runAsync(() async {
        for (var i = 0; i < 160; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (condition()) return;
          await Future<void>.delayed(
            const Duration(milliseconds: 50),
          );
        }
      });
    }

    // Finds the moments and makes the batch, waiting for
    // [renders] renders to have been asked.
    Future<void> findAndMake(
      WidgetTester tester,
      FakeDirectClipService service,
      int renders,
    ) async {
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-find')),
      );
      await tester.pumpAndSettle();
      // The sheet grew taller (the wave 93 template
      // cards): bring the Make button into view
      // before tapping, like the newer harnesses.
      await tester.ensureVisible(
        find.byKey(const ValueKey('direct-clips-make')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-make')),
      );
      await pumpUntil(tester, () => service.renderAsks.length >= renders);
      await tester.pumpAndSettle();
    }

    testWidgets('the My Brand style stands picked and hands '
        'the kit to the batch; picking Classic hands nothing',
        (tester) async {
      // The scratch folder the fake service writes into.
      // The SYNC temp calls: a widget-test body runs in
      // the fake-async zone, where a real IO await before
      // the first pump never lands — the suite's standing
      // trap (the probe that found it is wave 84's).
      final dir = Directory.systemTemp.createTempSync(
        'brand_kit_sheet_',
      );
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      // A kit with all three wearable pieces.
      const kit = BrandKit(
        logoPath: '/brand/logo.png',
        accent: BrandColour(name: 'Cyan', argb: 0xFF00E5FF),
        musicPath: '/sfx/track.mp3',
        musicName: 'track.mp3',
      );
      final service = FakeDirectClipService(
        dir,
        analysis: DirectClipAnalysis(
          moments: [momentAt(100)],
          speechFound: true,
          speechNote: null,
        ),
      );
      await openSheet(tester, service: service, brandKit: kit);

      // The My Brand row stands in the Style picker,
      // PICKED, naming all three pieces (wave 85: the
      // wave-84 switch became this row).
      final brandRow =
          find.byKey(const ValueKey('direct-clips-style-brand'));
      expect(brandRow, findsOneWidget);
      expect(tester.widget<ListTile>(brandRow).selected, isTrue);
      expect(
        find.textContaining('your logo, your accent colour, '
            'your music'),
        findsOneWidget,
      );

      // Make: the render was handed the very kit.
      await findAndMake(tester, service, 1);
      expect(service.renderBrands, hasLength(1));
      expect(service.renderBrands.single, same(kit));

      // Wait until the sheet is idle again (the batch's
      // tail — the result thumb grab — is real disk work;
      // the style rows sleep while it runs).
      final classicRow =
          find.byKey(const ValueKey('direct-clips-style-classic'));
      await pumpUntil(
        tester,
        () => tester.widget<ListTile>(classicRow).onTap != null,
      );

      // Pick Classic: the next batch is handed no kit.
      // (The results grew the sheet's list — bring the
      // row back into view before tapping it.)
      await tester.ensureVisible(classicRow);
      await tester.pumpAndSettle();
      await tester.tap(classicRow);
      await tester.pumpAndSettle();
      expect(tester.widget<ListTile>(classicRow).selected, isTrue);
      await findAndMake(tester, service, 2);
      expect(service.renderBrands, hasLength(2));
      expect(service.renderBrands.last, isNull);
    });

    testWidgets('no kit handed in: no My Brand row', (tester) async {
      // The scratch folder the fake service writes into.
      // The SYNC temp calls: a widget-test body runs in
      // the fake-async zone, where a real IO await before
      // the first pump never lands — the suite's standing
      // trap (the probe that found it is wave 84's).
      final dir = Directory.systemTemp.createTempSync(
        'brand_kit_sheet_',
      );
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final service = FakeDirectClipService(
        dir,
        analysis: DirectClipAnalysis(
          moments: [momentAt(100)],
          speechFound: true,
          speechNote: null,
        ),
      );
      await openSheet(tester, service: service);
      expect(
        find.byKey(const ValueKey('direct-clips-style-brand')),
        findsNothing,
      );
      // Classic stands picked instead.
      expect(
        tester
            .widget<ListTile>(
              find.byKey(
                const ValueKey('direct-clips-style-classic'),
              ),
            )
            .selected,
        isTrue,
      );
    });

    testWidgets('a kit with nothing wearable: no My Brand row',
        (tester) async {
      // The scratch folder the fake service writes into.
      // The SYNC temp calls: a widget-test body runs in
      // the fake-async zone, where a real IO await before
      // the first pump never lands — the suite's standing
      // trap (the probe that found it is wave 84's).
      final dir = Directory.systemTemp.createTempSync(
        'brand_kit_sheet_',
      );
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final service = FakeDirectClipService(
        dir,
        analysis: DirectClipAnalysis(
          moments: [momentAt(100)],
          speechFound: true,
          speechNote: null,
        ),
      );
      // Colours and a title style dress no clip: the
      // My Brand row does not stand.
      await openSheet(
        tester,
        service: service,
        brandKit: const BrandKit(
          colours: [BrandColour(name: 'Sunset', argb: 0xFFEF6C00)],
          titleStyleId: 'golden',
        ),
      );
      expect(
        find.byKey(const ValueKey('direct-clips-style-brand')),
        findsNothing,
      );
    });
  });
}

// A TitlePngRenderer that records the accent hand-offs
// (wave 84): every title render's kit accent and every
// caption render's highlight colour, in call order —
// the drawings themselves are the real renderer's.
class RecordingTitleRenderer extends TitlePngRenderer {
  // The clipper accent handed to each render() call
  // (null = none handed in).
  final List<int?> titleAccents = [];

  // The highlight colour handed to each renderCaption()
  // call (null = none handed in).
  final List<int?> captionHighlights = [];

  @override
  Future<String> render({
    required TitleSettings settings,
    required int exportWidth,
    String? outputPath,
    double scale = 1.0,
    int? clipperAccentArgb,
  }) {
    // Remember the hand-off, then draw for real.
    titleAccents.add(clipperAccentArgb);
    return super.render(
      settings: settings,
      exportWidth: exportWidth,
      outputPath: outputPath,
      scale: scale,
      clipperAccentArgb: clipperAccentArgb,
    );
  }

  @override
  Future<String> renderCaption({
    required String text,
    required TitleSize size,
    required int exportWidth,
    int highlightWord = -1,
    String? outputPath,
    int? highlightArgb,
  }) {
    // Remember the hand-off, then draw for real.
    captionHighlights.add(highlightArgb);
    return super.renderCaption(
      text: text,
      size: size,
      exportWidth: exportWidth,
      highlightWord: highlightWord,
      outputPath: outputPath,
      highlightArgb: highlightArgb,
    );
  }
}
