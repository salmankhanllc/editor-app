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
  outline('Outline');

  // Enums with fields need a const constructor.
  const TitleStyle(this.label);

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

// The whole title of a project: the words plus their position, size,
// colour, style and timing. Immutable, like every other model value
// here. An empty [text] means "no title" — the export then adds
// nothing.
class TitleSettings {
  // The words of the title ('' = no title).
  final String text;

  // Where the title sits on the frame.
  final TitlePosition position;

  // How big the title text is.
  final TitleSize size;

  // The title's colour.
  final TitleColor color;

  // How the letters are styled (plain / bar / shadow).
  final TitleStyle style;

  // How long the title stays on screen.
  final TitleTiming timing;

  const TitleSettings({
    this.text = '',
    this.position = TitlePosition.top,
    this.size = TitleSize.medium,
    this.color = TitleColor.white,
    this.style = TitleStyle.plain,
    this.timing = TitleTiming.wholeVideo,
  });

  // True when there is a title to draw (any non-blank text). A title
  // of only spaces counts as no title.
  bool get hasTitle => text.trim().isNotEmpty;

  // This title as a plain JSON map for the project auto-save: the
  // words plus every choice by enum name.
  Map<String, dynamic> toJson() {
    return {
      'text': text,
      'position': position.name,
      'size': size.name,
      'color': color.name,
      'style': style.name,
      'timing': timing.name,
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
      style: pick(TitleStyle.values, json['style'], TitleStyle.plain),
      timing:
          pick(TitleTiming.values, json['timing'], TitleTiming.wholeVideo),
    );
  }

  // Returns a copy with the given fields changed.
  TitleSettings copyWith({
    String? text,
    TitlePosition? position,
    TitleSize? size,
    TitleColor? color,
    TitleStyle? style,
    TitleTiming? timing,
  }) {
    return TitleSettings(
      text: text ?? this.text,
      position: position ?? this.position,
      size: size ?? this.size,
      color: color ?? this.color,
      style: style ?? this.style,
      timing: timing ?? this.timing,
    );
  }
}
