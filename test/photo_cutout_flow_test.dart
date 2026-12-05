// photo_cutout_flow_test.dart — WAVE 73 flow proofs for
// Person Cutout in the PHOTO editor, over the real
// PhotoEditorScreen with the cutout seam faked
// (test/fakes.dart's FakePersonCutoutService):
//
//   * the Person Cutout button stands in the Edit file
//     row, under the same "keep the person" idea as the
//     video side;
//   * a bake stands the edit on the cutout photo (the
//     info row names the new file, the message line says
//     what happened, and the original photo file is
//     never the one being edited any more);
//   * a refused bake stands in the sheet and then in the
//     message line, and the edit stays on the original
//     photo.
//
// The harness mirrors test/photo_edit_file_ui_test.dart.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/photo_edit.dart';
import 'package:editor/engine/cutout_service.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  // The scratch folder and the real photo file (a 1x1 PNG,
  // the house fixture: the editor measures and previews
  // it for real).
  late Directory dir;
  late File photoFile;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('photo_cutout_');
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
      'Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
    );
    photoFile = File('${dir.path}/photo.png');
    await photoFile.writeAsBytes(bytes);
  });

  tearDownAll(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  // Pumps the photo editor over the fixture photo with
  // the cutout seam faked.
  Future<void> pumpPhoto(
    WidgetTester tester, {
    required FakePersonCutoutService cutout,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: PhotoEdit(
            sourcePath: photoFile.path,
            sourceWidth: 640,
            sourceHeight: 480,
          ),
          keyValueStore: MemoryKeyValueStore(),
          previewService: FakePhotoPreviewService(),
          cutoutService: cutout,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Runs real async work (the fake bake writes a file) for
  // up to ~2 s of wall time until [condition] holds.
  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() condition,
  ) async {
    for (var i = 0; i < 200 && !condition(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  // Whether a finder currently matches anything.
  bool found(Finder finder) => finder.evaluate().isNotEmpty;

  // Opens the cutout sheet from the Edit file row and
  // waits for it to stand.
  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey<String>('photo-person-cutout')),
    );
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('cutout-sheet'))),
    );
    await tester.pumpAndSettle();
  }

  // Taps something inside the sheet, scrolling the
  // sheet's own content first: with a refusal standing,
  // the buttons can sit below the sheet's fold on a short
  // screen.
  Future<void> tapInSheet(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('the Person Cutout button stands in the Edit '
      'file row', (tester) async {
    await pumpPhoto(tester, cutout: FakePersonCutoutService(dir));
    expect(
      find.byKey(const ValueKey<String>('photo-person-cutout')),
      findsOneWidget,
    );
    expect(find.text('Person Cutout'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bake stands the edit on the cutout photo and '
      'says so', (tester) async {
    final cutout = FakePersonCutoutService(dir);
    await pumpPhoto(tester, cutout: cutout);
    await openSheet(tester);

    // The sheet's photo honesty lines stand (still
    // wording, no video limits).
    expect(
      find.textContaining('Keeps the person in this photo'),
      findsOneWidget,
    );
    expect(
      find.textContaining('nothing is uploaded'),
      findsOneWidget,
    );
    expect(find.textContaining('720'), findsOneWidget);

    await tapInSheet(
      tester,
      find.byKey(const ValueKey<String>('cutout-make')),
    );
    await pumpUntil(
      tester,
      () => !found(find.byKey(const ValueKey<String>('cutout-sheet'))),
    );
    await tester.pumpAndSettle();

    // The bake was asked about the fixture photo.
    expect(cutout.stillAsks, hasLength(1));
    expect(cutout.stillAsks.single.$1, photoFile.path);

    // The edit now stands on the cutout photo: the info
    // row names the new file, and the message line says
    // what happened.
    expect(find.text('cutout_still_fake_1.png'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('photo-cutout-message')),
      findsOneWidget,
    );
    expect(
      find.text('Person cutout made — this edit now stands '
          'on the cutout photo. Your original photo was not '
          'changed.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refused bake stands in the sheet and the '
      'message line, and the photo stays put', (tester) async {
    final cutout = FakePersonCutoutService(
      dir,
      failure: const CutoutException(
        'No person was found in this photo, so there is '
        'nothing to cut out.',
      ),
    );
    await pumpPhoto(tester, cutout: cutout);
    await openSheet(tester);

    await tapInSheet(
      tester,
      find.byKey(const ValueKey<String>('cutout-make')),
    );
    await pumpUntil(
      tester,
      () => found(find.text('No person was found in this photo, '
          'so there is nothing to cut out.')),
    );
    // The sheet stayed open with the refusal standing.
    expect(
      find.byKey(const ValueKey<String>('cutout-sheet')),
      findsOneWidget,
    );

    // Close it: the message line carries the same words
    // and the edit still stands on the original photo.
    await tapInSheet(tester, find.text('Close'));
    await tester.pumpAndSettle();
    expect(
      find.text('No person was found in this photo, so there '
          'is nothing to cut out.'),
      findsWidgets,
    );
    expect(find.text('photo.png'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
