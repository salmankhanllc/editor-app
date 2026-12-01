// my_sounds_store.dart — "My Sounds": the user's OWN audio
// files, imported into the sound-effects library (wave 70).
//
// A picked file's path is NOT safe to keep: on Android the
// picker hands out a path into a cache the system (or the
// providing app) may clear. So adding a sound COPIES the file
// into an sfx/custom folder inside the app's private files
// directory (the folder that survives until the app itself is
// removed), and the library keeps THAT path — the My Stickers
// shelf's rule (storage/my_stickers_store.dart), carried to
// sounds. The original file is never touched, and a built-in
// effect's render is never written over: customs live in
// their own subfolder, apart from the synthesised cache.
//
// The shelf itself is a list of entries (stored path, display
// name, duration) saved as one JSON string over the same
// KeyValueStore every other small save in the app uses. It is
// capped at 24 sounds, and the cap is printed in the library:
// when a 25th sound is added, the OLDEST one leaves the shelf
// and its copy is deleted — a stated rule, never a silent
// surprise (the stickers cap's rule). Removing an entry
// deletes only the library's copy: a project that already
// placed the sound keeps its own placed copy (see
// engine/sfx_service.dart's copyForProject), so a removal can
// never break a project.
//
// The files directory's path comes from the platform side
// (the "editor/storage" channel in MainActivity), the
// stickers pattern exactly; the resolver is injectable so the
// whole store — copy, cap, delete — is testable in pure Dart
// against a scratch folder.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../account/key_value_store.dart';

// One sound on the My Sounds shelf: where its copy lives,
// the name the user knows it by, and how long it runs.
class MySoundEntry {
  // The stored copy's full path (inside <filesDir>/sfx/
  // custom/).
  final String path;

  // The display name — the picked file's own name.
  final String name;

  // How long the sound runs (probed at import time by the
  // caller, which owns the media probe).
  final Duration duration;

  const MySoundEntry({
    required this.path,
    required this.name,
    required this.duration,
  });

  // This entry as a plain JSON map for the shelf's save.
  Map<String, dynamic> toJson() {
    return {
      'path': path,
      'name': name,
      'durationUs': duration.inMicroseconds,
    };
  }

  // Rebuilds an entry from its toJson map, or returns null
  // when the saved shape is not one (a hand-damaged save
  // loses the entry, never the whole shelf).
  static MySoundEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    // The three facts, each of its own kind.
    final path = raw['path'];
    final name = raw['name'];
    final durationUs = raw['durationUs'];
    if (path is! String || path.isEmpty) return null;
    if (name is! String || name.isEmpty) return null;
    if (durationUs is! num) return null;
    return MySoundEntry(
      path: path,
      name: name,
      duration: Duration(microseconds: durationUs.toInt()),
    );
  }

  // Two entries are the same entry when every fact matches.
  @override
  bool operator ==(Object other) =>
      other is MySoundEntry &&
      other.path == path &&
      other.name == name &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(path, name, duration);
}

// What every My Sounds shelf must be able to do.
abstract class MySoundsStore {
  // The shelf as it stands: the entries, newest first. An
  // unreadable save reads as an empty shelf, never a crash
  // (the stickers shelf's habit).
  Future<List<MySoundEntry>> load();

  // Copies the picked file at [sourcePath] into the app's
  // own sound storage, puts the copy at the FRONT of the
  // shelf (newest first, the cap enforced — the oldest copy
  // leaves and is deleted past it), and returns the shelf as
  // it now stands. [displayName] is the picked file's name
  // and [duration] its probed length. Throws with the real
  // reason when the copy cannot be made.
  Future<List<MySoundEntry>> add(
    String sourcePath,
    String displayName,
    Duration duration,
  );

  // Removes the entry at [storedPath] from the shelf and
  // deletes its library copy, returning the shelf as it now
  // stands. Removing a path that is not on the shelf changes
  // nothing (and deletes nothing). Projects that placed the
  // sound keep their own copies — see the header.
  Future<List<MySoundEntry>> remove(String storedPath);
}

// The production shelf: copies into <files dir>/sfx/custom/,
// the entry list over a KeyValueStore.
class AppMySoundsStore implements MySoundsStore {
  // The string store the shelf's entry list lives in.
  final KeyValueStore _kv;

  // The platform channel that answers the app's files
  // directory. The name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The files-directory answer, injected by tests (null = ask
  // the platform, with the stickers importer's temp fallback).
  final Future<String?> Function()? _filesDirOverride;

  AppMySoundsStore(
    this._kv, {
    Future<String?> Function()? filesDirPath,
  }) : _filesDirOverride = filesDirPath;

  // The one key the shelf's entry list is saved under.
  static const String soundsKey = 'sfx.mine';

  // How many sounds the shelf keeps. The library prints this
  // number, so what the store enforces and what the user
  // reads can never drift apart (the stickers cap's habit).
  static const int maxSounds = 24;

  // The app's private files directory: the injected answer
  // when there is one (tests), the platform's otherwise.
  // Returns null when the platform cannot answer — the
  // import then falls back to the system temp directory, the
  // stickers importer's habit: a copy that lands in temp
  // still works today, it just is not promised the files
  // directory's permanence.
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
  Future<List<MySoundEntry>> load() async {
    // The raw saved string (null = never added a sound).
    final raw = await _kv.getString(soundsKey);
    if (raw == null) return const [];
    try {
      // The saved value must be a JSON list of entry maps;
      // anything else in it is skipped, never fatal.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      // The entries that still read as entries (a damaged one
      // is skipped, never fatal).
      final entries = <MySoundEntry>[];
      for (final rawEntry in decoded) {
        final entry = MySoundEntry.fromJson(rawEntry);
        if (entry != null) entries.add(entry);
      }
      return entries;
    } catch (_) {
      // Unreadable JSON reads as an empty shelf, never a crash.
      return const [];
    }
  }

  // Saves the shelf (the whole entry list, newest first) as
  // one JSON string under the shelf's key.
  Future<void> _saveAll(List<MySoundEntry> entries) async {
    await _kv.setString(
      soundsKey,
      jsonEncode([for (final entry in entries) entry.toJson()]),
    );
  }

  // Deletes one stored copy, best-effort: a copy that is
  // already gone (or cannot be removed) is not an error — the
  // shelf has already let it go.
  Future<void> _deleteCopy(String storedPath) async {
    try {
      final file = File(storedPath);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Best-effort only (see above).
    }
  }

  // Copies the picked file into the custom-sounds folder and
  // returns the STORED copy's path (the stickers importer's
  // naming: sanitised display name, millisecond prefix, first
  // free name in the stamp's family — imports never overwrite
  // each other, and never a built-in render: those live
  // outside this subfolder).
  Future<String> _importCopy(String sourcePath, String displayName) async {
    // Where custom copies live: the app's files directory
    // when the platform names it, the system temp directory
    // otherwise.
    final base = await _filesDirPath() ?? Directory.systemTemp.path;
    // The custom folder inside the sfx folder, created on
    // first import.
    final dir = Directory('$base/sfx/custom');
    await dir.create(recursive: true);
    // The stored file's name: the picked name pinned to
    // characters that are safe in every path (the original
    // may hold spaces or punctuation the file system
    // dislikes).
    final safe = displayName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    // The first free name in the stamp's family: the plain
    // stamped name, then _2, _3, ... should a same-millisecond
    // import of the same-named file already sit there.
    var stored = File('${dir.path}/sound_${stamp}_$safe');
    var attempt = 2;
    while (await stored.exists()) {
      stored = File('${dir.path}/sound_${stamp}_${attempt}_$safe');
      attempt++;
    }
    // The copy itself: bytes only — the picked file stays as
    // it was.
    await File(sourcePath).copy(stored.path);
    // The path the shelf keeps from here on.
    return stored.path;
  }

  @override
  Future<List<MySoundEntry>> add(
    String sourcePath,
    String displayName,
    Duration duration,
  ) async {
    // The copy first: if it cannot be made, the shelf is
    // untouched and the real reason travels up.
    final storedPath = await _importCopy(sourcePath, displayName);
    // The shelf as it stands (copied — a load may hand back a
    // const empty list), with the new entry in front.
    final entries = [...await load()];
    entries.insert(
      0,
      MySoundEntry(path: storedPath, name: displayName, duration: duration),
    );
    // Enforce the cap from the end (the oldest copies live
    // there): they leave the shelf AND their copies are
    // deleted, so the folder never grows past the shelf it
    // serves.
    if (entries.length > maxSounds) {
      final evicted = entries.sublist(maxSounds);
      entries.removeRange(maxSounds, entries.length);
      for (final old in evicted) {
        await _deleteCopy(old.path);
      }
    }
    // Persist and hand back the shelf as saved.
    await _saveAll(entries);
    return entries;
  }

  @override
  Future<List<MySoundEntry>> remove(String storedPath) async {
    // The shelf as it stands (copied, as in add).
    final entries = [...await load()];
    // Not on the shelf: nothing changes, nothing is deleted.
    if (!entries.any((entry) => entry.path == storedPath)) {
      return entries;
    }
    // Drop it, delete its library copy, persist, and hand
    // back the shelf as saved. (A project's placed copy of
    // the same sound is a different file and is untouched.)
    entries.removeWhere((entry) => entry.path == storedPath);
    await _deleteCopy(storedPath);
    await _saveAll(entries);
    return entries;
  }
}
