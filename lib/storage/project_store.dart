// project_store.dart — the ORIGINAL single-project save, and the
// home of the lenient decode every save reader shares.
//
// The app used to hold exactly one project: the editor's auto-save
// wrote it under one key ("project.current") and the next launch
// resumed it, so closing the app never lost work (the "Where were
// we?" lesson from the owner's video analyses). The app-shell wave
// replaced that with the project LIBRARY
// (storage/project_library.dart) — many named projects, the
// editor's saves landing in the open project's own slot — and the
// library migrates this key's save into itself on first read.
//
// What still lives here, and why:
//   * decodeSavedProject — THE lenient decode of a saved project's
//     JSON, shared by this store, the library's per-project loads
//     and its migration: anything unreadable (damaged JSON, a
//     field of the wrong shape) reads as "no project", NEVER as a
//     crash, and clips whose source files have been deleted from
//     the phone drop out (if every clip is gone the project still
//     comes back with its settings and an empty timeline).
//   * the small save/load/clear store over the legacy key itself,
//     kept so the migration's source has one honest reader and
//     its behaviour stays pinned by project_store_test.dart.
// Nothing in the app writes the legacy key any more, and neither
// the Settings screen nor the data export reads it — both read
// the library, so what they report is real.

import 'dart:convert';
import 'dart:io';

import '../account/key_value_store.dart';
import '../models/project.dart';

// Saves and loads the open project over a KeyValueStore.
class ProjectStore {
  // The key-value store the save lives in.
  final KeyValueStore _kv;

  ProjectStore(this._kv);

  // The one key the current project is saved under.
  static const String _projectKey = 'project.current';

  // Writes [project] as the current save, replacing the old one.
  Future<void> save(Project project) async {
    await _kv.setString(_projectKey, jsonEncode(project.toJson()));
  }

  // Reads the saved project back, or null when there is nothing
  // usable to resume: no save, unreadable JSON, or a save whose
  // shape no longer parses. Never throws.
  Future<Project?> load() async {
    // The raw saved string (null = never saved).
    final raw = await _kv.getString(_projectKey);
    if (raw == null) return null;
    // The lenient decode below does the rest (never throws).
    return decodeSavedProject(raw);
  }

  // Decodes one saved project's JSON text into a Project, the
  // lenient way every reader of a save shares (this store's load,
  // and the project library's per-project loads and migration):
  // unreadable text reads as null, NEVER as a crash, and clips
  // whose source file no longer exists on disk are dropped — a
  // deleted video can never be edited or exported again, and
  // keeping it would only break the resume. The settings and any
  // surviving clips carry on untouched.
  static Project? decodeSavedProject(String raw) {
    try {
      // Decode and rebuild the project value.
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final project =
          Project.fromJson(decoded.cast<String, dynamic>());
      // Drop clips whose source file no longer exists on disk.
      final kept = [
        for (final clip in project.clips)
          if (File(clip.sourcePath).existsSync()) clip,
      ];
      // Nothing dropped: hand the project back exactly as saved.
      if (kept.length == project.clips.length) return project;
      // Something dropped: same project, surviving clips only
      // (possibly none — settings with an empty timeline).
      return project.copyWith(clips: kept);
    } catch (_) {
      // Any failure at all — bad JSON, a wrong field type — means
      // "no project in this save", never a crash.
      return null;
    }
  }

  // Removes the save (the next load then reads as no project).
  Future<void> clear() async {
    await _kv.remove(_projectKey);
  }

  // How much room the legacy save takes, in bytes: the stored
  // JSON string's UTF-8 length. Zero when nothing is saved. Kept
  // for this store's own tests — the Settings Storage row now
  // measures the LIBRARY (ProjectLibrary.totalSizeBytes), which
  // is where the user's projects actually live.
  Future<int> savedSizeBytes() async {
    // The raw saved string (null = never saved).
    final raw = await _kv.getString(_projectKey);
    if (raw == null) return 0;
    return utf8.encode(raw).length;
  }

  // The legacy save's raw JSON string, exactly as stored (null
  // when nothing is saved). Kept for this store's own tests — the
  // data export (account/data_export) now summarises the project
  // LIBRARY instead of embedding one save verbatim.
  Future<String?> savedProjectJson() async {
    return _kv.getString(_projectKey);
  }
}
