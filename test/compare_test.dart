// compare_test.dart — tests for v2.2.0 wave 56: BEFORE /
// AFTER. One habit on two surfaces: HOLD a button to see the
// untouched original picture, let go to see the edit again.
//
// Video (the Filters panel's compare strip): the strip shows
// the selected clip's frame under the project's current look
// (fix ahead of look, asked through the preview service's
// chain route); holding asks the same service for the NEUTRAL
// look — the None preset, whose answer is the plain frame —
// and stands an "Original" tag on the picture; releasing
// restores the graded picture. Photo (the photo editor's
// preview): holding asks for the all-rested edit (every edit
// step rested through the wave-47 eyes; the frame — canvas,
// turns, straighten — kept) and rests the title/sticker
// overlays with it.
//
// Both surfaces pin the wave's law: holding is LOOKING, never
// editing — the stored project / photo edit is byte-identical
// before, during and after a hold — and in the render-failed
// world a hold shows nothing extra: no tag, no fake picture.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/photo_colour.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/photo_edit_steps.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The well-known 1x1 transparent PNG: a decodable image file,
// which is all the preview pictures need to be in these tests
// (the photo_editor_test fixture's fallback bytes).
final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
  'Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
);

// A value as plain JSON text, for exact before/after
// comparisons (the models carry no == of their own).
String projectJson(Project project) => jsonEncode(project.toJson());
String editJson(PhotoEdit edit) => jsonEncode(edit.toJson());

void main() {
  // The canned pictures (the graded one, the plain one, and
  // the photo the photo tests open), written once for the
  // file. Real 640x480 PNGs from ffmpeg's test patterns when
  // ffmpeg is here (the photo_editor_test fixture's route), so
  // the screens' size decodes and the title PNG render have
  // honest numbers to work with; the 1x1 PNG bytes otherwise.
  late Directory dir;
  late File gradedFile;
  late File plainFile;
  late File photoFile;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('compare_');
    // One picture file from a lavfi test pattern.
    Future<File> makePicture(String name, String pattern) async {
      final file = File('${dir.path}/$name');
      final gen = await Process.run('/usr/bin/ffmpeg', [
        '-y',
        '-f', 'lavfi', '-i', '$pattern=duration=1:size=640x480:rate=1',
        '-frames:v', '1',
        file.path,
      ]).catchError((_) => ProcessResult(0, 1, '', ''));
      if (gen.exitCode == 0 && await file.exists()) return file;
      return file.writeAsBytes(_pngBytes);
    }

    gradedFile = await makePicture('graded.png', 'testsrc2');
    plainFile = await makePicture('plain.png', 'testsrc');
    photoFile = await makePicture('photo.png', 'testsrc2');
  });

  tearDownAll(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  // Pumps a fixed stretch of frames instead of pumpAndSettle:
  // the seeded editor's preview spinner never settles (the
  // panel tests' own shape).
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('photoEditFullyRested (the model)', () {
    test('rests every edit step and keeps the frame', () {
      // An edit carrying work of every kind, standing in a
      // chosen frame.
      const edit = PhotoEdit(
        sourcePath: '/media/photo.jpg',
        canvas: PhotoCanvas.portrait45,
        quarterTurns: 1,
        flipH: true,
        straighten: 5,
        filter: FilterSettings(
          preset: VideoFilterPreset.warm,
          brightness: 0.1,
        ),
        fix: FixSettings(denoise: 30, autoLight: true),
        colour: PhotoColourSettings(vibrance: 20),
        title: TitleSettings(text: 'Beach Day'),
        sticker: StickerSettings(emoji: '🔥'),
      );
      final before = editJson(edit);

      final rested = photoEditFullyRested(edit);

      // The stored edit is untouched by the asking.
      expect(editJson(edit), before);
      // Every non-frame step is rested; the frame steps are
      // the only ones left awake.
      for (final step in PhotoEditStep.values) {
        expect(
          rested.disabledSteps.contains(step),
          !photoFrameSteps.contains(step),
          reason: 'step: $step',
        );
      }
      // The effective edit — what the ONE builder renders —
      // is neutral everywhere except the frame.
      final effective = effectivePhotoEdit(rested);
      expect(effective.filter.ffmpegChain, isNull);
      expect(effective.fix.isUsedForPhoto, isFalse);
      expect(effective.colour.isDefault, isTrue);
      expect(effective.title.hasTitle, isFalse);
      expect(effective.sticker.hasSticker, isFalse);
      expect(effective.doubleExposure.isActive, isFalse);
      // The frame, kept exactly.
      expect(effective.canvas, PhotoCanvas.portrait45);
      expect(effective.quarterTurns, 1);
      expect(effective.flipH, isTrue);
      expect(effective.straighten, 5);
      // And the rested copy still carries the stored values
      // under its shut eyes (nothing was neutralized in it).
      expect(rested.filter.preset, VideoFilterPreset.warm);
      expect(rested.title.text, 'Beach Day');
    });
  });

  group('video Filters panel compare strip', () {
    // A one-clip state with a look AND a fix standing, so the
    // strip's chain is the full composition.
    EditorState gradedState() {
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
      state.setFilterPreset(VideoFilterPreset.warm);
      state.setFix(const FixSettings(denoise: 30));
      return state;
    }

    // The label of one tool inside the tool line.
    Finder toolLabel(String label) => find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.text(label),
        );

    // The Scrollable inside the tool line.
    Finder toolLineScrollable() => find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.byType(Scrollable),
        );

    // Pumps the video editor over [state] with [previews] as
    // its filter-preview service, and opens the Filters panel.
    Future<void> openFilters(
      WidgetTester tester,
      EditorState state,
      FakeFilterPreviewService previews,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService(),
            filterPreviewService: previews,
            scopeService: FakeScopeService(),
          ),
        ),
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        toolLabel('Filters'),
        120,
        scrollable: toolLineScrollable(),
      );
      await tester.ensureVisible(toolLabel('Filters'));
      await tester.pump();
      await tester.tap(toolLabel('Filters'));
      await pumpFrames(tester);
      // Bring the compare strip into the panel's view.
      final strip = find.byKey(const ValueKey<String>('filters-compare'));
      await tester.scrollUntilVisible(
        strip,
        80,
        scrollable: find
            .descendant(
              of: find.byKey(
                  const ValueKey<String>('filters-panel-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(strip);
      await pumpFrames(tester);
    }

    // The file the strip's picture is currently showing.
    String stripPicturePath(WidgetTester tester) {
      final image = tester.widget<Image>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('filters-compare')),
          matching: find.byType(Image),
        ),
      );
      return (image.image as FileImage).file.path;
    }

    testWidgets('holding asks for the neutral look, stands the '
        'tag, and releasing restores the graded picture',
        (tester) async {
      final state = gradedState();
      final previews = FakeFilterPreviewService(
        gradedFile,
        plainFile,
      );
      final before = projectJson(state.project);
      await openFilters(tester, state, previews);

      // The strip asked the chain route for the CURRENT look:
      // the fix ahead of the look's full chain, under the
      // strip's own cache key. (The Warm TILE asks for the same
      // chain text under its own key — the fix rides ahead of
      // every tile — so the strip's ask is picked out by its
      // 'yourlook_' key.)
      final look = state.project.filter;
      final expectedChain =
          '${state.project.fix.ffmpegChain},${look.ffmpegChain}';
      expect(
        previews.chainAsks.where(
          (ask) =>
              ask.$1 == expectedChain && ask.$2.startsWith('yourlook_'),
        ),
        hasLength(1),
      );
      // No neutral ask yet (the tiles never ask for None), no
      // tag, and the graded picture is on show.
      expect(previews.presetAsks, isNot(contains(VideoFilterPreset.none)));
      expect(find.text('Original'), findsNothing);
      expect(stripPicturePath(tester), gradedFile.path);

      // Hold the button.
      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('filters-compare-hold')),
        ),
      );
      await pumpFrames(tester);

      // The neutral look was asked (the None preset — the
      // service's plain-frame answer), the plain picture is on
      // show under its tag, and the project is untouched.
      expect(previews.presetAsks, contains(VideoFilterPreset.none));
      expect(find.text('Original'), findsOneWidget);
      expect(stripPicturePath(tester), plainFile.path);
      expect(projectJson(state.project), before);

      // Let go: the tag leaves, the graded picture returns,
      // and the project is STILL untouched.
      await gesture.up();
      await pumpFrames(tester);
      expect(find.text('Original'), findsNothing);
      expect(stripPicturePath(tester), gradedFile.path);
      expect(projectJson(state.project), before);
    });

    testWidgets('in the render-failed world a hold shows '
        'nothing extra', (tester) async {
      final state = gradedState();
      // The failed world: every preview answers null.
      final previews = FakeFilterPreviewService();
      final before = projectJson(state.project);
      await openFilters(tester, state, previews);

      // The strip stands (its plain box), with no picture.
      expect(
        find.byKey(const ValueKey<String>('filters-compare')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('filters-compare')),
          matching: find.byType(Image),
        ),
        findsNothing,
      );

      // Hold: the neutral ask still goes out (and answers
      // null), but no tag stands and nothing crashes.
      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('filters-compare-hold')),
        ),
      );
      await pumpFrames(tester);
      expect(previews.presetAsks, contains(VideoFilterPreset.none));
      expect(find.text('Original'), findsNothing);
      expect(projectJson(state.project), before);
      await gesture.up();
      await pumpFrames(tester);
      expect(find.text('Original'), findsNothing);
      expect(projectJson(state.project), before);
    });
  });

  group('photo editor compare', () {
    // The edit the screen tests open with (on the shared
    // fixture photo): graded, fixed, coloured, titled and
    // stickered, standing in a chosen frame.
    late PhotoEdit fixtureEdit;

    setUp(() {
      fixtureEdit = PhotoEdit(
        sourcePath: photoFile.path,
        sourceWidth: 640,
        sourceHeight: 480,
        canvas: PhotoCanvas.square11,
        quarterTurns: 1,
        straighten: 5,
        filter: const FilterSettings(
          preset: VideoFilterPreset.warm,
          brightness: 0.1,
        ),
        fix: const FixSettings(denoise: 30),
        colour: const PhotoColourSettings(vibrance: 20),
        title: const TitleSettings(text: 'Beach Day'),
        sticker: const StickerSettings(emoji: '🔥'),
      );
    });

    // Pumps the photo editor over the fixture edit with
    // [previews] as its preview service.
    Future<MemoryKeyValueStore> pumpPhotoScreen(
      WidgetTester tester,
      FakePhotoPreviewService previews,
    ) async {
      final kv = MemoryKeyValueStore();
      await tester.pumpWidget(
        MaterialApp(
          home: PhotoEditorScreen(
            initialEdit: fixtureEdit,
            keyValueStore: kv,
            previewService: previews,
            runner: FakeFfmpegRunner(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return kv;
    }

    // The title overlay's Image, when one is drawn over the
    // preview (its PNG lives at the renderer's own temp path).
    Finder titleOverlay() => find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is FileImage &&
              (widget.image as FileImage)
                  .file
                  .path
                  .endsWith('editor_photo_title.png'),
        );

    // Steps out of the fake-async zone (runAsync) and pumps
    // while polling until [condition] holds — the
    // feature_shots harness's pattern, for flows that do real
    // disk work (the preview's size decode, the title PNG's
    // file write): their futures complete only while real
    // time passes.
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

    // True when [finder] currently matches anything.
    bool found(Finder finder) => finder.evaluate().isNotEmpty;

    // True when an Image showing [file] is in the tree.
    bool pictureOnShow(File file) => find
        .byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is FileImage &&
              (widget.image as FileImage).file.path == file.path,
        )
        .evaluate()
        .isNotEmpty;

    testWidgets('holding asks for the all-rested edit, stands '
        'the tag, rests the overlays, and changes nothing stored',
        (tester) async {
      // The graded picture for the stored edit, the plain one
      // for any rested ask (its shut eyes tell them apart).
      final previews = FakePhotoPreviewService(
        gradedFile,
        (edit) => edit.disabledSteps.isEmpty ? gradedFile : plainFile,
      );
      final kv = await pumpPhotoScreen(tester, previews);
      // Wait (in real time) for the graded picture and the
      // title overlay to land: both ride real disk work.
      await pumpUntil(
        tester,
        () => pictureOnShow(gradedFile) && found(titleOverlay()),
      );
      final storedBefore = kv.data['photo.current'];
      // The opening asks were all for the stored edit itself
      // (no shut eyes), and the title overlay stands.
      final openAsks = previews.asks.length;
      expect(openAsks, greaterThan(0));
      expect(
        previews.asks.every((ask) => ask.disabledSteps.isEmpty),
        isTrue,
      );
      expect(titleOverlay(), findsOneWidget);
      expect(find.text('Original'), findsNothing);

      // Hold the button over the preview, and wait (in real
      // time) for the rested picture to land under its tag.
      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('photo-compare-hold')),
        ),
      );
      await pumpUntil(tester, () => found(find.text('Original')));

      // One more ask went out: the all-rested edit.
      expect(previews.asks, hasLength(openAsks + 1));
      final rested = previews.asks.last;
      // The frame rode along exactly...
      expect(rested.canvas, PhotoCanvas.square11);
      expect(rested.quarterTurns, 1);
      expect(rested.straighten, 5);
      expect(rested.sourcePath, fixtureEdit.sourcePath);
      // ...every edit step is rested in it...
      for (final step in PhotoEditStep.values) {
        expect(
          rested.disabledSteps.contains(step),
          !photoFrameSteps.contains(step),
          reason: 'step: $step',
        );
      }
      // ...and what the builder would render from it is the
      // untouched photo in its frame.
      final effective = effectivePhotoEdit(rested);
      expect(effective.filter.ffmpegChain, isNull);
      expect(effective.fix.isUsedForPhoto, isFalse);
      expect(effective.colour.isDefault, isTrue);
      expect(effective.title.hasTitle, isFalse);
      expect(effective.sticker.hasSticker, isFalse);
      // The tag stands, the plain picture is on show, the
      // title overlay rests, and the remembered save is
      // byte-identical.
      expect(find.text('Original'), findsOneWidget);
      expect(pictureOnShow(plainFile), isTrue);
      expect(titleOverlay(), findsNothing);
      expect(kv.data['photo.current'], storedBefore);

      // Let go: the tag leaves, the overlay returns, no new
      // ask was needed (the graded picture never left), and
      // the save is STILL byte-identical.
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Original'), findsNothing);
      expect(pictureOnShow(gradedFile), isTrue);
      expect(titleOverlay(), findsOneWidget);
      expect(previews.asks, hasLength(openAsks + 1));
      expect(kv.data['photo.current'], storedBefore);
    });

    testWidgets('in the render-failed world a hold shows '
        'nothing extra', (tester) async {
      // The failed world: every preview answers null (the
      // screen keeps showing the plain source photo).
      final previews = FakePhotoPreviewService();
      final kv = await pumpPhotoScreen(tester, previews);
      final storedBefore = kv.data['photo.current'];
      final openAsks = previews.asks.length;

      // Hold: the rested ask goes out and answers null — no
      // tag, no crash, nothing stored changes.
      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('photo-compare-hold')),
        ),
      );
      await tester.pumpAndSettle();
      expect(previews.asks, hasLength(openAsks + 1));
      expect(previews.asks.last.disabledSteps, isNotEmpty);
      expect(find.text('Original'), findsNothing);
      expect(kv.data['photo.current'], storedBefore);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Original'), findsNothing);
      expect(kv.data['photo.current'], storedBefore);
    });
  });
}
