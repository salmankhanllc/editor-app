// post_generator_flow_test.dart — WAVE 74: the Post
// Generator's entry point, end to end: a finished export
// in the Export panel grows the Post Generator button
// beside Share / Post to TikTok; tapping it opens the
// sheet on the project's own material (its title text,
// its caption lines as the transcript, its first frame);
// and Save inside the sheet lands the card in the
// Pictures/Editor album through the real media channel
// shape (mocked at the platform edge, like every flow
// test here).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/models/captions.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/app_theme.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  // The scratch folder for the drawn frame.
  late Directory dir;

  // The drawn frame the fakes serve (thumbnails + renders).
  late File frameFile;

  // The media channel's record: (method, name) per call.
  final mediaCalls = <(String, String?)>[];

  // Draws one small colourful frame PNG into [dir].
  Future<File> drawFrame() async {
    // The offscreen canvas the frame is drawn on.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 64, 36));
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 64, 36),
      Paint()..color = const Color(0xFF0E7C86),
    );
    // Finish and rasterise.
    final picture = recorder.endRecording();
    final image = await picture.toImage(64, 36);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    // The PNG file the fakes serve.
    final file = File('${dir.path}/frame.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    return file;
  }

  setUpAll(() async {
    // The scratch folder, removed when the file is done.
    dir = await Directory.systemTemp.createTemp('post_flow_');
    addTearDown(() => dir.deleteSync(recursive: true));
    frameFile = await drawFrame();
  });

  setUp(() {
    // The Gallery channel, mocked: saves land with
    // plausible locations, the name probe answers "not
    // there", and every call is recorded.
    mediaCalls.clear();
    const channel = MethodChannel('editor/media');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      // The call's name argument, when it carries one.
      final args = call.arguments as Map?;
      final name = args?['name'] as String?;
      mediaCalls.add((call.method, name));
      switch (call.method) {
        case 'saveToGallery':
          return 'Movies/Editor/$name';
        case 'saveImageToGallery':
          return 'Pictures/Editor/$name';
        case 'galleryNameExists':
          return false;
        default:
          return null;
      }
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(channel, null),
    );
  });

  testWidgets('export → Post Generator → sheet on the project\u2019s own '
      'material → Save lands the card in Pictures', (tester) async {
    // The review-sized surface, like the captures use.
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // A one-clip project with a title and captions on:
    // the material the pack must be built from.
    final state = EditorState();
    state.addClips([
      state.makeClip(
        sourcePath: '/media/clip.mp4',
        fileName: 'clip.mp4',
        sourceDuration: const Duration(seconds: 10),
        sourceWidth: 1280,
        sourceHeight: 720,
      ),
    ]);
    state.setTitle(
      const TitleSettings(text: 'Every US Aircraft Used In WWII'),
    );
    state.setCaptions(
      const CaptionSettings(
        enabled: true,
        lines: [
          CaptionLine(
            startSeconds: 0,
            endSeconds: 4,
            text: 'The P51 Mustang changed the air war over Europe',
          ),
          CaptionLine(
            startSeconds: 4,
            endSeconds: 9,
            text: 'Its Merlin engine gave it the range to escort bombers',
          ),
        ],
      ),
    );

    // The editor the way the shell pushes it, with the
    // wave-74 seam faked and every file present.
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            runner: FakeFfmpegRunner(),
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService: FakeFilterPreviewService(frameFile),
            postImageRenderer: FakePostImageRenderer(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    // Bounded pumps: the preview spinner never settles.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // Before any export, the button is NOT there: it is a
    // finished export's companion, not a panel fixture.
    expect(
      find.byKey(const ValueKey<String>('post-generator-open')),
      findsNothing,
    );

    // Run the export from the header pill.
    await tester.tap(
      find.byKey(const ValueKey<String>('header-export')),
    );
    // The Post Generator button arrives with the export.
    await pumpUntil(
      tester,
      () => tester.any(
        find.byKey(const ValueKey<String>('post-generator-open')),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('post-to-tiktok')),
      findsOneWidget,
    );

    // Open the sheet: scroll the button in and tap it.
    final openButton =
        find.byKey(const ValueKey<String>('post-generator-open'));
    await tester.scrollUntilVisible(
      openButton,
      120,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey<String>('export-panel-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(openButton);
    await tester.pump();
    await tester.tap(openButton);
    // The sheet's open gathers the frame first (an async
    // ask), so poll for the sheet itself.
    await pumpUntil(
      tester,
      () => tester.any(
        find.byKey(const ValueKey<String>('post-generator-sheet')),
      ),
    );

    // The sheet stands on the project's own material: the
    // title field holds the project's title text…
    final titleField = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('post-gen-title')),
    );
    expect(
      titleField.controller!.text,
      'Every US Aircraft Used In WWII',
    );
    // …and the YouTube words quote the captions (the
    // transcript reached the pack).
    final textField = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('post-gen-text')),
    );
    expect(
      textField.controller!.text,
      contains('The P51 Mustang changed the air war over Europe'),
    );
    expect(
      textField.controller!.text,
      contains('Merlin engine'),
    );
    // The honesty line names the captions.
    expect(
      find.textContaining('come from your title and this video'),
      findsOneWidget,
    );

    // Save the card from inside the sheet: the media
    // channel's image save carries a .png post name, and
    // the sheet stands the Pictures location.
    final save = find.byKey(const ValueKey<String>('post-gen-save'));
    // Let the sheet's entrance finish (it slides up: a tap
    // during the slide lands where the button was, not
    // where it is), then scroll the button in within the
    // sheet's own scroll view and tap it.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.scrollUntilVisible(
      save,
      100,
      scrollable: find
          .descendant(
            of: find.byKey(
              const ValueKey<String>('post-generator-sheet'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(save);
    await tester.pump();
    await tester.tap(save);
    await pumpUntil(
      tester,
      () => mediaCalls.any((c) => c.$1 == 'saveImageToGallery'),
    );
    // The saved name is a post PNG name.
    final saveCall =
        mediaCalls.firstWhere((c) => c.$1 == 'saveImageToGallery');
    expect(saveCall.$2, startsWith('Editor_Post_'));
    expect(saveCall.$2, endsWith('.png'));
    // And the sheet stands where the card landed.
    await pumpUntil(
      tester,
      () => tester.any(find.textContaining('Saved to Pictures/Editor/')),
    );
    expect(
      find.textContaining('Saved to Pictures/Editor/Editor_Post_'),
      findsOneWidget,
    );
  });
}

// Polls in real time until [condition] holds (the flow
// runs on real futures — the feature shots' pattern).
// The conditions ask tester.any() rather than a found()
// helper over Finder.evaluate(): with this file's import
// set, the analyser mis-resolves evaluate() on a Finder
// in this file (a quirk of this SDK build, found while
// writing the wave) — tester.any is the same question
// asked through the tester's own API.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int tries = 160,
}) async {
  await tester.runAsync(() async {
    for (var i = 0; i < tries; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });
  await tester.pump();
}
