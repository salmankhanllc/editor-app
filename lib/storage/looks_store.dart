// looks_store.dart — "My Looks": the user's own saved colour
// grades, kept over the same KeyValueStore every other small
// save in the app uses.
//
// A saved look is a RECIPE, never a baked picture (the Lightroom /
// VSCO lesson from the teardown pool): it stores a whole
// FilterSettings — grade source (preset or LUT), intensity,
// Character dose and the eleven hand adjustments — and applying it
// SETS those values on the project or photo being edited, in one
// step. The sliders stay live afterwards; the look is a starting
// point the user owns, not a stamp burned into anything.
//
// The shelf is capped at 24 looks, newest first, and the cap is
// printed in the panels that show the shelf: when a 25th look is
// saved, the OLDEST one is removed — a stated rule, never a
// silent surprise.
//
// The LUT honesty rule lives here too: a look whose grade is a
// LUT points at the LUT's file in the app's own storage. If that
// file is gone when the look is applied (the app was reinstalled
// over a cleared storage, the file was removed), the look applies
// WITHOUT the LUT and says so — the gap is named, never silently
// papered over with a substitute grade (the missing-ingredient
// rule the codebase follows everywhere).

import 'dart:convert';
import 'dart:io';

import '../account/key_value_store.dart';
import '../models/video_filter.dart';

// One saved look: the name the user gave it, and the whole
// FilterSettings recipe it restores when applied.
class SavedLook {
  // The name shown on the look's tile (the user's own words, or
  // the panel's "My Look N" suggestion kept as-is).
  final String name;

  // The recipe itself: the complete colour look to apply.
  final FilterSettings filter;

  const SavedLook({required this.name, required this.filter});

  // True when this look's grade is a LUT whose file is no longer
  // on the phone. The file is checked on the real file system —
  // the same existence check the project store makes for clips.
  bool get lutFileIsGone {
    // No LUT in the grade slot: nothing can be missing.
    final path = filter.lutPath;
    if (path == null) return false;
    // The stored LUT copy is gone (or never landed).
    return !File(path).existsSync();
  }

  // The settings an apply should actually use: the look itself
  // when its LUT file is still there, and — when the file is
  // gone — the look with the LUT removed and EVERYTHING else
  // kept (intensity, Character, the eleven adjustments). The
  // caller names the gap to the user (see lutFileIsGone); this
  // getter only decides what lands.
  FilterSettings get settingsToApply =>
      lutFileIsGone ? filter.copyWith(clearLut: true) : filter;

  // This look as a plain JSON map for the shelf's save: the name
  // plus the recipe's own map (FilterSettings.toJson).
  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'filter': filter.toJson(),
    };
  }

  // Rebuilds one look from its stored map, the lenient way every
  // reader of a save in this app works: anything the wrong shape
  // (not a map, a missing or blank name, a recipe that will not
  // parse) answers null — the shelf skips that entry instead of
  // failing the whole list. Never throws.
  static SavedLook? tryParse(Object? value) {
    try {
      // The entry must be a map at all.
      if (value is! Map) return null;
      // The name must be a non-blank string.
      final name = value['name'];
      if (name is! String || name.trim().isEmpty) return null;
      // The recipe must be a map the filter model can rebuild
      // (its fromJson throws on a wrong shape — caught below).
      final rawFilter = value['filter'];
      if (rawFilter is! Map) return null;
      final filter =
          FilterSettings.fromJson(rawFilter.cast<String, dynamic>());
      // A sound entry: hand the look back.
      return SavedLook(name: name, filter: filter);
    } catch (_) {
      // Any failure at all means "not a look", never a crash.
      return null;
    }
  }

  // True when [other] is the same saved look (same name, same
  // recipe) — how the store finds the entry a delete means, in a
  // shelf where two looks may share a name but never a name AND
  // a recipe by accident. Compared through the JSON maps so the
  // double fields compare exactly as stored.
  bool sameLookAs(SavedLook other) {
    return name == other.name &&
        jsonEncode(filter.toJson()) == jsonEncode(other.filter.toJson());
  }
}

// A stable short key naming one look's recipe, for the Filters
// panels' preview caches: two tiles showing the same recipe share
// one cached preview, and different recipes never collide in
// practice. A plain DJB2 hash over the recipe's JSON — stable
// across runs (String.hashCode is not promised to be), short and
// file-name safe.
String savedLookCacheKey(SavedLook look) {
  // The recipe's canonical text.
  final text = jsonEncode(look.filter.toJson());
  // DJB2: start at 5381, fold each code unit in with hash*33 + c,
  // kept in 32 bits so the value (and the key) stays small.
  var hash = 5381;
  for (final unit in text.codeUnits) {
    hash = ((hash * 33) + unit) & 0xFFFFFFFF;
  }
  // The key itself: the shelf's prefix plus the hash in hex.
  return 'mylook_${hash.toRadixString(16)}';
}

// The My Looks shelf itself: load / add / delete over a
// KeyValueStore, capped, newest first.
class LooksStore {
  // The key-value store the shelf lives in.
  final KeyValueStore _kv;

  LooksStore(this._kv);

  // The one key the shelf is saved under.
  static const String looksKey = 'looks.mine';

  // How many looks the shelf keeps. The panels print this number,
  // so what the store enforces and what the user reads can never
  // drift apart.
  static const int maxLooks = 24;

  // Reads the whole shelf back, newest first. A missing save, an
  // unreadable one, and individual damaged entries all read as
  // "fewer looks" — never as a crash (the project store's habit).
  Future<List<SavedLook>> load() async {
    // The raw saved string (null = never saved a look).
    final raw = await _kv.getString(looksKey);
    if (raw == null) return const [];
    try {
      // The saved value must be a JSON list.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      // Each entry parses leniently; the damaged ones drop out
      // (the null-aware element keeps only the sound parses).
      return [
        for (final entry in decoded) ?SavedLook.tryParse(entry),
      ];
    } catch (_) {
      // Unreadable JSON reads as an empty shelf, never a crash.
      return const [];
    }
  }

  // Saves the shelf (the whole list, newest first) as one JSON
  // string under the shelf's key.
  Future<void> _saveAll(List<SavedLook> looks) async {
    await _kv.setString(
      looksKey,
      jsonEncode([for (final look in looks) look.toJson()]),
    );
  }

  // Adds a look at the FRONT of the shelf (newest first) and
  // returns the shelf as it now stands. Past the cap, the oldest
  // looks fall off the end — the printed rule (see the file
  // header).
  Future<List<SavedLook>> addLook(
    String name,
    FilterSettings filter,
  ) async {
    // The shelf as it stands (copied — a load may hand back a
    // const empty list), with the new look in front.
    final looks = [...await load()];
    looks.insert(0, SavedLook(name: name, filter: filter));
    // Enforce the cap from the end (the oldest looks live there).
    if (looks.length > maxLooks) {
      looks.removeRange(maxLooks, looks.length);
    }
    // Persist and hand back the shelf as saved.
    await _saveAll(looks);
    return looks;
  }

  // Removes the first shelf entry that IS [look] (same name, same
  // recipe — see SavedLook.sameLookAs) and returns the shelf as
  // it now stands. Removing a look that is not there changes
  // nothing.
  Future<List<SavedLook>> deleteLook(SavedLook look) async {
    // The shelf as it stands (copied, as in addLook).
    final looks = [...await load()];
    // The first matching entry's place, if any.
    final index = looks.indexWhere((entry) => entry.sameLookAs(look));
    if (index < 0) return looks;
    // Drop it, persist, and hand back the shelf as saved.
    looks.removeAt(index);
    await _saveAll(looks);
    return looks;
  }
}
