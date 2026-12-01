// title_settings.dart — the project's one text title: what it says and
// how it sits on the exported video.
//
// Like the filter look and the transition, the title is PROJECT-wide
// and lives on the Project value, so editing it is an ordinary
// undoable edit. This file only DESCRIBES the title; at export time
// the title_png service draws it into a PNG and the command builder
// overlays that PNG on the finished video.
//
// The colours are stored as plain ARGB integers so this model stays
// free of UI imports — the PNG service turns the integer into a
// dart:ui Color when it draws.

import 'package:characters/characters.dart';

import 'motion_track.dart';

// Where on the frame the title sits.
enum TitlePosition {
  // Near the top edge (the classic heading spot).
  top('Top'),

  // In the middle of the frame.
  center('Center'),

  // Near the bottom edge.
  bottom('Bottom');

  // Enums with fields need a const constructor.
  const TitlePosition(this.label);

  // The name shown on the choice in the Text panel.
  final String label;
}

// How big the title text is, as a share of the export width. The PNG
// service multiplies the export width by [widthFraction] to get the
// font size in pixels, so the title scales with the video.
enum TitleSize {
  // A quiet caption-sized title.
  small('Small', 0.045),

  // The everyday heading size.
  medium('Medium', 0.065),

  // A big, poster-style title.
  large('Large', 0.09);

  // Enums with fields need a const constructor.
  const TitleSize(this.label, this.widthFraction);

  // The name shown on the choice in the Text panel.
  final String label;

  // Font size as a fraction of the export width (0.065 = 6.5%).
  final double widthFraction;
}

// The title's colour. [argb] is the colour as a 32-bit ARGB integer
// (alpha first), the form dart:ui's Color constructor takes.
enum TitleColor {
  // Plain white — readable on almost anything.
  white('White', 0xFFFFFFFF),

  // A strong yellow, the owner's usual heading colour.
  yellow('Yellow', 0xFFFFEB3B),

  // A bright red for warnings and drama.
  red('Red', 0xFFFF5252),

  // A bright light blue that pops on dark footage.
  cyan('Light Blue', 0xFF00E5FF);

  // Enums with fields need a const constructor.
  const TitleColor(this.label, this.argb);

  // The name shown on the choice in the Text panel.
  final String label;

  // The colour as an ARGB integer for dart:ui's Color.
  final int argb;
}

// How the title text is styled when it is drawn: plain letters, or
// letters given a backing bar, a drop shadow, or a coloured outline.
// The PNG renderer (engine/title_png.dart) does the actual drawing
// for each style.
enum TitleStyle {
  // Just the letters, exactly as titles have always been drawn.
  plain('Plain'),

  // The letters sit on a semi-transparent black bar, so the title
  // reads clearly over busy or bright footage.
  solidBar('Bar'),

  // The letters cast a soft dark shadow, lifting them off the
  // picture without a bar.
  shadow('Shadow'),

  // The letters are drawn as a coloured outline (a stroke in the
  // title's chosen colour) over a dark, see-through fill — the
  // hollow-letters look of sports and music titles.
  outline('Outline'),

  // The GTA6-clipper hook heading (wave 67): the words ALL
  // uppercased in the Anton display face, white on a solid
  // near-black rounded box with a thin yellow border — and any
  // word the user typed in ALL CAPS drawn yellow instead of
  // white (the renderer's word-colour rule, engine/title_png
  // .dart). The style owns its whole look: the title's colour,
  // letter spacing and ALL CAPS choices do not apply to it.
  clipper('Clipper');

  // Enums with fields need a const constructor.
  const TitleStyle(this.label);

  // The name shown on the choice in the Text panel.
  final String label;
}

// A whole-image EFFECT laid over the drawn title (the type
// effects shelf of ILLUSTRATOR-TEARDOWN.md: Hollow, Splice,
// Echo, Glow): the letters are first drawn exactly as the style
// asks, then the effect transforms that drawing — see
// engine/title_png.dart for how each one is rendered. The
// effect is the user's OWN layer on top of everything else:
// the Title Style presets (models/title_style_preset.dart)
// deliberately do NOT set it, so applying a recipe never takes
// an effect away and choosing an effect never restyles the
// title — the two combine freely.
enum TitleEffect {
  // The title exactly as drawn — the original behaviour, and
  // the default, so old projects render identically.
  none('None'),

  // The letters as an outline only: a stroke in the title's
  // colour, nothing inside.
  hollow('Hollow'),

  // A soft halo of the title's colour glowing behind the
  // letters.
  glow('Glow'),

  // Two fading copies of the title trailing down-right behind
  // the real one.
  echo('Echo'),

  // The title cut into three horizontal bands, the middle one
  // shifted sideways — the glitch-poster look.
  splice('Splice');

  // Enums with fields need a const constructor.
  const TitleEffect(this.label);

  // The name shown on the choice in the Text panel.
  final String label;
}

// How long the title stays on screen.
enum TitleTiming {
  // From the first frame to the last.
  wholeVideo('Whole video'),

  // Only the opening 3 seconds.
  first3s('First 3s'),

  // Only the opening 5 seconds.
  first5s('First 5s');

  // Enums with fields need a const constructor.
  const TitleTiming(this.label);

  // The name shown on the choice in the Text panel.
  final String label;
}

// How the title ARRIVES on screen: preset entrance animations in
// the After Effects sense (AFTER-EFFECTS-TEARDOWN.md top-5 #1),
// routed through the same PNG-overlay pipeline as the title itself —
// the renderer and the builder do the work, this enum only names
// the choice. The animation always plays over the title's first
// moments; the Timing choice still decides how long it then stays.
enum TitleAnimation {
  // The title is simply there from its first frame — the original
  // behaviour, and the default, so old projects render identically.
  none('None'),

  // The words appear one character at a time, as if typed: the
  // export renders one PNG per growing prefix of the text and the
  // builder steps through them (see [TitleSettings.typewriterPrefixes]
  // and [TitleSettings.typewriterStep]).
  typewriter('Typewriter'),

  // The title slides up a short distance into its place while
  // fading in, over about 0.6 seconds.
  rise('Rise'),

  // The whole title fades in from invisible over about 0.6 seconds.
  // Named plainly "Fade": a per-character wave was judged
  // disproportionate for v1, and the name must say what it does.
  fade('Fade');

  // Enums with fields need a const constructor.
  const TitleAnimation(this.label);

  // The name shown on the choice in the Text panel.
  final String label;

  // How long the Rise and Fade entrances take, in seconds: long
  // enough to read as motion, short enough never to delay the
  // title. The builder bakes this number into its fade and rise
  // expressions; the frame-proof engine tests pin the behaviour.
  static const double entranceSeconds = 0.6;
}

// The whole title of a project: the words plus their position, size,
// colour, style, effect, timing, entrance animation, letter
// spacing, capitals, bend and keyframe motion. Immutable, like
// every other model value here. An empty [text] means "no title" —
// the export then adds nothing.
class TitleSettings {
  // The words of the title ('' = no title).
  final String text;

  // Where the title sits on the frame.
  final TitlePosition position;

  // How big the title text is.
  final TitleSize size;

  // The title's colour.
  final TitleColor color;

  // A CUSTOM colour for the title — one of the user's own My
  // Brand colours (storage/brand_store.dart) — as a 32-bit ARGB
  // integer, or null when no brand colour is chosen. When set,
  // it wins over [color]: the renderer draws with
  // [effectiveArgb], so a brand colour needs no new TitleColor
  // value and the four built-ins stay exactly the four. Null —
  // the default, and what every save from before My Brand
  // existed loads — renders exactly as titles always have.
  final int? customArgb;

  // The ARGB the renderer must actually draw with: the custom
  // brand colour when one is chosen, the built-in colour's own
  // ARGB otherwise. Every painter in the title renderer reads
  // THIS, never color.argb directly, so the two can never
  // disagree about which colour is in force.
  int get effectiveArgb => customArgb ?? color.argb;

  // How the letters are styled (plain / bar / shadow).
  final TitleStyle style;

  // The whole-image effect laid over the drawn title (none /
  // hollow / glow / echo / splice) — see [TitleEffect]. The
  // Title Style presets never set this field: it is the user's
  // own layer on top of any recipe. One honest limit, said in
  // the Text panel where the choice is made: a BENT title
  // ([bend] != 0) does not draw its effect — the arc renderer
  // paints letter by letter while effects are whole-image —
  // so the effect waits, stored, until the title is straight
  // again.
  final TitleEffect effect;

  // How long the title stays on screen.
  final TitleTiming timing;

  // How the title arrives (none / typewriter / rise / fade).
  final TitleAnimation animation;

  // Extra space between the title's letters (Illustrator's
  // "tracking", ILLUSTRATOR-TEARDOWN.md IL5): in pixels, measured
  // at the renderer's reference width (see
  // [letterSpacingReferenceWidth]) — the PNG renderer scales the
  // value with the export width exactly the way it scales the
  // font size itself, so the spacing the preview chips show is
  // the spacing the export draws. 0 (the default) is the font's
  // own spacing and renders byte-identically to titles drawn
  // before this choice existed; the range runs from a slight
  // tightening (-2) to a wide poster tracking (+20).
  final double letterSpacing;

  // True when the title is DRAWN in capital letters whatever case
  // the words were typed in (the single most-used type trick in
  // short-form titles — ILLUSTRATOR-TEARDOWN.md IL5). This is a
  // RENDER choice only: [text] keeps the words exactly as typed,
  // and turning the switch off brings the typed case back.
  final bool allCaps;

  // How much the title's line of letters CURVES, as a signed
  // amount from [bendMin] to [bendMax] (Illustrator's Bend on a
  // warp envelope, ILLUSTRATOR-TEARDOWN.md IL6 — the meme/poster
  // arc every short-form editor ships): positive bends the line
  // UP like a rainbow (the middle highest, the ends dropping),
  // negative bends it DOWN like a smile (the middle lowest, the
  // ends rising). 0 — the default — is the straight line titles
  // have always been drawn on, and renders byte-identically to
  // titles drawn before this choice existed; the PNG renderer
  // owns the arc maths (engine/title_png.dart).
  final int bend;

  // The title's keyframe track (models/motion_track.dart), when
  // a named Move from the Text panel's Movement section is on:
  // the title's centre and size travel along the track across
  // its timing window, baked by the export as one PNG per sampled
  // moment. While a track is on it REPLACES [animation] — the
  // track IS the title's arrival and movement (the panel's small
  // print says so where the choice is made). Null — the default,
  // and what every save from before Moves existed loads — is no
  // movement: the title sits at [position] and arrives per
  // [animation], exactly as it always has.
  final MotionTrack? motion;

  const TitleSettings({
    this.text = '',
    this.position = TitlePosition.top,
    this.size = TitleSize.medium,
    this.color = TitleColor.white,
    this.customArgb,
    this.style = TitleStyle.plain,
    this.effect = TitleEffect.none,
    this.timing = TitleTiming.wholeVideo,
    this.animation = TitleAnimation.none,
    this.letterSpacing = 0,
    this.allCaps = false,
    this.bend = 0,
    this.motion,
  });

  // The letter-spacing range the Text panel's slider offers.
  static const double letterSpacingMin = -2;
  static const double letterSpacingMax = 20;

  // The bend range the Text panel's slider offers: -100 is the
  // full downward smile, +100 the full upward rainbow. The
  // renderer turns the amount into a total arc angle of
  // bend / 100 × 120 degrees.
  static const int bendMin = -100;
  static const int bendMax = 100;

  // The export width [letterSpacing] is measured at: a spacing of
  // 10 means 10 px between letters in a 1080-wide render, 5 px in
  // a 540-wide one — the spacing scales with the frame, like the
  // font size (which is a fraction of the export width too).
  static const int letterSpacingReferenceWidth = 1080;

  // True when there is a title to draw (any non-blank text). A title
  // of only spaces counts as no title.
  bool get hasTitle => text.trim().isNotEmpty;

  // The words as they will be DRAWN: capitalised when [allCaps]
  // is on, exactly as typed when it is off. The PNG renderer
  // draws this, never [text] directly, so every painter (plain,
  // shadow, outline — and each typewriter prefix, whose settings
  // are a copyWith of this title and so carry the same allCaps)
  // transforms the words the same way.
  String get displayText => allCaps ? text.toUpperCase() : text;

  // The typewriter's frames: the title text as a list of growing
  // prefixes — one entry per user-perceived character (grapheme
  // cluster, so an emoji or an accented letter is never split in
  // half mid-animation). The export renders one PNG per prefix and
  // the builder shows them in order, each for [typewriterStep].
  // Empty when there is no title text.
  List<String> get typewriterPrefixes {
    // The text split into its grapheme clusters.
    final clusters = text.characters.toList();
    return [
      // Prefix k shows the first k+1 characters.
      for (var k = 1; k <= clusters.length; k++) clusters.take(k).join(),
    ];
  }

  // How long each typewriter prefix stays before the next character
  // lands: about 0.09s per character (a brisk typing pace), but the
  // whole typing must finish inside the title's timing window with
  // a moment of the finished title left over — so a long title in a
  // short window types faster rather than being cut off mid-word.
  Duration get typewriterStep {
    // The character count (clusters, matching typewriterPrefixes).
    final count = text.characters.length;
    if (count == 0) return Duration.zero;
    // The seconds the typing may take inside each timing window.
    final window = switch (timing) {
      TitleTiming.wholeVideo => 2.7,
      TitleTiming.first3s => 2.7,
      TitleTiming.first5s => 4.5,
    };
    // The per-character step in seconds: the window share, capped
    // at the natural typing pace.
    final stepSeconds = window / count;
    final capped = stepSeconds < 0.09 ? stepSeconds : 0.09;
    return Duration(
      microseconds: (capped * Duration.microsecondsPerSecond).round(),
    );
  }

  // This title as a plain JSON map for the project auto-save: the
  // words plus every choice by enum name.
  Map<String, dynamic> toJson() {
    return {
      'text': text,
      'position': position.name,
      'size': size.name,
      'color': color.name,
      // The custom brand colour's ARGB, or null when none is
      // chosen — the key stays either way (the motion key's
      // habit), so the save's shape never changes.
      'customArgb': customArgb,
      'style': style.name,
      'effect': effect.name,
      'timing': timing.name,
      'animation': animation.name,
      'letterSpacing': letterSpacing,
      'allCaps': allCaps,
      'bend': bend,
      // The motion track's own map, or null when no Move is on —
      // the key stays either way (the project map's habit), so
      // the save's shape never changes.
      'motion': motion?.toJson(),
    };
  }

  // Rebuilds a title from its toJson map. Throws on a missing or
  // wrongly-typed field (the project store treats that as an
  // unreadable save); unknown enum names fall back to the defaults,
  // the same damaged-value habit as the defaults store.
  factory TitleSettings.fromJson(Map<String, dynamic> json) {
    // Matches one choice by its enum name, keeping [fallback] when
    // the saved name matches nothing.
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) {
      for (final value in values) {
        if (value.name == name) return value;
      }
      return fallback;
    }

    return TitleSettings(
      text: json['text'] as String,
      position:
          pick(TitlePosition.values, json['position'], TitlePosition.top),
      size: pick(TitleSize.values, json['size'], TitleSize.medium),
      color: pick(TitleColor.values, json['color'], TitleColor.white),
      // The custom colour key is read leniently: a save from
      // before My Brand existed carries no key and loads with
      // no custom colour — the built-in colour it was saved
      // under. A non-number reads as none the same way.
      customArgb: (json['customArgb'] as num?)?.toInt(),
      style: pick(TitleStyle.values, json['style'], TitleStyle.plain),
      // The effect key is read leniently the same way: a save
      // from before the Effects shelf existed carries no key
      // and loads with no effect — the rendering it was saved
      // under.
      effect: pick(TitleEffect.values, json['effect'], TitleEffect.none),
      timing:
          pick(TitleTiming.values, json['timing'], TitleTiming.wholeVideo),
      // A save from before the Animation choice existed has no
      // 'animation' key: pick() falls back to none, so the old
      // project loads with the original behaviour.
      animation:
          pick(TitleAnimation.values, json['animation'], TitleAnimation.none),
      // The letter spacing and capitals keys are read leniently
      // the same way: saves written before they existed carry
      // neither, and load with the font's own spacing and the
      // typed case — the rendering they were saved under.
      letterSpacing: (json['letterSpacing'] as num?)?.toDouble() ?? 0,
      allCaps: json['allCaps'] as bool? ?? false,
      // The bend key is read leniently the same way, and pinned
      // to its range: a save from before the Bend slider existed
      // carries no key and loads straight (0), and a hand-mangled
      // value can never push the renderer outside the arc the
      // slider itself can ask for.
      bend: TitleSettings.clampBend((json['bend'] as num?)?.toInt() ?? 0),
      // The motion key is read leniently the same way: a save
      // from before Moves existed carries no track (or a null
      // one) and loads still, exactly as it was saved.
      motion: json['motion'] is Map
          ? MotionTrack.fromJson(
              (json['motion'] as Map).cast<String, dynamic>(),
            )
          : null,
    );
  }

  // Pins a bend amount to the slider's range ([bendMin] to
  // [bendMax]) — the one place the pinning rule lives, so the
  // JSON loader and any future writer agree on it.
  static int clampBend(int value) =>
      value < bendMin ? bendMin : (value > bendMax ? bendMax : value);

  // Returns a copy with the given fields changed. [clearMotion]
  // is the one way to REMOVE the motion track: a plain copyWith
  // cannot express "set motion back to null", so clearing is an
  // explicit flag, the same habit as the sticker's clearBadge.
  // [clearCustomArgb] does the same job for the custom brand
  // colour: picking a built-in colour (or applying a Title Style
  // recipe, which names a built-in colour) clears it.
  TitleSettings copyWith({
    String? text,
    TitlePosition? position,
    TitleSize? size,
    TitleColor? color,
    int? customArgb,
    TitleStyle? style,
    TitleEffect? effect,
    TitleTiming? timing,
    TitleAnimation? animation,
    double? letterSpacing,
    bool? allCaps,
    int? bend,
    MotionTrack? motion,
    bool clearMotion = false,
    bool clearCustomArgb = false,
  }) {
    return TitleSettings(
      text: text ?? this.text,
      position: position ?? this.position,
      size: size ?? this.size,
      color: color ?? this.color,
      customArgb:
          clearCustomArgb ? null : (customArgb ?? this.customArgb),
      style: style ?? this.style,
      effect: effect ?? this.effect,
      timing: timing ?? this.timing,
      animation: animation ?? this.animation,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      allCaps: allCaps ?? this.allCaps,
      bend: bend ?? this.bend,
      motion: clearMotion ? null : (motion ?? this.motion),
    );
  }
}
