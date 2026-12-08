// wave93_shots_test.dart — WAVE 93's screenshots:
//   - wave-93-templates.png: the Make Clips sheet
//     with the three Podcast Template cards
//     standing (real composed previews from the
//     real preview renderer), Studio picked;
//   - wave-93-studio.png: a frame from a REAL
//     Studio-bundle render — the title card
//     standing over the opening (the show's name
//     and channel in clean type).
// Real screens and a real render, never goldens.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'wave92_sheet_test.dart' as sheet92;
import 'wave92_shots_test.dart' as shots92;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await shots92.loadShotFont('Inter', 'assets/fonts/Inter-Regular.ttf');
    await shots92.loadShotFont('Inter', 'assets/fonts/Inter-Medium.ttf');
    await shots92.loadShotFont('Inter', 'assets/fonts/Inter-SemiBold.ttf');
    await shots92.loadShotFont('Inter', 'assets/fonts/Inter-Bold.ttf');
    await shots92.loadShotFont('Anton', 'assets/fonts/Anton-Regular.ttf');
    await shots92.loadShotFont(
      'Montserrat',
      'assets/fonts/Montserrat-Black.ttf',
    );
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  testWidgets('the template cards row, Studio picked', (tester) async {
    sheet92.tallView(tester);
    final dir = Directory.systemTemp.createTempSync('wave93_shots_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final service = FakeDirectClipService(
      dir,
      analysis: sheet92.sheetAnalysis(),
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
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The REAL preview renderer draws the cards in
    // the background: wait for all three previews
    // to land (their files exist and paint).
    await sheet92.settleWhen(
      tester,
      () =>
          tester
              .widgetList<Image>(
                find.descendant(
                  of: find.byKey(
                    const ValueKey('direct-clips-template-studio'),
                  ),
                  matching: find.byType(Image),
                ),
              )
              .isNotEmpty,
      'the template previews',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('direct-clips-template-studio')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Studio settings are on.'), findsOneWidget);
    await shots92.captureShot(tester, 'wave-93-templates.png');
  });

  testWidgets('the Studio frame: the title card standing', (tester) async {
    if (!File('/usr/bin/ffmpeg').existsSync()) return;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave93_frame_');
      final source = '${dir.path}/studio.mp4';
      final fixture = await Process.run('/usr/bin/ffmpeg', [
        '-y',
        '-f', 'lavfi', '-i', 'color=c=0x181820:s=1280x720:d=20:r=24',
        '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
        '-map', '0:v', '-map', '1:a', '-t', '20',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac',
        source,
      ]);
      if (fixture.exitCode != 0) {
        throw StateError('fixture: ${fixture.stderr}');
      }
      final words = [
        for (var i = 0; i < 20; i++)
          RecognizedWord(
            word: 'word$i',
            start: Duration(seconds: i),
            end: Duration(seconds: i + 1),
          ),
      ];
      final service = AppDirectClipService(
        runner: createDefaultRunner(),
        probe: createDefaultProbe(),
        momentFinder: createDefaultMomentFinder(),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(face: null),
        layoutService: FakeClipLayoutService(dir),
        filesDirPath: () async => dir.path,
      );
      final made = await service.render(
        sourcePath: source,
        sourceWidth: 1280,
        sourceHeight: 720,
        sourceDuration: const Duration(seconds: 20),
        moment: ClipMoment(
          start: Duration.zero,
          end: const Duration(seconds: 20),
          peakAt: const Duration(seconds: 10),
          peakDb: -10,
          louderDb: 20,
          score: 65,
          segments: [
            RecognizedSegment(
              text: words.map((w) => w.word).join(' '),
              start: Duration.zero,
              end: const Duration(seconds: 20),
              words: words,
            ),
          ],
          title: '',
        ),
        title: 'A harbour story',
        token: DirectClipToken(),
        onProgress: (_, _) {},
        // Studio's bundle, exactly as the template
        // names it.
        style: ClipStyle.showcase,
        sourceTitle: 'The Harbour Show',
        sourceAuthor: 'Harbour FM',
        layoutChoice: DirectClipLayoutChoice.fullFrame,
        factCard: true,
        captionSizeOverride: CaptionSize.large,
      );
      // The frame at t=1: the title card stands.
      final shotsDir = Directory('${Directory.current.path}/../ui-shots');
      final grab = await Process.run('/usr/bin/ffmpeg', [
        '-y',
        '-ss', '1',
        '-i', made.filePath,
        '-frames:v', '1',
        '${shotsDir.path}/wave-93-studio.png',
      ]);
      expect(grab.exitCode, 0, reason: 'grab failed: ${grab.stderr}');
    });
  });
}
