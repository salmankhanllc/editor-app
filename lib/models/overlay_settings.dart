// overlay_settings.dart — the project's picture-in-picture
// overlay: ONE extra video or photo laid over the exported
// video for part of its length (a reaction cam in the corner,
// a second angle, a photo held over the action).
//
// The overlay follows the app's one-slot pattern, the sticker's
// and the logo's: a project carries at most one, its settings
// live on the Project value, and editing them is an ordinary
// undoable edit. Unlike the logo — whose FILE lives in the My
// Brand kit because one logo serves every project — the overlay
// file is this project's own pick, so its path is stored here,
// in the settings themselves.
//
// The builder is handed a MediaOverlay (engine/
// ffmpeg_command_builder.dart) built from these settings when
// the file is still on the phone. Disabled, or with no file
// chosen — the default, and what every save from before this
// feature existed loads — the export's arguments are
// byte-identical to what they have always been.
//
// A VIDEO overlay can also have its background removed
// (chroma key, wave 30): the settings carry which screen
// colour to remove (green or blue) and how hard to pull it.
// A photo overlay never keys — a still has no screen to
// remove — so the panel offers the controls for videos only,
// and the editor passes the switch through for videos only.

// The overlay can also MIX with the picture under it
// (wave 49): laid down plainly (Normal — the way it has
// always been), or blended — Multiply darkens the picture
// through the overlay's colours, Screen lightens it. The
// blend rides the export's blend machinery (see the
// builder): the overlay is placed on a canvas painted the
// blend's neutral colour (white for Multiply, black for
// Screen), blended with the whole frame, and composited
// back through the overlay's own alpha as a mask — so the
// blend touches exactly the overlay's rectangle, and a
// CHROMA-KEYED overlay blends only where its subject is:
// the keyed-away screen has no alpha, so it never reaches
// the blend (measured on the real ffmpeg before this was
// written: a blue subject multiplied over grey, the screen
// area left pixel-untouched). No special case is needed —
// the key and the mix simply agree.
//
// The overlay can also sit at a FREE place (wave 43): any
// centre point on the frame, not just the five named spots.
// The settings then carry the centre as frame fractions
// ([OverlaySettings.freeX] / [OverlaySettings.freeY]); while
// a free place is stored it — not the named spot — is where
// the export puts the overlay. Picking a named spot in the
// panel clears the free place again (the panel's position
// setter does it — the one place that rule lives).
//
// The overlay can also MOVE (wave 52): the settings carry a
// keyframe track ([OverlaySettings.motion]) — the very
// MotionTrack the title and the sticker carry, authored by
// the panel's named Moves against the overlay's resting
// centre (its effective centre) or built key by key in the
// shared key editor. While a track is stored it — not the
// named spot or the free place — decides where the overlay
// sits and how big it is drawn, moment by moment across its
// window (the reading is stated once in models/
// motion_track.dart, at overlayMoveTrack). The export
// renders the track as ffmpeg expressions on the overlay's
// own stream (see the command builder): a live video or a
// looped photo cannot be baked into per-frame PNGs the way
// a title is, so the overlay filter's placement and an
// animated scale follow the track's sampled path directly.

import 'dart:convert';

import 'motion_track.dart';

// Where on the frame the overlay sits: the logo's four corners
// plus the centre (a picture-in-picture often wants the middle
// of the frame in a way a watermark never does).
enum OverlayPosition {
  // Top-left corner.
  topLeft('Top left'),

  // Top-right corner.
  topRight('Top right'),

  // The middle of the frame.
  center('Centre'),

  // Bottom-left corner.
  bottomLeft('Bottom left'),

  // Bottom-right corner — the classic reaction-cam spot, and
  // the default a fresh overlay starts with.
  bottomRight('Bottom right');

  // Enums with fields need a const constructor.
  const OverlayPosition(this.label);

  // The name shown on the choice in the Overlay panel.
  final String label;
}

// The screen colour a chroma key removes: the two colours
// green/blue screens are actually shot against. The builder
// spells each as the key colour and despill type ffmpeg wants
// (0x00FF00/green, 0x0000FF/blue).
enum ChromaColor {
  // A green screen — the common one, and the default.
  green('Green'),

  // A blue screen.
  blue('Blue');

  // Enums with fields need a const constructor.
  const ChromaColor(this.label);

  // The name shown on the choice in the Overlay panel.
  final String label;
}

// How the overlay mixes with the picture under it (wave
// 49): the panel's "How it mixes" choice. Normal is the
// plain lay-down the overlay has always had — and the
// default every older save loads with.
enum OverlayBlend {
  // Laid down plainly, exactly as the file is.
  normal('Normal'),

  // Multiplied with the picture: each of the overlay's
  // colour channels darkens the picture under it by its
  // share (white changes nothing, black makes black).
  multiply('Multiply'),

  // Screened with the picture: the inverse of multiply —
  // the overlay lightens the picture under it (black
  // changes nothing, white makes white).
  screen('Screen');

  // Enums with fields need a const constructor.
  const OverlayBlend(this.label);

  // The name shown on the choice in the Overlay panel.
  final String label;
}

// The CENTRE of an OverlayPosition choice, as frame
// fractions — the titlePositionCentre equivalent for the
// overlay's spots (motion_track.dart), and the seed the
// panel's Free place sliders start from while no free place
// is stored. The fractions are NOT a second grid: each spot
// names the matching point of the very shelf the hand-built
// Move keys use (MovePlace — corners at 0.12/0.88, the middle
// at 0.5), so a spot's centre and a Move key's place can
// never drift apart. (The builder's own placement is spelled
// as corner margins, which depend on the overlay's drawn
// size; the centre of a spot for seeding purposes is this
// size-free shelf point, the same convention the title's
// centre mapping states.)
({double x, double y}) overlayPositionCentre(OverlayPosition position) {
  // The shelf point this spot names.
  final place = switch (position) {
    OverlayPosition.topLeft => MovePlace.topLeft,
    OverlayPosition.topRight => MovePlace.topRight,
    OverlayPosition.center => MovePlace.centre,
    OverlayPosition.bottomLeft => MovePlace.bottomLeft,
    OverlayPosition.bottomRight => MovePlace.bottomRight,
  };
  return (x: place.x, y: place.y);
}

// One project's overlay: which file, whether it shows, where it
// sits, how big and how see-through it is, and the stretch of
// the project's timeline it covers. Immutable, like every other
// model value here.
class OverlaySettings {
  // True when the overlay shows on this project's export. False
  // — the default — is "no overlay", whatever else is stored.
  final bool enabled;

  // Path of the picked overlay file (a video or a photo), or
  // null when none has been picked yet.
  final String? sourcePath;

  // True when [sourcePath] is a photo (a still image) rather
  // than a video: the export loops a photo for its whole
  // window, while a video plays (and loops to fill its window).
  final bool isImage;

  // Where on the frame the overlay sits.
  final OverlayPosition position;

  // The FREE place's centre, as frame fractions: [freeX] of
  // the frame's width across, [freeY] of its height down —
  // the point the overlay's own centre lands on at export.
  // Both null — the default, and what every save from before
  // the free place existed loads — means the named [position]
  // is in force, exactly as it always has been. The pair is
  // only ever set together (the panel's sliders write both);
  // a lone half, from a hand-mangled save, is no free place
  // at all (see [hasFreePlace]). Stored values are pinned to
  // [freeMin]–[freeMax] by [clamped], so the overlay's centre
  // can hug an edge but never leave the frame entirely.
  final double? freeX;
  final double? freeY;

  // How wide the overlay is drawn, as a percentage of the
  // frame's width: [sizeMin]–[sizeMax], defaulting to
  // [sizeDefault]. The height follows the file's own shape —
  // an overlay is never stretched.
  final int sizePercent;

  // How solid the overlay is drawn, 0–100: 100 is the file
  // exactly as it is; lower fades it towards invisible.
  final int opacity;

  // When the overlay appears, in seconds from the start of the
  // project's timeline. 0 — the default — is the first frame.
  final double startSeconds;

  // How long the overlay stays, in seconds from [startSeconds]
  // — or null, the default, for "to the end of the video": the
  // overlay then stays until the picture does.
  final double? durationSeconds;

  // True when the export removes the overlay's background
  // (chroma key): the screen colour named by [chromaColor]
  // turns transparent, so only the filmed subject stays.
  // Videos only — the panel never offers it for a photo.
  final bool chromaEnabled;

  // Which screen colour the key removes.
  final ChromaColor chromaColor;

  // How hard the key pulls, [chromaStrengthMin]–
  // [chromaStrengthMax]: low removes only the exact screen
  // colour, high reaches further into near-screen shades (and,
  // pushed far enough, into the subject — see
  // [chromaSimilarityFor] for the measured safe top).
  final int chromaStrength;

  // How the overlay mixes with the picture under it (wave
  // 49): plainly (the default — and what every save from
  // before the choice existed loads), multiplied, or
  // screened. An enum is always one of its own values, so
  // [clamped] carries it through untouched.
  final OverlayBlend blend;

  // The overlay's keyframe track (models/motion_track.dart),
  // when a Move is on: where its CENTRE sits and how big it
  // is drawn at each moment of its window, in the title's
  // and sticker's shared shape. Null — the default, and what
  // every save from before Moves existed loads — is no
  // movement: the overlay rests at its place, exactly as it
  // always has, and the export's arguments are
  // byte-identical.
  final MotionTrack? motion;

  const OverlaySettings({
    this.enabled = false,
    this.sourcePath,
    this.isImage = false,
    this.position = OverlayPosition.bottomRight,
    this.freeX,
    this.freeY,
    this.sizePercent = sizeDefault,
    this.opacity = 100,
    this.startSeconds = 0,
    this.durationSeconds,
    this.chromaEnabled = false,
    this.chromaColor = ChromaColor.green,
    this.chromaStrength = chromaStrengthDefault,
    this.blend = OverlayBlend.normal,
    this.motion,
  });

  // The free place's pinned range, as frame fractions: the
  // overlay's centre may come within 5% of an edge — close
  // enough to hug the corner — but never reach it, so some
  // of the overlay always stays on the frame and the place
  // can always be found (and dragged back) again.
  static const double freeMin = 0.05;
  static const double freeMax = 0.95;

  // The size range the Overlay panel's slider offers, and the
  // starting size: big enough to read as a second picture,
  // small enough to leave the main video its frame.
  static const int sizeMin = 10;
  static const int sizeMax = 80;
  static const int sizeDefault = 30;

  // The opacity range the Overlay panel's slider offers.
  static const int opacityMin = 0;
  static const int opacityMax = 100;

  // The shortest stay the panel and the loader allow: a shorter
  // overlay would be a blink, not a picture.
  static const double durationMin = 0.1;

  // The chroma strength range the Overlay panel's slider
  // offers, and where a fresh overlay starts: firm enough to
  // clear a real screen (see the measurement below), gentle
  // enough to leave the subject alone.
  static const int chromaStrengthMin = 0;
  static const int chromaStrengthMax = 100;
  static const int chromaStrengthDefault = 40;

  // The ffmpeg chromakey similarity a [strength] (0–100)
  // means: a straight line from 0.01 (the filter's own floor —
  // only the exact key colour goes) to 0.45. The top is a
  // MEASURED cap, not a round number: against the real ffmpeg
  // (8.1.2), a pure-green screen with a saturated blue subject
  // keyed cleanly from similarity 0.05 up, the blue stayed
  // pixel-untouched through 0.48, began to erode at 0.52 and
  // was gone by 0.60 — so 0.45 is the strongest pull that
  // still leaves a saturated non-screen colour whole. The
  // default strength (40) lands at 0.186, which also cleared a
  // darker, imperfect green (0x00C000) that 0.01 left
  // completely unkeyed.
  static double chromaSimilarityFor(int strength) =>
      0.01 + (strength / 100) * 0.44;

  // True when the export should carry the overlay: it is
  // switched on AND a file is chosen. (The export ALSO needs
  // the file to still be on the phone — the editor checks that
  // before building the overlay, like the logo's check.)
  bool get isUsed => enabled && sourcePath != null;

  // True when a free place is in force: BOTH halves of the
  // centre are stored. A lone half (a hand-mangled save) is
  // no free place — the named spot rules, as it always has.
  bool get hasFreePlace => freeX != null && freeY != null;

  // The centre the overlay actually rests at, as frame
  // fractions: the free place while one is stored, otherwise
  // the named spot's own centre on the shared shelf
  // ([overlayPositionCentre]). The panel's Free place sliders
  // seed from this, so opening them starts where the overlay
  // already sits — never at a jump.
  ({double x, double y}) get effectiveCentre => hasFreePlace
      ? (x: freeX!, y: freeY!)
      : overlayPositionCentre(position);

  // One free-place fraction pinned to [freeMin]–[freeMax]:
  // null stays null (no free place on that axis), and a NaN
  // from a hand-mangled save drops to null too — a centre
  // that is not a number is no centre at all.
  static double? _pinnedFree(double? value) {
    if (value == null || value.isNaN) return null;
    if (value < freeMin) return freeMin;
    if (value > freeMax) return freeMax;
    return value;
  }

  // The moment the overlay leaves, in seconds from the start
  // of a video [totalSeconds] long: start + length, or the
  // video's own end when the length is "to the end". Never
  // past the end, never before the start.
  double endSeconds(double totalSeconds) {
    // The stored length, when one is stored.
    final length = durationSeconds;
    // Start + length, pinned to the video's own end.
    var end = length == null ? totalSeconds : startSeconds + length;
    if (end > totalSeconds) end = totalSeconds;
    if (end < startSeconds) end = startSeconds;
    return end;
  }

  // This overlay pinned to the ranges the panel offers: the
  // one place the pinning rule lives, so the JSON loader and
  // any future writer agree on it (the logo settings' habit).
  OverlaySettings clamped() {
    return OverlaySettings(
      enabled: enabled,
      sourcePath: sourcePath,
      isImage: isImage,
      position: position,
      freeX: _pinnedFree(freeX),
      freeY: _pinnedFree(freeY),
      sizePercent: sizePercent < sizeMin
          ? sizeMin
          : (sizePercent > sizeMax ? sizeMax : sizePercent),
      opacity: opacity < opacityMin
          ? opacityMin
          : (opacity > opacityMax ? opacityMax : opacity),
      startSeconds:
          (startSeconds.isNaN || startSeconds < 0) ? 0 : startSeconds,
      durationSeconds: durationSeconds == null
          ? null
          : (durationSeconds!.isNaN || durationSeconds! < durationMin
              ? durationMin
              : durationSeconds),
      chromaEnabled: chromaEnabled,
      chromaColor: chromaColor,
      chromaStrength: chromaStrength < chromaStrengthMin
          ? chromaStrengthMin
          : (chromaStrength > chromaStrengthMax
              ? chromaStrengthMax
              : chromaStrength),
      blend: blend,
      // The motion track rides through untouched: its keys
      // are the user's own authored values, pinned by the
      // sampler's own clamps when read — there is no range
      // here to pin them to (the blend's habit).
      motion: motion,
    );
  }

  // This overlay as a plain JSON map for the project auto-save.
  // A null length stays null in the map — "to the end" is a
  // real choice, not a missing value. The free place's halves
  // ride the same way: both null while the named spot rules.
  Map<String, dynamic> toJson() {
    return {
      'enabled': enabled,
      'sourcePath': sourcePath,
      'isImage': isImage,
      'position': position.name,
      'freeX': freeX,
      'freeY': freeY,
      'sizePercent': sizePercent,
      'opacity': opacity,
      'startSeconds': startSeconds,
      'durationSeconds': durationSeconds,
      'chromaEnabled': chromaEnabled,
      'chromaColor': chromaColor.name,
      'chromaStrength': chromaStrength,
      'blend': blend.name,
      // The motion track's own map, or null when no Move is
      // on — the key stays either way (the title map's
      // habit), so the shape of a save never depends on the
      // choice.
      'motion': motion?.toJson(),
    };
  }

  // Rebuilds an overlay from its toJson map. Lenient, in the
  // house style: an unknown position name falls back to the
  // default corner, missing numbers to the defaults, and the
  // numbers are pinned to their ranges — a save from before
  // the overlay existed is never even passed here (the project
  // reads its 'overlay' key leniently), and a hand-mangled
  // save can never push a slider outside its range.
  factory OverlaySettings.fromJson(Map<String, dynamic> json) {
    // The saved spot, matched by enum name.
    var position = OverlayPosition.bottomRight;
    for (final value in OverlayPosition.values) {
      if (value.name == json['position']) position = value;
    }
    // The saved screen colour, matched by enum name (a save
    // from before the key existed has none — the default).
    var chromaColor = ChromaColor.green;
    for (final value in ChromaColor.values) {
      if (value.name == json['chromaColor']) chromaColor = value;
    }
    // The saved mix, matched by enum name (a save from
    // before the choice existed has none — plain Normal).
    var blend = OverlayBlend.normal;
    for (final value in OverlayBlend.values) {
      if (value.name == json['blend']) blend = value;
    }
    return OverlaySettings(
      enabled: json['enabled'] as bool? ?? false,
      sourcePath: json['sourcePath'] as String?,
      isImage: json['isImage'] as bool? ?? false,
      position: position,
      // The free place, read leniently like the rest: a save
      // from before it existed carries neither key and loads
      // with the named spot in force.
      freeX: (json['freeX'] as num?)?.toDouble(),
      freeY: (json['freeY'] as num?)?.toDouble(),
      sizePercent: (json['sizePercent'] as num?)?.toInt() ?? sizeDefault,
      opacity: (json['opacity'] as num?)?.toInt() ?? 100,
      startSeconds: (json['startSeconds'] as num?)?.toDouble() ?? 0,
      durationSeconds: (json['durationSeconds'] as num?)?.toDouble(),
      chromaEnabled: json['chromaEnabled'] as bool? ?? false,
      chromaColor: chromaColor,
      chromaStrength: (json['chromaStrength'] as num?)?.toInt() ??
          chromaStrengthDefault,
      blend: blend,
      // The motion key is read leniently the same way (the
      // title's read): a save from before Moves existed has
      // none, and a damaged one reads as no track through
      // MotionTrack.fromJson's own leniency — never a crash.
      motion: json['motion'] is Map
          ? MotionTrack.fromJson(
              (json['motion'] as Map).cast<String, dynamic>(),
            )
          : null,
    ).clamped();
  }

  // Returns a copy with the given fields changed. [clearSource]
  // drops the picked file (the panel's "Take overlay off" —
  // the placement and timing stay, ready for the next file);
  // [clearDuration] returns the length to "to the end";
  // [clearFreePlace] drops the free place, returning the
  // overlay to its named spot (the panel's position setter
  // and its "Back to the grid" button both use it);
  // [clearMotion] is the one way to REMOVE the motion track:
  // a plain copyWith cannot express "set motion back to
  // null", so clearing is an explicit flag (the title's
  // habit).
  OverlaySettings copyWith({
    bool? enabled,
    String? sourcePath,
    bool clearSource = false,
    bool? isImage,
    OverlayPosition? position,
    double? freeX,
    double? freeY,
    bool clearFreePlace = false,
    int? sizePercent,
    int? opacity,
    double? startSeconds,
    double? durationSeconds,
    bool clearDuration = false,
    bool? chromaEnabled,
    ChromaColor? chromaColor,
    int? chromaStrength,
    OverlayBlend? blend,
    MotionTrack? motion,
    bool clearMotion = false,
  }) {
    return OverlaySettings(
      enabled: enabled ?? this.enabled,
      sourcePath: clearSource ? null : (sourcePath ?? this.sourcePath),
      isImage: isImage ?? this.isImage,
      position: position ?? this.position,
      freeX: clearFreePlace ? null : (freeX ?? this.freeX),
      freeY: clearFreePlace ? null : (freeY ?? this.freeY),
      sizePercent: sizePercent ?? this.sizePercent,
      opacity: opacity ?? this.opacity,
      startSeconds: startSeconds ?? this.startSeconds,
      durationSeconds:
          clearDuration ? null : (durationSeconds ?? this.durationSeconds),
      chromaEnabled: chromaEnabled ?? this.chromaEnabled,
      chromaColor: chromaColor ?? this.chromaColor,
      chromaStrength: chromaStrength ?? this.chromaStrength,
      blend: blend ?? this.blend,
      motion: clearMotion ? null : (motion ?? this.motion),
    );
  }

  // True when two tracks are the same track (both absent, or
  // the same keys): MotionTrack carries no equality of its
  // own, so the comparison goes through the JSON maps — the
  // doubles then compare exactly as stored (the saved look's
  // sameLookAs habit, storage/looks_store.dart).
  static bool _sameMotion(MotionTrack? a, MotionTrack? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    return jsonEncode(a.toJson()) == jsonEncode(b.toJson());
  }

  // Two overlays are equal when every field matches (the logo
  // settings' equality habit — plain values compare by value,
  // so tests and the panel can compare directly).
  @override
  bool operator ==(Object other) =>
      other is OverlaySettings &&
      other.enabled == enabled &&
      other.sourcePath == sourcePath &&
      other.isImage == isImage &&
      other.position == position &&
      other.freeX == freeX &&
      other.freeY == freeY &&
      other.sizePercent == sizePercent &&
      other.opacity == opacity &&
      other.startSeconds == startSeconds &&
      other.durationSeconds == durationSeconds &&
      other.chromaEnabled == chromaEnabled &&
      other.chromaColor == chromaColor &&
      other.chromaStrength == chromaStrength &&
      other.blend == blend &&
      _sameMotion(other.motion, motion);

  @override
  int get hashCode => Object.hash(
        enabled,
        sourcePath,
        isImage,
        position,
        freeX,
        freeY,
        sizePercent,
        opacity,
        startSeconds,
        durationSeconds,
        chromaEnabled,
        chromaColor,
        chromaStrength,
        blend,
        // The track's stored text (null without one): the
        // same value _sameMotion compares, so equal overlays
        // hash equal.
        motion == null ? null : jsonEncode(motion!.toJson()),
      );
}
