// title_style_preset.dart — the built-in Title Styles: whole
// title RECIPES the Text panel offers as one-tap tiles (the
// Illustrator/Picsart lesson, ILLUSTRATOR-TEARDOWN.md IL5 and
// PICSART-TEARDOWN.md: a look is a bundle — style, colour, size,
// spacing, capitals and arrival together — not six separate
// hunts through six separate rows).
//
// A preset is DATA only: six of the title's own choices, bundled
// under an honest name. Applying one is a single copyWith on the
// current title (see [applyTo]), so it lands as ONE undo step and
// leaves everything the recipe does not name — the words, the
// position, the timing, the bend — exactly as the user had them.
// The title's EFFECT (TitleSettings.effect) is one of the unnamed
// fields on purpose: an effect is the user's own layer on top of
// any recipe, so a recipe never sets one and never takes one away.
// A preset is an ACTION, not a state: after applying, the panel's
// ordinary controls still change each field on its own, and no
// "active preset" is tracked anywhere (the wave-9 Voice Fix
// chips' honesty rule, applied to titles).

import 'title_settings.dart';

// One built-in title recipe: a name plus the six title choices
// it sets when tapped.
class TitleStylePreset {
  // The recipe's stable id: the value My Brand stores when the
  // user chooses this recipe as their own title style (storage/
  // brand_store.dart). Ids never change once shipped — a saved
  // brand kit must keep meaning the same recipe forever — so an
  // id is a short slug, not the display name (names are words
  // for people and may be reworded; ids are for saves).
  final String id;

  // The recipe's name, the way its tile says it ("Golden").
  final String name;

  // How the letters are drawn (plain / bar / shadow / outline).
  final TitleStyle style;

  // The letters' colour.
  final TitleColor color;

  // How big the title is drawn.
  final TitleSize size;

  // The extra space between the letters (TitleSettings'
  // reference-width pixels; 0 = the font's own spacing).
  final double letterSpacing;

  // True when the title is drawn in capitals.
  final bool allCaps;

  // How the title arrives on screen. (A photo has no arrival:
  // the photo editor applies the recipe WITHOUT this field —
  // see photo_editor_screen.dart.)
  final TitleAnimation animation;

  const TitleStylePreset({
    required this.id,
    required this.name,
    required this.style,
    required this.color,
    required this.size,
    required this.letterSpacing,
    required this.allCaps,
    required this.animation,
  });

  // This recipe applied to [current]: a copy of the title with
  // exactly the six recipe fields replaced. The words, position,
  // timing and bend ride through untouched — a recipe restyles a
  // title, it never rewrites or moves it. A custom (My Brand)
  // colour on the title is cleared: the recipe names a built-in
  // colour, and that colour — not the brand colour it replaces —
  // is what the recipe promises.
  TitleSettings applyTo(TitleSettings current) {
    return current.copyWith(
      style: style,
      color: color,
      size: size,
      letterSpacing: letterSpacing,
      allCaps: allCaps,
      animation: animation,
      clearCustomArgb: true,
    );
  }
}

// The built-in recipe with the given stable id, or null when no
// recipe carries it (a brand kit saved by a newer build, naming
// a recipe this build does not have — the caller then simply
// starts projects plainly rather than guessing).
TitleStylePreset? titleStylePresetById(String id) {
  for (final preset in titleStylePresets) {
    if (preset.id == id) return preset;
  }
  return null;
}

// The built-in recipes, in the order the tiles show them.
// The first six stay inside the title's existing choices; the
// seventh (Clipper, wave 67) carries the one new style the
// GTA6 hook heading needed (TitleStyle.clipper). One naming
// note: the renderer draws the Bar style's bar in
// semi-transparent black whatever colour the letters take, and
// TitleColor has no black (black letters on that dark bar
// would be invisible), so the "Bar Dark" recipe is white
// tracked capitals on the dark bar — the dark is the bar's,
// honestly named.
const List<TitleStylePreset> titleStylePresets = [
  // The everyday heading: plain white letters, medium, nothing
  // extra — the look titles start with, one tap back to it.
  TitleStylePreset(
    id: 'cleanWhite',
    name: 'Clean White',
    style: TitleStyle.plain,
    color: TitleColor.white,
    size: TitleSize.medium,
    letterSpacing: 0,
    allCaps: false,
    animation: TitleAnimation.none,
  ),
  // The headline look: big yellow capitals on the dark bar —
  // the news-thumbnail recipe.
  TitleStylePreset(
    id: 'bigNews',
    name: 'Big News',
    style: TitleStyle.solidBar,
    color: TitleColor.yellow,
    size: TitleSize.large,
    letterSpacing: 0,
    allCaps: true,
    animation: TitleAnimation.none,
  ),
  // The warm poster look: big yellow capitals with a soft
  // shadow, a little air between the letters, rising into place.
  TitleStylePreset(
    id: 'golden',
    name: 'Golden',
    style: TitleStyle.shadow,
    color: TitleColor.yellow,
    size: TitleSize.large,
    letterSpacing: 4,
    allCaps: true,
    animation: TitleAnimation.rise,
  ),
  // The quiet vlog look: small plain white letters, a touch of
  // spacing, fading in gently.
  TitleStylePreset(
    id: 'softVlog',
    name: 'Soft Vlog',
    style: TitleStyle.plain,
    color: TitleColor.white,
    size: TitleSize.small,
    letterSpacing: 2,
    allCaps: false,
    animation: TitleAnimation.fade,
  ),
  // The loud look: big hollow letters, widely tracked capitals,
  // typed on letter by letter.
  TitleStylePreset(
    id: 'outlinePop',
    name: 'Outline Pop',
    style: TitleStyle.outline,
    color: TitleColor.white,
    size: TitleSize.large,
    letterSpacing: 6,
    allCaps: true,
    animation: TitleAnimation.typewriter,
  ),
  // The sober news look: white tracked capitals on the dark
  // bar, medium size — Big News's quieter sibling.
  TitleStylePreset(
    id: 'barDark',
    name: 'Bar Dark',
    style: TitleStyle.solidBar,
    color: TitleColor.white,
    size: TitleSize.medium,
    letterSpacing: 4,
    allCaps: true,
    animation: TitleAnimation.none,
  ),
  // The GTA6 hook heading (wave 67): Anton capitals, white on
  // the bordered black box, words typed in ALL CAPS in yellow
  // (the renderer's Clipper drawing owns the look — see
  // engine/title_png.dart). The recipe fields say what the
  // style means in the shared vocabulary: the Clipper style
  // itself, white letters, LARGE (the skill's 76px at 1080
  // wide sits just over the medium fraction, and a hook
  // heading must land with presence), no tracking (Anton's
  // own spacing is the look), allCaps true in name — the
  // renderer uppercases for this style regardless — and no
  // entrance animation.
  TitleStylePreset(
    id: 'clipper',
    name: 'Clipper',
    style: TitleStyle.clipper,
    color: TitleColor.white,
    size: TitleSize.large,
    letterSpacing: 0,
    allCaps: true,
    animation: TitleAnimation.none,
  ),
];
