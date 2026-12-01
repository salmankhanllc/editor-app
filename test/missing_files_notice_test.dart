// missing_files_notice_test.dart — the open-time missing-files
// notice (wave 44), widget side: when the editor opens a
// project whose files are partly gone, ONE notice under the
// status line names them, "Got it" dismisses it, and the
// project itself is never touched by the check. Existence is
// answered through the screen's fileExists seam, so no real
// files are involved.

import 'dart:convert';

import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Builds an editor state holding two 10-second clips — the
// first at a path the seam will call present, the second at a
// gone one — plus a music file that is gone too.
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // The clip that is still on the phone.
  final present = state.makeClip(
    sourcePath: '/media/present.mp4',
    fileName: 'present.mp4',
    sourceDuration: const Duration(seconds: 10),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // The clip whose file has left the phone.
  final gone = state.makeClip(
    sourcePath: '/media/gone.mp4',
    fileName: 'gone.mp4',
    sourceDuration: const Duration(seconds: 10),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // Both on the timeline, in that order (Clip 1 and Clip 2).
  state.addClips([present, gone]);
  // A music file, also gone.
  state.setMusic('/media/gone-song.mp3', 'gone-song.mp3');
  return state;
}

// Pumps a fixed stretch of frames (500ms of fake time) instead
// of pumpAndSettle: the video editor's preview spinner (the
// fake clips never become a ready player) schedules frames
// forever, so "settle" never comes on that screen — the
// existing panel tests' bounded pump, copied. The brand kit's
// load (pure-Dart futures over the memory store) lands within
// these pumps, and the open-time check rides it.
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// The notice's box, addressed by its key.
Finder noticeBox() =>
    find.byKey(const ValueKey<String>('missing-files-notice'));

// The Scrollable inside the tool line (the panel tests'
// helper, copied: taps are aimed inside the line to stay
// unambiguous).
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// One tool's label inside the tool line.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// Opens a tool from the tool line (or closes it, when it is
// the open one — the screen's tap-on/tap-off habit).
Future<void> tapTool(WidgetTester tester, String label) async {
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

void main() {
  testWidgets(
      'open with two files gone: the notice names both, Got it '
      'dismisses it, and the project is untouched', (tester) async {
    // The seeded project: Clip 2 and the Music are gone.
    final state = seededState();
    // The project exactly as it stood before the screen opened
    // — the check must leave it byte-for-byte this.
    final projectBefore = jsonEncode(state.project.toJson());

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          // Only the first clip's file is on the phone.
          fileExists: (path) => path == '/media/present.mp4',
        ),
      ),
    );
    await pumpFrames(tester);

    // The notice stands, naming both gaps in the check's order
    // (clips first, then the music), in the brief's sentence.
    expect(noticeBox(), findsOneWidget);
    expect(
      find.text(
        'Some files this project uses could not be found: '
        'Clip 2, Music. '
        'The project still opens — exports will leave those '
        'parts out where they can.',
      ),
      findsOneWidget,
    );

    // The check changed nothing about the project.
    expect(jsonEncode(state.project.toJson()), projectBefore);

    // While a tool panel is open the notice steps aside (the
    // panels' heights are budgeted to the pixel); when the
    // panel closes it stands again — it is not dismissed, only
    // yielded.
    await tapTool(tester, 'Trim');
    expect(noticeBox(), findsNothing);
    await tapTool(tester, 'Trim');
    expect(noticeBox(), findsOneWidget);

    // Got it dismisses the notice for this open.
    await tester.tap(
      find.byKey(const ValueKey<String>('missing-files-got-it')),
    );
    await pumpFrames(tester);
    expect(noticeBox(), findsNothing);
    expect(
      find.textContaining('could not be found'),
      findsNothing,
    );

    // Still nothing changed — dismissing is not an edit either.
    expect(jsonEncode(state.project.toJson()), projectBefore);
  });

  testWidgets('open with everything present: no notice at all',
      (tester) async {
    // The same seeded project, but the seam finds every file.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: FakeFilterPreviewService(),
          fileExists: (_) => true,
        ),
      ),
    );
    await pumpFrames(tester);

    // No notice widget anywhere in the tree, and no sentence.
    expect(noticeBox(), findsNothing);
    expect(find.textContaining('could not be found'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('missing-files-got-it')),
      findsNothing,
    );
  });
}
