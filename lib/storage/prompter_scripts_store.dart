// prompter_scripts_store.dart — the Teleprompter's script
// shelf (wave 72): the user's saved scripts and the
// reading settings, kept over the same KeyValueStore every
// other small save in the app uses (the My Setups store's
// pattern, mirrored).
//
// The shelf is shared across projects — a script is read
// in front of the camera, not tied to one project — and
// it lists NEWEST-TOUCHED first: opening or saving a
// script stands it at the top, so the script in use is
// always the first one the library shows.
//
// THE CAP RULE matches My Setups, on purpose: a script is
// hand-written work, so the shelf NEVER evicts silently.
// When it is full, addScript keeps the shelf exactly as
// it stands and the library screen says the shelf is full
// and a script must be deleted first. What the store
// enforces and what the user reads can never drift
// apart: both quote [maxScripts].
//
// The reading settings (PrompterSettings) live under
// their own key in the same store: the record screen's
// speed, text size and last-opened script survive app
// restarts, which is the brief's floor for the wave —
// and the shelf itself does too, being the same store.

import 'dart:convert';

import '../account/key_value_store.dart';
import '../models/prompter_script.dart';

// The Teleprompter script shelf itself: load / add /
// update / remove over a KeyValueStore, capped, newest
// first, plus the reading settings' load and save.
class PrompterScriptsStore {
  // The key-value store the shelf and settings live in.
  final KeyValueStore _kv;

  PrompterScriptsStore(this._kv);

  // The one key the shelf is saved under.
  static const String scriptsKey = 'prompter.scripts';

  // The one key the reading settings are saved under.
  static const String settingsKey = 'prompter.settings';

  // How many scripts the shelf keeps. The library prints
  // this number, so what the store enforces and what the
  // user reads can never drift apart.
  static const int maxScripts = 30;

  // Reads the whole shelf back, newest-touched first (the
  // saved order — every write below keeps it so). A
  // missing save, an unreadable one, and individual
  // damaged entries all read as "fewer scripts" — never
  // as a crash (the setups store's habit).
  Future<List<PrompterScript>> load() async {
    // The raw saved string (null = never saved a script).
    final raw = await _kv.getString(scriptsKey);
    if (raw == null) return const [];
    try {
      // The saved value must be a JSON list.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      // Each entry parses leniently; the damaged ones drop
      // out (the null-aware element keeps only sound ones).
      return [
        for (final entry in decoded) ?PrompterScript.tryParse(entry),
      ];
    } catch (_) {
      // Unreadable JSON reads as an empty shelf, never a
      // crash.
      return const [];
    }
  }

  // Saves the shelf (the whole list, in shelf order) as
  // one JSON string under the shelf's key.
  Future<void> _saveAll(List<PrompterScript> scripts) async {
    await _kv.setString(
      scriptsKey,
      jsonEncode([for (final script in scripts) script.toJson()]),
    );
  }

  // Adds a NEW script at the FRONT of the shelf (it is by
  // definition the newest-touched) and returns the shelf
  // as it now stands. When the shelf is already at the
  // cap, the shelf is returned UNCHANGED — no insert, no
  // eviction (the cap rule in the header: the library's
  // save flow checks the count first and says the shelf
  // is full; this refusal is the backstop that makes a
  // silent loss impossible even if a caller forgets).
  Future<List<PrompterScript>> addScript(PrompterScript script) async {
    // The shelf as it stands (copied — a load may hand
    // back a const empty list).
    final scripts = [...await load()];
    // Full: keep everything exactly as it stands.
    if (scripts.length >= maxScripts) return scripts;
    // Room: the new script goes in front.
    scripts.insert(0, script);
    // Persist and hand back the shelf as saved.
    await _saveAll(scripts);
    return scripts;
  }

  // Saves an EDITED script (matched by id): the edited
  // copy takes the FRONT of the shelf — an edit is a
  // touch, and the shelf is newest-touched first — and
  // the shelf as it now stands is returned. Updating a
  // script that is not there changes nothing.
  Future<List<PrompterScript>> updateScript(PrompterScript script) async {
    // The shelf as it stands (copied, as in addScript).
    final scripts = [...await load()];
    // The script's place, if it stands on the shelf.
    final index = scripts.indexWhere((entry) => entry.id == script.id);
    if (index < 0) return scripts;
    // Out with the old copy, in with the edited one at
    // the front, persist, hand back the shelf as saved.
    scripts.removeAt(index);
    scripts.insert(0, script);
    await _saveAll(scripts);
    return scripts;
  }

  // Stands an existing script at the FRONT of the shelf
  // without changing its words: opening a script for
  // recording is a touch (the record screen calls this),
  // so the next visit finds it first. The moved copy
  // carries [nowMs] as its stamp. A script that is not
  // there changes nothing.
  Future<List<PrompterScript>> touchScript(String id, int nowMs) async {
    // The shelf as it stands (copied, as in addScript).
    final scripts = [...await load()];
    // The script's place, if it stands on the shelf.
    final index = scripts.indexWhere((entry) => entry.id == id);
    if (index < 0) return scripts;
    // Move it to the front with its fresh stamp, persist,
    // and hand back the shelf as saved.
    final moved = scripts.removeAt(index).copyWith(updatedAtMs: nowMs);
    scripts.insert(0, moved);
    await _saveAll(scripts);
    return scripts;
  }

  // Removes the script with [id] and returns the shelf as
  // it now stands. Removing a script that is not there
  // changes nothing.
  Future<List<PrompterScript>> removeScript(String id) async {
    // The shelf as it stands (copied, as in addScript).
    final scripts = [...await load()];
    // Drop every entry with this id (ids are unique by
    // minting, so at most one can stand).
    scripts.removeWhere((entry) => entry.id == id);
    // Persist and hand back the shelf as saved.
    await _saveAll(scripts);
    return scripts;
  }

  // Reads the reading settings back. A missing or damaged
  // save answers the defaults (PrompterSettings.fromJson
  // is lenient by contract) — the settings can never lock
  // the user out of the prompter.
  Future<PrompterSettings> loadSettings() async {
    // The raw saved string (null = never saved settings).
    final raw = await _kv.getString(settingsKey);
    if (raw == null) return const PrompterSettings();
    try {
      return PrompterSettings.fromJson(jsonDecode(raw));
    } catch (_) {
      // Unreadable JSON reads as the defaults.
      return const PrompterSettings();
    }
  }

  // Saves the reading settings as one JSON string under
  // their own key.
  Future<void> saveSettings(PrompterSettings settings) async {
    await _kv.setString(settingsKey, jsonEncode(settings.toJson()));
  }

  // Mints the id a new script is saved under: the save
  // moment's stamp plus a counter against same-moment
  // mints, so ids are unique and roughly time-ordered
  // without any random source (the app's id habit — see
  // the project library's ids). [existing] is the shelf
  // as it stands, checked so a mint can never collide
  // with a script already kept.
  static String mintId(int nowMs, List<PrompterScript> existing) {
    // The base id: the moment itself.
    var candidate = 'script-$nowMs';
    // Walk a counter until the id stands free.
    var counter = 2;
    while (existing.any((script) => script.id == candidate)) {
      candidate = 'script-$nowMs-$counter';
      counter++;
    }
    return candidate;
  }
}
