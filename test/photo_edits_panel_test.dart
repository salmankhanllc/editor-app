// photo_edits_panel_test.dart — widget tests for the photo
// editor's Edits panel (wave 47): the applied steps listed
// with their labels, the empty edit's quiet line, the eye —
// rest a step and the Save skips it while its values stay
// stored; wake it (in a screen that opens with the eye shut)
// and the Save restores it — and the ✕, which puts the step's
// values back to neutral for good and drops the row.
//
// The Save assertions run through the fake runner and a
// mocked media channel, like the photo editor test's own
// Save flow; the stored edit is read back through the real
// PhotoStore over the memory store.

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/photo_store.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The media channel the Gallery saves ride on.
const MethodChannel _mediaChannel = MethodChannel('editor/media');

// The Golden Hour grade's chain head (the preset's own
// spelling, from the filter model) — its presence in the
// Save's arguments is the grade applying; its absence is the
// grade rested or removed.
const String _gradeChain = 'colorbalance=rs=0.15:gs=0.05:bs=-0.15';

void main() {
  // The fixture photo and its folder, built once: a real file
  // (the remembered save only loads while its photo exists).
  late Directory dir;
  late File photoFile;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('photo_edits_panel_');
    // The well-known 1x1 transparent PNG (the house fixture).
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

  setUp(() {
    // The media channel: answer the Gallery save with its
    // location, like the real side (the batch UI test's mock).
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, (call) async {
      if (call.method == 'saveImageToGallery') {
        final args = call.arguments as Map;
        return 'Pictures/Editor/${args['name']}';
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, null);
  });

  // An edit on the fixture photo: a grade and one adjustment
  // (the two steps the Save assertions tell apart).
  PhotoEdit gradedEdit({Set<PhotoEditStep> eyes = const {}}) =>
      PhotoEdit(
        sourcePath: photoFile.path,
        sourceWidth: 640,
        sourceHeight: 480,
        filter: const FilterSettings(
          preset: VideoFilterPreset.goldenHour,
          brightness: 0.1,
        ),
        disabledSteps: eyes,
      );

  // Pumps the photo editor over the fakes with [edit].
  Future<void> pumpPhoto(
    WidgetTester tester, {
    required PhotoEdit edit,
    required MemoryKeyValueStore kv,
    required FakeFfmpegRunner runner,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: edit,
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: runner,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Opens the Edits tool from the photo tool line (the label
  // looked up INSIDE the line: panels carry their own words).
  Future<void> openEdits(WidgetTester tester) async {
    final toolLabel = find.descendant(
      of: find.byKey(const ValueKey('photo-tool-line')),
      matching: find.text('Edits'),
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

  // Taps the header Save and lets the real async flow (the
  // fake render's file write + the channel) run to its end —
  // the photo editor test's runAsync poll, for the success
  // wording.
  Future<void> saveAndSettle(WidgetTester tester) async {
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
  }

  // The filter graph of one recorded render call.
  String graphOf(List<String> args) =>
      args[args.indexOf('-filter_complex') + 1];

  testWidgets('the panel lists the applied steps with their '
      'labels and open eyes', (tester) async {
    final kv = MemoryKeyValueStore();
    final runner = FakeFfmpegRunner();
    await pumpPhoto(
      tester,
      edit: gradedEdit().copyWith(
        title: const TitleSettings(text: 'Beach Day'),
      ),
      kv: kv,
      runner: runner,
    );
    await openEdits(tester);

    // The panel's promise, and the three rows in chain order
    // (grade, adjustment, words) with their labels.
    expect(
      find.textContaining('The eye rests a change'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('photo-edit-step-filter')),
      findsOneWidget,
    );
    expect(find.text('Filter: Golden Hour'), findsOneWidget);
    expect(find.text('Brightness +10'), findsOneWidget);
    expect(find.text('Text: Beach Day'), findsOneWidget);
    // Every eye stands open: three "rest" eyes, no shut one.
    expect(find.byIcon(Icons.visibility), findsNWidgets(3));
    expect(find.byIcon(Icons.visibility_off), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty edit shows the one quiet line',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final runner = FakeFfmpegRunner();
    await pumpPhoto(
      tester,
      edit: PhotoEdit(sourcePath: photoFile.path),
      kv: kv,
      runner: runner,
    );
    await openEdits(tester);

    // The exact line, and no step rows at all.
    expect(
      find.text('No edits yet — your changes will be listed here.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('photo-edits-empty')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.visibility), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('eye OFF: the Save skips the grade, the stored '
      'edit keeps its values', (tester) async {
    final kv = MemoryKeyValueStore();
    final runner = FakeFfmpegRunner();
    await pumpPhoto(tester, edit: gradedEdit(), kv: kv, runner: runner);
    await openEdits(tester);

    // Rest the grade.
    await tester.tap(
      find.byKey(const ValueKey<String>('photo-edit-step-eye-filter')),
    );
    await tester.pumpAndSettle();
    // Its eye now stands shut on the row.
    expect(
      find.descendant(
        of: find.byKey(
            const ValueKey<String>('photo-edit-step-filter')),
        matching: find.byIcon(Icons.visibility_off),
      ),
      findsOneWidget,
    );

    // The remembered edit: the eye is saved shut, and the
    // grade's values are exactly as they were.
    final stored = await PhotoStore(kv).load();
    expect(stored, isNotNull);
    expect(stored!.disabledSteps, {PhotoEditStep.filter});
    expect(stored.filter.preset, VideoFilterPreset.goldenHour);
    expect(stored.filter.brightness, 0.1);

    // Save: the render carries NO grade chain — and the
    // brightness step (its own eye open) still applies.
    await saveAndSettle(tester);
    expect(runner.calls, hasLength(1));
    final graph = graphOf(runner.calls.single);
    expect(graph, isNot(contains(_gradeChain)));
    expect(
      graph,
      contains('eq=brightness=0.1:contrast=1:saturation=1'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a screen that opens with the eye shut wakes it '
      'and the Save restores the grade', (tester) async {
    final kv = MemoryKeyValueStore();
    final runner = FakeFfmpegRunner();
    // The edit as a previous session left it: grade rested.
    await pumpPhoto(
      tester,
      edit: gradedEdit(eyes: {PhotoEditStep.filter}),
      kv: kv,
      runner: runner,
    );
    await openEdits(tester);

    // The row stands with its eye shut...
    expect(
      find.descendant(
        of: find.byKey(
            const ValueKey<String>('photo-edit-step-filter')),
        matching: find.byIcon(Icons.visibility_off),
      ),
      findsOneWidget,
    );
    // ...wake it, and the remembered set empties.
    await tester.tap(
      find.byKey(const ValueKey<String>('photo-edit-step-eye-filter')),
    );
    await tester.pumpAndSettle();
    final stored = await PhotoStore(kv).load();
    expect(stored, isNotNull);
    expect(stored!.disabledSteps, isEmpty);
    expect(stored.filter.preset, VideoFilterPreset.goldenHour);

    // Save: the grade is back in the render, whole.
    await saveAndSettle(tester);
    expect(runner.calls, hasLength(1));
    expect(graphOf(runner.calls.single), contains(_gradeChain));
    expect(tester.takeException(), isNull);
  });

  testWidgets('✕ takes the step off for good: values neutral, '
      'row gone, neighbours untouched', (tester) async {
    final kv = MemoryKeyValueStore();
    final runner = FakeFfmpegRunner();
    await pumpPhoto(tester, edit: gradedEdit(), kv: kv, runner: runner);
    await openEdits(tester);

    // Remove the brightness step.
    await tester.tap(
      find.byKey(
          const ValueKey<String>('photo-edit-step-remove-brightness')),
    );
    await tester.pumpAndSettle();

    // Its row is gone; the grade's row stands.
    expect(
      find.byKey(
          const ValueKey<String>('photo-edit-step-brightness')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('photo-edit-step-filter')),
      findsOneWidget,
    );
    // The remembered edit: brightness back at neutral, the
    // grade exactly as it was.
    final stored = await PhotoStore(kv).load();
    expect(stored, isNotNull);
    expect(stored!.filter.brightness, 0);
    expect(stored.filter.preset, VideoFilterPreset.goldenHour);
    expect(tester.takeException(), isNull);
  });

  testWidgets('✕ on a rested step drops its eye entry too',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final runner = FakeFfmpegRunner();
    // Brightness applied AND rested.
    await pumpPhoto(
      tester,
      edit: gradedEdit(eyes: {PhotoEditStep.brightness}),
      kv: kv,
      runner: runner,
    );
    await openEdits(tester);
    await tester.tap(
      find.byKey(
          const ValueKey<String>('photo-edit-step-remove-brightness')),
    );
    await tester.pumpAndSettle();

    // Gone entirely: no value, and no eye entry left behind
    // to rest a future brightness by surprise.
    final stored = await PhotoStore(kv).load();
    expect(stored, isNotNull);
    expect(stored!.filter.brightness, 0);
    expect(stored.disabledSteps, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
