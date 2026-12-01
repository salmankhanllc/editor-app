// sticker_settings.dart — the project's one sticker: a single emoji,
// a graphic badge, or one of the user's OWN photos (My Stickers,
// wave 39), shown over the exported video, CapCut style.
//
// Like the title, the sticker is PROJECT-wide (one sticker per
// project) and lives on the Project value, so editing it is an
// ordinary undoable edit. It deliberately reuses the title's
// placement vocabulary — the same three positions, the same three
// sizes, the same three timings (title_settings.dart) — because the
// two overlays are placed by the very same PNG-overlay step of the
// export: at export time the chosen emoji is drawn into a PNG and
// the command builder overlays that PNG on the finished video,
// exactly like the title PNG. A photo sticker rides the same step:
// the export resizes the photo itself into the sticker PNG (its
// aspect kept), so the builder never knows which kind it placed.
// This file only DESCRIBES the choice.

import 'motion_track.dart';
import 'title_settings.dart';

// The result line spoken when an export's sticker is one of the
// user's own photos whose file is no longer on the phone: the
// video is still made — WITHOUT the sticker — and the gap is
// named in these exact words (the missing-part rule: never a
// silent swap, never a failed export over a missing sticker).
const String stickerImageMissingVideoMessage =
    'The sticker photo could not be found, so the video was '
    'made without it.';

// The photo editor's twin of the line above, for a photo save
// whose sticker photo has left the phone.
const String stickerImageMissingPhotoMessage =
    'The sticker photo could not be found, so the photo was '
    'made without it.';

// The emoji the Sticker panel offers, in display order: the faces,
// reactions and celebration marks people reach for most in a video.
// Written as escapes where the emoji is a multi-codepoint sequence
// (the heart carries a variation selector) so the exact characters
// are unambiguous in source.
const List<String> stickerEmojiChoices = [
  '😂', // face with tears of joy
  '❤️', // red heart (U+2764 U+FE0F)
  '🔥', // fire
  '⭐', // star
  '👍', // thumbs up
  '🎉', // party popper
  '😍', // smiling face with heart-eyes
  '😎', // smiling face with sunglasses
  '💯', // hundred points
  '✨', // sparkles
  '🎵', // musical note
  '👏', // clapping hands
  '🙏', // folded hands
  '💪', // flexed biceps
  '🌟', // glowing star
  '🎂', // birthday cake
  '⚽', // soccer ball
  '🏆', // trophy
  '💡', // light bulb
  '📌', // pushpin
  '✅', // check mark button
  '❌', // cross mark
  '⏰', // alarm clock
];

// The graphic call-to-action badges the Sticker panel offers
// alongside the emoji: the LIKE / SUBSCRIBE / SHARE pills every
// short-video maker reaches for. A badge is drawn by the same PNG
// renderer as everything else — a rounded pill filled with
// [argb] and its [text] in bold white — and from the model down it
// is simply another sticker choice: same one slot, same position /
// size / timing controls, same overlay step in the export.
enum StickerBadge {
  // The classic red subscribe pill.
  subscribe('SUBSCRIBE', 0xFFE53935),

  // A friendly blue like pill.
  like('LIKE', 0xFF1E88E5),

  // A teal-green share pill.
  share('SHARE', 0xFF00897B),

  // A purple follow pill.
  follow('FOLLOW', 0xFF8E24AA),

  // A warm orange thank-you pill.
  thankYou('THANK YOU', 0xFFFB8C00),

  // The recording badge: a dark pill with a red dot before the
  // words (the renderer paints the ● red and the REC white — see
  // title_png.dart).
  rec('● REC', 0xFF212121);

  // Enums with fields need a const constructor.
  const StickerBadge(this.text, this.argb);

  // The words drawn on the pill.
  final String text;

  // The pill's fill colour as a 32-bit ARGB integer.
  final int argb;
}

// The whole sticker of a project: which emoji OR which badge OR
// which of the user's own photos, plus its position, size, timing
// and keyframe motion. Immutable, like every other model value
// here. An empty [emoji] with no [badge] and no [imagePath] means
// "no sticker" — the export then adds nothing. Choosing one kind
// clears the others (the panels enforce that in their copyWith
// calls): a project has ONE sticker.
class StickerSettings {
  // The chosen emoji ('' = no emoji). One of
  // [stickerEmojiChoices] when it comes from the panel, but the
  // model accepts any string — the renderer draws whatever it is
  // given.
  final String emoji;

  // The chosen badge (null = no badge). When set, it — not the
  // emoji — is the sticker that gets drawn.
  final StickerBadge? badge;

  // The chosen OWN photo ('' = no photo sticker): the path of
  // the app's-own-storage copy the My Stickers shelf keeps
  // (storage/my_stickers_store.dart) — never the picker's path,
  // which the system may clear. When set, it — not the emoji or
  // the badge — is the sticker that gets drawn: the export
  // resizes the photo into the sticker PNG, keeping its aspect.
  // A photo whose file has left the phone is not silently
  // swapped: the export proceeds WITHOUT a sticker and names
  // the gap in its result line (the missing-part rule).
  final String imagePath;

  // Where the sticker sits on the frame (the title's positions).
  final TitlePosition position;

  // How big the sticker is drawn (the title's sizes).
  final TitleSize size;

  // How long the sticker stays on screen (the title's timings).
  final TitleTiming timing;

  // The sticker's keyframe track (models/motion_track.dart),
  // when a named Move from the Sticker panel's Movement section
  // is on: the sticker's centre and size travel along the track
  // across its timing window, baked by the export as one PNG per
  // sampled moment — the title's motion machinery, shared. Null
  // — the default, and what every save from before Moves existed
  // loads — is no movement: the sticker sits at [position] for
  // its whole timing, exactly as it always has.
  final MotionTrack? motion;

  const StickerSettings({
    this.emoji = '',
    this.badge,
    this.imagePath = '',
    this.position = TitlePosition.bottom,
    this.size = TitleSize.medium,
    this.timing = TitleTiming.wholeVideo,
    this.motion,
  });

  // True when there is a sticker to draw (an emoji, a badge, or
  // one of the user's own photos).
  bool get hasSticker =>
      emoji.isNotEmpty || badge != null || imagePath.isNotEmpty;

  // This sticker as a plain JSON map for the project auto-save: the
  // emoji itself, the badge by enum name (null when none), the
  // photo sticker's stored path, plus every choice by enum name.
  Map<String, dynamic> toJson() {
    return {
      'emoji': emoji,
      'badge': badge?.name,
      // The photo sticker's path ('' when none) — the key stays
      // either way, so the save's shape never changes.
      'imagePath': imagePath,
      'position': position.name,
      'size': size.name,
      'timing': timing.name,
      // The motion track's own map, or null when no Move is on —
      // the key stays either way, so the save's shape never
      // changes (the title map's habit).
      'motion': motion?.toJson(),
    };
  }

  // Rebuilds a sticker from its toJson map. Throws on a missing or
  // wrongly-typed field (the project store treats that as an
  // unreadable save); unknown enum names fall back to the defaults,
  // the same damaged-value habit as the title's fromJson. The badge
  // key is read leniently (absent = no badge): saves written before
  // badges existed must still load.
  factory StickerSettings.fromJson(Map<String, dynamic> json) {
    // Matches one choice by its enum name, keeping [fallback] when
    // the saved name matches nothing.
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) {
      for (final value in values) {
        if (value.name == name) return value;
      }
      return fallback;
    }

    // The saved badge, when the name matches a known one.
    StickerBadge? badge;
    for (final value in StickerBadge.values) {
      if (value.name == json['badge']) badge = value;
    }

    return StickerSettings(
      emoji: json['emoji'] as String,
      badge: badge,
      // The photo sticker's path, read leniently like the badge:
      // saves written before photo stickers existed carry no
      // imagePath key and load with no photo sticker.
      imagePath: json['imagePath'] is String ? json['imagePath'] as String : '',
      position:
          pick(TitlePosition.values, json['position'], TitlePosition.bottom),
      size: pick(TitleSize.values, json['size'], TitleSize.medium),
      timing:
          pick(TitleTiming.values, json['timing'], TitleTiming.wholeVideo),
      // The motion key is read leniently the same way: a save
      // from before Moves existed carries no track (or a null
      // one) and loads still, exactly as it was saved.
      motion: json['motion'] is Map
          ? MotionTrack.fromJson(
              (json['motion'] as Map).cast<String, dynamic>(),
            )
          : null,
    );
  }

  // Returns a copy with the given fields changed. [clearBadge] is
  // the one way to REMOVE the badge: a plain copyWith cannot
  // express "set badge back to null", so clearing is an explicit
  // flag, the same habit as the audio model's clearMusic.
  // [clearImage] does the same job for the photo sticker, and
  // [clearMotion] for the motion track.
  StickerSettings copyWith({
    String? emoji,
    StickerBadge? badge,
    String? imagePath,
    TitlePosition? position,
    TitleSize? size,
    TitleTiming? timing,
    MotionTrack? motion,
    bool clearBadge = false,
    bool clearImage = false,
    bool clearMotion = false,
  }) {
    return StickerSettings(
      emoji: emoji ?? this.emoji,
      badge: clearBadge ? null : (badge ?? this.badge),
      imagePath: clearImage ? '' : (imagePath ?? this.imagePath),
      position: position ?? this.position,
      size: size ?? this.size,
      timing: timing ?? this.timing,
      motion: clearMotion ? null : (motion ?? this.motion),
    );
  }
}
