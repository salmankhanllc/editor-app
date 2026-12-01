// photo_frame_test.dart — tests for wave 62's photo FRAME: a
// border around the finished photo (thickness × colour),
// stored on the PhotoEdit like every other step.
//
// Covered: the settings model (defaults, round-trip, lenient
// loads, equality); the PhotoEdit wiring (round-trip, a legacy
// save with no frame key, neutrality); the Edits list (the
// step listed last with its label, the eye resting it through
// the effective edit, ✕ neutralizing it); the wave-38 edit
// file (the frame rides the payload and a Replay parse hands
// it back; a file without one parses to none); the command
// builder (no frame = the legacy graph untouched, a frame =
// ONE pad after everything — overlays included — in export
// and preview alike, each thickness' fraction and each
// colour's hex in the pad); the batch (the frame rides onto
// every photo's render edit); and the Frame panel itself
// (choose a thickness and a colour, see the step land in the
// Edits list, rest it, take it off). The real-ffmpeg proofs
// (border pixels + grown dimensions at two photo sizes) live
// in photo_frame_smoke_test.dart.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/photo_batch.dart';
import 'package:editor/engine/photo_command_builder.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/photo_edit_steps.dart';
import 'package:editor/models/photo_frame.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/storage/photo_edit_file.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // The filter graph of a built command.
  String graphOf(List<String> args) =>
      args[args.indexOf('-filter_complex') + 1];

  // The Medium white pad, spelled exactly as the builder
  // speaks it (the fraction of the smaller side, evaluated by
  // ffmpeg against the picture the pad receives).
  const mediumWhitePad = "pad=w='iw+2*trunc(min(iw,ih)*0.05)'"
      ":h='ih+2*trunc(min(iw,ih)*0.05)'"
      ":x='trunc(min(iw,ih)*0.05)'"
      ":y='trunc(min(iw,ih)*0.05)':color=0xFFFFFF";

  group('PhotoFrameSettings model', () {
    test('the default stands no border', () {
      const frame = PhotoFrameSettings();
      expect(frame.thickness, PhotoFrameThickness.none);
      expect(frame.colour, PhotoFrameColour.white);
      expect(frame.isActive, isFalse);
    });

    test('a chosen thickness is active at every colour', () {
      for (final colour in PhotoFrameColour.values) {
        expect(
          PhotoFrameSettings(
            thickness: PhotoFrameThickness.thin,
            colour: colour,
          ).isActive,
          isTrue,
        );
      }
    });

    test('the fractions are the pinned shares of the smaller side',
        () {
      expect(PhotoFrameThickness.none.fraction, 0);
      expect(PhotoFrameThickness.thin.fraction, 0.02);
      expect(PhotoFrameThickness.medium.fraction, 0.05);
      expect(PhotoFrameThickness.thick.fraction, 0.10);
    });

    test('the colours carry ffmpeg spellings of their ARGB', () {
      expect(PhotoFrameColour.white.ffmpegColour, '0xFFFFFF');
      expect(PhotoFrameColour.black.ffmpegColour, '0x000000');
      expect(PhotoFrameColour.orange.ffmpegColour, '0xFFB74D');
      expect(PhotoFrameColour.yellow.ffmpegColour, '0xFFD54F');
    });

    test('round-trips through JSON', () {
      const frame = PhotoFrameSettings(
        thickness: PhotoFrameThickness.thick,
        colour: PhotoFrameColour.orange,
      );
      final back = PhotoFrameSettings.fromJson(
        jsonDecode(jsonEncode(frame.toJson())) as Map<String, dynamic>,
      );
      expect(back, frame);
    });

    test('unknown names fall back to the defaults, field by field',
        () {
      final back = PhotoFrameSettings.fromJson(const {
        'thickness': 'enormous',
        'colour': 'plaid',
      });
      expect(back.thickness, PhotoFrameThickness.none);
      expect(back.colour, PhotoFrameColour.white);
      // One good field survives beside a damaged one.
      final half = PhotoFrameSettings.fromJson(const {
        'thickness': 'thin',
        'colour': 'plaid',
      });
      expect(half.thickness, PhotoFrameThickness.thin);
      expect(half.colour, PhotoFrameColour.white);
    });
  });

  group('PhotoEdit wiring', () {
    test('a framed edit round-trips whole', () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 800,
        sourceHeight: 600,
        frame: PhotoFrameSettings(
          thickness: PhotoFrameThickness.medium,
          colour: PhotoFrameColour.black,
        ),
      );
      final back = PhotoEdit.fromJson(
        jsonDecode(jsonEncode(edit.toJson())) as Map<String, dynamic>,
      );
      expect(back.frame, edit.frame);
      expect(back.isNeutral, isFalse);
    });

    test('a save from before the Frame existed loads with none',
        () {
      // The remembered save of an older build: no 'frame' key.
      const edit = PhotoEdit(sourcePath: '/photos/a.jpg');
      final json = edit.toJson()..remove('frame');
      final back = PhotoEdit.fromJson(json);
      expect(back.frame, const PhotoFrameSettings());
      expect(back.isNeutral, isTrue);
    });

    test('a colour alone (no thickness) is still neutral', () {
      // The colour is remembered, but no border stands — the
      // picture is untouched, so the edit reads neutral.
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        frame: PhotoFrameSettings(colour: PhotoFrameColour.yellow),
      );
      expect(edit.frame.isActive, isFalse);
      expect(edit.isNeutral, isTrue);
    });
  });

  group('the Edits list step', () {
    // A framed edit with a sticker too, so the frame's place
    // at the END of the list is observable.
    const framed = PhotoEdit(
      sourcePath: '/photos/a.jpg',
      sticker: StickerSettings(emoji: '🔥'),
      frame: PhotoFrameSettings(
        thickness: PhotoFrameThickness.medium,
        colour: PhotoFrameColour.black,
      ),
    );

    test('the frame is listed last, named by thickness and colour',
        () {
      final steps = photoEditSteps(framed);
      expect(steps.last.step, PhotoEditStep.frame);
      expect(steps.last.label, 'Frame: Medium · Black');
    });

    test('no border, no row', () {
      const plain = PhotoEdit(sourcePath: '/photos/a.jpg');
      expect(
        photoEditSteps(plain).map((e) => e.step),
        isNot(contains(PhotoEditStep.frame)),
      );
    });

    test('neutralizing takes the whole frame off', () {
      final cleared = photoEditStepNeutralized(framed, PhotoEditStep.frame);
      expect(cleared.frame, const PhotoFrameSettings());
      // The rest of the edit is untouched.
      expect(cleared.sticker, framed.sticker);
    });

    test('a shut eye rests the frame in the effective edit only',
        () {
      const rested = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        frame: PhotoFrameSettings(
          thickness: PhotoFrameThickness.thick,
          colour: PhotoFrameColour.orange,
        ),
        disabledSteps: {PhotoEditStep.frame},
      );
      // The render sees no frame...
      expect(effectivePhotoEdit(rested).frame.isActive, isFalse);
      // ...while the stored values stand exactly as they were.
      expect(rested.frame.thickness, PhotoFrameThickness.thick);
      expect(rested.frame.colour, PhotoFrameColour.orange);
    });
  });

  group('the wave-38 edit file', () {
    test('the frame rides the file and the parse hands it back',
        () {
      const edit = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 800,
        sourceHeight: 600,
        frame: PhotoFrameSettings(
          thickness: PhotoFrameThickness.thin,
          colour: PhotoFrameColour.yellow,
        ),
      );
      final text = buildPhotoEditFileJson('Framed', edit);
      // The payload carries the frame (nothing about it is a
      // path, so nothing is stripped).
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      final payload = decoded['edit'] as Map<String, dynamic>;
      expect(payload['frame'], {'thickness': 'thin', 'colour': 'yellow'});
      // The parse (the Replay road) returns the same frame.
      final parsed = parsePhotoEditFile(text);
      expect(parsed, isNotNull);
      expect(parsed!.edit.frame, edit.frame);
    });

    test('an edit file without a frame parses to none', () {
      const edit = PhotoEdit(sourcePath: '/photos/a.jpg');
      final text = buildPhotoEditFileJson('Plain', edit);
      final parsed = parsePhotoEditFile(text);
      expect(parsed, isNotNull);
      expect(parsed!.edit.frame, const PhotoFrameSettings());
    });
  });

  group('the command builder', () {
    const builder = PhotoCommandBuilder();

    // A plain known-size edit to frame.
    PhotoEdit plain({
      PhotoFrameSettings frame = const PhotoFrameSettings(),
    }) =>
        PhotoEdit(
          sourcePath: '/photos/a.jpg',
          sourceWidth: 4000,
          sourceHeight: 3000,
          frame: frame,
        );

    test('no frame: the legacy graph, byte for byte', () {
      final args = builder.build(
        edit: plain(),
        outputPath: '/tmp/out.jpg',
      );
      expect(
        graphOf(args),
        '[0:v]null[base];[base]format=yuvj420p[vout]',
      );
    });

    test('a frame is ONE pad after the base, before the format',
        () {
      final args = builder.build(
        edit: plain(
          frame: const PhotoFrameSettings(
            thickness: PhotoFrameThickness.medium,
          ),
        ),
        outputPath: '/tmp/out.jpg',
      );
      expect(
        graphOf(args),
        '[0:v]null[base];'
        '[base]$mediumWhitePad[vframed];'
        '[vframed]format=yuvj420p[vout]',
      );
    });

    test('the pad wraps the overlays too (title inside the frame)',
        () {
      final args = builder.build(
        edit: plain(
          frame: const PhotoFrameSettings(
            thickness: PhotoFrameThickness.medium,
          ),
        ),
        outputPath: '/tmp/out.jpg',
        title: const TitleOverlay(
          pngPath: '/tmp/title.png',
          position: TitlePosition.bottom,
          timing: TitleTiming.wholeVideo,
        ),
      );
      expect(
        graphOf(args),
        '[0:v]null[base];'
        '[base][1:v]overlay=x=(W-w)/2:y=H-h-H*0.06[vpre];'
        '[vpre]$mediumWhitePad[vframed];'
        '[vframed]format=yuvj420p[vout]',
      );
    });

    test('each thickness speaks its own fraction', () {
      String padFor(PhotoFrameThickness thickness) => graphOf(
            builder.build(
              edit: plain(
                frame: PhotoFrameSettings(thickness: thickness),
              ),
              outputPath: '/tmp/out.jpg',
            ),
          );
      expect(padFor(PhotoFrameThickness.thin),
          contains('trunc(min(iw,ih)*0.02)'));
      expect(padFor(PhotoFrameThickness.medium),
          contains('trunc(min(iw,ih)*0.05)'));
      expect(padFor(PhotoFrameThickness.thick),
          contains('trunc(min(iw,ih)*0.1)'));
    });

    test('each colour speaks its own hex', () {
      String padFor(PhotoFrameColour colour) => graphOf(
            builder.build(
              edit: plain(
                frame: PhotoFrameSettings(
                  thickness: PhotoFrameThickness.thin,
                  colour: colour,
                ),
              ),
              outputPath: '/tmp/out.jpg',
            ),
          );
      expect(padFor(PhotoFrameColour.white), contains('color=0xFFFFFF'));
      expect(padFor(PhotoFrameColour.black), contains('color=0x000000'));
      expect(padFor(PhotoFrameColour.orange), contains('color=0xFFB74D'));
      expect(padFor(PhotoFrameColour.yellow), contains('color=0xFFD54F'));
    });

    test('a PNG save frames the same way, before its format', () {
      final args = builder.build(
        edit: plain(
          frame: const PhotoFrameSettings(
            thickness: PhotoFrameThickness.medium,
          ),
        ).copyWith(saveFormat: PhotoSaveFormat.png),
        outputPath: '/tmp/out.png',
      );
      expect(
        graphOf(args),
        '[0:v]null[base];'
        '[base]$mediumWhitePad[vframed];'
        '[vframed]format=rgb24[vout]',
      );
    });

    test('the preview pads after its scale-down, by the same pad',
        () {
      final args = builder.buildPreview(
        edit: plain(
          frame: const PhotoFrameSettings(
            thickness: PhotoFrameThickness.medium,
          ),
        ),
        outputPath: '/tmp/preview.jpg',
      );
      expect(
        graphOf(args),
        '[0:v]null[base];'
        "[base]scale=w='min(720,iw)':h=-2[pscaled];"
        '[pscaled]$mediumWhitePad[pframed];'
        '[pframed]format=yuvj420p[vout]',
      );
    });

    test('the preview without a frame is the legacy preview', () {
      final args = builder.buildPreview(
        edit: plain(),
        outputPath: '/tmp/preview.jpg',
      );
      expect(
        graphOf(args),
        '[0:v]null[base];'
        "[base]scale=w='min(720,iw)':h=-2[pscaled];"
        '[pscaled]format=yuvj420p[vout]',
      );
    });

    test('a rested frame (shut eye) builds no pad', () {
      // The builder renders the effective edit: an eye shut on
      // the frame means the save skips it, values and all.
      const rested = PhotoEdit(
        sourcePath: '/photos/a.jpg',
        sourceWidth: 4000,
        sourceHeight: 3000,
        frame: PhotoFrameSettings(
          thickness: PhotoFrameThickness.medium,
        ),
        disabledSteps: {PhotoEditStep.frame},
      );
      final args = builder.build(edit: rested, outputPath: '/tmp/o.jpg');
      expect(graphOf(args), '[0:v]null[base];[base]format=yuvj420p[vout]');
    });
  });

  group('the batch (wave 42)', () {
    test('the frame rides onto every photo the batch renders',
        () async {
      // The edits the render seam was handed, in order.
      final renders = <PhotoEdit>[];
      final runner = PhotoBatchRunner(
        renderOne: (edit) async {
          renders.add(edit);
          return '/tmp/batch_out.jpg';
        },
        saveOne: (outputPath, displayName) async {},
      );
      const session = PhotoEdit(
        sourcePath: '/photos/current.jpg',
        sourceWidth: 800,
        sourceHeight: 600,
        frame: PhotoFrameSettings(
          thickness: PhotoFrameThickness.thick,
          colour: PhotoFrameColour.black,
        ),
      );
      await runner.run(
        baseEdit: session,
        targets: const [
          PhotoBatchTarget(path: '/photos/one.jpg', width: 100, height: 80),
          PhotoBatchTarget(path: '/photos/two.jpg', width: 100, height: 80),
        ],
      );
      // Both photos were rendered with the session's frame —
      // the batch inherits the frame by construction, because
      // it renders through the same edit and the same builder.
      expect(renders, hasLength(2));
      for (final edit in renders) {
        expect(edit.frame, session.frame);
      }
    });
  });

  group('the Frame panel', () {
    // The fixture photo: a real file (the screen measures it).
    late Directory dir;
    late File photoFile;

    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp('photo_frame_panel_');
      photoFile = File('${dir.path}/photo.png');
      await photoFile.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
          'Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
        ),
      );
    });

    tearDownAll(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    // Opens a tool from the photo tool line by its label (the
    // label looked up INSIDE the line: panels carry their own
    // copies of the same words).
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
      await tester.ensureVisible(toolLabel);
      await tester.pump();
      await tester.tap(toolLabel);
      await tester.pumpAndSettle();
    }

    // Taps one segment of a keyed SegmentedButton by its word.
    Future<void> tapSegment(
      WidgetTester tester,
      String buttonKey,
      String word,
    ) async {
      final segment = find.descendant(
        of: find.byKey(ValueKey<String>(buttonKey)),
        matching: find.text(word),
      );
      await tester.ensureVisible(segment);
      await tester.tap(segment);
      await tester.pumpAndSettle();
    }

    testWidgets('choose a thickness and a colour; the Edits list '
        'gains the step; the eye rests it; ✕ takes it off',
        (tester) async {
      // The preview service records every ask: the asks are
      // how the test reads the edit the screen is holding.
      final previews = FakePhotoPreviewService();
      await tester.pumpWidget(
        MaterialApp(
          home: PhotoEditorScreen(
            initialEdit: PhotoEdit(
              sourcePath: photoFile.path,
              sourceWidth: 640,
              sourceHeight: 480,
            ),
            keyValueStore: MemoryKeyValueStore(),
            previewService: previews,
            runner: FakeFfmpegRunner(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Frame: no colour row yet (no border stands).
      await openTool(tester, 'Frame');
      expect(
        find.byKey(const ValueKey<String>('photo-frame-thickness')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('photo-frame-colour')),
        findsNothing,
      );

      // Choose Medium: the ask carries a medium white frame,
      // and the colour row appears.
      await tapSegment(tester, 'photo-frame-thickness', 'Medium');
      expect(previews.asks.last.frame.thickness, PhotoFrameThickness.medium);
      expect(previews.asks.last.frame.colour, PhotoFrameColour.white);
      expect(
        find.byKey(const ValueKey<String>('photo-frame-colour')),
        findsOneWidget,
      );

      // Choose Black: the same border, the new colour.
      await tapSegment(tester, 'photo-frame-colour', 'Black');
      expect(previews.asks.last.frame.thickness, PhotoFrameThickness.medium);
      expect(previews.asks.last.frame.colour, PhotoFrameColour.black);

      // The Edits list names the step.
      await openTool(tester, 'Edits');
      expect(find.text('Frame: Medium · Black'), findsOneWidget);

      // The eye rests it: the stored edit keeps the frame, its
      // eye shut.
      await tester.tap(
        find.byKey(const ValueKey<String>('photo-edit-step-eye-frame')),
      );
      await tester.pumpAndSettle();
      expect(previews.asks.last.frame.isActive, isTrue);
      expect(
        previews.asks.last.disabledSteps,
        contains(PhotoEditStep.frame),
      );

      // ✕ takes it off for good: no frame, no row.
      await tester.tap(
        find.byKey(const ValueKey<String>('photo-edit-step-remove-frame')),
      );
      await tester.pumpAndSettle();
      expect(previews.asks.last.frame.isActive, isFalse);
      expect(find.text('Frame: Medium · Black'), findsNothing);
    });
  });
}
