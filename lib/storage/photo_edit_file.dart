// photo_edit_file.dart — "Photo edit files": ONE whole photo
// edit (the photo editor's PhotoEdit — filter look, fix, deep
// colour, straighten, double exposure, title, sticker, canvas,
// turns and save format) written as ONE small JSON file the user
// can send to another phone, or keep and re-open later, through
// the "Edit file" row under the photo editor's info row. The
// receiving phone opens it onto WHATEVER photo it is editing:
// the file carries the EDIT, never a photo.
//
// The file is a RECIPE, never a picture — the look file's rule
// (storage/look_file.dart, wave 35), carried to the whole edit.
// It carries the edit's name and its whole PhotoEdit map, exactly
// as the remembered save stores it (PhotoEdit.toJson), inside the
// same small strict envelope:
//
//   {"app": "Editor", "kind": "photo-edit", "version": 1,
//    "name": "Golden Hour", "edit": { … }}
//
// The envelope is STRICT — the app string, the kind, the version,
// a name and a readable JSON map are all checked, and anything
// else is refused with ONE plain line ("This file is not an
// Editor photo edit."). The payload inside is read LENIENTLY,
// through PhotoEdit.fromJson — the same reader the remembered
// save uses, which takes the defaults for keys a save predates.
// A payload that will not parse at all refuses the file too: an
// edit file that cannot become an edit is not an edit file.
//
// PATHS NEVER TRAVEL — four of them, each handled its own way:
//  * THE PHOTO ITSELF: the edit map's sourcePath (and the
//    source's pixel size, which describes that photo and no
//    other) are REMOVED by the writer. The parser rebuilds the
//    edit with an empty path; the screen then lays it over the
//    photo IT is editing, with that photo's own path and size.
//  * THE DOUBLE EXPOSURE'S SECOND PHOTO: also a path on the
//    sender's phone. The writer empties it but leaves a trace —
//    a "hadSecondPhoto" flag inside the exposure map, the same
//    spirit as the look file keeping the LUT's display name —
//    so the import can say the exposure arrived switched OFF
//    (its blend mode and strength are kept; only the photo is
//    gone) and name the gap. A path found in a hand-copied file
//    is likewise never kept.
//  * THE LUT: the look file's rule, word for word. The .cube
//    file does not travel; the writer records only its DISPLAY
//    NAME (the filter map keeps "lutName", its "lutPath" is
//    emptied), and the import clears the LUT exactly the way a
//    gone-LUT apply does — everything else kept, the gap named.
//  * THE STICKER PHOTO (wave 39): a photo sticker's path names
//    a copy in the SENDER's app storage, so it never travels
//    either. The writer empties it and leaves a trace flag in
//    the sticker map, so the import can say the edit arrived
//    WITHOUT its sticker photo (the sticker's place and size
//    are kept; only the photo is gone) and name the gap. A path
//    found in a hand-copied file is likewise never kept.
//
// The writer and parser below are PURE functions (text in, value
// out) so they are testable without a phone. The file writing
// itself lives in AppPhotoEditShareService at the bottom: it
// asks the platform for the app's CACHE folder through the
// "editor/storage" channel — never Dart's systemTemp, which on
// Android is the app's code cache, a folder no share sheet can
// serve (the look/package services' lesson, mirrored).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/photo_edit.dart';

// The envelope's app string: only files this app wrote (or a
// future build of it) carry it.
const String photoEditFileApp = 'Editor';

// The envelope's kind string: what the file holds.
const String photoEditFileKind = 'photo-edit';

// The envelope's version. A file from a newer format refuses
// plainly rather than half-loading (the package manifest's rule).
const int photoEditFileVersion = 1;

// The ONE plain refusal line for the photo editor's Edit file
// row: a foreign file, a look file, an unreadable pick — one
// answer covers them all, in these words.
const String notAPhotoEditFileMessage =
    'This file is not an Editor photo edit.';

// The import result line for an edit whose LUT stayed behind:
// it names the gap and confirms the rest landed (the look
// file's gone-LUT wording, adapted to the edit's journey).
const String photoEditFileLutNote =
    'This edit used a LUT file, which is not in the edit file '
    '— the rest of the edit was applied.';

// The import result line for an edit whose double-exposure
// photo stayed behind: the exposure arrives switched off (its
// mode and strength kept), the rest of the edit applied.
const String photoEditFileExposureNote =
    'The double exposure photo is not in the edit file '
    '— the rest of the edit was applied.';

// The import result line for an edit whose sticker photo
// stayed behind: the edit arrives without that sticker (its
// place and size kept), the rest of the edit applied.
const String photoEditFileStickerNote =
    'The sticker photo is not in the edit file '
    '— the rest of the edit was applied.';

// The file name an edit travels under: the edit's name made
// filename-safe, with the ".editorphoto.json" ending that says
// what the file is before it is opened. Only letters, digits,
// dot, dash and underscore survive; everything else becomes an
// underscore (the look file's sanitising habit). A name that
// sanitises away to nothing still gets a name.
String photoEditFileName(String editName) {
  // Replace every unsafe character in the edit's name.
  final safe =
      editName.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  // The name part (never empty) plus the edit-file ending.
  return '${safe.isEmpty ? 'edit' : safe}.editorphoto.json';
}

// Writes the edit [edit] under the name [name] as an edit file's
// JSON text (pretty-printed: the user may open the file and read
// their own recipe). The payload is the remembered save's own
// map (PhotoEdit.toJson), with the paths taken out (see the
// header): the photo's path and size removed outright, the
// double exposure's second-photo path emptied (its trace flag
// set when there was one), and a LUT grade's path emptied with
// its display name kept.
String buildPhotoEditFileJson(String name, PhotoEdit edit) {
  // The payload exactly as the remembered save stores it (a
  // fresh map — safe to adjust below).
  final editJson = edit.toJson();
  // The photo itself never travels: neither its path nor the
  // size that describes it and no other photo.
  editJson.remove('sourcePath');
  editJson.remove('sourceWidth');
  editJson.remove('sourceHeight');
  // The double exposure's second photo never travels either:
  // empty its path, and leave the trace flag when there WAS a
  // second photo, so the import can name the gap.
  final exposure = edit.doubleExposure;
  if (exposure.secondPath != null) {
    final exposureJson =
        (editJson['doubleExposure'] as Map).cast<String, dynamic>();
    exposureJson['secondPath'] = null;
    exposureJson['hadSecondPhoto'] = true;
    editJson['doubleExposure'] = exposureJson;
  }
  // A LUT grade: empty the path, keep the display name (the
  // look file's exact rule).
  if (edit.filter.lutPath != null) {
    final filterJson =
        (editJson['filter'] as Map).cast<String, dynamic>();
    filterJson['lutPath'] = null;
    editJson['filter'] = filterJson;
  }
  // A photo sticker: empty its path (it names a copy in this
  // phone's app storage), and leave the trace flag when there
  // WAS one, so the import can name the gap.
  if (edit.sticker.imagePath.isNotEmpty) {
    final stickerJson =
        (editJson['sticker'] as Map).cast<String, dynamic>();
    stickerJson['imagePath'] = '';
    stickerJson['hadStickerPhoto'] = true;
    editJson['sticker'] = stickerJson;
  }
  // The document: the strict envelope around the payload.
  final document = <String, Object?>{
    'app': photoEditFileApp,
    'kind': photoEditFileKind,
    'version': photoEditFileVersion,
    'name': name,
    'edit': editJson,
  };
  // Pretty-printed, like the look file: readable by its owner.
  return const JsonEncoder.withIndent('  ').convert(document);
}

// What a successful parse hands back: the edit to apply (its
// photo path EMPTY — the file carries none; the screen lays it
// over its own photo, with that photo's path and size), whether
// the sender's edit graded through a LUT, that LUT's display
// name as the file recorded it ('' when the edit had no LUT),
// and whether the sender's edit had a double-exposure photo
// (which likewise never travels, so the parsed exposure is
// switched off).
class ParsedPhotoEditFile {
  // The edit's name, from the envelope.
  final String name;

  // The edit itself, ready to be laid over the current photo.
  final PhotoEdit edit;

  // True when the sender's edit graded through a LUT file. The
  // LUT itself never travels (see the header), so [edit]'s
  // filter has it cleared; this flag is how the import names
  // the gap in its result line.
  final bool usedLut;

  // The LUT's display name as recorded in the file ('' when the
  // edit had no LUT, or the file recorded no name).
  final String lutName;

  // True when the sender's edit had a double-exposure second
  // photo. The photo never travels, so [edit]'s exposure has no
  // second photo (switched off, its mode and strength kept);
  // this flag is how the import names the gap.
  final bool hadExposurePhoto;

  // True when the sender's edit had a photo sticker. The photo
  // never travels, so [edit]'s sticker has no photo (its place
  // and size kept); this flag is how the import names the gap.
  final bool hadStickerPhoto;

  const ParsedPhotoEditFile({
    required this.name,
    required this.edit,
    required this.usedLut,
    required this.lutName,
    required this.hadExposurePhoto,
    required this.hadStickerPhoto,
  });
}

// Reads one edit file's [text] back into an edit, or answers
// null — the refusal — when the file is not an Editor photo
// edit file: the envelope is strict (readable JSON map, this
// app, kind "photo-edit", version 1, a non-blank name, a payload
// map), the payload itself is read leniently through
// PhotoEdit.fromJson, and a payload that will not parse refuses
// too. Never throws.
//
// The payload names no photo (the writer removed it), so the
// edit is rebuilt with an EMPTY path for the lenient reader to
// accept; the caller lays the result over its own photo. A
// LUT named by the payload — by the display name the writer
// records, or by a path a hand-copied file still carries —
// parses to the edit with the LUT cleared (copyWith's
// clearLut, the look file's exact behaviour), and a second
// photo or sticker photo named by a path in a copied file is
// dropped the same way: a foreign path is NEVER kept — it
// names a file on the sender's phone.
ParsedPhotoEditFile? parsePhotoEditFile(String text) {
  try {
    // The text must be a JSON map at all.
    final decoded = jsonDecode(text);
    if (decoded is! Map) return null;
    // The envelope, strictly: this app, a photo edit, this
    // version.
    if (decoded['app'] != photoEditFileApp) return null;
    if (decoded['kind'] != photoEditFileKind) return null;
    if (decoded['version'] != photoEditFileVersion) return null;
    // The edit's name must be a non-blank string (a nameless
    // edit file could never say what it holds).
    final name = decoded['name'];
    if (name is! String || name.trim().isEmpty) return null;
    // The payload must be a map the photo model can rebuild.
    final rawEdit = decoded['edit'];
    if (rawEdit is! Map) return null;
    final editMap = rawEdit.cast<String, dynamic>();
    // Did the sender's edit grade through a LUT? The writer
    // empties the path and keeps the display name, so either
    // trace — a recorded name, or a path a copied file still
    // carries — means yes (the look parser's exact test).
    final rawFilter = editMap['filter'];
    final filterMap =
        rawFilter is Map ? rawFilter.cast<String, dynamic>() : null;
    final rawLutPath = filterMap?['lutPath'];
    final rawLutName = filterMap?['lutName'];
    final usedLut =
        (rawLutPath is String && rawLutPath.isNotEmpty) ||
            (rawLutName is String && rawLutName.isNotEmpty);
    // The LUT's display name as recorded ('' when none).
    final lutName = rawLutName is String ? rawLutName : '';
    // Did the sender's edit have a double-exposure photo? The
    // writer empties the path and sets its trace flag; a path a
    // copied file still carries means yes too.
    final rawExposure = editMap['doubleExposure'];
    final exposureMap = rawExposure is Map
        ? rawExposure.cast<String, dynamic>()
        : null;
    final rawSecondPath = exposureMap?['secondPath'];
    final hadExposurePhoto =
        exposureMap?['hadSecondPhoto'] == true ||
            (rawSecondPath is String && rawSecondPath.isNotEmpty);
    // Did the sender's edit have a photo sticker? The writer
    // empties the path and sets its trace flag; a path a copied
    // file still carries means yes too.
    final rawSticker = editMap['sticker'];
    final stickerMap =
        rawSticker is Map ? rawSticker.cast<String, dynamic>() : null;
    final rawStickerPath = stickerMap?['imagePath'];
    final hadStickerPhoto = stickerMap?['hadStickerPhoto'] == true ||
        (rawStickerPath is String && rawStickerPath.isNotEmpty);
    // The payload itself, read leniently. The file carries no
    // photo, so an empty path stands in for the reader; the
    // receiver's own photo takes the place of it on apply. (A
    // path a hand-copied file carries is overwritten here too —
    // never kept, never even read — and so is the size that
    // described the sender's photo.)
    editMap['sourcePath'] = '';
    editMap['sourceWidth'] = 0;
    editMap['sourceHeight'] = 0;
    // The payload, rebuilt (throws on a wrong shape — caught
    // below, and the file refuses).
    var edit = PhotoEdit.fromJson(editMap);
    // A LUT edit arrives WITHOUT the LUT (the file does not
    // carry it): clear it exactly as a gone-LUT apply does.
    if (usedLut) {
      edit = edit.copyWith(filter: edit.filter.copyWith(clearLut: true));
    }
    // A double exposure arrives switched OFF (its photo does
    // not travel): drop any second photo the payload named,
    // keeping the blend mode and strength as the sender set
    // them.
    if (edit.doubleExposure.secondPath != null) {
      edit = edit.copyWith(
        doubleExposure: edit.doubleExposure.copyWith(clearSecond: true),
      );
    }
    // A photo sticker arrives WITHOUT its photo (it does not
    // travel): drop any sticker path the payload named, keeping
    // the sticker's place and size as the sender set them.
    if (edit.sticker.imagePath.isNotEmpty) {
      edit = edit.copyWith(
        sticker: edit.sticker.copyWith(clearImage: true),
      );
    }
    // A sound file: hand the edit back.
    return ParsedPhotoEditFile(
      name: name,
      edit: edit,
      usedLut: usedLut,
      lutName: lutName,
      hadExposurePhoto: hadExposurePhoto,
      hadStickerPhoto: hadStickerPhoto,
    );
  } catch (_) {
    // Any failure at all means "not an edit file", never a crash.
    return null;
  }
}

// A photo-edit-file failure with its own plain words in
// [message] (the MediaSaveException habit): toString() returns
// just the message, so showing it never adds "Exception:" noise.
class PhotoEditFileException implements Exception {
  // The real reason, in plain words.
  final String message;

  const PhotoEditFileException(this.message);

  @override
  String toString() => message;
}

// The bridge the photo editor uses for the edit-file work
// itself: writing an edit out to a shareable file, and reading a
// picked file back in. An interface so widget tests can hand the
// screen a fake (test/fakes.dart) instead of a platform channel.
abstract class PhotoEditShareService {
  // Writes [edit] as an edit file (named [name]) into the app's
  // shareable cache folder and answers the written file, ready
  // for the share sheet (MediaSaver.shareFile). Throws a
  // PhotoEditFileException with plain words when the file cannot
  // be written.
  Future<File> writeShareFile(String name, PhotoEdit edit);

  // Reads the file at [path] and parses it as an edit file:
  // answers the parse, or null when the file cannot be read or
  // is not an Editor photo edit (the caller prints the one
  // refusal line either way — an unreadable pick and a foreign
  // file are the same answer to the user).
  Future<ParsedPhotoEditFile?> readPhotoEditFile(String path);
}

// The production edit-share service. The folder a written file
// waits in — the app's CACHE folder — comes from the platform
// side through the "editor/storage" channel, the look service's
// pattern; tests inject their own folder answer.
class AppPhotoEditShareService implements PhotoEditShareService {
  // The platform channel that answers the app's folders. The
  // name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The cache-folder answer, injected by tests (null = ask the
  // platform).
  final Future<String?> Function()? _cacheDirOverride;

  AppPhotoEditShareService({Future<String?> Function()? cacheDirPath})
      : _cacheDirOverride = cacheDirPath;

  // The app's cache folder (a written edit file's waiting room).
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
  Future<File> writeShareFile(String name, PhotoEdit edit) async {
    // The cache folder the file is written in.
    final cache = await _cacheDir();
    if (cache == null) {
      throw const PhotoEditFileException(
        'There is no room to save the edit file on this phone.',
      );
    }
    // Make sure the folder exists before writing into it.
    final dir = Directory(cache)..createSync(recursive: true);
    // The file itself: the edit's own file name, its JSON text.
    // A same-named earlier share is simply replaced — the file
    // is a copy of the edit, and the screen keeps the original.
    final file = File('${dir.path}/${photoEditFileName(name)}');
    await file.writeAsString(buildPhotoEditFileJson(name, edit));
    return file;
  }

  @override
  Future<ParsedPhotoEditFile?> readPhotoEditFile(String path) async {
    try {
      // The picked file's text, then the pure parser's verdict.
      final text = await File(path).readAsString();
      return parsePhotoEditFile(text);
    } catch (_) {
      // An unreadable pick reads as "not a photo edit file" —
      // the caller prints the same one refusal line.
      return null;
    }
  }
}
