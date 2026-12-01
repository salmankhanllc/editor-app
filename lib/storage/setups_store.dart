// setups_store.dart — "My Setups": the user's own saved
// look-and-sound setups (models/saved_setup.dart), kept over
// the same KeyValueStore every other small save in the app
// uses (the My Looks store's pattern, mirrored).
//
// The shelf is shared across projects — that is the whole
// point of a setup: save the way one project looks and
// sounds, then set another project up the same way with one
// tap. The shelf is capped at 12 setups, newest first.
//
// THE CAP RULE differs from My Looks on purpose, and the
// difference is stated wherever the shelf is shown: a look
// shelf evicts its oldest past the cap (a printed rule), but
// a setup is a bigger, hand-named thing, so this shelf NEVER
// evicts silently — when it is full, addSetup keeps the shelf
// exactly as it stands and the save flow in the panel says
// the shelf is full and a setup must be deleted first. What
// the store enforces and what the user reads can never drift
// apart: both quote [maxSetups].

import 'dart:convert';

import '../account/key_value_store.dart';
import '../models/saved_setup.dart';

// The My Setups shelf itself: load / add / delete / rename
// over a KeyValueStore, capped, newest first.
class SetupsStore {
  // The key-value store the shelf lives in.
  final KeyValueStore _kv;

  SetupsStore(this._kv);

  // The one key the shelf is saved under.
  static const String setupsKey = 'setups.mine';

  // How many setups the shelf keeps. The panels print this
  // number, so what the store enforces and what the user
  // reads can never drift apart.
  static const int maxSetups = 12;

  // Reads the whole shelf back, newest first. A missing save,
  // an unreadable one, and individual damaged entries all
  // read as "fewer setups" — never as a crash (the looks
  // store's habit).
  Future<List<SavedSetup>> load() async {
    // The raw saved string (null = never saved a setup).
    final raw = await _kv.getString(setupsKey);
    if (raw == null) return const [];
    try {
      // The saved value must be a JSON list.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      // Each entry parses leniently; the damaged ones drop
      // out (the null-aware element keeps only sound parses).
      return [
        for (final entry in decoded) ?SavedSetup.tryParse(entry),
      ];
    } catch (_) {
      // Unreadable JSON reads as an empty shelf, never a crash.
      return const [];
    }
  }

  // Saves the shelf (the whole list, newest first) as one
  // JSON string under the shelf's key.
  Future<void> _saveAll(List<SavedSetup> setups) async {
    await _kv.setString(
      setupsKey,
      jsonEncode([for (final setup in setups) setup.toJson()]),
    );
  }

  // Adds a setup at the FRONT of the shelf (newest first) and
  // returns the shelf as it now stands. When the shelf is
  // already at the cap, the shelf is returned UNCHANGED —
  // no insert, no eviction (the cap rule in the header: the
  // panel's save flow checks the count first and says the
  // shelf is full; this refusal is the backstop that makes a
  // silent loss impossible even if a caller forgets).
  Future<List<SavedSetup>> addSetup(SavedSetup setup) async {
    // The shelf as it stands (copied — a load may hand back a
    // const empty list).
    final setups = [...await load()];
    // Full: keep everything exactly as it stands.
    if (setups.length >= maxSetups) return setups;
    // Room: the new setup goes in front.
    setups.insert(0, setup);
    // Persist and hand back the shelf as saved.
    await _saveAll(setups);
    return setups;
  }

  // Removes the first shelf entry that IS [setup] (same name,
  // same bundle — see SavedSetup.sameSetupAs) and returns the
  // shelf as it now stands. Removing a setup that is not
  // there changes nothing.
  Future<List<SavedSetup>> deleteSetup(SavedSetup setup) async {
    // The shelf as it stands (copied, as in addSetup).
    final setups = [...await load()];
    // The first matching entry's place, if any.
    final index = setups.indexWhere((entry) => entry.sameSetupAs(setup));
    if (index < 0) return setups;
    // Drop it, persist, and hand back the shelf as saved.
    setups.removeAt(index);
    await _saveAll(setups);
    return setups;
  }

  // Renames the first shelf entry that IS [setup], keeping
  // its place on the shelf (a rename is not a re-save: the
  // order stays the order the setups were saved in) and
  // returns the shelf as it now stands. Renaming a setup
  // that is not there changes nothing.
  Future<List<SavedSetup>> renameSetup(
    SavedSetup setup,
    String newName,
  ) async {
    // The shelf as it stands (copied, as in addSetup).
    final setups = [...await load()];
    // The first matching entry's place, if any.
    final index = setups.indexWhere((entry) => entry.sameSetupAs(setup));
    if (index < 0) return setups;
    // Swap in the renamed copy at the same place, persist,
    // and hand back the shelf as saved.
    setups[index] = setups[index].renamed(newName);
    await _saveAll(setups);
    return setups;
  }
}
