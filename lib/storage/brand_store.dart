// brand_store.dart — "My Brand": the user's own brand kit, kept
// over the same KeyValueStore every other small save in the app
// uses (the VEED teardown's lesson, VEED-TEARDOWN.md: a brand
// kit is only worth having when its pieces surface INSIDE the
// pickers where they are used — so the kit's colours lead the
// title colour row and join the background swatches, its logo
// sits in the Sticker panel, and its title style seeds new
// projects; the kit also GROWS from the work, with a "Save this
// colour to My Brand" action in the title colour row itself).
//
// The kit holds:
//   * colours — up to [BrandStore.maxColours] named colours, in
//     the user's own order. The order is the kit's promise: the
//     pickers show them in exactly this order, first.
//   * logoPath — the ONE logo file, copied into the app's own
//     storage by storage/logo_store.dart (a picked path is never
//     stored — the picker cache it came from may vanish).
//   * titleStyleId — the id of one built-in Title Style recipe
//     (models/title_style_preset.dart) that NEW projects start
//     with. Existing projects are never touched by it.
//   * primary / accent — two named colours with jobs (wave 84,
//     the CreatorSuite comparison: a brand kit's colours are
//     set once and then work everywhere). The PRIMARY starts a
//     new project's title in its colour (only when no title
//     style recipe is chosen — a recipe brings its own colour
//     and clears custom colours, the standing rule). The
//     ACCENT is the colour the spoken word lights up in:
//     PlayCut direct clips wear it in their titles and
//     captions, and the editor's Clipper-look captions and
//     titles wear it in exports.
//   * the logo's own placing (corner, size, opacity — wave 84):
//     where the kit's logo sits by default. New projects start
//     with this placing ON; PlayCut clips wear it as it stands.
//     A project's own placing (models/logo_settings.dart) is
//     still its own once the project exists.
//   * musicPath / musicName — the default background track
//     (wave 84): a My Sounds entry the user picked once. New
//     projects start with it under their sound, and PlayCut
//     clips wear it — through the export builder's standing
//     music mix, never a new graph.
//
// Everything reads leniently, like the My Looks shelf: a missing
// or damaged save reads as an empty kit, and damaged entries
// drop out one by one — a broken kit can never crash a panel.

import 'dart:convert';

import '../account/key_value_store.dart';
import '../models/logo_settings.dart';

// One colour in the kit: the name the user gave it (or kept from
// the colour it was saved from) and its ARGB value.
class BrandColour {
  // The colour's name, the way the pickers caption it.
  final String name;

  // The colour as a 32-bit ARGB integer.
  final int argb;

  const BrandColour({required this.name, required this.argb});

  // This colour as a plain JSON map for the kit's save.
  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'argb': argb,
    };
  }

  // Rebuilds one colour from its stored map, leniently: anything
  // the wrong shape (not a map, a blank name, a non-number argb)
  // answers null — the kit skips that entry instead of failing
  // the whole list. Never throws.
  static BrandColour? tryParse(Object? value) {
    try {
      // The entry must be a map at all.
      if (value is! Map) return null;
      // The name must be a non-blank string.
      final name = value['name'];
      if (name is! String || name.trim().isEmpty) return null;
      // The value must be a number.
      final argb = value['argb'];
      if (argb is! num) return null;
      // A sound entry: hand the colour back.
      return BrandColour(name: name, argb: argb.toInt());
    } catch (_) {
      // Any failure at all means "not a colour", never a crash.
      return null;
    }
  }

  // Two kit colours are equal when name and value both match —
  // how the store finds the entry a delete means.
  @override
  bool operator ==(Object other) =>
      other is BrandColour && other.name == name && other.argb == argb;

  @override
  int get hashCode => Object.hash(name, argb);
}

// The whole kit: the colours (in the user's order), the logo
// file's stored path, the chosen title style's id, the two
// jobbed colours (primary / accent), the logo's default
// placing, and the default music track.
class BrandKit {
  // The kit's colours, in the order the pickers show them.
  final List<BrandColour> colours;

  // The stored path of the kit's logo file (inside the app's
  // own storage — see storage/logo_store.dart), or null when no
  // logo is set.
  final String? logoPath;

  // The id of the Title Style recipe new projects start with
  // (models/title_style_preset.dart), or null when none is
  // chosen — new projects then start with the plain default
  // title, exactly as they always have.
  final String? titleStyleId;

  // The PRIMARY brand colour (wave 84): new projects start
  // with their title in this colour when no title style is
  // chosen (a chosen recipe brings its own colour instead).
  // Null = not set — new projects' titles stay as they are.
  final BrandColour? primary;

  // The ACCENT brand colour (wave 84): the colour the spoken
  // word lights up in — in PlayCut direct clips' titles and
  // captions, and in the editor's Clipper-look captions and
  // titles. Null = not set — those looks wear their standing
  // accent yellow, exactly as before.
  final BrandColour? accent;

  // Which corner the kit's logo sits in by default (wave 84):
  // new projects start with this placing, and PlayCut clips
  // wear it as it stands. The LogoSettings default's corner.
  final LogoPosition logoPosition;

  // How wide the kit's logo is drawn by default, as a
  // percentage of the frame's width (the LogoSettings range;
  // the store keeps it pinned there).
  final int logoSizePercent;

  // How solid the kit's logo is drawn by default, 0–100 (the
  // LogoSettings range; the store keeps it pinned there).
  final int logoOpacity;

  // The stored path of the kit's default music track (wave
  // 84): a My Sounds entry's own copy inside the app's
  // storage, so the path is safe to keep the way the logo's
  // is. Null = no default track.
  final String? musicPath;

  // The default track's display name (its My Sounds name),
  // shown wherever the kit names the track. Empty when no
  // track is set.
  final String musicName;

  const BrandKit({
    this.colours = const [],
    this.logoPath,
    this.titleStyleId,
    this.primary,
    this.accent,
    this.logoPosition = LogoPosition.bottomRight,
    this.logoSizePercent = LogoSettings.sizeDefault,
    this.logoOpacity = 100,
    this.musicPath,
    this.musicName = '',
  });

  // The kit as it stands on a fresh install: nothing in it.
  static const BrandKit empty = BrandKit();

  // True when a logo file is set.
  bool get hasLogo => logoPath != null;

  // True when the kit holds anything a PlayCut direct clip
  // can wear (wave 84): a logo, an accent colour, or a
  // default track. The Make Clips sheet shows its "Use my
  // brand" switch on exactly this — a kit with none of the
  // three has nothing to offer a clip.
  bool get hasWearableBrand =>
      logoPath != null || accent != null || musicPath != null;

  // The kit's logo placing as a LogoSettings (wave 84): the
  // corner, size and opacity the kit promises, with the ON
  // switch left OFF — whether a given video wears the logo
  // is that video's (or that export's) own choice; callers
  // that seed a fresh project turn it on themselves.
  LogoSettings get logoPlacement => LogoSettings(
        position: logoPosition,
        sizePercent: logoSizePercent,
        opacity: logoOpacity,
      );

  // Returns a copy with the given fields changed. [clearLogo],
  // [clearTitleStyle], [clearPrimary], [clearAccent] and
  // [clearMusic] are the ways to REMOVE those: a plain
  // copyWith cannot express "set back to null", so clearing
  // is an explicit flag (the models' standing habit).
  BrandKit copyWith({
    List<BrandColour>? colours,
    String? logoPath,
    String? titleStyleId,
    BrandColour? primary,
    BrandColour? accent,
    LogoPosition? logoPosition,
    int? logoSizePercent,
    int? logoOpacity,
    String? musicPath,
    String? musicName,
    bool clearLogo = false,
    bool clearTitleStyle = false,
    bool clearPrimary = false,
    bool clearAccent = false,
    bool clearMusic = false,
  }) {
    return BrandKit(
      colours: colours ?? this.colours,
      logoPath: clearLogo ? null : (logoPath ?? this.logoPath),
      titleStyleId:
          clearTitleStyle ? null : (titleStyleId ?? this.titleStyleId),
      primary: clearPrimary ? null : (primary ?? this.primary),
      accent: clearAccent ? null : (accent ?? this.accent),
      logoPosition: logoPosition ?? this.logoPosition,
      logoSizePercent: logoSizePercent ?? this.logoSizePercent,
      logoOpacity: logoOpacity ?? this.logoOpacity,
      musicPath: clearMusic ? null : (musicPath ?? this.musicPath),
      musicName: clearMusic ? '' : (musicName ?? this.musicName),
    );
  }

  // The whole kit as a plain JSON map for its save.
  Map<String, dynamic> toJson() {
    return {
      'colours': [for (final colour in colours) colour.toJson()],
      'logoPath': logoPath,
      'titleStyleId': titleStyleId,
      'primary': primary?.toJson(),
      'accent': accent?.toJson(),
      'logoPosition': logoPosition.name,
      'logoSizePercent': logoSizePercent,
      'logoOpacity': logoOpacity,
      'musicPath': musicPath,
      'musicName': musicName,
    };
  }

  // Rebuilds the kit from its stored map, leniently (see the
  // file header): damaged colour entries drop out, a non-string
  // logo path or style id reads as unset, a damaged jobbed
  // colour drops, and the logo placing is pinned to the
  // LogoSettings ranges. Never throws on shape — the caller
  // (the store) still guards the JSON decode. A save from
  // before wave 84 simply lacks the new keys and reads with
  // their defaults.
  static BrandKit fromJson(Map<String, dynamic> json) {
    // The colour list, parsed entry by entry (damaged entries
    // drop out; a non-list reads as no colours).
    final rawColours = json['colours'];
    // The logo placing, read through a LogoSettings so its
    // own lenient parse (unknown corner → the default, numbers
    // pinned to their ranges) is the one rule both saves obey.
    // The values are type-checked first: the LogoSettings
    // parse casts its numbers, and a wrong-typed one must
    // drop to the default here rather than throw and cost
    // the whole kit its colours.
    final placement = LogoSettings.fromJson({
      'position': json['logoPosition'],
      'sizePercent':
          json['logoSizePercent'] is num ? json['logoSizePercent'] : null,
      'opacity': json['logoOpacity'] is num ? json['logoOpacity'] : null,
    });
    return BrandKit(
      colours: rawColours is List
          ? [for (final entry in rawColours) ?BrandColour.tryParse(entry)]
          : const [],
      // The logo path, only when it really is a non-blank
      // string (a blank path names no file: unset).
      logoPath: json['logoPath'] is String &&
              (json['logoPath'] as String).trim().isNotEmpty
          ? json['logoPath'] as String
          : null,
      // The title style id, the same rule (a blank id names no
      // recipe: unset).
      titleStyleId: json['titleStyleId'] is String &&
              (json['titleStyleId'] as String).trim().isNotEmpty
          ? json['titleStyleId'] as String
          : null,
      // The two jobbed colours, each parsed like a shelf
      // colour (a damaged one drops to unset).
      primary: BrandColour.tryParse(json['primary']),
      accent: BrandColour.tryParse(json['accent']),
      // The logo placing, as the LogoSettings read it.
      logoPosition: placement.position,
      logoSizePercent: placement.sizePercent,
      logoOpacity: placement.opacity,
      // The default track's path, the logo path's rule (a
      // blank path names no file: unset).
      musicPath: json['musicPath'] is String &&
              (json['musicPath'] as String).trim().isNotEmpty
          ? json['musicPath'] as String
          : null,
      // The track's name (a non-string reads as unnamed).
      musicName: json['musicName'] is String ? json['musicName'] as String : '',
    );
  }
}

// The kit itself: load / save over a KeyValueStore.
class BrandStore {
  // The key-value store the kit lives in.
  final KeyValueStore _kv;

  BrandStore(this._kv);

  // The one key the kit is saved under.
  static const String brandKey = 'brand.kit';

  // How many colours the kit keeps. The My Brand screen prints
  // this number, so what the store enforces and what the user
  // reads can never drift apart.
  static const int maxColours = 12;

  // Reads the kit back. A missing save, an unreadable one, and
  // individual damaged entries all read as "less kit" — never
  // as a crash (the My Looks shelf's habit).
  Future<BrandKit> load() async {
    // The raw saved string (null = no kit saved yet).
    final raw = await _kv.getString(brandKey);
    if (raw == null) return BrandKit.empty;
    try {
      // The saved value must be a JSON object.
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return BrandKit.empty;
      // Parse it leniently (damaged parts drop out inside).
      return BrandKit.fromJson(decoded.cast<String, dynamic>());
    } catch (_) {
      // Unreadable JSON reads as an empty kit, never a crash.
      return BrandKit.empty;
    }
  }

  // Saves the whole kit as one JSON string under the kit's key.
  // The colour cap is enforced HERE, at the one door every write
  // passes through, so no caller can ever store a 13th colour.
  // The logo placing is pinned to its ranges at the same door
  // (wave 84), so no write can store a placing out of range.
  Future<BrandKit> save(BrandKit kit) async {
    // The placing pinned to its ranges (the LogoSettings
    // clamp), whatever the caller handed in.
    final placing = kit.logoPlacement.clamped();
    // The kit as it will be stored: colours pinned to the cap
    // (the FIRST colours are the kit's order — the ones the
    // pickers lead with — so the cap keeps the front), the
    // placing pinned to its ranges.
    final stored = kit.copyWith(
      colours: kit.colours.length > maxColours
          ? kit.colours.sublist(0, maxColours)
          : kit.colours,
      logoPosition: placing.position,
      logoSizePercent: placing.sizePercent,
      logoOpacity: placing.opacity,
    );
    await _kv.setString(brandKey, jsonEncode(stored.toJson()));
    return stored;
  }

  // Adds a colour at the END of the kit (the kit's order is the
  // user's order; a new colour joins it, it does not jump it)
  // and returns the kit as it now stands. A colour whose value
  // is already in the kit is not added twice — the pickers would
  // show the same swatch twice for nothing. At the cap, the kit
  // is returned unchanged and the caller says so (the My Brand
  // screen disables its Add at the cap; the panels' save action
  // reports it).
  Future<BrandKit> addColour(BrandColour colour) async {
    // The kit as it stands.
    final kit = await load();
    // Already there (by value), or no room: unchanged.
    if (kit.colours.any((entry) => entry.argb == colour.argb) ||
        kit.colours.length >= maxColours) {
      return kit;
    }
    // Append, persist, and hand back the kit as saved.
    return save(kit.copyWith(colours: [...kit.colours, colour]));
  }

  // Removes the first kit entry that IS [colour] (same name,
  // same value — see BrandColour.==) and returns the kit as it
  // now stands. Removing a colour that is not there changes
  // nothing.
  Future<BrandKit> removeColour(BrandColour colour) async {
    // The kit as it stands (copied — a load may hand back a
    // const list inside the kit).
    final kit = await load();
    // The first matching entry's place, if any.
    final index = kit.colours.indexWhere((entry) => entry == colour);
    if (index < 0) return kit;
    // Drop it, persist, and hand back the kit as saved.
    final colours = [...kit.colours]..removeAt(index);
    return save(kit.copyWith(colours: colours));
  }

  // Sets (or, with null, removes) the kit's logo file path and
  // returns the kit as it now stands. The path stored here is
  // always the app's-own-storage copy (storage/logo_store.dart
  // makes it); this store only remembers it.
  Future<BrandKit> setLogoPath(String? path) async {
    // The kit as it stands.
    final kit = await load();
    // Write the new path (or clear it), persist, hand back.
    return save(
      path == null ? kit.copyWith(clearLogo: true) : kit.copyWith(logoPath: path),
    );
  }

  // Sets (or, with null, clears) the kit's title style id and
  // returns the kit as it now stands. The id is stored as given:
  // resolving it to a recipe happens where new projects are made
  // (an unknown id there simply starts projects plainly).
  Future<BrandKit> setTitleStyleId(String? id) async {
    // The kit as it stands.
    final kit = await load();
    // Write the new id (or clear it), persist, hand back.
    return save(
      id == null
          ? kit.copyWith(clearTitleStyle: true)
          : kit.copyWith(titleStyleId: id),
    );
  }

  // Sets (or, with null, clears) the kit's PRIMARY colour
  // (wave 84) and returns the kit as it now stands.
  Future<BrandKit> setPrimary(BrandColour? colour) async {
    // The kit as it stands.
    final kit = await load();
    // Write the colour (or clear it), persist, hand back.
    return save(
      colour == null
          ? kit.copyWith(clearPrimary: true)
          : kit.copyWith(primary: colour),
    );
  }

  // Sets (or, with null, clears) the kit's ACCENT colour
  // (wave 84) and returns the kit as it now stands.
  Future<BrandKit> setAccent(BrandColour? colour) async {
    // The kit as it stands.
    final kit = await load();
    // Write the colour (or clear it), persist, hand back.
    return save(
      colour == null
          ? kit.copyWith(clearAccent: true)
          : kit.copyWith(accent: colour),
    );
  }

  // Writes the kit's logo placing (wave 84): whichever of the
  // corner / size / opacity are named change, the rest stand.
  // The numbers are pinned to the LogoSettings ranges here, at
  // the door, the way the colour cap is — no caller can store
  // a placing the export would have to refuse.
  Future<BrandKit> setLogoPlacement({
    LogoPosition? position,
    int? sizePercent,
    int? opacity,
  }) async {
    // The kit as it stands.
    final kit = await load();
    // The placing as it would stand, run through the
    // LogoSettings clamp (the one pinning rule).
    final clamped = LogoSettings(
      position: position ?? kit.logoPosition,
      sizePercent: sizePercent ?? kit.logoSizePercent,
      opacity: opacity ?? kit.logoOpacity,
    ).clamped();
    // Write it, persist, hand back.
    return save(
      kit.copyWith(
        logoPosition: clamped.position,
        logoSizePercent: clamped.sizePercent,
        logoOpacity: clamped.opacity,
      ),
    );
  }

  // Sets the kit's default music track (wave 84) — a My
  // Sounds entry's stored [path] and its display [name] — or,
  // with a null path, clears it. Returns the kit as it now
  // stands. The path stored here is always a copy inside the
  // app's own storage (the My Sounds shelf made it), never a
  // picker's cache path — the logo's rule, carried to sound.
  Future<BrandKit> setMusic(String? path, String name) async {
    // The kit as it stands.
    final kit = await load();
    // Write the track (or clear it), persist, hand back.
    return save(
      path == null
          ? kit.copyWith(clearMusic: true)
          : kit.copyWith(musicPath: path, musicName: name),
    );
  }
}
