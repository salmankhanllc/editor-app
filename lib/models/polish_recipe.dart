// polish_recipe.dart — the ONE-TAP POLISH recipe (wave 50): the
// fixed, named combination the Filters panel's Polish button
// lands on a project in a single tap, so a plain video comes
// out looking and sounding finished without the user opening a
// single slider.
//
// The recipe composes EXISTING settings only — there is no
// polish engine anywhere: the look is an ordinary FilterSettings
// (the Bright Clean preset dosed by Intensity, plus two hand
// adjustments set as absolute values), the fix is the ordinary
// FixSettings flicker repair, and the sound is the project's
// ordinary loudness even-out switch. Every dose is a named
// constant HERE, in one place, so the recipe can be read,
// tuned and tested without hunting through the panel code.
//
// What the recipe does NOT touch is as much a part of it as
// what it does: the other nine adjustments, the Character dose,
// the denoise dose and the auto-light switch all stay exactly
// where the user left them — polish names the grade source,
// the intensity, Sharpen, Warmth, the flicker fix and the
// loudness switch, and replaces ONLY those (see
// EditorState.applyPolish, which lands them as ONE undo step).

import 'fix_settings.dart';
import 'video_filter.dart';

// The Polish recipe: its doses, what it composes from a
// project's current settings, and the plain words the panel
// and the confirm sheet speak about it. All static — there is
// exactly one recipe, so there is nothing to instantiate.
class PolishRecipe {
  // No instances: the recipe is a single fixed fact.
  PolishRecipe._();

  // The look's grade: the Bright Clean preset (the owner's
  // signature grade in video_filter.dart).
  static const VideoFilterPreset preset = VideoFilterPreset.brightClean;

  // The look's intensity: the grade at 90% — nearly full, with
  // a breath of the original picture left in it, so the finish
  // never looks painted on.
  static const double intensity = 0.9;

  // The Sharpen dose, set as an ABSOLUTE value on the model's
  // own 0–100 scale: a little — enough to crisp the picture,
  // far from the crunchy top of the range.
  static const double sharpen = 15;

  // The Warmth dose, set as an ABSOLUTE value on the model's
  // own −50..+50 scale: a touch warmer, the friendly finish.
  static const double warmth = 5;

  // The sound's part: the export's loudness even-out ON (the
  // finished audio is normalised to −14 LUFS, the level the
  // social platforms expect — see Project.evenOutLoudness).
  static const bool evenOutLoudness = true;

  // The look the recipe lands, composed from the project's
  // CURRENT look: the grade source becomes the recipe's preset
  // (a loaded LUT is cleared — the slot holds one source, and
  // the recipe's is the preset), the intensity and the two
  // named adjustments become the recipe's doses, and every
  // other part of the look (the remaining adjustments, the
  // Character dose) is carried over untouched.
  static FilterSettings filterFor(FilterSettings current) {
    return current.copyWith(
      preset: preset,
      clearLut: true,
      intensity: intensity,
      sharpen: sharpen,
      warmth: warmth,
    );
  }

  // The fix the recipe lands, composed from the project's
  // CURRENT fix: the old-video flicker repair ON, the denoise
  // dose and the auto-light switch carried over untouched.
  static FixSettings fixFor(FixSettings current) {
    return current.copyWith(fixFlicker: true);
  }

  // The display name of the grade a look currently holds, for
  // the confirm sheet's replace line: the LUT's own name when
  // a LUT holds the slot, the preset's label when a preset
  // does, and null when the slot is empty (nothing would be
  // replaced, so the sheet prints no warning line at all). A
  // Character dose alone is NOT a grade here — the recipe
  // leaves Character standing, so nothing is replaced.
  static String? replacedLookName(FilterSettings current) {
    // A loaded LUT holds the grade slot: its file's name (or,
    // for a nameless one, plain words for what it is).
    if (current.hasLut) {
      return current.lutName.isEmpty
          ? 'your imported LUT'
          : current.lutName;
    }
    // A chosen preset holds the slot: its panel label.
    if (current.preset != VideoFilterPreset.none) {
      return current.preset.label;
    }
    // No grade: nothing to replace.
    return null;
  }

  // The confirm sheet's change list: what one tap will do,
  // one plain line per part of the recipe, in the recipe's
  // own order (look, adjustments, fix, sound).
  static const List<String> changeLines = [
    'Look — Bright Clean, at 90%',
    'Sharpen — a little',
    'Warmth — a touch warmer',
    'Old-video flicker — fixed',
    'Sound — evened out',
  ];

  // The result line's parts, in the same order — the panel
  // joins them into [resultLine] after a polish lands.
  static const List<String> resultParts = [
    'Bright Clean look',
    'Sharpen a little',
    'A touch warmer',
    'Flicker fix',
    'Sound evened out',
  ];

  // The line the Filters panel shows after a polish lands:
  // "Polish added: Bright Clean look · Sharpen a little ·
  // A touch warmer · Flicker fix · Sound evened out."
  static String get resultLine =>
      'Polish added: ${resultParts.join(' · ')}.';
}
