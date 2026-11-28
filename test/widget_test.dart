// widget_test.dart — the Beginner Test in automated form (TESTING.md)
// for the fixed CapCut-style editor screen (Wave A): nothing scrolls up
// or down, so every check below works WITHOUT scrolling the page — the
// preview placeholder, all fourteen tools, and the tool panels must
// simply be there, in front of the user, like sal demanded.

import 'package:editor/main.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Builds an editor state holding one 10-second clip, so panel tests can
// open the screen with a clip already selected — no file picking, no
// probing, exactly the state the import flow would have produced.
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts (the file does not need to
  // exist: the preview player fails quietly and the panels still work).
  final clip = state.makeClip(
    sourcePath: '/tmp/test_clip.mp4',
    fileName: 'test_clip.mp4',
    sourceDuration: const Duration(seconds: 10),
    sourceWidth: 1280,
    sourceHeight: 720,
  );
  // Put it on the timeline (this also selects it).
  state.addClips([clip]);
  return state;
}

// The Scrollable inside the tool line, addressed via the row's key.
// scrollUntilVisible needs the scrollable named explicitly here: the
// screen also has a timeline Scrollable, and the default "the one
// Scrollable" lookup fails when there are two.
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// The label of one tool inside the tool line. A tool's name can also
// appear as a panel header (the Trim panel is headed "Trim"), so taps
// are aimed inside the tool line itself to stay unambiguous.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// The Scrollable inside the Filters panel's preset chip row, addressed
// via the row's key (same reason as toolLineScrollable above).
Finder filterChipsScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('filter-presets')),
    matching: find.byType(Scrollable),
  );
}

// The Scrollable inside the Transition panel's kind chip row, addressed
// via the row's key (same reason as toolLineScrollable above).
Finder transitionChipsScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('transition-choices')),
    matching: find.byType(Scrollable),
  );
}

// The Text panel's own scroll view (its content is height-capped on
// short screens), addressed via its key. `.first` because the subtree
// also holds the text field's own internal scroller — the panel's is
// the outer one, first in tree order.
Finder textPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('text-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

void main() {
  testWidgets('preview placeholder shows when there are no clips',
      (tester) async {
    await tester.pumpWidget(const EditorApp());
    await tester.pump();

    // The preview box explains itself in plain words — the exact text
    // a first-time user reads before touching anything.
    expect(find.text('Add a video to start'), findsOneWidget);

    // The empty state is explained under the timeline, not left blank.
    expect(find.textContaining('No clips yet'), findsOneWidget);
  });

  testWidgets('tool line shows all fourteen tools', (tester) async {
    await tester.pumpWidget(const EditorApp());
    await tester.pump();

    // Every tool sal expects in the one bottom line, in order. The row
    // scrolls sideways on narrow screens, so each label is scrolled
    // into view before it is checked — the page itself never scrolls.
    for (final label in [
      'Add Video',
      'Trim',
      'Split',
      'Delete',
      'Move Left',
      'Move Right',
      'Size',
      'Filters',
      'Speed',
      'Transition',
      'Text',
      'Audio',
      'Quality',
      'Export',
    ]) {
      await tester.scrollUntilVisible(
        find.text(label),
        120,
        scrollable: toolLineScrollable(),
      );
      expect(find.text(label), findsOneWidget, reason: 'tool: $label');
    }
  });

  testWidgets('tapping Trim opens the trim panel with the sliders',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: seededState())),
    );
    await tester.pump();

    // No sliders anywhere before a tool is opened.
    expect(find.byType(Slider), findsNothing);

    // Open the Trim tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Trim'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Trim'));
    await tester.pump();

    // The panel names the clip and shows both trim sliders with their
    // Start/End labels (the preview player never becomes ready for the
    // fake file, so these two are the only sliders on screen).
    expect(find.text('Selected: test_clip.mp4'), findsOneWidget);
    expect(find.textContaining('Start:'), findsOneWidget);
    expect(find.textContaining('End:'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(2));

    // Tapping the same tool again closes its panel.
    await tester.tap(toolLabel('Trim'));
    await tester.pump();
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('tapping Size opens the size choices', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: seededState())),
    );
    await tester.pump();

    // The canvas choices live in the Size panel — not on screen yet.
    expect(find.text('9:16'), findsNothing);

    // Open the Size tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Size'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Size'));
    await tester.pump();

    // All four canvas shapes, labelled the way beginners say them.
    expect(find.text('9:16'), findsOneWidget);
    expect(find.text('16:9'), findsOneWidget);
    expect(find.text('1:1'), findsOneWidget);
    expect(find.text('Original'), findsOneWidget);
  });

  testWidgets('tapping Filters opens the presets and sliders',
      (tester) async {
    // The state is kept in a variable so the test can prove the panel
    // writes into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state)),
    );
    await tester.pump();

    // No preset chips anywhere before the tool is opened.
    expect(find.text('Bright Clean'), findsNothing);

    // Open the Filters tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Filters'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Filters'));
    await tester.pump();

    // The first presets are on screen at once (the row starts at
    // "None"), and the three adjustment sliders are all there (the
    // preview player never becomes ready for the fake file, so these
    // three are the only sliders on screen).
    expect(find.text('None'), findsOneWidget);
    expect(find.text('Bright Clean'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(3));

    // Tapping a preset chip stores that grade on the project.
    await tester.tap(find.text('Bright Clean'));
    await tester.pump();
    expect(state.project.filter.preset, VideoFilterPreset.brightClean);

    // The last preset is reachable by scrolling the chip row sideways.
    await tester.scrollUntilVisible(
      find.text('Dark'),
      120,
      scrollable: filterChipsScrollable(),
    );
    expect(find.text('Dark'), findsOneWidget);
  });

  testWidgets('tapping Speed opens the four choices and applies one',
      (tester) async {
    // The state is kept in a variable so the test can prove the panel
    // writes into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state)),
    );
    await tester.pump();

    // Open the Speed tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Speed'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Speed'));
    await tester.pump();

    // All four speed choices, labelled the way every editor labels
    // them.
    for (final label in ['0.5x', '1x', '1.5x', '2x']) {
      expect(find.text(label), findsOneWidget, reason: 'speed: $label');
    }

    // Choosing 2x stores the speed on the clip, and the used duration
    // halves with it (the seeded clip is 10 seconds).
    await tester.tap(find.text('2x'));
    await tester.pump();
    expect(state.project.clips.single.speed, 2.0);
    expect(
      state.project.clips.single.effectiveDuration,
      const Duration(seconds: 5),
    );
  });

  testWidgets('tapping Transition opens the kinds and applies one',
      (tester) async {
    // The state is kept in a variable so the test can prove the panel
    // writes into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state)),
    );
    await tester.pump();

    // Open the Transition tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Transition'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Transition'));
    await tester.pump();

    // The panel says where the choice applies, in plain words.
    expect(find.text('Applies between all clips'), findsOneWidget);
    // The first kinds are on screen at once (the row starts at "None").
    expect(find.text('None'), findsOneWidget);
    expect(find.text('Dissolve'), findsOneWidget);

    // Tapping a kind chip stores that transition on the project.
    await tester.tap(find.text('Dissolve'));
    await tester.pump();
    expect(state.project.transition, TransitionKind.dissolve);

    // The last kind is reachable by scrolling the chip row sideways.
    await tester.scrollUntilVisible(
      find.text('Pixelize'),
      120,
      scrollable: transitionChipsScrollable(),
    );
    expect(find.text('Pixelize'), findsOneWidget);
  });

  testWidgets('tapping Text opens the title editor and typing stores it',
      (tester) async {
    // The state is kept in a variable so the test can prove the panel
    // writes into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state)),
    );
    await tester.pump();

    // No text field anywhere before the tool is opened.
    expect(find.byType(TextField), findsNothing);

    // Open the Text tool from the tool line. scrollUntilVisible can
    // stop with this far-right tool only half in view (its centre off
    // the screen, so a tap would miss) — ensureVisible brings the
    // whole button in before the tap.
    await tester.scrollUntilVisible(
      toolLabel('Text'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Text'));
    await tester.pump();
    await tester.tap(toolLabel('Text'));
    await tester.pump();

    // The editor is there: the words field (with its hint) and the
    // position choices.
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Title text'), findsOneWidget);
    expect(find.text('Top'), findsOneWidget);
    expect(find.text('Center'), findsOneWidget);
    expect(find.text('Bottom'), findsOneWidget);

    // Typing stores the words on the project at once.
    await tester.enterText(find.byType(TextField), 'My Holiday');
    await tester.pump();
    expect(state.project.title.text, 'My Holiday');
    expect(state.project.title.hasTitle, isTrue);

    // Clear empties the title again — no title at export. The button
    // sits at the panel's bottom; on this short test screen the
    // panel's own scroll view has to bring it into view first.
    await tester.scrollUntilVisible(
      find.text('Clear'),
      60,
      scrollable: textPanelScrollable(),
    );
    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(state.project.title.text, '');
    expect(state.project.title.hasTitle, isFalse);
  });

  testWidgets('tapping Audio opens the music panel and its controls',
      (tester) async {
    // The state is kept in a variable so the test can prove the panel
    // reflects it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state)),
    );
    await tester.pump();

    // No music controls anywhere before the tool is opened.
    expect(find.text('Add music'), findsNothing);

    // Open the Audio tool from the tool line. Like Text, this
    // far-right tool can stop only half in view after
    // scrollUntilVisible — ensureVisible brings the whole button in
    // before the tap.
    await tester.scrollUntilVisible(
      toolLabel('Audio'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Audio'));
    await tester.pump();
    await tester.tap(toolLabel('Audio'));
    await tester.pump();

    // All three controls are there: the Add music row, the Music
    // volume slider (the preview player never becomes ready for the
    // fake file, so it is the only slider on screen), and the Video
    // sound switch with its plain-words explanation of Off.
    expect(find.text('Add music'), findsOneWidget);
    expect(find.text('Music volume'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('Video sound'), findsOneWidget);
    expect(find.byType(Switch), findsOneWidget);
    expect(find.textContaining('keeps only the music'), findsOneWidget);

    // Flipping the switch stores the mute choice on the project.
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(state.project.audio.originalMuted, isTrue);

    // Choosing music in the state swaps the Add button for the
    // file's name and a Remove button.
    state.setMusic('/music/song.mp3', 'song.mp3');
    await tester.pump();
    expect(find.text('song.mp3'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    expect(find.text('Add music'), findsNothing);

    // Remove clears the music from the project again.
    await tester.tap(find.text('Remove'));
    await tester.pump();
    expect(state.project.audio.hasMusic, isFalse);
    expect(find.text('Add music'), findsOneWidget);
  });
}
