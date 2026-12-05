// auto_sfx_flow_test.dart — WAVE 76: Auto SFX in the
// Audio panel, driven through the real editor with the
// fake loudness listener and the fake sound service.
//
// The full flow: two clips and captions stand on the
// project; the Sound effects section offers Auto-place
// sounds; the sheet reviews (a Pop on a caption word,
// an Impact Boom on each clip's loudest second, a
// Whoosh on the cut between the clips, a Ding on a
// question line) and Apply lands all five as real
// PlacedSounds — the export command builder picks them
// up (their files stand as inputs, delayed to their
// moments) — and ONE Undo takes the whole placement
// back.

import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Pumps a fixed stretch of frames instead of
// pumpAndSettle (the panel tests' bounded pump: the
// editor's preview spinner never settles).
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// The loudness series the fake listener answers for
// every window: a flat -30 dB with one -6 dB second at
// index 15 (a +24 dB peak, 15 seconds into each clip).
List<double> flowSeries() {
  // Flat, with the peak second set.
  final series = List<double>.filled(20, -30);
  series[15] = -6;
  return series;
}

// An editor state holding two 20-second clips and
// captions: a "wow" line at 2–5s and a question line
// at 25–28s (inside the second clip's window).
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // Two clips built from made-up probe facts.
  final clipA = state.makeClip(
    sourcePath: '/tmp/test_a.mp4',
    fileName: 'test_a.mp4',
    sourceDuration: const Duration(seconds: 20),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  final clipB = state.makeClip(
    sourcePath: '/tmp/test_b.mp4',
    fileName: 'test_b.mp4',
    sourceDuration: const Duration(seconds: 20),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // Both on the timeline (40 seconds in all).
  state.addClips([clipA, clipB]);
  // The captions, as Auto Captions would have stored
  // them.
  state.setCaptions(
    const CaptionSettings(
      enabled: true,
      lines: [
        CaptionLine(
          startSeconds: 2,
          endSeconds: 5,
          text: 'wow this is great',
        ),
        CaptionLine(
          startSeconds: 25,
          endSeconds: 28,
          text: 'where are we?',
        ),
      ],
    ),
  );
  return state;
}

// Pumps the editor open on [state] with the fake
// seams, and opens the Audio panel (the panel tests'
// shape, mirrored from the Perfect Cuts flow).
Future<void> openAudioPanel(
  WidgetTester tester,
  EditorState state,
  Directory fakeDir,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        state: state,
        keyValueStore: MemoryKeyValueStore(),
        thumbnailService: FakeThumbnailService(),
        filterPreviewService: FakeFilterPreviewService(),
        momentFinder: FakeMomentFinder(series: flowSeries()),
        sfxService: FakeSfxService(fakeDir),
        fileExists: (_) => true,
      ),
    ),
  );
  await pumpFrames(tester);
  // Open the Audio tool from the tool line.
  final label = find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text('Audio'),
  );
  await tester.scrollUntilVisible(
    label,
    120,
    scrollable: find.descendant(
      of: find.byKey(const ValueKey<String>('tool-line')),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.ensureVisible(label);
  await tester.pump();
  await tester.tap(label);
  await pumpFrames(tester);
}

// Scrolls the Audio panel until [finder] shows.
Future<void> revealInAudioPanel(
  WidgetTester tester,
  Finder finder,
) async {
  final scrollable = find
      .descendant(
        of: find.byKey(const ValueKey<String>('audio-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
  await tester.ensureVisible(finder);
  await pumpFrames(tester);
}

void main() {
  group('Auto SFX in the Audio panel', () {
    testWidgets('the full flow: review in the sheet, '
        'apply, and the sounds stand on the project',
        (tester) async {
      // The state and the fakes' folder.
      final state = seededState();
      final fakeDir =
          Directory.systemTemp.createTempSync('auto_sfx_flow');
      await openAudioPanel(tester, state, fakeDir);
      // The section offers Auto-place.
      await revealInAudioPanel(
        tester,
        find.byKey(const ValueKey<String>('audio-auto-sfx-open')),
      );
      expect(find.text('Sound effects'), findsOneWidget);
      // Open the sheet and run the review: all five
      // suggestions stand (see the file header).
      await tester.tap(
        find.byKey(const ValueKey<String>('audio-auto-sfx-open')),
      );
      await pumpFrames(tester);
      expect(
        find.byKey(const ValueKey<String>('auto-sfx-sheet')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('auto-sfx-review')),
      );
      await pumpFrames(tester);
      expect(find.text('Found 5 suggested sounds'), findsOneWidget);
      // Apply: the sheet closes and the section carries
      // the outcome line.
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('auto-sfx-apply')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('auto-sfx-apply')),
      );
      await pumpFrames(tester);
      expect(
        find.byKey(const ValueKey<String>('auto-sfx-sheet')),
        findsNothing,
      );
      await revealInAudioPanel(tester, find.text('Placed 5 sounds'));
      expect(find.text('Placed 5 sounds'), findsOneWidget);
      // The five placements stand on the project, in
      // timeline order, each owning a placed copy (not
      // the library's render).
      final sounds = state.project.sounds;
      expect(sounds, hasLength(5));
      expect(
        sounds.map((s) => s.name),
        ['Pop', 'Impact Boom', 'Whoosh', 'Ding', 'Impact Boom'],
      );
      expect(
        sounds.map((s) => s.at),
        [
          const Duration(seconds: 2),
          const Duration(seconds: 15),
          const Duration(milliseconds: 19650),
          const Duration(seconds: 28),
          const Duration(seconds: 35),
        ],
      );
      for (final sound in sounds) {
        expect(sound.path, contains('placed'));
      }
      // The export engine picks them up: every placed
      // file stands as an input, and the graph delays
      // sounds to their moments (the Pop at 2s, the
      // Whoosh centred on the 20s cut).
      final args = FfmpegCommandBuilder().build(
        project: state.project,
        outputPath: '/out.mp4',
      );
      for (final sound in sounds) {
        expect(args, contains(sound.path));
      }
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(graph, contains('adelay=2000:all=1'));
      expect(graph, contains('adelay=19650:all=1'));
      // ONE Undo takes the whole placement back.
      state.undo();
      expect(state.project.sounds, isEmpty);
    });

    testWidgets('with no clip standing, the section '
        'says so instead of offering the review',
        (tester) async {
      // A project whose only clip is ignored: no
      // timeline stands to read.
      final state = EditorState();
      final clip = state.makeClip(
        sourcePath: '/tmp/test_a.mp4',
        fileName: 'test_a.mp4',
        sourceDuration: const Duration(seconds: 20),
        sourceWidth: 1280,
        sourceHeight: 720,
      );
      state.addClips([clip]);
      state.setClipIgnored(clip.id, true);
      final fakeDir =
          Directory.systemTemp.createTempSync('auto_sfx_empty');
      await openAudioPanel(tester, state, fakeDir);
      // The plain line stands where the button would
      // be, and no button is offered.
      await revealInAudioPanel(
        tester,
        find.textContaining('Add a clip first'),
      );
      expect(
        find.textContaining('Add a clip first'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('audio-auto-sfx-open')),
        findsNothing,
      );
    });
  });
}
