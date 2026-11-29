// template_package.dart — the built-in "looks": ready-made style
// packages the Templates tab offers (the v1.5 roadmap item, in its
// honest built-in form — these are OUR packages, made from the
// app's own existing choices, not copies of anyone's cloud
// templates).
//
// A package is nothing more than a bundle of choices the models
// already have: a canvas shape, a filter preset, a transition kind
// and a title style. Starting a video from a package creates a new
// project with exactly those choices pre-set — the user then adds
// their clips and the look is already on. Nothing here renders or
// stores anything; seedProject() is the whole mechanism.

import 'project.dart';
import 'title_settings.dart';
import 'transition.dart';
import 'video_filter.dart';

// One built-in look: a name, the four choices it bundles, and the
// two colours its Templates card is painted with.
class TemplatePackage {
  // The look's name, the way the card says it ("Cinematic Fade").
  final String name;

  // The canvas shape a video started from this look begins with.
  final CanvasPreset canvas;

  // The colour grade pre-set on the new project.
  final VideoFilterPreset filterPreset;

  // The transition pre-set at every join of the new project.
  final TransitionKind transition;

  // The title style pre-set for the new project's title (the words
  // themselves are the user's to type, as always).
  final TitleStyle titleStyle;

  // The card's gradient, as two ARGB colours (start, end). Stored
  // as plain integers so this model stays free of UI types; the
  // Templates tab wraps them in Color.
  final int swatchStartArgb;
  final int swatchEndArgb;

  const TemplatePackage({
    required this.name,
    required this.canvas,
    required this.filterPreset,
    required this.transition,
    required this.titleStyle,
    required this.swatchStartArgb,
    required this.swatchEndArgb,
  });

  // The canvas shape in the words the Size tool uses ("9:16",
  // "16:9", "1:1", "Original") — the card's ingredient line and
  // the confirm sheet both speak this way.
  String get canvasLabel => switch (canvas) {
        CanvasPreset.portrait916 => '9:16',
        CanvasPreset.landscape169 => '16:9',
        CanvasPreset.square11 => '1:1',
        CanvasPreset.original => 'Original',
      };

  // The look's ingredients in one small line, the way the card
  // prints them: "16:9 · Fade filter · Dissolve · Bar title".
  String get ingredientsLabel => '$canvasLabel · ${filterPreset.label} '
      'filter · ${transition.label} · ${titleStyle.label} title';

  // A fresh project carrying this look, built on [base] (the
  // shell passes a project seeded from the user's defaults, so
  // the quality choice is theirs; the package decides the four
  // look choices and nothing else). No clips — the user adds
  // their own, and the look is waiting for them.
  Project seedProject(Project base) {
    return base.copyWith(
      canvas: canvas,
      filter: FilterSettings(preset: filterPreset),
      transition: transition,
      title: TitleSettings(style: titleStyle),
    );
  }
}

// The built-in looks, in the order the Templates tab shows them.
// Six to start; the list grows version by version like the filter
// library does (SPEC roadmap v1.5).
const List<TemplatePackage> templatePackages = [
  // The film look: wide frame, a faded grade, a slow dissolve
  // between clips, and titles on a bar so they read over footage.
  TemplatePackage(
    name: 'Cinematic Fade',
    canvas: CanvasPreset.landscape169,
    filterPreset: VideoFilterPreset.fade,
    transition: TransitionKind.dissolve,
    titleStyle: TitleStyle.solidBar,
    swatchStartArgb: 0xFF37474F,
    swatchEndArgb: 0xFF102027,
  ),
  // The talking-to-camera look: tall frame, a warm grade, clips
  // that slide in with energy, and shadowed titles.
  TemplatePackage(
    name: 'Warm Vlog',
    canvas: CanvasPreset.portrait916,
    filterPreset: VideoFilterPreset.warm,
    transition: TransitionKind.slideRight,
    titleStyle: TitleStyle.shadow,
    swatchStartArgb: 0xFFFFB74D,
    swatchEndArgb: 0xFFBF360C,
  ),
  // The owner's signature look: tall frame, the Bright Clean
  // grade, plain cuts, plain titles — nothing between the viewer
  // and the footage.
  TemplatePackage(
    name: 'Bright Clean',
    canvas: CanvasPreset.portrait916,
    filterPreset: VideoFilterPreset.brightClean,
    transition: TransitionKind.none,
    titleStyle: TitleStyle.plain,
    swatchStartArgb: 0xFF81D4FA,
    swatchEndArgb: 0xFF2EE6A8,
  ),
  // The old-days look: square frame, a sepia grade, dips through
  // black between clips, titles on a bar.
  TemplatePackage(
    name: 'Vintage Story',
    canvas: CanvasPreset.square11,
    filterPreset: VideoFilterPreset.sepia,
    transition: TransitionKind.fadeBlack,
    titleStyle: TitleStyle.solidBar,
    swatchStartArgb: 0xFFBCAAA4,
    swatchEndArgb: 0xFF4E342E,
  ),
  // The dramatic look: wide frame, all colour gone, clips that
  // open inside a circle, and hollow outline titles.
  TemplatePackage(
    name: 'Mono Drama',
    canvas: CanvasPreset.landscape169,
    filterPreset: VideoFilterPreset.mono,
    transition: TransitionKind.circleOpen,
    titleStyle: TitleStyle.outline,
    swatchStartArgb: 0xFF9E9E9E,
    swatchEndArgb: 0xFF212121,
  ),
  // The celebration look: tall frame, a golden-hour grade, dips
  // through white between clips, and shadowed titles.
  TemplatePackage(
    name: 'Golden Pop',
    canvas: CanvasPreset.portrait916,
    filterPreset: VideoFilterPreset.goldenHour,
    transition: TransitionKind.fadeWhite,
    titleStyle: TitleStyle.shadow,
    swatchStartArgb: 0xFFFFD54F,
    swatchEndArgb: 0xFFFF8F00,
  ),
];
