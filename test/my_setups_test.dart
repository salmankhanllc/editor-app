// my_setups_test.dart — tests for v2.2.0 wave 51: My Setups
// (Named States). Three layers, mirroring the My Looks tests:
//   * the model (SavedSetup.capture holds EXACTLY the held
//     slots — never words, lines or file paths; the LUT and
//     photo-sticker rules; the JSON round-trip),
//   * the store (SetupsStore: persistence round-trip, the
//     cap that refuses without evicting, delete, rename,
//     damaged entries skipped),
//   * the state and the shelf (applySetup lands the whole
//     bundle in ONE undo step and leaves the rest of the
//     project its own; the Filters panel's save / apply /
//     rename / delete flows and the full-shelf explanation).

import 'dart:convert';

import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/logo_settings.dart';
import 'package:editor/models/motion_track.dart';
import 'package:editor/models/overlay_settings.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/saved_setup.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/setups_store.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A project with something in EVERY slot — held and unheld
// alike — so the capture test can prove exactly which slots
// a setup takes and which it leaves behind.
Project richProject() {
  return Project(
    clips: const [],
    filter: const FilterSettings(
      preset: VideoFilterPreset.goldenHour,
      intensity: 0.8,
      character: 0.3,
      brightness: 0.1,
      sharpen: 20,
    ),
    fix: const FixSettings(denoise: 30, autoLight: true),
    transition: TransitionKind.dissolve,
    title: const TitleSettings(
      text: 'My Holiday',
      style: TitleStyle.shadow,
      position: TitlePosition.center,
      size: TitleSize.large,
      color: TitleColor.yellow,
      customArgb: 0xFF123456,
      animation: TitleAnimation.rise,
      bend: 40,
      // The unheld title fields, set on purpose:
      effect: TitleEffect.glow,
      timing: TitleTiming.first3s,
      letterSpacing: 5,
      allCaps: true,
      motion: MotionTrack(custom: true),
    ),
    audio: const AudioSettings(
      musicPath: '/music/song.mp3',
      musicName: 'song.mp3',
      musicVolume: 0.4,
      ducking: DuckingStrength.strong,
    ),
    sticker: const StickerSettings(
      emoji: '🔥',
      position: TitlePosition.top,
      size: TitleSize.small,
      timing: TitleTiming.first5s,
    ),
    logo: const LogoSettings(enabled: true),
    overlay: const OverlaySettings(
      enabled: true,
      sourcePath: '/media/overlay.mp4',
    ),
    captions: const CaptionSettings(
      enabled: true,
      lines: [
        CaptionLine(startSeconds: 0, endSeconds: 2, text: 'Hello'),
      ],
      style: CaptionStyle(
        size: CaptionSize.large,
        background: CaptionBackground.plain,
        color: TitleColor.red,
      ),
    ),
    background: const BackgroundSettings(
      fill: BackgroundFill.blur,
    ),
    evenOutLoudness: true,
  );
}

// ---- shared video-editor helpers (the my_looks_test habits) --

// Builds an editor state holding one 10-second clip, so panel
// tests open the screen with a clip already selected.
EditorState seededState() {
  // A fresh state, as the app would start with.
  final state = EditorState();
  // One clip built from made-up probe facts (the file does not
  // need to exist: the preview player fails quietly).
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

// The label of one tool inside the video editor's tool line.
Finder toolLabel(String label) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.text(label),
  );
}

// The Scrollable inside the video tool line.
Finder toolLineScrollable() {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('tool-line')),
    matching: find.byType(Scrollable),
  );
}

// The video Filters panel's own scroll view.
Finder filtersPanelScrollable() {
  return find
      .descendant(
        of: find.byKey(const ValueKey<String>('filters-panel-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
}

// Pumps the video editor over the given state and fake store.
Future<void> pumpVideoEditor(
  WidgetTester tester, {
  required EditorState state,
  required MemoryKeyValueStore kv,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        state: state,
        keyValueStore: kv,
        thumbnailService: FakeThumbnailService(),
        filterPreviewService: FakeFilterPreviewService(),
      ),
    ),
  );
  await tester.pump();
}

// Opens the video Filters panel from the tool line.
Future<void> openVideoFilters(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    toolLabel('Filters'),
    120,
    scrollable: toolLineScrollable(),
  );
  await tester.ensureVisible(toolLabel('Filters'));
  await tester.pump();
  await tester.tap(toolLabel('Filters'));
  await tester.pump();
}

// Scrolls the video Filters panel until [finder] is on screen.
Future<void> scrollPanelTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    120,
    scrollable: filtersPanelScrollable(),
  );
  await tester.pump();
}

// Pumps a fixed stretch of frames instead of pumpAndSettle:
// the video editor's preview spinner never settles on the
// fake clip (the my_looks_test habit).
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('SavedSetup.capture — exactly the held slots', () {
    test('held slots land; words, lines and files never do', () {
      // Capture the rich project's setup.
      final setup = SavedSetup.capture(name: 'Rich', project: richProject());

      // The held slots, one by one.
      expect(setup.filter.preset, VideoFilterPreset.goldenHour);
      expect(setup.filter.intensity, 0.8);
      expect(setup.filter.character, 0.3);
      expect(setup.filter.brightness, 0.1);
      expect(setup.filter.sharpen, 20);
      expect(setup.fix, const FixSettings(denoise: 30, autoLight: true));
      expect(setup.transition, TransitionKind.dissolve);
      expect(setup.evenOutLoudness, isTrue);
      expect(setup.ducking, DuckingStrength.strong);
      // Title style fields — and ONLY those.
      expect(setup.titleStyle.style, TitleStyle.shadow);
      expect(setup.titleStyle.position, TitlePosition.center);
      expect(setup.titleStyle.size, TitleSize.large);
      expect(setup.titleStyle.color, TitleColor.yellow);
      expect(setup.titleStyle.customArgb, 0xFF123456);
      expect(setup.titleStyle.animation, TitleAnimation.rise);
      expect(setup.titleStyle.bend, 40);
      // The words are NOT held, and neither are the unheld
      // style-adjacent fields (they sit at their defaults).
      expect(setup.titleStyle.text, '');
      expect(setup.titleStyle.effect, TitleEffect.none);
      expect(setup.titleStyle.timing, TitleTiming.wholeVideo);
      expect(setup.titleStyle.letterSpacing, 0);
      expect(setup.titleStyle.allCaps, isFalse);
      expect(setup.titleStyle.motion, isNull);
      // Sticker kind and placement are held.
      expect(setup.sticker.emoji, '🔥');
      expect(setup.sticker.position, TitlePosition.top);
      expect(setup.sticker.size, TitleSize.small);
      expect(setup.sticker.timing, TitleTiming.first5s);
      expect(setup.stickerWasPhoto, isFalse);
      // The caption STYLE is held.
      expect(setup.captionStyle.size, CaptionSize.large);
      expect(setup.captionStyle.background, CaptionBackground.plain);
      expect(setup.captionStyle.color, TitleColor.red);
      // No gap: nothing file-shaped was in the held slots.
      expect(setup.gapNote, '');
      // And the stored JSON carries no file path and no words
      // from anywhere in the project: not the music file, not
      // the overlay file, not the title's words, not a
      // caption line's words.
      final stored = jsonEncode(setup.toJson());
      expect(stored.contains('song.mp3'), isFalse);
      expect(stored.contains('overlay.mp4'), isFalse);
      expect(stored.contains('My Holiday'), isFalse);
      expect(stored.contains('Hello'), isFalse);
    });

    test('a LUT look is recorded by name only (wave 35 rule)', () {
      // A project graded through a LUT file.
      final project = Project(
        clips: const [],
        filter: const FilterSettings(
          lutPath: '/luts/teal.cube',
          lutName: 'Teal.cube',
          intensity: 0.7,
          warmth: 10,
        ),
      );
      final setup = SavedSetup.capture(name: 'LUT', project: project);
      // The stored recipe keeps the name, loses the path, and
      // keeps everything else.
      expect(setup.filter.lutPath, isNull);
      expect(setup.filter.lutName, 'Teal.cube');
      expect(setup.filter.intensity, 0.7);
      expect(setup.filter.warmth, 10);
      expect(setup.namesLut, isTrue);
      // What an apply would land: no LUT, the rest intact.
      expect(setup.filterToApply.lutPath, isNull);
      expect(setup.filterToApply.lutName, '');
      expect(setup.filterToApply.intensity, 0.7);
      expect(setup.filterToApply.warmth, 10);
      // The gap is named, with the LUT's own name in it.
      expect(
        setup.gapNote,
        'This setup used a LUT file (“Teal.cube”), which is '
        'not in the setup — the rest of the setup was applied.',
      );
      // The stored JSON never carries the sender-side path.
      expect(jsonEncode(setup.toJson()).contains('/luts/'), isFalse);
    });

    test('a photo sticker becomes the fact, never the path', () {
      // A project whose sticker is one of the user's photos.
      final project = Project(
        clips: const [],
        sticker: const StickerSettings(
          imagePath: '/stickers/sticker_1_cat.png',
          position: TitlePosition.center,
          size: TitleSize.large,
          timing: TitleTiming.first3s,
        ),
      );
      final setup = SavedSetup.capture(name: 'Photo', project: project);
      // The fact is held; the kind and the path are not.
      expect(setup.stickerWasPhoto, isTrue);
      expect(setup.sticker.imagePath, '');
      expect(setup.sticker.emoji, '');
      expect(setup.sticker.badge, isNull);
      // Its placement still travels.
      expect(setup.sticker.position, TitlePosition.center);
      expect(setup.sticker.size, TitleSize.large);
      expect(setup.sticker.timing, TitleTiming.first3s);
      // The gap is named in plain words.
      expect(
        setup.gapNote,
        'This setup used one of your sticker photos, which is '
        'not in the setup — the rest of the setup was applied.',
      );
      expect(
        jsonEncode(setup.toJson()).contains('sticker_1_cat'),
        isFalse,
      );
    });

    test('the JSON round-trip restores the same setup', () {
      // Capture, store, rebuild: the same setup comes back.
      final setup = SavedSetup.capture(name: 'Rich', project: richProject());
      final parsed = SavedSetup.tryParse(setup.toJson());
      expect(parsed, isNotNull);
      expect(parsed!.sameSetupAs(setup), isTrue);
      // A wrong shape is refused, never half-read.
      expect(SavedSetup.tryParse('nope'), isNull);
      expect(SavedSetup.tryParse({'name': '  '}), isNull);
      expect(SavedSetup.tryParse({'name': 'X'}), isNull);
    });
  });

  group('SetupsStore — the shelf', () {
    test('persistence round-trip over the same store', () async {
      // Save two setups through one store instance…
      final kv = MemoryKeyValueStore();
      final store = SetupsStore(kv);
      await store.addSetup(
        SavedSetup.capture(name: 'First', project: richProject()),
      );
      await store.addSetup(
        SavedSetup.capture(name: 'Second', project: Project.empty()),
      );
      // …and read them back through a NEW store over the same
      // key-value store (the app-restart shape): newest first,
      // bundles intact.
      final shelf = await SetupsStore(kv).load();
      expect(shelf.map((s) => s.name), ['Second', 'First']);
      expect(
        shelf.last.sameSetupAs(
          SavedSetup.capture(name: 'First', project: richProject()),
        ),
        isTrue,
      );
    });

    test('a full shelf refuses a save — nothing evicted, '
        'nothing lost', () async {
      // Fill the shelf to the cap.
      final kv = MemoryKeyValueStore();
      final store = SetupsStore(kv);
      for (var i = 1; i <= SetupsStore.maxSetups; i++) {
        await store.addSetup(
          SavedSetup.capture(name: 'Setup $i', project: Project.empty()),
        );
      }
      expect((await store.load()).length, SetupsStore.maxSetups);
      // One more save: the shelf comes back exactly as it
      // stood — the new setup is NOT in, and the oldest
      // ('Setup 1', at the end) is still there.
      final after = await store.addSetup(
        SavedSetup.capture(name: 'One Too Many', project: Project.empty()),
      );
      expect(after.length, SetupsStore.maxSetups);
      expect(after.any((s) => s.name == 'One Too Many'), isFalse);
      expect(after.last.name, 'Setup 1');
      expect((await store.load()).length, SetupsStore.maxSetups);
    });

    test('delete removes only the named setup; rename keeps '
        'the place and the bundle', () async {
      // A shelf of two.
      final kv = MemoryKeyValueStore();
      final store = SetupsStore(kv);
      final first =
          SavedSetup.capture(name: 'First', project: richProject());
      final second =
          SavedSetup.capture(name: 'Second', project: Project.empty());
      await store.addSetup(first);
      await store.addSetup(second);
      // Rename the older one: same place (the end), same
      // bundle, new name.
      final renamed = await store.renameSetup(first, 'First (v2)');
      expect(renamed.map((s) => s.name), ['Second', 'First (v2)']);
      expect(renamed.last.filter.preset, VideoFilterPreset.goldenHour);
      // Delete the newer one: only it goes.
      final afterDelete = await store.deleteSetup(second);
      expect(afterDelete.map((s) => s.name), ['First (v2)']);
      // Deleting what is not there changes nothing.
      final unchanged = await store.deleteSetup(second);
      expect(unchanged.map((s) => s.name), ['First (v2)']);
    });

    test('damaged entries are skipped, never fatal', () async {
      // A shelf whose save holds one sound setup, one entry
      // that is not a setup at all, and one blank-named entry.
      final kv = MemoryKeyValueStore();
      final good =
          SavedSetup.capture(name: 'Good', project: Project.empty());
      await kv.setString(
        SetupsStore.setupsKey,
        jsonEncode([
          good.toJson(),
          {'name': 'Broken'},
          'not even a map',
          {'name': '   ', 'filter': good.toJson()['filter']},
        ]),
      );
      final shelf = await SetupsStore(kv).load();
      expect(shelf.map((s) => s.name), ['Good']);
      // An unreadable save reads as an empty shelf.
      await kv.setString(SetupsStore.setupsKey, 'not json');
      expect(await SetupsStore(kv).load(), isEmpty);
    });
  });

  group('EditorState.applySetup — one undo step', () {
    test('every held slot lands at once; the project\'s own '
        'content stays its own; one Undo restores it exactly',
        () {
      // The setup, captured from the rich project.
      final setup = SavedSetup.capture(name: 'Rich', project: richProject());
      // The target: a different project with its own words,
      // lines, music and unheld fields.
      final target = EditorState(
        initialProject: Project(
          clips: const [],
          title: const TitleSettings(
            text: 'Mine Own Words',
            effect: TitleEffect.splice,
            timing: TitleTiming.first5s,
            letterSpacing: 8,
            allCaps: true,
          ),
          audio: const AudioSettings(
            musicPath: '/music/mine.mp3',
            musicName: 'mine.mp3',
            musicVolume: 0.9,
          ),
          captions: const CaptionSettings(
            enabled: true,
            lines: [
              CaptionLine(
                startSeconds: 1,
                endSeconds: 3,
                text: 'My line',
              ),
            ],
          ),
        ),
      );
      // The target as it stood, for the undo comparison.
      final before = jsonEncode(target.project.toJson());

      // One tap.
      target.applySetup(setup);
      final applied = target.project;
      // The held slots landed.
      expect(applied.filter.preset, VideoFilterPreset.goldenHour);
      expect(applied.filter.intensity, 0.8);
      expect(applied.fix.denoise, 30);
      expect(applied.transition, TransitionKind.dissolve);
      expect(applied.evenOutLoudness, isTrue);
      expect(applied.audio.ducking, DuckingStrength.strong);
      expect(applied.title.style, TitleStyle.shadow);
      expect(applied.title.position, TitlePosition.center);
      expect(applied.title.size, TitleSize.large);
      expect(applied.title.color, TitleColor.yellow);
      expect(applied.title.customArgb, 0xFF123456);
      expect(applied.title.animation, TitleAnimation.rise);
      expect(applied.title.bend, 40);
      expect(applied.sticker.emoji, '🔥');
      expect(applied.captions.style.size, CaptionSize.large);
      expect(applied.captions.style.color, TitleColor.red);
      // The unheld slots never moved.
      expect(applied.title.text, 'Mine Own Words');
      expect(applied.title.effect, TitleEffect.splice);
      expect(applied.title.timing, TitleTiming.first5s);
      expect(applied.title.letterSpacing, 8);
      expect(applied.title.allCaps, isTrue);
      expect(applied.audio.musicPath, '/music/mine.mp3');
      expect(applied.audio.musicVolume, 0.9);
      expect(applied.captions.enabled, isTrue);
      expect(applied.captions.lines.single.text, 'My line');

      // ONE Undo takes the whole apply back, exactly.
      expect(target.canUndo, isTrue);
      target.undo();
      expect(jsonEncode(target.project.toJson()), before);
      expect(target.canUndo, isFalse);
    });

    test('a LUT setup applies the rest and clears the LUT', () {
      // A setup whose look names a LUT.
      final setup = SavedSetup.capture(
        name: 'LUT',
        project: Project(
          clips: const [],
          filter: const FilterSettings(
            lutPath: '/luts/teal.cube',
            lutName: 'Teal.cube',
            warmth: 10,
          ),
        ),
      );
      // Applied to a plain project: no LUT lands (no path is
      // ever pointed at), the rest of the recipe does.
      final target = EditorState();
      target.applySetup(setup);
      expect(target.project.filter.lutPath, isNull);
      expect(target.project.filter.lutName, '');
      expect(target.project.filter.warmth, 10);
    });
  });

  group('video Filters — My Setups', () {
    testWidgets('save flow: button, dialog, row appears',
        (tester) async {
      // The state (with a grade, so the setup has something
      // in it) and the fake store.
      final state = seededState();
      state.setFilterPreset(VideoFilterPreset.vivid);
      final kv = MemoryKeyValueStore();
      await pumpVideoEditor(tester, state: state, kv: kv);
      await openVideoFilters(tester);

      // The section stands under My Looks, with its cap rule
      // printed where the shelf lives.
      await scrollPanelTo(
        tester,
        find.byKey(const ValueKey<String>('save-this-setup')),
      );
      expect(find.text('My Setups'), findsOneWidget);
      expect(
        find.text('Up to 12 setups are kept. When the shelf '
            'is full, delete one to save another.'),
        findsOneWidget,
      );

      // Tap save: the name dialog opens, prefilled with the
      // first suggested name.
      await tester.tap(
        find.byKey(const ValueKey<String>('save-this-setup')),
      );
      await pumpFrames(tester);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, 'Setup 1');

      // Save: the dialog closes and the row is on the shelf.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Save'),
        ),
      );
      await pumpFrames(tester);
      await scrollPanelTo(tester, find.text('Setup 1'));
      expect(find.text('Setup 1'), findsOneWidget);
      // And the store really holds the setup, with the grade.
      final shelf = await SetupsStore(kv).load();
      expect(shelf.single.name, 'Setup 1');
      expect(shelf.single.filter.preset, VideoFilterPreset.vivid);
      expect(tester.takeException(), isNull);
    });

    testWidgets('apply flow: a row tap sets the whole bundle, '
        'one undo step back', (tester) async {
      // The fake store, pre-seeded with one saved setup.
      final kv = MemoryKeyValueStore();
      await SetupsStore(kv).addSetup(
        SavedSetup.capture(name: 'Golden Setup', project: richProject()),
      );
      // The state starts plain.
      final state = seededState();
      await pumpVideoEditor(tester, state: state, kv: kv);
      await openVideoFilters(tester);
      // The project as it stood before the tap, for the undo
      // comparison below.
      final before = jsonEncode(state.project.toJson());

      // Scroll the shelf into view and tap the setup's row.
      await scrollPanelTo(tester, find.text('Golden Setup'));
      await tester.tap(find.text('Golden Setup'));
      await pumpFrames(tester);

      // The bundle landed on the project…
      expect(state.project.filter.preset, VideoFilterPreset.goldenHour);
      expect(state.project.transition, TransitionKind.dissolve);
      expect(state.project.audio.ducking, DuckingStrength.strong);
      expect(state.project.title.style, TitleStyle.shadow);
      expect(state.project.sticker.emoji, '🔥');
      // …as ONE undo step: a single Undo restores the project
      // exactly as it stood before the tap.
      state.undo();
      expect(jsonEncode(state.project.toJson()), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('apply flow: a LUT setup names its gap under '
        'the shelf', (tester) async {
      // The fake store, pre-seeded with a LUT setup.
      final kv = MemoryKeyValueStore();
      await SetupsStore(kv).addSetup(
        SavedSetup.capture(
          name: 'Teal Setup',
          project: Project(
            clips: const [],
            filter: const FilterSettings(
              lutPath: '/luts/teal.cube',
              lutName: 'Teal.cube',
              warmth: 10,
            ),
          ),
        ),
      );
      final state = seededState();
      await pumpVideoEditor(tester, state: state, kv: kv);
      await openVideoFilters(tester);

      // Tap the row: the rest applies, and the gap is named
      // in the section's message line.
      await scrollPanelTo(tester, find.text('Teal Setup'));
      await tester.tap(find.text('Teal Setup'));
      await pumpFrames(tester);
      expect(state.project.filter.warmth, 10);
      expect(state.project.filter.lutPath, isNull);
      await scrollPanelTo(
        tester,
        find.byKey(const ValueKey<String>('my-setup-message')),
      );
      expect(
        find.text('This setup used a LUT file (“Teal.cube”), '
            'which is not in the setup — the rest of the '
            'setup was applied.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('full shelf: the save button explains, and '
        'nothing is saved or lost', (tester) async {
      // A shelf filled to the cap.
      final kv = MemoryKeyValueStore();
      final store = SetupsStore(kv);
      for (var i = 1; i <= SetupsStore.maxSetups; i++) {
        await store.addSetup(
          SavedSetup.capture(name: 'Setup $i', project: Project.empty()),
        );
      }
      final state = seededState();
      await pumpVideoEditor(tester, state: state, kv: kv);
      await openVideoFilters(tester);

      // Tap save: NO dialog opens; the explanation stands
      // under the shelf instead.
      await scrollPanelTo(
        tester,
        find.byKey(const ValueKey<String>('save-this-setup')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('save-this-setup')),
      );
      await pumpFrames(tester);
      expect(find.byType(AlertDialog), findsNothing);
      await scrollPanelTo(
        tester,
        find.byKey(const ValueKey<String>('my-setup-message')),
      );
      expect(
        find.text('My Setups is full — up to 12 setups are '
            'kept. Delete one to save another.'),
        findsOneWidget,
      );
      // The shelf is exactly as it was.
      expect((await store.load()).length, SetupsStore.maxSetups);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rename flow: the pencil renames the row in '
        'place', (tester) async {
      // The fake store, pre-seeded with one setup.
      final kv = MemoryKeyValueStore();
      await SetupsStore(kv).addSetup(
        SavedSetup.capture(name: 'Old Name', project: richProject()),
      );
      final state = seededState();
      await pumpVideoEditor(tester, state: state, kv: kv);
      await openVideoFilters(tester);

      // Tap the row's pencil: the dialog opens prefilled with
      // the current name.
      await scrollPanelTo(tester, find.text('Old Name'));
      await tester.tap(
        find.byKey(const ValueKey<String>('my-setup-rename-0')),
      );
      await pumpFrames(tester);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, 'Old Name');

      // Type the new name and confirm: the row speaks it, and
      // the store agrees — bundle untouched.
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Beach Setup',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Rename'),
        ),
      );
      await pumpFrames(tester);
      await scrollPanelTo(tester, find.text('Beach Setup'));
      expect(find.text('Beach Setup'), findsOneWidget);
      expect(find.text('Old Name'), findsNothing);
      final shelf = await SetupsStore(kv).load();
      expect(shelf.single.name, 'Beach Setup');
      expect(shelf.single.filter.preset, VideoFilterPreset.goldenHour);
      expect(tester.takeException(), isNull);
    });

    testWidgets('delete flow: the ✕ asks, Delete removes the '
        'row', (tester) async {
      // The fake store, pre-seeded with one setup.
      final kv = MemoryKeyValueStore();
      await SetupsStore(kv).addSetup(
        SavedSetup.capture(name: 'Doomed', project: richProject()),
      );
      final state = seededState();
      await pumpVideoEditor(tester, state: state, kv: kv);
      await openVideoFilters(tester);

      // Tap the row's ✕: the confirm names what goes and
      // what does not.
      await scrollPanelTo(tester, find.text('Doomed'));
      await tester.tap(
        find.byKey(const ValueKey<String>('my-setup-delete-0')),
      );
      await pumpFrames(tester);
      expect(
        find.text('“Doomed” will be removed from My Setups. '
            'Your projects are not changed.'),
        findsOneWidget,
      );

      // Delete: the row is gone and the store agrees; the
      // project itself never moved.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Delete'),
        ),
      );
      await pumpFrames(tester);
      expect(find.text('Doomed'), findsNothing);
      expect(await SetupsStore(kv).load(), isEmpty);
      expect(state.project.filter.preset, VideoFilterPreset.none);
      expect(tester.takeException(), isNull);
    });
  });
}
