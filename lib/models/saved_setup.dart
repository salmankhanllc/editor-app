// saved_setup.dart — "My Setups" (Named States): one saved
// bundle of a project's whole look-and-sound SETUP, kept on a
// shared shelf (storage/setups_store.dart) and applied to ANY
// project in one tap — the way a named state in a big editor
// recalls every panel at once.
//
// A setup is a RECIPE, never a project: it holds project-level
// SETTINGS only — never clips, and never a file path. Exactly
// what it holds (and what it pointedly does NOT) is the
// feature's contract, so it is written out here in full:
//
//   HELD — the colour look (the whole FilterSettings recipe,
//     with the LUT rule below), the Fix settings, the
//     transition kind, the loudness even-out switch, the
//     music ducking strength, the title's STYLE fields (style,
//     position, size, colour — the built-in choice and a
//     custom brand colour together are the colour — animation
//     and bend), the sticker choice (kind — emoji or badge —
//     position, size, timing, with the photo rule below), and
//     the captions STYLE (size, background, colour).
//   NOT HELD — the title's WORDS and its other fields (effect,
//     timing, letter spacing, capitals, motion), the caption
//     LINES and their on/off switch, the music FILE (and its
//     volume, fades and envelope — only the ducking strength
//     travels), the overlay, the logo placement (My Brand owns
//     the logo), the background fill, the canvas and quality.
//     Applying a setup leaves every one of those exactly as
//     the project being set up already has them: a setup
//     restyles a project, it never replaces its content.
//
// THE LUT RULE (wave 35's dealing, reused exactly — no second
// version of it): a setup whose look grades through a LUT
// records only the LUT's DISPLAY NAME — the .cube file itself
// never travels inside a setup (the look file's rule: a path
// on one phone, or in one save, must not land in another's).
// Applying such a setup applies EVERYTHING ELSE and clears
// the LUT from the applied look, and the gap is NAMED to the
// user (see [gapNote]) — never a silent substitute grade.
//
// THE PHOTO-STICKER RULE (the same dealing, for wave 39's
// kind): a sticker that is one of the user's own photos is a
// file, so a setup holds only the FACT that the sticker was
// a photo ([stickerWasPhoto]) plus its position, size and
// timing — never the path. Applying applies everything else,
// sets no sticker kind, and names the gap in [gapNote].

import 'dart:convert';

import 'audio_settings.dart';
import 'captions.dart';
import 'fix_settings.dart';
import 'project.dart';
import 'sticker_settings.dart';
import 'title_settings.dart';
import 'transition.dart';
import 'video_filter.dart';

// One saved setup: the name the user gave it, and the bundle
// of settings it restores when applied. Immutable, like every
// other model value here.
class SavedSetup {
  // The name shown on the setup's shelf row (the user's own
  // words, or the panel's "Setup N" suggestion kept as-is).
  final String name;

  // The colour look: the whole FilterSettings recipe, exactly
  // as My Looks stores one — with ONE change when the grade
  // is a LUT: the stored copy's path is emptied and only the
  // display name stays (the LUT rule, above).
  final FilterSettings filter;

  // The Fix shelf's settings (denoise, auto light, flicker).
  final FixSettings fix;

  // The transition applied at every join.
  final TransitionKind transition;

  // The export's loudness even-out switch.
  final bool evenOutLoudness;

  // How hard the music dips under the clips' own sound. ONLY
  // this part of the audio settings travels — the music file
  // and its levels stay each project's own.
  final DuckingStrength ducking;

  // The title's STYLE fields, carried in a TitleSettings
  // whose text is always '' (the words are never held) and
  // whose unheld fields (effect, timing, letter spacing,
  // capitals, motion) sit at their defaults and are never
  // read at apply time: applying merges ONLY style, position,
  // size, colour, customArgb, animation and bend into the
  // project's own title (EditorState.applySetup).
  final TitleSettings titleStyle;

  // The sticker choice: kind (emoji or badge), position,
  // size and timing. A photo sticker is stored with NO kind
  // (see [stickerWasPhoto]) and imagePath is always '' here —
  // a setup never carries a file path. The motion track is
  // not held: it sits at its null default and is never read.
  final StickerSettings sticker;

  // True when the captured project's sticker was one of the
  // user's own photos (My Stickers): the kind could not be
  // held (it is a file), so the setup remembers the fact and
  // [gapNote] names the gap when the setup is applied.
  final bool stickerWasPhoto;

  // The captions' shared style (size, background, colour) —
  // never the lines, never the on/off switch.
  final CaptionStyle captionStyle;

  const SavedSetup({
    required this.name,
    required this.filter,
    required this.fix,
    required this.transition,
    required this.evenOutLoudness,
    required this.ducking,
    required this.titleStyle,
    required this.sticker,
    required this.stickerWasPhoto,
    required this.captionStyle,
  });

  // Captures a project's setup under [name]: exactly the held
  // slots listed in the file header, taken from the project
  // as it stands, with the two file-shaped parts dealt with
  // by their rules (the LUT keeps its name and loses its
  // path; a photo sticker becomes the [stickerWasPhoto]
  // fact). Everything else about the project — clips, words,
  // lines, files — is simply never read here.
  factory SavedSetup.capture({
    required String name,
    required Project project,
  }) {
    // The look, with the LUT rule applied: a LUT grade is
    // rebuilt field by field with the path emptied and the
    // display name kept (FilterSettings' plain constructor
    // is what makes "same recipe, no path" expressible).
    final sourceFilter = project.filter;
    final filter = sourceFilter.lutPath == null
        ? sourceFilter
        : FilterSettings(
            preset: sourceFilter.preset,
            // The path does NOT travel (the LUT rule).
            lutPath: null,
            lutName: sourceFilter.lutName,
            intensity: sourceFilter.intensity,
            character: sourceFilter.character,
            brightness: sourceFilter.brightness,
            contrast: sourceFilter.contrast,
            saturation: sourceFilter.saturation,
            highlights: sourceFilter.highlights,
            shadows: sourceFilter.shadows,
            sharpen: sourceFilter.sharpen,
            warmth: sourceFilter.warmth,
            tint: sourceFilter.tint,
            blackPoint: sourceFilter.blackPoint,
            midtones: sourceFilter.midtones,
            whitePoint: sourceFilter.whitePoint,
          );
    // The title's held style fields, and ONLY those: the
    // words stay out (text ''), and the unheld fields take
    // their defaults so the stored value can never smuggle
    // one in.
    final title = project.title;
    final titleStyle = TitleSettings(
      text: '',
      style: title.style,
      position: title.position,
      size: title.size,
      color: title.color,
      customArgb: title.customArgb,
      animation: title.animation,
      bend: title.bend,
    );
    // The sticker: a photo kind becomes the fact plus its
    // placement; an emoji or badge kind is held as it stands
    // (minus the motion track, which is not held).
    final sourceSticker = project.sticker;
    final wasPhoto = sourceSticker.imagePath.isNotEmpty;
    final sticker = wasPhoto
        ? StickerSettings(
            position: sourceSticker.position,
            size: sourceSticker.size,
            timing: sourceSticker.timing,
          )
        : StickerSettings(
            emoji: sourceSticker.emoji,
            badge: sourceSticker.badge,
            position: sourceSticker.position,
            size: sourceSticker.size,
            timing: sourceSticker.timing,
          );
    return SavedSetup(
      name: name,
      filter: filter,
      fix: project.fix,
      transition: project.transition,
      evenOutLoudness: project.evenOutLoudness,
      ducking: project.audio.ducking,
      titleStyle: titleStyle,
      sticker: sticker,
      stickerWasPhoto: wasPhoto,
      captionStyle: project.captions.style,
    );
  }

  // True when this setup's look names a LUT: the recorded
  // display name is the trace capture leaves, and a path a
  // hand-mangled save still carries counts too (wave 35's
  // parse rule — either trace means a LUT was the grade, and
  // a foreign path must never be applied as-is).
  bool get namesLut =>
      filter.lutName.isNotEmpty || filter.lutPath != null;

  // The look an apply should actually use: the stored recipe
  // itself when it names no LUT, and — when it does — the
  // recipe with the LUT cleared and EVERYTHING else kept
  // (wave 13's settingsToApply, word for word in behaviour).
  // The caller names the gap to the user (see [gapNote]);
  // this getter only decides what lands.
  FilterSettings get filterToApply =>
      namesLut ? filter.copyWith(clearLut: true) : filter;

  // The plain-words line naming what an apply of this setup
  // could NOT carry, or '' when the setup applies whole.
  // The LUT sentence mirrors wave 35's look-file note ("This
  // look used a LUT file, which is not in the look file — the
  // rest of the look was saved."), with the recorded name
  // spoken when there is one; the photo-sticker sentence
  // follows the same shape. Both gaps together join into one
  // line with a space.
  String get gapNote {
    // The sentences that apply, in a fixed order (LUT first).
    final parts = <String>[
      if (namesLut)
        filter.lutName.isNotEmpty
            ? 'This setup used a LUT file (“${filter.lutName}”), '
                'which is not in the setup — the rest of the '
                'setup was applied.'
            : 'This setup used a LUT file, which is not in '
                'the setup — the rest of the setup was applied.',
      if (stickerWasPhoto)
        'This setup used one of your sticker photos, which '
            'is not in the setup — the rest of the setup was '
            'applied.',
    ];
    return parts.join(' ');
  }

  // One short line saying what is inside, for the shelf row:
  // the look, the joins, and whichever sound choices are on,
  // joined with ' · '. A setup with nothing set anywhere
  // reads 'Plain setup'.
  String get summary {
    // The look's part: a named LUT, a preset's label, or the
    // plain words for no grade.
    final look = namesLut
        ? (filter.lutName.isNotEmpty
            ? 'LUT: ${filter.lutName}'
            : 'LUT look')
        : filter.preset == VideoFilterPreset.none
            ? 'No filter'
            : filter.preset.label;
    // The parts that are on, in shelf order.
    final parts = <String>[
      look,
      if (transition != TransitionKind.none)
        '${transition.label} joins',
      if (fix.isUsed) 'Fix on',
      if (ducking != DuckingStrength.off)
        'Ducking: ${ducking.label}',
      if (evenOutLoudness) 'Even sound',
    ];
    return parts.join(' · ');
  }

  // This setup renamed (the shelf's rename flow): every held
  // slot carried over untouched, only the name changed.
  SavedSetup renamed(String newName) {
    return SavedSetup(
      name: newName,
      filter: filter,
      fix: fix,
      transition: transition,
      evenOutLoudness: evenOutLoudness,
      ducking: ducking,
      titleStyle: titleStyle,
      sticker: sticker,
      stickerWasPhoto: stickerWasPhoto,
      captionStyle: captionStyle,
    );
  }

  // True when [other] is the same saved setup (same name,
  // same bundle) — how the store finds the entry a delete or
  // rename means, in a shelf where two setups may share a
  // name but never a name AND a bundle by accident. Compared
  // through the JSON map so the double fields compare exactly
  // as stored (SavedLook.sameLookAs, mirrored).
  bool sameSetupAs(SavedSetup other) {
    return name == other.name &&
        jsonEncode(toJson()) == jsonEncode(other.toJson());
  }

  // This setup as a plain JSON map for the shelf's save: the
  // name plus each held slot in its own model's map shape.
  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'filter': filter.toJson(),
      'fix': fix.toJson(),
      'transition': transition.name,
      'evenOutLoudness': evenOutLoudness,
      'ducking': ducking.name,
      'titleStyle': titleStyle.toJson(),
      'sticker': sticker.toJson(),
      'stickerWasPhoto': stickerWasPhoto,
      'captionStyle': captionStyle.toJson(),
    };
  }

  // Rebuilds one setup from its stored map, the lenient way
  // every reader of a save in this app works: anything the
  // wrong shape (not a map, a missing or blank name, a slot
  // that will not parse) answers null — the shelf skips that
  // entry instead of failing the whole list. Never throws
  // (SavedLook.tryParse, mirrored).
  static SavedSetup? tryParse(Object? value) {
    try {
      // The entry must be a map at all.
      if (value is! Map) return null;
      // The name must be a non-blank string.
      final name = value['name'];
      if (name is! String || name.trim().isEmpty) return null;
      // Each slot's map must be a map its model can rebuild
      // (their fromJson readers throw on a wrong shape —
      // caught below).
      final rawFilter = value['filter'];
      final rawFix = value['fix'];
      final rawTitle = value['titleStyle'];
      final rawSticker = value['sticker'];
      final rawCaptionStyle = value['captionStyle'];
      if (rawFilter is! Map ||
          rawFix is! Map ||
          rawTitle is! Map ||
          rawSticker is! Map ||
          rawCaptionStyle is! Map) {
        return null;
      }
      // The enum and switch slots, matched by name with the
      // defaults as fallback (the models' own pick habit).
      T pick<T extends Enum>(List<T> values, Object? raw, T fallback) {
        for (final candidate in values) {
          if (candidate.name == raw) return candidate;
        }
        return fallback;
      }

      return SavedSetup(
        name: name,
        filter:
            FilterSettings.fromJson(rawFilter.cast<String, dynamic>()),
        fix: FixSettings.fromJson(rawFix.cast<String, dynamic>()),
        transition: pick(
          TransitionKind.values,
          value['transition'],
          TransitionKind.none,
        ),
        evenOutLoudness: value['evenOutLoudness'] as bool? ?? false,
        ducking: pick(
          DuckingStrength.values,
          value['ducking'],
          DuckingStrength.off,
        ),
        titleStyle:
            TitleSettings.fromJson(rawTitle.cast<String, dynamic>()),
        sticker:
            StickerSettings.fromJson(rawSticker.cast<String, dynamic>()),
        stickerWasPhoto: value['stickerWasPhoto'] as bool? ?? false,
        captionStyle: CaptionStyle.fromJson(
          rawCaptionStyle.cast<String, dynamic>(),
        ),
      );
    } catch (_) {
      // Any failure at all means "not a setup", never a crash.
      return null;
    }
  }
}
