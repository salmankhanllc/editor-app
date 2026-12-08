// podcast_template.dart — WAVE 93: the Podcast
// Templates. A template is a named BUNDLE over the
// standing machinery — a style, a layout choice, a
// caption place, a caption-size override and the
// four switches — nothing here renders anything by
// itself. Picking one in the Make Clips sheet sets
// all of those in one tap; the user can then change
// any single one, and the sheet stops calling the
// mix a template (it becomes their own settings —
// no locked mode, no snap-back).
//
// Exactly three, by the brief:
//   * Duo — two-speaker podcasts: the face split
//     preferred (the Classic style's standing
//     behaviour), the word-by-word captions in the
//     split's own place, the clean boxed hook
//     title, the Classic colourway.
//   * Solo — one speaker: the Follow Face layout,
//     centre captions, the Punch hook title in the
//     Punch colourway.
//   * Studio — the polished one: the Showcase
//     title card, the full frame, LARGE captions
//     (a size override over Showcase's own medium),
//     the Fact Card on, the bright-clean grade
//     (Showcase's own).
//
// The brand kit's precedence is the standing one:
// while My Brand stands picked (a kit in force),
// the kit is the colourway — a template then sets
// its layout, caption place and switches and
// leaves the style on My Brand, and its card says
// so. The sheet owns that rule; this file is only
// the bundles' data.

import '../engine/direct_clip_service.dart' show DirectClipLayoutChoice;
import 'captions.dart' show CaptionSize;
import 'clip_style.dart';

// One podcast template: the whole bundle, as data.
class PodcastTemplate {
  // The template's stable id (its card's key and
  // the sheet's standing-template marker).
  final String id;

  // The name on its card.
  final String name;

  // One plain line on its card, saying who it is
  // for and what it does.
  final String blurb;

  // The bundle's style (the colourway, the title
  // treatment, the caption size it starts from).
  final ClipStyle style;

  // The bundle's layout choice (wave 91's doors).
  final DirectClipLayoutChoice layout;

  // The bundle's caption place: true = the frame's
  // centre (wave 90), false = the standing place.
  final bool captionCentre;

  // A caption-size override over the style's own
  // size, or null = the style's size stands
  // (Studio's large-over-medium is the one user).
  final CaptionSize? captionSizeOverride;

  // The bundle's four switches.
  final bool factCard;
  final bool hookTeaser;
  final bool tightenPauses;
  final bool endCard;

  // The sample caption line its card's preview
  // draws (a real composed preview in the
  // template's own colours — engine/
  // template_preview.dart), and which of its
  // words the preview lights.
  final String sampleCaption;
  final int sampleHighlight;

  const PodcastTemplate({
    required this.id,
    required this.name,
    required this.blurb,
    required this.style,
    required this.layout,
    required this.captionCentre,
    required this.captionSizeOverride,
    required this.factCard,
    required this.hookTeaser,
    required this.tightenPauses,
    required this.endCard,
    required this.sampleCaption,
    required this.sampleHighlight,
  });

  // Duo: two voices, the split between them.
  static const PodcastTemplate duo = PodcastTemplate(
    id: 'duo',
    name: 'Duo',
    blurb:
        'For two voices: the face split, word-by-word '
        'captions under it, and the clean boxed title.',
    style: ClipStyle.classic,
    layout: DirectClipLayoutChoice.auto,
    captionCentre: false,
    captionSizeOverride: null,
    factCard: false,
    hookTeaser: false,
    tightenPauses: false,
    endCard: false,
    sampleCaption: 'and that is when it changed',
    sampleHighlight: 5,
  );

  // Solo: one voice, followed.
  static const PodcastTemplate solo = PodcastTemplate(
    id: 'solo',
    name: 'Solo',
    blurb:
        'For one voice: the frame follows the face, '
        'captions in the centre, and the Punch hook '
        'title.',
    style: ClipStyle.punch,
    layout: DirectClipLayoutChoice.followFace,
    captionCentre: true,
    captionSizeOverride: null,
    factCard: false,
    hookTeaser: false,
    tightenPauses: false,
    endCard: false,
    sampleCaption: 'nobody believed me at first',
    sampleHighlight: 1,
  );

  // Studio: the polished card-led look.
  static const PodcastTemplate studio = PodcastTemplate(
    id: 'studio',
    name: 'Studio',
    blurb:
        'The polished one: a title card, the full '
        'frame, big captions, the fact card, and a '
        'bright clean grade.',
    style: ClipStyle.showcase,
    layout: DirectClipLayoutChoice.fullFrame,
    captionCentre: false,
    captionSizeOverride: CaptionSize.large,
    factCard: true,
    hookTeaser: false,
    tightenPauses: false,
    endCard: false,
    sampleCaption: 'welcome back to the show',
    sampleHighlight: 4,
  );

  // Every template, in card order.
  static const List<PodcastTemplate> all = [duo, solo, studio];

  // The template an id names, or null.
  static PodcastTemplate? byId(String id) {
    for (final template in all) {
      if (template.id == id) return template;
    }
    return null;
  }
}
