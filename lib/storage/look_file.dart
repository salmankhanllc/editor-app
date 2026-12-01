// look_file.dart — "Look files": one saved look (My Looks,
// wave 13) written as ONE small JSON file the user can send to
// another phone — a WhatsApp attachment, an email, a cable — and
// the other phone's Editor brings in through "Bring in a look" in
// either Filters panel's My Looks shelf. The receiving look lands
// on the SAME shared shelf (LooksStore), so a look sent from the
// video editor is waiting in the photo editor too, and the other
// way round.
//
// The file is a RECIPE, never a picture — the same rule the shelf
// itself follows: it carries the look's name and its whole
// FilterSettings map, exactly as the shelf stores it
// (SavedLook.toJson's own "filter" map), inside a small strict
// envelope:
//
//   {"app": "Editor", "kind": "look", "version": 1,
//    "name": "Golden Hour Tea", "filter": { … }}
//
// The envelope is STRICT — the app string, the kind, the version
// and a readable JSON map are all checked, and anything else is
// refused with ONE plain line ("This file is not an Editor
// look."). The recipe inside is read LENIENTLY, through
// FilterSettings.fromJson — the same reader every save in the app
// uses, which takes the defaults for keys a save predates. A
// recipe that will not parse at all refuses the file too: a look
// file that cannot become a look is not a look file.
//
// THE LUT RULE (honesty, the wave-13 rule carried into files): a
// look whose grade is a LUT points at the .cube file in the
// SENDER's app storage. That file does NOT travel inside a look
// file (v1 scope — the look file stays a few hundred bytes of
// text the user can eyeball). The writer therefore records only
// the LUT's DISPLAY NAME (the filter map keeps its "lutName" and
// its "lutPath" is emptied — a path on the sender's phone must
// never land in another phone's save, the wave-15 package rule),
// and the import clears the LUT exactly the way a gone-LUT apply
// does (wave 13's settingsToApply): everything else in the
// recipe is kept, and the import's result line names the gap —
// the look arrives, its LUT does not, and the user is told.
//
// The writer and parser below are PURE functions (text in, value
// out) so they are testable without a phone. The file writing
// itself lives in AppLookShareService at the bottom: it asks the
// platform for the app's CACHE folder through the "editor/
// storage" channel — never Dart's systemTemp, which on Android
// is the app's code cache, a folder no share sheet can serve
// (the wave-15 package service learned that; this is its twin).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/video_filter.dart';
import 'looks_store.dart';

// The envelope's app string: only files this app wrote (or a
// future build of it) carry it.
const String lookFileApp = 'Editor';

// The envelope's kind string: what the file holds.
const String lookFileKind = 'look';

// The envelope's version. A file from a newer format refuses
// plainly rather than half-loading (the package manifest's rule).
const int lookFileVersion = 1;

// The ONE plain refusal line, shared by both Filters panels so
// the two shelves refuse in exactly the same words.
const String notALookFileMessage = 'This file is not an Editor look.';

// The import result line for a look whose LUT stayed behind: it
// names the gap and confirms the rest landed (the wave-13
// gone-LUT wording, adapted to the file's journey).
const String lookFileLutNote =
    'This look used a LUT file, which is not in the look file '
    '— the rest of the look was saved.';

// The file name a look travels under: the look's name made
// filename-safe, with the ".editorlook.json" ending that says
// what the file is before it is opened. Only letters, digits,
// dot, dash and underscore survive; everything else becomes an
// underscore (the package writer's sanitising habit). A name
// that sanitises away to nothing still gets a name.
String lookFileName(String lookName) {
  // Replace every unsafe character in the look's name.
  final safe =
      lookName.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  // The name part (never empty) plus the look-file ending.
  return '${safe.isEmpty ? 'look' : safe}.editorlook.json';
}

// Writes [look] as a look file's JSON text (pretty-printed: the
// user may open the file and read their own recipe). The recipe
// map is the shelf's own stored map, with ONE change when the
// grade is a LUT: the path is emptied (it names a file on THIS
// phone and must not travel) while the display name stays —
// the file records the name, not the LUT (see the header).
String buildLookFileJson(SavedLook look) {
  // The recipe exactly as the shelf stores it (a fresh map —
  // safe to adjust below).
  final filterJson = look.filter.toJson();
  // A LUT grade: empty the path, keep the display name.
  if (look.filter.lutPath != null) {
    filterJson['lutPath'] = null;
  }
  // The document: the strict envelope around the recipe.
  final document = <String, Object?>{
    'app': lookFileApp,
    'kind': lookFileKind,
    'version': lookFileVersion,
    'name': look.name,
    'filter': filterJson,
  };
  // Pretty-printed, like the data export: readable by its owner.
  return const JsonEncoder.withIndent('  ').convert(document);
}

// What a successful parse hands back: the look to save (its LUT
// already cleared when the sender's look had one), whether the
// sender's look used a LUT, and that LUT's display name as the
// file recorded it ('' when the look had no LUT).
class ParsedLookFile {
  // The look itself, ready for LooksStore.addLook.
  final SavedLook look;

  // True when the sender's look graded through a LUT file. The
  // LUT itself never travels (see the header), so [look]'s
  // recipe has it cleared; this flag is how the import names
  // the gap in its result line.
  final bool usedLut;

  // The LUT's display name as recorded in the file ('' when the
  // look had no LUT, or the file recorded no name).
  final String lutName;

  const ParsedLookFile({
    required this.look,
    required this.usedLut,
    required this.lutName,
  });
}

// Reads one look file's [text] back into a look, or answers null
// — the refusal — when the file is not an Editor look file: the
// envelope is strict (readable JSON map, this app, kind "look",
// version 1, a non-blank name, a recipe map), the recipe itself
// is read leniently through FilterSettings.fromJson, and a
// recipe that will not parse refuses too. Never throws.
//
// A file whose recipe names a LUT — by a leftover path (a
// hand-copied file) or by the display name the writer records —
// parses to the look with the LUT cleared (copyWith's clearLut,
// wave 13's exact behaviour) and usedLut set, so the caller can
// name the gap. A foreign path is NEVER kept: it names a file
// on the sender's phone.
ParsedLookFile? parseLookFile(String text) {
  try {
    // The text must be a JSON map at all.
    final decoded = jsonDecode(text);
    if (decoded is! Map) return null;
    // The envelope, strictly: this app, a look, this version.
    if (decoded['app'] != lookFileApp) return null;
    if (decoded['kind'] != lookFileKind) return null;
    if (decoded['version'] != lookFileVersion) return null;
    // The look's name must be a non-blank string (a nameless
    // look could never sit on the shelf).
    final name = decoded['name'];
    if (name is! String || name.trim().isEmpty) return null;
    // The recipe must be a map the filter model can rebuild.
    final rawFilter = decoded['filter'];
    if (rawFilter is! Map) return null;
    final filterMap = rawFilter.cast<String, dynamic>();
    // Did the sender's look grade through a LUT? The writer
    // empties the path and keeps the display name, so either
    // trace — a recorded name, or a path a copied file still
    // carries — means yes.
    final rawLutPath = filterMap['lutPath'];
    final rawLutName = filterMap['lutName'];
    final usedLut =
        (rawLutPath is String && rawLutPath.isNotEmpty) ||
            (rawLutName is String && rawLutName.isNotEmpty);
    // The LUT's display name as recorded ('' when none).
    final lutName = rawLutName is String ? rawLutName : '';
    // The recipe itself, read leniently (throws on a wrong
    // shape — caught below, and the file refuses).
    var filter = FilterSettings.fromJson(filterMap);
    // A LUT look arrives WITHOUT the LUT (the file does not
    // carry it): clear it exactly as a gone-LUT apply does, so
    // neither the foreign path nor its name stays behind in the
    // saved recipe — the name lives on in [lutName] above, for
    // the result line, not in the look.
    if (usedLut) filter = filter.copyWith(clearLut: true);
    // A sound file: hand the look back.
    return ParsedLookFile(
      look: SavedLook(name: name, filter: filter),
      usedLut: usedLut,
      lutName: lutName,
    );
  } catch (_) {
    // Any failure at all means "not a look file", never a crash.
    return null;
  }
}

// A look-file failure with its own plain words in [message] (the
// MediaSaveException habit): toString() returns just the message,
// so showing it never adds "Exception:" noise.
class LookFileException implements Exception {
  // The real reason, in plain words.
  final String message;

  const LookFileException(this.message);

  @override
  String toString() => message;
}

// The bridge the two Filters panels use for the file work itself:
// writing a look out to a shareable file, and reading a picked
// file back in. An interface so widget tests can hand the panels
// a fake (test/fakes.dart) instead of a platform channel.
abstract class LookShareService {
  // Writes [look] as a look file into the app's shareable cache
  // folder and answers the written file, ready for the share
  // sheet (MediaSaver.shareFile). Throws a LookFileException with
  // plain words when the file cannot be written.
  Future<File> writeShareFile(SavedLook look);

  // Reads the file at [path] and parses it as a look file:
  // answers the parse, or null when the file cannot be read or
  // is not an Editor look (the caller prints the one refusal
  // line either way — an unreadable pick and a foreign file are
  // the same answer to the user).
  Future<ParsedLookFile?> readLookFile(String path);
}

// The production look-share service. The folder a written file
// waits in — the app's CACHE folder — comes from the platform
// side through the "editor/storage" channel, the package
// service's pattern; tests inject their own folder answer.
class AppLookShareService implements LookShareService {
  // The platform channel that answers the app's folders. The
  // name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The cache-folder answer, injected by tests (null = ask the
  // platform).
  final Future<String?> Function()? _cacheDirOverride;

  AppLookShareService({Future<String?> Function()? cacheDirPath})
      : _cacheDirOverride = cacheDirPath;

  // The app's cache folder (a written look file's waiting room).
  // A platform that cannot answer (a non-Android build, a
  // channel error) answers null — the caller then refuses
  // plainly: writing into a guessed folder (Dart's systemTemp is
  // the app's code cache on Android, which no share sheet can
  // serve) would be worse than not writing.
  Future<String?> _cacheDir() async {
    // The injected answer wins (tests).
    if (_cacheDirOverride != null) return _cacheDirOverride();
    try {
      return await _channel.invokeMethod<String>('cacheDirPath');
    } catch (_) {
      // No answer is an answer: the folder is unknown.
      return null;
    }
  }

  @override
  Future<File> writeShareFile(SavedLook look) async {
    // The cache folder the file is written in.
    final cache = await _cacheDir();
    if (cache == null) {
      throw const LookFileException(
        'There is no room to save the look file on this phone.',
      );
    }
    // Make sure the folder exists before writing into it.
    final dir = Directory(cache)..createSync(recursive: true);
    // The file itself: the look's own file name, its JSON text.
    // A same-named earlier share is simply replaced — the file
    // is a copy of the look, and the shelf keeps the original.
    final file = File('${dir.path}/${lookFileName(look.name)}');
    await file.writeAsString(buildLookFileJson(look));
    return file;
  }

  @override
  Future<ParsedLookFile?> readLookFile(String path) async {
    try {
      // The picked file's text, then the pure parser's verdict.
      final text = await File(path).readAsString();
      return parseLookFile(text);
    } catch (_) {
      // An unreadable pick reads as "not a look file" — the
      // caller prints the same one refusal line.
      return null;
    }
  }
}
