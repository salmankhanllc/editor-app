// photo_editor_test.dart — widget tests for the photo editor:
// the Edit Photo card on Home opens the photo editor (resuming a
// remembered edit), the photo screen's tools and panels render,
// small phones (320x568, 360x640) lay every panel out without an
// overflow, and the Save flow — through the fake runner and a
// mocked media channel — lands on the exact Gallery wording and
// offers Share.
//
// Real ffmpeg is used ONLY to generate the fixture photo in
// setUpAll (the same tools the smoke tests use); everything the
// tests exercise is faked or mocked.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/background_settings.dart';
import 'package:editor/models/double_exposure.dart';
import 'package:editor/models/photo_colour.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/storage/photo_store.dart';
import 'package:editor/ui/app_shell.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // The fixture photo and its folder, built once for the file.
  late Directory dir;
  late File photoFile;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('photo_widget_');
    // A real 64x48 JPEG from ffmpeg's test pattern when ffmpeg is
    // here; otherwise the well-known 1x1 transparent PNG bytes —
    // either way the file is a decodable image, which is all the
    // preview needs.
    final jpg = File('${dir.path}/photo.jpg');
    final gen = await Process.run('/usr/bin/ffmpeg', [
      '-y',
      '-f', 'lavfi', '-i', 'testsrc2=duration=1:size=64x48:rate=1',
      '-frames:v', '1',
      '-q:v', '2',
      jpg.path,
    ]).catchError((_) => ProcessResult(0, 1, '', ''));
    if (gen.exitCode == 0 && await jpg.exists()) {
      photoFile = jpg;
    } else {
      photoFile = File('${dir.path}/photo.png');
      await photoFile.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
          'Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
        ),
      );
    }
  });

  tearDownAll(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  // The photo edit the screen tests open with: the fixture photo,
  // with its size stated (so nothing has to probe the file).
  PhotoEdit fixtureEdit() => PhotoEdit(
        sourcePath: photoFile.path,
        sourceWidth: 640,
        sourceHeight: 480,
      );

  // Pumps the photo editor screen directly, with fakes everywhere.
  Future<void> pumpPhotoScreen(
    WidgetTester tester, {
    Size? surfaceSize,
    FakeFfmpegRunner? runner,
  }) async {
    if (surfaceSize != null) {
      tester.view.physicalSize = surfaceSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit(),
          keyValueStore: MemoryKeyValueStore(),
          previewService: FakePhotoPreviewService(),
          runner: runner,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Opens the tool labelled [label] in the photo tool line. The
  // label is looked up INSIDE the tool line only: panels carry
  // some of the same words (the Text panel has its own "Size"
  // row), and a bare text search would match both.
  Future<void> openTool(WidgetTester tester, String label) async {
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

  testWidgets('Home Edit Photo card opens the photo editor', (tester) async {
    // A remembered photo edit, seeded through the real store —
    // the card must resume it (the picker's fresh-photo path is
    // the platform picker's own, not exercised here).
    final kv = MemoryKeyValueStore();
    await PhotoStore(kv).save(fixtureEdit());

    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          keyValueStore: kv,
          autoSaveSwitch: AutoSaveSwitch(true),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          photoPreviewService: FakePhotoPreviewService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The card is there with its plain words...
    expect(find.byKey(const ValueKey('home-edit-photo')), findsOneWidget);
    expect(find.text('Edit Photo'), findsWidgets);
    // ...and tapping it opens the photo editor screen.
    // (Since wave 46 the first-video card stands above the
    // doors on an empty library, so the card is scrolled
    // into view before the tap — the shell tests' habit.)
    await tester.ensureVisible(find.byKey(const ValueKey('home-edit-photo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-edit-photo')));
    await tester.pumpAndSettle();
    expect(find.byType(PhotoEditorScreen), findsOneWidget);
    // Its own furniture: the Save button and the five tools.
    expect(find.byKey(const ValueKey('photo-save')), findsOneWidget);
    expect(find.text('Filters'), findsOneWidget);
    expect(find.text('Turn'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('photo tools and panels render their contents',
      (tester) async {
    await pumpPhotoScreen(tester);

    // Filters: the preset grid on tiles + the sliders' words.
    await openTool(tester, 'Filters');
    expect(find.text('None'), findsOneWidget);
    expect(find.text('Vivid'), findsOneWidget);
    expect(find.text('Golden Hour'), findsOneWidget);
    expect(find.text('Brightness'), findsOneWidget);
    expect(find.text('Warmth'), findsOneWidget);
    expect(find.text('Reset sliders'), findsOneWidget);

    // Text: the field and the choice rows (the segments label
    // themselves, exactly like the video Text panel), no timing.
    await openTool(tester, 'Text');
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Top'), findsOneWidget);
    expect(find.text('Light Blue'), findsOneWidget);
    expect(find.text('Outline'), findsOneWidget);
    expect(find.text('Start'), findsNothing);

    // Sticker: emoji and the graphic badges.
    await openTool(tester, 'Sticker');
    expect(find.text('❤️'), findsOneWidget);
    expect(find.text('🔥'), findsOneWidget);
    expect(find.text('SUBSCRIBE'), findsOneWidget);
    expect(find.text('● REC'), findsOneWidget);

    // Size: the canvas choices + the plain crop line + the
    // finished size line.
    await openTool(tester, 'Size');
    expect(find.text('Original'), findsOneWidget);
    expect(find.text('1:1'), findsOneWidget);
    expect(find.text('4:5'), findsOneWidget);
    expect(
      find.text('The photo is cropped in the middle to fit the '
          'shape. “Original” keeps the photo’s own shape.'),
      findsOneWidget,
    );
    expect(find.text('Saved photo: 640 × 480 · JPG'), findsOneWidget);

    // Turn: the three controls and the plain state line.
    await openTool(tester, 'Turn');
    expect(find.text('Left'), findsOneWidget);
    expect(find.text('Right'), findsOneWidget);
    expect(find.text('Flip'), findsOneWidget);
    expect(
      find.text('The photo is the way it was taken.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning updates the state line and the saved size',
      (tester) async {
    await pumpPhotoScreen(tester);
    // Turn right once: the state line says so...
    await openTool(tester, 'Turn');
    await tester.tap(find.text('Right'));
    await tester.pumpAndSettle();
    expect(
      find.text('The photo is turned 90° right.'),
      findsOneWidget,
    );
    // ...and the Size panel's finished size swaps with the turn
    // (640x480 standing becomes 480x640).
    await openTool(tester, 'Size');
    expect(find.text('Saved photo: 480 × 640 · JPG'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(320, 568), Size(360, 640)]) {
    testWidgets('photo panels fit a ${size.width.toInt()}x'
        '${size.height.toInt()} screen', (tester) async {
      await pumpPhotoScreen(tester, surfaceSize: size);
      // Every panel opens clean on the small screen.
      for (final label in ['Filters', 'Text', 'Sticker', 'Size', 'Turn']) {
        await openTool(tester, label);
        expect(
          tester.takeException(),
          isNull,
          reason: 'the $label panel overflowed at $size',
        );
      }
    });
  }

  testWidgets('Save flow lands the photo in Pictures/Editor',
      (tester) async {
    // The media channel, mocked: records its calls and answers
    // the save with the Gallery location, like the real side.
    const channel = MethodChannel('editor/media');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'saveImageToGallery') {
        return 'Pictures/Editor/Editor_20261129_120000.jpg';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final runner = FakeFfmpegRunner();
    await pumpPhotoScreen(tester, runner: runner);

    // Tap Save and let the REAL async flow (file write + channel)
    // run to its end: runAsync steps out of the fake-async zone
    // while polling for the success text.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('photo-save')));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find
            .text('Saved to your Gallery — look in the album '
                'Pictures/Editor')
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    // The exact success wording, the Share button, and the calls:
    // the export ran once, the Gallery save was asked for, and no
    // video method was touched.
    expect(
      find.text('Saved to your Gallery — look in the album '
          'Pictures/Editor'),
      findsOneWidget,
    );
    expect(runner.calls, hasLength(1));
    expect(
      calls.where((c) => c.method == 'saveImageToGallery'),
      hasLength(1),
    );
    expect(calls.where((c) => c.method == 'saveVideoToGallery'), isEmpty);

    // Share offers the same photo through the share method.
    await tester.tap(find.text('Share photo'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'shareImage'), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  // The Filters panel's own scroll view, addressed via its key
  // (the panel is height-capped; its lower rows need scrolling).
  Finder filtersScrollable() {
    return find
        .descendant(
          of: find.byKey(const ValueKey('photo-filters-panel-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
  }

  testWidgets('Filters panel parity: LUT tile and all the sliders',
      (tester) async {
    await pumpPhotoScreen(tester);
    await openTool(tester, 'Filters');

    // The LUT slot sits after the presets, showing its invitation.
    expect(find.text('Add LUT'), findsOneWidget);
    // The wave-3 sliders are here now, beside the original five,
    // plus Character (always shown), plus the Fix section's
    // Denoise at the panel's top (wave 18): ten sliders while no
    // grade is chosen — wave 19's Colour section adds fifteen
    // more below them (Vibrance, the six Colour Mix bands, the
    // six Colour Grading axes, Grain, Vignette), and wave 22's
    // Levels trio (black point, midtones, white point) joins the
    // adjustment rows: twenty-eight in all.
    expect(find.text('Highlights'), findsOneWidget);
    expect(find.text('Shadows'), findsOneWidget);
    expect(find.text('Character'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(28));
    // Tint sits deep in the panel — scroll the panel to it.
    await tester.scrollUntilVisible(
      find.text('Tint'),
      60,
      scrollable: filtersScrollable(),
    );
    expect(find.text('Tint'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Filters panel: the Levels trio is present and lands '
      'in the saved edit', (tester) async {
    // The screen is pumped with a store this test keeps, so the
    // commits can be read back from the remembered save (the Fix
    // section test's pattern).
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit(),
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTool(tester, 'Filters');

    // All three Levels rows are in the panel, below Tint.
    for (final label in ['Black point', 'Midtones', 'White point']) {
      await tester.scrollUntilVisible(
        find.text(label),
        60,
        scrollable: filtersScrollable(),
      );
      expect(find.text(label), findsOneWidget, reason: label);
    }

    // Dragging Black point to the end commits +100 (whole
    // numbers) to the saved edit, and its levels chain exists.
    // (The row is scrolled back into view first — the loop above
    // left the panel scrolled to White point, and a drag aimed at
    // an off-screen row never reaches its slider.)
    await tester.scrollUntilVisible(
      find.text('Black point'),
      -60,
      scrollable: filtersScrollable(),
    );
    final blackPointSlider = find.descendant(
      of: find.ancestor(
        of: find.text('Black point'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Slider),
    );
    await tester.drag(blackPointSlider, const Offset(600, 0));
    await tester.pumpAndSettle();
    final saved = await PhotoStore(kv).load();
    expect(saved?.filter.blackPoint, 100);
    expect(saved?.filter.levelsChain, isNotNull);
    // The other two stay at neutral — each slider moves only its
    // own field.
    expect(saved?.filter.midtones, 0);
    expect(saved?.filter.whitePoint, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Filters panel: the Character slider commits its dose',
      (tester) async {
    await pumpPhotoScreen(tester);
    await openTool(tester, 'Filters');

    // No grade is chosen, so the Intensity row is hidden — until
    // Character forms a graded branch of its own.
    expect(find.text('Intensity'), findsNothing);
    // The slider inside the row labelled Character.
    final characterSlider = find.descendant(
      of: find.ancestor(
        of: find.text('Character'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Slider),
    );
    await tester.scrollUntilVisible(
      find.text('Character'),
      60,
      scrollable: filtersScrollable(),
    );
    // Drag to the end: the dose commits at the drag's end, and
    // the Intensity row appears — the commit really landed.
    await tester.drag(characterSlider, const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(find.text('Intensity'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a loaded LUT shows its tile; None and presets clear it',
      (tester) async {
    // Open the screen with a LUT already loaded on the edit (the
    // state seam — the picker itself is platform glue, exactly as
    // the video LUT test drives it).
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit().copyWith(
            filter: const FilterSettings(
              lutPath: '/luts/lut_1_warm.cube',
              lutName: 'warm.cube',
              brightness: 0.2,
            ),
          ),
          keyValueStore: MemoryKeyValueStore(),
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTool(tester, 'Filters');

    // The LUT tile shows the LUT's name (not the invitation), and
    // the Intensity slider is there — a LUT is a grade too.
    expect(find.text('warm.cube'), findsOneWidget);
    expect(find.text('Add LUT'), findsNothing);
    expect(find.text('Intensity'), findsOneWidget);

    // Reset sliders keeps the LUT: the brightness value returns
    // to 0.00 and the LUT tile still shows its name.
    await tester.scrollUntilVisible(
      find.text('Reset sliders'),
      60,
      scrollable: filtersScrollable(),
    );
    await tester.tap(find.text('Reset sliders'));
    await tester.pumpAndSettle();
    expect(find.text('0.00'), findsWidgets);
    // (Drag all the way back up to the grid: the tile must still
    // carry the LUT — the reset kept the grade.)
    await tester.drag(filtersScrollable(), const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(find.text('warm.cube'), findsOneWidget);

    // Tapping a preset replaces the LUT in the grade slot: the
    // LUT tile goes back to its invitation. (The Fix section
    // leads the panel since wave 18: scroll the tile into view
    // first, as a user would.)
    await tester.scrollUntilVisible(
      find.text('Vivid'),
      60,
      scrollable: filtersScrollable(),
    );
    await tester.tap(find.text('Vivid'));
    await tester.pumpAndSettle();
    expect(find.text('Add LUT'), findsOneWidget);
    expect(find.text('warm.cube'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the None tile clears a loaded LUT', (tester) async {
    // A fresh screen with a LUT already loaded (the state seam,
    // as in the test above).
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit().copyWith(
            filter: const FilterSettings(
              lutPath: '/luts/lut_1_warm.cube',
              lutName: 'warm.cube',
            ),
          ),
          keyValueStore: MemoryKeyValueStore(),
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTool(tester, 'Filters');
    expect(find.text('warm.cube'), findsOneWidget);
    // The None tile clears the whole grade — LUT included: the
    // tile returns to its invitation and Intensity goes away.
    // (Scrolled into view first — the Fix section leads the
    // panel since wave 18.)
    await tester.scrollUntilVisible(
      find.text('None'),
      60,
      scrollable: filtersScrollable(),
    );
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    expect(find.text('Add LUT'), findsOneWidget);
    expect(find.text('Intensity'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Size panel: the Background row fills instead of cropping',
      (tester) async {
    // A store the test can read back: the screen auto-saves every
    // change, so the saved edit proves what the row stored.
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit(),
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTool(tester, 'Size');

    // On "Original" there is no leftover space, so no row.
    expect(find.text('Background'), findsNothing);

    // Choosing a fixed shape brings the row in, black by default,
    // with the crop words still told.
    await tester.tap(find.text('9:16'));
    await tester.pumpAndSettle();
    expect(find.text('Background'), findsOneWidget);
    expect(find.text('Blur'), findsOneWidget);
    expect(
      find.text('The photo is cropped in the middle to fit the '
          'shape. “Original” keeps the photo’s own shape.'),
      findsOneWidget,
    );

    // Tapping Blur stores the fill on the saved edit and swaps
    // the plain words to the fill's.
    await tester.tap(find.text('Blur'));
    await tester.pumpAndSettle();
    expect(
      find.text('The photo stays whole in the shape; the empty '
          'space is filled with a blurred copy of it. “Original” '
          'keeps the photo’s own shape.'),
      findsOneWidget,
    );
    final saved = await PhotoStore(kv).load();
    expect(saved?.canvas, PhotoCanvas.portrait916);
    expect(saved?.background.fill, BackgroundFill.blur);

    // Colour brings the swatches; tapping one stores it too.
    await tester.tap(find.text('Colour'));
    await tester.pumpAndSettle();
    final yellowSwatch = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color ==
              const Color(0xFFFFEB3B),
    );
    expect(yellowSwatch, findsOneWidget);
    await tester.tap(yellowSwatch);
    await tester.pumpAndSettle();
    final savedAgain = await PhotoStore(kv).load();
    expect(savedAgain?.background.fill, BackgroundFill.colour);
    expect(savedAgain?.background.colour, BackgroundColour.yellow);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Text panel: Styles tiles apply the recipe minus '
      'animation, and the Bend slider bends', (tester) async {
    // A store the test can read back: the screen auto-saves every
    // change, so the saved edit proves what the panel stored.
    final kv = MemoryKeyValueStore();
    // The opening edit carries a title with a distinctive
    // animation (Fade): a photo has no arrival, so a recipe must
    // leave that field exactly as it found it.
    final opening = fixtureEdit().copyWith(
      title: const TitleSettings(
        text: 'Beach',
        animation: TitleAnimation.fade,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: opening,
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTool(tester, 'Text');

    // The Styles row is at the panel's top: its label, all six
    // tiles, and the plain note about the skipped animation.
    expect(find.text('Styles'), findsOneWidget);
    for (final name in [
      'Clean White',
      'Big News',
      'Golden',
      'Soft Vlog',
      'Outline Pop',
      'Bar Dark',
    ]) {
      expect(
        find.byKey(ValueKey<String>('photo-title-preset-$name')),
        findsOneWidget,
        reason: 'tile for $name',
      );
    }
    expect(
      find.text('A photo has no title animation, so that part of '
          'a style is skipped here.'),
      findsOneWidget,
    );

    // Tap Golden: the recipe lands — except its Rise animation,
    // which a photo skips (the edit keeps its own Fade).
    await tester.tap(
        find.byKey(const ValueKey<String>('photo-title-preset-Golden')));
    await tester.pumpAndSettle();
    var saved = await PhotoStore(kv).load();
    expect(saved?.title.style, TitleStyle.shadow);
    expect(saved?.title.color, TitleColor.yellow);
    expect(saved?.title.size, TitleSize.large);
    expect(saved?.title.letterSpacing, 4);
    expect(saved?.title.allCaps, isTrue);
    expect(saved?.title.animation, TitleAnimation.fade);
    expect(saved?.title.text, 'Beach');

    // The Bend slider is here too: drag it to the upward end
    // and the bend lands on the saved edit.
    final bendSlider =
        find.byKey(const ValueKey<String>('photo-title-bend'));
    await tester.scrollUntilVisible(
      bendSlider,
      60,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('photo-text-panel-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.drag(bendSlider, const Offset(600, 0));
    await tester.pumpAndSettle();
    saved = await PhotoStore(kv).load();
    expect(saved?.title.bend, TitleSettings.bendMax);
    expect(tester.takeException(), isNull);
  });

  // The photo Text panel's own scroll view, for scrolling the
  // Effects row into reach (the bend test's pattern).
  Finder photoTextScrollable() {
    return find
        .descendant(
          of: find.byKey(const ValueKey('photo-text-panel-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
  }

  testWidgets('Text panel: Effects tiles set the effect in one '
      'commit', (tester) async {
    // A store the test can read back: the screen auto-saves
    // every change, so the saved edit proves what the panel
    // stored.
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit().copyWith(
            title: const TitleSettings(text: 'Beach'),
          ),
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTool(tester, 'Text');

    // The Effects row is under the Styles tiles: all five
    // tiles, and no bend line while the title is straight.
    for (final effect in TitleEffect.values) {
      expect(
        find.byKey(
            ValueKey<String>('photo-title-effect-${effect.name}')),
        findsOneWidget,
        reason: 'tile for ${effect.name}',
      );
    }
    expect(
      find.text('Effects work on straight titles — set Bend '
          'to Flat to use them.'),
      findsNothing,
    );

    // Tap Echo: the effect lands on the saved edit at once —
    // one tap, one commit, the whole effect.
    final echoTile =
        find.byKey(const ValueKey<String>('photo-title-effect-echo'));
    await tester.scrollUntilVisible(
      echoTile,
      60,
      scrollable: photoTextScrollable(),
    );
    await tester.tap(echoTile);
    await tester.pumpAndSettle();
    final saved = await PhotoStore(kv).load();
    expect(saved?.title.effect, TitleEffect.echo);
    expect(saved?.title.text, 'Beach');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Text panel: a bent photo title disables the '
      'Effects tiles and says why', (tester) async {
    final kv = MemoryKeyValueStore();
    // A bent title with an effect already stored: the tiles
    // sleep, the limit is printed, and the stored effect is
    // NOT cleared — it waits for a straight title.
    final opening = fixtureEdit().copyWith(
      title: const TitleSettings(
        text: 'Beach',
        bend: 30,
        effect: TitleEffect.echo,
      ),
    );
    // The opening edit is in the store before the screen opens
    // (the screen saves only on a commit), so the read-back
    // below proves the disabled tap committed NOTHING: a live
    // tile would have overwritten the effect with Glow.
    await PhotoStore(kv).save(opening);
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: opening,
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTool(tester, 'Text');

    // The printed limit is there, under the Effects row.
    final line = find.text('Effects work on straight titles — '
        'set Bend to Flat to use them.');
    await tester.scrollUntilVisible(
      line,
      60,
      scrollable: photoTextScrollable(),
    );
    expect(line, findsOneWidget);

    // Tapping a tile does nothing while bent: the stored
    // effect stays exactly as it was.
    final glowTile =
        find.byKey(const ValueKey<String>('photo-title-effect-glow'));
    await tester.scrollUntilVisible(
      glowTile,
      60,
      scrollable: photoTextScrollable(),
    );
    await tester.tap(glowTile);
    await tester.pumpAndSettle();
    final saved = await PhotoStore(kv).load();
    expect(saved?.title.effect, TitleEffect.echo);
    expect(saved?.title.bend, 30);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Filters panel: the Fix section — denoise and auto '
      'light, and NO flicker switch', (tester) async {
    // The screen is pumped with a store this test keeps, so the
    // commits can be read back from the remembered save.
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit(),
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTool(tester, 'Filters');

    // The Fix section leads the panel: title, the Denoise row,
    // the Auto light & colour switch and its small print.
    expect(find.text('Fix'), findsOneWidget);
    expect(find.text('Denoise'), findsOneWidget);
    expect(find.text('Auto light & colour'), findsOneWidget);
    expect(
      find.text('Balances dark and bright on its own. It looks '
          'at each picture and stretches the light to fit.'),
      findsOneWidget,
    );
    // A still has no flicker: the video panel's third control is
    // honestly ABSENT here, not greyed out.
    expect(find.text('Fix old-video flicker'), findsNothing);
    expect(find.text('For shaky brightness in old clips.'),
        findsNothing);

    // Flipping Auto light commits the fix to the saved edit.
    final autoLightSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('Auto light & colour'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Switch),
    );
    await tester.tap(autoLightSwitch);
    await tester.pumpAndSettle();
    var saved = await PhotoStore(kv).load();
    expect(saved?.fix.autoLight, isTrue);
    expect(saved?.fix.denoise, 0);

    // Dragging Denoise to the end commits dose 100 on lift.
    final denoiseSlider = find.descendant(
      of: find.ancestor(
        of: find.text('Denoise'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Slider),
    );
    await tester.drag(denoiseSlider, const Offset(600, 0));
    await tester.pumpAndSettle();
    saved = await PhotoStore(kv).load();
    expect(saved?.fix.denoise, 100);
    // ...and the earlier flip survived the drag's commit (each
    // control changes only its own field).
    expect(saved?.fix.autoLight, isTrue);
    expect(tester.takeException(), isNull);
  });

  // The slider of one Colour section row: the label sits in a
  // small inner Row (it can carry a colour dot), so the row that
  // holds the Slider is the label's SECOND Row ancestor.
  Finder colourSlider(String label, {int occurrence = 0}) {
    return find.descendant(
      of: find
          .ancestor(
            of: find.text(label).at(occurrence),
            matching: find.byType(Row),
          )
          .at(1),
      matching: find.byType(Slider),
    );
  }

  testWidgets('Colour section: every control is present', (tester) async {
    await pumpPhotoScreen(tester);
    await openTool(tester, 'Filters');

    // The section sits LAST in the panel: scroll to its title.
    await tester.scrollUntilVisible(
      find.text('Colour'),
      60,
      scrollable: filtersScrollable(),
    );
    expect(find.text('Colour'), findsOneWidget);
    expect(find.text('Vibrance'), findsOneWidget);
    // The Colour Mix: its header and all six bands.
    expect(find.text('Colour Mix'), findsOneWidget);
    for (final band in ColourMixBand.values) {
      expect(find.text(band.label), findsOneWidget);
    }
    // The Colour Grading: its header, the three range groups
    // (plain words — Dark/Middle/Bright parts) and each axis
    // three times over.
    expect(find.text('Colour Grading'), findsOneWidget);
    expect(find.text('Dark parts'), findsOneWidget);
    expect(find.text('Middle parts'), findsOneWidget);
    expect(find.text('Bright parts'), findsOneWidget);
    expect(find.text('Warm–Cool'), findsNWidgets(3));
    expect(find.text('Green–Magenta'), findsNWidgets(3));
    // The finishing amounts.
    expect(find.text('Grain'), findsOneWidget);
    expect(find.text('Vignette'), findsOneWidget);
    // At defaults there is nothing to reset: no Reset colour.
    expect(find.text('Reset colour'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Colour section: drags commit once, Reset colour works',
      (tester) async {
    // The screen is pumped with a store this test keeps, so the
    // commits can be read back from the remembered save (the
    // wave-18 Fix test's pattern).
    final kv = MemoryKeyValueStore();
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: fixtureEdit(),
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTool(tester, 'Filters');

    // Drag Reds to the end: one commit on lift, mixReds 100,
    // and every other shelf field still at its default.
    await tester.scrollUntilVisible(
      find.text('Reds'),
      60,
      scrollable: filtersScrollable(),
    );
    await tester.drag(colourSlider('Reds'), const Offset(600, 0));
    await tester.pumpAndSettle();
    var saved = await PhotoStore(kv).load();
    expect(saved?.colour.mixReds, 100);
    expect(
      saved?.colour,
      const PhotoColourSettings(mixReds: 100),
    );
    // The look and the fix were not touched by the colour commit
    // (the same neutrality checks PhotoEdit.isNeutral uses).
    expect(saved?.filter.ffmpegChain, isNull);
    expect(saved?.fix.isUsedForPhoto, isFalse);

    // The Dark parts Warm–Cool axis (the first of the three)
    // commits the shadows warmth alone.
    await tester.scrollUntilVisible(
      find.text('Dark parts'),
      60,
      scrollable: filtersScrollable(),
    );
    await tester.drag(
      colourSlider('Warm–Cool', occurrence: 0),
      const Offset(600, 0),
    );
    await tester.pumpAndSettle();
    saved = await PhotoStore(kv).load();
    expect(saved?.colour.shadowsWarmth, 100);
    expect(saved?.colour.midtonesWarmth, 0);
    expect(saved?.colour.mixReds, 100);

    // Reset colour is showing now; tapping it returns the whole
    // shelf to defaults in one commit and the line disappears.
    await tester.scrollUntilVisible(
      find.text('Reset colour'),
      60,
      scrollable: filtersScrollable(),
    );
    expect(find.text('Reset colour'), findsOneWidget);
    await tester.tap(find.text('Reset colour'));
    await tester.pumpAndSettle();
    saved = await PhotoStore(kv).load();
    expect(saved?.colour, const PhotoColourSettings());
    expect(find.text('Reset colour'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Turn panel: the Straighten slider commits its angle',
      (tester) async {
    // The store this screen saves into (kept, so the committed
    // angle can be read back).
    final kv = MemoryKeyValueStore();
    // Pump the screen over the fixture photo.
    await tester.pumpWidget(MaterialApp(
      home: PhotoEditorScreen(
        initialEdit: fixtureEdit(),
        keyValueStore: kv,
        previewService: FakePhotoPreviewService(),
      ),
    ));
    await tester.pumpAndSettle();
    // Open the Turn panel.
    await openTool(tester, 'Turn');
    // The Straighten slider: the Slider inside the row labelled
    // 'Straighten'.
    final slider = find.descendant(
      of: find.ancestor(
        of: find.text('Straighten'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Slider),
    );
    expect(slider, findsOneWidget);
    // Drag it to the far end: the angle commits on release (one
    // change per drag, the panel's habit)...
    await tester.drag(slider, const Offset(600, 0));
    await tester.pumpAndSettle();
    // ...and the remembered edit carries the end angle.
    expect((await PhotoStore(kv).load())?.straighten, 45);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Size panel: the format choice names itself in the line',
      (tester) async {
    // The store this screen saves into (kept, so the committed
    // format can be read back).
    final kv = MemoryKeyValueStore();
    // Pump the screen over the fixture photo.
    await tester.pumpWidget(MaterialApp(
      home: PhotoEditorScreen(
        initialEdit: fixtureEdit(),
        keyValueStore: kv,
        previewService: FakePhotoPreviewService(),
      ),
    ));
    await tester.pumpAndSettle();
    // Open the Size panel.
    await openTool(tester, 'Size');
    // The line names the standing default format.
    expect(find.text('Saved photo: 640 × 480 · JPG'), findsOneWidget);
    // Tap PNG in the format choice...
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey<String>('photo-save-format')),
      matching: find.text('PNG'),
    ));
    await tester.pumpAndSettle();
    // ...the line names PNG now, and the stored edit carries it.
    expect(find.text('Saved photo: 640 × 480 · PNG'), findsOneWidget);
    expect((await PhotoStore(kv).load())?.saveFormat, PhotoSaveFormat.png);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Filters panel: Double Exposure adds and removes a photo',
      (tester) async {
    // The store this screen saves into (kept, so the committed
    // exposure can be read back).
    final kv = MemoryKeyValueStore();
    // Pump the screen with a fake second-photo picker that
    // answers the fixture photo.
    await tester.pumpWidget(MaterialApp(
      home: PhotoEditorScreen(
        initialEdit: fixtureEdit(),
        keyValueStore: kv,
        previewService: FakePhotoPreviewService(),
        secondPhotoPicker: () async => photoFile.path,
      ),
    ));
    await tester.pumpAndSettle();
    // Open the Filters panel and scroll the section into view —
    // it sits LAST in the panel.
    await openTool(tester, 'Filters');
    await tester.scrollUntilVisible(
      find.text('Double Exposure'),
      120,
      scrollable: filtersScrollable(),
    );
    await tester.pumpAndSettle();
    // No second photo yet: the pick button is offered.
    expect(find.text('Add second photo'), findsOneWidget);
    // Tap it: the fake picker answers the fixture photo.
    await tester.tap(find.byKey(
        const ValueKey<String>('photo-double-exposure-add')));
    await tester.pumpAndSettle();
    // The photo's name, the mode chips and the strength slider
    // now show.
    await tester.scrollUntilVisible(
      find.text('Strength'),
      120,
      scrollable: filtersScrollable(),
    );
    // (Scoped to the panel: the header shows the photo's name
    // too.)
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('photo-filters-panel-scroll')),
        matching: find.text('photo.jpg'),
      ),
      findsOneWidget,
    );
    expect(find.text('Screen'), findsOneWidget);
    expect(find.text('Multiply'), findsOneWidget);
    expect(find.text('Strength'), findsOneWidget);
    // The stored edit carries the second photo, active at the
    // default strength and mode.
    var stored = await PhotoStore(kv).load();
    expect(stored?.doubleExposure.secondPath, photoFile.path);
    expect(stored?.doubleExposure.isActive, isTrue);
    expect(stored?.doubleExposure.opacity, 50);
    // A mode chip tap commits the mode in one step.
    await tester.tap(find.text('Multiply'));
    await tester.pumpAndSettle();
    stored = await PhotoStore(kv).load();
    expect(stored?.doubleExposure.blendMode, PhotoBlendMode.multiply);
    // Remove takes the photo away again; the pick button returns.
    await tester.scrollUntilVisible(
      find.text('Remove second photo'),
      120,
      scrollable: filtersScrollable(),
    );
    await tester.tap(find.byKey(
        const ValueKey<String>('photo-double-exposure-remove')));
    await tester.pumpAndSettle();
    stored = await PhotoStore(kv).load();
    expect(stored?.doubleExposure.secondPath, isNull);
    expect(find.text('Add second photo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Save flow with PNG chosen delivers a .png name',
      (tester) async {
    // The media channel, mocked like the JPG save test's:
    // records its calls and answers the save with the Gallery
    // location.
    const channel = MethodChannel('editor/media');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'saveImageToGallery') {
        return 'Pictures/Editor/Editor_20261129_120000.png';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    // The recording runner, and the screen over the fixture
    // photo with PNG chosen as the save format.
    final runner = FakeFfmpegRunner();
    await tester.pumpWidget(MaterialApp(
      home: PhotoEditorScreen(
        initialEdit: fixtureEdit().copyWith(
          saveFormat: PhotoSaveFormat.png,
        ),
        keyValueStore: MemoryKeyValueStore(),
        previewService: FakePhotoPreviewService(),
        runner: runner,
      ),
    ));
    await tester.pumpAndSettle();
    // Tap Save and let the REAL async flow run to its end (the
    // JPG save test's runAsync polling pattern).
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('photo-save')));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find
            .text('Saved to your Gallery — look in the album '
                'Pictures/Editor')
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    // The render was asked for a .png target — that ending is
    // what makes ffmpeg write a PNG at all.
    expect(runner.calls, hasLength(1));
    expect(runner.calls.single.last, endsWith('.png'));
    // The Gallery delivery carried a .png display name (which is
    // what makes the Android side file it under the PNG type).
    final saves =
        calls.where((c) => c.method == 'saveImageToGallery').toList();
    expect(saves, hasLength(1));
    expect((saves.single.arguments as Map)['name'], endsWith('.png'));
    // The saved wording still speaks.
    expect(
      find.text('Saved to your Gallery — look in the album '
          'Pictures/Editor'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
