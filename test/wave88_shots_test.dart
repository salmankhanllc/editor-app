// wave88_shots_test.dart — WAVE 88's
// screenshots, taken from the real app and a real
// render (never goldens):
//   - wave-88-fact-card-sheet.png: the Make Clips
//     sheet with the Fact card toggle standing ON,
//     under the tightened toggle, its honest line
//     under it;
//   - wave-88-fact-card-mid.png: a frame from the
//     smoke render mid-count (t=3.3 — the panel
//     stands, the views count is still climbing,
//     the last row is not in yet);
//   - wave-88-fact-card-hold.png: the same render
//     at rest (t=5.5 — every row stands, the count
//     landed on the true number).
// The fixture mirrors the smoke test's: a mid-grey
// source with a white box, a 4–14 s moment, the
// plain style, every fact known.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

const ffmpeg = '/usr/bin/ffmpeg';
const ffprobe = '/usr/bin/ffprobe';

// Loads a bundled font family for the shots (the
// wave 85 helper's shape).
Future<void> loadShotFont(String family, String asset) async {
  final loader = FontLoader(family)
    ..addFont(rootBundle.load(asset));
  await loader.load();
}

// The smoke fixture's moment: seconds 4–14, heard
// words across it.
ClipMoment shotMoment() {
  return ClipMoment(
    start: const Duration(seconds: 4),
    end: const Duration(seconds: 14),
    peakAt: const Duration(seconds: 9),
    peakDb: -6,
    louderDb: 24,
    score: 90,
    segments: [
      RecognizedSegment(
        text: 'the burst moment is here now',
        start: const Duration(seconds: 5),
        end: const Duration(seconds: 11),
        words: [
          for (var i = 0; i < 6; i++)
            RecognizedWord(
              word: ['the', 'burst', 'moment', 'is', 'here', 'now'][i],
              start: Duration(seconds: 5 + i),
              end: Duration(seconds: 6 + i),
            ),
        ],
      ),
    ],
    title: 'the burst moment is here now',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // The app's own faces: Inter for the sheet and
    // the card, Anton for the clip title, Montserrat
    // Black for a cover-style heading (loaded by the
    // earlier waves' shots the same way).
    await loadShotFont('Inter', 'assets/fonts/Inter-Regular.ttf');
    await loadShotFont('Inter', 'assets/fonts/Inter-Medium.ttf');
    await loadShotFont('Inter', 'assets/fonts/Inter-SemiBold.ttf');
    await loadShotFont('Inter', 'assets/fonts/Inter-Bold.ttf');
    await loadShotFont('Anton', 'assets/fonts/Anton-Regular.ttf');
    await loadShotFont(
      'Montserrat',
      'assets/fonts/Montserrat-Black.ttf',
    );
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load(
        'fonts/MaterialIcons-Regular.otf',
      ));
    await icons.load();
  });

  testWidgets('the sheet shot and the render frames', (tester) async {
    // ---- The sheet, with the toggle on -----------
    final dir = Directory.systemTemp.createTempSync('wave88_shots_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final service = FakeDirectClipService(
      dir,
      analysis: DirectClipAnalysis(
        moments: [shotMoment()],
        speechFound: true,
        speechNote: null,
      ),
    );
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
                      sourceAuthor: 'Aircraft Weekly',
                      sourceViewCount: 950000,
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
    // The moments found, the toggle flipped on: the
    // shot shows the sheet as a user leaves it.
    await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('direct-clips-fact-card')),
    );
    await tester.pumpAndSettle();

    final shotsDir = Directory('${Directory.current.path}/../ui-shots');
    // The capture runs in runAsync (the earlier
    // waves' shape): rasterising the surface
    // completes on the real event loop, which the
    // test's fake-async zone never pumps — a plain
    // await of it hangs the test forever.
    final boundary = tester.element(
      find.byKey(const ValueKey('shot-boundary')),
    );
    await tester.runAsync(() async {
      final sheetImage = await captureImage(boundary);
      final sheetBytes = await sheetImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      await File('${shotsDir.path}/wave-88-fact-card-sheet.png')
          .writeAsBytes(sheetBytes!.buffer.asUint8List());
    });

    // ---- The render frames ------------------------
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP frames: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    await tester.runAsync(() async {
      final renderDir =
          await Directory.systemTemp.createTemp('wave88_shotframes_');
      // The smoke fixture: mid grey, a white box, a
      // tone burst over seconds 6–10.
      final sourcePath = '${renderDir.path}/source.mp4';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=0x808080:size=640x360:duration=20:rate=24',
        '-f', 'lavfi', '-i',
        'aevalsrc=0.04*sin(2*PI*200*t)'
            '+if(between(t\\,6\\,10)\\,0.85*sin(2*PI*880*t)\\,0)'
            ':s=44100:d=20',
        '-vf', 'drawbox=x=240:y=100:w=160:h=160:color=white:t=fill',
        '-map', '0:v', '-map', '1:a',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac',
        sourcePath,
      ]);
      expect(gen.exitCode, 0, reason: 'source failed: ${gen.stderr}');

      final real = AppDirectClipService(
        runner: createDefaultRunner(),
        probe: createDefaultProbe(),
        momentFinder: createDefaultMomentFinder(),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(renderDir),
        filesDirPath: () async => renderDir.path,
      );
      final moment = shotMoment();
      final made = await real.render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 20),
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.classic,
        sourceTitle: 'Big Jets of the World',
        sourceAuthor: 'Aircraft Weekly',
        factCard: true,
        sourceViewCount: 950000,
      );

      // The two frames: mid-count and at rest,
      // copied to the shots folder as they came off
      // the render.
      for (final (seconds, name) in [
        (3.3, 'wave-88-fact-card-mid.png'),
        (5.5, 'wave-88-fact-card-hold.png'),
      ]) {
        final out = '${shotsDir.path}/$name';
        final grab = await Process.run(ffmpeg, [
          '-y',
          '-ss', '$seconds',
          '-i', made.filePath,
          '-frames:v', '1',
          out,
        ]);
        expect(grab.exitCode, 0, reason: 'grab failed: ${grab.stderr}');
      }
    });
  });
}
