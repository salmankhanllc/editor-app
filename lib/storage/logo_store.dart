// logo_store.dart — importing the My Brand logo file into the
// app's own storage.
//
// A picked file's path is NOT safe to keep: on Android the
// picker hands out a path into a cache the system (or the
// providing app) may clear, and the brand kit would be left
// pointing at a logo that no longer exists — every export's
// overlay quietly gone. So importing a logo COPIES the file
// into a "brand" folder inside the app's private files
// directory (the folder that survives until the app itself is
// removed), and the kit stores THAT path. The original file is
// never touched.
//
// This is the LUT importer's shape (storage/lut_store.dart)
// exactly: the files directory's path comes from the platform
// side (the "editor/storage" channel in MainActivity —
// Context.getFilesDir on Android), and the Dart side never
// touches a MethodChannel outside this class.

import 'dart:io';

import 'package:flutter/services.dart';

// What every logo importer must be able to do.
abstract class LogoStore {
  // Copies the picked image file at [sourcePath] into the app's
  // own brand storage and returns the STORED file's path (the
  // path the brand kit keeps). [displayName] is the picked
  // file's name — the stored copy keeps a sanitised form of it,
  // so the stored path still says which logo it is. Throws with
  // the real reason when the copy cannot be made.
  Future<String> importLogo(String sourcePath, String displayName);
}

// The production importer: copies into <files dir>/brand/.
class AppLogoStore implements LogoStore {
  // The platform channel that answers the app's files directory.
  // The name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The app's private files directory, asked from the platform.
  // Returns null when the platform cannot answer (a non-Android
  // build, a channel error) — the caller then falls back to the
  // system temp directory, the LUT importer's habit: an import
  // that lands in temp still works today, it just is not
  // promised the files directory's permanence.
  Future<String?> _filesDirPath() async {
    try {
      return await _channel.invokeMethod<String>('filesDirPath');
    } catch (_) {
      // No answer is not fatal: the import falls back (above).
      return null;
    }
  }

  @override
  Future<String> importLogo(String sourcePath, String displayName) async {
    // Where logo copies live: the app's files directory when the
    // platform names it, the system temp directory otherwise.
    final base = await _filesDirPath() ?? Directory.systemTemp.path;
    // The brand folder inside it, created on first import.
    final dir = Directory('$base/brand');
    await dir.create(recursive: true);
    // The stored file's name: the picked name pinned to
    // characters that are safe in every path (the original may
    // hold spaces or punctuation the file system dislikes), and
    // a millisecond prefix so importing a new logo never
    // overwrites the copy the kit currently points at (the old
    // copy simply becomes unreferenced; the kit moves to the
    // new path when the import lands).
    final safe = displayName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    // The first free name in the stamp's family: the plain
    // stamped name, then _2, _3, ... should a same-millisecond
    // import of the same-named file already sit there.
    var stored = File('${dir.path}/logo_${stamp}_$safe');
    var attempt = 2;
    while (await stored.exists()) {
      stored = File('${dir.path}/logo_${stamp}_${attempt}_$safe');
      attempt++;
    }
    // The copy itself: bytes only — the picked file stays as it was.
    await File(sourcePath).copy(stored.path);
    // The path the brand kit keeps from here on.
    return stored.path;
  }
}
