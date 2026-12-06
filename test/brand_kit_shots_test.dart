// brand_kit_shots_test.dart — WAVE 84's review
// screenshot: the My Brand screen with a kit fully set
// up — colours on the shelf, Primary and Accent in
// their jobs, the logo standing with its live placing
// preview and controls, the default track named, a
// title style chosen — captured at a tall review size
// into ~/workspace/editor-app/ui-shots/
// wave-84-brand-kit.png for the owner's eye.
//
// The capture follows the feature shots' pattern: the
// real bundled fonts, the app surface rendered to a PNG
// that is written, never compared.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/models/logo_settings.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:editor/storage/my_sounds_store.dart';
import 'package:editor/ui/brand_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Loads the bundled Inter weights and the Material Icons
// font into the test engine, so the screenshot shows the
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

// Draws a small brand logo — a teal rounded square with
// a white play triangle — and writes it as a PNG the
// kit can point at (the review frame's own drawn-file
// pattern).
Future<File> drawLogoFile(Directory dir) async {
  // The drawing, recorded at 400x400.
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  // The tile: a teal rounded square.
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(20, 20, 360, 360),
      const Radius.circular(80),
    ),
    Paint()..color = const Color(0xFF0E7C86),
  );
  // The play triangle, centred.
  final play = Path()
    ..moveTo(160, 130)
    ..lineTo(290, 200)
    ..lineTo(160, 270)
    ..close();
  canvas.drawPath(play, Paint()..color = const Color(0xFFFFFFFF));
  final picture = recorder.endRecording();
  // Rasterise and write the PNG.
  final image = await picture.toImage(400, 400);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  final file = File('${dir.path}/logo.png');
  await file.writeAsBytes(bytes!.buffer.asUint8List());
  return file;
}

void main() {
  // The binding must exist before rootBundle and
  // FontLoader run (the shots tests' standing order).
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the My Brand screen, a kit fully set up',
      (tester) async {
    // Real fonts first (the captures' standing order).
    await loadDesignFonts();
    // A tall review surface (390x1750 logical at 2x), so
    // the whole set-up kit stands in one capture (the
    // ListView only builds what the surface reaches —
    // a shorter frame left the music section unbuilt).
    tester.view.physicalSize = const Size(780, 3500);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    // The scratch folder for the logo file.
    // The SYNC temp call: a widget-test body runs in
    // the fake-async zone, where a real IO await before
    // the first pump never lands.
    final dir = Directory.systemTemp.createTempSync(
      'brand_kit_shot_',
    );
    addTearDown(() => dir.deleteSync(recursive: true));
    final logoFile = await tester.runAsync(() => drawLogoFile(dir));
    // The drawn logo really landed (runAsync types its
    // result nullable; the callback always returns).
    final logo = logoFile!;

    // The kit, fully set up over an in-memory store.
    final kv = MemoryKeyValueStore();
    final store = BrandStore(kv);
    await store.save(BrandKit(
      colours: const [
        BrandColour(name: 'Sunset', argb: 0xFFEF6C00),
        BrandColour(name: 'Deep green', argb: 0xFF33691E),
      ],
      logoPath: logo.path,
      logoPosition: LogoPosition.topRight,
      logoSizePercent: 30,
      logoOpacity: 85,
      primary: const BrandColour(name: 'Deep green', argb: 0xFF33691E),
      accent: const BrandColour(name: 'Cyan', argb: 0xFF00E5FF),
      musicPath: '${dir.path}/morning.mp3',
      musicName: 'morning.mp3',
      titleStyleId: 'golden',
    ));

    // The screen over the fakes (the logo importer is
    // never asked — the kit already holds its logo; the
    // sounds shelf answers the music shelf's reads).
    await tester.pumpWidget(
      MaterialApp(
        // The app's own typeface: a bare MaterialApp
        // would fall back to the test engine's
        // block-glyph Roboto, and the capture would show
        // boxes instead of letters.
        theme: ThemeData(fontFamily: 'Inter'),
        home: BrandScreen(
          brandStore: store,
          logoStore: FakeLogoStore(),
          mySoundsStore: FakeMySoundsStore(
            dir,
            seed: [
              MySoundEntry(
                path: '${dir.path}/morning.mp3',
                name: 'morning.mp3',
                duration: const Duration(minutes: 2, seconds: 30),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The kit's pieces stand on the screen. (The music
    // section stands below the logo's — the list builds
    // as it scrolls, so scroll it into the built range
    // to check it, then scroll back to the top for the
    // capture.)
    expect(find.text('Brand colours'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('brand-logo-preview')),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(find.text('morning.mp3'), 200);
    await tester.pumpAndSettle();
    expect(find.text('morning.mp3'), findsOneWidget);
    // Back to the top for the capture.
    await tester.drag(
      find.byType(Scrollable).first,
      const Offset(0, 4000),
    );
    await tester.pumpAndSettle();
    // File pictures load on the real engine, outside
    // the fake zone's clock: pump in the real zone with
    // real pauses so the logo's picture lands and paints
    // before the capture (without this the logo tile and
    // the preview show the picture's empty box — proven
    // by the wave-84 probes).
    await tester.runAsync(() async {
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });

    // Capture the whole surface to the review folder.
    final element = find.byType(MaterialApp).evaluate().single;
    final out = File(
      '${Directory.current.path}/../ui-shots/wave-84-brand-kit.png',
    );
    await tester.runAsync(() async {
      final image = await captureImage(element);
      final bytes = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      out.parent.createSync(recursive: true);
      out.writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    // The capture really landed and is a real picture's
    // size (the shots tests' standing proof).
    expect(out.lengthSync(), greaterThan(10000));
  });
}
