// look_store.dart — WAVE 89: the saved MATCHED
// LOOKS (engine/look_matcher.dart's measurements,
// kept as styles). A matched look is no use if it
// dies with the sheet that made it, so the looks
// live here — over the same KeyValueStore every
// other small save in the app uses (the brand kit's
// own store is the model) — and the Make Clips
// picker lists them beside the shelf styles,
// selectable like any style, deletable from the
// picker.
//
// A saved look keeps exactly what the render needs
// and what the picker shows: its id (the style id
// the session store writes down), its name ("Look —
// <the reference's title>"), the measured accent and
// grade, and the measurement's own summary line for
// its blurb. The style itself is rebuilt from those
// by buildLookStyle each time it is picked — the
// store holds the MEASUREMENT's answers, never a
// second copy of the render's knobs to drift from
// them.
//
// Everything reads leniently, like the brand kit: a
// missing or damaged save reads as no looks, and
// damaged entries drop out one by one — a broken
// look can never crash the picker.

import 'dart:convert';

import '../account/key_value_store.dart';
import '../models/captions.dart';
import '../models/clip_style.dart';
import '../models/title_settings.dart';
import '../models/video_filter.dart';

/// One saved matched look (see the file header).
class SavedLook {
  /// The look's stable id — the style id the picker
  /// stands on and the session store writes down
  /// ('look-…' — never a built-in's id, never the
  /// brand id).
  final String id;

  /// The picker's name for the look ("Look — …").
  final String name;

  /// The measured accent (ARGB), or null when no
  /// main colour stood out (the style then wears
  /// the standing yellow — see look_matcher.dart).
  final int? accentArgb;

  /// The measured grade, or null for no grade.
  final VideoFilterPreset? grade;

  /// The measurement's summary line — the look's
  /// picker blurb, in the measurement's own words.
  final String summary;

  const SavedLook({
    required this.id,
    required this.name,
    required this.accentArgb,
    required this.grade,
    required this.summary,
  });

  /// The style this look makes when it is picked:
  /// the measurement's answers on the standing clip
  /// shape — the very recipe engine/look_matcher
  /// .dart's buildLookStyle builds the style from at
  /// save time (a boxed title, medium captions, the
  /// face framing), rebuilt here from the stored
  /// answers so the store never keeps a second,
  /// driftable copy of the style itself.
  ClipStyle toStyle() {
    return ClipStyle(
      id: id,
      name: name,
      blurb: summary,
      accentArgb: accentArgb,
      titleStyle: TitleStyle.clipper,
      titleSize: TitleSize.large,
      titleTiming: TitleTiming.wholeVideo,
      captionSize: CaptionSize.medium,
      layout: ClipLayoutPreference.autoFace,
      grade: grade,
    );
  }

  /// This look as a plain JSON map for its save.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'accentArgb': accentArgb,
      'grade': grade?.name,
      'summary': summary,
    };
  }

  /// Rebuilds one look from its stored map,
  /// leniently: anything the wrong shape (not a map,
  /// a blank id or name, a non-number accent, an
  /// unknown grade name) answers null or drops the
  /// damaged piece — the store skips a null entry
  /// instead of failing the whole list. Never
  /// throws. (An unknown grade NAME drops the grade
  /// alone: the look's colour is still its own.)
  static SavedLook? tryParse(Object? value) {
    try {
      // The entry must be a map at all.
      if (value is! Map) return null;
      // The id and the name must be non-blank
      // strings (a look without either cannot stand
      // in a picker or a session).
      final id = value['id'];
      final name = value['name'];
      if (id is! String || id.trim().isEmpty) return null;
      if (name is! String || name.trim().isEmpty) return null;
      // The accent must be a number when it stands
      // (absent = no main colour, a sound answer).
      final accent = value['accentArgb'];
      if (accent != null && accent is! num) return null;
      // The grade, by its enum name (an unknown name
      // drops the grade, never the look).
      final gradeName = value['grade'];
      final grade = gradeName is String
          ? VideoFilterPreset.values.firstWhere(
              (preset) => preset.name == gradeName,
              orElse: () => VideoFilterPreset.none,
            )
          : null;
      // A sound entry: hand the look back.
      return SavedLook(
        id: id,
        name: name,
        accentArgb: (accent as num?)?.toInt(),
        grade: grade == VideoFilterPreset.none ? null : grade,
        summary: value['summary'] is String ? value['summary'] as String : '',
      );
    } catch (_) {
      // Any failure at all means "not a look", never
      // a crash.
      return null;
    }
  }

  // Two saved looks are the same look when their ids
  // match — how the store finds the entry a delete
  // (or a re-save) means.
  @override
  bool operator ==(Object other) => other is SavedLook && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The looks themselves: load / save over a
/// KeyValueStore, with the shelf's cap enforced at
/// the one door every write passes through.
class LookStore {
  /// The key-value store the looks live in.
  final KeyValueStore _kv;

  LookStore(this._kv);

  /// The one key the looks are saved under.
  static const String looksKey = 'looks.saved';

  /// How many looks the shelf keeps. The match
  /// screen prints this number, so what the store
  /// enforces and what the user reads can never
  /// drift apart.
  static const int maxLooks = 5;

  /// Reads the saved looks back, in the order they
  /// were saved. A missing save, an unreadable one,
  /// and individual damaged entries all read as
  /// "fewer looks" — never as a crash.
  Future<List<SavedLook>> load() async {
    // The raw saved string (null = no looks saved).
    final raw = await _kv.getString(looksKey);
    if (raw == null) return const [];
    try {
      // The saved value must be a JSON list.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      // Parse it leniently (damaged entries drop out
      // inside tryParse).
      return [
        for (final entry in decoded) ?SavedLook.tryParse(entry),
      ];
    } catch (_) {
      // Unreadable JSON reads as no looks, never a
      // crash.
      return const [];
    }
  }

  /// Saves the whole shelf as one JSON string. The
  /// cap is enforced HERE, at the one door every
  /// write passes through (the brand store's habit):
  /// the FIRST looks are the shelf's order — the
  /// ones the picker leads with — so the cap keeps
  /// the front.
  Future<List<SavedLook>> save(List<SavedLook> looks) async {
    // The shelf as it will be stored: pinned to the
    // cap.
    final stored = looks.length > maxLooks
        ? looks.sublist(0, maxLooks)
        : List<SavedLook>.of(looks);
    await _kv.setString(
      looksKey,
      jsonEncode([for (final look in stored) look.toJson()]),
    );
    return stored;
  }

  /// Adds [look] at the END of the shelf (the
  /// shelf's order is the saving order; a new look
  /// joins it, it does not jump it) and returns the
  /// shelf as it now stands. At the cap the shelf is
  /// returned unchanged and the caller says so (the
  /// match screen disables its Save at the cap and
  /// prints why). A look whose id already stands is
  /// replaced in its place, never doubled.
  Future<List<SavedLook>> add(SavedLook look) async {
    // The shelf as it stands.
    final looks = await load();
    // Already standing (by id): replace it where it
    // stands.
    final existing = looks.indexWhere((entry) => entry.id == look.id);
    if (existing >= 0) {
      final next = [...looks];
      next[existing] = look;
      return save(next);
    }
    // No room: unchanged (see the header).
    if (looks.length >= maxLooks) return looks;
    // Append, persist, and hand back the shelf as
    // saved.
    return save([...looks, look]);
  }

  /// Removes the look with [id] and returns the
  /// shelf as it now stands. Removing a look that is
  /// not there changes nothing.
  Future<List<SavedLook>> remove(String id) async {
    // The shelf as it stands.
    final looks = await load();
    // Nothing by that id: unchanged.
    if (!looks.any((entry) => entry.id == id)) return looks;
    // Drop it, persist, hand back.
    return save([
      for (final entry in looks)
        if (entry.id != id) entry,
    ]);
  }
}
