// title_style_preset_test.dart — the built-in Title Styles are
// DATA with a contract: seven recipes, honest names, every field
// the value the panel's tiles promise; applying one replaces
// exactly the six recipe fields (one undo step) and leaves the
// words, position, timing and bend alone. Plus the Bend field's
// own model contract (round trip, legacy load, range pin).

import 'package:editor/models/title_settings.dart';
import 'package:editor/models/title_style_preset.dart';
import 'package:editor/state/editor_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the built-in Title Styles', () {
    test('seven recipes, in the order the tiles show them', () {
      expect(
        titleStylePresets.map((p) => p.name).toList(),
        [
          'Clean White',
          'Big News',
          'Golden',
          'Soft Vlog',
          'Outline Pop',
          'Bar Dark',
          'Clipper',
        ],
      );
    });

    // The whole contract in one table: every recipe's six fields
    // are exactly what its name and the teardown notes promise.
    test('every recipe carries its documented values', () {
      // Looks one recipe up by name.
      TitleStylePreset byName(String name) =>
          titleStylePresets.singleWhere((p) => p.name == name);

      // Clean White: the everyday heading, nothing extra.
      final clean = byName('Clean White');
      expect(clean.style, TitleStyle.plain);
      expect(clean.color, TitleColor.white);
      expect(clean.size, TitleSize.medium);
      expect(clean.letterSpacing, 0);
      expect(clean.allCaps, isFalse);
      expect(clean.animation, TitleAnimation.none);

      // Big News: big yellow capitals on the dark bar.
      final news = byName('Big News');
      expect(news.style, TitleStyle.solidBar);
      expect(news.color, TitleColor.yellow);
      expect(news.size, TitleSize.large);
      expect(news.letterSpacing, 0);
      expect(news.allCaps, isTrue);
      expect(news.animation, TitleAnimation.none);

      // Golden: shadowed yellow capitals, tracked, rising in.
      final golden = byName('Golden');
      expect(golden.style, TitleStyle.shadow);
      expect(golden.color, TitleColor.yellow);
      expect(golden.size, TitleSize.large);
      expect(golden.letterSpacing, 4);
      expect(golden.allCaps, isTrue);
      expect(golden.animation, TitleAnimation.rise);

      // Soft Vlog: small plain white, a touch of spacing, a fade.
      final vlog = byName('Soft Vlog');
      expect(vlog.style, TitleStyle.plain);
      expect(vlog.color, TitleColor.white);
      expect(vlog.size, TitleSize.small);
      expect(vlog.letterSpacing, 2);
      expect(vlog.allCaps, isFalse);
      expect(vlog.animation, TitleAnimation.fade);

      // Outline Pop: hollow white capitals, wide tracking, typed.
      final pop = byName('Outline Pop');
      expect(pop.style, TitleStyle.outline);
      expect(pop.color, TitleColor.white);
      expect(pop.size, TitleSize.large);
      expect(pop.letterSpacing, 6);
      expect(pop.allCaps, isTrue);
      expect(pop.animation, TitleAnimation.typewriter);

      // Bar Dark: white tracked capitals on the dark bar.
      final dark = byName('Bar Dark');
      expect(dark.style, TitleStyle.solidBar);
      expect(dark.color, TitleColor.white);
      expect(dark.size, TitleSize.medium);
      expect(dark.letterSpacing, 4);
      expect(dark.allCaps, isTrue);
      expect(dark.animation, TitleAnimation.none);

      // Clipper (wave 67): the GTA6 hook heading — its own
      // style, white, large, untracked, capitals, no entrance.
      final clipper = byName('Clipper');
      expect(clipper.style, TitleStyle.clipper);
      expect(clipper.color, TitleColor.white);
      expect(clipper.size, TitleSize.large);
      expect(clipper.letterSpacing, 0);
      expect(clipper.allCaps, isTrue);
      expect(clipper.animation, TitleAnimation.none);
    });

    test('applyTo replaces the recipe fields and nothing else', () {
      // A title with a distinctive value in every field a recipe
      // must NOT touch.
      const before = TitleSettings(
        text: 'My Day',
        position: TitlePosition.bottom,
        timing: TitleTiming.first3s,
        bend: -30,
      );
      // The Golden recipe applied to it.
      final golden =
          titleStylePresets.singleWhere((p) => p.name == 'Golden');
      final after = golden.applyTo(before);
      // The six recipe fields are the recipe's.
      expect(after.style, TitleStyle.shadow);
      expect(after.color, TitleColor.yellow);
      expect(after.size, TitleSize.large);
      expect(after.letterSpacing, 4);
      expect(after.allCaps, isTrue);
      expect(after.animation, TitleAnimation.rise);
      // The words, position, timing and bend ride through.
      expect(after.text, 'My Day');
      expect(after.position, TitlePosition.bottom);
      expect(after.timing, TitleTiming.first3s);
      expect(after.bend, -30);
    });

    test('applyTo never touches the title effect', () {
      // The effect is the user's own layer on top of any recipe
      // (TitleSettings.effect): a title carrying one keeps it
      // through every recipe, and a title without one gains none.
      const withEffect = TitleSettings(
        text: 'My Day',
        effect: TitleEffect.glow,
      );
      for (final preset in titleStylePresets) {
        expect(
          preset.applyTo(withEffect).effect,
          TitleEffect.glow,
          reason: '${preset.name} must leave the effect alone',
        );
        expect(
          preset.applyTo(const TitleSettings(text: 'My Day')).effect,
          TitleEffect.none,
          reason: '${preset.name} must not add an effect',
        );
      }
    });

    test('applying a recipe through the state is ONE undo step',
        () {
      // A state whose title the test dresses up first.
      final state = EditorState();
      const before = TitleSettings(
        text: 'My Day',
        timing: TitleTiming.first3s,
        bend: 20,
      );
      state.setTitle(before);
      // One tap on a tile is one setTitle with the recipe applied.
      final golden =
          titleStylePresets.singleWhere((p) => p.name == 'Golden');
      state.setTitle(golden.applyTo(state.project.title));
      expect(state.project.title.style, TitleStyle.shadow);
      // ONE undo brings the whole pre-tap title back — the recipe
      // did not land as six separate edits. (Field by field: the
      // model has no value equality, like the other state tests.)
      state.undo();
      final restored = state.project.title;
      expect(restored.text, before.text);
      expect(restored.style, before.style);
      expect(restored.color, before.color);
      expect(restored.size, before.size);
      expect(restored.letterSpacing, before.letterSpacing);
      expect(restored.allCaps, before.allCaps);
      expect(restored.animation, before.animation);
      expect(restored.timing, before.timing);
      expect(restored.bend, before.bend);
    });
  });

  group('bend (model)', () {
    test('defaults to straight and round-trips through JSON', () {
      // The default title is straight.
      expect(const TitleSettings().bend, 0);
      // A bent title keeps its bend through a save and a load.
      const bent = TitleSettings(text: 'Hi', bend: -60);
      final restored = TitleSettings.fromJson(bent.toJson());
      expect(restored.bend, -60);
      // copyWith carries and changes it like any other field.
      expect(bent.copyWith().bend, -60);
      expect(bent.copyWith(bend: 45).bend, 45);
    });

    test('a legacy save loads straight; a wild value is pinned',
        () {
      // A save from before the Bend slider existed has no key.
      final legacy = TitleSettings.fromJson(const {'text': 'Hi'});
      expect(legacy.bend, 0);
      // A hand-mangled value outside the slider's range is
      // pinned to it on load, never passed to the renderer.
      final wild = TitleSettings.fromJson(
        const {'text': 'Hi', 'bend': 400},
      );
      expect(wild.bend, TitleSettings.bendMax);
      final wildDown = TitleSettings.fromJson(
        const {'text': 'Hi', 'bend': -400},
      );
      expect(wildDown.bend, TitleSettings.bendMin);
    });
  });
}
