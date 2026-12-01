// my_stickers_export_test.dart — the photo sticker at export
// time (wave 39): the renderer resizes the user's photo into
// the sticker PNG at the emoji sticker's own measure with the
// photo's aspect kept, the export overlays that PNG through
// the very input an emoji sticker uses, and a sticker photo
// that has left the phone never fails the export — the video
// is made WITHOUT the sticker and the result line names the
// gap in the model's exact words.
//
// The export flows run through FakeFfmpegRunner and a mocked
// "editor/media" channel (the export shelf test's pattern);
// the renderer test draws a real source photo with dart:ui so
// its size is known to the pixel.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/title_png.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The channel the export flow talks to (name matches
// media_saver.dart and MainActivity.kt).
const MethodChannel _channel = MethodChannel('editor/media');

// Builds an editor state holding one 10-second clip — the file
// does not need to exist: the fake runner never reads it and
// the preview player fails quietly (the shelf test's seeding).
EditorState seededState() {
  final state = EditorState();
  final clip = state.makeClip(
    sourcePath: '/tmp/my_sticker_clip.mp4',
    fileName: 'my_sticker_clip.mp4',
    sourceDuration: const Duration(seconds: 10),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  state.addClips([clip]);
  return state;
}

// Draws a solid [w]x[h] PNG photo into [dir] and returns its
// path — a source photo whose size is known to the pixel.
Future<String> makePhoto(Directory dir, int w, int h) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(
    recorder,
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
  );
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = const Color(0xFFFF0000),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(w, h);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  final path = '${dir.path}/photo_${w}x$h.png';
  await File(path).writeAsBytes(bytes!.buffer.asUint8List());
  return path;
}

// Decodes the PNG at [path] and returns its (width, height).
Future<(int, int)> pngSize(String path) async {
  final bytes = await File(path).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final size = (frame.image.width, frame.image.height);
  frame.image.dispose();
  codec.dispose();
  return size;
}

void main() {
  // A test binding is required to talk to the mock binary messenger.
  TestWidgetsFlutterBinding.ensureInitialized();

  // Where mock handlers are registered (and cleared after each test).
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    // Remove the mock so no handler leaks into the next test.
    messenger.setMockMethodCallHandler(_channel, null);
  });

  // Installs the mock Android side: every save succeeds.
  // Every call is recorded in the returned list.
  List<MethodCall> mockMediaSide() {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      if (call.method == 'saveToGallery') {
        return 'Movies/Editor/${call.arguments['name']}';
      }
      return null;
    });
    return calls;
  }

  // Pumps the editor with [state] and runs the main export,
  // polling in real async (the shelf test's pattern) until the
  // result line naming [waitText] stands in the Export panel.
  Future<FakeFfmpegRunner> pumpAndExport(
    WidgetTester tester,
    EditorState state,
    String waitText,
  ) async {
    final runner = FakeFfmpegRunner();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          runner: runner,
          thumbnailService: FakeThumbnailService(),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(
        find.byKey(const ValueKey<String>('header-export')),
      );
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.textContaining(waitText).evaluate().isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pump();
    return runner;
  }

  testWidgets('renderImageSticker sizes like the emoji sticker '
      'and keeps the photo aspect', (tester) async {
    final result = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_imgstk_');
      // A wide photo: 40x20 (2:1).
      final source = await makePhoto(dir, 40, 20);
      // Medium at a 1000-wide export: the emoji measure is
      // 1000 * 0.065 * 2 = 130 wide; the aspect gives 65 high.
      final out = await TitlePngRenderer().renderImageSticker(
        imagePath: source,
        size: TitleSize.medium,
        exportWidth: 1000,
        outputPath: '${dir.path}/sticker.png',
      );
      final size = await pngSize(out);
      // At scale 2 (a motion moment) both measures double.
      final out2 = await TitlePngRenderer().renderImageSticker(
        imagePath: source,
        size: TitleSize.medium,
        exportWidth: 1000,
        outputPath: '${dir.path}/sticker2.png',
        scale: 2,
      );
      final size2 = await pngSize(out2);
      return (dir.path, size, size2);
    });
    final (dirPath, size, size2) = result!;
    addTearDown(() {
      final dir = Directory(dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    expect(size, (130, 65), reason: 'width is the emoji measure, '
        'height follows the 2:1 aspect');
    expect(size2, (260, 130));
  });

  testWidgets('export with a photo sticker overlays its PNG and '
      'says nothing extra', (tester) async {
    mockMediaSide();
    // A real sticker photo on disk, made before the pump.
    late String photoPath;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('editor_imgstk_');
      photoPath = await makePhoto(dir, 40, 20);
    });
    final state = seededState();
    state.setSticker(StickerSettings(imagePath: photoPath));
    final runner = await pumpAndExport(
      tester,
      state,
      'Saved to your Gallery',
    );

    // The export ran once, and its arguments carry the drawn
    // sticker PNG as an input — the very file name the emoji
    // sticker's PNG has always used.
    expect(runner.calls, hasLength(1));
    final args = runner.calls.single;
    expect(
      args.where((a) => a.endsWith('editor_sticker.png')),
      hasLength(1),
    );
    // The plain success wording, with NO sticker gap line.
    expect(
      find.textContaining(RegExp(
          r'^Saved as Editor_.+\.mp4 — look in the album '
          r'Movies/Editor$')),
      findsOneWidget,
    );
    expect(find.textContaining('sticker photo could not be found'),
        findsNothing);
  });

  testWidgets('export with a GONE photo sticker: video still '
      'made, no sticker input, gap named', (tester) async {
    final calls = mockMediaSide();
    final state = seededState();
    // The sticker photo is not on this phone at all.
    state.setSticker(
      const StickerSettings(imagePath: '/stickers/gone_photo.png'),
    );
    final runner = await pumpAndExport(
      tester,
      state,
      'sticker photo could not be found',
    );

    // The render still ran and the video still reached the
    // Gallery — a missing sticker never fails an export.
    expect(runner.calls, hasLength(1));
    expect(
      calls.where((c) => c.method == 'saveToGallery'),
      hasLength(1),
    );
    // No sticker PNG was fed to the command at all.
    final args = runner.calls.single;
    expect(
      args.where((a) => a.endsWith('editor_sticker.png')),
      isEmpty,
    );
    // The result line names the gap in the exact words, under
    // the saved line.
    expect(
      find.textContaining(RegExp(
          r'^Saved as Editor_.+\.mp4 — look in the album '
          r'Movies/Editor\n'
          r'The sticker photo could not be found, so the video '
          r'was made without it\.$')),
      findsOneWidget,
    );
  });

  testWidgets('export with an emoji sticker is unchanged '
      '(byte-shape pin)', (tester) async {
    mockMediaSide();
    final state = seededState();
    state.setSticker(const StickerSettings(emoji: '🔥'));
    final runner = await pumpAndExport(
      tester,
      state,
      'Saved to your Gallery',
    );

    // The emoji's PNG input, exactly as before wave 39, and the
    // plain success wording with no gap line.
    expect(runner.calls, hasLength(1));
    expect(
      runner.calls.single
          .where((a) => a.endsWith('editor_sticker.png')),
      hasLength(1),
    );
    expect(
      find.textContaining(RegExp(
          r'^Saved as Editor_.+\.mp4 — look in the album '
          r'Movies/Editor$')),
      findsOneWidget,
    );
  });
}
