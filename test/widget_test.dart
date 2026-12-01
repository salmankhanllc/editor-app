// widget_test.dart — the Beginner Test in automated form (TESTING.md)
// for the fixed CapCut-style editor screen (Wave A): nothing scrolls up
// or down, so every check below works WITHOUT scrolling the page — the
// preview placeholder, all sixteen tools, and the tool panels must
// simply be there, in front of the user, like sal demanded.

import 'dart:convert';
import 'dart:io';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/scope_service.dart';
import 'package:editor/main.dart';
import 'package:editor/models/audio_fix.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_effect.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/motion_track.dart';
import 'package:editor/models/silence_range.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
// material_ui also exports an Easing (Flutter's animation class);
// the Easing these tests name is the motion model's own shelf.
import 'package:material_ui/material_ui.dart' hide Easing;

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

  // The Home tab's big New Video card. (Since wave 46 the
  // first-video card stands above it on an empty library and
  // the card can sit below the fold — scroll it into view
  // before tapping, the shell tests' habit.)
  final newVideo = find.byKey(const ValueKey<String>('home-new-video'));
  expect(newVideo, findsOneWidget);
  await tester.ensureVisible(newVideo);
  await tester.pumpAndSettle();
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

// The Trim panel's own scroll view (its content is height-capped
// since the Ignore row joined it), addressed via its key.
Finder trimPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('trim-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// The Audio panel's own scroll view, addressed via its key (the
// Cut Silences tests scroll inside it the way the music tests do).
Finder audioPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('audio-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// Opens the Audio tool from the tool line (the far-right tool
// needs ensureVisible care, as the music tests found).
Future<void> openAudioTool(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    toolLabel('Audio'),
    120,
    scrollable: toolLineScrollable(),
  );
  await tester.ensureVisible(toolLabel('Audio'));
  await tester.pump();
  await tester.tap(toolLabel('Audio'));
  await tester.pump();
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
    // Start/End labels, plus the Split point slider (wave 34) — the
    // preview player never becomes ready for the fake file, so these
    // three are the only sliders on screen.
    expect(find.text('Selected: test_clip.mp4'), findsOneWidget);
    expect(find.textContaining('Start:'), findsOneWidget);
    expect(find.textContaining('End:'), findsOneWidget);
    expect(find.textContaining('Split point:'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(3));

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
    // Under the grid sit the THIRTEEN sliders — the eleven
    // adjustments (brightness, contrast, saturation, highlights,
    // shadows, sharpen, warmth, tint, and wave 22's Levels trio:
    // black point, midtones, white point) plus Character, which is
    // always shown, plus the Fix section's Denoise at the panel's
    // top (wave 18) (the preview player never becomes ready for
    // the fake file, so these are the only sliders on screen; the
    // intensity slider joins only once a grade is applied).
    expect(find.text('None'), findsOneWidget);
    expect(find.text('Bright Clean'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(13));

    // Tapping a preset TILE stores that grade on the project...
    // (The Fix section leads the panel since wave 18, so the
    // tile is scrolled into view first, as a user would.)
    await tester.scrollUntilVisible(
      find.text('Bright Clean'),
      120,
      scrollable: filtersPanelScrollable(),
    );
    await tester.tap(find.text('Bright Clean'));
    await tester.pump();
    expect(state.project.filter.preset, VideoFilterPreset.brightClean);
    // ...and the intensity slider appears (fourteen sliders now).
    expect(find.byType(Slider), findsNWidgets(14));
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

  testWidgets('Filters panel: the LUT tile invites, then shows the LUT',
      (tester) async {
    // The state is kept in a variable so the test can prove the
    // panel writes into it, not just paints widgets. The preview
    // fake records its chain asks (the LUT tile's route).
    final state = seededState();
    final previews = FakeFilterPreviewService();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: previews,
        ),
      ),
    );
    await tester.pump();

    // Open the Filters tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Filters'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Filters'));
    await tester.pump();

    // The grid's last tile invites a LUT while none is loaded, and
    // the three colour-depth sliders sit in the adjust section
    // (each found by scrolling the panel to it).
    await tester.scrollUntilVisible(
      find.text('Add LUT'),
      120,
      scrollable: filtersPanelScrollable(),
    );
    expect(find.text('Add LUT'), findsOneWidget);
    for (final label in ['Highlights', 'Shadows', 'Tint']) {
      await tester.scrollUntilVisible(
        find.text(label),
        120,
        scrollable: filtersPanelScrollable(),
      );
      expect(find.text(label), findsOneWidget, reason: 'slider: $label');
    }
    // No grade yet: no intensity slider, and the chain route was
    // never asked (the unloaded tile has nothing to preview).
    expect(find.text('Intensity'), findsNothing);
    expect(previews.chainAsks, isEmpty);

    // Load a LUT the way the pick flow does once the importer has
    // stored the file (the picker itself is platform glue, like
    // the other panels' pickers — the state call is the seam).
    state.setFilterLut('/luts/lut_1_warm.cube', 'warm.cube');
    await tester.pump();

    // The tile now shows the LUT's own name instead of the
    // invitation, the intensity slider joins (the LUT is dosed
    // like a preset), and the tile asked the preview service for
    // the LUT's OWN chain under its file-name cache key.
    await tester.scrollUntilVisible(
      find.text('warm.cube'),
      -120,
      scrollable: filtersPanelScrollable(),
    );
    expect(find.text('warm.cube'), findsOneWidget);
    expect(find.text('Add LUT'), findsNothing);
    expect(find.text('Intensity'), findsOneWidget);
    expect(previews.chainAsks, isNotEmpty);
    expect(
      previews.chainAsks.last.$1,
      'lut3d=/luts/lut_1_warm.cube',
    );
    expect(previews.chainAsks.last.$2, 'lut_1_warm.cube');

    // The None tile removes the LUT with the grade: back to no
    // grade, and the tile invites again.
    await tester.scrollUntilVisible(
      find.text('None'),
      -120,
      scrollable: filtersPanelScrollable(),
    );
    await tester.tap(find.text('None'));
    await tester.pump();
    expect(state.project.filter.hasLut, isFalse);
    expect(state.project.filter.preset, VideoFilterPreset.none);
    await tester.scrollUntilVisible(
      find.text('Add LUT'),
      120,
      scrollable: filtersPanelScrollable(),
    );
    expect(find.text('Add LUT'), findsOneWidget);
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
    // fake file, so the panel's sliders are the only ones on screen
    // — since wave 5 there are three music sliders: Music volume
    // plus the envelope composer's Point time and Point level; and
    // since wave 9 the Voice Fix section below adds five more —
    // gate level, compressor strength and the three EQ bands; and
    // since wave 23 the Noise Fix section below adds one more —
    // the Amount dose), and
    // the Video sound switch with its plain-words explanation of
    // Off (wave 9 adds the fix's three stage switches below it:
    // gate, compressor, limiter).
    expect(find.text('Add music'), findsOneWidget);
    expect(find.text('Music volume'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(9));
    expect(find.text('Video sound'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(4));
    expect(find.textContaining('keeps only the music'), findsOneWidget);

    // Flipping the Video sound switch stores the mute choice on
    // the project. The switch is aimed at inside its own row —
    // the panel has more switches below it now.
    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('Video sound'),
          matching: find.byType(Row),
        ),
        matching: find.byType(Switch),
      ),
    );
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

    // Remove clears the music from the project again. The panel
    // grew with wave 5's sections, so scroll back up to the Remove
    // button at the panel's top before tapping it.
    await tester.scrollUntilVisible(
      find.text('Remove'),
      -60,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey<String>('audio-panel-scroll')),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.tap(find.text('Remove'));
    await tester.pump();
    expect(state.project.audio.hasMusic, isFalse);
    expect(find.text('Add music'), findsOneWidget);
  });

  testWidgets('Audio panel: ducking strength and envelope points',
      (tester) async {
    // The state is kept so the test can prove the panel writes
    // into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Audio tool (the far-right tool needs the same
    // ensureVisible care as the music test above).
    await tester.scrollUntilVisible(
      toolLabel('Audio'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Audio'));
    await tester.pump();
    await tester.tap(toolLabel('Audio'));
    await tester.pump();

    // The panel's own scroll view, for reaching its lower sections.
    final panelScroll = find.descendant(
      of: find.byKey(const ValueKey<String>('audio-panel-scroll')),
      matching: find.byType(Scrollable),
    ).first;

    // Music first: ducking and the envelope only live with a song.
    state.setMusic('/music/song.mp3', 'song.mp3');
    await tester.pump();

    // The Ducking section: its header, its plain-words promise,
    // and the four strengths. Tapping Medium stores it.
    await tester.scrollUntilVisible(
      find.text('Ducking'),
      60,
      scrollable: panelScroll,
    );
    expect(find.text('Ducking'), findsOneWidget);
    expect(find.textContaining('dips by itself'), findsOneWidget);
    await tester.tap(find.text('Medium'));
    await tester.pump();
    expect(state.project.audio.ducking.name, 'medium');

    // The envelope: no points yet, so no point rows. The composer
    // starts at 0s at the music's volume (50%): Add point stores
    // exactly that point...
    await tester.scrollUntilVisible(
      find.text('Add point'),
      60,
      scrollable: panelScroll,
    );
    expect(find.text('0.0s \u2014 50%'), findsNothing);
    await tester.tap(find.text('Add point'));
    await tester.pump();
    expect(state.project.audio.envelope.length, 1);
    expect(state.project.audio.envelope.single.at, Duration.zero);
    expect(state.project.audio.envelope.single.level, 0.5);
    // ...and the point lists as a row with its moment and level.
    expect(find.text('0.0s \u2014 50%'), findsOneWidget);

    // The row's delete button removes the point again. The panel
    // grew with wave 8's Cut Silences section below, so scroll
    // back up to the row before tapping it (the music test above
    // does the same for its Remove button).
    await tester.scrollUntilVisible(
      find.text('0.0s — 50%'),
      -60,
      scrollable: panelScroll,
    );
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pump();
    expect(state.project.audio.envelope, isEmpty);
    expect(find.text('0.0s \u2014 50%'), findsNothing);
  });

  testWidgets('Audio panel: envelope shape chips and point curves',
      (tester) async {
    // The state is kept so the test can prove the panel writes
    // into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Audio tool (the far-right tool needs the same
    // ensureVisible care as the other audio tests).
    await tester.scrollUntilVisible(
      toolLabel('Audio'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Audio'));
    await tester.pump();
    await tester.tap(toolLabel('Audio'));
    await tester.pump();

    // The panel's own scroll view, for reaching its lower sections.
    final panelScroll = find.descendant(
      of: find.byKey(const ValueKey<String>('audio-panel-scroll')),
      matching: find.byType(Scrollable),
    ).first;

    // Music first: the chips and curves only live with a song.
    state.setMusic('/music/song.mp3', 'song.mp3');
    await tester.pump();

    // The five one-tap shapes are all there, with the small print
    // that promises the points stay editable afterwards.
    await tester.scrollUntilVisible(
      find.text('Fade In'),
      60,
      scrollable: panelScroll,
    );
    for (final label in [
      'Fade In',
      'Fade Out',
      'Fade In + Out',
      'Dip in the Middle',
      'Swell',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(
      find.textContaining('One tap sets the points'),
      findsOneWidget,
    );

    // One tap on Fade In sets the whole envelope for the seeded
    // 10-second project: silent at 0s, full at 2s, full at the
    // end — every point travelling Smooth.
    await tester.tap(find.text('Fade In'));
    await tester.pump();
    expect(
      state.project.audio.envelope,
      const [
        EnvelopePoint(
          at: Duration.zero,
          level: 0,
          curve: EnvelopeCurve.smooth,
        ),
        EnvelopePoint(
          at: Duration(seconds: 2),
          level: 1,
          curve: EnvelopeCurve.smooth,
        ),
        EnvelopePoint(
          at: Duration(seconds: 10),
          level: 1,
          curve: EnvelopeCurve.smooth,
        ),
      ],
    );

    // Each point row names its point's curve. Tapping the FIRST
    // point's curve button cycles Smooth -> Fast and stores
    // exactly that — the other points keep their Smooth.
    await tester.scrollUntilVisible(
      find.text('0.0s \u2014 0%'),
      60,
      scrollable: panelScroll,
    );
    expect(find.text('Smooth'), findsNWidgets(3));
    await tester.tap(find.text('Smooth').first);
    await tester.pump();
    expect(
      state.project.audio.envelope[0].curve,
      EnvelopeCurve.fast,
    );
    expect(
      state.project.audio.envelope[1].curve,
      EnvelopeCurve.smooth,
    );
    expect(find.text('Fast'), findsOneWidget);

    // And the export args carry the Fast shape on the first
    // segment (the ease-out body over the 0s -> 2s stretch).
    final args = FfmpegCommandBuilder().build(
      project: state.project,
      outputPath: '/out/f.mp4',
    );
    expect(
      args.join(' '),
      contains('0+(1-0)*(1-(1-((t-0)/(2-0)))'),
    );
  });

  testWidgets('Quality panel: the loudness switch stores the choice',
      (tester) async {
    // The state is kept so the test can prove the switch writes
    // into it, not just paints a widget.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Quality tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Quality'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Quality'));
    await tester.pump();
    await tester.tap(toolLabel('Quality'));
    await tester.pump();

    // The switch is there, off, with its plain-words promise.
    expect(find.text('Even out loudness'), findsOneWidget);
    expect(
      find.textContaining('same level \u2014 best for posting'),
      findsOneWidget,
    );
    expect(state.project.evenOutLoudness, isFalse);

    // Flipping it stores the choice on the project.
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(state.project.evenOutLoudness, isTrue);
  });

  testWidgets('Size panel: the Background row stores the fill choice',
      (tester) async {
    // The state is kept so the test can prove the row writes into
    // it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Size tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Size'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Size'));
    await tester.pump();

    // The Background row is there: its label, the three fills,
    // and the black fill's plain-words line. No swatches yet.
    expect(find.text('Background'), findsOneWidget);
    expect(find.text('Black'), findsOneWidget);
    expect(find.text('Blur'), findsOneWidget);
    expect(find.text('Colour'), findsOneWidget);
    expect(
      find.text('Clips that do not fill the shape get black bars.'),
      findsOneWidget,
    );
    expect(state.project.background.fill, BackgroundFill.black);

    // Tapping Blur stores the blur fill and swaps the line.
    await tester.tap(find.text('Blur'));
    await tester.pump();
    expect(state.project.background.fill, BackgroundFill.blur);
    expect(
      find.text(
          'The empty space is filled with a blurred copy of each clip.'),
      findsOneWidget,
    );

    // Tapping Colour stores it and brings up the swatches...
    await tester.tap(find.text('Colour'));
    await tester.pump();
    expect(state.project.background.fill, BackgroundFill.colour);
    // ...one circle per swatch colour: the yellow one is found by
    // its filled decoration.
    final yellowSwatch = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color ==
              const Color(0xFFFFEB3B),
    );
    expect(yellowSwatch, findsOneWidget);
    // Tapping it stores the swatch on the project.
    await tester.tap(yellowSwatch);
    await tester.pump();
    expect(state.project.background.colour, BackgroundColour.yellow);
  });

  testWidgets('Text panel: the Animation chips store the animation',
      (tester) async {
    // The state is kept so the test can prove the chips write
    // into it, not just paint widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Text tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Text'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Text'));
    await tester.pump();
    await tester.tap(toolLabel('Text'));
    await tester.pump();

    // Scroll the panel to the Animation row: its label and the
    // four chips' names.
    await tester.scrollUntilVisible(
      find.text('Animation'),
      60,
      scrollable: textPanelScrollable(),
    );
    expect(find.text('Animation'), findsOneWidget);
    expect(find.text('Typewriter'), findsOneWidget);
    expect(find.text('Rise'), findsOneWidget);
    expect(find.text('Fade'), findsOneWidget);
    expect(state.project.title.animation, TitleAnimation.none);

    // Tapping the Typewriter chip stores the animation...
    await tester.tap(find.text('Typewriter'));
    await tester.pump();
    expect(state.project.title.animation, TitleAnimation.typewriter);

    // ...and tapping Rise replaces it.
    await tester.tap(find.text('Rise'));
    await tester.pump();
    expect(state.project.title.animation, TitleAnimation.rise);

    // Clear (at the panel's bottom) resets the animation with
    // everything else — a cleared title is fully default.
    await tester.scrollUntilVisible(
      find.text('Clear'),
      60,
      scrollable: textPanelScrollable(),
    );
    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(state.project.title.animation, TitleAnimation.none);
  });

  // The slider inside the filter row labelled [label] (the row is
  // the label text's first Row ancestor).
  Finder filterRowSlider(String label) {
    return find.descendant(
      of: find.ancestor(
        of: find.text(label),
        matching: find.byType(Row),
      ),
      matching: find.byType(Slider),
    );
  }

  testWidgets('Filters panel: the Character slider doses the bundle',
      (tester) async {
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Filters tool.
    await tester.scrollUntilVisible(
      toolLabel('Filters'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Filters'));
    await tester.pump();

    // The Character row is there with no grade chosen, and the
    // Intensity row is NOT (no graded branch exists yet).
    await tester.scrollUntilVisible(
      find.text('Character'),
      60,
      scrollable: filtersPanelScrollable(),
    );
    expect(find.text('Character'), findsOneWidget);
    expect(find.text('Intensity'), findsNothing);

    // Drag the Character slider to the end: the dose commits at
    // the drag's end...
    await tester.drag(filterRowSlider('Character'), const Offset(600, 0));
    await tester.pump();
    expect(state.project.filter.character, 1.0);
    // ...and the bundle alone now forms a graded branch, so the
    // Intensity row appears to dose it.
    expect(find.text('Intensity'), findsOneWidget);
  });

  testWidgets('Filters panel: Levels sliders land in the state, and '
      'the Scopes section measures the graded frame', (tester) async {
    final state = seededState();
    // The fake scope renderer: answers nothing (the section keeps
    // its name-only box) and records every ask.
    final scopes = FakeScopeService();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          scopeService: scopes,
        ),
      ),
    );
    await tester.pump();

    // Open the Filters tool.
    await tester.scrollUntilVisible(
      toolLabel('Filters'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Filters'));
    await tester.pump();

    // The Levels trio is there, at the end of the slider list.
    for (final label in ['Black point', 'Midtones', 'White point']) {
      await tester.scrollUntilVisible(
        find.text(label),
        60,
        scrollable: filtersPanelScrollable(),
      );
      expect(find.text(label), findsOneWidget, reason: label);
    }

    // Dragging Black point to the end stores +100 (whole numbers,
    // clamped) in the look, and the levels chain appears. (The
    // row is scrolled back into view first — the loop above left
    // the panel scrolled to White point, and a drag aimed at an
    // off-screen row never reaches its slider.)
    await tester.scrollUntilVisible(
      find.text('Black point'),
      -60,
      scrollable: filtersPanelScrollable(),
    );
    await tester.drag(filterRowSlider('Black point'), const Offset(600, 0));
    await tester.pump();
    expect(state.project.filter.blackPoint, 100);
    expect(state.project.filter.levelsChain, isNotNull);
    // The other two stay where they were.
    expect(state.project.filter.midtones, 0);
    expect(state.project.filter.whitePoint, 0);

    // Reset sliders returns the whole trio to neutral.
    await tester.scrollUntilVisible(
      find.text('Reset sliders'),
      60,
      scrollable: filtersPanelScrollable(),
    );
    await tester.tap(find.text('Reset sliders'));
    await tester.pump();
    expect(state.project.filter.blackPoint, 0);
    expect(state.project.filter.adjustIsNeutral, isTrue);

    // The Scopes section closes the panel: title, the honest
    // small print, the three-way switch and the scope box.
    await tester.scrollUntilVisible(
      find.text('Scopes'),
      60,
      scrollable: filtersPanelScrollable(),
    );
    expect(find.text('Scopes'), findsOneWidget);
    expect(
      find.textContaining('Scopes only measure'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('scope-switch')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('scope-view')),
        findsOneWidget);
    // The section asked the renderer for the default scope — the
    // Histogram of the plain frame (no grade is applied yet).
    expect(scopes.asks, isNotEmpty);
    expect(scopes.asks.last, (ScopeKind.histogram, null));

    // Applying a grade re-asks, now with the project's own chain:
    // the scope measures the GRADED frame.
    state.setFilterPreset(VideoFilterPreset.vivid);
    await tester.pump();
    expect(
      scopes.asks.last,
      (ScopeKind.histogram, 'eq=contrast=1.15:saturation=1.45'),
    );

    // Switching the scope asks for the new kind, same grade.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey<String>('scope-switch')),
        matching: find.text('Vectorscope'),
      ),
    );
    await tester.pump();
    expect(
      scopes.asks.last,
      (ScopeKind.vectorscope, 'eq=contrast=1.15:saturation=1.45'),
    );
    // And the Waveform segment is there too.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('scope-switch')),
        matching: find.text('Waveform'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Speed panel: curves replace the plain speed until None',
      (tester) async {
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Speed tool.
    await tester.scrollUntilVisible(
      toolLabel('Speed'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Speed'));
    await tester.pump();

    // The Curves row: None plus the six named curves.
    final curvesRow = find.byKey(const ValueKey<String>('speed-curves'));
    for (final label in [
      'None',
      'Montage',
      'Hero Time',
      'Bullet Time',
      'Jump Cut',
      'Fast In',
      'Fast Out',
    ]) {
      expect(
        find.descendant(of: curvesRow, matching: find.text(label)),
        findsOneWidget,
        reason: 'curve chip: $label',
      );
    }
    Finder chip(String label) =>
        find.descendant(of: curvesRow, matching: find.text(label));

    // Choose Hero Time: the curve is stored, the plain speed
    // stays parked at 1x, and the clip still plays 10s (Hero
    // Time's pieces sum to the window, ± a microsecond of
    // rounding dust from the thirds).
    await tester.tap(chip('Hero Time'));
    await tester.pump();
    expect(state.project.clips.single.speedCurve, SpeedCurve.heroTime);
    expect(state.project.clips.single.speed, 1.0);
    expect(state.project.clips.single.effectiveDuration.inMicroseconds,
        closeTo(10000000, 2));
    // The plain-speed row is greyed (an Opacity of 0.4 wraps it)
    // and the plain-words hint shows.
    final opacities = tester.widgetList<Opacity>(
      find.ancestor(
        of: find.byType(SegmentedButton<double>),
        matching: find.byType(Opacity),
      ),
    );
    expect(opacities.any((o) => o.opacity == 0.4), isTrue);
    expect(
      find.text('The curve changes the speed as the clip plays. '
          'Pick None to go back to one plain speed.'),
      findsOneWidget,
    );

    // Tapping a greyed speed changes nothing.
    await tester.tap(find.text('2x'));
    await tester.pump();
    expect(state.project.clips.single.speed, 1.0);
    expect(state.project.clips.single.speedCurve, SpeedCurve.heroTime);

    // None hands the clip back: the speed row answers again.
    await tester.tap(chip('None'));
    await tester.pump();
    expect(state.project.clips.single.speedCurve, SpeedCurve.none);
    await tester.tap(find.text('2x'));
    await tester.pump();
    expect(state.project.clips.single.speed, 2.0);
    expect(state.project.clips.single.effectiveDuration,
        const Duration(seconds: 5));
  });

  testWidgets('Text panel: spacing slider and ALL CAPS switch',
      (tester) async {
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Text tool and type the title in mixed case.
    await tester.scrollUntilVisible(
      toolLabel('Text'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Text'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'My Holiday');
    await tester.pump();
    expect(state.project.title.text, 'My Holiday');

    // The spacing slider: drag it right and the tracking stores.
    final spacing =
        find.byKey(const ValueKey<String>('title-letter-spacing'));
    await tester.scrollUntilVisible(
      spacing,
      60,
      scrollable: textPanelScrollable(),
    );
    await tester.drag(spacing, const Offset(600, 0));
    await tester.pump();
    expect(state.project.title.letterSpacing, greaterThan(15));

    // The ALL CAPS switch: the hint says the typed words stay,
    // and they do — only the render capitalises.
    final caps = find.byKey(const ValueKey<String>('title-all-caps'));
    await tester.scrollUntilVisible(
      caps,
      60,
      scrollable: textPanelScrollable(),
    );
    expect(
      find.text('Capitals in the video — the words you typed stay '
          'as they are.'),
      findsOneWidget,
    );
    await tester.tap(caps);
    await tester.pump();
    expect(state.project.title.allCaps, isTrue);
    expect(state.project.title.text, 'My Holiday');
    expect(state.project.title.displayText, 'MY HOLIDAY');
  });

  testWidgets('Trim panel: Ignore clip takes the clip out of the '
      'total, Restore brings it back', (tester) async {
    // The state is kept so the test can prove the panel writes
    // into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // The whole 10 seconds count before anything is ignored.
    expect(find.text('Total length: 10.0s'), findsOneWidget);
    expect(find.text('Ignored'), findsNothing);

    // Open the Trim tool.
    await tester.scrollUntilVisible(
      toolLabel('Trim'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Trim'));
    await tester.pump();

    // The Ignore row is at the panel's bottom: scroll to it and
    // tap it.
    await tester.scrollUntilVisible(
      find.text('Ignore clip'),
      60,
      scrollable: trimPanelScrollable(),
    );
    await tester.tap(find.text('Ignore clip'));
    await tester.pump();

    // The clip is ignored: the flag is set, the total drops to
    // nothing, the timeline card wears the Ignored tag, and the
    // panel now offers the way back.
    expect(state.project.clips.single.ignored, isTrue);
    expect(find.text('Total length: 0.0s'), findsOneWidget);
    expect(find.text('Ignored'), findsOneWidget);
    expect(find.text('Restore clip'), findsOneWidget);

    // Restore: everything returns, exactly as it was.
    await tester.scrollUntilVisible(
      find.text('Restore clip'),
      60,
      scrollable: trimPanelScrollable(),
    );
    await tester.tap(find.text('Restore clip'));
    await tester.pump();
    expect(state.project.clips.single.ignored, isFalse);
    expect(find.text('Total length: 10.0s'), findsOneWidget);
    expect(find.text('Ignored'), findsNothing);
  });

  testWidgets('Audio panel: Cut Silences finds, lists, unticks and '
      'cuts', (tester) async {
    // The state is kept so the test can prove the cut lands in it.
    final state = seededState();
    // The canned scan: two silences in the 10-second clip.
    final finder = FakeSilenceFinder(const [
      SilenceRange(start: Duration(seconds: 3), end: Duration(milliseconds: 4500)),
      SilenceRange(start: Duration(seconds: 6), end: Duration(seconds: 7)),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          silenceFinder: finder,
        ),
      ),
    );
    await tester.pump();
    await openAudioTool(tester);

    // No results list anywhere before the scan runs — the Find
    // button itself is, of course, already there to be tapped.
    expect(find.textContaining('Found 2 silences'), findsNothing);
    expect(find.text('Cut the ticked ones'), findsNothing);

    // Run the scan.
    await tester.scrollUntilVisible(
      find.text('Find silences'),
      60,
      scrollable: audioPanelScrollable(),
    );
    await tester.tap(find.text('Find silences'));
    await tester.pump();
    await tester.pump();

    // The panel asked the finder about exactly the clip's used
    // window (the whole 10 seconds, untrimmed).
    expect(finder.asks, [
      ('/tmp/test_clip.mp4', Duration.zero, const Duration(seconds: 10)),
    ]);
    // The count line and both rows, in the list's clock format.
    expect(find.text('Found 2 silences · 2.5 seconds total'),
        findsOneWidget);
    expect(find.text('0:03.0 – 0:04.5 · 1.5s'), findsOneWidget);
    expect(find.text('0:06.0 – 0:07.0 · 1.0s'), findsOneWidget);

    // Untick the second silence — it must survive the cut.
    await tester.scrollUntilVisible(
      find.text('0:06.0 – 0:07.0 · 1.0s'),
      60,
      scrollable: audioPanelScrollable(),
    );
    await tester.tap(find.text('0:06.0 – 0:07.0 · 1.0s'));
    await tester.pump();

    // Cut what is ticked.
    await tester.scrollUntilVisible(
      find.text('Cut the ticked ones'),
      60,
      scrollable: audioPanelScrollable(),
    );
    await tester.tap(find.text('Cut the ticked ones'));
    await tester.pump();

    // The clip became three pieces: sound / ignored silence /
    // sound (the unticked silence is still inside the last piece,
    // uncut). The outcome line reports the one cut.
    final pieces = state.project.clips;
    expect(pieces.length, 3);
    expect(pieces[0].ignored, isFalse);
    expect(pieces[1].ignored, isTrue);
    expect(pieces[1].trimStart, const Duration(seconds: 3));
    expect(pieces[1].trimEnd, const Duration(milliseconds: 4500));
    expect(pieces[2].ignored, isFalse);
    expect(state.project.totalDuration,
        const Duration(milliseconds: 8500));
    expect(find.text('Ignored'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Cut 1 silence'),
      60,
      scrollable: audioPanelScrollable(),
    );
    expect(find.text('Cut 1 silence'), findsOneWidget);
    // The list retired with the cut.
    expect(find.text('Cut the ticked ones'), findsNothing);
  });

  testWidgets('Audio panel: Cut Silences refuses a sped-up clip',
      (tester) async {
    // A clip at 2x: the scan's v1 scope is plain 1x only.
    final state = seededState();
    state.setSpeed(state.selectedClip!.id, 2.0);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          silenceFinder: FakeSilenceFinder(),
        ),
      ),
    );
    await tester.pump();
    await openAudioTool(tester);

    // The refusal, in the task's plain words — and no Find button.
    await tester.scrollUntilVisible(
      find.text('Cut Silences'),
      60,
      scrollable: audioPanelScrollable(),
    );
    expect(
      find.text('Set the clip to plain 1x speed first'),
      findsOneWidget,
    );
    expect(find.text('Find silences'), findsNothing);
  });

  testWidgets('Audio panel: Cut Silences on a clip with no sound',
      (tester) async {
    // A clip the probe found no audio track in.
    final state = EditorState();
    final clip = state.makeClip(
      sourcePath: '/tmp/quiet.mp4',
      fileName: 'quiet.mp4',
      sourceDuration: const Duration(seconds: 10),
      sourceWidth: 1280,
      sourceHeight: 720,
      hasAudio: false,
    );
    state.addClips([clip]);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          silenceFinder: FakeSilenceFinder(),
        ),
      ),
    );
    await tester.pump();
    await openAudioTool(tester);

    // The plain answer — and no Find button.
    await tester.scrollUntilVisible(
      find.text('Cut Silences'),
      60,
      scrollable: audioPanelScrollable(),
    );
    expect(find.text('This clip has no sound to check.'), findsOneWidget);
    expect(find.text('Find silences'), findsNothing);
  });

  testWidgets('Export refuses in plain words when every clip is '
      'ignored', (tester) async {
    // One clip, ignored: the header Export button stays enabled
    // (the project is not empty) and the refusal must arrive as
    // the Export panel's message.
    final state = seededState();
    state.setClipIgnored(state.selectedClip!.id, true);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          runner: FakeFfmpegRunner(),
        ),
      ),
    );
    await tester.pump();

    // Tap the header Export button.
    await tester.tap(find.byKey(const ValueKey<String>('header-export')));
    await tester.pump();

    // The plain-words refusal, and no render was ever started.
    expect(
      find.textContaining('Nothing to export — every clip is ignored'),
      findsOneWidget,
    );
  });

  testWidgets('Audio panel: Voice Fix presets, switches and '
      'sliders write the selected clip\u2019s fix', (tester) async {
    // The state is kept so the test can prove the panel writes
    // into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Audio tool.
    await openAudioTool(tester);

    // The panel's own scroll view, for reaching the section.
    final panelScroll = audioPanelScrollable();

    // The section: its header, its scope line, and the clip it
    // will fix.
    await tester.scrollUntilVisible(
      find.text('Voice Fix'),
      60,
      scrollable: panelScroll,
    );
    expect(find.text('Voice Fix'), findsOneWidget);
    expect(
      find.textContaining('before the music is mixed in'),
      findsOneWidget,
    );

    // The clip's fix starts untouched, and the Off chip shows it.
    final clipId = state.selectedClip!.id;
    expect(state.project.clips.single.audioFix, const AudioFix());
    ChoiceChip chip(String label) => tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, label),
        );
    expect(chip('Off').selected, isTrue);
    expect(chip('Voice').selected, isFalse);

    // Tapping Voice fills the fix with the preset's numbers, and
    // the chip follows the values.
    await tester.scrollUntilVisible(
      find.widgetWithText(ChoiceChip, 'Voice'),
      60,
      scrollable: panelScroll,
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Voice'));
    await tester.pump();
    expect(state.project.clips.single.audioFix, AudioFix.voice);
    expect(chip('Voice').selected, isTrue);
    expect(chip('Off').selected, isFalse);

    // Tapping Master −1 dB swaps the whole fix for limiter-only.
    await tester.scrollUntilVisible(
      find.widgetWithText(ChoiceChip, 'Master −1 dB'),
      60,
      scrollable: panelScroll,
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Master −1 dB'));
    await tester.pump();
    expect(state.project.clips.single.audioFix, AudioFix.master);

    // The gate switch: off under Master; flipping it adds the
    // gate to the fix and leaves the limiter standing — and now
    // no chip matches, so none shows selected (a custom fix).
    final gateSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('Noise gate'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Switch),
    );
    await tester.scrollUntilVisible(gateSwitch, 60, scrollable: panelScroll);
    await tester.tap(gateSwitch);
    await tester.pump();
    final custom = state.project.clips.single.audioFix;
    expect(custom.gateOn, isTrue);
    expect(custom.limiterOn, isTrue);
    expect(chip('Voice').selected, isFalse);
    expect(chip('Master −1 dB').selected, isFalse);

    // An EQ slider: dragging Low to the right lifts the band in
    // the stored fix (one commit at the drag's end).
    final lowSlider = find.descendant(
      of: find.ancestor(
        of: find.text('Low'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Slider),
    );
    await tester.scrollUntilVisible(lowSlider, 60, scrollable: panelScroll);
    await tester.drag(lowSlider, const Offset(120, 0));
    await tester.pump();
    expect(state.project.clips.single.audioFix.eqLow, greaterThan(0));
    // The fix still belongs to the same clip, and only it.
    expect(state.project.clips.single.id, clipId);
  });

  testWidgets('Audio panel: Voice Fix on a clip with no sound '
      'says so and offers no controls', (tester) async {
    // A clip the probe found no audio track in (the Cut Silences
    // no-sound test's seeding).
    final state = EditorState();
    final clip = state.makeClip(
      sourcePath: '/tmp/quiet.mp4',
      fileName: 'quiet.mp4',
      sourceDuration: const Duration(seconds: 10),
      sourceWidth: 1280,
      sourceHeight: 720,
      hasAudio: false,
    );
    state.addClips([clip]);
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Audio tool.
    await openAudioTool(tester);

    // The section explains itself — and no preset chips stand
    // ready to fix a sound that is not there.
    await tester.scrollUntilVisible(
      find.text('This clip has no sound to fix.'),
      60,
      scrollable: audioPanelScrollable(),
    );
    expect(find.text('This clip has no sound to fix.'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Voice'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Master −1 dB'), findsNothing);
  });

  testWidgets('Quality panel: Check the sound measures the '
      'render and prints the three lines', (tester) async {
    // The fakes: the runner "renders" the measure WAV, the
    // analyser answers the canned levels (a bit quiet, a touch
    // hot, a little hiss — three different verdicts).
    final runner = FakeFfmpegRunner();
    final analyser = FakeSoundAnalyser();
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          runner: runner,
          soundAnalyser: analyser,
          thumbnailService: FakeThumbnailService(),
        ),
      ),
    );
    await tester.pump();

    // Open the Quality tool.
    await tester.scrollUntilVisible(
      toolLabel('Quality'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Quality'));
    await tester.pump();
    await tester.tap(toolLabel('Quality'));
    await tester.pump();

    // The section: its promise line and its button, and no
    // results before any check.
    await tester.scrollUntilVisible(
      find.text('Check the sound'),
      60,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey<String>('quality-panel-scroll')),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(
      find.text('Measures the sound of the video you are about '
          'to export.'),
      findsOneWidget,
    );
    expect(find.textContaining('Loudness:'), findsNothing);

    // Run the check and let the real async flow (fake render +
    // fake measure) finish: runAsync steps out of the fake-async
    // zone while polling for the first line (the tiktok test's
    // pattern for the same reason — the fake render writes a
    // real file).
    await tester.runAsync(() async {
      await tester.tap(find.text('Check the sound'));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find
            .text('Loudness: −15.2 LUFS · aim −14 · a bit quiet')
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pump();

    // The render that was measured: exactly one runner call, and
    // it was the measure command (a WAV, audio only).
    expect(runner.calls.length, 1);
    expect(runner.calls.single, contains('-c:a'));
    expect(runner.calls.single.last, endsWith('.wav'));
    // The analyser was asked about exactly that render.
    expect(analyser.asks.length, 1);
    expect(analyser.asks.single, endsWith('.wav'));

    // The three lines, each value beside its target with its
    // verdict word.
    expect(
      find.text('Loudness: −15.2 LUFS · aim −14 · a bit quiet'),
      findsOneWidget,
    );
    expect(
      find.text('Peak: −0.8 dB · must stay under −1 · too hot'),
      findsOneWidget,
    );
    expect(
      find.text('Quietest: −48 dB · a little background hiss'),
      findsOneWidget,
    );
  });

  testWidgets('Text panel: a Styles tile applies the whole recipe '
      'in one step', (tester) async {
    final state = seededState();
    // A title with a distinctive value in every field a recipe
    // must NOT touch (words, position, timing, bend).
    state.setTitle(const TitleSettings(
      text: 'My Day',
      position: TitlePosition.bottom,
      timing: TitleTiming.first3s,
      bend: 20,
    ));
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Text tool.
    await tester.scrollUntilVisible(
      toolLabel('Text'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Text'));
    await tester.pump();

    // The Styles row is at the panel's top: its label and all
    // six recipe names.
    expect(find.text('Styles'), findsOneWidget);
    for (final name in [
      'Clean White',
      'Big News',
      'Golden',
      'Soft Vlog',
      'Outline Pop',
      'Bar Dark',
    ]) {
      expect(
        find.byKey(ValueKey<String>('title-preset-$name')),
        findsOneWidget,
        reason: 'tile for $name',
      );
    }

    // Tap Golden: the whole recipe lands at once...
    await tester.tap(find.byKey(const ValueKey<String>('title-preset-Golden')));
    await tester.pump();
    var title = state.project.title;
    expect(title.style, TitleStyle.shadow);
    expect(title.color, TitleColor.yellow);
    expect(title.size, TitleSize.large);
    expect(title.letterSpacing, 4);
    expect(title.allCaps, isTrue);
    expect(title.animation, TitleAnimation.rise);
    // ...and the fields outside the recipe are untouched.
    expect(title.text, 'My Day');
    expect(title.position, TitlePosition.bottom);
    expect(title.timing, TitleTiming.first3s);
    expect(title.bend, 20);

    // ONE undo brings the whole pre-tap title back.
    state.undo();
    title = state.project.title;
    expect(title.style, TitleStyle.plain);
    expect(title.color, TitleColor.white);
    expect(title.size, TitleSize.medium);
    expect(title.letterSpacing, 0);
    expect(title.allCaps, isFalse);
    expect(title.animation, TitleAnimation.none);
    expect(title.text, 'My Day');
    expect(title.bend, 20);
  });

  testWidgets('Text panel: Bend slider stores the bend, and the '
      'typewriter limit is said out loud', (tester) async {
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Text tool.
    await tester.scrollUntilVisible(
      toolLabel('Text'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Text'));
    await tester.pump();

    // Scroll the panel to the Bend slider and drag it to the
    // upward end: the bend lands in the state.
    final bendSlider = find.byKey(const ValueKey<String>('title-bend'));
    await tester.scrollUntilVisible(
      bendSlider,
      60,
      scrollable: textPanelScrollable(),
    );
    await tester.drag(bendSlider, const Offset(600, 0));
    await tester.pump();
    expect(state.project.title.bend, TitleSettings.bendMax);

    // The ends' plain words ride along with the slider.
    expect(find.text('Curves down'), findsOneWidget);
    expect(find.text('Curves up'), findsOneWidget);

    // With a plain animation there is no typewriter note...
    expect(
      find.text('Typewriter types letter by letter only on '
          'straight titles.'),
      findsNothing,
    );
    // ...but choosing the Outline Pop recipe (Typewriter) while
    // bent brings the note out: the limit is said where the two
    // choices meet.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('title-preset-Outline Pop')),
      60,
      scrollable: textPanelScrollable(),
    );
    await tester.tap(
        find.byKey(const ValueKey<String>('title-preset-Outline Pop')));
    await tester.pump();
    expect(state.project.title.animation, TitleAnimation.typewriter);
    expect(state.project.title.bend, TitleSettings.bendMax);
    await tester.scrollUntilVisible(
      find.text('Typewriter types letter by letter only on '
          'straight titles.'),
      60,
      scrollable: textPanelScrollable(),
    );
    expect(
      find.text('Typewriter types letter by letter only on '
          'straight titles.'),
      findsOneWidget,
    );
  });

  testWidgets('Text panel: Effects tiles choose the effect in '
      'one undo step, and the typewriter clause is said',
      (tester) async {
    final state = seededState();
    // A typewriter title: choosing an effect must also bring
    // out the panel's clause about when the effect appears.
    state.setTitle(const TitleSettings(
      text: 'My Day',
      animation: TitleAnimation.typewriter,
    ));
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Text tool.
    await tester.scrollUntilVisible(
      toolLabel('Text'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Text'));
    await tester.pump();

    // The Effects row sits under the Styles tiles: its label
    // (scoped to the panel — the tool line has an Effects tool
    // of its own) and all five tiles.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('text-panel-scroll')),
        matching: find.text('Effects'),
      ),
      findsOneWidget,
    );
    for (final effect in TitleEffect.values) {
      expect(
        find.byKey(ValueKey<String>('title-effect-${effect.name}')),
        findsOneWidget,
        reason: 'tile for ${effect.name}',
      );
    }
    // No effect yet: the typewriter clause is not shown.
    expect(
      find.text('Typewriter types letter by letter — and any '
          'title effect appears with the finished word.'),
      findsNothing,
    );

    // Tap Glow: the effect lands on the title...
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('title-effect-glow')),
      60,
      scrollable: textPanelScrollable(),
    );
    await tester.tap(
        find.byKey(const ValueKey<String>('title-effect-glow')));
    await tester.pump();
    expect(state.project.title.effect, TitleEffect.glow);
    // ...and the typewriter clause comes out, where the two
    // choices meet.
    await tester.scrollUntilVisible(
      find.text('Typewriter types letter by letter — and any '
          'title effect appears with the finished word.'),
      60,
      scrollable: textPanelScrollable(),
    );
    expect(
      find.text('Typewriter types letter by letter — and any '
          'title effect appears with the finished word.'),
      findsOneWidget,
    );

    // ONE undo takes the whole effect back off.
    state.undo();
    expect(state.project.title.effect, TitleEffect.none);
  });

  testWidgets('Text panel: a bent title disables the Effects '
      'tiles and says why', (tester) async {
    final state = seededState();
    // A bent title with an effect already stored: the tiles
    // sleep, the limit is printed, and the stored effect is
    // NOT cleared — it waits for a straight title.
    state.setTitle(const TitleSettings(
      text: 'My Day',
      bend: 30,
      effect: TitleEffect.echo,
    ));
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Text tool.
    await tester.scrollUntilVisible(
      toolLabel('Text'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Text'));
    await tester.pump();

    // The printed limit is there, under the Effects row.
    await tester.scrollUntilVisible(
      find.text('Effects work on straight titles — set Bend '
          'to Flat to use them.'),
      60,
      scrollable: textPanelScrollable(),
    );
    expect(
      find.text('Effects work on straight titles — set Bend '
          'to Flat to use them.'),
      findsOneWidget,
    );

    // Tapping a tile does nothing while bent: the stored
    // effect stays exactly as it was.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('title-effect-glow')),
      60,
      scrollable: textPanelScrollable(),
    );
    await tester.tap(
        find.byKey(const ValueKey<String>('title-effect-glow')));
    await tester.pump();
    expect(state.project.title.effect, TitleEffect.echo);
    expect(state.project.title.bend, 30);
  });

  testWidgets('Text panel: a Movement writes the title\u2019s track, '
      'Still clears it, one undo step each', (tester) async {
    final state = seededState();
    // A plain title at the top, whole video (the seeded clip is
    // 10s, so the move's window is 10s).
    state.setTitle(const TitleSettings(text: 'Hello'));
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Text tool.
    await tester.scrollUntilVisible(
      toolLabel('Text'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Text'));
    await tester.pump();

    // The Movement section is headed, and its scope note is
    // printed under the move buttons.
    final slideIn = find.byKey(
      const ValueKey<String>('title-move-slideInLeft'),
    );
    await tester.scrollUntilVisible(
      slideIn,
      60,
      scrollable: textPanelScrollable(),
    );
    expect(find.text('Movement'), findsOneWidget);
    expect(
      find.text("A movement replaces the title's animation while "
          'it is on.'),
      findsOneWidget,
    );

    // Tap Slide In — from left: the documented track lands on the
    // title (off-canvas start, easeOut, landed at 0.6s).
    await tester.tap(slideIn);
    await tester.pump();
    final motion = state.project.title.motion;
    expect(motion, isNotNull);
    expect(motion!.keys.length, 2);
    expect(motion.keys[0].x, -0.55);
    expect(motion.keys[0].easing, Easing.easeOut);
    expect(motion.keys[1].t, 0.6);
    expect(motion.keys[1].x, 0.5);
    expect(motion.keys[1].y, 0.12);
    // The title's words are untouched by the move.
    expect(state.project.title.text, 'Hello');

    // ONE undo takes the whole move back.
    state.undo();
    expect(state.project.title.motion, isNull);
    expect(state.project.title.text, 'Hello');

    // Apply again, then Still clears the track.
    await tester.tap(slideIn);
    await tester.pump();
    expect(state.project.title.motion, isNotNull);
    final still = find.byKey(const ValueKey<String>('title-move-still'));
    await tester.scrollUntilVisible(
      still,
      60,
      scrollable: textPanelScrollable(),
    );
    await tester.tap(still);
    await tester.pump();
    expect(state.project.title.motion, isNull);
  });

  testWidgets('Sticker panel: Pop In writes the sticker\u2019s track, '
      'Still clears it', (tester) async {
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Sticker tool and choose an emoji (the movement
    // needs a sticker to move).
    await tester.scrollUntilVisible(
      toolLabel('Sticker'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.ensureVisible(toolLabel('Sticker'));
    await tester.pump();
    await tester.tap(toolLabel('Sticker'));
    await tester.pump();
    await tester.tap(find.text('🔥'));
    await tester.pump();
    expect(state.project.sticker.hasSticker, isTrue);

    // Scroll to the Movement section and tap Pop In.
    final popIn = find.byKey(
      const ValueKey<String>('sticker-move-popIn'),
    );
    await tester.scrollUntilVisible(
      popIn,
      60,
      scrollable: stickerPanelScrollable(),
    );
    expect(find.text('Movement'), findsOneWidget);
    expect(
      find.text("A movement replaces the sticker's position while "
          'it is on.'),
      findsOneWidget,
    );
    await tester.tap(popIn);
    await tester.pump();
    // The documented Pop In track: 0.3 → 1 with back-out, 0.45s,
    // at the sticker's resting centre (bottom: y 0.88).
    final motion = state.project.sticker.motion;
    expect(motion, isNotNull);
    expect(motion!.keys.length, 2);
    expect(motion.keys[0].scale, 0.3);
    expect(motion.keys[0].easing, Easing.backOut);
    expect(motion.keys[1].t, 0.45);
    expect(motion.keys[1].scale, 1);
    expect(motion.keys[1].y, 0.88);

    // Still clears it again.
    final still = find.byKey(
      const ValueKey<String>('sticker-move-still'),
    );
    await tester.scrollUntilVisible(
      still,
      60,
      scrollable: stickerPanelScrollable(),
    );
    await tester.tap(still);
    await tester.pump();
    expect(state.project.sticker.motion, isNull);
  });
  testWidgets(
      'Filters panel: Polish leads, the Fix section follows, '
      'one step per control', (tester) async {
    // The state is kept in a variable so the test can prove the
    // section writes into it, not just paints widgets.
    final state = seededState();
    await tester.pumpWidget(
      MaterialApp(
          home: HomeScreen(
              state: state, thumbnailService: FakeThumbnailService())),
    );
    await tester.pump();

    // Open the Filters tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Filters'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Filters'));
    await tester.pump();

    // The Polish section leads the panel (wave 50): its title
    // and its one-tap button stand above the Fix section, so a
    // beginner meets the finish before the fine controls.
    expect(find.text('Polish'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('polish-button')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.text('Polish')).dy,
      lessThan(tester.getTopLeft(find.text('Fix')).dy),
    );

    // The Fix section follows: its title, the Denoise slider's
    // row and both switches with their small prints are all in
    // the panel (the controls are scrolled into view before
    // each use below — the section no longer stands at the
    // panel's very top).
    expect(find.text('Fix'), findsOneWidget);
    expect(find.text('Denoise'), findsOneWidget);
    expect(find.text('Auto light & colour'), findsOneWidget);
    expect(
      find.text('Balances dark and bright on its own. It looks '
          'at each picture and stretches the light to fit.'),
      findsOneWidget,
    );
    expect(find.text('Fix old-video flicker'), findsOneWidget);
    expect(find.text('For shaky brightness in old clips.'),
        findsOneWidget);

    // Flipping Auto light lands on the project as ONE undo step:
    // one undo returns the fix to its default.
    final autoLightSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('Auto light & colour'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(autoLightSwitch);
    await tester.pump();
    await tester.tap(autoLightSwitch);
    await tester.pump();
    expect(state.project.fix.autoLight, isTrue);
    state.undo();
    expect(state.project.fix, const FixSettings());

    // Flipping the flicker switch likewise.
    final flickerSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('Fix old-video flicker'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(flickerSwitch);
    await tester.pump();
    await tester.tap(flickerSwitch);
    await tester.pump();
    expect(state.project.fix.fixFlicker, isTrue);
    state.undo();
    expect(state.project.fix, const FixSettings());

    // Dragging Denoise to the end commits dose 100 on lift, as
    // one step (the slider sits in the row labelled Denoise).
    final denoiseSlider = find.descendant(
      of: find.ancestor(
        of: find.text('Denoise'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Slider),
    );
    await tester.ensureVisible(denoiseSlider);
    await tester.pump();
    await tester.drag(denoiseSlider, const Offset(600, 0));
    await tester.pump();
    expect(state.project.fix.denoise, 100);
    state.undo();
    expect(state.project.fix, const FixSettings());
  });

  testWidgets('Filters panel: tile previews include the fix stage',
      (tester) async {
    // A project with a denoise fix already set: every preset
    // tile's preview must then be asked BY CHAIN — the fix ahead
    // of the preset's own chain — never by the plain preset
    // route (which would show the unfixed picture).
    final state = seededState();
    state.setFix(const FixSettings(denoise: 50));
    final previews = FakeFilterPreviewService();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          state: state,
          thumbnailService: FakeThumbnailService(),
          filterPreviewService: previews,
        ),
      ),
    );
    await tester.pump();

    // Open the Filters tool from the tool line.
    await tester.scrollUntilVisible(
      toolLabel('Filters'),
      120,
      scrollable: toolLineScrollable(),
    );
    await tester.tap(toolLabel('Filters'));
    await tester.pump();

    // Chain asks happened (the tiles loaded), and EVERY one of
    // them starts with the fix's chain at dose 50 — with a
    // comma after it when anything rides behind the fix. The
    // one ask that is the fix ALONE is the wave-56 compare
    // strip's: this project's look is neutral, so its current
    // look IS the fix by itself. What the invariant protects
    // is unchanged: no preview is ever asked without the fix.
    expect(previews.chainAsks, isNotEmpty);
    for (final (chain, _) in previews.chainAsks) {
      expect(
        chain == 'hqdn3d=6:4.5:12:9' ||
            chain.startsWith('hqdn3d=6:4.5:12:9,'),
        isTrue,
        reason: 'chain ask without the fix stage: $chain',
      );
    }
  });
}
