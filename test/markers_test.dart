// markers_test.dart — Wave 34: timeline markers (bookmarks
// for cuts) and the split point they steer.
//
// Four halves:
//   * The MODEL: markers ride the project's JSON (round-trip),
//     load leniently from saves written before markers existed,
//     and are normalised at load — negatives dropped, values
//     past the end pinned to it, near-duplicates merged, the
//     list sorted.
//   * The STATE: addMarker / removeMarker are one undo step
//     each, a duplicate add within the spacing window is a
//     no-op that spends none, and the split point — the middle
//     until set — SNAPS exactly onto a marker within the snap
//     window, so a Split through the stored point lands on the
//     marker to the microsecond.
//   * The EXPORT PIN: markers never reach the export graph —
//     a project with markers builds byte-identical arguments
//     to the same project without.
//   * The WIDGET: the Trim panel's Markers section adds a
//     marker at the split point (the timeline grows its tick,
//     the list grows its row), deletes it again, and a row tap
//     moves the split point onto that marker.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// One plain clip of the given length for direct Project builds.
Clip plainClip(String id, int seconds) {
  return Clip(
    id: id,
    sourcePath: '/videos/$id.mp4',
    fileName: '$id.mp4',
    sourceDuration: Duration(seconds: seconds),
    trimStart: Duration.zero,
    trimEnd: Duration(seconds: seconds),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
}

// A state loaded with clips of the given lengths, in order
// (one addClips call = one undo step; the first clip added is
// the selected one).
EditorState loadedState(List<int> lengthsSeconds) {
  final state = EditorState();
  state.addClips([
    for (var i = 0; i < lengthsSeconds.length; i++)
      state.makeClip(
        sourcePath: '/tmp/clip$i.mp4',
        fileName: 'clip$i.mp4',
        sourceDuration: Duration(seconds: lengthsSeconds[i]),
        sourceWidth: 1280,
        sourceHeight: 720,
      ),
  ]);
  return state;
}

void main() {
  group('markers: the model', () {
    test('round-trip through JSON keeps the markers', () {
      final project = Project(
        clips: [plainClip('a', 10)],
        markers: const [1.5, 4.25, 9.0],
      );
      final restored = Project.fromJson(project.toJson());
      expect(restored.markers, [1.5, 4.25, 9.0]);
    });

    test('a save written before markers existed loads with none',
        () {
      // A full save with the markers key removed — the shape
      // every pre-wave-34 auto-save has.
      final json = Project(clips: [plainClip('a', 10)]).toJson()
        ..remove('markers');
      expect(Project.fromJson(json).markers, isEmpty);
    });

    test('load normalises: negatives dropped, the tail pinned '
        'to the end, the list sorted', () {
      final json = Project(clips: [plainClip('a', 10)]).toJson();
      json['markers'] = [7.0, -1.0, 25.0, 3.0];
      // -1 dropped, 25 pinned to the 10-second end, sorted.
      expect(Project.fromJson(json).markers, [3.0, 7.0, 10.0]);
    });

    test('load merges markers within the spacing window', () {
      final json = Project(clips: [plainClip('a', 10)]).toJson();
      json['markers'] = [2.0, 2.03, 2.5];
      // 2.03 sits within 0.05 of 2.0: one bookmark, not two.
      expect(Project.fromJson(json).markers, [2.0, 2.5]);
    });

    test('markers ride along when other fields change', () {
      final project = Project(
        clips: [plainClip('a', 10)],
        markers: const [2.0],
      );
      final changed = project.copyWith(canvas: CanvasPreset.square11);
      expect(changed.markers, [2.0]);
    });
  });

  group('markers: add and remove', () {
    test('addMarker stores sorted and each add is one undo step',
        () {
      final state = loadedState([10]);
      state.addMarker(7);
      state.addMarker(2);
      expect(state.project.markers, [2.0, 7.0]);
      // One undo per add, latest first (the 2 goes, then the 7)…
      state.undo();
      expect(state.project.markers, [7.0]);
      state.undo();
      expect(state.project.markers, isEmpty);
      // …and the next undo is the clip load itself.
      state.undo();
      expect(state.project.clips, isEmpty);
      expect(state.canUndo, isFalse);
    });

    test('addMarker pins values into the timeline', () {
      final state = loadedState([10]);
      state.addMarker(99);
      state.addMarker(-3);
      expect(state.project.markers, [0.0, 10.0]);
    });

    test('a duplicate add within the spacing window is a no-op '
        'that spends no undo step', () {
      final state = loadedState([10]);
      state.addMarker(2.0);
      // 0.04 away: the same bookmark tapped twice.
      state.addMarker(2.04);
      // 0.06 away: a genuinely different bookmark.
      state.addMarker(2.06);
      expect(state.project.markers, [2.0, 2.06]);
      // Exactly three undo steps exist (load, add, add): the
      // duplicate spent none.
      state.undo();
      expect(state.project.markers, [2.0]);
      state.undo();
      expect(state.project.markers, isEmpty);
      state.undo();
      expect(state.project.clips, isEmpty);
      expect(state.canUndo, isFalse);
    });

    test('an empty project takes no markers', () {
      final state = EditorState();
      state.addMarker(1);
      expect(state.project.markers, isEmpty);
      expect(state.canUndo, isFalse);
    });

    test('removeMarker removes, and an absent value is a no-op',
        () {
      final state = loadedState([10]);
      state.addMarker(3);
      state.addMarker(6);
      state.removeMarker(3);
      expect(state.project.markers, [6.0]);
      // No marker at 4: nothing happens, no undo step spent —
      // proven by the next undo landing on the real remove.
      state.removeMarker(4);
      expect(state.project.markers, [6.0]);
      state.undo();
      expect(state.project.markers, [3.0, 6.0]);
    });
  });

  group('the split point', () {
    test('the default split point is the middle of the used part',
        () {
      final state = loadedState([10]);
      final clip = state.project.clips.single;
      expect(state.splitOffsetFor(clip), const Duration(seconds: 5));
    });

    test('clipStartOffset counts export time: predecessors at '
        'their used lengths, ignored ones as nothing', () {
      final state = loadedState([4, 6]);
      final a = state.project.clips[0];
      final b = state.project.clips[1];
      expect(state.clipStartOffset(a), Duration.zero);
      expect(state.clipStartOffset(b), const Duration(seconds: 4));
      // At 2x the first clip takes half the timeline.
      state.setSpeed(a.id, 2.0);
      expect(state.clipStartOffset(b), const Duration(seconds: 2));
      // Ignored, it takes none of it.
      state.setClipIgnored(a.id, true);
      expect(state.clipStartOffset(b), Duration.zero);
    });

    test('splitPointTimelineSeconds converts the point into '
        'project seconds', () {
      final state = loadedState([4, 6]);
      // First clip selected: its middle, 2s in.
      expect(state.splitPointTimelineSeconds, 2.0);
      // Second clip: starts at 4, its middle is 3 further on.
      state.selectClip(state.project.clips[1].id);
      expect(state.splitPointTimelineSeconds, 7.0);
      // An ignored clip has no timeline position at all.
      state.setClipIgnored(state.project.clips[1].id, true);
      expect(state.splitPointTimelineSeconds, isNull);
      // And neither does no selection.
      state.selectClip(null);
      expect(state.splitPointTimelineSeconds, isNull);
    });

    test('setSplitOffset stores the point, and changing the '
        'selection retires it back to the middle', () {
      final state = loadedState([10, 10]);
      final a = state.project.clips[0];
      final b = state.project.clips[1];
      state.setSplitOffset(const Duration(seconds: 3));
      expect(state.splitOffsetFor(a), const Duration(seconds: 3));
      // A different clip: its own middle, not a's point.
      state.selectClip(b.id);
      expect(state.splitOffsetFor(b), const Duration(seconds: 5));
      // Back to a: the stored point went with the selection.
      state.selectClip(a.id);
      expect(state.splitOffsetFor(a), const Duration(seconds: 5));
    });

    test('SNAP: a set within the snap window lands exactly on '
        'the marker; outside it, the value stands', () {
      final state = loadedState([10]);
      final clip = state.project.clips.single;
      state.addMarker(5.0);
      // 0.10 past the marker: snapped onto it, exactly.
      state.setSplitOffset(const Duration(milliseconds: 5100));
      expect(state.splitOffsetFor(clip), const Duration(seconds: 5));
      // 0.14 before it: still inside the 0.15 window.
      state.setSplitOffset(const Duration(milliseconds: 4860));
      expect(state.splitOffsetFor(clip), const Duration(seconds: 5));
      // 0.16 past it: outside the window — the value stands.
      state.setSplitOffset(const Duration(milliseconds: 5160));
      expect(
        state.splitOffsetFor(clip),
        const Duration(milliseconds: 5160),
      );
    });

    test('a Split through the snapped point cuts exactly on '
        'the marker', () {
      final state = loadedState([10]);
      final clip = state.project.clips.single;
      state.addMarker(5.0);
      // Aim a hair past the marker; the snap does the rest.
      state.setSplitOffset(const Duration(milliseconds: 5100));
      state.splitClip(clip.id, state.splitOffsetFor(clip));
      expect(state.project.clips, hasLength(2));
      expect(
        state.project.clips[0].effectiveDuration,
        const Duration(seconds: 5),
      );
      expect(
        state.project.clips[1].effectiveDuration,
        const Duration(seconds: 5),
      );
    });

    test('moveSplitPointToMarker selects the holding clip and '
        'aims the point at the marker', () {
      final state = loadedState([4, 6]);
      final b = state.project.clips[1];
      state.addMarker(7.0);
      expect(state.moveSplitPointToMarker(7.0), isTrue);
      expect(state.selectedClipId, b.id);
      // 7.0 on the timeline is 3.0 into the second clip.
      expect(state.splitOffsetFor(b), const Duration(seconds: 3));
      expect(state.splitPointTimelineSeconds, 7.0);
      // Past the end of the video: no clip holds it.
      expect(state.moveSplitPointToMarker(99), isFalse);
    });
  });

  group('markers never reach the export', () {
    test('build arguments are byte-identical with and without '
        'markers', () {
      final builder = FfmpegCommandBuilder();
      // The same project twice, differing only in markers.
      Project project(List<double> markers) => Project(
            canvas: CanvasPreset.portrait916,
            quality: ExportQuality.p720,
            clips: [plainClip('a', 4), plainClip('b', 6)],
            markers: markers,
          );
      final plain = project(const []);
      final marked = project(const [1.0, 5.5, 9.0]);
      expect(
        builder.build(project: marked, outputPath: '/out/final.mp4'),
        builder.build(project: plain, outputPath: '/out/final.mp4'),
      );
      expect(
        builder.buildDraft(
            project: marked, outputPath: '/out/draft.mp4'),
        builder.buildDraft(
            project: plain, outputPath: '/out/draft.mp4'),
      );
    });
  });

  // --- Widget halves (the effects panel test's plumbing) ---

  // Pumps a fixed stretch of frames instead of pumpAndSettle:
  // the editor's preview spinner schedules frames forever.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  // The Scrollable inside the video tool line.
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

  // Scrolls inside the Trim panel until [finder] is on screen.
  Future<void> revealInTrimPanel(
    WidgetTester tester,
    Finder finder,
  ) async {
    final scrollable = find
        .descendant(
          of: find.byKey(const ValueKey<String>('trim-panel-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
    await tester.ensureVisible(finder);
    await pumpFrames(tester);
  }

  // Pumps the editor over [state] with the canned services.
  Future<void> pumpEditor(WidgetTester tester, EditorState state) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
        ),
      ),
    );
    await pumpFrames(tester);
  }

  group('markers: the Trim panel', () {
    testWidgets('Add marker drops one at the split point: the '
        'state, the tick and the row all appear; delete undoes '
        'all three', (tester) async {
      final state = loadedState([10]);
      await pumpEditor(tester, state);
      await openTool(tester, 'Trim');

      // The empty state speaks first.
      final emptyLine = find.text(
        'Markers are bookmarks for your cuts. Split snaps to them.',
      );
      await revealInTrimPanel(tester, emptyLine);
      expect(emptyLine, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('marker-tick-0')),
        findsNothing,
      );

      // Add: the split point is the middle of the 10s clip, so
      // the marker lands at 5.0 on the timeline.
      final addButton = find.byKey(const ValueKey<String>('add-marker'));
      await revealInTrimPanel(tester, addButton);
      await tester.tap(addButton);
      await pumpFrames(tester);
      expect(state.project.markers, [5.0]);
      // The timeline wears its tick…
      expect(
        find.byKey(const ValueKey<String>('marker-ticks')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('marker-tick-0')),
        findsOneWidget,
      );
      // …and the list its row, the moment as a clock position.
      final row = find.text('0:05.0');
      await revealInTrimPanel(tester, row);
      expect(row, findsOneWidget);
      expect(emptyLine, findsNothing);

      // Delete: marker, tick and row all go.
      final deleteButton =
          find.byKey(const ValueKey<String>('marker-delete-0'));
      await revealInTrimPanel(tester, deleteButton);
      await tester.tap(deleteButton);
      await pumpFrames(tester);
      expect(state.project.markers, isEmpty);
      expect(
        find.byKey(const ValueKey<String>('marker-tick-0')),
        findsNothing,
      );
      expect(row, findsNothing);
    });

    testWidgets('tapping a marker row moves the split point '
        'onto that marker, across clips', (tester) async {
      final state = loadedState([10, 10]);
      final b = state.project.clips[1];
      // A marker 15s in: inside the second clip.
      state.addMarker(15.0);
      await pumpEditor(tester, state);
      await openTool(tester, 'Trim');

      final row = find.text('0:15.0');
      await revealInTrimPanel(tester, row);
      await tester.tap(row);
      await pumpFrames(tester);
      // The second clip is selected and the point sits at the
      // marker: 5s into it, 15.0 on the timeline.
      expect(state.selectedClipId, b.id);
      expect(state.splitOffsetFor(b), const Duration(seconds: 5));
      expect(state.splitPointTimelineSeconds, 15.0);
    });

    testWidgets('the Split point slider stores its value in '
        'the state on release', (tester) async {
      final state = loadedState([10]);
      final clip = state.project.clips.single;
      await pumpEditor(tester, state);
      await openTool(tester, 'Trim');

      final slider =
          find.byKey(const ValueKey<String>('split-point-slider'));
      await revealInTrimPanel(tester, slider);
      // Tap the track near its left quarter: the stored point
      // lands well left of the middle (the exact fraction
      // depends on the track's padding, so the assertion is a
      // range, not a point).
      final rect = tester.getRect(slider);
      await tester.tapAt(Offset(rect.left + rect.width * 0.25, rect.center.dy));
      await pumpFrames(tester);
      final stored = state.splitOffsetFor(clip);
      expect(stored, lessThan(const Duration(seconds: 4)));
      expect(stored, greaterThan(const Duration(seconds: 1)));
    });
  });
}
