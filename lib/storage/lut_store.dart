// lut_store.dart — importing a .cube LUT file into the app's own
// storage.
//
// A picked file's path is NOT safe to keep: on Android the picker
// hands out a path into a cache the system (or the providing app)
// may clear, and the project would be left pointing at a file that
// no longer exists — its grade silently gone. So importing a LUT
// COPIES the file into a "luts" folder inside the app's private
// files directory (the folder that survives until the app itself
// is removed), and the project stores THAT path. The original
// file is never touched.
//
// The files directory's path comes from the platform side (the
// "editor/storage" channel in MainActivity — Context.getFilesDir
// on Android), the same channel pattern as the installer and
// media bridges; the Dart side never touches a MethodChannel
// outside this class.

import 'dart:io';

import 'package:flutter/services.dart';

// What every LUT importer must be able to do.
abstract class LutStore {
  // Copies the picked .cube file at [sourcePath] into the app's
  // own LUT storage and returns the STORED file's path (the path
  // the project keeps). [displayName] is the picked file's name —
  // the stored copy keeps a sanitised form of it, so the stored
  // path still says which LUT it is. Throws with the real reason
  // when the copy cannot be made.
  Future<String> importLut(String sourcePath, String displayName);
}

// The production importer: copies into <files dir>/luts/.
class AppLutStore implements LutStore {
  // The platform channel that answers the app's files directory.
  // The name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The app's private files directory, asked from the platform.
  // Returns null when the platform cannot answer (a non-Android
  // build, a channel error) — the caller then falls back to the
  // system temp directory, the update download's habit: an import
  // that lands in temp still works today, it just is not promised
  // the files directory's permanence.
  Future<String?> _filesDirPath() async {
    try {
      return await _channel.invokeMethod<String>('filesDirPath');
    } catch (_) {
      // No answer is not fatal: the import falls back (above).
      return null;
    }
  }

  @override
  Future<String> importLut(String sourcePath, String displayName) async {
    // Where LUT copies live: the app's files directory when the
    // platform names it, the system temp directory otherwise.
    final base = await _filesDirPath() ?? Directory.systemTemp.path;
    // The LUT folder inside it, created on first import.
    final dir = Directory('$base/luts');
    await dir.create(recursive: true);
    // The stored file's name: the picked name pinned to characters
    // that are safe in every path (the original may hold spaces or
    // punctuation the file system dislikes), a .cube ending
    // guaranteed, and a millisecond prefix so importing the same
    // LUT twice — or two LUTs with the same name — never overwrites
    // a copy another project may still point at.
    var safe =
        displayName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (!safe.toLowerCase().endsWith('.cube')) safe = '$safe.cube';
    final stamp = DateTime.now().millisecondsSinceEpoch;
    // The first free name in the stamp's family: the plain stamped
    // name, then _2, _3, ... should a same-millisecond import of
    // the same-named file already sit there.
    var stored = File('${dir.path}/lut_${stamp}_$safe');
    var attempt = 2;
    while (await stored.exists()) {
      stored = File('${dir.path}/lut_${stamp}_${attempt}_$safe');
      attempt++;
    }
    // The copy itself: bytes only — the picked file stays as it was.
    await File(sourcePath).copy(stored.path);
    // The path the project keeps from here on.
    return stored.path;
  }
}
