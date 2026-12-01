// export_name.dart — the pure naming rules every Gallery save
// in this app shares (v2.2.0 wave 69): how a file name a user
// typed is cleaned into one the phone's Gallery and a Windows
// folder both accept, and how a name that is already taken in
// its album gains a " 2", " 3", … suffix instead of silently
// overwriting the file that is already there.
//
// Pure on purpose: no platform channel, no file system — the
// caller supplies the "does this name exist" answer (the
// editor asks the Gallery through the MediaSaver probe;
// tests answer from a set), so every rule below is
// unit-tested without a phone.
//
// Names here are FULL display names — base + extension
// ("My Video.mp4"). The extension is the part after the last
// dot when that tail is short and plain (1–5 letters/digits);
// it is carried through untouched while the base is cleaned,
// and a uniqueness suffix lands BEFORE it.

// The longest base name (without extension) a cleaned name
// may carry: long enough for any real title, short enough to
// stay far under every file-system limit once the album path
// and the extension ride along.
const int exportNameMaxBaseLength = 60;

// The characters that may never appear in a file name on
// Android or Windows: the path separators and the reserved
// set. (Control characters are judged by code unit below.)
const String _illegalNameChars = '/\\:*?"<>|';

// Splits [name] into its base and its extension ("" when the
// name has no extension worth the name): the last dot starts
// an extension only when something stands before it and the
// tail after it is 1–5 letters/digits — so "My.Video.mp4"
// splits as ("My.Video", "mp4") while "Draft." and ".mp4"
// keep their whole text as the base.
(String, String) _splitExtension(String name) {
  // Where the last dot sits (or -1 when there is none).
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return (name, '');
  // The tail after the dot: an extension only when short and
  // made of nothing but letters and digits.
  final tail = name.substring(dot + 1);
  if (tail.isEmpty || tail.length > 5) return (name, '');
  if (!RegExp(r'^[A-Za-z0-9]+$').hasMatch(tail)) return (name, '');
  return (name.substring(0, dot), tail);
}

// True when [text] holds at least one letter or digit, in any
// alphabet — a name a person can read and a Gallery can sort.
// Letters beyond ASCII (Urdu, Arabic, …) count fully: they are
// legal in file names and must survive cleaning.
bool _hasLetterOrDigit(String text) =>
    RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(text);

// Cleans one raw display name into one the Gallery accepts:
// the illegal characters (path separators, the Windows
// reserved set, control characters) are removed, runs of
// whitespace collapse into single spaces, leading/trailing
// spaces and dots are trimmed, and the base is capped at
// [exportNameMaxBaseLength] characters — cut at a word
// boundary when the cap would land mid-word and a boundary
// is there to cut at.
//
// When nothing readable survives — the raw name was empty,
// all illegal characters, or punctuation with no letter or
// digit in it — [fallback] is returned VERBATIM: the caller
// passes the name the app would have used (the dated default,
// or a preset's rendered name), which is valid by
// construction, so this function can never hand back an
// empty or unreadable name.
String cleanExportName(String raw, String fallback) {
  // The extension rides through untouched; only the base is
  // cleaned (see the file header for the split rule).
  final (rawBase, extension) = _splitExtension(raw);
  // The base, rebuilt character by character.
  final kept = StringBuffer();
  // Whether the previous kept character was a space: a run of
  // whitespace becomes ONE space, never a string of them.
  var lastWasSpace = false;
  for (final rune in rawBase.runes) {
    // The character itself, as a string for the set lookup.
    final char = String.fromCharCode(rune);
    // Whitespace (space, tab, newline, and their Unicode
    // kin): kept as a single space between words.
    if (RegExp(r'\s', unicode: true).hasMatch(char)) {
      if (!lastWasSpace && kept.isNotEmpty) kept.write(' ');
      lastWasSpace = true;
      continue;
    }
    // Illegal characters and control characters are dropped
    // outright (the DEL character counts as a control too).
    if (_illegalNameChars.contains(char) || rune < 0x20 || rune == 0x7F) {
      continue;
    }
    // An ordinary character: it stays.
    kept.write(char);
    lastWasSpace = false;
  }
  // The ends: spaces and dots trimmed away (a trailing dot or
  // space is illegal on Windows, a leading dot hides the file
  // in some galleries), spaces again after the dots in case a
  // dot sat outside one.
  var base = kept.toString().trim();
  base = base.replaceAll(RegExp(r'^\.+|\.+$'), '').trim();
  // The length cap, counted in characters (runes), so a name
  // in any alphabet is measured the same way.
  final baseRunes = base.runes.toList();
  if (baseRunes.length > exportNameMaxBaseLength) {
    // The name at exactly the cap.
    var cut = String.fromCharCodes(
      baseRunes.take(exportNameMaxBaseLength),
    );
    // Mid-word? The cap landed inside a word when the first
    // dropped character and the last kept one are both word
    // characters — then prefer the last word boundary inside
    // the kept part, so the name ends on a whole word.
    final firstDropped = String.fromCharCode(
      baseRunes[exportNameMaxBaseLength],
    );
    final lastKept = String.fromCharCode(
      baseRunes[exportNameMaxBaseLength - 1],
    );
    final midWord =
        !_isSpace(firstDropped) && !_isSpace(lastKept);
    if (midWord && cut.contains(' ')) {
      cut = cut.substring(0, cut.lastIndexOf(' '));
    }
    // The cut may have exposed a trailing space or dot.
    base = cut.trim().replaceAll(RegExp(r'\.+$'), '').trim();
  }
  // Nothing readable survived: the fallback speaks instead.
  if (base.isEmpty || !_hasLetterOrDigit(base)) return fallback;
  // Rejoin with the extension, when the raw name carried one.
  return extension.isEmpty ? base : '$base.$extension';
}

// True when [char] is a plain space (the only whitespace the
// cleaner ever keeps — see cleanExportName).
bool _isSpace(String char) => char == ' ';

// Answers [name] itself when [exists] says it is free, else
// the first free " 2", " 3", … form of it — the suffix lands
// before the extension ("My Video.mp4" → "My Video 2.mp4"),
// or on the end of an extension-less name. The search is
// bounded at 999 tries; a name with a thousand siblings is
// beyond any real album, and the last candidate is returned
// rather than looping forever.
String uniqueExportName(String name, bool Function(String) exists) {
  // The plain name is free: it stands as it is.
  if (!exists(name)) return name;
  // The split the suffix needs (see _splitExtension).
  final (base, extension) = _splitExtension(name);
  // The extension with its dot, or nothing.
  final dotted = extension.isEmpty ? '' : '.$extension';
  // The first suffix whose candidate the album does not hold.
  for (var n = 2; n <= 999; n++) {
    final candidate = '$base $n$dotted';
    if (!exists(candidate)) return candidate;
  }
  // Practically unreachable (see the note above).
  return '$base 999$dotted';
}
