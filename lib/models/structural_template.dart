// structural_template.dart — the STRUCTURAL templates: ready-made
// edits with places to fill, the way CapCut's and VivaVideo's
// templates work (FILMORA-TEARDOWN W2, VIVAVIDEO-TEARDOWN VV3
// Species B). A look package (template_package.dart) pre-sets only
// how a video LOOKS; a structural template also pre-sets its SHAPE:
// how many clips it takes, how long each one runs, and the words
// of its title. The user's whole job is to add their own clips —
// each one is trimmed to fit its place — and change the words.
//
// Nothing here locks anything. A project started from a template
// is an ordinary project (the Filmora/VivaVideo lesson): the slot
// plan is a starting point that rides along in the project, and
// every clip stays trimmable, movable and deletable afterwards.

import 'audio_settings.dart';
import 'project.dart';
import 'title_settings.dart';
import 'transition.dart';
import 'video_filter.dart';

// The slot plan a template-started project carries: WHICH template
// it came from and the target length of each slot, in seconds, in
// order. The plan is data, not a pointer — it stores the slot
// lengths itself, so the project still makes sense if a future
// version renames or retires the template it came from.
//
// How full the plan is is DERIVED, never stored: the project's
// first slots.length clips are the filled slots, so deleting a
// clip re-opens a place and undo/redo can never disagree with the
// plan about what is filled.
class TemplatePlan {
  // The id of the StructuralTemplate this plan came from.
  final String templateId;

  // The target length of each slot in seconds, in fill order.
  final List<double> slots;

  const TemplatePlan({required this.templateId, required this.slots});

  // How many clips the template takes.
  int get slotCount => slots.length;

  // The whole template's length in seconds (the slots added up).
  double get totalSeconds => slots.fold(0.0, (sum, slot) => sum + slot);

  // The target length of one slot as a Duration.
  Duration slotDuration(int index) => Duration(
        microseconds: (slots[index] * Duration.microsecondsPerSecond).round(),
      );

  // The index of the NEXT slot to fill when the project holds
  // [clipCount] clips — or null when every slot is filled.
  int? nextSlotIndex(int clipCount) =>
      clipCount < slots.length ? clipCount : null;

  // The editor's status line while the plan is being filled:
  // "Clip 2 of 6 — about 1.5 seconds", naming the NEXT slot and
  // its target length. Null once every slot is filled (the status
  // line then goes back to the project's total length).
  String? statusLineFor(int clipCount) {
    // The next unfilled slot, if there is one.
    final next = nextSlotIndex(clipCount);
    if (next == null) return null;
    return 'Clip ${next + 1} of $slotCount — '
        'about ${_secondsLabel(slots[next])}';
  }

  // This plan as a plain JSON map for the project auto-save: the
  // template id and the slot lengths as plain numbers.
  Map<String, dynamic> toJson() {
    return {
      'templateId': templateId,
      'slots': slots,
    };
  }

  // Rebuilds a plan from its toJson map. Throws on a missing or
  // wrongly-typed field (the project store treats that as an
  // unreadable save, like every other project field).
  factory TemplatePlan.fromJson(Map<String, dynamic> json) {
    return TemplatePlan(
      templateId: json['templateId'] as String,
      slots: [
        for (final raw in json['slots'] as List<dynamic>)
          (raw as num).toDouble(),
      ],
    );
  }
}

// A length in seconds the way the template cards and the status
// line speak it: whole seconds plain ("3 seconds"), fractions to
// one decimal ("1.5 seconds", "0.8 seconds"), and the singular
// "1 second" when the value is exactly one.
String _secondsLabel(double seconds) {
  // The value as shown: no decimal for whole seconds, one
  // decimal place otherwise.
  final shown = seconds == seconds.roundToDouble()
      ? seconds.toInt().toString()
      : seconds.toStringAsFixed(1);
  return shown == '1' ? '1 second' : '$shown seconds';
}

// One built-in structural template: a name, a canvas, the slot
// lengths, one transition for the joins, a filter preset at an
// intensity, the placeholder title (words + style), the music
// fade defaults, and the two colours its Templates card is
// painted with (plain integers, like the look packages, so this
// model stays free of UI types).
class StructuralTemplate {
  // Stable id, stored in the project's TemplatePlan so a saved
  // project remembers which template it came from.
  final String id;

  // The template's name, the way the card says it ("Beat Cuts").
  final String name;

  // The canvas shape a video started from this template begins
  // with.
  final CanvasPreset canvas;

  // The target length of each slot in seconds, in fill order.
  final List<double> slots;

  // The transition pre-set at every join of the new project.
  final TransitionKind transition;

  // The colour grade pre-set on the new project, and how strongly
  // it is applied (0.0–1.0, the Filters panel's intensity).
  final VideoFilterPreset filterPreset;
  final double filterIntensity;

  // The title's placeholder words, pre-typed so the user sees
  // where the title sits and only has to change the words.
  final String titleText;

  // The title style pre-set for the new project's title.
  final TitleStyle titleStyle;

  // The music fade defaults pre-set on the new project: whether
  // the background music (once the user picks some) fades in over
  // its first second and out over its last.
  final bool musicFadeIn;
  final bool musicFadeOut;

  // The card's gradient, as two ARGB colours (start, end).
  final int swatchStartArgb;
  final int swatchEndArgb;

  const StructuralTemplate({
    required this.id,
    required this.name,
    required this.canvas,
    required this.slots,
    required this.transition,
    required this.filterPreset,
    required this.filterIntensity,
    required this.titleText,
    required this.titleStyle,
    required this.musicFadeIn,
    required this.musicFadeOut,
    required this.swatchStartArgb,
    required this.swatchEndArgb,
  });

  // How many clips the template takes.
  int get slotCount => slots.length;

  // The whole template's length in seconds (the slots added up).
  double get totalSeconds => slots.fold(0.0, (sum, slot) => sum + slot);

  // The canvas shape in the words the Size tool uses ("9:16",
  // "16:9", "1:1", "Original") — the same words the look packages
  // print (template_package.dart's canvasLabel).
  String get canvasLabel => switch (canvas) {
        CanvasPreset.portrait916 => '9:16',
        CanvasPreset.landscape169 => '16:9',
        CanvasPreset.square11 => '1:1',
        CanvasPreset.original => 'Original',
      };

  // The template's ingredients in one small line, the way the
  // card prints them: "9:16 · Vivid filter · Dissolve · Bar
  // title" — the same grammar as the look packages' line.
  String get ingredientsLabel => '$canvasLabel · ${filterPreset.label} '
      'filter · ${transition.label} · ${titleStyle.label} title';

  // The plan in one small line, the way the card and the confirm
  // sheet print it: "6 clips • about 8 seconds" — the slot count
  // and the total length rounded to the nearest second.
  String get planLabel =>
      '$slotCount clips • about ${_secondsLabel(totalSeconds.roundToDouble())}';

  // The slot count alone, in words: "6 clips" (or the singular
  // "1 clip"). Derived from the slot list itself — its length IS
  // the count — so a template that gains or loses a place updates
  // its own wording. Home's template strip prints this under the
  // name, where the full plan line (with the total length) would
  // be one line too much.
  String get slotsLabel => slotCount == 1 ? '1 clip' : '$slotCount clips';

  // The slot plan this template leaves in the projects it starts.
  TemplatePlan get plan => TemplatePlan(templateId: id, slots: slots);

  // A fresh project carrying this template, built on [base] (the
  // shell passes a project seeded from the user's defaults, so
  // the quality choice is theirs; the template decides the shape
  // and the look). No clips — the user adds their own, and each
  // one is trimmed to its slot as it lands (EditorState.addClips
  // reads the plan). The music fades ride the base's audio
  // settings: they are stored choices that will apply to whatever
  // music the user picks later.
  Project seedProject(Project base) {
    // The base's audio settings with this template's fade
    // defaults laid over them.
    final AudioSettings audio = base.audio.copyWith(
      musicFadeIn: musicFadeIn,
      musicFadeOut: musicFadeOut,
    );
    return base.copyWith(
      canvas: canvas,
      filter: FilterSettings(
        preset: filterPreset,
        intensity: filterIntensity,
      ),
      transition: transition,
      title: TitleSettings(text: titleText, style: titleStyle),
      audio: audio,
      templatePlan: plan,
    );
  }
}

// The built-in structural templates, in the order the Templates
// tab shows them. Six to start, TikTok/Reels-flavoured: short
// slots, hard rhythms, tall frames — the shapes those feeds run
// on. The list grows version by version like the look packages.
const List<StructuralTemplate> structuralTemplates = [
  // The beat edit: six short clips cut hard on the rhythm — a
  // punchy opener, three quick hits, and a longer landing. No
  // transition at all: on a beat template the cuts ARE the effect.
  StructuralTemplate(
    id: 'beat-cuts',
    name: 'Beat Cuts',
    canvas: CanvasPreset.portrait916,
    slots: [1.2, 0.8, 0.8, 1.6, 0.8, 2.4],
    transition: TransitionKind.none,
    filterPreset: VideoFilterPreset.vivid,
    filterIntensity: 1.0,
    titleText: 'WATCH THIS',
    titleStyle: TitleStyle.shadow,
    musicFadeIn: false,
    musicFadeOut: true,
    swatchStartArgb: 0xFFEC407A,
    swatchEndArgb: 0xFF880E4F,
  ),
  // The photo round-up: five even beats of golden-hour stills or
  // short clips, each one flashing in through white — the
  // week-in-photos shape.
  StructuralTemplate(
    id: 'photo-beat',
    name: 'Photo Beat',
    canvas: CanvasPreset.portrait916,
    slots: [1.2, 1.2, 1.2, 1.2, 1.2],
    transition: TransitionKind.fadeWhite,
    filterPreset: VideoFilterPreset.goldenHour,
    filterIntensity: 1.0,
    titleText: 'MY WEEK',
    titleStyle: TitleStyle.plain,
    musicFadeIn: true,
    musicFadeOut: true,
    swatchStartArgb: 0xFF4DD0E1,
    swatchEndArgb: 0xFF00695C,
  ),
  // The cinema tease: four longer widescreen shots dipping
  // through black, the last one the longest — a trailer's
  // breathing rhythm.
  StructuralTemplate(
    id: 'trailer',
    name: 'Trailer',
    canvas: CanvasPreset.landscape169,
    slots: [3.0, 2.5, 2.0, 4.0],
    transition: TransitionKind.fadeBlack,
    filterPreset: VideoFilterPreset.fade,
    filterIntensity: 1.0,
    titleText: 'COMING SOON',
    titleStyle: TitleStyle.solidBar,
    musicFadeIn: false,
    musicFadeOut: true,
    swatchStartArgb: 0xFF5C6BC0,
    swatchEndArgb: 0xFF1A237E,
  ),
  // The day-in-the-life: five relaxed tall clips that slide into
  // each other under a warm grade — the everyday vlog shape.
  StructuralTemplate(
    id: 'vlog-story',
    name: 'Vlog Story',
    canvas: CanvasPreset.portrait916,
    slots: [2.0, 3.0, 3.0, 2.5, 2.0],
    transition: TransitionKind.slideRight,
    filterPreset: VideoFilterPreset.warm,
    filterIntensity: 1.0,
    titleText: 'MY DAY',
    titleStyle: TitleStyle.shadow,
    musicFadeIn: true,
    musicFadeOut: true,
    swatchStartArgb: 0xFFFFCA28,
    swatchEndArgb: 0xFFE65100,
  ),
  // The shop window: four square shots — the product, a detail,
  // another detail, the hero shot held longest — opening through
  // a growing circle.
  StructuralTemplate(
    id: 'product-showcase',
    name: 'Product Showcase',
    canvas: CanvasPreset.square11,
    slots: [2.0, 1.5, 1.5, 2.5],
    transition: TransitionKind.circleOpen,
    filterPreset: VideoFilterPreset.brightClean,
    filterIntensity: 1.0,
    titleText: 'NEW ARRIVAL',
    titleStyle: TitleStyle.solidBar,
    musicFadeIn: false,
    musicFadeOut: true,
    swatchStartArgb: 0xFF66BB6A,
    swatchEndArgb: 0xFF1B5E20,
  ),
  // The reveal: two equal tall clips, before and after, swept
  // apart by a wipe — the transformation shape. (The grade is
  // project-wide, so both halves share the Vivid pop.)
  StructuralTemplate(
    id: 'before-after',
    name: 'Before & After',
    canvas: CanvasPreset.portrait916,
    slots: [3.0, 3.0],
    transition: TransitionKind.wipeRight,
    filterPreset: VideoFilterPreset.vivid,
    filterIntensity: 1.0,
    titleText: 'BEFORE & AFTER',
    titleStyle: TitleStyle.outline,
    musicFadeIn: false,
    musicFadeOut: false,
    swatchStartArgb: 0xFF78909C,
    swatchEndArgb: 0xFF263238,
  ),
];
