// placed_sticker.dart — ONE animated sticker placed on a
// project's timeline (wave 78): a short looping animation the
// app draws itself — the user's own words in an animated text
// style, or one of the built-in drawn graphics (an arrow, a
// circling highlight, a star burst, a heart, a badge, a bell)
// — composited into the export at one moment, at one place on
// the frame, for a chosen stretch.
//
// This is NOT the project's one static sticker
// (models/sticker_settings.dart): that is a single still PNG
// (an emoji, a badge pill, a photo) sitting on the whole
// video. A placed sticker is a TIMELINE citizen like a placed
// sound (models/placed_sound.dart, its closest cousin): many
// per project, each with its own start and length, each
// described — never stored as picture data. The description
// (kind + words/style/graphic + colourway) is what the
// sticker DRAWS as; the drawing itself is rendered once into
// an animated PNG (APNG) file by the sticker service
// (engine/animated_sticker_service.dart), and the placement
// keeps its OWN copy of that file inside the app's storage,
// so re-rendering the library or clearing a cache can never
// touch a project that already uses the sticker.
//
// Immutable, like every other model value here, so the undo
// history can keep old copies safely. Adding, removing or
// changing one is an ordinary undoable edit (EditorState's
// addAnimatedSticker / removeAnimatedSticker /
// updateAnimatedSticker — one undo step each).

// The result line spoken when an export left out placed
// stickers whose files are no longer on the phone: the video
// is still made — WITHOUT those stickers — and the gap is
// named in these words (the missing-part rule: never a silent
// swap, never a failed export over a missing sticker).
String animatedStickerMissingMessage(int count) => count == 1
    ? "One animated sticker's file could not be found, so the "
        'video was made without it.'
    : "$count animated stickers' files could not be found, so "
        'the video was made without them.';

// Which of the two sticker families a placement belongs to.
enum AnimatedStickerKind {
  // The user's own words, animated in a text style.
  text('Your words'),

  // One of the app's drawn graphics.
  graphic('Pictures');

  // Enums with fields need a const constructor.
  const AnimatedStickerKind(this.label);

  // The family's name in the library sheet's tabs.
  final String label;
}

// How a TEXT sticker's words move. Every style is a short
// loop: the words arrive, live a little, and fade — the loop
// repeats for as long as the placement lasts, the way an
// animated GIF sticker behaves.
enum TextStickerStyle {
  // Pops in with a spring overshoot, breathes, fades out.
  pop('Pop', 'Springs in with a bounce'),

  // Rises from below while fading in, settles, fades out.
  slideUp('Slide up', 'Rises into place'),

  // Arrives, then keeps rocking side to side.
  wiggle('Wiggle', 'Rocks side to side'),

  // Letters land one by one, like typing, then the line
  // holds before fading.
  typewriter('Typewriter', 'Types itself out'),

  // Slams down big and rotated, like a rubber stamp.
  stamp('Stamp', 'Slams down like a stamp');

  // Enums with fields need a const constructor.
  const TextStickerStyle(this.label, this.blurb);

  // The style's name on its chip.
  final String label;

  // One plain line under the chips saying what it does.
  final String blurb;
}

// The built-in drawn graphics shelf. Every entry is drawn by
// the app's own painter (engine/sticker_painter.dart) from
// shapes — no picture files, no downloads, nothing bundled
// from anyone else (the Wave 70 sound-effects principle,
// applied to pictures).
enum GraphicStickerKind {
  // A curved arrow that draws itself and keeps nudging
  // forward — "look here".
  arrow('Arrow'),

  // An ellipse that draws itself around a spot, then
  // pulses — the circling highlight.
  circle('Circle'),

  // A many-pointed star that turns slowly and pulses.
  starburst('Starburst'),

  // A heart that beats (two thumps, a rest).
  heart('Heart'),

  // A star badge shouting NEW.
  newBadge('NEW'),

  // A star badge shouting WOW.
  wowBadge('WOW'),

  // A star badge shouting LOOK.
  lookBadge('LOOK'),

  // A bell that keeps swinging, with ring waves — the
  // subscribe reminder, drawn as a shape, not a screenshot.
  bell('Bell');

  // Enums with fields need a const constructor.
  const GraphicStickerKind(this.label);

  // The graphic's name under its shelf tile.

  final String label;

  // The words a badge graphic carries ('' for the pure
  // shapes): a badge IS its word, drawn in the colourway's
  // accent over the colourway's main.
  String get badgeText => switch (this) {
        GraphicStickerKind.newBadge => 'NEW',
        GraphicStickerKind.wowBadge => 'WOW',
        GraphicStickerKind.lookBadge => 'LOOK',
        _ => '',
      };

  // True for the three word badges (they draw text).
  bool get isBadge => badgeText.isNotEmpty;
}

// A sticker colourway: the MAIN colour the drawing is made
// of, and the ACCENT that details and badge words use. The
// first entry is the app's own accent pairing (the Clipper
// yellow over near-black).
enum StickerColourway {
  // The app's accent yellow, with near-black details.
  yellow('Yellow', 0xFFFFD21F, 0xFF111111),

  // Plain white, with near-black details.
  white('White', 0xFFFFFFFF, 0xFF111111),

  // Subscribe red, with white details.
  red('Red', 0xFFE53935, 0xFFFFFFFF),

  // Bright teal, with white details.
  teal('Teal', 0xFF00BFA5, 0xFFFFFFFF),

  // Deep purple, with white details.
  purple('Purple', 0xFF8E24AA, 0xFFFFFFFF);

  // Enums with fields need a const constructor.
  const StickerColourway(this.label, this.mainArgb, this.accentArgb);

  // The colourway's name under its swatch.
  final String label;

  // The drawing's main colour, as a 32-bit ARGB integer.
  final int mainArgb;

  // The drawing's detail / badge-word colour, as ARGB.
  final int accentArgb;
}

// Where a placed sticker's centre sits on the frame, as one
// of nine named spots — the placement presets. A placement
// may instead carry a FREE centre (the user dragged it on
// the sheet's stage); the preset then only names where it
// started. The fractions keep a margin from the edges, the
// overlay family's habit (a sticker centred on a corner
// fraction would hang half off the frame).
enum StickerPositionPreset {
  topLeft('Top left', 0.20, 0.16),
  topCenter('Top centre', 0.50, 0.16),
  topRight('Top right', 0.80, 0.16),
  middleLeft('Middle left', 0.20, 0.50),
  center('Centre', 0.50, 0.50),
  middleRight('Middle right', 0.80, 0.50),
  bottomLeft('Bottom left', 0.20, 0.84),
  bottomCenter('Bottom centre', 0.50, 0.84),
  bottomRight('Bottom right', 0.80, 0.84);

  // Enums with fields need a const constructor.
  const StickerPositionPreset(this.label, this.centerX, this.centerY);

  // The spot's name on its chip.
  final String label;

  // The centre's place across the frame (0 = left edge,
  // 1 = right edge).
  final double centerX;

  // The centre's place down the frame (0 = top, 1 = bottom).
  final double centerY;
}

// What a sticker DRAWS as: the family, the words or graphic,
// the style, the colourway. The render service turns exactly
// this into the animated file, and [cacheKey] names that
// file — two placements (or two projects) whose specs match
// share one render, the sound library's render-once rule.
class AnimatedStickerSpec {
  // The family: the user's words, or a drawn graphic.
  final AnimatedStickerKind kind;

  // The user's words (text family; '' for a graphic). Drawn
  // in capitals in the app's Anton display face, like its
  // titles — see engine/sticker_painter.dart.
  final String text;

  // The text animation (text family; pop for a graphic,
  // where it is never read).
  final TextStickerStyle style;

  // The drawn graphic (graphic family; arrow for a text
  // sticker, where it is never read).
  final GraphicStickerKind graphic;

  // The colours the drawing is made of.
  final StickerColourway colourway;

  const AnimatedStickerSpec({
    required this.kind,
    this.text = '',
    this.style = TextStickerStyle.pop,
    this.graphic = GraphicStickerKind.arrow,
    this.colourway = StickerColourway.yellow,
  });

  // A text sticker spec for [words] in [style].
  factory AnimatedStickerSpec.textOf(
    String words,
    TextStickerStyle style,
    StickerColourway colourway,
  ) =>
      AnimatedStickerSpec(
        kind: AnimatedStickerKind.text,
        text: words,
        style: style,
        colourway: colourway,
      );

  // A graphic sticker spec for [graphic].
  factory AnimatedStickerSpec.graphicOf(
    GraphicStickerKind graphic,
    StickerColourway colourway,
  ) =>
      AnimatedStickerSpec(
        kind: AnimatedStickerKind.graphic,
        graphic: graphic,
        colourway: colourway,
      );

  // The name the placed list and the outcome lines speak:
  // the words themselves for a text sticker (quoted), the
  // graphic's name for a drawn one.
  String get displayName {
    if (kind == AnimatedStickerKind.graphic) return graphic.label;
    // The words, trimmed, in quotes — the user's own text is
    // the sticker's name.
    final words = text.trim();
    return words.isEmpty ? 'Words' : '"$words"';
  }

  // The render cache's name for this spec: the family, the
  // style or graphic, the colourway and the words (pinned to
  // file-safe characters, length-capped), so one look = one
  // file, forever. Two specs that differ only in case or
  // spacing of the words share a key ON PURPOSE: they draw
  // identically (the painter uppercases and trims).
  String get cacheKey {
    // The words as the painter will draw them, made
    // file-safe: lowercase, runs of non-alphanumerics as
    // single dashes, no leading/trailing dash, capped.
    var words = text
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (words.length > 32) words = words.substring(0, 32);
    return switch (kind) {
      AnimatedStickerKind.text =>
        'text_${style.name}_${colourway.name}_$words',
      AnimatedStickerKind.graphic =>
        'graphic_${graphic.name}_${colourway.name}',
    };
  }

  // Two specs are the same spec when every drawing fact
  // matches (the cache key's equality, in object form).
  @override
  bool operator ==(Object other) =>
      other is AnimatedStickerSpec &&
      other.kind == kind &&
      other.text == text &&
      other.style == style &&
      other.graphic == graphic &&
      other.colourway == colourway;

  @override
  int get hashCode => Object.hash(kind, text, style, graphic, colourway);
}

// One animated sticker placed on the timeline.
class PlacedSticker {
  // Unique id so the UI and the state can find this
  // placement even after reordering (EditorState generates
  // it).
  final String id;

  // What the sticker draws as (its words/graphic, style and
  // colours — see AnimatedStickerSpec).
  final AnimatedStickerSpec spec;

  // Full path of the placement's OWN copy of the rendered
  // animated file inside the app's files folder (see
  // engine/animated_sticker_service.dart's copyForProject):
  // the library's renders can change or be cleared without
  // ever touching a project.
  final String renderPath;

  // Where the sticker appears on the project timeline, in
  // export time: zero is the finished video's first frame.
  final Duration at;

  // How long the sticker stays on screen. Its animation
  // loop repeats to fill the whole stretch.
  final Duration duration;

  // The named spot the placement started from (and returns
  // to when the free centre is cleared).
  final StickerPositionPreset position;

  // The FREE centre's place across the frame, when the user
  // dragged the sticker on the sheet's stage (null = the
  // preset's centre rules). Kept inside 0.05–0.95 by the
  // state and the sheet, so the sticker can never be
  // dragged wholly off the frame.
  final double? freeX;

  // The FREE centre's place down the frame (see [freeX]).
  final double? freeY;

  // How wide the sticker is drawn, as a percentage of the
  // frame's width (10–60 — the sheet's slider range; the
  // state pins values into it).
  final int sizePercent;

  const PlacedSticker({
    required this.id,
    required this.spec,
    required this.renderPath,
    required this.at,
    required this.duration,
    this.position = StickerPositionPreset.center,
    this.freeX,
    this.freeY,
    this.sizePercent = PlacedSticker.defaultSizePercent,
  });

  // The size a fresh placement starts at: a third of the
  // frame's width — big enough to read, small enough to
  // leave the video visible.
  static const int defaultSizePercent = 32;

  // The size slider's ends (see [sizePercent]).
  static const int minSizePercent = 10;
  static const int maxSizePercent = 60;

  // The length a fresh placement starts at.
  static const Duration defaultDuration = Duration(seconds: 3);

  // The moment the sticker leaves the screen.
  Duration get end => at + duration;

  // The name the placed list speaks (the spec's own name).
  String get name => spec.displayName;

  // True when the user dragged this sticker off its preset.
  bool get hasFreePlace => freeX != null && freeY != null;

  // The centre the export will use, across the frame: the
  // free centre when one is stored, the preset's otherwise.
  double get centerX => hasFreePlace ? freeX! : position.centerX;

  // The centre the export will use, down the frame.
  double get centerY => hasFreePlace ? freeY! : position.centerY;

  // Returns a copy with the given fields changed.
  // [clearFreePlace] is the one way back to the preset:
  // a plain copyWith cannot express "set the free centre
  // back to null" (the sticker model's clearBadge habit).
  PlacedSticker copyWith({
    String? id,
    AnimatedStickerSpec? spec,
    String? renderPath,
    Duration? at,
    Duration? duration,
    StickerPositionPreset? position,
    double? freeX,
    double? freeY,
    int? sizePercent,
    bool clearFreePlace = false,
  }) {
    return PlacedSticker(
      id: id ?? this.id,
      spec: spec ?? this.spec,
      renderPath: renderPath ?? this.renderPath,
      at: at ?? this.at,
      duration: duration ?? this.duration,
      position: position ?? this.position,
      freeX: clearFreePlace ? null : (freeX ?? this.freeX),
      freeY: clearFreePlace ? null : (freeY ?? this.freeY),
      sizePercent: sizePercent ?? this.sizePercent,
    );
  }

  // This placement as a plain JSON map for the project
  // auto-save: durations as whole microseconds, the spec
  // flattened into the map (kind/style/graphic/colourway by
  // enum name), the free centre present only when set (its
  // absence IS "no free place" on the way back in).
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'kind': spec.kind.name,
      'text': spec.text,
      'style': spec.style.name,
      'graphic': spec.graphic.name,
      'colourway': spec.colourway.name,
      'renderPath': renderPath,
      'atUs': at.inMicroseconds,
      'durationUs': duration.inMicroseconds,
      'position': position.name,
      if (freeX != null) 'freeX': freeX,
      if (freeY != null) 'freeY': freeY,
      'sizePercent': sizePercent,
    };
  }

  // Rebuilds a placement from its toJson map. Throws when a
  // field is missing or of the wrong type — the project
  // store treats that as an unreadable save (the clips'
  // rule); the PROJECT's own reader skips a throwing entry
  // instead (see Project.fromJson), so one damaged sticker
  // never loses the whole project. Unknown enum names fall
  // back to the defaults, the saved-value habit. A negative
  // start or length is pinned to zero, and the size into
  // its range, rather than thrown (the placed sound's rule).
  factory PlacedSticker.fromJson(Map<String, dynamic> json) {
    // Matches one choice by its enum name, keeping
    // [fallback] when the saved name matches nothing.
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) {
      for (final value in values) {
        if (value.name == name) return value;
      }
      return fallback;
    }

    // The free centre, read leniently: both halves must be
    // numbers, or there is no free place.
    final freeX = json['freeX'] is num ? (json['freeX'] as num).toDouble() : null;
    final freeY = json['freeY'] is num ? (json['freeY'] as num).toDouble() : null;

    return PlacedSticker(
      id: json['id'] as String,
      spec: AnimatedStickerSpec(
        kind: pick(
          AnimatedStickerKind.values,
          json['kind'],
          AnimatedStickerKind.text,
        ),
        text: json['text'] is String ? json['text'] as String : '',
        style: pick(
          TextStickerStyle.values,
          json['style'],
          TextStickerStyle.pop,
        ),
        graphic: pick(
          GraphicStickerKind.values,
          json['graphic'],
          GraphicStickerKind.arrow,
        ),
        colourway: pick(
          StickerColourway.values,
          json['colourway'],
          StickerColourway.yellow,
        ),
      ),
      renderPath: json['renderPath'] as String,
      at: Duration(
        microseconds: (json['atUs'] as num).toInt().clamp(0, 1 << 62).toInt(),
      ),
      duration: Duration(
        microseconds:
            (json['durationUs'] as num).toInt().clamp(0, 1 << 62).toInt(),
      ),
      position: pick(
        StickerPositionPreset.values,
        json['position'],
        StickerPositionPreset.center,
      ),
      freeX: (freeX != null && freeY != null) ? freeX : null,
      freeY: (freeX != null && freeY != null) ? freeY : null,
      sizePercent: (json['sizePercent'] as num)
          .toInt()
          .clamp(minSizePercent, maxSizePercent)
          .toInt(),
    );
  }

  // Two placements are the same placement when every fact
  // matches (keeps test comparisons and list handling
  // honest).
  @override
  bool operator ==(Object other) =>
      other is PlacedSticker &&
      other.id == id &&
      other.spec == spec &&
      other.renderPath == renderPath &&
      other.at == at &&
      other.duration == duration &&
      other.position == position &&
      other.freeX == freeX &&
      other.freeY == freeY &&
      other.sizePercent == sizePercent;

  @override
  int get hashCode => Object.hash(
        id,
        spec,
        renderPath,
        at,
        duration,
        position,
        freeX,
        freeY,
        sizePercent,
      );
}
