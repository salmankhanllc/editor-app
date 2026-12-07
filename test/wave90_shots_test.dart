// wave90_shots_test.dart — WAVE 90's screenshots,
// taken from the real app and a real render (never
// goldens):
//   - wave-90-batch-queue.png: the batch screen
//     mid-run — the first video done with its clip
//     standing under it, the second making, the
//     third waiting;
//   - wave-90-centre-frame.png: a frame from a real
//     CENTRE-captions render — the spoken words
//     standing in the middle of the frame, the
//     current short-form look.
// The render fixture mirrors the smoke test's: a
// loud burst over seconds 6–10 with heard words
// riding it.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/batch_clip_queue.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/batch_clips_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'wave90_smoke_test.dart' as smoke;

const ffmpeg = '/usr/bin/ffmpeg';
const ffprobe = '/usr/bin/ffprobe';

// Loads a bundled font family for the shots (the
// wave 89 helper's shape).
Future<void> loadShotFont(String family, String asset) async {
  final loader = FontLoader(family)..addFont(rootBundle.load(asset));
  await loader.load();
}

// Captures the boundary's picture into ui-shots
// under [name] (the wave 89 shape).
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

// The batch session store, in memory (the shot
// needs no persistence, only the screen's shape).
class MemoryBatchStore implements BatchClipSessionStore {
  BatchClipSession? session;

  @override
  Future<BatchClipSession?> load() async => session;

  @override
  Future<void> save(BatchClipSession session) async {
    this.session = session;
  }

  @override
  Future<void> clear() async {
    session = null;
  }
}

// A one-moment analysis for the shot's videos.
DirectClipAnalysis oneMoment() {
  return DirectClipAnalysis(
    moments: [
      ClipMoment(
        start: const Duration(seconds: 600),
        end: const Duration(seconds: 630),
        peakAt: const Duration(seconds: 612),
        peakDb: -8,
        louderDb: 18,
        score: 88,
        segments: const [],
        title: 'the moment\u2019s own words',
      ),
    ],
    speechFound: true,
    speechNote: null,
  );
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

  testWidgets('the batch queue shot: rows in three states',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('wave90_shots_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // The second render hangs: the batch stands
    // mid-run for the shot — A done, B making,
    // C waiting.
    final service = FakeDirectClipService(
      dir,
      analyses: [oneMoment(), oneMoment(), oneMoment()],
      hangRenderCalls: {2},
    );
    BatchClipVideo video(String path, String title) => BatchClipVideo(
          sourcePath: path,
          title: title,
          duration: const Duration(seconds: 3600),
          width: 1920,
          height: 1080,
          author: 'Aircraft Weekly',
          viewCount: 45200,
        );
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: const ValueKey('shot-boundary'),
          child: BatchClipsScreen(
            videos: [
              video('/a.mp4', 'Corsairs of the Pacific'),
              video('/b.mp4', 'The Last Dive Bombers'),
              video('/c.mp4', 'Vindicators at Dawn'),
            ],
            settings: const BatchClipSettings(
              styleId: 'classic',
              count: 1,
            ),
            service: service,
            sessionStore: FakeDirectClipSessionStore(),
            batchStore: MemoryBatchStore(),
            onUseClip: (_) async {},
          ),
        ),
      ),
    );
    // Let the run reach its standing: real time and
    // pumps take turns (the fake's first render
    // writes a real file) until A stands done and B
    // stands making.
    for (var i = 0; i < 300; i++) {
      final done = find
          .textContaining('Done — 1 clip made')
          .evaluate()
          .isNotEmpty;
      final making = find
          .textContaining('Making clip 1 of 1')
          .evaluate()
          .isNotEmpty;
      if (done && making) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(
      find.textContaining('Done — 1 clip made'),
      findsOneWidget,
    );
    expect(find.textContaining('Making clip 1 of 1'), findsOneWidget);
    await captureShot(tester, 'wave-90-batch-queue.png');
  });

  testWidgets('the centre frame shot', (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP frames: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave90_frame_');
      final sourcePath = await smoke.makeSource(
        dir,
        'a.mp4',
        '0x201030',
        '0x00C000',
      );
      final service = AppDirectClipService(
        runner: createDefaultRunner(),
        probe: createDefaultProbe(),
        momentFinder: createDefaultMomentFinder(),
        recognizer: FakeCaptionRecognizer(segments: smoke.heardWords()),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        filesDirPath: () async => dir.path,
      );
      // A moment over the burst, the heard words
      // riding it, centre captions on.
      final moment = ClipMoment(
        start: const Duration(seconds: 2),
        end: const Duration(seconds: 17),
        peakAt: const Duration(seconds: 8),
        peakDb: -6,
        louderDb: 24,
        score: 90,
        segments: smoke.heardWords(),
        title: 'the burst moment lands here',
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
        captionPlacement: DirectClipCaptionPlacement.centre,
      );
      // A frame in the second word's window (source
      // ~7.7 s = clip ~5.7 s): its letters stand in
      // the frame's centre.
      final grab = await Process.run(ffmpeg, [
        '-y',
        '-ss', '5.7',
        '-i', made.filePath,
        '-frames:v', '1',
        '${Directory.current.path}/../ui-shots/wave-90-centre-frame.png',
      ]);
      expect(grab.exitCode, 0, reason: 'grab failed: ${grab.stderr}');
    });
  });
}
