// frame_save_test.dart — tests for v2.2.0 wave 58: SAVE THIS
// FRAME AS A PHOTO. The Filters panel's button under the
// Before/After compare strip renders the selected clip's
// current frame — canvas-fitted, graded with the project's
// look at the EXPORT's intensity reading — and delivers it
// into the Gallery's Pictures/Editor album.
//
// Three layers are pinned here:
//   * the position mapping (the frame service's source
//     position for an export-time offset: the model's own
//     machinery, mirrored for a backwards clip, the freeze
//     hold pinned to the window's end);
//   * the composed command (the seek, the canvas fit for
//     each background fill, the fix ahead of the look, and
//     the export's intensity blend below full strength);
//   * the panel flow (button → service → Gallery channel,
//     the "Saved to Pictures." line, failures speaking their
//     real reason, and the project byte-identical throughout
//     — saving a frame is not an edit).
// The real-binary proof lives in frame_save_smoke_test.dart.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/frame_save_service.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// The channel the Gallery delivery talks to (the name
// matches media_saver.dart and MainActivity.kt).
const MethodChannel _channel = MethodChannel('editor/media');

// A runner that always reports failure with a fixed real
// reason (the filter preview test's FailingRunner shape).
class FailingRunner implements FfmpegRunner {
  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    return ExportResult(
      success: false,
      outputPath: outputPath,
      errorMessage: 'the real render reason',
    );
  }
}

// A runner that reports success but writes nothing (a render
// that "finished" without producing the photo).
class SilentRunner implements FfmpegRunner {
  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    return ExportResult(success: true, outputPath: outputPath);
  }
}

// A clip over [path] with the given window and speed setup.
Clip clipOf({
  String path = '/media/clip.mp4',
  Duration trimStart = Duration.zero,
  Duration trimEnd = const Duration(seconds: 10),
  double speed = 1,
  SpeedCurve speedCurve = SpeedCurve.none,
  bool reversed = false,
  Duration freezeDuration = Duration.zero,
}) {
  return Clip(
    id: 'clip-1',
    sourcePath: path,
    fileName: 'clip.mp4',
    sourceDuration: const Duration(seconds: 60),
    trimStart: trimStart,
    trimEnd: trimEnd,
    sourceWidth: 1280,
    sourceHeight: 720,
    speed: speed,
    speedCurve: speedCurve,
    reversed: reversed,
    freezeDuration: freezeDuration,
  );
}

// The composed graph of one argumentsFor call.
String graphOf(List<String> args) =>
    args[args.indexOf('-filter_complex') + 1];

// The seek text of one argumentsFor call.
String seekOf(List<String> args) => args[args.indexOf('-ss') + 1];

void main() {
  group('source position (the model machinery)', () {
    test('a trimmed clip: the window start plus the offset', () {
      // Window 10s..20s at plain speed: 3 export seconds in
      // is 3 source seconds into the window.
      final clip = clipOf(
        trimStart: const Duration(seconds: 10),
        trimEnd: const Duration(seconds: 20),
      );
      expect(
        FfmpegFrameSaveService.sourcePositionFor(
          clip,
          const Duration(seconds: 3),
        ),
        const Duration(seconds: 13),
      );
    });

    test('speed multiplies the offset (2x: 2 export seconds '
        'are 4 source seconds)', () {
      final clip = clipOf(speed: 2);
      expect(
        FfmpegFrameSaveService.sourcePositionFor(
          clip,
          const Duration(seconds: 2),
        ),
        const Duration(seconds: 4),
      );
    });

    test('a speed curve walks its pieces (Hero Time: the '
        'slow middle at half speed)', () {
      // Hero Time over a 9s window: pieces 3s@2x (1.5 export
      // seconds), 3s@0.5x (6 export seconds), 3s@2x. Three
      // export seconds in lands 1.5s into the slow piece:
      // source 3 + 1.5 x 0.5 = 3.75s.
      final clip = clipOf(
        trimEnd: const Duration(seconds: 9),
        speedCurve: SpeedCurve.heroTime,
      );
      expect(
        FfmpegFrameSaveService.sourcePositionFor(
          clip,
          const Duration(seconds: 3),
        ),
        const Duration(milliseconds: 3750),
      );
    });

    test('a backwards clip mirrors the offset from the '
        'window\u2019s end', () {
      // 3 export seconds into a backwards 10s window is the
      // frame 3 source seconds from the window's END.
      final clip = clipOf(reversed: true);
      expect(
        FfmpegFrameSaveService.sourcePositionFor(
          clip,
          const Duration(seconds: 3),
        ),
        const Duration(seconds: 7),
      );
    });

    test('a stored backwards flag over the length cap maps '
        'forwards (the export would not reverse it)', () {
      // 45s window: past Clip.maxReversedLength, so
      // reverseApplies is false and the mapping is the
      // forwards one.
      final clip = clipOf(
        trimEnd: const Duration(seconds: 45),
        reversed: true,
      );
      expect(clip.reverseApplies, isFalse);
      expect(
        FfmpegFrameSaveService.sourcePositionFor(
          clip,
          const Duration(seconds: 3),
        ),
        const Duration(seconds: 3),
      );
    });

    test('an offset inside the freeze hold pins to the '
        'window\u2019s end (the held frame)', () {
      // 4s window + 3s freeze: the played part is 4s; an
      // offset of 6s sits inside the hold and maps to the
      // window's end — the frame that is being held.
      final clip = clipOf(
        trimEnd: const Duration(seconds: 4),
        freezeDuration: const Duration(seconds: 3),
      );
      expect(
        FfmpegFrameSaveService.sourcePositionFor(
          clip,
          const Duration(seconds: 6),
        ),
        const Duration(seconds: 4),
      );
    });
  });

  group('the composed command', () {
    test('seek, canvas fit and one JPEG out', () {
      // A 720p landscape project over a trimmed clip.
      final project = Project(
        canvas: CanvasPreset.landscape169,
        quality: ExportQuality.p720,
        clips: [clipOf()],
      );
      final args = FfmpegFrameSaveService.argumentsFor(
        project: project,
        clip: project.clips.single,
        outputOffset: const Duration(seconds: 3),
        outputPath: '/tmp/frame.jpg',
      );
      // The seek lands on the mapped source position, ahead
      // of the input.
      expect(seekOf(args), '3.000');
      expect(args.indexOf('-ss'), lessThan(args.indexOf('-i')));
      // The fit is the canvas size, black-filled.
      final graph = graphOf(args);
      expect(graph, contains('scale=1280:720'));
      expect(graph, contains('pad=1280:720'));
      expect(graph, contains('color=black'));
      expect(graph, contains('setsar=1,format=yuv420p'));
      // One frame out, as a quality JPEG, mapped from the
      // graph's end.
      expect(
        args.sublist(args.length - 7),
        ['-map', '[fout]', '-frames:v', '1', '-q:v', '2', '/tmp/frame.jpg'],
      );
      // No look, no fix: nothing rides after the format.
      expect(graph, endsWith('format=yuv420p[fout]'));
    });

    test('the canvas follows the project (portrait 1080p)', () {
      final project = Project(clips: [clipOf()]);
      final args = FfmpegFrameSaveService.argumentsFor(
        project: project,
        clip: project.clips.single,
        outputOffset: Duration.zero,
        outputPath: '/tmp/frame.jpg',
      );
      expect(graphOf(args), contains('scale=1080:1920'));
    });

    test('the fix rides ahead of the look, as in a segment',
        () {
      final project = Project(
        clips: [clipOf()],
        fix: const FixSettings(denoise: 30),
        filter: const FilterSettings(
          preset: VideoFilterPreset.warm,
        ),
      );
      final graph = graphOf(
        FfmpegFrameSaveService.argumentsFor(
          project: project,
          clip: project.clips.single,
          outputOffset: Duration.zero,
          outputPath: '/tmp/frame.jpg',
        ),
      );
      // Both chains present, the fix first.
      expect(graph, contains(project.fix.ffmpegChain!));
      expect(graph, contains(VideoFilterPreset.warm.chain));
      expect(
        graph.indexOf(project.fix.ffmpegChain!),
        lessThan(graph.indexOf(VideoFilterPreset.warm.chain)),
      );
      // Full intensity: the plain path — no split, no blend.
      expect(graph, isNot(contains('split=2')));
      expect(graph, isNot(contains('blend=')));
    });

    test('below full intensity the graph is the export\u2019s '
        'blend: graded branch split off, dosed by the '
        'intensity, adjustments after', () {
      final project = Project(
        clips: [clipOf()],
        filter: const FilterSettings(
          preset: VideoFilterPreset.vivid,
          intensity: 0.5,
          saturation: 1.4,
        ),
      );
      final graph = graphOf(
        FfmpegFrameSaveService.argumentsFor(
          project: project,
          clip: project.clips.single,
          outputOffset: Duration.zero,
          outputPath: '/tmp/frame.jpg',
        ),
      );
      // The split, the graded branch carrying the preset's
      // chain, and the blend at the project's intensity.
      expect(graph, contains('split=2[forg][fgrd]'));
      expect(
        graph,
        contains('[fgrd]${VideoFilterPreset.vivid.chain}[fprs]'),
      );
      expect(
        graph,
        contains(
          '[fprs][forg]blend=all_mode=normal:all_opacity=0.5',
        ),
      );
      // The saturation adjustment applies AFTER the blend,
      // in full (the look's own adjust chain).
      final adjust = project.filter.adjustChain!;
      expect(graph, contains(',$adjust[fout]'));
      expect(
        graph.indexOf('blend='),
        lessThan(graph.indexOf(adjust)),
      );
    });

    test('the blurred-copy fill composes its own fit graph',
        () {
      final project = Project(
        clips: [clipOf()],
        background: const BackgroundSettings(
          fill: BackgroundFill.blur,
        ),
      );
      final graph = graphOf(
        FfmpegFrameSaveService.argumentsFor(
          project: project,
          clip: project.clips.single,
          outputOffset: Duration.zero,
          outputPath: '/tmp/frame.jpg',
        ),
      );
      expect(graph, contains('split=2[fbs][ffs]'));
      expect(graph, contains('gblur=sigma='));
      expect(graph, contains('[fbb][ffb]overlay=(W-w)/2:(H-h)/2'));
      // The shared normalisation follows the fit.
      expect(graph, contains('overlay=(W-w)/2:(H-h)/2,setsar=1'));
    });

    test('the flat-colour fill pads in the chosen colour',
        () {
      final project = Project(
        clips: [clipOf()],
        background: const BackgroundSettings(
          fill: BackgroundFill.colour,
          colour: BackgroundColour.blue,
        ),
      );
      final graph = graphOf(
        FfmpegFrameSaveService.argumentsFor(
          project: project,
          clip: project.clips.single,
          outputOffset: Duration.zero,
          outputPath: '/tmp/frame.jpg',
        ),
      );
      expect(
        graph,
        contains(':color=${project.background.ffmpegColour}'),
      );
    });
  });

  group('the service\u2019s failures', () {
    test('a failed run throws the runner\u2019s real reason',
        () async {
      final service = FfmpegFrameSaveService(runner: FailingRunner());
      final project = Project(clips: [clipOf()]);
      await expectLater(
        service.saveFrame(
          project: project,
          clip: project.clips.single,
          outputOffset: Duration.zero,
          outputPath: '/tmp/frame.jpg',
        ),
        throwsA(
          isA<FrameSaveException>().having(
            (e) => e.message,
            'message',
            'the real render reason',
          ),
        ),
      );
    });

    test('a run that wrote nothing throws instead of '
        'answering a phantom photo', () async {
      final service = FfmpegFrameSaveService(runner: SilentRunner());
      final project = Project(clips: [clipOf()]);
      await expectLater(
        service.saveFrame(
          project: project,
          clip: project.clips.single,
          outputOffset: Duration.zero,
          outputPath:
              '${Directory.systemTemp.path}/frame_save_no_write.jpg',
        ),
        throwsA(isA<FrameSaveException>()),
      );
    });
  });

  group('the Filters panel flow', () {
    // A test binding is required to talk to the mock binary
    // messenger.
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      // Remove the mock so no handler leaks between tests.
      messenger.setMockMethodCallHandler(_channel, null);
    });

    // Pumps a fixed stretch of frames instead of
    // pumpAndSettle: the seeded editor's preview spinner
    // never settles (the panel tests' own shape).
    Future<void> pumpFrames(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    // A one-clip state (10s, whole window) with the Warm
    // look standing.
    EditorState seededState() {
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
      return state;
    }

    // Opens the Filters panel over [state] with [saver] as
    // the frame service and brings the save button into
    // view.
    Future<void> openFilters(
      WidgetTester tester,
      EditorState state,
      FakeFrameSaveService saver,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService(),
            filterPreviewService: FakeFilterPreviewService(),
            frameSaveService: saver,
            scopeService: FakeScopeService(),
            fileExists: (_) => true,
          ),
        ),
      );
      await tester.pump();
      // Open the Filters tool from the tool line.
      final toolLabel = find.descendant(
        of: find.byKey(const ValueKey<String>('tool-line')),
        matching: find.text('Filters'),
      );
      await tester.scrollUntilVisible(
        toolLabel,
        120,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(toolLabel);
      await tester.pump();
      await tester.tap(toolLabel);
      await pumpFrames(tester);
      // Bring the save button into the panel's view.
      final button =
          find.byKey(const ValueKey<String>('filters-save-frame'));
      await tester.scrollUntilVisible(
        button,
        80,
        scrollable: find
            .descendant(
              of: find.byKey(
                  const ValueKey<String>('filters-panel-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(button);
      await pumpFrames(tester);
    }

    // Taps the save button, then polls (in real async, the
    // export shelf's shape) until the outcome line stands —
    // the flow's futures are real (the fake service writes a
    // real temp file; the channel is real platform plumbing),
    // which the fake-async zone cannot advance.
    Future<void> tapSaveAndWait(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.tap(
          find.byKey(const ValueKey<String>('filters-save-frame')),
        );
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find
              .byKey(const ValueKey<String>(
                  'filters-save-frame-message'))
              .evaluate()
              .isNotEmpty) {
            break;
          }
          await Future<void>.delayed(
            const Duration(milliseconds: 50),
          );
        }
      });
      // One last pump in the test zone so the found state
      // settles.
      await tester.pump();
    }

    testWidgets('the button renders through the service, '
        'delivers through the Gallery channel, and says '
        'Saved to Pictures. — the project untouched',
        (tester) async {
      // The mock Android side: records the delivery and
      // answers a plausible Pictures location.
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        return 'Pictures/Editor/${call.arguments['name']}';
      });
      final state = seededState();
      final saver = FakeFrameSaveService();
      final before = jsonEncode(state.project.toJson());
      await openFilters(tester, state, saver);

      // Tap the button and wait for the outcome line.
      await tapSaveAndWait(tester);

      // The service was asked once: this project, the
      // selected clip, and — no live player stands in a
      // widget test — the clip's middle frame (5s of its
      // 10s played length).
      expect(saver.asks, hasLength(1));
      final ask = saver.asks.single;
      expect(ask.clip.id, state.project.clips.single.id);
      expect(ask.outputOffset, const Duration(seconds: 5));
      expect(ask.outputPath, endsWith('.jpg'));
      // The delivery: one saveImageToGallery call carrying
      // the rendered file under a dated Editor image name.
      final deliveries = calls
          .where((call) => call.method == 'saveImageToGallery')
          .toList();
      expect(deliveries, hasLength(1));
      final delivery = deliveries.single;
      expect(delivery.arguments['path'], ask.outputPath);
      expect(
        delivery.arguments['name'],
        matches(RegExp(r'^Editor_\d{8}_\d{6}\.jpg$')),
      );
      // The outcome line stands, and the project is
      // byte-identical: saving a frame is not an edit.
      expect(find.text('Saved to Pictures.'), findsOneWidget);
      expect(jsonEncode(state.project.toJson()), before);
    });

    testWidgets('a render failure says the real reason and '
        'delivers nothing', (tester) async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        return 'Pictures/Editor/x.jpg';
      });
      final state = seededState();
      final saver = FakeFrameSaveService(
        error: const FrameSaveException('the real render reason'),
      );
      final before = jsonEncode(state.project.toJson());
      await openFilters(tester, state, saver);

      // Tap the button and wait for the outcome line.
      await tapSaveAndWait(tester);

      // The line carries the service's real reason, and the
      // Gallery was never called.
      expect(
        find.text(
          'Could not save this frame: the real render reason',
        ),
        findsOneWidget,
      );
      expect(calls, isEmpty);
      expect(jsonEncode(state.project.toJson()), before);
    });

    testWidgets('a Gallery failure says its real reason too',
        (tester) async {
      // The mock Android side refuses the delivery with a
      // platform error carrying its own message.
      messenger.setMockMethodCallHandler(_channel, (call) async {
        throw PlatformException(
          code: 'save_failed',
          message: 'the Gallery is full',
        );
      });
      final state = seededState();
      final saver = FakeFrameSaveService();
      await openFilters(tester, state, saver);

      // Tap the button and wait for the outcome line.
      await tapSaveAndWait(tester);

      // The render happened; the delivery's refusal is what
      // the line reports — the platform's own words.
      expect(saver.asks, hasLength(1));
      expect(
        find.text('Could not save this frame: the Gallery is full'),
        findsOneWidget,
      );
    });
  });
}
