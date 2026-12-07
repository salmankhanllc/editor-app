// wave89_shots_test.dart — WAVE 89's screenshots,
// taken from the real app and a real render (never
// goldens):
//   - wave-89-sheet-looks.png: the Make Clips sheet's
//     style picker — the nine shelf styles, a saved
//     matched look's row with its measured words and
//     its delete, and the "Match a look…" row;
//   - wave-89-match-result.png: the Match a Look
//     result screen — the measured words ("Main
//     colour: strong teal · Tone: warm"), the accent
//     swatch, the honesty line, and Save;
//   - wave-89-end-card.png: a frame from a real End
//     Card render — the near-black closing card with
//     the channel's name standing on it.
// The render fixture mirrors the smoke test's: blue
// with a red stretch, a 2–14 s moment, the plain
// style, the card on.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/look_matcher.dart';
import 'package:editor/engine/look_service.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/storage/look_store.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:editor/ui/look_match_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'wave89_smoke_test.dart' as smoke;

const ffmpeg = '/usr/bin/ffmpeg';
const ffprobe = '/usr/bin/ffprobe';

// Loads a bundled font family for the shots (the
// wave 88 helper's shape).
Future<void> loadShotFont(String family, String asset) async {
  final loader = FontLoader(family)..addFont(rootBundle.load(asset));
  await loader.load();
}

// Captures the boundary's picture into ui-shots
// under [name] (the wave 88 shape: the rasterising
// runs in runAsync).
Future<void> captureShot(
  WidgetTester tester,
  String name,
) async {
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
    // The app's own faces, as the earlier waves load
    // them.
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

  testWidgets('the sheet shot: the picker with a saved look',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('wave89_shots_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final service = FakeDirectClipService(dir);
    // A saved look on the shelf before the sheet
    // opens.
    final lookStore = LookStore(MemoryKeyValueStore());
    await lookStore.add(const SavedLook(
      id: 'look-1',
      name: 'Look — Coral Reef',
      accentArgb: 0xFF009688,
      grade: null,
      summary: 'Main colour: teal · Tone: neutral',
    ));
    tester.view.physicalSize = const Size(1080, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('shot-boundary'),
        child: MaterialApp(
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
                      sourceDuration: const Duration(seconds: 1200),
                      sourceWidth: 1920,
                      sourceHeight: 1080,
                      introText: 'Intro words.',
                      service: service,
                      sessionStore: FakeDirectClipSessionStore(),
                      lookStore: lookStore,
                      sourceAuthor: 'Aircraft Weekly',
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
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // The look row and the match row stand.
    expect(
      find.byKey(const ValueKey('direct-clips-style-look-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('direct-clips-match-look')),
      findsOneWidget,
    );
    await captureShot(tester, 'wave-89-sheet-looks.png');
  });

  testWidgets('the match result shot', (tester) async {
    // A reader that answers a teal-and-warm
    // measurement (the flow tests' fake).
    final lookService = FakeLookService()
      ..measurement = const LookMeasurement(
        accentArgb: 0xFF00A08A,
        grade: null,
        monochrome: false,
        meanSaturation: 0.85,
        warmth: 0.21,
        brightness: 0.5,
        colourName: 'strong teal',
        toneName: 'warm',
      );
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('shot-boundary'),
        child: MaterialApp(
          home: LookMatchScreen(
            lookService: lookService,
            lookStore: LookStore(MemoryKeyValueStore()),
            currentVideo: const LookReference(
              filePath: '/video.mp4',
              title: 'Coral Reef Dive',
              duration: Duration(seconds: 600),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Read the current video: the result stands.
    await tester.tap(find.byKey(const ValueKey('look-match-current')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('look-match-summary')),
      findsOneWidget,
    );
    await captureShot(tester, 'wave-89-match-result.png');
  });

  testWidgets('the end card frame shot', (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP frames: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave89_cardshot_');
      final sourcePath = await smoke.makeSource(dir);
      final moment = smoke.smokeMoment();
      final service = AppDirectClipService(
        runner: createDefaultRunner(),
        probe: createDefaultProbe(),
        momentFinder: createDefaultMomentFinder(),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        filesDirPath: () async => dir.path,
      );
      final made = await service.render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 20),
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.classic,
        sourceAuthor: 'Aircraft Weekly',
        endCard: true,
      );
      // The card's frame, a second into it.
      final grab = await Process.run(ffmpeg, [
        '-y',
        '-ss', '13.0',
        '-i', made.filePath,
        '-frames:v', '1',
        '${Directory.current.path}/../ui-shots/wave-89-end-card.png',
      ]);
      expect(grab.exitCode, 0, reason: 'grab failed: ${grab.stderr}');
    });
  });
}
