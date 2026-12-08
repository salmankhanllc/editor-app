// wave86_shots_test.dart — WAVE 86's review
// screenshots: the channel screen with its video
// list, the Make Clips Style picker with the two new
// rows (Showcase picked), two frames of a real
// Showcase render (the title card at t=1, the zoomed
// picture at t=9.5), and the Settings > Terms surface
// wearing the new PlayCut name — captured into
// ~/workspace/editor-app/ui-shots/wave-86-*.png for
// the owner's eye.
//
// The captures follow the standing pattern: the real
// bundled fonts loaded first, the app surface rendered
// to a PNG that is written, never compared. The
// Showcase frames are a real ffmpeg render (the smoke
// tests' pattern) of the white-box source, so the
// card's type is real Inter and the zoom's growth is
// visible against the card frame's own box.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/main.dart';
import 'package:editor/ui/settings_screen.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/channel_screen.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Loads the bundled Inter weights and the Material
// Icons font into the test engine, so the screenshots
// show the app's real type and glyphs (the ui shots'
// loader, shared with wave 85's).
Future<void> loadDesignFonts() async {
  final inter = FontLoader('Inter');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
  }
  await inter.load();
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

  testWidgets('the channel screen with its video list', (tester) async {
    await loadDesignFonts();
    // A phone surface at 2x.
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('wave86_chan_');
    addTearDown(() => dir.deleteSync(recursive: true));

    // The channel screen over the fake source: the
    // canned channel's three rows stand (two finished
    // videos ticked, the live one named).
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Inter'),
      home: ChannelScreen(
        channelUrl: 'https://www.youtube.com/@FakeChannel',
        source: FakeClipperSource(dir),
        directClipService: FakeDirectClipService(dir),
        directClipSessionStore: FakeDirectClipSessionStore(),
        embedded: true,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('First Fake Video'), findsOneWidget);
    expect(find.text('Download 2 selected'), findsOneWidget);

    final out = await captureShot(tester, 'wave-86-channel-screen.png');
    expect(out.lengthSync(), greaterThan(10000));
  });

  testWidgets('the Style picker with the new rows', (tester) async {
    await loadDesignFonts();
    // A tall phone surface, so the whole sheet stands
    // on screen at once (the sheet tests' habit).
    tester.view.physicalSize = const Size(1080, 2800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('wave86_sheet_');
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

    // Open the sheet over a launcher button (the flow
    // tests' shape) — no brand kit, so the picker is
    // the five built-ins alone.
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
                    videoName: 'Big Jets of the World',
                    sourcePath: '/video.mp4',
                    sourceDuration: const Duration(seconds: 3600),
                    sourceWidth: 1920,
                    sourceHeight: 1080,
                    introText: 'Make short clips from this video.',
                    service: service,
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
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // All five built-in rows stand; Showcase is the
    // picked one for the shot.
    for (final id in ['classic', 'punch', 'clean', 'showcase', 'impact']) {
      expect(
        find.byKey(ValueKey('direct-clips-style-$id')),
        findsOneWidget,
      );
    }
    await tester.tap(
      find.byKey(const ValueKey('direct-clips-style-showcase')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ListTile>(
            find.byKey(const ValueKey('direct-clips-style-showcase')),
          )
          .selected,
      isTrue,
    );

    final out = await captureShot(tester, 'wave-86-style-picker.png');
    expect(out.lengthSync(), greaterThan(10000));
  });

  testWidgets('two frames of a real Showcase render', (tester) async {
    await loadDesignFonts();
    const ffmpeg = '/usr/bin/ffmpeg';
    const ffprobe = '/usr/bin/ffprobe';
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to render with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // The render does REAL async work: it runs inside
    // runAsync (the smoke tests' pattern), and writes
    // both frames straight into the ui-shots folder.
    final written = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave86_shots_');
      final sourcePath = '${dir.path}/source.mp4';

      // The source: the smoke test's white-box ruler
      // (20 s, 640x360, the loud burst over 6–10).
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=black:size=640x360:duration=20:rate=24',
        '-f', 'lavfi', '-i',
        'aevalsrc=0.04*sin(2*PI*200*t)'
            '+if(between(t\\,6\\,10)\\,0.85*sin(2*PI*880*t)\\,0)'
            ':s=44100:d=20',
        '-vf', 'drawbox=x=(iw-160)/2:y=(ih-160)/2:w=160:h=160'
            ':color=white:t=fill',
        '-map', '0:v', '-map', '1:a',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac',
        sourcePath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'source generation failed: ${gen.stderr}');

      // The moment: seconds 4–14, peak at 9, with
      // heard words across the burst.
      final moment = ClipMoment(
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

      // The service over the REAL seams.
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
        style: ClipStyle.showcase,
        sourceTitle: 'Big Jets of the World',
        sourceAuthor: 'Aircraft Weekly',
      );

      // The two frames: the card at t=1, the zoomed
      // picture at t=9.5 (compare the box's width).
      final shotsDir = Directory('${Directory.current.path}/../ui-shots');
      shotsDir.createSync(recursive: true);
      for (final (at, name) in [
        ('1', 'wave-86-showcase-card.png'),
        ('9.5', 'wave-86-showcase-zoom.png'),
      ]) {
        final grab = await Process.run(ffmpeg, [
          '-y',
          '-ss', at,
          '-i', made.filePath,
          '-frames:v', '1',
          '${shotsDir.path}/$name',
        ]);
        expect(grab.exitCode, 0,
            reason: 'frame grab failed: ${grab.stderr}');
      }
      return [
        File('${shotsDir.path}/wave-86-showcase-card.png'),
        File('${shotsDir.path}/wave-86-showcase-zoom.png'),
      ];
    }))!;

    // Both frames really landed, real pictures' sizes.
    for (final file in written) {
      expect(file.lengthSync(), greaterThan(10000), reason: file.path);
    }
  });

  testWidgets('the PlayCut name on the Terms surface', (tester) async {
    await loadDesignFonts();
    // A phone surface at 2x.
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('wave86_name_');
    addTearDown(() => dir.deleteSync(recursive: true));

    // The real app over the fakes.
    await tester.pumpWidget(EditorApp(
      keyValueStore: MemoryKeyValueStore(),
      clipperSource: FakeClipperSource(dir),
      directClipService: FakeDirectClipService(dir),
    ));
    await tester.pumpAndSettle();

    // The app itself carries the new name.
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'PlayCut');

    // Into Settings, down to About & legal, through
    // Terms and Policies to the Terms — its first
    // paragraph names the app.
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Terms and Policies'),
      200,
      scrollable: find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      ),
    );
    // Fully in view before the tap: the page grew
    // (the wave 92 AI section), and a half-shown row
    // at the edge does not take the tap.
    await tester.ensureVisible(find.text('Terms and Policies'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terms and Policies'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terms of Service'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('PlayCut is a video clipping app'),
      findsOneWidget,
    );

    final out = await captureShot(tester, 'wave-86-playcut-name.png');
    expect(out.lengthSync(), greaterThan(10000));
  });
}
