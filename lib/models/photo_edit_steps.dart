// photo_edit_steps.dart — the photo edit as a LIST OF STEPS
// (wave 47): which changes an edit carries, in the order the
// export chain applies them, what each step is called, and
// what an edit looks like with some of its steps rested.
//
// The photo editor's Edits panel shows this list: one row per
// applied step, each row with an eye and a ✕.
//   * The EYE rests the step: the step's name goes into the
//     edit's disabledSteps set (models/photo_edit.dart), its
//     VALUES stay stored exactly as they are, and every render
//     — the preview and the Save alike — is built from the
//     EFFECTIVE edit below, where a rested step reads as
//     neutral. Opening the eye again restores the step
//     exactly, because nothing about it ever changed.
//   * The ✕ REMOVES the step: its values go back to neutral
//     in the edit itself (photoEditStepNeutralized) and its
//     eye entry goes with them. The photo editor has no Undo,
//     so a removal is final the moment it lands — the panel
//     says so in its small print.
//
// A step is listed only while the edit actually CARRIES it
// (a straighten angle set, a grade chosen, a title written):
// the detection below reads the same "is it used" tests the
// chain builder reads, so the list can never promise a step
// the export would not apply, nor hide one it would.

import 'background_settings.dart';
import 'double_exposure.dart';
import 'photo_colour.dart';
import 'photo_edit.dart';
import 'photo_frame.dart';
import 'sticker_settings.dart';
import 'title_settings.dart';
import 'video_filter.dart';

// The steps that make up the colour LOOK — the grade and the
// eleven hand adjustments, all stored on the edit's filter.
// The Filters panel's candidate previews (the preset tiles,
// the LUT tile, the My Looks tiles) replace the whole look
// with a candidate, so they clear THESE eyes on their preview
// edit: a shut eye is a word about the CURRENT look, and a
// candidate is not it. The photo's other standing work (the
// fix, the deep colour, the shape) still applies to those
// previews, exactly as it always has.
const Set<PhotoEditStep> photoLookSteps = {
  PhotoEditStep.filter,
  PhotoEditStep.character,
  PhotoEditStep.levels,
  PhotoEditStep.brightness,
  PhotoEditStep.contrast,
  PhotoEditStep.saturation,
  PhotoEditStep.highlights,
  PhotoEditStep.shadows,
  PhotoEditStep.sharpen,
  PhotoEditStep.warmth,
  PhotoEditStep.tint,
};

// A whole number with its sign spoken (+20, -15, 0): the way
// the step labels print the signed slider values.
String _signed(int value) => value > 0 ? '+$value' : '$value';

// The steps [edit] carries, in the export chain's own order
// (the PhotoEditStep enum's order), each with the plain-words
// label its Edits-list row shows. An edit that changes nothing
// answers an empty list — the panel then shows its one quiet
// "No edits yet" line.
List<({PhotoEditStep step, String label})> photoEditSteps(PhotoEdit edit) {
  // The rows, gathered in chain order below.
  final steps = <({PhotoEditStep step, String label})>[];
  // Adds one row.
  void add(PhotoEditStep step, String label) =>
      steps.add((step: step, label: label));

  // 1. Straighten: a fine angle is set (the Turn panel's
  // slider). The label speaks the angle itself.
  if (edit.straighten != 0) {
    add(PhotoEditStep.straighten, 'Straighten ${edit.straighten}°');
  }
  // 2. Turn: quarter turns and/or the sideways flip. The label
  // names each half that is set ("Turned right · Flipped").
  if (edit.quarterTurns != 0 || edit.flipH) {
    final parts = <String>[
      if (edit.quarterTurns == 1) 'Turned right',
      if (edit.quarterTurns == 2) 'Turned around',
      if (edit.quarterTurns == 3) 'Turned left',
      if (edit.flipH) 'Flipped',
    ];
    add(PhotoEditStep.turn, parts.join(' · '));
  }
  // 3. Size: a fixed canvas shape. A non-black background fill
  // rides in the same step — it only ever acts inside one.
  if (edit.canvas != PhotoCanvas.original) {
    final fill = edit.background.fill;
    add(
      PhotoEditStep.size,
      'Size ${edit.canvas.label}'
      '${fill != BackgroundFill.black ? ' · ${fill.label} background' : ''}',
    );
  }
  // 4–5. The Fix shelf's two photo stages, as separate steps:
  // each has its own control and its own chain piece.
  if (edit.fix.denoise > 0) {
    add(PhotoEditStep.denoise, 'Denoise ${edit.fix.denoise}');
  }
  if (edit.fix.autoLight) {
    add(PhotoEditStep.autoLight, 'Auto light');
  }
  // 6. The grade: a preset or a LUT holds the slot. The label
  // is the source's own name (the preset's label, the LUT
  // file's display name — a bare "LUT" when a save kept no
  // name). The Intensity dose is a property of the grade, not
  // a step of its own, so it is not listed.
  final look = edit.filter;
  if (look.gradeChain != null) {
    add(
      PhotoEditStep.filter,
      look.hasLut
          ? 'Filter: ${look.lutName.isNotEmpty ? look.lutName : 'LUT'}'
          : 'Filter: ${look.preset.label}',
    );
  }
  // 7. Character: the bundle dosed inside the grade, listed
  // on its own because it can stand alone (no grade chosen)
  // and rests on its own.
  if (look.character > 0) {
    add(
      PhotoEditStep.character,
      'Character ${(look.character * 100).round()}%',
    );
  }
  // 8. Levels: the trio compiles to ONE curves filter, so it
  // is one step — resting it lifts the whole remap out.
  if (look.blackPoint != 0 || look.midtones != 0 || look.whitePoint != 0) {
    add(PhotoEditStep.levels, 'Levels');
  }
  // 9–15. The hand adjustments, one step each, in the adjust
  // chain's own order. The eq trio speak as points off their
  // neutral (brightness/contrast/saturation ×100); the rest
  // speak in their sliders' own numbers.
  if (look.brightness != 0) {
    add(
      PhotoEditStep.brightness,
      'Brightness ${_signed((look.brightness * 100).round())}',
    );
  }
  if (look.contrast != 1) {
    add(
      PhotoEditStep.contrast,
      'Contrast ${_signed(((look.contrast - 1) * 100).round())}',
    );
  }
  if (look.saturation != 1) {
    add(
      PhotoEditStep.saturation,
      'Saturation ${_signed(((look.saturation - 1) * 100).round())}',
    );
  }
  if (look.highlights != 0) {
    add(
      PhotoEditStep.highlights,
      'Highlights ${_signed(look.highlights.round())}',
    );
  }
  if (look.shadows != 0) {
    add(
      PhotoEditStep.shadows,
      'Shadows ${_signed(look.shadows.round())}',
    );
  }
  if (look.sharpen != 0) {
    add(PhotoEditStep.sharpen, 'Sharpen ${look.sharpen.round()}');
  }
  if (look.warmth != 0) {
    add(PhotoEditStep.warmth, 'Warmth ${_signed(look.warmth.round())}');
  }
  if (look.tint != 0) {
    add(PhotoEditStep.tint, 'Tint ${_signed(look.tint.round())}');
  }
  // 16–20. The deep-colour shelf, part by part in its chain's
  // order: vibrance, the per-colour mix (one step — its bands
  // are one section of one shelf), the three-range grading,
  // then the two finishing amounts.
  final colour = edit.colour;
  if (colour.vibrance != 0) {
    add(PhotoEditStep.vibrance, 'Vibrance ${_signed(colour.vibrance)}');
  }
  if (ColourMixBand.values.any((band) => colour.mixDose(band) != 0)) {
    add(PhotoEditStep.colourMix, 'Colour Mix');
  }
  if (colour.shadowsWarmth != 0 ||
      colour.shadowsTint != 0 ||
      colour.midtonesWarmth != 0 ||
      colour.midtonesTint != 0 ||
      colour.highlightsWarmth != 0 ||
      colour.highlightsTint != 0) {
    add(PhotoEditStep.colourGrading, 'Colour Grading');
  }
  if (colour.grain > 0) {
    add(PhotoEditStep.grain, 'Grain ${colour.grain}');
  }
  if (colour.vignette > 0) {
    add(PhotoEditStep.vignette, 'Vignette ${colour.vignette}');
  }
  // 21. Double Exposure: a second photo chosen AND a strength
  // above zero — the model's own "active" test, the one the
  // builder reads.
  if (edit.doubleExposure.isActive) {
    add(PhotoEditStep.doubleExposure, 'Double Exposure');
  }
  // 22. Text: the title's words. A long title is cut short in
  // the label (the row is a summary; the Text panel holds the
  // whole words).
  if (edit.title.hasTitle) {
    final words = edit.title.text.trim();
    add(
      PhotoEditStep.text,
      'Text: ${words.length > 24 ? '${words.substring(0, 24)}…' : words}',
    );
  }
  // 23. Sticker: whichever kind fills the one slot — the
  // badge's own words, "Photo" for the user's own picture, the
  // emoji itself otherwise (the renderer's precedence: badge,
  // then photo, then emoji).
  final sticker = edit.sticker;
  if (sticker.hasSticker) {
    add(
      PhotoEditStep.sticker,
      sticker.badge != null
          ? 'Sticker: ${sticker.badge!.text}'
          : sticker.imagePath.isNotEmpty
              ? 'Sticker: Photo'
              : 'Sticker: ${sticker.emoji}',
    );
  }
  // 24. Frame: a border stands around the finished photo —
  // the model's own "active" test, the one the builder
  // reads. The label names the thickness and the colour.
  if (edit.frame.isActive) {
    add(
      PhotoEditStep.frame,
      'Frame: ${edit.frame.thickness.label} · ${edit.frame.colour.label}',
    );
  }
  return steps;
}

// [edit] with ONE step's values back at neutral — everything
// else untouched, the shut-eye set included (the caller
// decides what happens to the eye entry: the effective edit
// keeps it, a removal drops it). This is the ONE spelling of
// "neutral" per step: the effective edit and the Edits
// panel's ✕ both read it, so a rested step and a removed step
// render identically.
PhotoEdit photoEditStepNeutralized(PhotoEdit edit, PhotoEditStep step) {
  // The look, for the steps that live on it.
  final look = edit.filter;
  // The deep-colour shelf, for the steps that live on it.
  final colour = edit.colour;
  return switch (step) {
    // The angle back to standing straight.
    PhotoEditStep.straighten => edit.copyWith(straighten: 0),
    // The turns and the flip back to the way it was taken.
    PhotoEditStep.turn => edit.copyWith(quarterTurns: 0, flipH: false),
    // The shape back to the photo's own, its fill back to the
    // black default (the fill only acts inside a fixed shape).
    PhotoEditStep.size => edit.copyWith(
        canvas: PhotoCanvas.original,
        background: const BackgroundSettings(),
      ),
    // The denoise dose off; the rest of the fix untouched.
    PhotoEditStep.denoise =>
      edit.copyWith(fix: edit.fix.copyWith(denoise: 0)),
    // The automatic light off; the rest of the fix untouched.
    PhotoEditStep.autoLight =>
      edit.copyWith(fix: edit.fix.copyWith(autoLight: false)),
    // The grade slot emptied: no preset, no LUT. (The
    // adjustments are separate steps and stay.)
    PhotoEditStep.filter => edit.copyWith(
        filter: look.copyWith(
          preset: VideoFilterPreset.none,
          clearLut: true,
        ),
      ),
    // The Character dose back to none.
    PhotoEditStep.character =>
      edit.copyWith(filter: look.copyWith(character: 0)),
    // The Levels trio back to centred.
    PhotoEditStep.levels => edit.copyWith(
        filter: look.copyWith(blackPoint: 0, midtones: 0, whitePoint: 0),
      ),
    // Each hand adjustment back to its own neutral value.
    PhotoEditStep.brightness =>
      edit.copyWith(filter: look.copyWith(brightness: 0)),
    PhotoEditStep.contrast =>
      edit.copyWith(filter: look.copyWith(contrast: 1)),
    PhotoEditStep.saturation =>
      edit.copyWith(filter: look.copyWith(saturation: 1)),
    PhotoEditStep.highlights =>
      edit.copyWith(filter: look.copyWith(highlights: 0)),
    PhotoEditStep.shadows =>
      edit.copyWith(filter: look.copyWith(shadows: 0)),
    PhotoEditStep.sharpen =>
      edit.copyWith(filter: look.copyWith(sharpen: 0)),
    PhotoEditStep.warmth => edit.copyWith(filter: look.copyWith(warmth: 0)),
    PhotoEditStep.tint => edit.copyWith(filter: look.copyWith(tint: 0)),
    // The shelf's parts back to their defaults, one at a time.
    PhotoEditStep.vibrance =>
      edit.copyWith(colour: colour.copyWith(vibrance: 0)),
    PhotoEditStep.colourMix => edit.copyWith(
        colour: colour.copyWith(
          mixReds: 0,
          mixYellows: 0,
          mixGreens: 0,
          mixCyans: 0,
          mixBlues: 0,
          mixMagentas: 0,
        ),
      ),
    PhotoEditStep.colourGrading => edit.copyWith(
        colour: colour.copyWith(
          shadowsWarmth: 0,
          shadowsTint: 0,
          midtonesWarmth: 0,
          midtonesTint: 0,
          highlightsWarmth: 0,
          highlightsTint: 0,
        ),
      ),
    PhotoEditStep.grain => edit.copyWith(colour: colour.copyWith(grain: 0)),
    PhotoEditStep.vignette =>
      edit.copyWith(colour: colour.copyWith(vignette: 0)),
    // The exposure back to no second photo at all.
    PhotoEditStep.doubleExposure =>
      edit.copyWith(doubleExposure: const DoubleExposureSettings()),
    // The title back to no words (the model's "no title").
    PhotoEditStep.text => edit.copyWith(title: const TitleSettings()),
    // The sticker back to no sticker.
    PhotoEditStep.sticker =>
      edit.copyWith(sticker: const StickerSettings()),
    // The frame back to no border at all (its colour goes
    // with it — a removed step leaves nothing behind, the
    // ✕'s rule for every step).
    PhotoEditStep.frame =>
      edit.copyWith(frame: const PhotoFrameSettings()),
  };
}

// The edit as the export SEES it: every rested step (its eye
// shut in the Edits list) neutralized, everything else exactly
// as stored. The stored edit is never changed by this — the
// result is a throwaway the ONE chain builder (and the photo
// screen's own overlay/export-width decisions) render from,
// so the preview and the Save skip a rested step in exactly
// the same way, and waking the eye restores the step exactly
// because its values never moved. With no eyes shut the edit
// itself is returned, so every chain stays byte-identical to
// the one from before the Edits list existed.
PhotoEdit effectivePhotoEdit(PhotoEdit edit) {
  // No eyes shut: the edit as it stands.
  if (edit.disabledSteps.isEmpty) return edit;
  // Fold the neutralizations, one rested step at a time (the
  // order cannot matter — each step owns disjoint values).
  var effective = edit;
  for (final step in edit.disabledSteps) {
    effective = photoEditStepNeutralized(effective, step);
  }
  return effective;
}

// The steps that are the photo's FRAME, not its edits (wave
// 56): the canvas shape (size), the quarter turns and flip
// (turn) and the fine straighten angle. The Before/After
// compare rests every EDIT and keeps the frame: the original
// a user compares against is their photo as it stands in the
// shape they chose — un-turning or un-shaping it would show a
// different picture's geometry, not the same picture unedited.
// (The border step — PhotoEditStep.frame, wave 62 — is NOT
// one of these despite its name: it is a decoration laid over
// the finished picture, like the vignette, not the photo's
// own geometry, so the compare rests it with the other edits.)
const Set<PhotoEditStep> photoFrameSteps = {
  PhotoEditStep.straighten,
  PhotoEditStep.turn,
  PhotoEditStep.size,
};

// [edit] with EVERY edit step rested at once (wave 56): the
// value the Before/After compare asks the preview service
// for. It is the ordinary wave-47 dealing widened to the
// whole list — the returned edit carries every non-frame
// step in its shut-eye set, so the ONE builder's effective
// edit (above) renders the photo with no fix, no look, no
// deep colour, no second photo and no words or sticker laid
// over it, while the frame steps in [photoFrameSteps] stay
// exactly as they stand. The stored edit is never changed:
// this is a copy, and its values ride along untouched under
// the shut eyes, exactly as a single rested step's do.
PhotoEdit photoEditFullyRested(PhotoEdit edit) {
  return edit.copyWith(
    disabledSteps: {
      // The eyes already shut stay shut.
      ...edit.disabledSteps,
      // Plus every step that is an edit (the frame steps are
      // the only ones left awake).
      for (final step in PhotoEditStep.values)
        if (!photoFrameSteps.contains(step)) step,
    },
  );
}
