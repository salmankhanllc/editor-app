// brand_panels_test.dart — the My Brand kit surfacing INSIDE
// the editors' pickers (wave 20): the video Text panel's brand
// chips lead the colour row and paint the title; the "Save this
// colour to My Brand" action grows the kit from the work; the
// Sticker panel's My logo section (present only with a kit
// logo) turns the project's logo placement on and shapes it;
// the photo Text panel's chips paint the photo's title (proven
// through the remembered save); and the photo Size panel's
// brand background swatch chooses the pad colour.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/background_settings.dart';
import 'package:editor/models/logo_settings.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:editor/storage/photo_store.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// The kit colour these tests seed: a sunset orange no built-in
// wears, so its chip can never be confused with a built-in.
const sunset = BrandColour(name: 'Sunset', argb: 0xFFEF6C00);

// Builds an editor state holding one 10-second clip (the widget
// tests' seeded state, copied: panels need a selected clip).
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts.
  final clip = state.makeClip(
    sourcePath: '/tmp/test_clip.mp4',
    fileName: 'test_clip.mp4',
    sourceDuration: const Duration(seconds: 10),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // Put it on the timeline (this also selects it).
  state.addClips([clip]);
  return state;
}

// The Scrollable inside the video tool line (the widget tests'
// helper, copied: taps are aimed inside the line to stay
// unambiguous).
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// One tool's label inside the video tool line.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// Pumps a fixed stretch of frames (500ms of fake time) instead
// of pumpAndSettle: the video editor's preview spinner (the fake
// clip never becomes a ready player) schedules frames forever,
// so "settle" never comes on that screen — the existing panel
// tests' bounded pump, copied (see my_looks_test.dart).
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// Opens a video tool from the tool line.
Future<void> openTool(WidgetTester tester, String label) async {
  await tester.scrollUntilVisible(
    toolLabel(label),
    120,
    scrollable: toolLineScrollable(),
  );
  await tester.ensureVisible(toolLabel(label));
  await tester.pump();
  await tester.tap(toolLabel(label));
  await pumpFrames(tester);
}

// Scrolls inside a capped panel until [finder] is on screen and
// ready to tap (the brand screen tests' lesson: scrollUntilVisible
// alone can stop a hair short of tappable).
Future<void> revealInPanel(
  WidgetTester tester,
  Finder finder,
  String panelKey,
) async {
  // The panel's own scroll view.
  final scrollable = find
      .descendant(
        of: find.byKey(ValueKey<String>(panelKey)),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
  await tester.ensureVisible(finder);
  await pumpFrames(tester);
}

void main() {
  testWidgets('video Text panel: brand chips paint the title, '
      'a built-in pick clears them', (tester) async {
    // A kit with the sunset colour saved.
    final kv = MemoryKeyValueStore();
    await BrandStore(kv).save(const BrandKit(colours: [sunset]));
    // The editor over that store, with its seeded state.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: kv,
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
        ),
      ),
    );
    await pumpFrames(tester);
    await openTool(tester, 'Text');

    // The chip is there, first in the colour row.
    final chip = find.byKey(ValueKey<String>('brand-chip-${sunset.argb}'));
    await revealInPanel(tester, chip, 'text-panel-scroll');
    expect(chip, findsOneWidget);
    // Tapping it paints the title with the brand colour.
    await tester.tap(chip);
    await pumpFrames(tester);
    expect(state.project.title.customArgb, sunset.argb);
    // While a brand colour is on, the save action steps aside.
    expect(
      find.byKey(const ValueKey<String>('save-colour-to-brand')),
      findsNothing,
    );

    // A built-in pick (Yellow) clears the brand colour again.
    await revealInPanel(tester, find.text('Yellow'), 'text-panel-scroll');
    await tester.tap(find.text('Yellow'));
    await pumpFrames(tester);
    expect(state.project.title.customArgb, isNull);
    expect(state.project.title.color, TitleColor.yellow);
  });

  testWidgets('video Text panel: Save this colour grows the kit',
      (tester) async {
    // An empty kit.
    final kv = MemoryKeyValueStore();
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: kv,
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
        ),
      ),
    );
    await pumpFrames(tester);
    await openTool(tester, 'Text');

    // The save action, under the colour row (the title wears
    // the built-in White).
    final saveAction =
        find.byKey(const ValueKey<String>('save-colour-to-brand'));
    await revealInPanel(tester, saveAction, 'text-panel-scroll');
    await tester.tap(saveAction);
    await pumpFrames(tester);
    // The name dialog, prefilled with the colour's own name.
    final nameField = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('brand-colour-name-field')),
    );
    expect(nameField.controller!.text, 'White');
    // Save it: the kit now holds White, and its chip has joined
    // the colour row.
    await tester.tap(
      find.byKey(const ValueKey<String>('brand-colour-name-save')),
    );
    await pumpFrames(tester);
    expect((await BrandStore(kv).load()).colours, const [
      BrandColour(name: 'White', argb: 0xFFFFFFFF),
    ]);
    expect(
      find.byKey(const ValueKey<String>('brand-chip-4294967295')),
      findsOneWidget,
    );
  });

  testWidgets('Sticker panel: My logo section places the logo',
      (tester) async {
    // A real tiny PNG on disk for the kit's logo (the tile
    // shows the file; a missing file would draw the stand-in).
    final dir = Directory.systemTemp.createTempSync('editor_brand_ui_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final logoFile = File('${dir.path}/logo.png')
      ..writeAsBytesSync(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8'
        'z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
      ));
    // A kit holding that logo.
    final kv = MemoryKeyValueStore();
    await BrandStore(kv).save(BrandKit(logoPath: logoFile.path));
    // The editor over that store.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: kv,
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
        ),
      ),
    );
    await pumpFrames(tester);
    await openTool(tester, 'Sticker');

    // The section is there; the tile turns the placement on.
    final tile = find.byKey(const ValueKey<String>('my-logo-tile'));
    await revealInPanel(tester, tile, 'sticker-panel-scroll');
    expect(find.text('My logo'), findsOneWidget);
    await tester.tap(tile);
    await pumpFrames(tester);
    expect(state.project.logo.enabled, isTrue);
    expect(state.project.logo.isUsed, isTrue);

    // The corner row shapes it: Top left lands.
    final corners = find.byKey(const ValueKey<String>('logo-position'));
    await revealInPanel(tester, corners, 'sticker-panel-scroll');
    await tester.tap(find.text('Top left'));
    await pumpFrames(tester);
    expect(state.project.logo.position, LogoPosition.topLeft);

    // The size slider shapes it too: a drag right grows it.
    final sizeSlider = find.byKey(const ValueKey<String>('logo-size'));
    await revealInPanel(tester, sizeSlider, 'sticker-panel-scroll');
    await tester.drag(sizeSlider, const Offset(80, 0));
    await pumpFrames(tester);
    expect(state.project.logo.sizePercent, greaterThan(15));

    // Take logo off: the placement goes (the kit keeps its logo).
    final takeOff = find.text('Take logo off');
    await revealInPanel(tester, takeOff, 'sticker-panel-scroll');
    await tester.tap(takeOff);
    await pumpFrames(tester);
    expect(state.project.logo.enabled, isFalse);
  });

  testWidgets('Sticker panel: no kit logo, no My logo section',
      (tester) async {
    // An empty kit: the section must not exist at all.
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: seededState(),
          keyValueStore: kv,
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
        ),
      ),
    );
    await pumpFrames(tester);
    await openTool(tester, 'Sticker');
    expect(find.text('My logo'), findsNothing);
    expect(find.byKey(const ValueKey<String>('my-logo-tile')), findsNothing);
  });

  // The photo fixture: a real (tiny) photo file and its edit.
  // Synchronous on purpose: a test body runs in the fake-async
  // zone, where awaiting real file IO can stall forever.
  (Directory, File) photoFixture() {
    // A scratch folder and the 1x1 PNG standing in as a photo.
    final dir = Directory.systemTemp.createTempSync('editor_brand_ph_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photo = File('${dir.path}/photo.png')
      ..writeAsBytesSync(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8'
        'z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
      ));
    return (dir, photo);
  }

  // Opens a tool in the photo editor's tool line (the photo
  // tests' helper shape).
  Future<void> openPhotoTool(WidgetTester tester, String label) async {
    // The label inside the photo tool line only.
    final toolLabel = find.descendant(
      of: find.byKey(const ValueKey('photo-tool-line')),
      matching: find.text(label),
    );
    await tester.scrollUntilVisible(
      toolLabel,
      60,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('photo-tool-line')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(toolLabel);
    await tester.pumpAndSettle();
  }

  testWidgets('photo Text panel: a brand chip paints the title',
      (tester) async {
    // The fixture photo and a kit with the sunset colour.
    final (_, photo) = photoFixture();
    final kv = MemoryKeyValueStore();
    await BrandStore(kv).save(const BrandKit(colours: [sunset]));
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: PhotoEdit(
            sourcePath: photo.path,
            sourceWidth: 640,
            sourceHeight: 480,
          ),
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openPhotoTool(tester, 'Text');

    // The chip leads the colour row here too; tapping it writes
    // the brand colour into the edit — proven through the
    // remembered save the editor keeps.
    final chip = find.byKey(ValueKey<String>('brand-chip-${sunset.argb}'));
    await revealInPanel(tester, chip, 'photo-text-panel-scroll');
    await tester.tap(chip);
    await tester.pumpAndSettle();
    final saved = await PhotoStore(kv).load();
    expect(saved, isNotNull);
    expect(saved!.title.customArgb, sunset.argb);
  });

  testWidgets('photo Size panel: a brand swatch chooses the pad colour',
      (tester) async {
    // The fixture photo and a kit with the sunset colour.
    final (_, photo) = photoFixture();
    final kv = MemoryKeyValueStore();
    await BrandStore(kv).save(const BrandKit(colours: [sunset]));
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          // A fixed shape with the Colour fill: the shape the
          // Background row (and its brand swatches) exists in.
          initialEdit: PhotoEdit(
            sourcePath: photo.path,
            sourceWidth: 640,
            sourceHeight: 480,
            canvas: PhotoCanvas.portrait916,
            background: const BackgroundSettings(
              fill: BackgroundFill.colour,
            ),
          ),
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openPhotoTool(tester, 'Size');

    // The brand swatch rides after the built-ins; tapping it
    // chooses the brand colour as the pad — again proven
    // through the remembered save.
    final swatch =
        find.byKey(ValueKey<String>('background-brand-${sunset.argb}'));
    await revealInPanel(tester, swatch, 'photo-size-panel-scroll');
    await tester.tap(swatch);
    await tester.pumpAndSettle();
    final saved = await PhotoStore(kv).load();
    expect(saved, isNotNull);
    expect(saved!.background.customArgb, sunset.argb);
    expect(saved.background.fill, BackgroundFill.colour);
  });
}
