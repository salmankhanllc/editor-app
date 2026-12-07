// wave87_cover_test.dart — WAVE 87's Cover Maker:
// the frame choices and the title/accent defaulting
// rules as pure facts; the compose through the real
// title renderer (the saved PNG is 1080x1920, the
// title stands on it, the accent bar wears the accent,
// the kit's logo stands in its corner when a kit has
// one); the save/share wiring through the saver's
// channel; and the editor screen over the fake
// service — its field starts with the handed-in title,
// its choices and Save reach the service.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/cover_service.dart';
import 'package:editor/engine/title_png.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/logo_settings.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:editor/storage/media_saver.dart';
import 'package:editor/ui/cover_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Draws a solid-colour PNG of [width]x[height] to
// [path] with dart:ui alone (the frame and logo
// fixtures — the codec reads a PNG wherever a grabbed
// frame would stand).
Future<void> writePng(
  String path,
  int width,
  int height,
  Color color,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(
    recorder,
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
  );
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = color,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await File(path).writeAsBytes(bytes!.buffer.asUint8List());
  image.dispose();
  picture.dispose();
}

// Decodes [path] to raw RGBA (with the image itself).
Future<(ui.Image, ByteData)> decode(String path) async {
  final bytes = await File(path).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final raw = await frame.image.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  );
  expect(raw, isNotNull);
  return (frame.image, raw!);
}

// How many pixels in the rectangle are close to
// [color] (each channel within [tolerance]).
int countNear(
  ByteData raw,
  int width,
  Color color, {
  required int x0,
  required int x1,
  required int y0,
  required int y1,
  int tolerance = 24,
}) {
  final r = (color.r * 255).round();
  final g = (color.g * 255).round();
  final b = (color.b * 255).round();
  var count = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final at = (y * width + x) * 4;
      if ((raw.getUint8(at) - r).abs() <= tolerance &&
          (raw.getUint8(at + 1) - g).abs() <= tolerance &&
          (raw.getUint8(at + 2) - b).abs() <= tolerance) {
        count++;
      }
    }
  }
  return count;
}

void main() {
  // The drawing needs the engine binding (the
  // renderer's rasteriser is dart:ui).
  TestWidgetsFlutterBinding.ensureInitialized();

  // The bundled Montserrat Black, registered with the
  // test engine (the brand smoke test's pattern): the
  // cover's title is drawn in it.
  setUpAll(() async {
    final montserrat = FontLoader('Montserrat');
    montserrat.addFont(
      rootBundle.load('assets/fonts/Montserrat-Black.ttf'),
    );
    await montserrat.load();
  });

  // The scratch folder every fixture writes into.
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wave87_cover_');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  group('the small rules', () {
    test('frame choices spread across the video', () {
      final choices = coverFrameChoices(const Duration(seconds: 100));
      expect(choices, [
        const Duration(seconds: 10),
        const Duration(seconds: 35),
        const Duration(seconds: 60),
        const Duration(seconds: 85),
      ]);
    });

    test('frame choices collapse honestly on a short video', () {
      // Two seconds: the fractions land at 0.2 / 0.7 /
      // 1.2 / 1.7 — four distinct positions still.
      final choices = coverFrameChoices(const Duration(seconds: 2));
      expect(choices.length, 4);
      expect(choices.first, const Duration(milliseconds: 200));
      // None past the safe end (the last 120 ms are
      // never offered — a grab there can find no frame).
      expect(
        choices.last,
        lessThanOrEqualTo(const Duration(milliseconds: 1880)),
      );
      // No length at all: only the start.
      expect(coverFrameChoices(Duration.zero), [Duration.zero]);
    });

    test('the title defaults to the moment\u2019s, then the video\u2019s',
        () {
      expect(
        coverDefaultTitle(
          momentTitle: 'the moment speaks',
          videoTitle: 'The Video Title',
        ),
        'the moment speaks',
      );
      expect(
        coverDefaultTitle(momentTitle: '', videoTitle: 'The Video Title'),
        'The Video Title',
      );
      expect(
        coverDefaultTitle(momentTitle: '   ', videoTitle: 'The Video Title'),
        'The Video Title',
      );
    });

    test('the accent is the kit\u2019s over the style\u2019s over yellow',
        () {
      const kit = BrandKit(
        accent: BrandColour(name: 'Mine', argb: 0xFF123456),
      );
      expect(coverAccentArgb(brandKit: kit, style: ClipStyle.cinema),
          0xFF123456);
      expect(coverAccentArgb(style: ClipStyle.cinema), 0xFFFFC24B);
      expect(coverAccentArgb(style: ClipStyle.classic), clipperAccentArgb);
      expect(coverAccentArgb(), clipperAccentArgb);
    });

    test('the cover name carries its word and the PNG ending', () {
      final name = coverDisplayName(DateTime(2026, 12, 6, 12, 30, 5));
      expect(name, 'Editor_Cover_20261206_123005.png');
    });
  });

  group('the compose', () {
    // The service over a fake grabber that hands back
    // the dark frame fixture, the real renderer, and
    // the real saver (its channel is mocked in the
    // wiring group, not here).
    Future<AppCoverService> serviceFor(String framePath) async {
      return AppCoverService(
        grabFrame: ({
          required String videoPath,
          required Duration at,
          int? maxLongSide,
        }) async =>
            framePath,
        saver: MediaSaver(),
        filesDirPath: () async => dir.path,
      );
    }

    test('the saved PNG is 1080x1920 with the title and accent on it',
        () async {
      // A dark frame: the white title and the gold bar
      // must stand out from it by their own pixels.
      final framePath = '${dir.path}/frame.png';
      await writePng(framePath, 640, 360, const Color(0xFF101018));
      final service = await serviceFor(framePath);
      final coverPath = await service.composeCover(
        videoPath: '/video.mp4',
        at: const Duration(seconds: 5),
        title: 'The Big Moment',
        accentArgb: 0xFFFFC24B,
        brandKit: null,
      );
      final (image, raw) = await decode(coverPath);
      // The canvas, exactly.
      expect(image.width, 1080);
      expect(image.height, 1920);
      // The title's white letters stand in the block's
      // band (the block rests at the frame's foot:
      // roughly y 1300–1730 for a two-line title).
      final white = countNear(
        raw,
        1080,
        const Color(0xFFFFFFFF),
        x0: 100,
        x1: 980,
        y0: 1200,
        y1: 1750,
        tolerance: 30,
      );
      expect(white, greaterThan(2000),
          reason: 'the title\u2019s letters should stand in the band');
      // The gold bar stands above the title (a breath
      // over the block — the scan band runs from well
      // above the block to its top; only the bar in
      // this picture wears gold).
      final gold = countNear(
        raw,
        1080,
        const Color(0xFFFFC24B),
        x0: 400,
        x1: 680,
        y0: 1000,
        y1: 1700,
        tolerance: 30,
      );
      expect(gold, greaterThan(500),
          reason: 'the accent bar should stand above the title');
    });

    test('the kit\u2019s logo stands in its corner when the kit has one',
        () async {
      final framePath = '${dir.path}/frame.png';
      await writePng(framePath, 640, 360, const Color(0xFF101018));
      // The kit's logo: a solid red square.
      final logoPath = '${dir.path}/logo.png';
      await writePng(logoPath, 100, 100, const Color(0xFFFF0000));
      final service = await serviceFor(framePath);
      final coverPath = await service.composeCover(
        videoPath: '/video.mp4',
        at: const Duration(seconds: 5),
        title: 'The Big Moment',
        accentArgb: 0xFFFFC24B,
        brandKit: BrandKit(
          logoPath: logoPath,
          logoPosition: LogoPosition.topRight,
          logoSizePercent: 20,
          logoOpacity: 100,
        ),
      );
      final (_, raw) = await decode(coverPath);
      // The top-right corner: the logo's red stands
      // there (20% of 1080 = 216 px wide, inside the
      // margin — scan the corner's heart).
      final red = countNear(
        raw,
        1080,
        const Color(0xFFFF0000),
        x0: 830,
        x1: 1020,
        y0: 55,
        y1: 240,
        tolerance: 30,
      );
      expect(red, greaterThan(5000),
          reason: 'the kit logo should stand in the top-right corner');
      // And NOT in the opposite corner.
      final redLeft = countNear(
        raw,
        1080,
        const Color(0xFFFF0000),
        x0: 55,
        x1: 240,
        y0: 55,
        y1: 240,
        tolerance: 30,
      );
      expect(redLeft, 0);
    });

    test('a kit whose logo file has vanished still composes', () async {
      final framePath = '${dir.path}/frame.png';
      await writePng(framePath, 640, 360, const Color(0xFF101018));
      final service = await serviceFor(framePath);
      final coverPath = await service.composeCover(
        videoPath: '/video.mp4',
        at: const Duration(seconds: 5),
        title: 'The Big Moment',
        accentArgb: 0xFFFFC24B,
        brandKit: const BrandKit(logoPath: '/gone/logo.png'),
      );
      final (image, _) = await decode(coverPath);
      expect(image.width, 1080);
      expect(image.height, 1920);
    });
  });

  group('the save and share wiring', () {
    // The saver's channel, mocked: every call recorded,
    // the image save answering a Gallery location.
    final calls = <MethodCall>[];
    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('editor/media'),
        (call) async {
          calls.add(call);
          if (call.method == 'saveImageToGallery') {
            return 'Pictures/Editor/${(call.arguments as Map)['name']}';
          }
          return null;
        },
      );
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('editor/media'),
        null,
      );
    });

    test('saveCover goes through the image route under a cover name',
        () async {
      final service = AppCoverService(
        grabFrame: ({
          required String videoPath,
          required Duration at,
          int? maxLongSide,
        }) async =>
            '',
        saver: MediaSaver(),
        filesDirPath: () async => dir.path,
      );
      final location = await service.saveCover('/covers/cover_1.png');
      expect(location, startsWith('Pictures/Editor/Editor_Cover_'));
      expect(location, endsWith('.png'));
      final save = calls.singleWhere((c) => c.method == 'saveImageToGallery');
      expect((save.arguments as Map)['path'], '/covers/cover_1.png');
    });

    test('shareCover opens the image share', () async {
      final service = AppCoverService(
        grabFrame: ({
          required String videoPath,
          required Duration at,
          int? maxLongSide,
        }) async =>
            '',
        saver: MediaSaver(),
        filesDirPath: () async => dir.path,
      );
      await service.shareCover('/covers/cover_1.png');
      final share = calls.singleWhere((c) => c.method == 'shareImage');
      expect((share.arguments as Map)['path'], '/covers/cover_1.png');
    });
  });

  group('the editor screen', () {
    // Opens the editor over a launcher button, with
    // the fake service.
    Future<FakeCoverService> openEditor(
      WidgetTester tester, {
      String defaultTitle = 'The Video Title',
    }) async {
      final service = FakeCoverService(dir);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: CoverEditor(
            videoPath: '/video.mp4',
            videoDuration: const Duration(seconds: 100),
            defaultTitle: defaultTitle,
            accentArgb: 0xFFFFC24B,
            coverService: service,
          ),
        ),
      );
      // The opening compose and the choice grabs are
      // real file work: step out and let them land.
      await tester.runAsync(() async {
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (service.composeAsks.isNotEmpty &&
              service.grabAsks.length >= 4) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('opens composed, the field holding the default title',
        (tester) async {
      final service = await openEditor(tester);
      // The field starts with the handed-in title.
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('cover-title-field')),
      );
      expect(field.controller?.text, 'The Video Title');
      // The opening compose was asked for the first
      // choice's second, with the default title.
      expect(service.composeAsks, hasLength(1));
      expect(service.composeAsks.single.$2, const Duration(seconds: 10));
      expect(service.composeAsks.single.$3, 'The Video Title');
      // Four choice grabs were asked, small.
      expect(service.grabAsks.length, 4);
      expect(service.grabAsks.first.$3, 360);
      // The preview stands.
      expect(find.byKey(const ValueKey('cover-preview')), findsOneWidget);
    });

    testWidgets('a choice tap recomposes at that second', (tester) async {
      final service = await openEditor(tester);
      await tester.tap(find.byKey(const ValueKey('cover-choice-2')));
      // The recompose is real file work: poll inside
      // runAsync until the ask has landed AND the
      // composing spinner has cleared (the compose
      // completed) — pumpAndSettle would time out on
      // the spinner's perpetual frames.
      await tester.runAsync(() async {
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (service.composeAsks.length >= 2 &&
              find
                  .byType(CircularProgressIndicator)
                  .evaluate()
                  .isEmpty) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pump();
      // The third choice of a 100 s video: 60 s.
      expect(service.composeAsks.last.$2, const Duration(seconds: 60));
    });

    testWidgets('Save reaches the service and prints its location',
        (tester) async {
      final service = await openEditor(tester);
      await tester.tap(find.byKey(const ValueKey('cover-save')));
      await tester.pumpAndSettle();
      expect(service.saveAsks, hasLength(1));
      expect(
        find.textContaining('Saved to your Gallery'),
        findsOneWidget,
      );
    });

    testWidgets('Share reaches the service', (tester) async {
      final service = await openEditor(tester);
      await tester.tap(find.byKey(const ValueKey('cover-share')));
      await tester.pumpAndSettle();
      expect(service.shareAsks, hasLength(1));
    });
  });
}
