// photo_batch_ui_test.dart — widget tests for wave 42's batch
// door in the photo editor's Edit file row: "Use this edit on
// many photos" picks a handful of photos and renders the
// CURRENT edit onto each, saving every finished photo to the
// Gallery under its own name plus " (Editor)". The progress
// line speaks while the batch runs, Cancel stops it after the
// photo already rendering, a failed photo is named in the
// summary while the rest still save, the 20-photo cap prints
// its line, and the remembered photo edit is never touched.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/photo_store.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The media channel the Gallery saves ride on.
const MethodChannel _mediaChannel = MethodChannel('editor/media');

// A runner whose renders WAIT until the test completes them —
// so a test can watch the batch mid-run (the progress line,
// the Cancel button) instead of only after it.
class GatedRunner implements FfmpegRunner {
  // Every argument list this runner was asked to run.
  final List<List<String>> calls = [];

  // The pending renders, in call order: their completers and
  // the output paths they were asked for.
  final List<(Completer<ExportResult>, String)> _pending = [];

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) {
    // Remember the call; the render completes when the test
    // says so (completeNext).
    calls.add(arguments);
    final completer = Completer<ExportResult>();
    _pending.add((completer, outputPath));
    return completer.future.then((result) async {
      // A finished render leaves a file behind, like a real one.
      if (result.success) {
        await File(outputPath).writeAsBytes(const [1, 2, 3]);
      }
      return result;
    });
  }

  // Finishes the oldest waiting render, successfully, with the
  // result a real runner answers (the requested output path).
  void completeNext() {
    final (completer, outputPath) = _pending.removeAt(0);
    completer.complete(
      ExportResult(success: true, outputPath: outputPath),
    );
  }
}

// A runner that fails the render of ONE chosen source photo
// (by its path appearing in the arguments) and renders the
// rest for real (dummy bytes, like FakeFfmpegRunner).
class FailOnPhotoRunner implements FfmpegRunner {
  FailOnPhotoRunner(this.failingPath);

  // The source path whose render fails.
  final String failingPath;

  // Every argument list this runner was asked to run.
  final List<List<String>> calls = [];

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    calls.add(arguments);
    // The chosen photo's render fails, with ffmpeg-style words.
    if (arguments.contains(failingPath)) {
      return ExportResult(
        success: false,
        outputPath: outputPath,
        errorMessage: 'fake ffmpeg boom',
      );
    }
    // The rest render: dummy bytes where the output was asked.
    await File(outputPath).writeAsBytes(const [1, 2, 3]);
    return ExportResult(success: true, outputPath: outputPath);
  }
}

void main() {
  // The Gallery saves the media channel received, per test:
  // (path, name) pairs.
  final gallerySaves = <(String, String)>[];

  setUp(() {
    gallerySaves.clear();
    // The media channel: record image saves and answer the
    // human location MediaSaver requires.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, (call) async {
      if (call.method == 'saveImageToGallery') {
        final args = call.arguments as Map;
        gallerySaves.add((args['path'] as String, args['name'] as String));
        return 'Pictures/Editor/${args['name']}';
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, null);
  });

  // The fixture photos and their folder, built once: the
  // session photo and a handful of batch picks (plus enough
  // numbered ones for the cap test).
  late Directory dir;
  late File sessionPhoto;
  late List<File> picks;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('batch_ui_');
    // The well-known 1x1 transparent PNG (the house fixture).
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
      'Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
    );
    Future<File> make(String name) async {
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(bytes);
      return file;
    }

    sessionPhoto = await make('current.png');
    picks = [
      await make('a.png'),
      await make('b.png'),
      await make('c.png'),
      for (var i = 1; i <= 21; i++) await make('p$i.png'),
    ];
  });

  tearDownAll(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  // The session edit the screen opens with: a warm look on the
  // session photo.
  PhotoEdit sessionEdit() => PhotoEdit(
        sourcePath: sessionPhoto.path,
        sourceWidth: 640,
        sourceHeight: 480,
        filter: const FilterSettings(
          preset: VideoFilterPreset.warm,
          intensity: 0.5,
        ),
      );

  // Pumps the photo editor with the batch seam in place.
  Future<void> pumpPhoto(
    WidgetTester tester, {
    required MemoryKeyValueStore kv,
    required FfmpegRunner runner,
    required List<String> Function() pickPaths,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoEditorScreen(
          initialEdit: sessionEdit(),
          keyValueStore: kv,
          previewService: FakePhotoPreviewService(),
          runner: runner,
          manyPhotosPicker: () async => pickPaths(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Taps [tapTarget] and pumps (real time — the batch flow
  // measures and renders through real futures) until
  // [waitTarget] appears. No pumpAndSettle: a batch still
  // running wears an animated progress bar, which never
  // settles — callers settle themselves once the run is done.
  Future<void> tapUntil(
    WidgetTester tester,
    Finder tapTarget,
    Finder waitTarget,
  ) async {
    await tester.runAsync(() async {
      await tester.tap(tapTarget);
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (waitTarget.evaluate().isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
  }

  testWidgets('the batch renders the current edit onto every '
      'picked photo and saves each under its own name',
      (tester) async {
    final kv = MemoryKeyValueStore();
    // The remembered edit BEFORE the batch: the session edit.
    await PhotoStore(kv).save(sessionEdit());
    final runner = FakeFfmpegRunner();
    await pumpPhoto(
      tester,
      kv: kv,
      runner: runner,
      pickPaths: () => [picks[0].path, picks[1].path],
    );

    // The door is in the Edit file row from the start.
    final door = find.byKey(const ValueKey<String>('use-edit-on-many-photos'));
    expect(door, findsOneWidget);
    await tapUntil(
      tester,
      door,
      find.byKey(const ValueKey<String>('batch-summary')),
    );
    await tester.pumpAndSettle();

    // The tally, exactly; both photos saved under their own
    // names with the mark, in pick order.
    expect(find.text('Done — 2 saved.'), findsOneWidget);
    expect(
      gallerySaves.map((s) => s.$2),
      ['a (Editor).jpg', 'b (Editor).jpg'],
    );
    // Both renders ran the SESSION edit on the picked photos,
    // in order: the session look's half-intensity blend rides
    // in the graph (a default edit would have no blend at all).
    expect(runner.calls, hasLength(2));
    expect(runner.calls[0], contains(picks[0].path));
    expect(runner.calls[1], contains(picks[1].path));
    expect(runner.calls[0].join(' '), contains('all_opacity=0.5'));
    expect(runner.calls[1].join(' '), contains('all_opacity=0.5'));
    // The remembered edit is UNTOUCHED: still the session
    // photo, still the session look — the batch committed
    // nothing.
    final saved = await PhotoStore(kv).load();
    expect(saved, isNotNull);
    expect(saved!.sourcePath, sessionPhoto.path);
    expect(saved.filter.preset, VideoFilterPreset.warm);
    expect(saved.filter.intensity, 0.5);

    // Done puts the panel away and the row returns.
    await tester.tap(find.byKey(const ValueKey<String>('batch-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('batch-summary')), findsNothing);
    expect(door, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('progress speaks while the batch runs, and '
      'Cancel stops it after the photo already rendering',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final runner = GatedRunner();
    await pumpPhoto(
      tester,
      kv: kv,
      runner: runner,
      pickPaths: () => [picks[0].path, picks[1].path],
    );

    final door = find.byKey(const ValueKey<String>('use-edit-on-many-photos'));
    // Start the batch and wait for the progress line (the first
    // render is gated — the batch is mid-run now).
    await tapUntil(
      tester,
      door,
      find.byKey(const ValueKey<String>('batch-progress')),
    );
    // The position line and the Cancel button are on show.
    expect(find.text('Photo 1 of 2…'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('batch-cancel')), findsOneWidget);

    // Cancel: the stopping line replaces the button. (Plain
    // pumps, not a settle — the progress bar is still turning.)
    await tester.tap(find.byKey(const ValueKey<String>('batch-cancel')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Stopping after this photo…'), findsOneWidget);

    // Let the first render finish (inside runAsync — the flow
    // continues through real futures): the batch must stop
    // there, never starting the second photo.
    await tester.runAsync(() async {
      runner.completeNext();
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (find
            .byKey(const ValueKey<String>('batch-summary'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    await tester.pumpAndSettle();

    // The stopped tally: the finished photo saved, the second
    // never rendered.
    expect(find.text('Stopped — 1 saved.'), findsOneWidget);
    expect(runner.calls, hasLength(1));
    expect(gallerySaves.map((s) => s.$2), ['a (Editor).jpg']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a photo whose render fails is named in the '
      'summary and the rest still save', (tester) async {
    final kv = MemoryKeyValueStore();
    final runner = FailOnPhotoRunner(picks[1].path);
    await pumpPhoto(
      tester,
      kv: kv,
      runner: runner,
      pickPaths: () => [picks[0].path, picks[1].path, picks[2].path],
    );

    await tapUntil(
      tester,
      find.byKey(const ValueKey<String>('use-edit-on-many-photos')),
      find.byKey(const ValueKey<String>('batch-summary')),
    );
    await tester.pumpAndSettle();

    // The tally names the failed photo; the other two saved.
    expect(
      find.text('Done — 2 saved, 1 could not be done: b.png.'),
      findsOneWidget,
    );
    expect(
      gallerySaves.map((s) => s.$2),
      ['a (Editor).jpg', 'c (Editor).jpg'],
    );
    expect(runner.calls, hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('more than 20 picks are trimmed, with the '
      'printed line', (tester) async {
    final kv = MemoryKeyValueStore();
    final runner = FakeFfmpegRunner();
    // 21 picks (p1..p21): one over the cap.
    final many = [for (var i = 3; i < picks.length; i++) picks[i].path];
    expect(many, hasLength(21));
    await pumpPhoto(tester, kv: kv, runner: runner, pickPaths: () => many);

    await tapUntil(
      tester,
      find.byKey(const ValueKey<String>('use-edit-on-many-photos')),
      find.byKey(const ValueKey<String>('batch-summary')),
    );
    await tester.pumpAndSettle();

    // The summary carries the trim line above the tally, and
    // exactly 20 photos were rendered and saved.
    expect(
      find.text('Only the first 20 photos were taken.\nDone — 20 saved.'),
      findsOneWidget,
    );
    expect(runner.calls, hasLength(20));
    expect(gallerySaves, hasLength(20));
    expect(gallerySaves.last.$2, 'p20 (Editor).jpg');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cancelled pick does nothing at all',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final runner = FakeFfmpegRunner();
    await pumpPhoto(tester, kv: kv, runner: runner, pickPaths: () => []);

    await tester.tap(
      find.byKey(const ValueKey<String>('use-edit-on-many-photos')),
    );
    await tester.pumpAndSettle();

    // No panel, no renders, no saves — the row simply stands.
    expect(find.byKey(const ValueKey<String>('batch-summary')), findsNothing);
    expect(find.byKey(const ValueKey<String>('batch-progress')), findsNothing);
    expect(runner.calls, isEmpty);
    expect(gallerySaves, isEmpty);
    expect(
      find.byKey(const ValueKey<String>('use-edit-on-many-photos')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
