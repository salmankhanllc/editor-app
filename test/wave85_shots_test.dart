// wave85_shots_test.dart — WAVE 85's review screenshots:
// the slim app's PlayCut home, the Make Clips sheet with
// its Style picker standing (all four choices, My Brand
// picked under a wearable kit), and one finished clip
// frame rendered in the Punch style by the REAL pipeline
// — captured into ~/workspace/editor-app/ui-shots/
// wave-85-*.png for the owner's eye.
//
// The captures follow the feature shots' pattern: the
// real bundled fonts, the app surface rendered to a PNG
// that is written, never compared. The Punch frame is a
// real ffmpeg render (the smoke tests' pattern): a
// synthetic spoken moment rendered with ClipStyle.punch,
// one frame pulled out of the finished clip as a PNG.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/main.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Loads the bundled Inter weights and the Material Icons
// font into the test engine, so the screenshots show the
// app's real type and glyphs (the ui shots' loader).
Future<void> loadDesignFonts() async {
  // Inter: the four bundled weights, under their family name.
  final inter = FontLoader('Inter');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
  }
  await inter.load();
  // Material Icons: the font behind every Icons.* glyph.
  final icons = FontLoader('MaterialIcons');
  icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

// Captures the whole app surface to [name] in the
// ui-shots folder (the feature shots' write).
Future<File> captureShot(WidgetTester tester, String name) async {
  final element = find.byType(MaterialApp).evaluate().single;
  final out = File('${Directory.current.path}/../ui-shots/$name');
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  return out;
}

void main() {
  // The binding must exist before rootBundle and
  // FontLoader run (the shots tests' standing order).
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the slim PlayCut home', (tester) async {
    // Real fonts first (the captures' standing order).
    await loadDesignFonts();
    // A phone surface at 2x.
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    // The scratch folder for the fakes' downloads. The
    // SYNC temp call: a widget-test body runs in the
    // fake-async zone.
    final dir = Directory.systemTemp.createTempSync('wave85_home_');
    addTearDown(() => dir.deleteSync(recursive: true));

    // The real app over the fakes: the PlayCut tab is the
    // home now, the clipper standing on it.
    await tester.pumpWidget(EditorApp(
      keyValueStore: MemoryKeyValueStore(),
      clipperSource: FakeClipperSource(dir),
      directClipService: FakeDirectClipService(dir),
    ));
    await tester.pumpAndSettle();

    // The home IS the clipper: the link field and the
    // pick-a-video door stand on the first tab.
    expect(
      find.byKey(const ValueKey('clipper-link-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('clipper-pick-video')),
      findsOneWidget,
    );

    // Capture the whole surface to the review folder.
    final out = await captureShot(tester, 'wave-85-clipper-home.png');
    expect(out.lengthSync(), greaterThan(10000));
  });

  testWidgets('the Make Clips sheet with its Style picker',
      (tester) async {
    // Real fonts first (the captures' standing order).
    await loadDesignFonts();
    // A tall phone surface, so the whole sheet stands on
    // screen at once (the sheet tests' habit).
    tester.view.physicalSize = const Size(1080, 2800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // The scratch folder for the fake service.
    final dir = Directory.systemTemp.createTempSync('wave85_sheet_');
    addTearDown(() => dir.deleteSync(recursive: true));

    // One spoken moment for the sheet to list.
    final moment = ClipMoment(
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
    final service = FakeDirectClipService(
      dir,
      analysis: DirectClipAnalysis(
        moments: [moment],
        speechFound: true,
        speechNote: null,
      ),
    );
    // A kit with all three wearable pieces, so the My
    // Brand row stands in the picker, picked.
    const kit = BrandKit(
      logoPath: '/brand/logo.png',
      accent: BrandColour(name: 'Cyan', argb: 0xFF00E5FF),
      musicPath: '/sfx/track.mp3',
      musicName: 'track.mp3',
    );

    // Open the sheet over a launcher button (the flow
    // tests' shape).
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Inter'),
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
                    introText: 'Make short clips from this video.',
                    service: service,
                    brandKit: kit,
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

    // Find the moments, so the sheet stands full: the
    // Style picker's four rows above the moment list.
    await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
    await tester.pumpAndSettle();
    for (final id in ['classic', 'punch', 'clean', 'brand']) {
      expect(
        find.byKey(ValueKey('direct-clips-style-$id')),
        findsOneWidget,
      );
    }
    expect(
      tester
          .widget<ListTile>(
            find.byKey(const ValueKey('direct-clips-style-brand')),
          )
          .selected,
      isTrue,
    );

    // Capture the whole surface to the review folder.
    final out = await captureShot(tester, 'wave-85-style-picker.png');
    expect(out.lengthSync(), greaterThan(10000));
  });

  testWidgets('a finished clip frame in the Punch style',
      (tester) async {
    // Real fonts first, so the title renderer's letters
    // draw as letters, not fallback blocks.
    await loadDesignFonts();
    const ffmpeg = '/usr/bin/ffmpeg';
    const ffprobe = '/usr/bin/ffprobe';
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to render with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // The render does REAL async work, so it runs inside
    // runAsync (the smoke tests' pattern). It returns the
    // finished clip's path and the frame's path.
    final framePath = await tester.runAsync(() async {
      // A scratch folder for the media and the clip.
      final dir = await Directory.systemTemp.createTemp('wave85_punch_');
      final sourcePath = '${dir.path}/source.mp4';

      // The source (the smoke test's shape): 20 seconds,
      // 640x360 — dark purple, then bright green — with a
      // quiet tone and a loud burst over seconds 6–10.
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=0x201030:size=640x360:duration=10:rate=24',
        '-f', 'lavfi', '-i',
        'color=c=0x00C000:size=640x360:duration=10:rate=24',
        '-f', 'lavfi', '-i',
        'aevalsrc=0.04*sin(2*PI*200*t)'
            '+if(between(t\\,6\\,10)\\,0.85*sin(2*PI*880*t)\\,0)'
            ':s=44100:d=20',
        '-filter_complex', '[0:v][1:v]concat=n=2:v=1:a=0[v]',
        '-map', '[v]', '-map', '2:a',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac',
        sourcePath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'source generation failed: ${gen.stderr}');
      const sourceDuration = Duration(seconds: 20);

      // Canned heard words over the burst (seconds 5–11,
      // one word a second).
      final heardSegment = RecognizedSegment(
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
      );
      // The service over the REAL seams (recogniser and
      // face reader faked — this machine has no speech
      // engine or ML Kit).
      final runner = createDefaultRunner();
      final service = AppDirectClipService(
        runner: runner,
        probe: createDefaultProbe(),
        momentFinder: createDefaultMomentFinder(),
        recognizer: FakeCaptionRecognizer(segments: [heardSegment]),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        filesDirPath: () async => dir.path,
      );
      final spoken = await service.analyse(
        sourcePath: sourcePath,
        duration: sourceDuration,
        language: CaptionLanguage.english,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      final moment = spoken.moments.first;

      // The render, wearing Punch: pink accent, the title
      // standing for its first five seconds.
      final made = await service.render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: sourceDuration,
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.punch,
      );

      // One frame out of the finished clip at t=1s: the
      // Punch title stands over the moment's own start.
      final out = File(
        '${Directory.current.path}/../ui-shots/wave-85-punch-frame.png',
      );
      out.parent.createSync(recursive: true);
      final grab = await Process.run(ffmpeg, [
        '-y',
        '-ss', '1',
        '-i', made.filePath,
        '-frames:v', '1',
        out.path,
      ]);
      expect(grab.exitCode, 0,
          reason: 'frame grab failed: ${grab.stderr}');
      return out.path;
    });

    // The frame really landed, a real picture's size.
    expect(framePath, isNotNull);
    expect(File(framePath!).lengthSync(), greaterThan(10000));
  });
}
