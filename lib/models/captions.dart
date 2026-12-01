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
//
// Wave 68 adds AUTO captions on top of this same model: the
// phone's own speech listener (engine/caption_recognizer.dart)
// hears the selected clip and writes its cues in as ordinary
// CaptionLines — the same lines the panel edits and the .srt
// carries — each carrying the per-word timings it was heard
// with (CaptionWord), so the Clipper caption look (CaptionLook)
// can light the word being spoken in the accent yellow, in the
// preview and in the export alike. A line typed by hand simply
// has no word timings, and draws whole, exactly as it always
// has.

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

// Which caption LOOK the lines are drawn in (wave 68). The
// standard look is the one captions have always had — the
// size / background / colour choices below, drawn through the
// title renderer. The Clipper look is the GTA6 Clipper caption
// style: Montserrat Black capitals, white with a black outline,
// and the word being spoken lit in the accent yellow — it owns
// its whole appearance (like TitleStyle.clipper does for
// titles), so under it the background and colour choices below
// sleep, and only the size still speaks.
enum CaptionLook {
  // The captions' own look: the size, background and colour
  // choices below.
  standard('Standard'),

  // The GTA6 Clipper caption look (see above).
  clipper('Clipper');

  // Enums with fields need a const constructor.
  const CaptionLook(this.label);

  // The name shown on the choice in the Captions panel.
  final String label;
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

  // Which LOOK draws the lines (wave 68): the standard look
  // reads the choices above; the Clipper look owns its
  // appearance and reads only the size.
  final CaptionLook look;

  const CaptionStyle({
    this.size = CaptionSize.medium,
    this.background = CaptionBackground.bar,
    this.color = TitleColor.white,
    this.look = CaptionLook.standard,
  });

  // This style as a plain JSON map for the project auto-save:
  // every choice by enum name.
  Map<String, dynamic> toJson() {
    return {
      'size': size.name,
      'background': background.name,
      'color': color.name,
      'look': look.name,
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
      // A save from before the look existed has no 'look' key:
      // it loads as the standard look it was saved under.
      look: pick(CaptionLook.values, json['look'], CaptionLook.standard),
    );
  }

  // Returns a copy with the given fields changed.
  CaptionStyle copyWith({
    CaptionSize? size,
    CaptionBackground? background,
    TitleColor? color,
    CaptionLook? look,
  }) {
    return CaptionStyle(
      size: size ?? this.size,
      background: background ?? this.background,
      color: color ?? this.color,
      look: look ?? this.look,
    );
  }

  // Two styles are equal when every choice matches (the overlay
  // settings' equality habit — plain values compare by value).
  @override
  bool operator ==(Object other) =>
      other is CaptionStyle &&
      other.size == size &&
      other.background == background &&
      other.color == color &&
      other.look == look;

  @override
  int get hashCode => Object.hash(size, background, color, look);
}

// One WORD of a caption line, with the stretch of the video it
// is spoken over (wave 68): the timings an auto caption was
// heard with, kept so the Clipper look can light the word being
// spoken. Times are seconds from the start of the project's
// timeline, the line's own measure. Immutable, like every other
// model value.
class CaptionWord {
  // The word as heard (one token of the line's text).
  final String text;

  // When the word starts being spoken.
  final double startSeconds;

  // When the word stops being spoken.
  final double endSeconds;

  const CaptionWord({
    required this.text,
    required this.startSeconds,
    required this.endSeconds,
  });

  // This word pinned to the sane range: no negative or NaN
  // start, and an end at least a hair past the start — a
  // word's stay may be far shorter than a line's shortest
  // (CaptionLine.durationMin is a READING rule for whole
  // lines, not a speaking rule), so the pin is a hundredth
  // of a second, just enough to keep the window real.
  CaptionWord clamped() {
    // The start, pinned like a line's (see CaptionLine).
    final start =
        (startSeconds.isNaN || startSeconds < 0) ? 0.0 : startSeconds;
    // The end, pinned a hair past the start at minimum.
    var end = endSeconds;
    if (end.isNaN || end < start + 0.01) end = start + 0.01;
    return CaptionWord(text: text, startSeconds: start, endSeconds: end);
  }

  // This word as a plain JSON map for the project auto-save.
  Map<String, dynamic> toJson() {
    return {
      'text': text,
      'start': startSeconds,
      'end': endSeconds,
    };
  }

  // Rebuilds a word from its toJson map. Lenient, in the house
  // style: missing numbers read as 0, a missing word as blank,
  // and the result is pinned by clamped().
  factory CaptionWord.fromJson(Map<String, dynamic> json) {
    return CaptionWord(
      text: json['text'] as String? ?? '',
      startSeconds: (json['start'] as num?)?.toDouble() ?? 0,
      endSeconds: (json['end'] as num?)?.toDouble() ?? 0,
    ).clamped();
  }

  // Two words are equal when their text and window match.
  @override
  bool operator ==(Object other) =>
      other is CaptionWord &&
      other.text == text &&
      other.startSeconds == startSeconds &&
      other.endSeconds == endSeconds;

  @override
  int get hashCode => Object.hash(text, startSeconds, endSeconds);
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

  // The line's words with their spoken timings (wave 68), or
  // null when the line has none — every hand-typed line, and
  // any line whose words were edited after being heard (the
  // timings described the OLD words, so the panel drops them
  // with the edit). The timings' words are the line's text
  // split in order; the Clipper look's highlight reads them
  // through captionHighlightWindows below.
  final List<CaptionWord>? words;

  const CaptionLine({
    required this.startSeconds,
    required this.endSeconds,
    required this.text,
    this.words,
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
    return CaptionLine(
      startSeconds: start,
      endSeconds: end,
      text: text,
      // The word timings ride through, each pinned by its own
      // rule (see CaptionWord.clamped).
      words: words == null
          ? null
          : [for (final word in words!) word.clamped()],
    );
  }

  // This line as a plain JSON map for the project auto-save.
  // The word timings ride along ONLY when the line has them —
  // a hand-typed line's map is byte-identical to what it has
  // always been.
  Map<String, dynamic> toJson() {
    return {
      'start': startSeconds,
      'end': endSeconds,
      'text': text,
      if (words != null)
        'words': [for (final word in words!) word.toJson()],
    };
  }

  // Rebuilds a line from its toJson map. Lenient, in the house
  // style: missing numbers read as 0, missing words as blank,
  // and the result is pinned by clamped() — a hand-mangled save
  // can never store a window the export would have to guess at.
  // A missing (or wrongly-shaped) 'words' list reads as no
  // timings — every save from before wave 68 loads exactly as
  // it was written.
  factory CaptionLine.fromJson(Map<String, dynamic> json) {
    return CaptionLine(
      startSeconds: (json['start'] as num?)?.toDouble() ?? 0,
      endSeconds: (json['end'] as num?)?.toDouble() ?? 0,
      text: json['text'] as String? ?? '',
      words: json['words'] is List
          ? [
              for (final raw in json['words'] as List<dynamic>)
                if (raw is Map)
                  CaptionWord.fromJson(raw.cast<String, dynamic>()),
            ]
          : null,
    ).clamped();
  }

  // Returns a copy with the given fields changed. The word
  // timings ride through unchanged — they are absolute times,
  // and the one caller that moves a window under them (the
  // export's linesForDuration pin) moves only an END a hair
  // past the video's own end, which the highlight windows
  // clamp against anyway (see captionHighlightWindows). The
  // line EDITOR is the one place timings are shifted or
  // dropped, and it does so explicitly, by building the line
  // it means (see _editCaptionLine in home_screen.dart).
  CaptionLine copyWith({
    double? startSeconds,
    double? endSeconds,
    String? text,
  }) {
    return CaptionLine(
      startSeconds: startSeconds ?? this.startSeconds,
      endSeconds: endSeconds ?? this.endSeconds,
      text: text ?? this.text,
      words: words,
    );
  }

  // Two lines are equal when their window, words and word
  // timings match (the timings compare element by element —
  // List's own == is identity, so they are walked; two lines
  // both without timings are equal on the rest).
  @override
  bool operator ==(Object other) {
    if (other is! CaptionLine) return false;
    if (other.startSeconds != startSeconds ||
        other.endSeconds != endSeconds ||
        other.text != text) {
      return false;
    }
    // The timings: both absent, or the same words in order.
    final mine = words;
    final theirs = other.words;
    if (mine == null || theirs == null) return mine == theirs;
    if (mine.length != theirs.length) return false;
    for (var i = 0; i < mine.length; i++) {
      if (mine[i] != theirs[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        startSeconds,
        endSeconds,
        text,
        words == null ? null : Object.hashAll(words!),
      );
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

// The stretch of the video each of [line]'s timed words is
// LIT for, in the Clipper look (wave 68): one (start, end) per
// word, in the words' order, together covering the line's
// whole window with no gaps — a word's light lasts until the
// next word starts, the first word's light reaches back to
// the line's start, and the last word's runs to the line's
// end, so the caption never blinks out between words while
// its line stands. A line without timings has no windows
// (the empty list): it draws whole and unlit, as it always
// has. The preview and the export both read THIS function,
// so the word lit on the phone is the word lit in the render.
List<(double, double)> captionHighlightWindows(CaptionLine line) {
  // The line's timed words (none — the honest empty answer).
  final words = line.words;
  if (words == null || words.isEmpty) return const [];
  // One window per word, by the rule above.
  return [
    for (var i = 0; i < words.length; i++)
      (
        // The start: the line's start for the first word,
        // the word's own start after that — pinned inside
        // the line's window either way.
        (i == 0 ? line.startSeconds : words[i].startSeconds)
            .clamp(line.startSeconds, line.endSeconds)
            .toDouble(),
        // The end: the next word's start, or the line's end
        // for the last word — pinned the same way, and never
        // before this window's own start (a hair past it at
        // least, so every window is a real stretch).
        _highlightEnd(line, words, i),
      ),
  ];
}

// The caption line standing at [momentSeconds] on the
// timeline (wave 68): the LAST worded line in the stored
// order whose window covers the moment — the draw order's
// own answer (a later line draws on top, so it is the one
// read). Null when no line covers the moment. The preview
// reads this to stand the line over the playing clip; the
// export never needs it (it overlays every line for its
// whole window).
CaptionLine? captionLineAt(CaptionSettings settings, double momentSeconds) {
  // The covering line, walked in stored order so a later
  // line replaces an earlier one (see above).
  CaptionLine? standing;
  for (final line in settings.lines) {
    if (line.hasText &&
        line.startSeconds <= momentSeconds &&
        momentSeconds < line.endSeconds) {
      standing = line;
    }
  }
  return standing;
}

// The index of the word of [line] lit at [momentSeconds] in
// the Clipper look (wave 68): the word whose highlight
// window (captionHighlightWindows) holds the moment, or -1
// when the line has no timings or the moment stands outside
// them. The preview and the render tests read this; the
// export reads the windows directly.
int captionActiveWordIndex(CaptionLine line, double momentSeconds) {
  // The line's highlight windows, one per timed word.
  final windows = captionHighlightWindows(line);
  for (var i = 0; i < windows.length; i++) {
    if (windows[i].$1 <= momentSeconds && momentSeconds < windows[i].$2) {
      return i;
    }
  }
  return -1;
}

// The end of word [i]'s highlight window (see
// captionHighlightWindows): the next word's start or the
// line's end, pinned inside the line and a hair past the
// window's own start.
double _highlightEnd(
  CaptionLine line,
  List<CaptionWord> words,
  int i,
) {
  // The raw end by the covering rule.
  final raw = i + 1 < words.length
      ? words[i + 1].startSeconds
      : line.endSeconds;
  // Pinned inside the line's window.
  var end = raw.clamp(line.startSeconds, line.endSeconds).toDouble();
  // The window's own start (the same pinning as the caller).
  final start = (i == 0 ? line.startSeconds : words[i].startSeconds)
      .clamp(line.startSeconds, line.endSeconds)
      .toDouble();
  // Never a backwards or empty window.
  if (end < start + 0.01) end = start + 0.01;
  return end;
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
