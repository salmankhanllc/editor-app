// wave91_shots_test.dart — WAVE 91's screenshots,
// taken from the real app and a real render (never
// goldens):
//   - wave-91-sheet.png: the Make Clips sheet with
//     the Layout choice standing (Follow face
//     picked, its honest line under it) and a Find
//     a Topic search's match standing under it;
//   - wave-91-follow-early.png /
//     wave-91-follow-late.png: frames from the
//     REAL follow render of the travelling-disc
//     fixture (see wave91_follow_proof_test.dart) —
//     the disc framed near the start of its
//     journey and near the end, the window having
//     travelled with it.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'wave91_follow_proof_test.dart' as proof;
import 'wave91_sheet_test.dart' as sheet;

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

  testWidgets('the sheet shot: layout choice + topic matches',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('wave91_shots_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final service = FakeDirectClipService(
      dir,
      analysis: sheet.analysisWith(),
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
    // Follow face picked, the analysis run, and a
    // topic searched: the shot stands on all three.
    await tester.tap(
      find.byKey(const ValueKey('direct-clips-layout-follow')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('direct-clips-find')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('direct-clips-topic-field')),
      'harbour',
    );
    await tester.tap(
      find.byKey(const ValueKey('direct-clips-topic-find')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('direct-clips-topic-match-0')),
      findsOneWidget,
    );
    await captureShot(tester, 'wave-91-sheet.png');
  });

  testWidgets('the follow frames: the disc framed early and late',
      (tester) async {
    if (!File(proof.ffmpeg).existsSync()) {
      // ignore: avoid_print
      print('SKIP frames: ffmpeg not found at /usr/bin.');
      return;
    }
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave91_frames_');
      final sourcePath = await proof.makeDiscSource(dir);
      final made = await proof.renderFollow(
        dir,
        sourcePath,
        proof.DiscFaceFinder(),
      );
      expect(made.followFramed, isTrue);
      // The two frames, straight off the finished
      // clip into ui-shots.
      final shotsDir = Directory('${Directory.current.path}/../ui-shots');
      for (final (t, name) in [
        (1.0, 'wave-91-follow-early.png'),
        (11.0, 'wave-91-follow-late.png'),
      ]) {
        final grab = await Process.run(proof.ffmpeg, [
          '-y',
          '-ss', '$t',
          '-i', made.filePath,
          '-frames:v', '1',
          '${shotsDir.path}/$name',
        ]);
        expect(grab.exitCode, 0, reason: 'grab failed: ${grab.stderr}');
      }
    });
  });
}
