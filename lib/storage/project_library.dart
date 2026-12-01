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
//     {id, name, createdAt, updatedAt},
//   * one PAYLOAD per project under its own key: the project's
//     JSON, in exactly the shape Project.toJson produces, and
//   * one HISTORY per project under its own key: the project's
//     last few saved moments (timestamped payload copies — the
//     "Attic" the professional editors keep), newest first,
//     capped at a printed limit, restorable in one tap, and
//   * one TAKES list per project under its own key (wave 48):
//     named snapshots ("Take 1", "Take 2", ...) the user saves
//     by hand from the editor and can go back to — the same
//     stored entry shape as a history moment, but its own list
//     and its own cap, so a take is only ever removed by the
//     takes rule, never by an editor visit's automatic moment.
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

// One saved moment in a project's history: WHEN it was kept, WHY
// (the note — who asked for it: leaving the editor, a restore
// about to happen, or the user's own hand), and the project's
// full payload as it stood at that moment. Restoring a moment
// writes its payload back as the project's payload, so a user's
// work survives their own mistakes.
class ProjectHistoryEntry {
  // When this moment was saved.
  final DateTime savedAt;

  // Why this moment exists, in the app's plain words (one of
  // ProjectLibrary's note constants).
  final String note;

  // The project's payload at that moment, as a JSON map in
  // exactly the shape Project.toJson produces — restoring writes
  // this back, verbatim, as the project's stored payload.
  final Map<String, dynamic> projectJson;

  // The payload decoded the lenient way every save reader shares:
  // the History screen's per-moment facts (clip count, total
  // length) come from it, and the fact that it decoded at all is
  // what makes the moment restorable.
  final Project project;

  const ProjectHistoryEntry({
    required this.savedAt,
    required this.note,
    required this.projectJson,
    required this.project,
  });

  // This moment as a JSON map for the stored history list. The
  // date rides as an ISO-8601 string: a history is a thing a
  // person reads, and its stored shape stays human-legible.
  Map<String, dynamic> toJson() => {
        'savedAt': savedAt.toIso8601String(),
        'note': note,
        'project': projectJson,
      };

  // A moment back from its stored JSON, or null when the stored
  // shape is damaged beyond use: not an object, no readable date,
  // no payload object, or a payload the lenient decode refuses.
  // The history reader skips nulls — one corrupt moment can never
  // crash the list or hide the sound ones behind it.
  static ProjectHistoryEntry? tryParse(Object? raw) {
    // The stored moment must be a JSON object.
    if (raw is! Map) return null;
    final json = raw.cast<String, dynamic>();
    // Its date must parse (a moment with no when is no moment).
    final savedAt =
        json['savedAt'] is String ? DateTime.tryParse(json['savedAt'] as String) : null;
    if (savedAt == null) return null;
    // Its payload must be a JSON object...
    if (json['project'] is! Map) return null;
    final projectJson = (json['project'] as Map).cast<String, dynamic>();
    // ...that the shared lenient decode can read (this also drops
    // clips whose files have left the phone, so the moment's
    // stated facts are the facts a restore would actually give).
    final project =
        ProjectStore.decodeSavedProject(jsonEncode(projectJson));
    if (project == null) return null;
    return ProjectHistoryEntry(
      savedAt: savedAt,
      // A missing or damaged note reads as no note, never a crash.
      note: json['note'] is String ? json['note'] as String : '',
      projectJson: projectJson,
      project: project,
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

  // The key one project's history (its saved moments) lives under.
  static String _historyKey(String id) => 'project.$id.history';

  // The key one project's takes (its named snapshots) live
  // under — beside the payload and the history, never inside
  // the payload itself, so the editor's auto-save of the
  // project never drags the snapshots around with it.
  static String _takesKey(String id) => 'project.$id.takes';

  // How many saved moments a project's history keeps. When a new
  // moment arrives past the cap, the OLDEST is dropped — and the
  // History screen prints this number, so the rule is never a
  // silent surprise.
  static const int historyLimit = 10;

  // The note on the moment the editor's close keeps: the project
  // as it stood when this visit opened it, kept once the visit
  // changed anything — "put it back how it was when I opened it".
  static const String noteBeforeVisit = 'From before your last visit';

  // The note on the moment a restore keeps first: the project as
  // it stands just before another moment replaces it, so the
  // restore itself can always be undone from the same list.
  static const String noteBeforeRestore = 'From before a restore';

  // The note on a moment the user kept with their own hand, from
  // the Library menu's "Save this moment".
  static const String noteSavedByHand = 'Saved by hand';

  // How many takes a project keeps. When a new take arrives
  // past the cap, the oldest ordinary take is removed — and
  // the Takes screen prints this number, so the rule is never
  // a silent surprise (the historyLimit habit).
  static const int takesLimit = 10;

  // The shape of an ordinary take's name: "Take " and its
  // number. The automatic takes a restore keeps ("Before going
  // back — ...") never match, which is how the numbering and
  // the cap's eviction tell the two kinds apart.
  static final RegExp _takeNumberPattern = RegExp(r'^Take (\d+)$');

  // The name of the take a restore keeps first: the project as
  // it stands just before a "Go back", stamped with the time
  // of day — "Before going back — 8:41 pm". It is a take like
  // any other: it counts toward the cap, and the user can go
  // back to it in its turn.
  static String beforeGoingBackNote(DateTime when) =>
      'Before going back — ${_plainTime(when)}';

  // One moment's time of day in the app's plain shape
  // ("8:41 pm"): 12-hour clock, padded minutes — the shape the
  // History screen's dates end in (project_history_screen.dart
  // carries the full date version).
  static String _plainTime(DateTime when) {
    // The hour on a 12-hour clock (0 and 12 both read as 12).
    final hour12 = when.hour % 12 == 0 ? 12 : when.hour % 12;
    // Before or after noon.
    final ampm = when.hour < 12 ? 'am' : 'pm';
    // The minutes, always two digits ("8:05 pm", never "8:5 pm").
    final minute = when.minute.toString().padLeft(2, '0');
    return '$hour12:$minute $ampm';
  }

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

  // Loads one project's payload as its raw JSON map — the stored
  // shape itself, not the leniently decoded Project. The project
  // package export reads this: a package must carry the payload
  // as it stands (a clip whose file was deleted from the phone
  // is still NAMED in the package plan, never silently dropped
  // the way the resume decode drops it). Null when there is no
  // payload or it is not a JSON object. Never throws.
  Future<Map<String, dynamic>?> loadPayloadJson(String id) async {
    await _ensureMigrated();
    // The raw payload string (null = no such project).
    final raw = await _kv.getString(_payloadKey(id));
    if (raw == null) return null;
    try {
      // The payload must be a JSON object to be a payload.
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return decoded.cast<String, dynamic>();
    } on FormatException {
      return null;
    }
  }

  // Creates a project from a payload the CALLER builds around
  // the fresh id this method mints — the project package import's
  // shape: the payload's media paths can only be rewritten once
  // the id (and therefore the imported/<id>/ folder) exists, so
  // the library mints the id FIRST, hands it to [buildPayload],
  // and stores what comes back. If the builder throws, nothing
  // is written — no payload, no index entry, no half project.
  Future<ProjectSummary> importProject({
    required String name,
    required Future<Map<String, dynamic>> Function(String newId)
        buildPayload,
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
    // The payload, built around the minted id.
    final payload = await buildPayload(summary.id);
    // Store it, then catalogue it — the create() order.
    await _kv.setString(_payloadKey(summary.id), jsonEncode(payload));
    final entries = await _readIndex();
    entries.add(summary);
    await _writeIndex(entries);
    return summary;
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
  // Only the payload is copied: the copy starts with NO history
  // and NO takes — those are the source's own past, and a fresh
  // project earns its own (wave 48).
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

  // Deletes one project: its payload, its history, its takes
  // and its index entry. The videos the project USED stay on
  // the phone untouched — a project is only ever a recipe,
  // never the footage itself (the Library tab's delete dialog
  // says exactly this, and it still holds: the history and the
  // takes are part of the project, so they go with the project).
  Future<void> delete(String id) async {
    await _ensureMigrated();
    // The payload and its saved versions go first, then its
    // catalogue card.
    await _kv.remove(_payloadKey(id));
    await _kv.remove(_historyKey(id));
    await _kv.remove(_takesKey(id));
    final entries = await _readIndex();
    entries.removeWhere((e) => e.id == id);
    await _writeIndex(entries);
  }

  // ---- the per-project entry lists (history + takes) --------------

  // The stored entry list under [key] as raw JSON maps, in
  // stored order (newest first — the add methods prepend). ONE
  // reader serves both per-project lists (the history and the
  // takes — same entry shape, see ProjectHistoryEntry): a
  // missing key, a damaged string or a non-list reads as no
  // entries; non-object items drop out. Never throws.
  Future<List<Map<String, dynamic>>> _readEntryMaps(String key) async {
    // The raw JSON string (null = no list yet).
    final raw = await _kv.getString(key);
    if (raw == null) return [];
    try {
      // The list must be a JSON array; anything else is "no
      // entries" rather than an exception.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    } on FormatException {
      return [];
    }
  }

  // Writes one per-project entry list back as one JSON string.
  Future<void> _writeEntryMaps(
    String key,
    List<Map<String, dynamic>> maps,
  ) async {
    await _kv.setString(key, jsonEncode(maps));
  }

  // ---- history (the Attic) ---------------------------------------

  // One project's saved moments, NEWEST first — the order the
  // History screen lists them. Corrupt moments are skipped (see
  // ProjectHistoryEntry.tryParse); a project that never had a
  // moment kept lists empty, never an error.
  Future<List<ProjectHistoryEntry>> history(String id) async {
    await _ensureMigrated();
    // Parse each stored moment, dropping the unusable ones.
    return (await _readEntryMaps(_historyKey(id)))
        .map(ProjectHistoryEntry.tryParse)
        .whereType<ProjectHistoryEntry>()
        .toList();
  }

  // Keeps one moment at the FRONT of a project's history: the
  // given payload (a Project.toJson-shaped map), the note saying
  // why, and the time (now, unless a test or a caller says
  // otherwise). The cap applies here: past [historyLimit] the
  // oldest stored moments drop off the end.
  Future<void> addHistoryEntry(
    String id, {
    required Map<String, dynamic> projectJson,
    required String note,
    DateTime? savedAt,
  }) async {
    await _ensureMigrated();
    // The new moment, in the stored entry shape.
    final entry = {
      'savedAt': (savedAt ?? DateTime.now()).toIso8601String(),
      'note': note,
      'project': projectJson,
    };
    // Newest first: the new moment leads, the rest follow.
    final maps = [entry, ...await _readEntryMaps(_historyKey(id))];
    // The cap: only the newest [historyLimit] moments are kept.
    if (maps.length > historyLimit) {
      maps.removeRange(historyLimit, maps.length);
    }
    await _writeEntryMaps(_historyKey(id), maps);
  }

  // Keeps a moment of the project's payload AS IT STANDS NOW,
  // under the given note. Answers false (and keeps nothing) when
  // the project has no stored payload to keep — there is no
  // moment in a project that does not exist.
  Future<bool> snapshotCurrent(String id, {required String note}) async {
    await _ensureMigrated();
    // The payload as stored (null = no such project).
    final raw = await _kv.getString(_payloadKey(id));
    if (raw == null) return false;
    try {
      // The payload must be a JSON object to be kept as a moment.
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      await addHistoryEntry(
        id,
        projectJson: decoded.cast<String, dynamic>(),
        note: note,
      );
      return true;
    } on FormatException {
      return false;
    }
  }

  // Puts one saved moment back: the moment's payload becomes the
  // project's stored payload, and its updatedAt moves to now (it
  // is, after all, the project's newest change). FIRST, the
  // project as it stands is itself kept as a moment (note:
  // [noteBeforeRestore]) — a restore is always itself undoable
  // from the same list. (That pre-restore moment may push the
  // very moment being restored past the cap and off the stored
  // list; the restore still lands, from the moment in hand.)
  // Answers false — and changes nothing — when the index does not
  // know the id: restoring into a deleted project would resurrect
  // it, which no menu offers.
  Future<bool> restoreHistoryEntry(
    String id,
    ProjectHistoryEntry entry,
  ) async {
    await _ensureMigrated();
    // The project must still be in the library to be restored.
    final entries = await _readIndex();
    final index = entries.indexWhere((e) => e.id == id);
    if (index < 0) return false;
    // Keep the present before replacing it (a no-op when there is
    // somehow no payload to keep — the restore still proceeds).
    await snapshotCurrent(id, note: noteBeforeRestore);
    // The moment's payload, written back verbatim — exactly the
    // project the moment holds, with no decode/re-encode round in
    // between that could drop a field.
    await _kv.setString(_payloadKey(id), jsonEncode(entry.projectJson));
    // The catalogue: this restore is the project's newest change.
    entries[index] = entries[index].copyWith(updatedAt: DateTime.now());
    await _writeIndex(entries);
    return true;
  }

  // ---- takes (wave 48) ---------------------------------------------
  //
  // A project's TAKES: named snapshots of the whole project the
  // user saves by hand from the editor ("Take 1 — before the big
  // cut") and can go back to. They are the history machinery's
  // kin — the same stored entry shape (ProjectHistoryEntry), the
  // same lenient parse, the same verbatim-payload restore — kept
  // in their OWN list under their own key, because a take is a
  // promise the history list cannot keep: editor visits add
  // their automatic moments to the history and its cap would
  // quietly evict takes the user saved on purpose. Here, only
  // the takes rule below ever removes a take.

  // One project's takes, NEWEST first — the order the Takes
  // screen lists them. Corrupt takes are skipped (the shared
  // entry parse); a project with no takes kept lists empty,
  // never an error.
  Future<List<ProjectHistoryEntry>> takes(String id) async {
    await _ensureMigrated();
    // Parse each stored take, dropping the unusable ones.
    return (await _readEntryMaps(_takesKey(id)))
        .map(ProjectHistoryEntry.tryParse)
        .whereType<ProjectHistoryEntry>()
        .toList();
  }

  // Keeps one take at the FRONT of a project's takes list: the
  // given payload (a Project.toJson-shaped map), the name it
  // goes under, and the time (now, unless a test or a caller
  // says otherwise). The cap applies here: past [takesLimit]
  // the OLDEST ordinary take is removed — the automatic
  // "Before going back" takes count toward the limit too, and
  // outlive ordinary ones while an ordinary one can be spared
  // (they are the safety net a restore leaves behind); only
  // when no ordinary take older than the new one remains does
  // the oldest entry of all go.
  Future<void> _addTakeEntry(
    String id, {
    required Map<String, dynamic> projectJson,
    required String note,
    DateTime? savedAt,
  }) async {
    await _ensureMigrated();
    // The new take, in the stored entry shape.
    final entry = {
      'savedAt': (savedAt ?? DateTime.now()).toIso8601String(),
      'note': note,
      'project': projectJson,
    };
    // Newest first: the new take leads, the rest follow.
    final maps = [entry, ...await _readEntryMaps(_takesKey(id))];
    // The cap: trim back to the limit, oldest ordinary first.
    while (maps.length > takesLimit) {
      // The oldest ordinary take's place, searched from the
      // end — never the new take itself, at the front.
      var removeAt = -1;
      for (var i = maps.length - 1; i > 0; i--) {
        // This stored entry's name (a damaged one is no take
        // name at all, so it cannot be the ordinary one).
        final name = maps[i]['note'];
        if (name is String && _takeNumberPattern.hasMatch(name)) {
          removeAt = i;
          break;
        }
      }
      // No ordinary take to spare: the oldest entry goes.
      if (removeAt < 0) removeAt = maps.length - 1;
      maps.removeAt(removeAt);
    }
    await _writeEntryMaps(_takesKey(id), maps);
  }

  // Saves a TAKE of the given payload under the next automatic
  // name — "Take 1", "Take 2", ... counting per project. (The
  // editor hands in its LIVE project, so a take is exactly
  // what stands on the timeline.) The numbering continues from
  // the highest number still kept, so deleting a take never
  // makes a later take reuse a surviving take's name. Answers
  // the name the take was saved under, so the caller can say
  // it back to the user.
  Future<String> saveTake(
    String id, {
    required Map<String, dynamic> projectJson,
    DateTime? savedAt,
  }) async {
    await _ensureMigrated();
    // The highest take number still kept on this project.
    var highest = 0;
    for (final take in await takes(id)) {
      // This take's number, when its name carries one.
      final match = _takeNumberPattern.firstMatch(take.note);
      if (match != null) {
        final number = int.parse(match.group(1)!);
        if (number > highest) highest = number;
      }
    }
    // The new take's name: one past the highest kept.
    final name = 'Take ${highest + 1}';
    await _addTakeEntry(
      id,
      projectJson: projectJson,
      note: name,
      savedAt: savedAt,
    );
    return name;
  }

  // Removes ONE take from a project's list: the one matching
  // the given entry's moment and name. (A take has no id of
  // its own; moment + name is its identity — two takes saved
  // in the same millisecond under the same name would be
  // indistinguishable anyway — and only the first match goes.)
  // The project itself is untouched; a take that is not there
  // removes nothing.
  Future<void> deleteTake(String id, ProjectHistoryEntry entry) async {
    await _ensureMigrated();
    // The stored list, newest first.
    final maps = await _readEntryMaps(_takesKey(id));
    // The stored take this entry names (the stamps compare
    // exactly — both sides were written by toIso8601String).
    final stamp = entry.savedAt.toIso8601String();
    final index = maps.indexWhere(
      (map) => map['savedAt'] == stamp && map['note'] == entry.note,
    );
    if (index < 0) return;
    maps.removeAt(index);
    await _writeEntryMaps(_takesKey(id), maps);
  }

  // Puts one take back: the take's payload becomes the
  // project's stored payload, and its updatedAt moves to now.
  // FIRST, the project as it stands is itself kept as a take
  // named "Before going back — <time>", so going back is never
  // a loss: the way back stands in the same list. [currentJson]
  // is the payload to keep when the caller holds a newer one
  // than the store does — the editor hands in its LIVE project,
  // whose last edits may still be on their way through the
  // auto-save; without it, the stored payload is kept. (That
  // pre-restore take may push the very take being restored
  // past the cap and off the list; the restore still lands,
  // from the take in hand — the restoreHistoryEntry habit.)
  // Answers false — and changes nothing — when the index does
  // not know the id: going back into a deleted project would
  // resurrect it, which no screen offers.
  Future<bool> restoreTake(
    String id,
    ProjectHistoryEntry entry, {
    Map<String, dynamic>? currentJson,
    DateTime? savedAt,
  }) async {
    await _ensureMigrated();
    // The project must still be in the library to be restored.
    final entries = await _readIndex();
    final index = entries.indexWhere((e) => e.id == id);
    if (index < 0) return false;
    // The moment of the going-back: the auto take's name and
    // stamp share it.
    final now = savedAt ?? DateTime.now();
    // The present, to be kept before it is replaced: the
    // caller's live payload when one is handed in, otherwise
    // the stored payload read as its raw map.
    var presentJson = currentJson;
    if (presentJson == null) {
      // The stored payload's raw text (null = none stored).
      final raw = await _kv.getString(_payloadKey(id));
      if (raw != null) {
        try {
          // The payload must be a JSON object to be kept.
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            presentJson = decoded.cast<String, dynamic>();
          }
        } on FormatException {
          // A payload too damaged to decode keeps no take.
        }
      }
    }
    // Keep the present as a take (a no-op when there is somehow
    // no payload to keep — the restore still proceeds).
    if (presentJson != null) {
      await _addTakeEntry(
        id,
        projectJson: presentJson,
        note: beforeGoingBackNote(now),
        savedAt: now,
      );
    }
    // The take's payload, written back verbatim — exactly the
    // project the take holds, with no decode/re-encode round
    // in between that could drop a field.
    await _kv.setString(_payloadKey(id), jsonEncode(entry.projectJson));
    // The catalogue: this restore is the project's newest change.
    entries[index] = entries[index].copyWith(updatedAt: DateTime.now());
    await _writeIndex(entries);
    return true;
  }
}
