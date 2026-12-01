// my_stickers_store.dart — "My Stickers": the user's OWN photos,
// imported as stickers (wave 39).
//
// A picked photo's path is NOT safe to keep: on Android the
// picker hands out a path into a cache the system (or the
// providing app) may clear, and the project would be left
// pointing at a sticker that no longer exists. So adding a
// sticker COPIES the photo into a "stickers" folder inside the
// app's private files directory (the folder that survives until
// the app itself is removed), and everything — the shelf, the
// project — keeps THAT path. The original photo is never
// touched. This is the LUT importer's rule (storage/
// lut_store.dart), carried to a whole shelf.
//
// The shelf itself is a list of stored paths, newest first,
// saved as one JSON string over the same KeyValueStore every
// other small save in the app uses (the My Looks shelf's home).
// It is capped at 24 stickers, and the cap is printed in the
// panels that show the shelf: when a 25th sticker is added, the
// OLDEST one leaves the shelf and its copy is deleted — a
// stated rule, never a silent surprise (the looks cap's rule).
//
// The files directory's path comes from the platform side (the
// "editor/storage" channel in MainActivity — Context.getFilesDir
// on Android), the LUT importer's pattern exactly; the resolver
// is injectable so the whole store — copy, cap, delete — is
// testable in pure Dart against a scratch folder, with no
// platform channel involved.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../account/key_value_store.dart';

// What every My Stickers shelf must be able to do.
abstract class MyStickersStore {
  // The shelf as it stands: the stored copies' paths, newest
  // first. An unreadable save reads as an empty shelf, never a
  // crash (the looks shelf's habit).
  Future<List<String>> load();

  // Copies the picked photo at [sourcePath] into the app's own
  // sticker storage, puts the copy at the FRONT of the shelf
  // (newest first, the cap enforced — the oldest copy leaves and
  // is deleted past it), and returns the shelf as it now
  // stands. [displayName] is the picked file's name — the stored
  // copy keeps a sanitised form of it, so the stored path still
  // says which photo it is. Throws with the real reason when
  // the copy cannot be made.
  Future<List<String>> add(String sourcePath, String displayName);

  // Removes [storedPath] from the shelf and deletes its copy,
  // returning the shelf as it now stands. Removing a path that
  // is not on the shelf changes nothing (and deletes nothing).
  Future<List<String>> remove(String storedPath);
}

// The production shelf: copies into <files dir>/stickers/, the
// path list over a KeyValueStore.
class AppMyStickersStore implements MyStickersStore {
  // The string store the shelf's path list lives in.
  final KeyValueStore _kv;

  // The platform channel that answers the app's files directory.
  // The name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The files-directory answer, injected by tests (null = ask
  // the platform, with the LUT importer's temp fallback).
  final Future<String?> Function()? _filesDirOverride;

  AppMyStickersStore(
    this._kv, {
    Future<String?> Function()? filesDirPath,
  }) : _filesDirOverride = filesDirPath;

  // The one key the shelf's path list is saved under.
  static const String stickersKey = 'stickers.mine';

  // How many stickers the shelf keeps. The panels print this
  // number, so what the store enforces and what the user reads
  // can never drift apart (the looks cap's habit).
  static const int maxStickers = 24;

  // The app's private files directory: the injected answer when
  // there is one (tests), the platform's otherwise. Returns
  // null when the platform cannot answer (a non-Android build,
  // a channel error) — the import then falls back to the system
  // temp directory, the LUT importer's habit: a copy that lands
  // in temp still works today, it just is not promised the
  // files directory's permanence.
  Future<String?> _filesDirPath() async {
    // The injected answer wins (tests).
    if (_filesDirOverride != null) return _filesDirOverride();
    try {
      return await _channel.invokeMethod<String>('filesDirPath');
    } catch (_) {
      // No answer is not fatal: the import falls back (above).
      return null;
    }
  }

  @override
  Future<List<String>> load() async {
    // The raw saved string (null = never added a sticker).
    final raw = await _kv.getString(stickersKey);
    if (raw == null) return const [];
    try {
      // The saved value must be a JSON list of path strings;
      // anything else in it is skipped, never fatal.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final entry in decoded)
          if (entry is String && entry.isNotEmpty) entry,
      ];
    } catch (_) {
      // Unreadable JSON reads as an empty shelf, never a crash.
      return const [];
    }
  }

  // Saves the shelf (the whole path list, newest first) as one
  // JSON string under the shelf's key.
  Future<void> _saveAll(List<String> paths) async {
    await _kv.setString(stickersKey, jsonEncode(paths));
  }

  // Deletes one stored copy, best-effort: a copy that is already
  // gone (or cannot be removed) is not an error — the shelf has
  // already let it go.
  Future<void> _deleteCopy(String storedPath) async {
    try {
      final file = File(storedPath);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Best-effort only (see above).
    }
  }

  // Copies the picked photo into the stickers folder and
  // returns the STORED copy's path (the LUT importer's naming:
  // sanitised display name, millisecond prefix, first free name
  // in the stamp's family — imports never overwrite each other).
  Future<String> _importCopy(String sourcePath, String displayName) async {
    // Where sticker copies live: the app's files directory when
    // the platform names it, the system temp directory otherwise.
    final base = await _filesDirPath() ?? Directory.systemTemp.path;
    // The stickers folder inside it, created on first import.
    final dir = Directory('$base/stickers');
    await dir.create(recursive: true);
    // The stored file's name: the picked name pinned to
    // characters that are safe in every path (the original may
    // hold spaces or punctuation the file system dislikes).
    final safe = displayName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    // The first free name in the stamp's family: the plain
    // stamped name, then _2, _3, ... should a same-millisecond
    // import of the same-named file already sit there.
    var stored = File('${dir.path}/sticker_${stamp}_$safe');
    var attempt = 2;
    while (await stored.exists()) {
      stored = File('${dir.path}/sticker_${stamp}_${attempt}_$safe');
      attempt++;
    }
    // The copy itself: bytes only — the picked photo stays as
    // it was.
    await File(sourcePath).copy(stored.path);
    // The path the shelf and the project keep from here on.
    return stored.path;
  }

  @override
  Future<List<String>> add(String sourcePath, String displayName) async {
    // The copy first: if it cannot be made, the shelf is
    // untouched and the real reason travels up.
    final storedPath = await _importCopy(sourcePath, displayName);
    // The shelf as it stands (copied — a load may hand back a
    // const empty list), with the new copy in front.
    final paths = [...await load()];
    paths.insert(0, storedPath);
    // Enforce the cap from the end (the oldest copies live
    // there): they leave the shelf AND their copies are deleted,
    // so the folder never grows past the shelf it serves.
    if (paths.length > maxStickers) {
      final evicted = paths.sublist(maxStickers);
      paths.removeRange(maxStickers, paths.length);
      for (final old in evicted) {
        await _deleteCopy(old);
      }
    }
    // Persist and hand back the shelf as saved.
    await _saveAll(paths);
    return paths;
  }

  @override
  Future<List<String>> remove(String storedPath) async {
    // The shelf as it stands (copied, as in add).
    final paths = [...await load()];
    // Not on the shelf: nothing changes, nothing is deleted.
    if (!paths.contains(storedPath)) return paths;
    // Drop it, delete its copy, persist, and hand back the
    // shelf as saved.
    paths.remove(storedPath);
    await _deleteCopy(storedPath);
    await _saveAll(paths);
    return paths;
  }
}
