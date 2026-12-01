// structural_template_test.dart — the structural templates
// (v2.2.0 wave): the catalogue is real (six named templates with
// sane slot plans), seedProject lays the whole template over a
// defaults-seeded project, the slot plan round-trips through the
// project JSON (and legacy saves without one still load), and
// EditorState's add flow trims each added clip to its slot —
// never stretching a short clip, never touching a planless
// project, and never trimming past the plan's last slot.

import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/structural_template.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The Beat Cuts template, the catalogue's first entry — several
  // tests lean on its exact slot plan.
  StructuralTemplate beatCuts() =>
      structuralTemplates.firstWhere((t) => t.id == 'beat-cuts');

  group('the catalogue', () {
    test('there are six structural templates, all differently '
        'named and id\'d', () {
      expect(structuralTemplates.length, 6);
      // No two templates share a name or an id (the cards and the
      // saved plans would be ambiguous).
      final names = [for (final t in structuralTemplates) t.name];
      final ids = [for (final t in structuralTemplates) t.id];
      expect(names.toSet().length, names.length);
      expect(ids.toSet().length, ids.length);
      // The six templates the wave promised are all there.
      for (final expected in [
        'Beat Cuts',
        'Photo Beat',
        'Trailer',
        'Vlog Story',
        'Product Showcase',
        'Before & After',
      ]) {
        expect(names, contains(expected), reason: 'missing: $expected');
      }
    });

    test('every slot plan is sane: at least two slots, each a '
        'real, short length', () {
      for (final template in structuralTemplates) {
        expect(template.slotCount, greaterThanOrEqualTo(2),
            reason: template.name);
        for (final slot in template.slots) {
          // A slot is a target length a real clip can fill: never
          // zero or negative, never a long take.
          expect(slot, greaterThan(0), reason: template.name);
          expect(slot, lessThanOrEqualTo(5), reason: template.name);
        }
        // The whole template is a short-form video.
        expect(template.totalSeconds, lessThanOrEqualTo(15),
            reason: template.name);
      }
    });

    test('every template\'s card lines name its real choices', () {
      for (final template in structuralTemplates) {
        // The ingredients line must contain the canvas shape, the
        // filter's label and the transition's label — a card that
        // lies about its template would fail here.
        expect(template.ingredientsLabel,
            contains(template.canvasLabel),
            reason: template.name);
        expect(template.ingredientsLabel,
            contains(template.filterPreset.label),
            reason: template.name);
        expect(template.ingredientsLabel,
            contains(template.transition.label),
            reason: template.name);
        // The plan line counts the slots.
        expect(template.planLabel,
            startsWith('${template.slotCount} clips • about '),
            reason: template.name);
      }
      // Beat Cuts exactly: 6 slots totalling 7.6s, which the card
      // rounds to "about 8 seconds".
      expect(beatCuts().planLabel, '6 clips • about 8 seconds');
    });

    test('the slot count in words is counted from the slot list '
        '(Home\'s template strip prints it)', () {
      // Each built-in's words, counted from its own slots.
      final expected = <String, String>{
        'beat-cuts': '6 clips',
        'photo-beat': '5 clips',
        'trailer': '4 clips',
        'vlog-story': '5 clips',
        'product-showcase': '4 clips',
        'before-after': '2 clips',
      };
      for (final template in structuralTemplates) {
        expect(template.slotsLabel, expected[template.id],
            reason: template.name);
        // And it always agrees with the list it was counted from.
        expect(template.slotsLabel,
            startsWith('${template.slots.length} '),
            reason: template.name);
      }
      // The singular: a one-slot template says "1 clip".
      const oneSlot = StructuralTemplate(
        id: 'one-slot',
        name: 'One Slot',
        canvas: CanvasPreset.portrait916,
        slots: [2.0],
        transition: TransitionKind.none,
        filterPreset: VideoFilterPreset.vivid,
        filterIntensity: 1.0,
        titleText: 'ONE',
        titleStyle: TitleStyle.plain,
        musicFadeIn: false,
        musicFadeOut: false,
        swatchStartArgb: 0xFF000000,
        swatchEndArgb: 0xFFFFFFFF,
      );
      expect(oneSlot.slotsLabel, '1 clip');
    });
  });

  group('seedProject', () {
    test('carries the whole template and keeps the base\'s '
        'quality', () {
      // A base seeded from a user's defaults: square canvas and
      // 720p quality — the template overrides the canvas (its
      // shape is the template's) but never the quality.
      final base = Project(
        clips: const [],
        canvas: CanvasPreset.square11,
        quality: ExportQuality.p720,
      );
      for (final template in structuralTemplates) {
        final seeded = template.seedProject(base);
        expect(seeded.canvas, template.canvas, reason: template.name);
        expect(seeded.filter.preset, template.filterPreset,
            reason: template.name);
        expect(seeded.filter.intensity, template.filterIntensity,
            reason: template.name);
        expect(seeded.transition, template.transition,
            reason: template.name);
        // The placeholder title: the template's words, its style.
        expect(seeded.title.text, template.titleText,
            reason: template.name);
        expect(seeded.title.style, template.titleStyle,
            reason: template.name);
        // The music fade defaults.
        expect(seeded.audio.musicFadeIn, template.musicFadeIn,
            reason: template.name);
        expect(seeded.audio.musicFadeOut, template.musicFadeOut,
            reason: template.name);
        // The slot plan rides in the project.
        expect(seeded.templatePlan, isNotNull, reason: template.name);
        expect(seeded.templatePlan!.templateId, template.id,
            reason: template.name);
        expect(seeded.templatePlan!.slots, template.slots,
            reason: template.name);
        // The user's quality survived, and no clips appeared.
        expect(seeded.quality, ExportQuality.p720,
            reason: template.name);
        expect(seeded.clips, isEmpty, reason: template.name);
      }
    });
  });

  group('the plan in the project JSON', () {
    test('a template-started project round-trips with its plan',
        () {
      final seeded = beatCuts().seedProject(Project.empty());
      final restored = Project.fromJson(seeded.toJson());
      // The plan survived exactly.
      expect(restored.templatePlan, isNotNull);
      expect(restored.templatePlan!.templateId, 'beat-cuts');
      expect(
        restored.templatePlan!.slots,
        [1.2, 0.8, 0.8, 1.6, 0.8, 2.4],
      );
      // And so did the rest of the template.
      expect(restored.canvas, CanvasPreset.portrait916);
      expect(restored.filter.preset, VideoFilterPreset.vivid);
      expect(restored.transition, TransitionKind.none);
      expect(restored.title.text, 'WATCH THIS');
      expect(restored.title.style, TitleStyle.shadow);
      expect(restored.audio.musicFadeOut, isTrue);
    });

    test('a legacy save with no plan key still loads, planless',
        () {
      // A project saved before structural templates existed: its
      // JSON carries no 'templatePlan' key at all.
      final legacy = beatCuts().seedProject(Project.empty()).toJson()
        ..remove('templatePlan');
      final restored = Project.fromJson(legacy);
      expect(restored.templatePlan, isNull);
      // The rest of the project is untouched by the missing key.
      expect(restored.title.text, 'WATCH THIS');
    });

    test('a save with an explicit null plan loads planless', () {
      // Project.toJson writes the key with a null value for
      // planless projects; that shape must load back as null.
      final restored = Project.fromJson(Project.empty().toJson());
      expect(restored.templatePlan, isNull);
    });
  });

  group('the status line wording', () {
    test('names the next slot and its length, in plain seconds',
        () {
      // Beat Cuts: slots 1.2, 0.8, 0.8, 1.6, 0.8, 2.4.
      final plan = beatCuts().plan;
      expect(plan.statusLineFor(0), 'Clip 1 of 6 — about 1.2 seconds');
      expect(plan.statusLineFor(1), 'Clip 2 of 6 — about 0.8 seconds');
      expect(plan.statusLineFor(3), 'Clip 4 of 6 — about 1.6 seconds');
      expect(plan.statusLineFor(5), 'Clip 6 of 6 — about 2.4 seconds');
      // Every slot filled: no line (the total length takes over).
      expect(plan.statusLineFor(6), isNull);
    });

    test('whole seconds print plainly, and one second is '
        'singular', () {
      const plan = TemplatePlan(templateId: 'x', slots: [1.0, 3.0]);
      expect(plan.statusLineFor(0), 'Clip 1 of 2 — about 1 second');
      expect(plan.statusLineFor(1), 'Clip 2 of 2 — about 3 seconds');
    });
  });

  group('addClips against a plan', () {
    // A state on a fresh Beat Cuts project.
    EditorState templatedState() => EditorState(
          initialProject: beatCuts().seedProject(Project.empty()),
        );

    // Adds one clip of [seconds] to [state] and returns it as it
    // landed on the timeline.
    Clip addOne(EditorState state, double seconds) {
      state.addClips([
        state.makeClip(
          sourcePath: '/fake/clip.mp4',
          fileName: 'clip.mp4',
          sourceDuration:
              Duration(microseconds: (seconds * 1000000).round()),
        ),
      ]);
      return state.project.clips.last;
    }

    test('a longer clip is trimmed to its slot, from its start',
        () {
      final state = templatedState();
      final clip = addOne(state, 10);
      // Slot 1 of Beat Cuts is 1.2s: the clip starts at 0 and
      // ends at 1.2s, whatever its source length.
      expect(clip.trimStart, Duration.zero);
      expect(clip.trimEnd, const Duration(milliseconds: 1200));
      expect(clip.trimLength, const Duration(milliseconds: 1200));
    });

    test('each added clip fills the NEXT slot', () {
      final state = templatedState();
      addOne(state, 10);
      final second = addOne(state, 10);
      // Slot 2 is 0.8s.
      expect(second.trimLength, const Duration(milliseconds: 800));
    });

    test('a batch add fits each clip to its own slot', () {
      final state = templatedState();
      state.addClips([
        for (final name in ['a', 'b', 'c'])
          state.makeClip(
            sourcePath: '/fake/$name.mp4',
            fileName: '$name.mp4',
            sourceDuration: const Duration(seconds: 10),
          ),
      ]);
      // Slots 1–3: 1.2s, 0.8s, 0.8s.
      expect(
        [for (final clip in state.project.clips) clip.trimLength],
        [
          const Duration(milliseconds: 1200),
          const Duration(milliseconds: 800),
          const Duration(milliseconds: 800),
        ],
      );
    });

    test('a shorter clip is left exactly as it is', () {
      final state = templatedState();
      // Half a second into a 1.2s slot: nothing is invented.
      final clip = addOne(state, 0.5);
      expect(clip.trimStart, Duration.zero);
      expect(clip.trimEnd, const Duration(milliseconds: 500));
    });

    test('clips past the plan\'s end are ordinary clips', () {
      final state = templatedState();
      // Fill all six slots with long clips.
      for (var i = 0; i < 6; i++) {
        addOne(state, 10);
      }
      // The seventh clip has no slot: it lands whole.
      final extra = addOne(state, 10);
      expect(extra.trimLength, const Duration(seconds: 10));
    });

    test('a planless project adds clips exactly as before', () {
      final state = EditorState();
      final clip = addOne(state, 10);
      expect(clip.trimLength, const Duration(seconds: 10));
    });

    test('the plan line follows the fill, then gives up its '
        'place', () {
      final state = templatedState();
      // The line the editor's status row would show, at each
      // stage of the fill.
      String? line() =>
          state.project.templatePlan?.statusLineFor(
            state.project.clips.length,
          );
      expect(line(), 'Clip 1 of 6 — about 1.2 seconds');
      addOne(state, 10);
      expect(line(), 'Clip 2 of 6 — about 0.8 seconds');
      // Fill the rest: the line is gone.
      for (var i = 0; i < 5; i++) {
        addOne(state, 10);
      }
      expect(line(), isNull);
    });
  });
}
