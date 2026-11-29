// project_library.dart — the project library: ALL the user's
// projects, not just the one that used to auto-save on its own.
//
// Until the app-shell wave the app held exactly ONE project: the
// editor's auto-save wrote it under a single key and the next
// launch resumed it. (project_store.dart still holds the shared
// lenient decode every save reader uses; the Settings screen's
// storage row and the data export read THIS library, so what they
// report is the projects the user actually has.)
// A professional editor keeps a LIBRARY of projects instead —
// CapCut's Library tab and Edits' Projects screen both work this
// way — so this store keeps:
//
//   * an INDEX under one key: a JSON list of small summaries
//     {id, name, createdAt, updatedAt}, and
//   * one PAYLOAD per project under its own key: the project's
//     JSON, in exactly the shape Project.toJson produces.
//
// The shell lists the summaries; opening one loads its payload
// through the same lenient decode the old store used (see
// ProjectStore.decodeSavedProject): unreadable saves read as
// "no project", clips whose files were deleted from the phone
// drop out, and nothing here ever throws into the UI.
//
// MIGRATION: the first time the library is read on a phone that
// still holds the old single save (key "project.current"), that
// save BECOMES a library project named "My Project" and the old
// key is removed — the user's work moves, nothing is lost, and
// there is only ever one source of truth afterwards.

import 'dart:convert';
import 'dart:math';

import '../account/key_value_store.dart';
import '../models/project.dart';
import 'project_store.dart';

// One project's place in the library: its identity and its dates,
// without the (much bigger) project payload itself. The shell's
// lists and cards are built from these.
class ProjectSummary {
  // The project's unique id (also its payload key's suffix).
  final String id;

  // The name the user sees in the lists ("My Project" until they
  // rename it from the Library tab's menu).
  final String name;

  // When the project was created.
  final DateTime createdAt;

  // When the project last changed (creation, an auto-save from
  // the editor, a rename, a duplication's source read does NOT
  // count — only writes to THIS project move its date).
  final DateTime updatedAt;

  const ProjectSummary({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
  });

  // A copy with the given fields replaced (rename and the
  // updatedAt bump on save build their new summary this way).
  ProjectSummary copyWith({String? name, DateTime? updatedAt}) {
    return ProjectSummary(
      id: id,
      name: name ?? this.name,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  // This summary as a JSON map for the stored index. Dates ride
  // as milliseconds since the epoch: compact, unambiguous, and
  // immune to time-zone string formats.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  // A summary back from its JSON map. Missing/wrong-typed fields
  // read as harmless defaults, so one damaged index entry can
  // never crash the library — it just sorts oddly until rewritten.
  factory ProjectSummary.fromJson(Map<String, dynamic> json) {
    // One date field, read defensively (0 = the epoch).
    int millis(Object? value) => value is num ? value.toInt() : 0;
    return ProjectSummary(
      id: json['id'] is String ? json['id'] as String : '',
      name: json['name'] is String ? json['name'] as String : 'My Project',
      createdAt:
          DateTime.fromMillisecondsSinceEpoch(millis(json['createdAt'])),
      updatedAt:
          DateTime.fromMillisecondsSinceEpoch(millis(json['updatedAt'])),
    );
  }
}

// The library itself: CRUD over a KeyValueStore.
class ProjectLibrary {
  // The key-value store the index and the payloads live in.
  final KeyValueStore _kv;

  ProjectLibrary(this._kv);

  // The one key the index (the list of summaries) is saved under.
  static const String _indexKey = 'projects.index';

  // The key the pre-library app saved its single project under —
  // read once, by the migration, and then removed.
  static const String _legacyKey = 'project.current';

  // The key one project's payload is saved under.
  static String _payloadKey(String id) => 'project.$id';

  // A random source for project ids (ids only need to be unique
  // on this phone, not unguessable — but unique they must be).
  static final Random _random = Random();

  // A fresh project id: the current time in base-36 plus random
  // digits, so two projects created in the same millisecond still
  // never share an id.
  static String _newId() {
    // The time half: when this id was minted.
    final time = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    // The random half: insurance against same-microsecond twins.
    final random = _random.nextInt(1 << 32).toRadixString(36);
    return 'p$time-$random';
  }

  // ---- the index ------------------------------------------------

  // Reads the index entries, in stored order. A missing or damaged
  // index reads as an empty library — never as a crash.
  Future<List<ProjectSummary>> _readIndex() async {
    // The raw JSON string (null = no library yet).
    final raw = await _kv.getString(_indexKey);
    if (raw == null) return [];
    try {
      // The index must be a JSON array of objects; anything else
      // is treated as "no projects" rather than an exception.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(ProjectSummary.fromJson)
          // An entry with no id can never be opened; drop it.
          .where((summary) => summary.id.isNotEmpty)
          .toList();
    } on FormatException {
      return [];
    }
  }

  // Writes the whole index back as one JSON string.
  Future<void> _writeIndex(List<ProjectSummary> entries) async {
    // Encode each summary, then the list itself.
    final raw = jsonEncode(entries.map((e) => e.toJson()).toList());
    await _kv.setString(_indexKey, raw);
  }

  // ---- migration --------------------------------------------------

  // Moves the pre-library single save into the library, once. Runs
  // at the top of every public read/write: the first call after
  // the upgrade does the move; every later call sees the index
  // exists and does nothing.
  Future<void> _ensureMigrated() async {
    // An index already exists: the library has begun (possibly
    // empty — an empty library is a real state, not a missing one).
    if (await _kv.getString(_indexKey) != null) return;
    // The old single save, if the pre-library app ever wrote one.
    final legacyRaw = await _kv.getString(_legacyKey);
    // Nothing to move: start the library empty.
    if (legacyRaw == null) {
      await _writeIndex(const []);
      return;
    }
    // Decode the old save the lenient way. A save too damaged to
    // decode held nothing the old app could resume either — start
    // empty and leave the legacy key where it is (the Settings
    // screen's saved-project row still reports it truthfully).
    final project = ProjectStore.decodeSavedProject(legacyRaw);
    if (project == null) {
      await _writeIndex(const []);
      return;
    }
    // The move: the save becomes a project named "My Project",
    // its payload stored under its own new key...
    final now = DateTime.now();
    final id = _newId();
    await _kv.setString(_payloadKey(id), jsonEncode(project.toJson()));
    await _writeIndex([
      ProjectSummary(
        id: id,
        name: 'My Project',
        createdAt: now,
        updatedAt: now,
      ),
    ]);
    // ...and the old key goes away, so the moved save can never be
    // mistaken for a second, stale copy of the work.
    await _kv.remove(_legacyKey);
  }

  // ---- public operations ------------------------------------------

  // Every project in the library, NEWEST first (by last change) —
  // the order both the Home recents row and the Library tab show.
  Future<List<ProjectSummary>> list() async {
    await _ensureMigrated();
    // Read, then sort a copy newest-first.
    final entries = await _readIndex();
    entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return entries;
  }

  // Creates a project in the library and returns its summary. The
  // payload is written at once (an empty project unless one is
  // given), so a created project exists in the lists even before
  // its first edit — the way a new CapCut draft exists the moment
  // it is started.
  Future<ProjectSummary> create({
    String name = 'My Project',
    Project? project,
  }) async {
    await _ensureMigrated();
    // The new project's identity and dates.
    final now = DateTime.now();
    final summary = ProjectSummary(
      id: _newId(),
      name: name.trim().isEmpty ? 'My Project' : name.trim(),
      createdAt: now,
      updatedAt: now,
    );
    // Its payload: the given project, or a fresh empty one.
    await _kv.setString(
      _payloadKey(summary.id),
      jsonEncode((project ?? Project.empty()).toJson()),
    );
    // And its place in the index.
    final entries = await _readIndex();
    entries.add(summary);
    await _writeIndex(entries);
    return summary;
  }

  // Loads one project's payload, or null when there is nothing
  // usable: unknown id, missing payload, or a payload too damaged
  // to decode. Never throws (the decode is the lenient shared one).
  Future<Project?> load(String id) async {
    await _ensureMigrated();
    // The raw payload string (null = no such project).
    final raw = await _kv.getString(_payloadKey(id));
    if (raw == null) return null;
    return ProjectStore.decodeSavedProject(raw);
  }

  // Writes one project's payload and moves its updatedAt to now.
  // This is the editor auto-save's target: every committed edit
  // lands here. An id the index does not know is added to it (as
  // "My Project") rather than silently losing the save.
  Future<void> save(String id, Project project) async {
    await _ensureMigrated();
    // The payload itself, written first — it is the substance;
    // the index entry is only its catalogue card.
    await _kv.setString(_payloadKey(id), jsonEncode(project.toJson()));
    // Then the catalogue: bump the entry's date, or add the entry.
    final entries = await _readIndex();
    final index = entries.indexWhere((e) => e.id == id);
    final now = DateTime.now();
    if (index >= 0) {
      entries[index] = entries[index].copyWith(updatedAt: now);
    } else {
      entries.add(ProjectSummary(
        id: id,
        name: 'My Project',
        createdAt: now,
        updatedAt: now,
      ));
    }
    await _writeIndex(entries);
  }

  // Renames one project. An empty name is refused silently (the
  // Library dialog prevents it too) — a project always has a name.
  Future<void> rename(String id, String name) async {
    // The name the project would carry (blank = refuse).
    final clean = name.trim();
    if (clean.isEmpty) return;
    await _ensureMigrated();
    // Rewrite just that entry's name; dates do not move for a
    // rename (the project's content did not change).
    final entries = await _readIndex();
    final index = entries.indexWhere((e) => e.id == id);
    if (index < 0) return;
    entries[index] = entries[index].copyWith(name: clean);
    await _writeIndex(entries);
  }

  // Duplicates one project: a full copy of its payload under a
  // new id, named "<name> copy", created now. Returns the copy's
  // summary, or null when the source has no readable payload.
  Future<ProjectSummary?> duplicate(String id) async {
    await _ensureMigrated();
    // The source must exist in the index to be copied.
    final entries = await _readIndex();
    final index = entries.indexWhere((e) => e.id == id);
    if (index < 0) return null;
    // The payload is copied as the stored TEXT, verbatim — the
    // copy is then exactly the project the source is, with no
    // decode/re-encode round in between that could drop a field.
    final raw = await _kv.getString(_payloadKey(id));
    if (raw == null) return null;
    // The copy's identity and dates.
    final now = DateTime.now();
    final copy = ProjectSummary(
      id: _newId(),
      name: '${entries[index].name} copy',
      createdAt: now,
      updatedAt: now,
    );
    await _kv.setString(_payloadKey(copy.id), raw);
    entries.add(copy);
    await _writeIndex(entries);
    return copy;
  }

  // How much room ALL the saved projects take together, in
  // bytes: the UTF-8 length of every payload added up. The
  // Settings Storage row shows this number next to the project
  // count, so the user can see what their library costs. Zero
  // when the library is empty; a payload that vanished behind
  // the index's back counts as zero, never as an error.
  Future<int> totalSizeBytes() async {
    await _ensureMigrated();
    // Walk the index and add up each payload's stored size.
    var total = 0;
    for (final entry in await _readIndex()) {
      // The payload's raw text (null = missing; counts as 0).
      final raw = await _kv.getString(_payloadKey(entry.id));
      if (raw != null) total += utf8.encode(raw).length;
    }
    return total;
  }

  // Deletes one project: its payload and its index entry. The
  // videos the project USED stay on the phone untouched — a
  // project is only ever a recipe, never the footage itself (the
  // Library tab's delete dialog says exactly this).
  Future<void> delete(String id) async {
    await _ensureMigrated();
    // The payload goes first, then its catalogue card.
    await _kv.remove(_payloadKey(id));
    final entries = await _readIndex();
    entries.removeWhere((e) => e.id == id);
    await _writeIndex(entries);
  }
}
