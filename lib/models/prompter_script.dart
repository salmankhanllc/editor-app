// prompter_script.dart — one saved Teleprompter script and
// the reading settings the Teleprompter screen keeps
// (wave 72).
//
// A script is the words a user reads aloud while the camera
// records them: a name, the text itself, and when it was
// last touched (the shelf lists newest-touched first, and
// the record screen reopens the last-used script). Scripts
// are the user's own writing, so the model is deliberately
// plain: no project link, no formatting — the prompter
// reads plain text the way a paper script reads.
//
// The reading settings (scroll speed, text size, the last
// script opened) ride in the same file: they are facts
// ABOUT reading scripts, they are saved beside the shelf
// by the scripts store, and keeping them together keeps
// the store's two keys in one model's care.

import 'dart:math' as math;

// One Teleprompter script: a name, its text, and when it
// was last saved or opened. Immutable — an edit builds a
// copy (copyWith) and the store saves the copy.
class PrompterScript {
  // The script's own id, minted when the script is first
  // saved (the store mints it — see PrompterScriptsStore)
  // and stable for the script's whole life, so an edit
  // finds its shelf entry again.
  final String id;

  // The name the shelf and the record screen show. The
  // editor suggests one from the text's first line when
  // the user has not typed their own.
  final String name;

  // The words themselves, exactly as written (line breaks
  // kept — the prompter honours them as line breaks).
  final String text;

  // When this script was last saved or opened, in
  // milliseconds since the epoch. The shelf sorts by it,
  // newest first, so the script in use stands at the top.
  final int updatedAtMs;

  const PrompterScript({
    required this.id,
    required this.name,
    required this.text,
    required this.updatedAtMs,
  });

  // How many words the script holds: runs of whitespace
  // split the words, and an empty (or all-whitespace)
  // script honestly holds none. The editor shows this
  // beside the reading-time estimate.
  int get wordCount {
    // Trim first so edge whitespace mints no empty words.
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed.split(RegExp(r'\s+')).length;
  }

  // The script's first spoken line: the first line that
  // holds any words, trimmed. The shelf's preview line
  // and the editor's suggested name both read this. An
  // empty script answers an empty string.
  String get firstLine {
    for (final line in text.split('\n')) {
      // The first line with words on it wins.
      if (line.trim().isNotEmpty) return line.trim();
    }
    return '';
  }

  // A copy of this script with the given parts replaced —
  // an edit in the editor, or a fresh updatedAtMs when the
  // script is opened for recording.
  PrompterScript copyWith({String? name, String? text, int? updatedAtMs}) {
    return PrompterScript(
      id: id,
      name: name ?? this.name,
      text: text ?? this.text,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  // This script as a plain JSON map for the store's save.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'text': text,
      'updatedAtMs': updatedAtMs,
    };
  }

  // Rebuilds one script from its stored map, the lenient
  // way every reader of a save in this app works: anything
  // the wrong shape (not a map, a missing id, a blank
  // name, no text at all) answers null — the shelf skips
  // that entry instead of failing the whole list. Never
  // throws (SavedSetup.tryParse, mirrored).
  static PrompterScript? tryParse(Object? value) {
    try {
      // The entry must be a map at all.
      if (value is! Map) return null;
      // The id must be a non-blank string: without it the
      // entry can never be edited or deleted again.
      final id = value['id'];
      if (id is! String || id.trim().isEmpty) return null;
      // The name must be a non-blank string.
      final name = value['name'];
      if (name is! String || name.trim().isEmpty) return null;
      // The text must be a string (an EMPTY script is a
      // shape the editor never saves, but a stored empty
      // text is damage, not a crash: refuse the entry).
      final text = value['text'];
      if (text is! String || text.trim().isEmpty) return null;
      // The stamp rides along when sound; a missing or
      // wrong-shaped one reads as the epoch (the script
      // sorts last) rather than refusing the script.
      final stamp = value['updatedAtMs'];
      return PrompterScript(
        id: id,
        name: name,
        text: text,
        updatedAtMs: stamp is int ? stamp : 0,
      );
    } catch (_) {
      // Any surprise at all: the entry is skipped.
      return null;
    }
  }

  // Two scripts are equal when every field matches (the
  // store's tests lean on this).
  @override
  bool operator ==(Object other) =>
      other is PrompterScript &&
      other.id == id &&
      other.name == name &&
      other.text == text &&
      other.updatedAtMs == updatedAtMs;

  @override
  int get hashCode => Object.hash(id, name, text, updatedAtMs);
}

// The Teleprompter's reading settings: how fast the words
// scroll, how big they stand, and which script was open
// last. Saved by the scripts store under its own key, so
// the record screen reopens exactly as the user left it —
// across app restarts, not just across visits.
class PrompterSettings {
  // The scroll speed as a factor on the model's base
  // reading pace: 1.0 is a comfortable speaking pace,
  // 0.5 half of it, 2.0 double. The record screen steps
  // it in quarter steps between the two bounds.
  final double speedFactor;

  // The script text's size on the record screen, in
  // logical pixels. The screen steps it between the two
  // bounds; the scroll pace scales with it (bigger words
  // travel further per line — see PrompterScrollModel).
  final double fontSize;

  // The id of the script the user last opened (edited or
  // recorded), or null when none has been opened yet.
  // The library stands that script at the top (the
  // store's newest-first order already does) and the
  // record door preselects it.
  final String? lastScriptId;

  const PrompterSettings({
    this.speedFactor = defaultSpeedFactor,
    this.fontSize = defaultFontSize,
    this.lastScriptId,
  });

  // The speed a first-time user gets: the base pace.
  static const double defaultSpeedFactor = 1.0;

  // The slowest the screen offers: half pace.
  static const double minSpeedFactor = 0.5;

  // The fastest the screen offers: double pace.
  static const double maxSpeedFactor = 2.0;

  // The step the speed buttons move in.
  static const double speedStep = 0.25;

  // The text size a first-time user gets.
  static const double defaultFontSize = 26.0;

  // The smallest text the screen offers.
  static const double minFontSize = 18.0;

  // The biggest text the screen offers.
  static const double maxFontSize = 40.0;

  // The step the size buttons move in.
  static const double fontSizeStep = 2.0;

  // A speed factor held inside its bounds (a stored or
  // stepped value can never push the scroll somewhere
  // unreadable).
  static double clampSpeed(double value) =>
      math.min(maxSpeedFactor, math.max(minSpeedFactor, value));

  // A font size held inside its bounds.
  static double clampFontSize(double value) =>
      math.min(maxFontSize, math.max(minFontSize, value));

  // A copy with the given parts replaced, the numeric
  // parts clamped on the way in — every write of a
  // setting goes through here, so a stored settings can
  // never hold an out-of-bounds value.
  PrompterSettings copyWith({
    double? speedFactor,
    double? fontSize,
    String? lastScriptId,
    bool clearLastScriptId = false,
  }) {
    return PrompterSettings(
      speedFactor: clampSpeed(speedFactor ?? this.speedFactor),
      fontSize: clampFontSize(fontSize ?? this.fontSize),
      lastScriptId:
          clearLastScriptId ? null : (lastScriptId ?? this.lastScriptId),
    );
  }

  // These settings as a plain JSON map for the store.
  Map<String, dynamic> toJson() {
    return {
      'speedFactor': speedFactor,
      'fontSize': fontSize,
      'lastScriptId': lastScriptId,
    };
  }

  // Rebuilds the settings from their stored map, the
  // lenient way: a missing map, or fields of the wrong
  // shape, answer the DEFAULTS for those fields — the
  // settings are a convenience, never a thing whose
  // damage can lock the user out of the prompter. Never
  // throws.
  static PrompterSettings fromJson(Object? value) {
    // Not a map at all: the plain defaults.
    if (value is! Map) return const PrompterSettings();
    // Each field read in its own shape, defaulted apart.
    final speed = value['speedFactor'];
    final size = value['fontSize'];
    final last = value['lastScriptId'];
    return PrompterSettings(
      speedFactor:
          clampSpeed(speed is num ? speed.toDouble() : defaultSpeedFactor),
      fontSize:
          clampFontSize(size is num ? size.toDouble() : defaultFontSize),
      lastScriptId: last is String && last.isNotEmpty ? last : null,
    );
  }

  // Two settings are equal when every field matches.
  @override
  bool operator ==(Object other) =>
      other is PrompterSettings &&
      other.speedFactor == speedFactor &&
      other.fontSize == fontSize &&
      other.lastScriptId == lastScriptId;

  @override
  int get hashCode => Object.hash(speedFactor, fontSize, lastScriptId);
}
