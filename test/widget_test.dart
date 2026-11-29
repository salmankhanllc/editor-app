// widget_test.dart — the Beginner Test in automated form (TESTING.md)
// for the fixed CapCut-style editor screen (Wave A): nothing scrolls up
// or down, so every check below works WITHOUT scrolling the page — the
// preview placeholder, all sixteen tools, and the tool panels must
// simply be there, in front of the user, like sal demanded.

import 'dart:convert';
import 'dart:io';

import 'package:editor/main.dart';
import 'package:editor/models/clip_effect.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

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

// Pumps the real app (over an in-memory store) and opens the
// editor the way a user does since the shell wave: the app opens
// on the shell's Home tab, and the big New Video card starts a
// fresh project and pushes the editor for it.
Future<void> openEditorFromShell(WidgetTester tester) async {
  // The app, with the fake store handed in at the root.
  await tester.pumpWidget(EditorApp(keyValueStore: MemoryKeyValueStore()));
  await tester.pumpAndSettle();

  // The Home tab's big New Video card.
  final newVideo = find.byKey(const ValueKey<String>('home-new-video'));
  expect(newVideo, findsOneWidget);
  await tester.tap(newVideo);
  await tester.pumpAndSettle();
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

// The Filters panel's own scroll view (the preset grid + sliders are
// height-capped), addressed via its key (same reason as
// toolLineScrollable above). `.first` for the same reason as the
// Text panel's helper below.
Finder filtersPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('filters-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// The Transition panel's own scroll view (the kind card grid is
// height-capped), addressed via its key.
Finder transitionPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('transition-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// The Sticker panel's own scroll view, addressed via its key.
Finder stickerPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('sticker-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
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
  testWidgets('empty state shows the big add button when there are no clips',
      (tester) async {
    // The app opens on the shell now; New Video opens the editor
    // on a fresh, empty project.
    await openEditorFromShell(tester);

    // The empty state (Wave R1): the big round "+" in the preview,
    // addressed by its key, with its name and one small line under
    // it — what a first-time user sees before touching anything.
    expect(
      find.byKey(const ValueKey<String>('empty-add-video')),
      findsOneWidget,
    );
    expect(find.text('Tap to add your first video'), findsOneWidget);

    // The empty state is explained under the timeline, not left blank.
    expect(find.textContaining('No clips yet'), findsOneWidget);
  });

  testWidgets('timeline card shows a filmstrip when thumbnails exist',
      (tester) async {
    // Two tiny real PNG files standing in for extracted frames (a
    // 1×1 transparent PNG is enough — the card only needs an image
    // it can decode and crop).
    final dir = Directory.systemTemp.createTempSync('editor_frames_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final pngBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8'
      'z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    final frameFiles = [
      File('${dir.path}/frame_a.png')..writeAsBytesSync(pngBytes),
      File('${dir.path}/frame_b.png')..writeAsBytesSync(pngBytes),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: seededState(),
          thumbnailService: FakeThumbnailService(frameFiles),
        ),
      ),
    );
    // The fake answers at once, but the card swaps on the future's
    // completion — pump twice so the filmstrip has painted.
    await tester.pump();
    await tester.pump();

    // Both frames are on the card as images…
    expect(find.byType(Image), findsNWidgets(2));
    // …and the used length rides on its chip (the seeded clip's
    // whole 10 seconds are used).
    expect(find.text('10.0s'), findsOneWidget);
  });

  testWidgets('timeline card keeps the icon look when no frames exist',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: seededState(),
          // The default fake: extraction yielded nothing.
          thumbnailService: FakeThumbnailService(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // No images anywhere: the card is the plain name + length one.
    expect(find.byType(Image), findsNothing);
    expect(find.text('1. test_clip.mp4'), findsOneWidget);
    expect(find.text('10.0s'), findsOneWidget);
  });

  testWidgets('tool line shows all sixteen tools', (tester) async {
    // In through the shell's New Video card, like a user.
    await openEditorFromShell(tester);

    // Every tool sal expects in the one bottom line, in order. The row
    // scrolls sideways on narrow screens, so each label is scrolled
    // into view before it is checked — the page itself never scrolls.
    // The labels are aimed inside the tool line (toolLabel): since
    // Wave R1 the empty state ALSO carries an "Add Video" label, so
    // an unscoped text search would find two.
    for (final label in [
      'Add Video',
      'Trim',
      'Split',
      'Delete',
      'Move Left',
      'Move Right',
      'Size',
      'Filters',
      'Effects',
      'Speed',
      'Transition',
      'Text',
      'Sticker',
      'Audio',
      'Quality',
      'Export',
    ]) {
      await tester.scrollUntilVisible(
        toolLabel(label),
        120,
        scrollable: toolLineScrollable(),
      );
      expect(toolLabel(label), findsOneWidget, reason: 'tool: $label');
    }
  });

  testWidgets('tapping Trim opens the trim panel with the sliders',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: seededState(), thumbnailService: FakeThumbnailService())),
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
      MaterialApp(home: HomeScreen(state: seededState(), thumbnailService: FakeThumbnailService())),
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

  testWidgets('tapping Filters opens the visual library and sliders',
      (tester) async {
    // The state is kept in a variable so the test can prove the panel
    // writes into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // No preset tiles anywhere before the tool is opened.
    expect(find.text('Bright Clean'), findsNothing);

    // Open the Filters tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Filters'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Filters'));
    await tester.pump();

    // The visual library: the grid starts with the None tile and the
    // first presets are on screen at once, each name on its card.
    // Under the grid sit the FIVE adjustment sliders — brightness,
    // contrast, saturation, sharpen, warmth (the preview player
    // never becomes ready for the fake file, so these are the only
    // sliders on screen; the intensity slider joins only once a
    // preset is applied).
    expect(find.text('None'), findsOneWidget);
    expect(find.text('Bright Clean'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(5));

    // Tapping a preset TILE stores that grade on the project...
    await tester.tap(find.text('Bright Clean'));
    await tester.pump();
    expect(state.project.filter.preset, VideoFilterPreset.brightClean);
    // ...and the intensity slider appears (six sliders now).
    expect(find.byType(Slider), findsNWidgets(6));
    expect(find.text('Intensity'), findsOneWidget);

    // A late preset is reachable by scrolling the PANEL down.
    await tester.scrollUntilVisible(
      find.text('Dark'),
      120,
      scrollable: filtersPanelScrollable(),
    );
    expect(find.text('Dark'), findsOneWidget);

    // The None tile clears the grade AND the intensity in one tap:
    // scroll back up, tap it, and both are back at their defaults.
    await tester.scrollUntilVisible(
      find.text('None'),
      -120,
      scrollable: filtersPanelScrollable(),
    );
    await tester.tap(find.text('None'));
    await tester.pump();
    expect(state.project.filter.preset, VideoFilterPreset.none);
    expect(state.project.filter.intensity, 1.0);
  });

  testWidgets('tapping Speed opens the four choices and applies one',
      (tester) async {
    // The state is kept in a variable so the test can prove the panel
    // writes into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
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
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Transition tool from the tool line. With sixteen
    // tools the row is long: scrollUntilVisible can stop with this
    // tool only half in view (its centre off the screen, so a tap
    // would miss) — ensureVisible brings the whole button in first.
    await tester.scrollUntilVisible(
      toolLabel('Transition'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Transition'));
    await tester.pump();
    await tester.tap(toolLabel('Transition'));
    await tester.pump();

    // The panel says where the choice applies, in plain words.
    expect(find.text('Applies between all clips'), findsOneWidget);
    // The first kind cards are on screen at once (the grid starts
    // at "None").
    expect(find.text('None'), findsOneWidget);
    expect(find.text('Dissolve'), findsOneWidget);

    // Tapping a kind card stores that transition on the project.
    await tester.tap(find.text('Dissolve'));
    await tester.pump();
    expect(state.project.transition, TransitionKind.dissolve);

    // The last kind — Zoom In, one of the library wave's additions —
    // is reachable by scrolling the panel, and its card applies too.
    await tester.scrollUntilVisible(
      find.text('Zoom In'),
      120,
      scrollable: transitionPanelScrollable(),
    );
    expect(find.text('Zoom In'), findsOneWidget);
    await tester.tap(find.text('Zoom In'));
    await tester.pump();
    expect(state.project.transition, TransitionKind.zoomIn);
  });

  testWidgets('tapping Effects opens the cards and applies one',
      (tester) async {
    // The state is kept in a variable so the test can prove the panel
    // writes into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // No effect cards anywhere before the tool is opened.
    expect(find.text('Vignette'), findsNothing);

    // Open the Effects tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Effects'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Effects'));
    await tester.pump();

    // The panel names the clip the effect will land on, and the
    // cards are all there, None first.
    expect(find.textContaining('test_clip.mp4'), findsWidgets);
    for (final label in [
      'None',
      'Vignette',
      'Mirror',
      'Negative',
      'Soft Blur',
      'Extra Sharp',
      'Slow Zoom',
    ]) {
      expect(find.text(label), findsOneWidget, reason: 'effect: $label');
    }

    // Tapping a card stores the effect on the selected clip.
    await tester.tap(find.text('Mirror'));
    await tester.pump();
    expect(state.project.clips.single.effect, ClipEffect.mirror);
  });

  testWidgets('tapping Sticker opens the emoji and badge choices',
      (tester) async {
    // The state is kept in a variable so the test can prove the panel
    // writes into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // No sticker choices anywhere before the tool is opened.
    expect(find.text('Badges'), findsNothing);

    // Open the Sticker tool from the tool line (far right — bring
    // the whole button into view before tapping, like Text/Audio).
    await tester.scrollUntilVisible(
      toolLabel('Sticker'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Sticker'));
    await tester.pump();
    await tester.tap(toolLabel('Sticker'));
    await tester.pump();

    // Both groups are headed, and the first emoji are on screen.
    expect(find.text('Emoji'), findsOneWidget);
    expect(find.text('🔥'), findsOneWidget);

    // Tapping an emoji stores it as the project's sticker.
    await tester.tap(find.text('🔥'));
    await tester.pump();
    expect(state.project.sticker.emoji, '🔥');
    expect(state.project.sticker.hasSticker, isTrue);

    // The Badges group sits further down the panel: scroll to the
    // SUBSCRIBE pill and tap it — the badge replaces the emoji in
    // the same single sticker slot.
    await tester.scrollUntilVisible(
      find.text('SUBSCRIBE'),
      120,
      scrollable: stickerPanelScrollable(),
    );
    await tester.tap(find.text('SUBSCRIBE'));
    await tester.pump();
    expect(state.project.sticker.badge, StickerBadge.subscribe);
    expect(state.project.sticker.emoji, '');

    // Remove sticker (at the panel's bottom) clears the slot.
    await tester.scrollUntilVisible(
      find.text('Remove sticker'),
      120,
      scrollable: stickerPanelScrollable(),
    );
    await tester.tap(find.text('Remove sticker'));
    await tester.pump();
    expect(state.project.sticker.hasSticker, isFalse);
  });

  testWidgets('tapping Text opens the title editor and typing stores it',
      (tester) async {
    // The state is kept in a variable so the test can prove the panel
    // writes into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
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

    // The style choices are preview chips now: scroll to the
    // Outline chip (the library wave's fourth style) and tap it —
    // the style stores on the title.
    await tester.scrollUntilVisible(
      find.text('Outline'),
      60,
      scrollable: textPanelScrollable(),
    );
    await tester.tap(find.text('Outline'));
    await tester.pump();
    expect(state.project.title.style, TitleStyle.outline);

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
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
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

    // With music chosen, the two fade checkboxes are live: tapping
    // the fade-in row stores the fade on the audio settings.
    await tester.scrollUntilVisible(
      find.text('Fade music in (1 second)'),
      60,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey<String>('audio-panel-scroll')),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.tap(find.text('Fade music in (1 second)'));
    await tester.pump();
    expect(state.project.audio.musicFadeIn, isTrue);
    expect(state.project.audio.musicFadeOut, isFalse);

    // Remove clears the music from the project again.
    await tester.tap(find.text('Remove'));
    await tester.pump();
    expect(state.project.audio.hasMusic, isFalse);
    expect(find.text('Add music'), findsOneWidget);
  });
}
