// captions.dart — the project's MANUAL captions: lines of text
// the user typed by hand, each with the stretch of the video it
// covers, plus the one shared look every line is drawn in.
//
// Manual captions are the honest first half of the captions
// roadmap (SPEC v1.3): the words come from the user, not from a
// speech recogniser, so they are exactly what was said — and
// they are EDITABLE in a way recognised captions still have to
// earn. The lines live on the Project value like every other
// project-wide choice, so editing them is an ordinary undoable
// edit, and at export time each line is drawn into a PNG through
// the title renderer (engine/title_png.dart) and overlaid for
// exactly its window (engine/ffmpeg_command_builder.dart). The
// same lines also write the export's .srt sidecar (see buildSrt
// below), so a caption set made here can travel to any player
// or platform that takes a subtitle file.
//
// Lines are kept SORTED by start: the settings are stored
// sorted (EditorState.setCaptions stores sorted(), and the JSON
// loader sorts too), so the panel, the export and the .srt all
// read the same order. Overlapping lines are allowed — when two
// lines cover the same moment, the one LATER in the sorted
// order is drawn LAST (on top), the render order the builder
// applies; the panel never has to refuse an overlap the user
// may well want.

import 'title_settings.dart';

// How big the caption text is drawn. The sizes ARE the title
// renderer's sizes (TitleSize's fractions of the export width),
// reached through [titleSize] — a caption and a title at the
// same named size read at the same scale, because they are
// drawn by the same renderer.
enum CaptionSize {
  // A quiet line, for captions that should not shout.
  small('Small'),

  // The everyday caption size, and the default.
  medium('Medium'),

  // Big, for emphasis (and for viewers who asked for large).
  large('Large');

  // Enums with fields need a const constructor.
  const CaptionSize(this.label);

  // The name shown on the choice in the Captions panel.
  final String label;

  // The title size this caption size draws at.
  TitleSize get titleSize => switch (this) {
        CaptionSize.small => TitleSize.small,
        CaptionSize.medium => TitleSize.medium,
        CaptionSize.large => TitleSize.large,
      };
}

// What sits behind the caption letters: the title styles' two
// readable choices, reached through [titleStyle]. A caption's
// whole job is to be READ over moving footage, so the shelf is
// the bar (the letters on a dark backing) and the plain letters
// — the title's Shadow and Outline looks are decoration a
// caption does not need.
enum CaptionBackground {
  // The letters on a semi-transparent black bar — the default,
  // readable over bright and busy footage alike.
  bar('Bar'),

  // The letters alone, nothing behind them.
  plain('Plain');

  // Enums with fields need a const constructor.
  const CaptionBackground(this.label);

  // The name shown on the choice in the Captions panel.
  final String label;

  // The title style this background draws as.
  TitleStyle get titleStyle => switch (this) {
        CaptionBackground.bar => TitleStyle.solidBar,
        CaptionBackground.plain => TitleStyle.plain,
      };
}

// The one look every caption line shares: size, background and
// colour. A caption set speaks in ONE voice — per-line styling
// is what titles are for — so the style lives on the settings,
// not on the lines. Immutable, like every other model value.
class CaptionStyle {
  // How big the lines are drawn.
  final CaptionSize size;

  // What sits behind the letters (bar / plain).
  final CaptionBackground background;

  // The letters' colour — the title's colour set, shared.
  final TitleColor color;

  const CaptionStyle({
    this.size = CaptionSize.medium,
    this.background = CaptionBackground.bar,
    this.color = TitleColor.white,
  });

  // This style as a plain JSON map for the project auto-save:
  // every choice by enum name.
  Map<String, dynamic> toJson() {
    return {
      'size': size.name,
      'background': background.name,
      'color': color.name,
    };
  }

  // Rebuilds a style from its toJson map. Lenient, in the house
  // style: an unknown (or missing) name falls back to the
  // default for that choice, so a save from before a choice
  // existed loads with the look it was saved under.
  factory CaptionStyle.fromJson(Map<String, dynamic> json) {
    // Matches one choice by its enum name, keeping [fallback]
    // when the saved name matches nothing.
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) {
      for (final value in values) {
        if (value.name == name) return value;
      }
      return fallback;
    }

    return CaptionStyle(
      size: pick(CaptionSize.values, json['size'], CaptionSize.medium),
      background: pick(
        CaptionBackground.values,
        json['background'],
        CaptionBackground.bar,
      ),
      color: pick(TitleColor.values, json['color'], TitleColor.white),
    );
  }

  // Returns a copy with the given fields changed.
  CaptionStyle copyWith({
    CaptionSize? size,
    CaptionBackground? background,
    TitleColor? color,
  }) {
    return CaptionStyle(
      size: size ?? this.size,
      background: background ?? this.background,
      color: color ?? this.color,
    );
  }

  // Two styles are equal when every choice matches (the overlay
  // settings' equality habit — plain values compare by value).
  @override
  bool operator ==(Object other) =>
      other is CaptionStyle &&
      other.size == size &&
      other.background == background &&
      other.color == color;

  @override
  int get hashCode => Object.hash(size, background, color);
}

// One caption line: the words, and the stretch of the video
// they cover, in seconds from the start of the project's
// timeline. Immutable, like every other model value.
class CaptionLine {
  // When the line appears, in seconds from the video's start.
  final double startSeconds;

  // When the line leaves, in seconds from the video's start.
  final double endSeconds;

  // The words of the line. Blank text is allowed in the list
  // (a line being typed); the export and the .srt skip blank
  // lines rather than drawing empty captions.
  final String text;

  const CaptionLine({
    required this.startSeconds,
    required this.endSeconds,
    required this.text,
  });

  // The shortest stay a line may have: a shorter caption would
  // be a blink, not something anyone could read (the overlay's
  // durationMin habit).
  static const double durationMin = 0.1;

  // How long the line stays, in seconds.
  double get durationSeconds => endSeconds - startSeconds;

  // True when the line has words to draw (any non-blank text).
  bool get hasText => text.trim().isNotEmpty;

  // This line pinned to the sane range: no negative or NaN
  // start, and an end at least [durationMin] past the start —
  // the one place the pinning rule lives, so the JSON loader
  // and the state setter agree on it (the overlay settings'
  // clamped() habit).
  CaptionLine clamped() {
    // The start, pinned: NaN and negatives read as the start
    // of the video.
    final start =
        (startSeconds.isNaN || startSeconds < 0) ? 0.0 : startSeconds;
    // The end, pinned: NaN, or anything not a readable stay
    // past the start, becomes the shortest stay past it.
    var end = endSeconds;
    if (end.isNaN || end < start + durationMin) end = start + durationMin;
    return CaptionLine(startSeconds: start, endSeconds: end, text: text);
  }

  // This line as a plain JSON map for the project auto-save.
  Map<String, dynamic> toJson() {
    return {
      'start': startSeconds,
      'end': endSeconds,
      'text': text,
    };
  }

  // Rebuilds a line from its toJson map. Lenient, in the house
  // style: missing numbers read as 0, missing words as blank,
  // and the result is pinned by clamped() — a hand-mangled save
  // can never store a window the export would have to guess at.
  factory CaptionLine.fromJson(Map<String, dynamic> json) {
    return CaptionLine(
      startSeconds: (json['start'] as num?)?.toDouble() ?? 0,
      endSeconds: (json['end'] as num?)?.toDouble() ?? 0,
      text: json['text'] as String? ?? '',
    ).clamped();
  }

  // Returns a copy with the given fields changed.
  CaptionLine copyWith({
    double? startSeconds,
    double? endSeconds,
    String? text,
  }) {
    return CaptionLine(
      startSeconds: startSeconds ?? this.startSeconds,
      endSeconds: endSeconds ?? this.endSeconds,
      text: text ?? this.text,
    );
  }

  // Two lines are equal when their window and words match.
  @override
  bool operator ==(Object other) =>
      other is CaptionLine &&
      other.startSeconds == startSeconds &&
      other.endSeconds == endSeconds &&
      other.text == text;

  @override
  int get hashCode => Object.hash(startSeconds, endSeconds, text);
}

// The project's whole caption set: the on/off switch, the lines
// (kept sorted by start — see the file's header note), and the
// one style every line shares. Disabled — the default, and what
// every save from before captions existed loads — the export's
// arguments are byte-identical to what they have always been.
class CaptionSettings {
  // True when captions show on this project's export. False —
  // the default — is "no captions", whatever else is stored.
  final bool enabled;

  // The caption lines, sorted by start (the class's invariant:
  // every write path sorts — see sorted()).
  final List<CaptionLine> lines;

  // The look every line is drawn in.
  final CaptionStyle style;

  const CaptionSettings({
    this.enabled = false,
    this.lines = const [],
    this.style = const CaptionStyle(),
  });

  // True when the export should carry captions: switched on
  // AND at least one line has words (a set of blank lines draws
  // nothing, exactly like a set with the switch off).
  bool get hasCaptions =>
      enabled && lines.any((line) => line.hasText);

  // These settings with their lines sorted by start (a stable
  // sort: lines sharing a start keep their stored order, so an
  // overlap's draw order — later in the list draws on top —
  // survives the sort). The one place the ordering rule lives:
  // EditorState.setCaptions stores this, and the JSON loader
  // returns it, so stored lines are always sorted.
  CaptionSettings sorted() {
    // The lines with their stored positions, sorted by start
    // then position (Dart's List.sort is not stable, so the
    // position rides along as the tiebreak).
    final indexed = [
      for (var i = 0; i < lines.length; i++) (i, lines[i]),
    ]..sort((a, b) {
        // By start first…
        final byStart = a.$2.startSeconds.compareTo(b.$2.startSeconds);
        // …then by stored position, keeping equals in order.
        return byStart != 0 ? byStart : a.$1.compareTo(b.$1);
      });
    return CaptionSettings(
      enabled: enabled,
      lines: [for (final entry in indexed) entry.$2],
      style: style,
    );
  }

  // The lines the export and the .srt actually use for a video
  // [totalSeconds] long: the worded lines, in order, with their
  // windows pinned to the video — an end past the video's own
  // end is pulled back to it, and a line starting at or past
  // the end is dropped (it would cover no frame at all). The
  // command builder applies the same pinning to the overlays it
  // is handed, so the drawn captions and this list can never
  // disagree about a window.
  List<CaptionLine> linesForDuration(double totalSeconds) {
    return [
      for (final line in lines)
        if (line.hasText && line.startSeconds < totalSeconds)
          line.copyWith(
            endSeconds: line.endSeconds > totalSeconds
                ? totalSeconds
                : line.endSeconds,
          ),
    ];
  }

  // These settings as a plain JSON map for the project
  // auto-save: the switch, the lines in order, the style.
  Map<String, dynamic> toJson() {
    return {
      'enabled': enabled,
      'lines': [for (final line in lines) line.toJson()],
      'style': style.toJson(),
    };
  }

  // Rebuilds a caption set from its toJson map. Lenient, in the
  // house style: a missing switch reads as off, a missing (or
  // wrongly-shaped) line list as no lines, a missing style as
  // the default style — and the lines come back sorted, the
  // class's invariant. A save from before captions existed is
  // never even passed here (the project reads its 'captions'
  // key leniently).
  factory CaptionSettings.fromJson(Map<String, dynamic> json) {
    return CaptionSettings(
      enabled: json['enabled'] as bool? ?? false,
      lines: json['lines'] is List
          ? [
              for (final raw in json['lines'] as List<dynamic>)
                if (raw is Map)
                  CaptionLine.fromJson(raw.cast<String, dynamic>()),
            ]
          : const [],
      style: json['style'] is Map
          ? CaptionStyle.fromJson(
              (json['style'] as Map).cast<String, dynamic>(),
            )
          : const CaptionStyle(),
    ).sorted();
  }

  // Returns a copy with the given fields changed.
  CaptionSettings copyWith({
    bool? enabled,
    List<CaptionLine>? lines,
    CaptionStyle? style,
  }) {
    return CaptionSettings(
      enabled: enabled ?? this.enabled,
      lines: lines ?? this.lines,
      style: style ?? this.style,
    );
  }

  // Two caption sets are equal when the switch, the style and
  // every line match (line lists compare element by element —
  // List's own == is identity, so the lines are walked).
  @override
  bool operator ==(Object other) {
    if (other is! CaptionSettings) return false;
    if (other.enabled != enabled || other.style != style) return false;
    if (other.lines.length != lines.length) return false;
    for (var i = 0; i < lines.length; i++) {
      if (other.lines[i] != lines[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(enabled, style, Object.hashAll(lines));
}

// One moment as an .srt timestamp: "HH:MM:SS,mmm". The whole
// value is rounded to the nearest millisecond FIRST and only
// then split into hours/minutes/seconds, so a moment a hair
// under a boundary (59.9996s) rolls over cleanly to the next
// second (00:01:00,000) instead of printing a 1000th
// millisecond that does not exist. Hours are padded to two
// digits and simply grow past them (a 100-hour video prints
// three) — the .srt readers accept both.
String srtTimestamp(double seconds) {
  // The moment in whole milliseconds, rounded once (see above).
  var millis = (seconds * 1000).round();
  // A negative moment (never stored — the model pins starts at
  // 0 — but a hand-passed one) reads as the video's start.
  if (millis < 0) millis = 0;
  // The fields, largest first.
  final hours = millis ~/ 3600000;
  final minutes = (millis % 3600000) ~/ 60000;
  final secs = (millis % 60000) ~/ 1000;
  final ms = millis % 1000;
  // Two-digit padding for the clock fields, three for the
  // milliseconds (the format's exact shape).
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(hours)}:${two(minutes)}:${two(secs)},'
      '${ms.toString().padLeft(3, '0')}';
}

// The whole caption set as an .srt document (SubRip — the
// subtitle file every player and platform reads): one numbered
// block per line, "start --> end" in srtTimestamp's shape, then
// the words; blocks separated by a blank line, and the document
// ends with a newline. [lines] are written in the order given
// (the settings keep theirs sorted — see linesForDuration,
// whose output is what the export passes here), and blank lines
// are skipped WITHOUT consuming a number, so the numbering is
// the file's own count, as the format expects.
String buildSrt(List<CaptionLine> lines) {
  // The document, block by block.
  final out = StringBuffer();
  // The block number the next written line takes.
  var number = 0;
  for (final line in lines) {
    // Blank lines write no block (and take no number).
    if (!line.hasText) continue;
    number++;
    out
      ..writeln(number)
      ..writeln(
        '${srtTimestamp(line.startSeconds)} --> '
        '${srtTimestamp(line.endSeconds)}',
      )
      ..writeln(line.text.trim())
      // The blank line that separates this block from the next
      // (and ends the document after the last block).
      ..writeln();
  }
  return out.toString();
}
