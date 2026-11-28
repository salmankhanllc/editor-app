// project_store.dart — the project auto-save: the project currently
// open in the editor, written to the phone on every edit and read
// back on the next launch, so closing the app never loses work
// (the "Where were we?" lesson from the owner's video analyses).
//
// The whole project — clips, trims, speeds, filter, transition,
// title, audio — travels as ONE JSON string under one key of the
// shared key-value store (see account/key_value_store.dart), in the
// shape Project.toJson produces.
//
// Loading is defensive by design: anything unreadable (no save yet,
// damaged JSON, a field of the wrong shape) reads as "no project",
// NEVER as a crash — the app then simply starts fresh. Clips whose
// source files have been deleted from the phone since the save are
// dropped on load; if every clip is gone the project still comes
// back with its settings and an empty timeline.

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
    try {
      // The raw saved string (null = never saved).
      final raw = await _kv.getString(_projectKey);
      if (raw == null) return null;
      // Decode and rebuild the project value.
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final project =
          Project.fromJson(decoded.cast<String, dynamic>());
      // Drop clips whose source file no longer exists on disk —
      // a deleted video can never be edited or exported again, and
      // keeping it would only break the resume. The settings and
      // any surviving clips carry on untouched.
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
      // Any failure at all — bad JSON, a wrong field type, a store
      // error — means "no project to resume", never a crash.
      return null;
    }
  }

  // Removes the save (the next load then reads as no project).
  Future<void> clear() async {
    await _kv.remove(_projectKey);
  }
}
