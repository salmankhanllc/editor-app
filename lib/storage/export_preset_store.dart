// export_preset_store.dart — the user's own EXPORT PRESETS,
// kept over the same KeyValueStore every other small save in
// the app uses (the My Looks shelf's shape, followed closely).
//
// Only USER presets live here: the three built-ins ("For
// TikTok", "For WhatsApp", "Small file") are data in
// models/export_preset.dart and are never written to this
// store — which is also why they can never be deleted. The
// shelf is capped at 12 presets, newest first; past the cap
// the OLDEST user preset is removed, the My Looks rule.

import 'dart:convert';

import '../account/key_value_store.dart';
import '../models/export_preset.dart';

// The user-preset shelf itself: load / add / delete over a
// KeyValueStore, capped, newest first.
class ExportPresetStore {
  // The key-value store the shelf lives in.
  final KeyValueStore _kv;

  ExportPresetStore(this._kv);

  // The one key the shelf is saved under.
  static const String presetsKey = 'presets.exports';

  // How many user presets the shelf keeps. (The built-ins are
  // not stored and never count against this.)
  static const int maxPresets = 12;

  // Reads the whole shelf back, newest first. A missing save,
  // an unreadable one, and individual damaged entries all read
  // as "fewer presets" — never as a crash (the project store's
  // habit).
  Future<List<ExportPreset>> load() async {
    // The raw saved string (null = never saved a preset).
    final raw = await _kv.getString(presetsKey);
    if (raw == null) return const [];
    try {
      // The saved value must be a JSON list.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      // Each entry parses leniently; the damaged ones drop out
      // (the null-aware element keeps only the sound parses).
      return [
        for (final entry in decoded) ?ExportPreset.tryParse(entry),
      ];
    } catch (_) {
      // Unreadable JSON reads as an empty shelf, never a crash.
      return const [];
    }
  }

  // Saves the shelf (the whole list, newest first) as one JSON
  // string under the shelf's key.
  Future<void> _saveAll(List<ExportPreset> presets) async {
    await _kv.setString(
      presetsKey,
      jsonEncode([for (final preset in presets) preset.toJson()]),
    );
  }

  // Adds a preset at the FRONT of the shelf (newest first) and
  // returns the shelf as it now stands. Past the cap, the
  // oldest presets fall off the end.
  Future<List<ExportPreset>> addPreset(ExportPreset preset) async {
    // The shelf as it stands (copied — a load may hand back a
    // const empty list), with the new preset in front.
    final presets = [...await load()];
    presets.insert(0, preset);
    // Enforce the cap from the end (the oldest presets live
    // there).
    if (presets.length > maxPresets) {
      presets.removeRange(maxPresets, presets.length);
    }
    // Persist and hand back the shelf as saved.
    await _saveAll(presets);
    return presets;
  }

  // Removes the first shelf entry that IS [preset] (same id —
  // see ExportPreset.samePresetAs) and returns the shelf as it
  // now stands. Removing a preset that is not there changes
  // nothing.
  Future<List<ExportPreset>> deletePreset(ExportPreset preset) async {
    // The shelf as it stands (copied, as in addPreset).
    final presets = [...await load()];
    // The first matching entry's place, if any.
    final index = presets.indexWhere((entry) => entry.samePresetAs(preset));
    if (index < 0) return presets;
    // Drop it, persist, and hand back the shelf as saved.
    presets.removeAt(index);
    await _saveAll(presets);
    return presets;
  }
}
