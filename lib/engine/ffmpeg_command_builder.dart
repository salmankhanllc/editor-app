// ffmpeg_command_builder.dart — builds the ONE ffmpeg command that turns
// a Project into a finished MP4.
//
// This class is pure Dart: it only produces the argument list, it never
// runs anything. That separation matters:
//   * the builder can be unit-tested exactly (see the builder test), and
//   * the RUNNER behind it can change (system ffmpeg process on desktop,
//     ffmpeg-kit on Android) without the builder changing at all.
//
// How the command works, per clip:
//   1. `-ss <trimStart> -t <trim length> -i <file>` reads only the used
//      window of each source file (the window is in SOURCE time — the
//      clip's speed is applied later, inside the filter graph).
//   2. A filter chain scales each clip into the chosen canvas (keeping the
//      picture's shape, never stretching — the leftover space is filled
//      per the project's Background choice: black bars, a flat colour,
//      or the clip itself scaled to cover and blurred), applies
//      the clip's speed (setpts on video, atempo on audio) when it is not
//      1x — or, when the clip carries a speed curve, the piecewise
//      split/trim/concat composition that plays each piece of the
//      clip at its own speed — normalises frame rate / pixel format,
//      applies the project's
//      colour look (the graded branch — preset or imported LUT, plus
//      the Character bundle inside it — plus the
//      adjustments) when one is set — a branch below full intensity is
//      blended with the original picture at that strength — then
//      applies the clip's own effect
//      when it has one, and normalises audio to 48 kHz stereo. A clip
//      with a Voice Fix (models/audio_fix.dart) runs that chain inside
//      its own audio segment, right after the speed stage — before
//      the join, so the music mix and the ducking sidechain downstream
//      hear the fixed sound. Clips
//      WITHOUT audio get a generated silent track of the same length,
//      so every clip has both streams and the joins below can treat
//      them uniformly. A clip that freezes its ending (wave 55 —
//      models/clip.dart) appends its hold INSIDE its own segment:
//      tpad clones of the last frame on the video, the same length
//      of generated silence on the audio, so the segment lasts
//      exactly Clip.effectiveDuration and the joins treat the hold
//      like any other stretch of the clip.
//   3. The prepared clips are joined in timeline order. With no
//      transition chosen this is the plain `concat` join, byte-for-byte
//      the graph this builder has always produced. With a transition,
//      the video goes through a chain of `xfade` filters (each segment
//      first normalised with settb=AVTB, which xfade demands) and the
//      audio mirrors it with `acrossfade`, so picture and sound blend
//      over the same span and the total shrinks by one transition
//      length per join.
//   4. When the project has a title and/or a sticker, their PNGs
//      (drawn by title_png.dart) are added as looped inputs after the
//      clips and overlaid on the JOINED video in order — title first,
//      sticker second — after the concat/xfade and after the
//      per-segment look, so they sit on the final picture whichever
//      join was used. A title with an entrance animation still rides
//      this step: Rise/Fade pre-filter the one PNG (an alpha fade,
//      plus a time-varying y for Rise), and Typewriter adds one PNG
//      input per growing prefix of the text and steps through them
//      with enable windows. A title or sticker with a keyframe
//      MOTION track rides it the same way — one PNG input per baked
//      frame of the track, each placed at its sampled centre for
//      its slice of the window — and a title's track replaces its
//      entrance animation outright.
//   4b. Placed ANIMATED STICKERS (wave 78) ride the same step:
//      each placement's animated PNG file (drawn and encoded by
//      engine/animated_sticker_service.dart) is added as a looped,
//      window-capped input AFTER the placed sounds' files — last,
//      so no earlier input's index moves — and overlaid after the
//      picture-in-picture overlay and before the captions, at its
//      placement's centre and size, enabled only inside its
//      window. A project with none builds byte-identically to one
//      made before they existed.
//   5. When the project has background music (or its own sound is
//      muted), the joined audio is finished AFTER the join: the clips'
//      sound is set to its level (zero when muted) and, with music,
//      mixed with the music file — added as a looped input after the
//      overlay PNGs and trimmed in the graph to the video's exact
//      length, with the music's optional 1-second fade in/out applied
//      on its branch. Two wave-5 refinements ride this step, each
//      absent from the graph unless chosen: the music's volume
//      ENVELOPE replaces its flat volume with a per-frame expression
//      through the user's points, and DUCKING splits the clips'
//      sound so one copy keys a sidechain compressor on the music
//      branch, dipping the music while the clips' sound plays. With
//      neither music nor mute the graph is exactly the one this
//      builder has always produced.
//   5b. When the project asks to even out its loudness, one last
//      statement runs the finished audio through loudnorm aimed at
//      -14 LUFS and the output maps that stream instead of [aout].
//      Off, the map and the graph are exactly as they always were.
//   6. The result is encoded as H.264 + AAC in an MP4 with faststart
//      (metadata first, so players start quickly).

import '../models/audio_settings.dart';
import '../models/background_settings.dart';
import '../models/captions.dart';
import '../models/clip.dart';
import '../models/clip_effect.dart';
import '../models/logo_settings.dart';
import '../models/motion_track.dart';
import '../models/overlay_settings.dart';
import '../models/placed_sound.dart';
import '../models/project.dart';
import '../models/sticker_settings.dart';
import '../models/title_settings.dart';
import '../models/transition.dart';

// One baked frame of a motion track (models/motion_track.dart):
// the PNG drawn for one sampled moment of the track — the item
// rendered at that moment's scale — plus where its CENTRE sits at
// that moment, as fractions of the frame. The export renders one
// of these per sample (see motionSampleStep/motionSampleCount in
// the model); the builder steps through them with enable windows,
// exactly the Typewriter's per-state pattern, except that each
// frame also carries its own placement.
class OverlayMotionFrame {
  // Path of the PNG file holding this moment's drawn item.
  final String pngPath;

  // The item's centre as a fraction of the frame's width (0 =
  // left edge, 1 = right edge; outside values are off-canvas).
  final double centerX;

  // The item's centre as a fraction of the frame's height (0 =
  // top edge, 1 = bottom edge; outside values are off-canvas).
  final double centerY;

  const OverlayMotionFrame({
    required this.pngPath,
    required this.centerX,
    required this.centerY,
  });
}

// Everything the builder needs to overlay a title: the PNG file the
// title_png service drew, plus the placement and timing choices from
// the project's TitleSettings (the words, size and colour are already
// baked into the PNG itself), plus the entrance-animation choices:
// for Typewriter, one extra PNG per growing prefix of the text.
class TitleOverlay {
  // Path of the PNG file holding the drawn title text. For a
  // Typewriter title this is the FULL text's PNG (kept for the
  // record; the builder steps through [prefixPngPaths] instead).
  final String pngPath;

  // Where on the frame the title sits.
  final TitlePosition position;

  // How long the title stays on screen.
  final TitleTiming timing;

  // How the title arrives (from TitleSettings.animation). None —
  // the default — keeps the overlay exactly as it has always been.
  final TitleAnimation animation;

  // Typewriter only: the drawn PNGs of the title's growing
  // prefixes, in order (prefix k shows the first k+1 characters).
  // Each becomes its own looped input. Empty for every other
  // animation — and a Typewriter overlay with no prefix PNGs falls
  // back to the plain single-PNG overlay rather than failing.
  final List<String> prefixPngPaths;

  // Typewriter only: how long each prefix stays before the next
  // character lands (TitleSettings.typewriterStep computes it).
  final Duration typewriterStep;

  // Motion only: the baked frames of the title's keyframe track,
  // in order (frame k shows for [motionStep] from k × motionStep).
  // Each becomes its own looped input. When non-empty the track
  // REPLACES [animation] entirely — the builder never looks at the
  // animation or the prefix frames (the export does not even
  // render them), because the track IS the title's movement.
  // Empty for every title without a Move, which keeps the overlay
  // exactly as it has always been.
  final List<OverlayMotionFrame> motionFrames;

  // Motion only: how long each baked frame stays before the next
  // one replaces it (the export's sampling step — see
  // motionSampleStep in models/motion_track.dart).
  final Duration motionStep;

  // Direct Clips only (wave 80): the fraction of the frame's
  // height the title's CENTRE sits at, when the render names
  // one — the facecam layout's seam is a place no TitlePosition
  // names, and the seam-straddling title is placed by it (the
  // motion steps' centre spelling: fraction × H − h/2). It
  // speaks only in the PLAIN step (no animation, no motion
  // track — the combination the Direct Clips render uses);
  // null — the default — keeps [position] in charge and every
  // older build's arguments byte-identical.
  final double? yFraction;

  // Direct Clips only (wave 86): the second the title
  // APPEARS, when the render names one later than the
  // clip's start — a Showcase clip's opening title card
  // holds the frame first, and the moment's own title
  // takes over when the card leaves. It speaks only in
  // the PLAIN step (the same combination as [yFraction]:
  // no animation, no motion track); 0 — the default —
  // keeps the title standing from the first frame and
  // every older build's arguments byte-identical.
  final double startSeconds;

  // Direct Clips only (wave 89): how far the title's
  // whole TIMING WINDOW shifts later, when the clip's
  // own content starts late — a Hook Teaser clip opens
  // with the moment's peak, and the moment itself (the
  // thing the title names) only starts when the teaser
  // ends, so a timed title's window is measured from
  // THERE: the title appears at the later of
  // [startSeconds] and this shift, and a first-3s /
  // first-5s title closes this many seconds past its
  // standing close. It speaks only in the PLAIN step,
  // like [startSeconds]; 0 — the default — keeps every
  // older build's arguments byte-identical.
  final double shiftSeconds;

  const TitleOverlay({
    required this.pngPath,
    required this.position,
    required this.timing,
    this.animation = TitleAnimation.none,
    this.prefixPngPaths = const [],
    this.typewriterStep = Duration.zero,
    this.motionFrames = const [],
    this.motionStep = Duration.zero,
    this.yFraction,
    this.startSeconds = 0,
    this.shiftSeconds = 0,
  });
}

// Everything the builder needs to overlay a sticker: the PNG file
// the renderer drew (an emoji glyph or a graphic badge — the builder
// neither knows nor cares which), plus the placement and timing
// choices from the project's StickerSettings. It rides exactly the
// same overlay step as the title; when both are present the title
// goes on first and the sticker over it.
class StickerOverlay {
  // Path of the PNG file holding the drawn sticker.
  final String pngPath;

  // Where on the frame the sticker sits.
  final TitlePosition position;

  // How long the sticker stays on screen.
  final TitleTiming timing;

  // Motion only: the baked frames of the sticker's keyframe
  // track, in order — the title's [TitleOverlay.motionFrames]
  // machinery, shared. Empty for every sticker without a Move.
  final List<OverlayMotionFrame> motionFrames;

  // Motion only: how long each baked frame stays (see
  // [TitleOverlay.motionStep]).
  final Duration motionStep;

  const StickerOverlay({
    required this.pngPath,
    required this.position,
    required this.timing,
    this.motionFrames = const [],
    this.motionStep = Duration.zero,
  });
}

// Everything the builder needs to overlay the user's brand
// logo: the logo FILE itself (from the My Brand kit — unlike
// the title and sticker, the logo is not drawn into a PNG by
// the app; the file the user picked IS the picture), plus the
// placement from the project's LogoSettings (models/
// logo_settings.dart). The builder adds the file as its own
// input — after the music input, so every earlier input index
// keeps its number — scales it to [sizePercent] of the frame
// width, fades its alpha by [opacity], and overlays it in the
// chosen corner AFTER the sticker stage, so the brand mark
// sits on top of everything, the way a watermark does.
class LogoOverlay {
  // Path of the logo image file (the app's-own-storage copy the
  // brand kit keeps — storage/logo_store.dart).
  final String filePath;

  // Which corner of the frame the logo sits in.
  final LogoPosition position;

  // How wide the logo is drawn, as a percentage of the frame's
  // width (5–40 — the model's range; the builder trusts it).
  final int sizePercent;

  // How solid the logo is drawn, 0–100 (100 = the file exactly
  // as it is; the alpha fade is skipped entirely at 100).
  final int opacity;

  const LogoOverlay({
    required this.filePath,
    required this.position,
    required this.sizePercent,
    required this.opacity,
  });

  // The margin between the logo and the frame's edges, as a
  // fraction of the frame's width/height: close enough to the
  // corner to read as a corner mark, far enough in never to
  // touch the edge. Written as ffmpeg expression text — the
  // overlay expressions below are built from it.
  static const String marginFraction = '0.03';
}

// Everything the builder needs to overlay the project's
// picture-in-picture overlay: the picked FILE itself (a video
// or a photo — like the logo, the file the user picked IS the
// picture, not a drawn PNG) plus the placement and timing from
// the project's OverlaySettings (models/overlay_settings.dart).
// The builder adds the file as its own input — after the logo
// input, so every earlier input index keeps its number —
// prepares it (its background keyed away first when
// [chromaEnabled] is set, then scaled to [sizePercent] of the
// frame width, faded by [opacity], and time-shifted so its
// own first frame lands at [startSeconds] on the project's
// timeline), and overlays it AFTER the logo stage: the
// overlay is the topmost layer of the picture.
class MediaOverlay {
  // Path of the picked overlay file (a video or a photo).
  final String filePath;

  // True when the file is a photo: it is looped as a still for
  // its whole window. False for a video: it plays from its own
  // beginning at the window's start, looped to fill the window
  // when it is shorter than the window.
  final bool isImage;

  // Where on the frame the overlay sits.
  final OverlayPosition position;

  // The FREE place's centre, as frame fractions (the model's
  // freeX/freeY, carried through): while BOTH are set, the
  // overlay's centre lands on that point of the frame and
  // [position] is not consulted. Both null — the default —
  // keeps every older build's arguments byte-identical. The
  // values arrive already pinned to the model's 0.05–0.95
  // range; the builder trusts them, like the size below.
  final double? freeX;
  final double? freeY;

  // How wide the overlay is drawn, as a percentage of the
  // frame's width (10–80 — the model's range; the builder
  // trusts it).
  final int sizePercent;

  // How solid the overlay is drawn, 0–100 (100 = the file
  // exactly as it is; the alpha fade is skipped entirely at
  // 100).
  final int opacity;

  // When the overlay appears, in seconds from the start of
  // the project's timeline.
  final double startSeconds;

  // How long the overlay stays, in seconds from
  // [startSeconds] — or null for "to the end of the video".
  final double? durationSeconds;

  // True when the overlay's background is keyed away before
  // it is laid down (chroma key): the screen colour named by
  // [chromaColor] turns transparent. The editor only ever
  // sets this for a VIDEO overlay (a photo has no screen to
  // remove), and the default false keeps every older build's
  // arguments byte-identical.
  final bool chromaEnabled;

  // Which screen colour the key removes.
  final ChromaColor chromaColor;

  // How hard the key pulls, 0–100 (the model's scale); the
  // ffmpeg similarity it means is [chromaSimilarity].
  final int chromaStrength;

  // How the overlay mixes with the picture under it (wave
  // 49): normal — the default — is the plain overlay-filter
  // lay-down this step has always written, byte-identical;
  // multiply / screen take the blend branch instead (see
  // _mediaOverlaySteps). The default keeps every older
  // build's arguments byte-identical.
  final OverlayBlend blend;

  // The overlay's keyframe track (wave 52 — models/
  // motion_track.dart, the title's and sticker's shared
  // shape), or null for no movement. A title's track is
  // baked into per-frame PNGs before the builder ever sees
  // it; a live stream cannot be, so this track reaches the
  // builder whole and _mediaOverlaySteps spells it as
  // ffmpeg expressions on the overlay's placement and
  // scale instead. The default null keeps every older
  // build's arguments byte-identical.
  final MotionTrack? motion;

  const MediaOverlay({
    required this.filePath,
    required this.isImage,
    required this.position,
    this.freeX,
    this.freeY,
    required this.sizePercent,
    required this.opacity,
    required this.startSeconds,
    required this.durationSeconds,
    this.chromaEnabled = false,
    this.chromaColor = ChromaColor.green,
    this.chromaStrength = OverlaySettings.chromaStrengthDefault,
    this.blend = OverlayBlend.normal,
    this.motion,
  });

  // The ffmpeg blend mode [blend] names (the blend filter's
  // all_mode words), or null for Normal — Normal never
  // reaches the blend filter at all.
  String? get blendModeName => switch (blend) {
        OverlayBlend.normal => null,
        OverlayBlend.multiply => 'multiply',
        OverlayBlend.screen => 'screen',
      };

  // The lutrgb spelling of the blend's NEUTRAL colour — the
  // colour that leaves the picture unchanged under [blend]:
  // white under multiply (every channel times 1), black
  // under screen (every channel screened with 0). The blend
  // branch paints its canvas this colour, so the picture
  // outside the overlay's rectangle blends with nothing.
  // (Normal never paints a canvas; it reads as white here
  // only so the getter has a total answer.)
  String get blendNeutralLut => switch (blend) {
        OverlayBlend.multiply => 'r=255:g=255:b=255',
        OverlayBlend.screen => 'r=0:g=0:b=0',
        OverlayBlend.normal => 'r=255:g=255:b=255',
      };

  // True when a free place is in force: both halves of the
  // centre are set (the model's rule, mirrored).
  bool get hasFreePlace => freeX != null && freeY != null;

  // The ffmpeg chromakey similarity [chromaStrength] means —
  // the model's measured line (OverlaySettings
  // .chromaSimilarityFor), so the panel's number and the
  // filter's number can never drift apart.
  double get chromaSimilarity =>
      OverlaySettings.chromaSimilarityFor(chromaStrength);

  // The key colour as ffmpeg spells it: pure green or pure
  // blue, the colours screens are shot in.
  String get chromaKeyHex => switch (chromaColor) {
        ChromaColor.green => '0x00FF00',
        ChromaColor.blue => '0x0000FF',
      };

  // The despill filter's screen type for [chromaColor]:
  // despill picks up the colour fringe the key leaves on the
  // subject's edges, and it names its screens in words.
  String get chromaDespillType => switch (chromaColor) {
        ChromaColor.green => 'green',
        ChromaColor.blue => 'blue',
      };

  // The moment the overlay leaves, in seconds on a timeline
  // [totalDuration] long: start + length, or the timeline's
  // own end when the length is "to the end" — the same rule
  // the model states (OverlaySettings.endSeconds), written
  // here for the builder's own value the way LogoOverlay
  // carries its own fields.
  double endSeconds(Duration totalDuration) {
    // The timeline's length in fractional seconds.
    final total = totalDuration.inMilliseconds / 1000;
    // Start + length, pinned to the timeline's own end.
    var end =
        durationSeconds == null ? total : startSeconds + durationSeconds!;
    if (end > total) end = total;
    if (end < startSeconds) end = startSeconds;
    return end;
  }

  // How much of the file the export reads, in seconds: the
  // window from the overlay's start to its end on a timeline
  // [totalDuration] long. The input is capped at exactly this
  // much (looped to fill it when the file is shorter).
  double windowSeconds(Duration totalDuration) =>
      endSeconds(totalDuration) - startSeconds;
}

// Everything the builder needs to overlay ONE caption line: the
// PNG file the title renderer drew for the line's words in the
// caption style (the words, size, colour and backing bar are
// already baked into the PNG itself), plus the line's window on
// the project's timeline. One of these per caption line — the
// editor builds the list from the project's CaptionSettings
// (models/captions.dart), in the settings' sorted order, and
// the builder lays them down in that order, so when two lines
// overlap the LATER line draws on top (the model's rule).
class CaptionOverlay {
  // Path of the PNG file holding the drawn caption line.
  final String pngPath;

  // When the line appears, in seconds from the start of the
  // project's timeline.
  final double startSeconds;

  // When the line leaves, in seconds from the start of the
  // project's timeline. The builder pins the window to the
  // video's own length (see build()), so a line may name an
  // end past the last frame and still draw for its covered
  // part.
  final double endSeconds;

  // Direct Clips only (wave 80): the fraction of the frame's
  // height the line's TOP sits at, when the render names one —
  // a clip's captions stand just under its title, a place the
  // caption's standing bottom placement does not name. Null —
  // the default — keeps the bottom placement and every older
  // build's arguments byte-identical.
  final double? topFraction;

  const CaptionOverlay({
    required this.pngPath,
    required this.startSeconds,
    required this.endSeconds,
    this.topFraction,
  });
}

// Everything the builder needs to overlay a PRE-RENDERED
// caption strip (wave 83): ONE animated PNG file holding a
// whole export's caption band as timed frames — every
// caption state already drawn into it (the words, the lit
// word walking, the empty stretches transparent), at the
// band's own height, standing in for the per-line
// CaptionOverlay list. It exists because the per-line
// spelling's cost grows with the words: each line's PNG
// becomes a full-length looped input, and a word-dense
// clip (a Direct Clip's 90 timed words) built a graph of
// 90+ full-canvas looped streams that measured 4.8 GB of
// memory and died on a phone mid-render (the wave 82
// audit). The strip is ONE input and ONE overlay step,
// however many words it carries. The Direct Clips render
// builds the strip (engine/direct_clip_service.dart) and
// names it here INSTEAD of the caption list — a build
// names one or the other, never both (build() refuses
// the pair). With no strip named, every build's arguments
// stay byte-identical to the ones from before it existed.
class CaptionStripOverlay {
  // Path of the animated PNG file holding the drawn
  // caption band (its frames span the export's whole
  // length, its first frame at the timeline's start).
  final String filePath;

  // The fraction of the frame's height the band's TOP
  // sits at, when the render names one — a Direct Clip's
  // captions stand just under its title, the CaptionOverlay
  // topFraction's place. Null — the default — keeps the
  // captions' standing bottom placement.
  final double? topFraction;

  const CaptionStripOverlay({
    required this.filePath,
    this.topFraction,
  });
}

// Everything the builder needs to ZOOM one clip's
// picture (wave 86, the pro-finish styles): the zoom
// factor as an ffmpeg expression over t (seconds from
// the clip's start), composed by the factories below
// from plain numbers. The builder spells it the proven
// Slow Zoom way (see _effectChain): scale up per frame
// (eval=frame), then a centre crop spelled from t and
// the canvas alone brings every frame back to exactly
// the canvas size — ONE scale and ONE crop inside the
// clip's own segment chain, no new inputs, so the
// graph's memory stays in the league the caption
// strip set (the wave 83 discipline). A build names
// a zoom only for a ONE-clip project (the Direct
// Clips render is the only caller); build() refuses
// it for a longer timeline rather than guessing
// which clip it meant.
class ClipZoom {
  // The zoom factor expression over t, parentheses
  // included, e.g. "(1+0.12*t/30)" — 1 is no zoom.
  final String factor;

  const ClipZoom(this.factor);

  // A gentle punch-in across [span] (the clip's whole
  // length): the factor grows linearly from 1 to
  // 1 + [growth] (12% at the default) by the last
  // frame — the showcase edits' slow push-in.
  factory ClipZoom.gentle({
    required Duration span,
    double growth = 0.12,
  }) {
    // The span in fractional seconds (a zero-length
    // span would divide by zero in the expression —
    // the caller's clips are never empty, but the
    // factory refuses to spell a broken one).
    final spanSeconds = span.inMilliseconds / 1000;
    final safeSpan = spanSeconds > 0 ? spanSeconds : 1.0;
    return ClipZoom(
      '(1+${FfmpegCommandBuilder._fractionText(growth)}*t/'
      '${FfmpegCommandBuilder._fractionText(safeSpan)})',
    );
  }

  // A quick punch AT [atSeconds] (the moment's peak,
  // clip-local): the factor rises to 1 + [amount]
  // (18% at the default) exactly at the peak and is
  // back to 1 [halfWidthSeconds] either side of it —
  // a triangle over t, spelled with max/abs the Rise
  // animation's quoted-expression way.
  factory ClipZoom.punch({
    required double atSeconds,
    double amount = 0.18,
    double halfWidthSeconds = 0.45,
  }) {
    return ClipZoom(
      '(1+${FfmpegCommandBuilder._fractionText(amount)}*'
      'max(0,1-abs(t-${FfmpegCommandBuilder._fractionText(atSeconds)})/'
      '${FfmpegCommandBuilder._fractionText(halfWidthSeconds)}))',
    );
  }
}

// Everything the builder needs to FOLLOW A FACE
// with the frame (wave 91): a crop window — the
// tall canvas's own shape cut out of the landscape
// source — whose left edge travels a smoothed path
// across the clip (engine/face_track.dart builds
// the path from the face reader's samples). The
// crop runs at the HEAD of the clip's segment
// chain, before the fit: the fitted picture the
// rest of the graph sees is already the followed
// window. ONE crop filter with its x spelled as a
// function of t — the zoom knobs' expression
// discipline — and NO extra inputs, so the graph's
// memory stays in the league the caption strip set
// (the wave 83 discipline). A build names a follow
// crop only for a ONE-clip project (the Direct
// Clips render is the only caller); build() refuses
// it for a longer timeline, the zoom's own rule.
class ClipFollowCrop {
  // The crop window's size, in source pixels (the
  // source's full height, 9/16 of it across).
  final int width;
  final int height;

  // The window's top edge, in source pixels (the
  // window is centred vertically — face_track.dart
  // explains why the chase is horizontal only).
  final int y;

  // The path's keyframes: (clip-local seconds, the
  // window's left edge in source pixels), in time
  // order. Between two keyframes the edge moves in
  // a straight line; outside their span it holds.
  final List<({double atSeconds, double x})> keys;

  const ClipFollowCrop({
    required this.width,
    required this.height,
    required this.y,
    required this.keys,
  });

  // The crop's x as an ffmpeg expression over t:
  // nested ifs walking the keyframes, each span the
  // straight line between its two keys (the same
  // piecewise spelling the zoom's triangle uses,
  // one level per keyframe). A single keyframe — or
  // none — is a constant: the window stands still.
  String get xExpression {
    if (keys.isEmpty) return '0';
    // The tail past the last keyframe: its own x,
    // held.
    var expr = FfmpegCommandBuilder._fractionText(keys.last.x);
    // Fold the spans in from the end, so each if's
    // else is the rest of the path.
    for (var i = keys.length - 2; i >= 0; i--) {
      final a = keys[i];
      final b = keys[i + 1];
      // This span's slope (px per second); a span of
      // no length cannot stand in the path the track
      // builder made, but a zero guard keeps the
      // expression honest regardless.
      final spanSeconds = b.atSeconds - a.atSeconds;
      final slope = spanSeconds > 0 ? (b.x - a.x) / spanSeconds : 0.0;
      expr = 'if(lt(t,${FfmpegCommandBuilder._fractionText(b.atSeconds)}),'
          '${FfmpegCommandBuilder._fractionText(a.x)}'
          '+${FfmpegCommandBuilder._fractionText(slope)}'
          '*(t-${FfmpegCommandBuilder._fractionText(a.atSeconds)}),$expr)';
    }
    return expr;
  }
}

// Everything the builder needs to lay an opening
// TITLE CARD over a clip (wave 86, the Showcase
// style): ONE full-canvas PNG — the source video's
// own title and its channel, drawn in clean type by
// the title renderer over transparency — overlaid at
// the frame's origin for the card's opening window
// only. One input and one overlay step, like the
// caption strip's economy: the card never multiplies
// inputs however long its text runs. With no card
// named, every build's arguments stay byte-identical
// to the ones from before it existed.
class TitleCardOverlay {
  // Path of the full-canvas PNG holding the drawn
  // card (drawn at the export's own canvas size).
  final String pngPath;

  // How long the card stands, in seconds from the
  // clip's start (the Showcase card: 2).
  final double seconds;

  // How far the card's window is SHIFTED later, in
  // seconds (wave 89): the Hook Teaser moves the
  // whole moment — its card included — later by the
  // teaser's length, so the card stands over the
  // moment's own opening, never over the teaser. At
  // the default 0 the card's window is spelled
  // exactly as it always has been.
  final double shiftSeconds;

  const TitleCardOverlay({
    required this.pngPath,
    required this.seconds,
    this.shiftSeconds = 0,
  });
}

// Everything the builder needs to lay an animated
// FACT CARD over a clip (wave 88): ONE pre-rendered
// animated PNG holding the whole card animation —
// the panel, its staggered fact rows, the counting
// number — as timed frames at the band's own size,
// standing in for any per-frame spelling. It exists
// for the caption strip's reason (wave 83): the
// animation is baked into ONE file by the Direct
// Clips render (engine/fact_card.dart + the strip
// encode), so the export reads ONE extra input and
// runs ONE overlay step however long the card
// stands. The step shifts the strip onto its window
// (its first frame lands at [startSeconds]) and
// enables it only inside that window — the placed
// animated stickers' proven shape (wave 78). With
// no card named, every build's arguments stay
// byte-identical to the ones from before it existed.
class FactCardOverlay {
  // Path of the animated PNG file holding the drawn
  // card (its frames span the card's window, its
  // first frame at the window's start).
  final String filePath;

  // When the card appears, in seconds from the start
  // of the project's timeline.
  final double startSeconds;

  // How long the card stands, in seconds from
  // [startSeconds] — the strip file's own length.
  final double seconds;

  // The fraction of the frame's height the band's
  // TOP sits at: the render places the card clear of
  // the title and the caption band (see the Direct
  // Clips service), in the lower-middle of the frame
  // where the showcase samples' cards rest.
  final double topFraction;

  const FactCardOverlay({
    required this.filePath,
    required this.startSeconds,
    required this.seconds,
    required this.topFraction,
  });
}

// Everything the builder needs to overlay ONE placed
// animated sticker (wave 78): the placement's rendered
// animated PNG file (an APNG the sticker service drew —
// its frames, colours and loop are already baked into the
// file), plus the placement facts from the project's
// PlacedSticker (models/placed_sticker.dart): its window
// on the timeline, its centre on the frame, and its width
// as a share of the frame. One of these per placed
// sticker — the editor builds the list from the project's
// placements whose files are still on the phone, in the
// placements' sorted order, and the builder lays them
// down in that order, so when two stickers overlap the
// LATER placement draws on top (the captions' rule).
class AnimatedStickerOverlay {
  // Path of the APNG file holding the drawn animation.
  final String filePath;

  // When the sticker appears, in seconds from the start
  // of the project's timeline.
  final double startSeconds;

  // How long the sticker stays, in seconds from
  // [startSeconds]. The builder pins the window to the
  // video's own length (see build()), so a placement may
  // name a length past the last frame and still draw for
  // its covered part.
  final double durationSeconds;

  // The sticker's centre across the frame, as a fraction
  // (0 = the left edge, 1 = the right edge) — the
  // placement's preset centre, or its dragged free centre
  // (the model's centerX, already resolved).
  final double centerX;

  // The sticker's centre down the frame, as a fraction.
  final double centerY;

  // How wide the sticker is drawn, as a percentage of the
  // frame's width (the placement's own range, 10–60; the
  // builder trusts it, like the other overlays' sizes).
  final int sizePercent;

  const AnimatedStickerOverlay({
    required this.filePath,
    required this.startSeconds,
    required this.durationSeconds,
    required this.centerX,
    required this.centerY,
    required this.sizePercent,
  });

  // The moment the sticker leaves, in seconds on a
  // timeline [totalDuration] long: start + length, pinned
  // to the timeline's own end (the media overlay's
  // endSeconds rule, restated for this value).
  double endSeconds(Duration totalDuration) {
    // The timeline's length in fractional seconds.
    final total = totalDuration.inMilliseconds / 1000;
    // Start + length, pinned to the timeline's own end.
    var end = startSeconds + durationSeconds;
    if (end > total) end = total;
    if (end < startSeconds) end = startSeconds;
    return end;
  }

  // How much of the file the export reads, in seconds: the
  // window from the sticker's start to its pinned end. The
  // input is capped at exactly this much, looped to fill
  // it (the file's loop is shorter than most windows).
  double windowSeconds(Duration totalDuration) =>
      endSeconds(totalDuration) - startSeconds;
}

class FfmpegCommandBuilder {
  // Formats a Duration as seconds with milliseconds, the way ffmpeg
  // expects it (e.g. Duration(seconds: 2, milliseconds: 500) -> "2.500").
  static String seconds(Duration d) =>
      (d.inMilliseconds / 1000).toStringAsFixed(3);

  // The GIF export's frame width in pixels: small enough that a
  // GIF stays a reasonable file, big enough to read on a phone.
  // The height follows the project's own aspect (see buildGif).
  static const int gifWidth = 480;

  // The GIF export's frame rate: 12 frames a second is the rate
  // chat apps animate at — smooth enough to read as motion, half
  // the frames of the video it came from.
  static const int gifFps = 12;

  // The GIF export's length cap: a GIF is a short loop, not a
  // video — a longer project contributes only its first 20
  // seconds (the Export panel prints this limit before export).
  static const Duration gifMaxDuration = Duration(seconds: 20);

  // The frame size a DRAFT export renders at: half the export's
  // own size on each side, each side rounded to the nearest EVEN
  // number (H.264 accepts only even dimensions) and never below
  // 2. Shared by buildDraft (which renders at it) and the Export
  // panel's draft flow (which draws the title at its width), so
  // the two can never disagree about how big a draft is.
  static ({int width, int height}) draftSizeOf(
    ({int width, int height}) size,
  ) {
    // One side halved and rounded to even: a quarter, rounded,
    // doubled lands on the even number nearest the true half.
    int halfEven(int side) {
      // The even number nearest half of [side].
      final halved = (side / 4).round() * 2;
      // A degenerate source size still yields a renderable frame.
      return halved < 2 ? 2 : halved;
    }

    return (width: halfEven(size.width), height: halfEven(size.height));
  }

  // The blur strength (gblur sigma) for the Background blur fill at
  // a given frame width: about a twenty-eighth of the width — strong
  // enough that the surround reads as soft colour rather than a
  // second, competing picture — with a floor of 10 so small frames
  // still blur. Shared by the video builder and the photo builder.
  // Verified against the real ffmpeg: sigma 25 on a 720-wide canvas
  // blends a two-colour test frame smoothly in the surround while
  // the centred foreground stays pixel-sharp.
  static int backgroundBlurSigma(int frameWidth) {
    // The width-scaled strength, rounded to a whole sigma.
    final scaled = (frameWidth / 28).round();
    return scaled < 10 ? 10 : scaled;
  }

  // Formats a speed for an ffmpeg expression: whole speeds print with
  // no fraction ("2"), fractional ones keep theirs ("0.5", "1.5").
  static String _speedText(double speed) {
    if (speed == speed.roundToDouble()) return speed.toInt().toString();
    return speed.toString();
  }

  // Formats a frame fraction for a motion overlay expression: at
  // most four decimals and no trailing-zero dust (0.5 -> "0.5",
  // -0.55 -> "-0.55", 0.12 -> "0.12"), so generated commands stay
  // short and stable. Four decimals of a frame fraction is under
  // a pixel even on a 4K frame, so no placement is ever rounded
  // visibly.
  static String _fractionText(double value) {
    // Four decimals at most, then strip the padding zeros and a
    // possibly orphaned decimal point (the _volumeText habit).
    var text = value.toStringAsFixed(4);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text;
  }

  // When a title APPEARS on the timeline (wave 89):
  // its named start second (wave 86's title-card
  // delay — a MOMENT-anchored time: "2 s into the
  // moment, when its card ends") PLUS its window
  // shift (the Hook Teaser's late moment: the whole
  // moment, card and title together, starts that
  // much later in the clip). At the default shift of
  // 0 the sum is the named start exactly as it always
  // has been (see _titleOverlaySteps' plain step).
  static double _titleAppearSeconds(TitleOverlay title) =>
      title.startSeconds + title.shiftSeconds;

  // Formats a 0.0–1.0 volume for an ffmpeg volume filter: at most two
  // decimals and no trailing-zero dust (0.5 -> "0.5", 1 -> "1",
  // 0.333 -> "0.33"), so generated commands stay short and stable.
  static String _volumeText(double volume) {
    // Pin the value to the range the audio model promises.
    final v = volume.clamp(0.0, 1.0).toDouble();
    // Two decimals at most, then strip the padding zeros and a
    // possibly orphaned decimal point.
    var text = v.toStringAsFixed(2);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text;
  }

  // The transition length this project will actually use, or null when
  // the export must join with plain cuts. Transitions are dropped when
  // the project chose none, when there is only one clip (nothing to
  // join), or when the clips are so short that even a halved-shortest
  // transition would fall under 0.1s — a project of tiny clips must
  // never break. Otherwise the length is the nominal 0.5s, shortened
  // to half the shortest clip's used length when a clip is shorter
  // than a second, so a transition never eats more than half a clip.
  Duration? _transitionDuration(Project project) {
    // No transition chosen: plain cuts.
    if (project.transition == TransitionKind.none) return null;
    // A single clip has no joins to transition between.
    if (project.clips.length < 2) return null;
    // The shortest used length among the clips (the binding limit).
    var shortest = project.clips.first.effectiveDuration;
    for (final clip in project.clips.skip(1)) {
      if (clip.effectiveDuration < shortest) shortest = clip.effectiveDuration;
    }
    // Start from the nominal transition length.
    var duration =
        Duration(milliseconds: (transitionDurationSeconds * 1000).round());
    // Shorten to half the shortest clip when that is smaller.
    final half = Duration(microseconds: shortest.inMicroseconds ~/ 2);
    if (half < duration) duration = half;
    // Too short to see or to survive the filters: no transitions.
    if (duration < const Duration(milliseconds: 100)) return null;
    return duration;
  }

  // The overlay filter statement that puts one PNG over the video
  // stream [inLabel] and names the result [outLabel]. The PNG is
  // normally input [pngIndex]; an animated title instead passes
  // [streamLabel] — the label of its pre-filtered (faded) stream.
  // The title and the sticker share this statement — only their
  // inputs, placements and labels differ. x centres the PNG; y
  // follows the position choice — 6% of the frame height in from
  // the top/bottom edge, or centred — unless [xOverride] /
  // [yOverride] replace them (the Rise animation's time-varying y,
  // a motion frame's centre placement; quotes included). The
  // timed choices add an enable window over the opening seconds;
  // wholeVideo adds none, so the overlay stays to the last frame;
  // [enableOverride] replaces that window (the Typewriter's
  // per-prefix steps, a motion track's per-frame slices). With no
  // overrides the statement is exactly the one this builder has
  // always produced.
  // shortest=1 is load-bearing: overlay's frame sync otherwise keeps
  // producing frames until the LONGER input ends, and the looped PNG
  // input runs for the pre-transition total length — with transitions
  // the video would grow back by the blended time (verified against
  // the real ffmpeg: 3.97s instead of 3.5s without it).
  String _pngOverlayStatement({
    required String inLabel,
    int? pngIndex,
    String? streamLabel,
    required TitlePosition position,
    required TitleTiming timing,
    required String outLabel,
    String? xOverride,
    String? yOverride,
    String? enableOverride,
  }) {
    // The horizontal placement expression: centred, unless an
    // override replaces it.
    final x = xOverride ?? '(W-w)/2';
    // The vertical placement expression for the chosen position.
    final y = yOverride ??
        switch (position) {
          TitlePosition.top => 'H*0.06',
          TitlePosition.center => '(H-h)/2',
          TitlePosition.bottom => 'H-h-H*0.06',
        };
    // The enable window for the chosen timing ('' = always enabled).
    // The quotes are part of the filter syntax: they protect the
    // commas inside between() from the filter-graph parser.
    final enable = enableOverride ??
        switch (timing) {
          TitleTiming.wholeVideo => '',
          TitleTiming.first3s => ":enable='between(t,0,3)'",
          TitleTiming.first5s => ":enable='between(t,0,5)'",
        };
    // The overlay's second input: the pre-filtered stream when one
    // is named, otherwise the PNG input itself.
    final pngStream = streamLabel ?? '$pngIndex:v';
    return '[$inLabel][$pngStream]overlay=x=$x:y=$y$enable'
        ':shortest=1[$outLabel]';
  }

  // The overlay steps for a MOTION overlay (title or sticker): one
  // step per baked frame, the Typewriter's stepping shape with a
  // per-frame placement. Frame k is enabled for its slice of the
  // window — from k × [step] to (k+1) × [step] — and the LAST frame
  // stays for the rest of the timing window, exactly the
  // Typewriter's last-prefix rule. Each frame is placed by its
  // CENTRE: the overlay's x/y put the PNG's own centre on the
  // frame's centre fraction (x = cx×W − w/2, with w/h the PNG's own
  // size, which varies per frame because each frame was rendered at
  // its moment's scale). The expressions are quoted whole, the
  // Rise-y habit — they carry no commas today, but the quotes keep
  // them one argument whatever the fractions grow into.
  List<String Function(String inLabel, String outLabel)> _motionOverlaySteps({
    required int firstIndex,
    required List<OverlayMotionFrame> frames,
    required Duration step,
    required TitleTiming timing,
  }) {
    return [
      for (var k = 0; k < frames.length; k++)
        (inLabel, outLabel) {
          // This frame's slice of the window.
          final start = step * k;
          // The enable window for this frame (see the note above).
          final String enable;
          if (k < frames.length - 1) {
            // A middle frame: visible for exactly its slice.
            enable = ":enable='between(t,${seconds(start)},"
                "${seconds(step * (k + 1))})'";
          } else if (timing == TitleTiming.wholeVideo) {
            // The last frame, whole-video timing: from its slice
            // to the end of the video (no window at all when the
            // track baked a single frame starting at 0).
            enable = start == Duration.zero
                ? ''
                : ":enable='gte(t,${seconds(start)})'";
          } else {
            // The last frame, timed: from its slice until the
            // timing window closes (3s / 5s). The sampling covers
            // the window, so the last slice starts before it ends.
            final end = timing == TitleTiming.first3s ? '3' : '5';
            enable = ":enable='between(t,${seconds(start)},$end)'";
          }
          // This frame's centre placement (see the note above).
          final frame = frames[k];
          return _pngOverlayStatement(
            inLabel: inLabel,
            pngIndex: firstIndex + k,
            // The position/timing are not consulted: both
            // placements and the enable window are overridden.
            position: TitlePosition.center,
            timing: timing,
            outLabel: outLabel,
            xOverride: "'${_fractionText(frame.centerX)}*W-w/2'",
            yOverride: "'${_fractionText(frame.centerY)}*H-h/2'",
            enableOverride: enable,
          );
        },
    ];
  }

  // The overlay steps for the title, as a list of statement builders
  // (each takes the input label and the output label the step-4 loop
  // assigns and returns its statement). A plain title is ONE step —
  // the statement this builder has always written. The animations:
  //
  //   Motion — one step PER BAKED FRAME of the title's keyframe
  //     track (see _motionOverlaySteps): each frame sits at its own
  //     sampled centre for its own slice of the window. A track
  //     replaces the entrance animation outright, so this branch is
  //     checked FIRST: with frames present, neither the Typewriter
  //     prefixes nor Rise/Fade are even looked at.
  //   Fade — one step whose statement first runs the PNG stream
  //     through an alpha fade-in ([tfade]) and then overlays that
  //     stream; the two halves ride in one step string, joined by
  //     the same ';' the graph uses.
  //   Rise — the same fade, plus a y expression that starts the
  //     title 8% of the frame height BELOW its resting place and
  //     eases it up to rest over the entrance: the (1 - min(t/D, 1))
  //     term is 1 at t=0 and 0 once the entrance is over. The whole
  //     y is single-quoted because min() carries a comma.
  //   Typewriter — one step PER PREFIX PNG: prefix k is enabled
  //     only for its step window, so the visible title grows a
  //     character at a time; the LAST prefix stays for the rest of
  //     the title's timing window (no enable at all when the timing
  //     is the whole video and it starts at 0... it starts at its
  //     step, so a gte window keeps it from showing early).
  //
  // All three were verified against the real ffmpeg with frame
  // extractions (see the engine smoke tests): the fade's alpha ramps
  // 33 → 118 → 255 across the entrance, the rise starts displaced
  // and lands exactly at rest, and the typewriter's visible width
  // grows step by step.
  List<String Function(String inLabel, String outLabel)> _titleOverlaySteps({
    required int firstIndex,
    required TitleOverlay title,
  }) {
    // The plain single-PNG step for input [index].
    String Function(String, String) plainStep(int index) =>
        (inLabel, outLabel) => _pngOverlayStatement(
              inLabel: inLabel,
              pngIndex: index,
              position: title.position,
              timing: title.timing,
              outLabel: outLabel,
              // A named centre height (Direct Clips' seam
              // title, wave 80) replaces the position's y;
              // unset, the statement is exactly as always.
              yOverride: title.yFraction == null
                  ? null
                  : "'${_fractionText(title.yFraction!)}*H-h/2'",
              // A named start second (wave 86: a Showcase
              // title card holds the opening) replaces the
              // timing's window with one that opens at
              // that second: the whole-video timing then
              // runs from there to the end, a timed title
              // from there to its own close. Wave 89 adds
              // the window SHIFT (a Hook Teaser clip's
              // moment starts late — see TitleOverlay
              // .shiftSeconds): the title appears at the
              // later of the two, and a timed title's
              // close moves out by the shift, so the
              // title stands over the moment itself for
              // its full measure. At both defaults (0)
              // nothing is overridden and the statement
              // is exactly as always.
              enableOverride: _titleAppearSeconds(title) <= 0
                  ? null
                  : switch (title.timing) {
                      TitleTiming.wholeVideo =>
                        ":enable='gte(t,${_fractionText(_titleAppearSeconds(title))})'",
                      TitleTiming.first3s =>
                        ":enable='between(t,${_fractionText(_titleAppearSeconds(title))},${_fractionText(3 + title.shiftSeconds)})'",
                      TitleTiming.first5s =>
                        ":enable='between(t,${_fractionText(_titleAppearSeconds(title))},${_fractionText(5 + title.shiftSeconds)})'",
                    },
            );

    // Motion, with its baked frames present: one step per frame,
    // each at its own centre (the track replaces the animation —
    // see the note above).
    if (title.motionFrames.isNotEmpty) {
      return _motionOverlaySteps(
        firstIndex: firstIndex,
        frames: title.motionFrames,
        step: title.motionStep,
        timing: title.timing,
      );
    }

    // Typewriter, with its prefix PNGs present: one step per frame.
    if (title.animation == TitleAnimation.typewriter &&
        title.prefixPngPaths.isNotEmpty) {
      // How many prefix frames step through.
      final frames = title.prefixPngPaths.length;
      // The per-character step the export computed.
      final step = title.typewriterStep;
      return [
        for (var k = 0; k < frames; k++)
          (inLabel, outLabel) {
            // This prefix's enable window: it shows from its step
            // until the next prefix replaces it; the last prefix
            // stays for the rest of the timing window.
            final start = step * k;
            final String enable;
            if (k < frames - 1) {
              // A middle prefix: visible for exactly its step.
              enable = ":enable='between(t,${seconds(start)},"
                  "${seconds(step * (k + 1))})'";
            } else if (title.timing == TitleTiming.wholeVideo) {
              // The last prefix, whole-video timing: from its step
              // to the end of the video (no window at all when the
              // title is a single character and starts at 0).
              enable = start == Duration.zero
                  ? ''
                  : ":enable='gte(t,${seconds(start)})'";
            } else {
              // The last prefix, timed: from its step until the
              // timing window closes (3s / 5s). The step rule in
              // the model guarantees the typing finishes first.
              final end = title.timing == TitleTiming.first3s ? '3' : '5';
              enable = ":enable='between(t,${seconds(start)},$end)'";
            }
            return _pngOverlayStatement(
              inLabel: inLabel,
              pngIndex: firstIndex + k,
              position: title.position,
              timing: title.timing,
              outLabel: outLabel,
              enableOverride: enable,
            );
          },
      ];
    }

    // Fade and Rise: one step — fade the PNG stream in, then
    // overlay it (Rise with its travelling y).
    if (title.animation == TitleAnimation.fade ||
        title.animation == TitleAnimation.rise) {
      // The entrance length as ffmpeg text ("0.6").
      final entrance = TitleAnimation.entranceSeconds.toString();
      // The resting y for the title's position (the Rise starts
      // below it and lands on it).
      final restY = switch (title.position) {
        TitlePosition.top => 'H*0.06',
        TitlePosition.center => '(H-h)/2',
        TitlePosition.bottom => 'H-h-H*0.06',
      };
      // Rise's travelling y: the rest position plus a shrinking
      // drop — 8% of the frame height at t=0, gone by the end of
      // the entrance. Quoted whole (min() carries a comma).
      final riseY = "'$restY+(1-min(t/$entrance,1))*H*0.08'";
      return [
        (inLabel, outLabel) =>
            // The alpha fade-in on the PNG's own stream...
            '[$firstIndex:v]fade=t=in:st=0:d=$entrance:alpha=1[tfade];'
            // ...then the overlay of that stream, at the resting
            // place (Fade) or travelling up to it (Rise).
            '${_pngOverlayStatement(
              inLabel: inLabel,
              streamLabel: 'tfade',
              position: title.position,
              timing: title.timing,
              outLabel: outLabel,
              yOverride:
                  title.animation == TitleAnimation.rise ? riseY : null,
            )}',
      ];
    }

    // No animation (or a Typewriter with no frames to step): the
    // plain overlay, exactly as always.
    return [plainStep(firstIndex)];
  }

  // The overlay steps for the sticker, in the title steps' shape:
  // ONE plain step — the statement this builder has always written
  // for it — or, when the sticker carries a motion track, one step
  // per baked frame from the shared motion stepping (the sticker's
  // window and slices work exactly the title's).
  List<String Function(String inLabel, String outLabel)> _stickerOverlaySteps({
    required int firstIndex,
    required StickerOverlay sticker,
  }) {
    // Motion, with its baked frames present: one step per frame.
    if (sticker.motionFrames.isNotEmpty) {
      return _motionOverlaySteps(
        firstIndex: firstIndex,
        frames: sticker.motionFrames,
        step: sticker.motionStep,
        timing: sticker.timing,
      );
    }
    // The plain single-PNG step, exactly as always.
    return [
      (inLabel, outLabel) => _pngOverlayStatement(
            inLabel: inLabel,
            pngIndex: firstIndex,
            position: sticker.position,
            timing: sticker.timing,
            outLabel: outLabel,
          ),
    ];
  }

  // The overlay step for the logo: ONE step whose string first
  // prepares the logo's own stream — scaled to its share of the
  // frame width (the height follows the file's own shape, kept
  // even for the encoder's sake) and normalised to RGBA, with
  // its alpha faded by the opacity when the opacity is below
  // full — and then overlays that stream in the chosen corner,
  // a margin in from the edges. The two halves ride in one step
  // string joined by ';', the Fade title's shape. At full
  // opacity the colorchannelmixer is left out entirely: the
  // logo then draws exactly as its file holds it.
  List<String Function(String inLabel, String outLabel)> _logoOverlaySteps({
    required int firstIndex,
    required LogoOverlay logo,
    required ({int width, int height}) size,
  }) {
    // The logo's drawn width in pixels: its percentage of the
    // frame width, at least 2 so a tiny percentage of a small
    // (draft) frame can never ask for a zero-width picture.
    var logoWidth = (size.width * logo.sizePercent / 100).round();
    if (logoWidth < 2) logoWidth = 2;
    // The corner placement expressions (w/h are the logo's own
    // drawn size inside the overlay filter): a margin in from
    // both edges of the chosen corner.
    final margin = LogoOverlay.marginFraction;
    final x = switch (logo.position) {
      LogoPosition.topLeft || LogoPosition.bottomLeft => 'W*$margin',
      LogoPosition.topRight || LogoPosition.bottomRight => 'W-w-W*$margin',
    };
    final y = switch (logo.position) {
      LogoPosition.topLeft || LogoPosition.topRight => 'H*$margin',
      LogoPosition.bottomLeft || LogoPosition.bottomRight => 'H-h-H*$margin',
    };
    // The alpha fade, only below full opacity: the mixer's aa
    // multiplies the stream's alpha by the chosen fraction (the
    // volume formatter's two-decimal shape, reused).
    final fade = logo.opacity < 100
        ? ',colorchannelmixer=aa=${_volumeText(logo.opacity / 100)}'
        : '';
    return [
      (inLabel, outLabel) =>
          // The logo stream, prepared: scaled, RGBA, faded...
          '[$firstIndex:v]scale=$logoWidth:-2,format=rgba$fade[logoimg];'
          // ...then overlaid in its corner for the whole video
          // (the timing choice is the logo's own: always on).
          '${_pngOverlayStatement(
            inLabel: inLabel,
            streamLabel: 'logoimg',
            position: TitlePosition.bottom,
            timing: TitleTiming.wholeVideo,
            outLabel: outLabel,
            xOverride: x,
            yOverride: y,
          )}',
    ];
  }

  // One easing as an ffmpeg expression over the progress
  // expression [p] — Penner's equations, the very ones
  // Easing.apply computes in Dart (models/motion_track.dart),
  // spelled in ffmpeg's expression language, so an overlay
  // move rendered from expressions is the sampler's motion,
  // not a lookalike. The bounce constants are Penner's
  // boundaries and landings at six decimals (1/2.75,
  // 1.5/2.75, 2/2.75, 2.25/2.75, 2.5/2.75, 2.625/2.75) —
  // the sixth decimal of a frame fraction is far under a
  // pixel at any canvas this app exports.
  static String _easingExpr(Easing easing, String p) {
    return switch (easing) {
      // No shaping at all.
      Easing.linear => p,
      // Quadratic in: progress squared.
      Easing.easeIn => '($p*$p)',
      // Quadratic out: the mirror of easeIn.
      Easing.easeOut => '(1-(1-$p)*(1-$p))',
      // Quadratic in-out: squared first half, mirrored
      // second (the Dart form squares with a product; pow
      // says the same thing to ffmpeg).
      Easing.easeInOut =>
        'if(lt($p,0.5),2*$p*$p,1-pow(-2*$p+2,2)/2)',
      // Back out: the cubic that swings past 1 before
      // settling (c1 = 1.70158, c3 = c1 + 1 in Penner's
      // form — the Dart constants, unchanged).
      Easing.backOut =>
        '(1+2.70158*pow($p-1,3)+1.70158*pow($p-1,2))',
      // Bounce out: Penner's piecewise parabolas (see
      // _easingExpr's note for the constants' source).
      Easing.bounceOut =>
        'if(lt($p,0.363636),7.5625*$p*$p,'
            'if(lt($p,0.727273),7.5625*pow($p-0.545455,2)+0.75,'
            'if(lt($p,0.909091),7.5625*pow($p-0.818182,2)+0.9375,'
            '7.5625*pow($p-0.954545,2)+0.984375)))',
    };
  }

  // The ffmpeg expression for ONE value of a motion track —
  // a centre fraction, or the size multiplier — as a
  // function of the window-local time expression [u] (the
  // text "(t-<start>)": the overlay filter and the animated
  // scale both evaluate their expressions against the main
  // timeline, and the track's keys are seconds from the
  // window's start). [keys] arrive in TIME order (the
  // caller sorts, the sampler's habit); [pick] reads the
  // value off a key.
  //
  // The shape mirrors MotionTrack.sample exactly: a chain
  // of ifs, one per segment — while [u] is inside segment
  // i, the value is key i's value eased toward key i+1's by
  // key i's easing; past the last key, the last key's value
  // holds. Before the FIRST key there is no branch of its
  // own: the first segment's progress clamps to 0 there,
  // and every easing maps 0 to the first key's value — the
  // sampler's hold, reached the other way. A segment whose
  // value never changes collapses to the bare value (no
  // easing is spelled for a journey that goes nowhere),
  // and a span of zero (two keys on one moment) is guarded
  // to a hairline with the progress clamped to 1 past it —
  // the sampler counts such a segment as finished.
  static String _motionValueExpr(
    List<MotionKey> keys,
    double Function(MotionKey key) pick,
    String u,
  ) {
    // Past the last key its value holds: the chain's core.
    var expr = _fractionText(pick(keys.last));
    // Wrap the chain segment by segment, last to first:
    // each segment answers while [u] is inside it; the
    // already-built rest answers from its end on.
    for (var i = keys.length - 2; i >= 0; i--) {
      // The segment's two keys.
      final a = keys[i];
      final b = keys[i + 1];
      // The segment's answer: key a's value when the value
      // never changes across it, else a's value eased
      // toward b's.
      final String segment;
      if (pick(b) == pick(a)) {
        segment = _fractionText(pick(a));
      } else {
        // The segment's span, guarded (see the note
        // above): never below a millisecond.
        var span = b.t - a.t;
        if (span < 0.001) span = 0.001;
        // The segment's progress through it, clamped to
        // 0..1 — Easing.apply pins its input the same way.
        final p = 'min(max(($u-${_fractionText(a.t)})'
            '/${_fractionText(span)},0),1)';
        segment = '${_fractionText(pick(a))}'
            '+${_fractionText(pick(b) - pick(a))}'
            '*${_easingExpr(a.easing, p)}';
      }
      // Inside this segment the segment answers; from its
      // end on, the rest of the chain does.
      expr = 'if(lt($u,${_fractionText(b.t)}),$segment,$expr)';
    }
    return expr;
  }

  // The overlay step for the picture-in-picture overlay: ONE
  // step whose string first prepares the overlay's own stream —
  // its background KEYED AWAY first when the chroma key is on
  // (the stream is put into YUV-with-alpha, the screen colour
  // is turned transparent by chromakey, and despill lifts the
  // colour fringe off the subject's edges — keyed at the
  // file's NATIVE size, before any scaling, so the key works
  // on the sharpest picture there is), then scaled to its
  // share of the frame width (the height follows the file's
  // own shape, kept even for the encoder's sake), normalised
  // to RGBA, its alpha faded by the opacity when the opacity
  // is below full, and its timestamps SHIFTED so the file's
  // own first frame lands at the overlay's start on the
  // project timeline (setpts rebases the file to zero, then
  // adds the start back) — and then overlays that stream at
  // the chosen spot (a named corner/centre, or the stored
  // FREE place's centre point when one is set — wave 43),
  // enabled only inside its window. With the
  // key off, the preparation is exactly the wave-29 string.
  //
  // The statement is written out here rather than through
  // _pngOverlayStatement for one load-bearing reason: that
  // statement ends in :shortest=1, and a shortest overlay
  // input ENDS THE WHOLE VIDEO at its own end — verified
  // against the real ffmpeg before this was written (a 4s
  // video with a 1–3s overlay came out with a 3.0s video
  // stream). The picture-in-picture window is SUPPOSED to end
  // mid-video, so this statement carries no shortest: the
  // overlay's input is capped at its window on the input side,
  // the enable window hides its repeated last frame after the
  // window, and the joined video runs its full length.
  //
  // A BLEND mix (wave 49: multiply / screen) takes a longer
  // road, every span of it measured on the real ffmpeg
  // before it was written here:
  //   * The overlay is prepared exactly as the plain path
  //     prepares it (keyed first when the key is on) — but
  //     NOT alpha-faded: the opacity rides the mask below,
  //     so the blend itself always runs at full strength
  //     and the composite doses it (the honest partial
  //     blend: half-way between the picture and the blend).
  //   * A CANVAS is painted from the base itself: the base
  //     repainted the blend's neutral colour (white for
  //     multiply, black for screen) with its alpha emptied.
  //     Deriving it from the base gives it the base's exact
  //     size, frame rate and timing for free — and the
  //     overlay is placed on it with the very x/y the plain
  //     path uses (the overlay filter, not pad: pad cannot
  //     place a picture hanging off the frame's edge, which
  //     a free place near a corner needs — measured).
  //   * The canvas and a base copy are blended in PLANAR
  //     RGB (gbrp, named on both inputs and the output):
  //     left unnamed, the graph's format negotiation can
  //     drift the blend into YUV, where "multiply" mixes
  //     luma and chroma instead of the colour channels —
  //     measured (a grey × colour multiply came out green).
  //   * The blended picture then wears the CANVAS'S ALPHA
  //     as its own (extractplanes + alphamerge, which reads
  //     its second input's luma as the alpha): the mask is
  //     the overlay's own shape — solid inside its
  //     rectangle, empty outside it, and EMPTY wherever a
  //     chroma key removed the screen, so a keyed overlay
  //     blends only where its subject stands. Dosed by the
  //     opacity, it is also the overlay's see-through.
  //   * That masked blend is composited over an untouched
  //     base copy, inside the window only — outside the
  //     rectangle the mask is empty, outside the window
  //     the enable is shut, so the rest of the video is
  //     exactly itself, and the video runs its full length.
  // Two graph rules this road obeys (both measured the hard
  // way): a filter label is consumed ONCE — every reuse
  // goes through an explicit split — and every link of the
  // blend span carries its format by name.
  //
  // A MOVE (wave 52) rides BOTH roads through the same two
  // strings: while the overlay carries a keyframe track,
  // the placement expressions x/y stop naming a fixed spot
  // and instead name the track's centre path — the very
  // expressions, shared verbatim, so a moved overlay under
  // Multiply travels exactly the path it travels plain.
  // The expressions are the sampler's own maths spelled
  // for ffmpeg (see _motionValueExpr): the overlay
  // filter's x/y are evaluated per frame against the main
  // timeline's t (measured on the real ffmpeg before this
  // was written: a patch driven by (t − start) lands on
  // the expression's centre at every sampled moment, on
  // the plain road and on the blend road alike). An axis
  // the track never moves keeps the static centre spelling
  // (fraction × frame − half the drawn size — the free
  // place's own string, with w/h read per frame, so a
  // growing overlay stays centred on its path).
  //
  // The track's SIZE rides an animated scale, and its
  // placement in the preparation is measured, not guessed:
  //   * The scale must come AFTER the timestamp shift —
  //     its expression's t is the frame's own timestamp,
  //     so only after setpts does t read as the main
  //     timeline the track was authored against (measured:
  //     a grow keyed to (t − start) sizes the patch by the
  //     window's clock, not the file's).
  //   * NO format filter may stand AFTER the animated
  //     scale: with one there, the scale evaluates its
  //     expression once, at the first frame, and the size
  //     never moves (measured — the same graph with the
  //     format moved BEFORE the scale animates correctly).
  //     So the move's preparation turns the plain order
  //     around: keyed (when the key is on), RGBA, faded,
  //     shifted — and the animated scale LAST, feeding the
  //     overlay directly. (Scaling in RGB rather than YUV
  //     is a side effect of that order, and the kinder one:
  //     no chroma subsampling on the resized picture.)
  //   * A track whose size never changes folds its one
  //     size into the plain width instead — the preparation
  //     then keeps the order (and, at size 1, the exact
  //     string) it has always had, and only x/y animate.
  // The animated width carries a floor of 2, the plain
  // width's own guard: a hand-mangled track with a zero or
  // negative size can never ask the scale for a zero-width
  // picture.
  List<String Function(String inLabel, String outLabel)>
      _mediaOverlaySteps({
    required int firstIndex,
    required MediaOverlay overlay,
    required ({int width, int height}) size,
    required Duration totalDuration,
  }) {
    // The overlay's drawn width in pixels: its percentage of
    // the frame width, at least 2 so a tiny percentage of a
    // small (draft) frame can never ask for a zero-width
    // picture (the logo step's guard).
    var overlayWidth = (size.width * overlay.sizePercent / 100).round();
    if (overlayWidth < 2) overlayWidth = 2;
    // The placement expressions (w/h are the overlay's own
    // drawn size inside the overlay filter). With a FREE
    // place stored, the overlay's CENTRE lands on the stored
    // frame fractions — the motion overlays' own centre
    // spelling (fraction of the frame, minus half the drawn
    // size) — and the named spot is not consulted. Without
    // one, the spots are exactly the strings they have always
    // been: the corners sit a margin in from both edges (the
    // logo's margin); the centre is the frame's own centre.
    final margin = LogoOverlay.marginFraction;
    // Not final: a Move (below) replaces both with the
    // track's animated centre path.
    String x;
    String y;
    if (overlay.hasFreePlace) {
      x = '${_fractionText(overlay.freeX!)}*W-w/2';
      y = '${_fractionText(overlay.freeY!)}*H-h/2';
    } else {
      x = switch (overlay.position) {
        OverlayPosition.topLeft || OverlayPosition.bottomLeft =>
          'W*$margin',
        OverlayPosition.topRight || OverlayPosition.bottomRight =>
          'W-w-W*$margin',
        OverlayPosition.center => '(W-w)/2',
      };
      y = switch (overlay.position) {
        OverlayPosition.topLeft || OverlayPosition.topRight =>
          'H*$margin',
        OverlayPosition.bottomLeft || OverlayPosition.bottomRight =>
          'H-h-H*$margin',
        OverlayPosition.center => '(H-h)/2',
      };
    }
    // The alpha fade, only below full opacity: the mixer's aa
    // multiplies the stream's alpha by the chosen fraction (the
    // logo step's shape).
    final fade = overlay.opacity < 100
        ? ',colorchannelmixer=aa=${_volumeText(overlay.opacity / 100)}'
        : '';
    // The chroma key, only when it is on: the stream is put
    // into a YUV format WITH an alpha channel (chromakey works
    // in YUV and writes its result into the alpha), the screen
    // colour is keyed at the strength's measured similarity
    // with a fixed 0.08 blend (a soft edge, so the subject's
    // outline does not crawl), and despill removes the colour
    // fringe the screen leaves on the edges. Both filters were
    // verified present in this ffmpeg (8.1.2) before this was
    // written. Off, this is empty and the prepared string is
    // byte-identical to wave 29's.
    final chroma = overlay.chromaEnabled
        ? 'format=yuva420p,'
            'chromakey=${overlay.chromaKeyHex}'
            ':similarity=${_fractionText(overlay.chromaSimilarity)}'
            ':blend=0.08,'
            'despill=type=${overlay.chromaDespillType},'
        : '';
    // The window's two ends as ffmpeg time text (the seconds()
    // three-decimal shape), computed once: the shift and the
    // enable window must name the SAME moments.
    final startText = seconds(
      Duration(milliseconds: (overlay.startSeconds * 1000).round()),
    );
    final endText = seconds(
      Duration(
        milliseconds: (overlay.endSeconds(totalDuration) * 1000).round(),
      ),
    );
    // A MOVE (wave 52 — see the header note): the overlay's
    // keyframe track, in time order, when it carries one
    // with keys at all. An absent track — and an empty one,
    // which the model reads as no track — leaves every
    // string below exactly as it has always been.
    final track = overlay.motion;
    final moveKeys = (track != null && track.hasMotion)
        ? ([...track.keys]..sort((a, b) => a.t.compareTo(b.t)))
        : const <MotionKey>[];
    final hasMove = moveKeys.isNotEmpty;
    // The window-local time every move expression is
    // written against: the main timeline's t, less the
    // window's start (the track's keys are seconds from
    // the window's start — models/motion_track.dart).
    final u = '(t-$startText)';
    // True when one value of the track actually changes
    // across its keys (a one-key track, or a slide whose
    // height never moves, changes nothing on that axis).
    bool moveVaries(double Function(MotionKey key) pick) =>
        hasMove &&
        moveKeys.any((key) => pick(key) != pick(moveKeys.first));
    // The track's size: animated only when it changes.
    final scaleVaries = moveVaries((key) => key.scale);
    // The width the preparation scales to: the plain
    // width — or, while a move whose size never changes is
    // on, that width folded with the track's one size (at
    // size 1 the fold is the plain width itself, so the
    // preparation string below is untouched). The folded
    // width keeps the plain width's floor of 2.
    var preparedWidth = overlayWidth;
    if (hasMove && !scaleVaries) {
      preparedWidth = (overlayWidth * moveKeys.first.scale).round();
      if (preparedWidth < 2) preparedWidth = 2;
    }
    // While a move is on, the track decides where the
    // overlay sits: each axis is the track's centre path
    // (fraction of the frame, minus half the drawn size —
    // w/h are read per frame, so a growing overlay stays
    // centred on its path), or, on an axis the track never
    // moves, the shared centre's static spelling — the
    // free place's own string. The spot and the free place
    // are not consulted: the track's keys are absolute
    // (authored against the resting centre — see
    // overlayMoveTrack).
    if (hasMove) {
      x = moveVaries((key) => key.x)
          ? "'${_motionValueExpr(moveKeys, (key) => key.x, u)}*W-w/2'"
          : '${_fractionText(moveKeys.first.x)}*W-w/2';
      y = moveVaries((key) => key.y)
          ? "'${_motionValueExpr(moveKeys, (key) => key.y, u)}*H-h/2'"
          : '${_fractionText(moveKeys.first.y)}*H-h/2';
    }
    // The overlay stream's preparation, written for the
    // branch that uses it: [faded] is the plain road's
    // shape (the stream itself carries the opacity fade);
    // the blend road's copy is unfaded (its mask carries
    // the dose instead — see the branch below). Without an
    // animated size this is exactly the string it has
    // always been; with one, the order turns around so the
    // animated scale stands last (see the header note for
    // the measurement that demands it).
    String preparation({required bool faded}) {
      // The stream's own alpha fade, or nothing.
      final fadePart = faded ? fade : '';
      if (scaleVaries) {
        return '[$firstIndex:v]${chroma}format=rgba$fadePart'
            ',setpts=PTS-STARTPTS+$startText/TB'
            ",scale=w='max(2,$overlayWidth"
            '*(${_motionValueExpr(moveKeys, (key) => key.scale, u)}))'
            "':h=-2:eval=frame[ovlimg];";
      }
      return '[$firstIndex:v]${chroma}scale=$preparedWidth:-2,'
          'format=rgba$fadePart,setpts=PTS-STARTPTS+$startText/TB'
          '[ovlimg];';
    }

    // A blend mix takes the blend branch (see the header
    // note): its own multi-statement step. Normal — the
    // default — falls through to the plain statement below,
    // byte-identical to what it has always been.
    if (overlay.blend != OverlayBlend.normal) {
      // The mask's opacity dose, only below full solidity:
      // the mixer's aa scales the canvas's alpha before it
      // is lifted out as the mask (the plain path's fade,
      // moved to the mask — see the header note). At full
      // opacity the mask branch carries no mixer at all.
      final maskFade = overlay.opacity < 100
          ? 'colorchannelmixer=aa=${_volumeText(overlay.opacity / 100)},'
          : '';
      return [
        (inLabel, outLabel) =>
            // The overlay stream, prepared as the plain path
            // prepares it (keyed when the key is on, scaled,
            // RGBA, shifted onto its window) — unfaded: the
            // opacity rides the mask. A move's animated
            // preparation (see above) rides along unchanged:
            // the canvas placement below carries the same
            // x/y, so the blend follows the same path.
            '${preparation(faded: false)}'
            // The base, three ways: one copy to paint the
            // canvas from, one to blend, one to composite
            // over (a label is consumed once — the split is
            // the only reuse).
            '[$inLabel]split=3[ovlpaint][ovlbase][ovlcomp];'
            // The neutral canvas: the base repainted the
            // blend's neutral colour, its alpha emptied.
            '[ovlpaint]format=rgba,lutrgb=${overlay.blendNeutralLut}'
            ',colorchannelmixer=aa=0[ovlback];'
            // The overlay placed on the canvas at its own
            // spot — the very x/y the plain path uses —
            // inside its window only: a full-canvas picture
            // of the overlay over neutral ground.
            '[ovlback][ovlimg]overlay=x=$x:y=$y'
            ":enable='between(t,$startText,$endText)'"
            '[ovlcanvas];'
            // The canvas, two ways: one to blend, one to
            // take the mask from.
            '[ovlcanvas]split[ovlcv1][ovlcv2];'
            // The blend: both sides in planar RGB (gbrp —
            // named so the negotiation cannot drift the
            // blend into YUV; see the header note).
            '[ovlcv1]format=gbrp[ovlrgb];'
            '[ovlbase]format=gbrp[ovlbasergb];'
            '[ovlbasergb][ovlrgb]blend=all_mode=${overlay.blendModeName}'
            ',format=gbrp[ovlblended];'
            // The mask: the canvas's alpha, dosed by the
            // opacity — the overlay's own shape, empty
            // outside its rectangle and wherever a key
            // removed the screen.
            '[ovlcv2]${maskFade}format=rgba,extractplanes=a[ovlmask];'
            // The blended picture wearing the mask as its
            // alpha (alphamerge reads its second input's
            // luma as the alpha — the mask is grey, so its
            // luma IS the alpha).
            '[ovlblended][ovlmask]alphamerge,format=rgba[ovlblendeda];'
            // ...composited over the untouched base copy,
            // inside the window only.
            '[ovlcomp][ovlblendeda]overlay=x=0:y=0'
            ":enable='between(t,$startText,$endText)'"
            '[$outLabel]',
      ];
    }
    return [
      (inLabel, outLabel) =>
          // The overlay stream, prepared: keyed (when the key
          // is on), scaled, RGBA, faded, and shifted onto its
          // place on the timeline (a move's preparation turns
          // that order around — see above)...
          '${preparation(faded: true)}'
          // ...then overlaid at its spot — or along its
          // move's path, while a move is on — inside its
          // window only (no :shortest=1 — see the note
          // above).
          '[$inLabel][ovlimg]overlay=x=$x:y=$y'
          ":enable='between(t,$startText,$endText)'"
          '[$outLabel]',
    ];
  }

  // The overlay steps for the manual captions: ONE step per
  // line, in the list's order (the settings' sorted order — so
  // when two lines overlap, the later line's step runs later in
  // the chain and its PNG draws OVER the earlier one's, the
  // model's rule). Each step is the shared PNG statement at the
  // BOTTOM of the frame — a caption's place, the title's Bottom
  // placement exactly — with its enable window replaced by the
  // line's own window. The PNG input behind each step is looped
  // for the project's whole length (see build()), so the
  // statement's :shortest=1 is safe the way it is for the title:
  // the picture stream is never the shorter one. The windows
  // arrive already pinned to the video's length (build() pins
  // them — see the effective-caption note there).
  List<String Function(String inLabel, String outLabel)>
      _captionOverlaySteps({
    required int firstIndex,
    required List<CaptionOverlay> captions,
  }) {
    return [
      for (var k = 0; k < captions.length; k++)
        (inLabel, outLabel) {
          // This line's window as ffmpeg time text (the
          // seconds() three-decimal shape, through Duration the
          // way the media overlay's window is spelled).
          final startText = seconds(
            Duration(
              milliseconds: (captions[k].startSeconds * 1000).round(),
            ),
          );
          final endText = seconds(
            Duration(
              milliseconds: (captions[k].endSeconds * 1000).round(),
            ),
          );
          return _pngOverlayStatement(
            inLabel: inLabel,
            pngIndex: firstIndex + k,
            // The placement is the caption's: bottom-centre —
            // or, when the overlay names a top (Direct Clips'
            // under-the-title captions, wave 80), that top
            // instead: the same statement, its y replaced.
            // The timing is not consulted — the enable window
            // below replaces it.
            position: TitlePosition.bottom,
            timing: TitleTiming.wholeVideo,
            outLabel: outLabel,
            yOverride: captions[k].topFraction == null
                ? null
                : "'${_fractionText(captions[k].topFraction!)}*H'",
            enableOverride: ":enable='between(t,$startText,$endText)'",
          );
        },
    ];
  }

  // The overlay step for a pre-rendered caption strip
  // (wave 83): ONE step, however many words the strip
  // carries. It is the shared PNG statement with the
  // strip's input in the PNG's place and NO enable
  // window — the strip's own frames carry the timing
  // (each caption state stands in the file for exactly
  // its stretch, and the stretches between captions are
  // transparent frames), so the statement enables the
  // overlay for the whole video and the file does the
  // showing and hiding. The placement is the captions'
  // own: centred across the frame (the strip is drawn at
  // the export's width, so the centre is its left edge),
  // its top at the named fraction when one is named (a
  // Direct Clip's under-the-title band), the standing
  // bottom placement otherwise. :shortest=1 is the PNG
  // statement's own, safe the same way: the strip input
  // is capped at the project's length on the input side
  // (see build()), and the strip file itself spans that
  // length, so the picture stream is never the shorter
  // one in a way that could cut the video.
  List<String Function(String inLabel, String outLabel)>
      _captionStripSteps({
    required int firstIndex,
    required CaptionStripOverlay strip,
  }) {
    return [
      (inLabel, outLabel) => _pngOverlayStatement(
            inLabel: inLabel,
            pngIndex: firstIndex,
            // The placement is the captions': bottom-centre
            // — or, when the strip names a top (Direct
            // Clips' under-the-title band), that top
            // instead: the same statement, its y replaced.
            // The timing is wholeVideo — no enable window;
            // the strip's frames carry the timing (see the
            // note above).
            position: TitlePosition.bottom,
            timing: TitleTiming.wholeVideo,
            outLabel: outLabel,
            yOverride: strip.topFraction == null
                ? null
                : "'${_fractionText(strip.topFraction!)}*H'",
          ),
    ];
  }

  // The overlay step for an opening title card (wave
  // 86): ONE step, the shared PNG statement with both
  // placements replaced — the card is drawn at the
  // full canvas size, so its origin IS the frame's
  // origin — and its enable window is the card's own
  // opening stretch, spelled from its seconds. After
  // the window the card is gone entirely: the looped
  // input keeps feeding frames the overlay never
  // shows, and :shortest=1 keeps the picture stream
  // from being cut by them (the PNG statement's own
  // rule).
  List<String Function(String inLabel, String outLabel)>
      _titleCardSteps({
    required int firstIndex,
    required TitleCardOverlay card,
  }) {
    return [
      (inLabel, outLabel) => _pngOverlayStatement(
            inLabel: inLabel,
            pngIndex: firstIndex,
            // Neither placement is consulted: both are
            // overridden with the frame's origin (see
            // the note above), and the timing's window
            // is replaced by the card's own.
            position: TitlePosition.center,
            timing: TitleTiming.wholeVideo,
            outLabel: outLabel,
            xOverride: '0',
            yOverride: '0',
            // The card's window: from its shift (wave
            // 89 — 0 on every standing path) for its
            // seconds. At a 0 shift the spelling is
            // the shipped one, byte for byte.
            enableOverride: card.shiftSeconds <= 0
                ? ":enable='between(t,0,${_fractionText(card.seconds)})'"
                : ":enable='between(t,${_fractionText(card.shiftSeconds)},"
                    "${_fractionText(card.shiftSeconds + card.seconds)})'",
          ),
    ];
  }

  // The overlay step for an animated FACT CARD (wave
  // 88): ONE step, the placed animated stickers' shape
  // restated for a band strip (wave 78's proven
  // spelling): the strip's stream is normalised to
  // RGBA and its timestamps SHIFTED so the animation's
  // first frame lands at the card's start (setpts
  // rebases the file to zero, then adds the start
  // back) — then overlaid with the band's top at its
  // named fraction of the frame, enabled only inside
  // its window. The strip is drawn at the export's
  // width, so the centre placement is the frame's own
  // centre.
  //
  // The statement carries NO :shortest=1, for the
  // stickers' measured reason: a shortest overlay
  // input would END THE WHOLE VIDEO at the card's
  // end. The input is capped at its window and looped
  // on the input side (see build()), the enable window
  // hides its repeated frames outside the window, and
  // the joined video runs its full length.
  List<String Function(String inLabel, String outLabel)>
      _factCardSteps({
    required int firstIndex,
    required FactCardOverlay card,
  }) {
    return [
      (inLabel, outLabel) {
        // The window's two ends as ffmpeg time text
        // (the seconds() three-decimal shape), computed
        // once: the shift and the enable window must
        // name the SAME moments.
        final startText = seconds(
          Duration(
            milliseconds: (card.startSeconds * 1000).round(),
          ),
        );
        final endText = seconds(
          Duration(
            milliseconds:
                ((card.startSeconds + card.seconds) * 1000).round(),
          ),
        );
        return // The strip's stream, prepared: RGBA,
            // shifted onto its window (its label is its
            // own — the graph may carry several prepared
            // streams)...
            '[$firstIndex:v]format=rgba,'
            'setpts=PTS-STARTPTS+$startText/TB[factcard];'
            // ...then overlaid at the band's place,
            // inside its window only (no :shortest=1 —
            // see the note above).
            '[$inLabel][factcard]overlay=x=(W-w)/2:'
            "y='${_fractionText(card.topFraction)}*H'"
            ":enable='between(t,$startText,$endText)'[$outLabel]";
      },
    ];
  }

  // The overlay steps for the placed animated stickers
  // (wave 78): ONE step per sticker, in the placements'
  // sorted order (a later placement draws over an earlier
  // one). Each step is the picture-in-picture overlay's
  // plain shape, restated for an image stream: the
  // sticker's stream is scaled to its share of the frame
  // width (the height follows the drawing's own shape),
  // normalised to RGBA, and its timestamps SHIFTED so the
  // animation's first frame lands at the placement's start
  // (setpts rebases the file to zero, then adds the start
  // back) — then overlaid with its CENTRE on the
  // placement's centre point (the free-place spelling:
  // fraction of the frame, minus half the drawn size),
  // enabled only inside its window.
  //
  // The statement carries NO :shortest=1, for the media
  // overlay's measured reason: a shortest overlay input
  // would END THE WHOLE VIDEO at the sticker's end. The
  // input is capped at its window on the input side (see
  // build()), the enable window hides its repeated last
  // frame after the window, and the joined video runs its
  // full length.
  List<String Function(String inLabel, String outLabel)>
      _animatedStickerSteps({
    required int firstIndex,
    required List<AnimatedStickerOverlay> stickers,
    required ({int width, int height}) size,
    required Duration totalDuration,
  }) {
    return [
      for (var k = 0; k < stickers.length; k++)
        (inLabel, outLabel) {
          // This sticker (the loop's own, so the closure
          // captures this iteration's value).
          final sticker = stickers[k];
          // The sticker's drawn width in pixels: its
          // percentage of the frame width, at least 2 so a
          // tiny percentage of a small (draft) frame can
          // never ask for a zero-width picture (the media
          // overlay's guard).
          var stickerWidth = (size.width * sticker.sizePercent / 100)
              .round();
          if (stickerWidth < 2) stickerWidth = 2;
          // The window's two ends as ffmpeg time text (the
          // seconds() three-decimal shape), computed once:
          // the shift and the enable window must name the
          // SAME moments.
          final startText = seconds(
            Duration(
              milliseconds: (sticker.startSeconds * 1000).round(),
            ),
          );
          final endText = seconds(
            Duration(
              milliseconds:
                  (sticker.endSeconds(totalDuration) * 1000).round(),
            ),
          );
          // The placement expressions: the sticker's centre
          // lands on its centre point of the frame (w/h are
          // the sticker's own drawn size inside the overlay
          // filter — the motion overlays' centre spelling).
          final x = '${_fractionText(sticker.centerX)}*W-w/2';
          final y = '${_fractionText(sticker.centerY)}*H-h/2';
          return // The sticker's stream, prepared: scaled to
              // its share of the frame, RGBA, shifted onto
              // its place on the timeline (its label carries
              // its own number — several stickers may ride
              // one export, and a filter label is consumed
              // once)...
              '[${firstIndex + k}:v]scale=$stickerWidth:-2,'
              'format=rgba,setpts=PTS-STARTPTS+$startText/TB'
              '[astk$k];'
              // ...then overlaid at its centre point, inside
              // its window only (no :shortest=1 — see the
              // note above).
              '[$inLabel][astk$k]overlay=x=$x:y=$y'
              ":enable='between(t,$startText,$endText)'"
              '[$outLabel]';
        },
    ];
  }

  // The opening of one segment's video chain: fit clip [i] into the
  // canvas per the project's Background choice, then the tail every
  // path continues from (setsar, the clip's backwards stage when it
  // plays backwards, the clip's speed, fps, format).
  // Black is the original fit — scale-to-fit plus a black pad — and
  // its string is byte-identical to the chain this builder has
  // always produced. Colour swaps the pad colour for the chosen
  // swatch. Blur composes the InShot fill instead: the clip splits —
  // one branch scales to COVER the canvas, crops and blurs into the
  // surround; the other scales to FIT, sharp; the sharp branch is
  // overlaid centred on the blurred one. The composition was
  // verified against the real ffmpeg before it was written here:
  // canvas-sized output, a true blend in the surround (a red/blue
  // test frame's surround centre reads a red-blue mix, with a
  // gradual boundary), and a pixel-sharp foreground (the same
  // boundary inside the fitted picture is abrupt).
  //
  // When the clip carries a speed CURVE ([curveSegments] — the
  // model's Clip.speedSegments), the tail's single setpts is
  // replaced by the curve composition: the fitted stream is
  // rebased to start at zero, split once per piece, each piece
  // trimmed to its window and re-timed by its own speed, and the
  // pieces concatenated back into one stream, which then takes
  // the same fps/format tail. The composition was verified
  // against the real ffmpeg before it was written here: a Hero
  // Time clip (2x / 0.5x / 2x thirds over a 6s window) exported
  // at exactly 6.000s with a moving marker landing on the
  // piecewise mapping at every sampled moment, and a Fast In
  // clip at 4.339s against the 4.333s the pieces sum to.
  String _fitChainStart(
    int i,
    ({int width, int height}) size,
    BackgroundSettings background,
    String setpts, {
    List<({Duration start, Duration end, double factor})>? curveSegments,
    bool reversed = false,
    ClipFollowCrop? followCrop,
  }) {
    // The canvas dimensions as ffmpeg text.
    final w = size.width;
    final h = size.height;
    // The follow crop (wave 91), when this build
    // names one: ONE crop statement at the very head
    // of the chain, cutting the face-followed window
    // out of the raw input, and the fit then reads
    // THAT stream ([fc$i]) instead of the input
    // itself. The crop's x is its keyframed
    // expression over t (see ClipFollowCrop); its t
    // is the input's own clock, which the input seek
    // has already re-based to the clip's window —
    // the same local time every other stage speaks.
    // The x is QUOTED and the arguments named: the
    // expression's own commas would otherwise read
    // as argument separators to the filter parser
    // (the zoom chain's quoting discipline, learned
    // the same way). With no follow crop named, the
    // label is the input's own and the prefix is
    // empty: the chain stays byte-identical to the
    // one this builder has always produced.
    final inputLabel = followCrop == null ? '[$i:v]' : '[fc$i]';
    final cropPrefix = followCrop == null
        ? ''
        : '[$i:v]crop=w=${followCrop.width}:h=${followCrop.height}'
            ":x='${followCrop.xExpression}':y=${followCrop.y}[fc$i];";
    // The fit itself, with no tail yet: every fill path produces
    // the canvas-sized picture as its last filter's output.
    final String fit;
    switch (background.fill) {
      case BackgroundFill.black:
        // The original fit: scale inside the canvas, pad black.
        fit = '$inputLabel'
            'scale=$w:$h:force_original_aspect_ratio=decrease'
            ',pad=$w:$h:(ow-iw)/2:(oh-ih)/2:color=black';
      case BackgroundFill.colour:
        // The same fit, with the pad in the chosen colour — the
        // settings' own ffmpegColour, which is the custom My
        // Brand colour when one is chosen and the built-in
        // swatch otherwise (models/background_settings.dart).
        fit = '$inputLabel'
            'scale=$w:$h:force_original_aspect_ratio=decrease'
            ',pad=$w:$h:(ow-iw)/2:(oh-ih)/2'
            ':color=${background.ffmpegColour}';
      case BackgroundFill.blur:
        // The blur fill: split, cover+blur behind, fit in front.
        fit = '${inputLabel}split=2[bs$i][fs$i];'
            '[bs$i]scale=$w:$h:force_original_aspect_ratio=increase'
            ',crop=$w:$h,gblur=sigma=${backgroundBlurSigma(w)}[bb$i];'
            '[fs$i]scale=$w:$h:force_original_aspect_ratio=decrease[fb$i];'
            '[bb$i][fb$i]overlay=(W-w)/2:(H-h)/2';
    }
    // A curved clip: the curve composition IS the tail (see the
    // note above) — rebase, split, per-piece trim + re-time,
    // concat, then the shared fps/format normalisation.
    if (curveSegments != null) {
      // The composition, statement by statement. The
      // follow crop's statement, when one stands,
      // opens it (see the note at the head).
      final out = StringBuffer('$cropPrefix$fit');
      // Rebase so the pieces' trim windows are measured from the
      // fitted stream's first frame, then split one branch per
      // piece (labels carry the clip index and the piece index,
      // so two curved clips never collide).
      out.write(',setsar=1,setpts=PTS-STARTPTS,split=${curveSegments.length}');
      for (var k = 0; k < curveSegments.length; k++) {
        out.write('[cs${i}_$k]');
      }
      out.write(';');
      // Each piece: cut its window out of the split branch,
      // rebase it, and re-time it by its own speed.
      for (var k = 0; k < curveSegments.length; k++) {
        // This piece's window and speed.
        final piece = curveSegments[k];
        out.write(
          '[cs${i}_$k]trim=start=${seconds(piece.start)}'
          ':end=${seconds(piece.end)}'
          ',setpts=PTS-STARTPTS,setpts=PTS/${_speedText(piece.factor)}'
          '[cp${i}_$k];',
        );
      }
      // The pieces rejoined in order, then the shared tail.
      for (var k = 0; k < curveSegments.length; k++) {
        out.write('[cp${i}_$k]');
      }
      out.write(
        'concat=n=${curveSegments.length}:v=1:a=0,fps=30,format=yuv420p',
      );
      return out.toString();
    }
    // The tail every fill shares: sample-aspect normalisation,
    // the clip's backwards stage when it plays backwards, the
    // clip's speed, the shared frame rate and pixel format. The
    // order is the honest one, verified against the real ffmpeg
    // before it was written here: the input's -ss/-t trims the
    // window, the fit settles it on the canvas, reverse runs
    // THAT window backwards, and the speed then applies to the
    // reversed piece as a whole (a 2x backwards clip lasts
    // exactly half as long, its halves swapped). With no
    // backwards stage the string is byte-identical to the tail
    // this builder has always produced. A curved clip never
    // arrives here with [reversed] set: EditorState keeps
    // curves and backwards mutually exclusive, and the curve
    // composition above is the tail when a curve is chosen.
    final reversePart = reversed ? ',reverse' : '';
    return '$cropPrefix$fit,setsar=1$reversePart$setpts,fps=30,format=yuv420p';
  }

  // The filter chain (leading comma included) for one clip's
  // effect, appended to its segment chain right after the filter
  // step — '' when the clip has no effect, so an effect-free
  // segment stays byte-identical to the graph this builder has
  // always produced.
  //
  // Slow Zoom is composed here rather than read from the model: its
  // growth is animated, so the chain is built from the clip's own
  // length and the canvas size. The picture is scaled UP a little
  // more on every frame (scale's eval=frame re-reads its size
  // expressions per frame — crop's size expressions, by contrast,
  // are read once at setup and cannot animate; verified against
  // the real ffmpeg), growing to about 130% over the clip, and a
  // centre crop then brings every frame back to exactly the
  // canvas size, so the joined video's dimensions never move.
  // The crop's corner is spelled from t and the canvas alone —
  // centre*(canvas*zoom) - canvas/2 — never left to crop's
  // defaults: those read crop's iw/ih ONCE at setup (with the
  // canvas size itself, the geometry of the scale's first
  // frame), so a default corner froze at 0/0 and the zoom
  // anchored at the scaled frame's top-left, the picture
  // drifting toward the bottom-right as it grew (measured on
  // the real binary: a centre marker wandered +46/+26 px over
  // a 320x180 render). The spelled corner keeps the window
  // centred at every moment — the wave-79 scene camera's
  // proven spelling (scene_command.dart).
  String _effectChain(Clip clip, ({int width, int height}) size) {
    // The clip's chosen effect.
    final effect = clip.effect;
    // No effect: the segment chain stays untouched.
    if (effect == ClipEffect.none) return '';
    // The clip's Amount dose for the effect (100 = full strength,
    // the rendering this builder has always produced).
    final amount = clip.effectAmount;
    // Slow Zoom: the animated chain, sized to this clip + canvas.
    if (effect.isSlowZoom) {
      // A zero dose renders the clip UN-ZOOMED: the whole step is
      // omitted rather than composed at zero strength — a scale
      // of exactly 1 on every frame would still pay for the
      // scale + crop and carry a useless "0*t" term, while
      // omitting it leaves the segment exactly as an effect-free
      // clip's. (Documented choice for the degenerate dose.)
      if (amount <= 0) return '';
      // The clip's MOVING length in the export (the zoom's
      // time span): the freeze is NOT counted — the hold is
      // appended after this chain in the segment (see the
      // freeze tail in build()), so the held frames never
      // pass through the zoom; a span that counted them
      // would leave the zoom unfinished, frozen mid-growth.
      final span = seconds(clip.playedDuration);
      // The growth over the clip: 30% at full dose (spelled "0.3",
      // byte-identical to the chain this builder has always
      // emitted), scaled linearly by the dose below it.
      final growth = _fractionText(0.3 * amount / 100);
      // The growth expression over t, shared by the scale
      // and the crop's corner below.
      final zoom = '(1+$growth*t/$span)';
      // The centred window over the growth (see the header
      // comment): its corner at centre*(canvas*zoom) -
      // canvas/2 on each axis, spelled from t and the canvas
      // alone — never from crop's iw/ih.
      return ",scale=w='iw*$zoom':h='ih*$zoom':eval=frame"
          ',crop=${size.width}:${size.height}'
          ":x='0.5*${size.width}*$zoom-${_fractionText(size.width / 2)}'"
          ":y='0.5*${size.height}*$zoom-${_fractionText(size.height / 2)}'"
          ',setsar=1';
    }
    // Every other effect: the model's chain at this clip's dose
    // ('' when a doseable effect is dialled to zero, so the
    // segment stays untouched then too).
    final chain = effect.chainForAmount(amount);
    return chain.isEmpty ? '' : ',$chain';
  }

  // The filter chain (leading comma included) for a
  // build-named style zoom (wave 86 — see [ClipZoom]):
  // the Slow Zoom spelling, composed from the zoom's
  // own factor expression instead of the effect's
  // fixed growth — scale up per frame (eval=frame
  // re-reads the size expressions; crop's cannot, so
  // the crop's corner is spelled from t and the canvas
  // alone, centre*(canvas*zoom) − canvas/2, exactly
  // the spelling _effectChain's note proves). The
  // movement applies to the segment's finished picture
  // (after the fit, the look and the effect), and the
  // crop returns every frame to exactly the canvas
  // size, so the joined video's dimensions never move.
  String _zoomChain(ClipZoom zoom, ({int width, int height}) size) {
    // The factor expression the factories composed.
    final z = zoom.factor;
    return ",scale=w='iw*$z':h='ih*$z':eval=frame"
        ',crop=${size.width}:${size.height}'
        ":x='0.5*${size.width}*$z-${_fractionText(size.width / 2)}'"
        ":y='0.5*${size.height}*$z-${_fractionText(size.height / 2)}'"
        ',setsar=1';
  }

  // The filter statements that finish the joined audio ([aclip] in,
  // [aout] out) for a project with background music and/or muted
  // original sound and/or placed sound effects. Only called when
  // one of those applies — with none, the join names [aout] itself
  // and none of this exists.
  //
  // [musicIndex] is the music file's input index; [totalEffective]
  // is the finished video's exact length (transitions accounted
  // for), which the looped music is trimmed to. [sounds] are the
  // placed sounds that will be heard (see build()'s pinning) and
  // [soundIndices] their input indices, in the same order.
  List<String> _audioFinishStatements({
    required Project project,
    required int musicIndex,
    required Duration totalEffective,
    required List<PlacedSound> sounds,
    required List<int> soundIndices,
  }) {
    // The project's background-audio choices.
    final audio = project.audio;
    // The statements, in the order they consume each other's labels.
    final statements = <String>[];
    // The clips' own sound level in the final audio: zero when
    // muted, full otherwise.
    final clipVolume = _volumeText(audio.originalMuted ? 0 : 1);
    // The label the clips-and-music mix below produces: the final
    // [aout] when no placed sounds follow it, a working [amain]
    // when they do — the sounds are mixed onto it at the end.
    // With no sounds the statements stay byte-identical to the
    // ones this builder has always emitted.
    final mixedLabel = sounds.isEmpty ? 'aout' : 'amain';
    if (!audio.hasMusic) {
      // Muted with no music: the clips' track itself, levelled, IS
      // the mix the sounds (if any) land on — a silent track when
      // muted, never a missing one.
      statements.add('[aclip]volume=$clipVolume[$mixedLabel]');
      // Skip the whole music branch below; the placed sounds (if
      // any) are appended after it.
      if (sounds.isEmpty) return statements;
    } else {
      // Ducking is live only when a strength is chosen; its parameter
      // set comes from the model (null = off).
      final duckParams = audio.ducking.sidechainParams;
      // The clips' sound at its chosen level, ready for mixing. With
      // ducking, the levelled sound SPLITS: one copy goes to the mix
      // as always, the second becomes the compressor's key — the
      // music dips in response to exactly the sound the listener
      // hears in the mix (a muted original therefore never dips the
      // music: its key copy is silent, honestly). The routing was
      // verified against the real ffmpeg before it was written here:
      // a steady music tone under a coming-and-going voice tone
      // dipped by the strength's measured amount and recovered fully.
      if (duckParams != null) {
        statements.add('[aclip]volume=$clipVolume,asplit=2[aclipv][akey]');
      } else {
        statements.add('[aclip]volume=$clipVolume[aclipv]');
      }
      // The music's fades, appended after its volume when chosen: a
      // 1-second fade in from the very start, and/or a 1-second fade
      // out ending exactly with the video. They sit AFTER the atrim,
      // so the fade-out's start is measured on the already-trimmed
      // music — it is the fade the listener actually hears at the
      // end of the finished video. A video of a second or less fades
      // out from its start (the whole track is one short fade).
      var fades = '';
      if (audio.musicFadeIn) {
        fades += ',afade=t=in:st=0:d=1';
      }
      if (audio.musicFadeOut) {
        // Where the fade out begins: one second before the end.
        final fadeOutStart = totalEffective > const Duration(seconds: 1)
            ? totalEffective - const Duration(seconds: 1)
            : Duration.zero;
        fades += ',afade=t=out:st=${seconds(fadeOutStart)}:d=1';
      }
      // The music's level: the flat chosen volume, or — with envelope
      // points — the compiled per-frame expression INSTEAD of it (the
      // points' levels are absolute: the envelope is the volume, the
      // slider's flat value no longer applies). The expression is
      // single-quoted because its if() calls carry commas the filter
      // parser would otherwise split on; eval=frame makes the volume
      // filter re-read it on every frame so the level can travel.
      final envelopeExpr = audio.envelopeExpression;
      final musicVolume = envelopeExpr != null
          ? "volume='$envelopeExpr':eval=frame"
          : 'volume=${_volumeText(audio.musicVolume)}';
      // The music: the looped input trimmed to the video's exact
      // length, set to its level (flat or envelope), faded as chosen.
      // With ducking the branch stops at a working label and the
      // compressor statement below finishes it into [amusic].
      final musicLabel = duckParams != null ? 'amusicraw' : 'amusic';
      statements.add(
        '[$musicIndex:a]atrim=0:${seconds(totalEffective)}'
        ',$musicVolume$fades[$musicLabel]',
      );
      if (duckParams != null) {
        // The duck itself: the prepared music is the compressor's
        // main input, the clips' sound copy its sidechain key.
        statements
            .add('[amusicraw][akey]sidechaincompress=$duckParams[amusic]');
      }
      // The mix: the clips' sound decides the length (duration=first,
      // so the mix is exactly as long as the joined video's audio),
      // and dropout_transition=0 keeps the levels steady — no fading
      // dips where one side's frames end.
      statements.add(
        '[aclipv][amusic]amix=inputs=2:duration=first'
        ':dropout_transition=0[$mixedLabel]',
      );
    }
    // The placed sounds (wave 70): each one is resampled to the
    // engine's 48 kHz, delayed to its moment on the timeline and
    // trimmed to the video's end (a sound placed near the end is
    // cut by the end, never past it), then all of them are mixed
    // onto the clips-and-music mix at once. The final mix keeps
    // the mix's own length (duration=first) and does NOT
    // normalise: a placed sound is meant to sit ON TOP of the
    // mix at its own level, not to push everything else down
    // (amix's normalise would divide every side by the input
    // count). The routing was verified against the real ffmpeg
    // before it was written here (the wave-70 export smoke
    // test: a silent clip with a pop at 1s and a custom sound at
    // 2s measures quiet, loud, loud in its three windows).
    if (sounds.isNotEmpty) {
      // The mix's label followed by every sound's branch label.
      final mixInputs = StringBuffer('[amain]');
      for (var i = 0; i < sounds.length; i++) {
        // This sound's branch: resample, delay, trim.
        statements.add(
          '[${soundIndices[i]}:a]aresample=48000'
          ',adelay=${sounds[i].at.inMilliseconds}:all=1'
          ',atrim=0:${seconds(totalEffective)}[asfx$i]',
        );
        mixInputs.write('[asfx$i]');
      }
      // The final mix onto [aout].
      statements.add(
        '$mixInputs'
        'amix=inputs=${sounds.length + 1}:duration=first'
        ':dropout_transition=0:normalize=0[aout]',
      );
    }
    return statements;
  }

  // Builds the full ffmpeg argument list for exporting [project] to
  // [outputPath]. The first argument is '-y' (overwrite the output).
  // [title] carries the drawn title PNG when the project has a title;
  // [sticker] the drawn sticker PNG when it has a sticker; [logo]
  // the brand logo overlay; [overlay] the picture-in-picture
  // overlay; [captions] the drawn PNGs of the project's manual
  // caption lines, one per line. They are independent — any mix
  // may be present.
  //
  // [captionStrip] (wave 83) is the captions' alternative
  // spelling: ONE pre-rendered animated PNG holding the whole
  // caption band as timed frames, named INSTEAD of [captions]
  // (the Direct Clips render builds it — a word-dense clip's
  // per-line inputs measured gigabytes, see CaptionStripOverlay).
  // A build names one or the other; naming both is refused.
  // With no strip named, every argument stays byte-identical
  // to the builds from before the strip existed.
  //
  // [zoom] and [titleCard] (wave 86) are the pro-finish
  // styles' two additions, in the same spirit: a [ClipZoom]
  // moves the ONE clip's picture inside its own segment
  // chain (no new inputs at all), and a [TitleCardOverlay]
  // lays its full-canvas card over the opening seconds as
  // ONE extra input after every other. Both default to
  // null, and with both null every argument stays
  // byte-identical to the builds from before they existed.
  // A zoom names a movement for THE clip, so it is only
  // defined for a one-clip project — build() refuses it
  // for a longer timeline.
  //
  // [followCrop] (wave 91) names a face-following
  // crop for THE clip, under the same one-clip rule:
  // one crop filter at the head of its segment
  // chain, its x a function of t through the path's
  // keyframes. Null — the default — keeps every
  // argument byte-identical to the builds from
  // before it existed.
  //
  // [factCard] (wave 88) is the animated fact card: ONE
  // pre-rendered band strip (engine/fact_card.dart) laid
  // over its window as ONE extra input after even the
  // title card's — the input order's last place, so no
  // earlier input's index moves. Null — the default —
  // keeps every argument byte-identical to the builds
  // from before it existed.
  // Throws ArgumentError when the project has no clips — the UI disables
  // Export in that case, and this guard keeps the engine honest too.
  // Ignored clips (Clip.ignored) are simply absent from the
  // composition: the steps below run on the project WITHOUT them, so
  // their files are never even opened. A project whose clips are ALL
  // ignored has nothing to export and throws the same way.
  //
  // The two overrides exist for the DRAFT export (buildDraft): a
  // draft is the same composition rendered smaller and faster, so
  // it runs through THIS method with a smaller canvas and the
  // fastest encoder preset instead of forking the graph logic.
  // Both default to null — the project's own canvas and the usual
  // preset — and with both null every argument is byte-identical
  // to the command this builder has always made.
  List<String> build({
    required Project project,
    required String outputPath,
    TitleOverlay? title,
    StickerOverlay? sticker,
    LogoOverlay? logo,
    MediaOverlay? overlay,
    List<CaptionOverlay>? captions,
    CaptionStripOverlay? captionStrip,
    List<AnimatedStickerOverlay> animatedStickers = const [],
    ClipZoom? zoom,
    ClipFollowCrop? followCrop,
    TitleCardOverlay? titleCard,
    FactCardOverlay? factCard,
    ({int width, int height})? canvasSizeOverride,
    String? presetOverride,
  }) {
    if (project.clips.isEmpty) {
      throw ArgumentError('Cannot export a project with no clips.');
    }

    // The caption strip and the caption list are two
    // spellings of the same words (wave 83): a build names
    // one or the other. Both at once would lay the words
    // down twice and leave the input counting below
    // guessing which spelling the steps should read —
    // refuse it, the no-clips guard's way.
    if (captionStrip != null && captions != null && captions.isNotEmpty) {
      throw ArgumentError(
        'Cannot export with both a caption strip and caption lines: '
        'name one or the other.',
      );
    }

    // Drop the ignored clips, if any. When none are ignored the
    // project passes through untouched and every argument below is
    // byte-identical to the command this builder has always made;
    // when some are, the composition sees only the kept clips —
    // inputs, segment indexes, joins and totals all follow from
    // the shorter list with no special cases anywhere else.
    if (project.clips.any((clip) => clip.ignored)) {
      // The clips that DO export, in timeline order.
      final kept = [
        for (final clip in project.clips)
          if (!clip.ignored) clip,
      ];
      // Every clip ignored: nothing would render — refuse, like
      // the no-clips case above.
      if (kept.isEmpty) {
        throw ArgumentError(
          'Cannot export: every clip is ignored. Restore a clip first.',
        );
      }
      project = project.copyWith(clips: kept);
    }

    // A zoom (wave 86) is one clip's movement, spelled
    // into that clip's segment chain: on a longer
    // timeline it would be a guess which clip it meant,
    // so it is refused, the no-clips guard's way. The
    // count is the EXPORTED list's (after the ignored
    // thinning above): a project that exports one clip
    // may zoom it.
    if (zoom != null && project.clips.length != 1) {
      throw ArgumentError(
        'Cannot export with a zoom on a multi-clip project: '
        'a zoom belongs to a single clip.',
      );
    }

    // A follow crop (wave 91) is one clip's framing
    // for the same reason: on a longer timeline it
    // would be a guess which clip it framed, so it
    // is refused, the zoom guard's way.
    if (followCrop != null && project.clips.length != 1) {
      throw ArgumentError(
        'Cannot export with a follow crop on a multi-clip project: '
        'a follow crop belongs to a single clip.',
      );
    }

    // The frame every segment is fitted into: the project's own
    // canvas, or the draft's halved one when an override rides in.
    final size = canvasSizeOverride ?? project.canvasSize();
    final args = <String>['-y'];

    // Step 1: one input per clip, already windowed by -ss/-t. The -t
    // window is the clip's TRIM length (source time): at 2x speed the
    // export still reads the whole trimmed window, then plays it back
    // in half the time inside the filter graph.
    for (final clip in project.clips) {
      args
        ..addAll(['-ss', seconds(clip.trimStart)])
        ..addAll(['-t', seconds(clip.trimLength)])
        ..addAll(['-i', clip.sourcePath]);
    }

    // The transition length for this export (null = plain concat).
    // Decided once, before any input or filter is written, because it
    // changes both the segment chains (settb) and the join below.
    final fade = _transitionDuration(project);

    // The title's PNG input(s) become the inputs right after the
    // clips, looped for the project's whole (pre-transition)
    // length — always at least as long as the joined video they
    // will be overlaid on. A plain / Rise / Fade title is ONE input
    // (the drawn PNG); a Typewriter title is one input PER PREFIX
    // frame, in order, and occupies that many input slots — the
    // sticker and music indexes below count them all. A title with
    // a MOTION track is one input per baked frame instead, and the
    // track replaces the animation outright: a motion title never
    // occupies prefix slots, even if its animation says Typewriter
    // (the export does not render prefixes for it at all).
    final titleMotionFrames = title?.motionFrames ?? const [];
    final titleFrames = title != null &&
            titleMotionFrames.isEmpty &&
            title.animation == TitleAnimation.typewriter
        ? title.prefixPngPaths
        : const <String>[];
    // How many inputs the title occupies (0 = no title).
    final titleInputCount = title == null
        ? 0
        : (titleMotionFrames.isNotEmpty
            ? titleMotionFrames.length
            : (titleFrames.isNotEmpty ? titleFrames.length : 1));
    if (title != null) {
      // The looped inputs to add: the motion track's baked frames
      // when it has them, else the prefix frames for a Typewriter
      // title, otherwise the single drawn PNG.
      final titleInputs = titleMotionFrames.isNotEmpty
          ? [for (final frame in titleMotionFrames) frame.pngPath]
          : (titleFrames.isNotEmpty ? titleFrames : [title.pngPath]);
      for (final path in titleInputs) {
        args
          ..addAll(['-loop', '1'])
          ..addAll(['-t', seconds(project.totalDuration)])
          ..addAll(['-i', path]);
      }
    }

    // The sticker PNG becomes the input right after the title PNG
    // (or right after the clips when there is no title), looped the
    // same way — the overlays chain in step 4 read the two inputs
    // in exactly this order. A sticker with a motion track occupies
    // one input per baked frame, counted like the title's.
    final stickerMotionFrames = sticker?.motionFrames ?? const [];
    // How many inputs the sticker occupies (0 = no sticker).
    final stickerInputCount = sticker == null
        ? 0
        : (stickerMotionFrames.isNotEmpty
            ? stickerMotionFrames.length
            : 1);
    if (sticker != null) {
      // The looped inputs to add: the motion track's baked frames
      // when it has them, otherwise the single drawn PNG.
      final stickerInputs = stickerMotionFrames.isNotEmpty
          ? [for (final frame in stickerMotionFrames) frame.pngPath]
          : [sticker.pngPath];
      for (final path in stickerInputs) {
        args
          ..addAll(['-loop', '1'])
          ..addAll(['-t', seconds(project.totalDuration)])
          ..addAll(['-i', path]);
      }
    }

    // The project's background-audio choices (music file + levels).
    final audio = project.audio;

    // The music file becomes the input right after the overlay PNGs
    // (or right after the clips when there are none), looped forever:
    // the filter graph trims the loop to the video's exact length, so
    // a short song covers a long video and a long song is cut short.
    // The file may be a VIDEO whose sound alone is the music (wave
    // 54): the graph below reads this input through [musicIndex:a]
    // only — its first audio stream — so its picture never enters
    // the graph and the output maps nothing from it. The loop and
    // the trim work exactly as they do for an audio file (proven
    // on the real binary: a 2-second music video under a 5-second
    // project repeats, beeps landing at 0.25 s and 4.25 s).
    if (audio.hasMusic) {
      args
        ..addAll(['-stream_loop', '-1'])
        ..addAll(['-i', audio.musicPath!]);
    }

    // The music input's index in the command, used by its filter
    // chain below: one past the clips, plus however many inputs
    // the title occupies (one PNG — or every Typewriter frame —
    // or every motion frame), plus however many the sticker
    // occupies (one PNG, or every motion frame).
    final musicIndex =
        project.clips.length + titleInputCount + stickerInputCount;

    // The logo file becomes the input right after the music (or
    // right after the overlay PNGs when there is no music),
    // looped for the project's whole length like the PNG inputs
    // — an image input must be looped or the overlay would run
    // out of frames after the first one. It goes LAST so no
    // earlier input's index moves: the music keeps the number
    // computed above, and the logo's own index counts it in.
    if (logo != null) {
      args
        ..addAll(['-loop', '1'])
        ..addAll(['-t', seconds(project.totalDuration)])
        ..addAll(['-i', logo.filePath]);
    }

    // The logo input's index in the command, used by its overlay
    // step below: one past the clips, the title's and sticker's
    // inputs, and the music input when there is one.
    final logoIndex = musicIndex + (audio.hasMusic ? 1 : 0);

    // The picture-in-picture overlay's file becomes the input
    // right after the logo (or after the music / overlay PNGs
    // when there is no logo) — LAST, so no earlier input's index
    // moves. The read is capped at the overlay's window on the
    // project timeline: a video plays from its own beginning and
    // loops to fill the window when it is shorter (the music
    // input's -stream_loop habit); a photo is looped as a still
    // for exactly the window (the logo input's -loop habit). The
    // graph shifts the stream onto its window afterwards (see
    // _mediaOverlaySteps).
    if (overlay != null) {
      // The window's length as ffmpeg time text.
      final windowText = seconds(
        Duration(
          milliseconds:
              (overlay.windowSeconds(project.totalDuration) * 1000)
                  .round(),
        ),
      );
      if (overlay.isImage) {
        args
          ..addAll(['-loop', '1'])
          ..addAll(['-t', windowText])
          ..addAll(['-i', overlay.filePath]);
      } else {
        args
          ..addAll(['-stream_loop', '-1'])
          ..addAll(['-t', windowText])
          ..addAll(['-i', overlay.filePath]);
      }
    }

    // The overlay input's index in the command, used by its
    // overlay step below: the logo's index, plus the logo input
    // itself when there is one.
    final overlayIndex = logoIndex + (logo != null ? 1 : 0);

    // The caption lines that will actually draw, with their
    // windows pinned to this project's length: an end past the
    // video's own end is pulled back to it, and a line whose
    // window starts at or past the end (or closes before it
    // opens) is dropped — it would cover no frame at all. (The
    // model's linesForDuration applies the same pinning for the
    // .srt, so the drawn captions and the sidecar agree.) Null,
    // an empty list, or a list whose lines all fall outside the
    // video leaves NO effective captions — and no trace in the
    // arguments: the build stays byte-identical to one made
    // before captions existed.
    final effectiveCaptions = <CaptionOverlay>[];
    if (captions != null) {
      // The video's length in fractional seconds.
      final totalSeconds = project.totalDuration.inMilliseconds / 1000;
      for (final caption in captions) {
        // The window's start, pinned into the video.
        final start =
            caption.startSeconds < 0 ? 0.0 : caption.startSeconds;
        // The window's end, pinned the same way.
        var end = caption.endSeconds;
        if (end > totalSeconds) end = totalSeconds;
        // A window that still covers something survives.
        if (start < totalSeconds && end > start) {
          effectiveCaptions.add(
            CaptionOverlay(
              pngPath: caption.pngPath,
              startSeconds: start,
              endSeconds: end,
              // The named top (Direct Clips, wave 80) rides
              // the pinning like the path does.
              topFraction: caption.topFraction,
            ),
          );
        }
      }
    }

    // Each effective caption's PNG becomes an input AFTER the
    // picture-in-picture overlay's — LAST, so no earlier input's
    // index moves (the title's and logo's rule). Like the title
    // PNGs, each is looped for the project's whole length: the
    // overlay statement's enable window shows it only inside
    // its line's stretch, and the loop keeps the picture stream
    // from ever being the shorter one (see _pngOverlayStatement
    // on :shortest=1).
    //
    // A caption strip (wave 83) takes this same slot as ONE
    // input instead of the per-line PNGs: the animated file
    // already spans the project's length with its timing
    // inside it, so it is read plainly — capped at the
    // project's length like the looped PNGs are, but not
    // looped (a loop would start the words over at the
    // file's end; the file's own last frame is a caption
    // state or a transparent stretch, and the cap plus the
    // statement's :shortest=1 keep the picture stream from
    // ever being the shorter one, the PNGs' own rule).
    if (captionStrip != null) {
      args
        ..addAll(['-t', seconds(project.totalDuration)])
        ..addAll(['-i', captionStrip.filePath]);
    } else {
      for (final caption in effectiveCaptions) {
        args
          ..addAll(['-loop', '1'])
          ..addAll(['-t', seconds(project.totalDuration)])
          ..addAll(['-i', caption.pngPath]);
      }
    }

    // The first caption input's index in the command, used by
    // the caption steps below: the overlay's index, plus the
    // overlay input itself when there is one.
    final captionIndex = overlayIndex + (overlay != null ? 1 : 0);

    // The placed sounds that will actually be heard (wave 70):
    // a sound whose moment sits at or past the video's end
    // covers no moment at all, so it is dropped here — it never
    // becomes an input and leaves no trace in the arguments
    // (the captions' pinning rule, on the same clock). A
    // project with no placed sounds adds nothing at all: the
    // build stays byte-identical to one made before placed
    // sounds existed (a builder test pins that).
    final effectiveSounds = <PlacedSound>[
      for (final sound in project.sounds)
        if (sound.at < project.totalDuration) sound,
    ];

    // Each effective sound's file becomes an input AFTER the
    // caption PNGs — after every picture input, so no earlier
    // input's index moves (the title's and logo's rule; the
    // animated stickers' files follow them, see below). Read
    // once, plainly: the audio finishing delays it to its
    // moment and trims it to the video's end.
    for (final sound in effectiveSounds) {
      args.addAll(['-i', sound.path]);
    }

    // The first sound input's index in the command, used by
    // the audio finishing below: the caption block's index,
    // plus however many inputs the captions occupy — one
    // per line, or the strip's single input when a strip
    // is named (wave 83).
    final soundIndex =
        captionIndex + (captionStrip != null ? 1 : effectiveCaptions.length);

    // The placed animated stickers that will actually draw
    // (wave 78), with their windows pinned to this project's
    // length the captions' way: a start at or past the end
    // covers no frame and is dropped, an end past the end
    // is pulled back to it. An empty effective list — the
    // default for every project made before they existed —
    // leaves NO trace in the arguments: the build stays
    // byte-identical to one made before animated stickers
    // existed (a builder test pins that).
    final effectiveAnimatedStickers = <AnimatedStickerOverlay>[];
    {
      // The video's length in fractional seconds.
      final totalSeconds = project.totalDuration.inMilliseconds / 1000;
      for (final sticker in animatedStickers) {
        // The window's start, pinned into the video.
        final start =
            sticker.startSeconds < 0 ? 0.0 : sticker.startSeconds;
        // The window's end, pinned the same way (the value's
        // own rule, read against the raw start, then the
        // pinned start applied below).
        var end = sticker.endSeconds(project.totalDuration);
        if (end > totalSeconds) end = totalSeconds;
        // A window that still covers something survives.
        if (start < totalSeconds && end > start) {
          effectiveAnimatedStickers.add(
            AnimatedStickerOverlay(
              filePath: sticker.filePath,
              startSeconds: start,
              durationSeconds: end - start,
              centerX: sticker.centerX,
              centerY: sticker.centerY,
              sizePercent: sticker.sizePercent,
            ),
          );
        }
      }
    }

    // Each effective sticker's animated file becomes an
    // input AFTER the placed sounds' — LAST, so no earlier
    // input's index moves (the title's and logo's rule).
    // The read is capped at the sticker's window and looped
    // to fill it: the file's own loop is a second or two,
    // the window usually longer (the picture-in-picture
    // input's -stream_loop habit, on an image stream).
    for (final sticker in effectiveAnimatedStickers) {
      // The window's length as ffmpeg time text.
      final windowText = seconds(
        Duration(
          milliseconds: (sticker.windowSeconds(project.totalDuration) * 1000)
              .round(),
        ),
      );
      args
        ..addAll(['-stream_loop', '-1'])
        ..addAll(['-t', windowText])
        ..addAll(['-i', sticker.filePath]);
    }

    // The first animated sticker input's index in the
    // command, used by the sticker steps below: the sound
    // block's index, plus however many inputs the sounds
    // occupy.
    final animatedStickerIndex = soundIndex + effectiveSounds.length;

    // The title card's PNG (wave 86) becomes the input
    // after the animated stickers' — LAST of all, so no
    // earlier input's index moves (the title's and logo's
    // rule). Like the title PNGs it is looped for the
    // project's whole length: its overlay step's enable
    // window shows it only over the opening seconds, and
    // the loop keeps its stream from ever being the
    // shorter one.
    if (titleCard != null) {
      args
        ..addAll(['-loop', '1'])
        ..addAll(['-t', seconds(project.totalDuration)])
        ..addAll(['-i', titleCard.pngPath]);
    }

    // The title card input's index in the command, used
    // by its overlay step below: the animated stickers'
    // block index, plus however many inputs they occupy.
    final titleCardIndex =
        animatedStickerIndex + effectiveAnimatedStickers.length;

    // The fact card's strip (wave 88) becomes the input
    // after the title card's — LAST of all, so no
    // earlier input's index moves (the title's and
    // logo's rule). Like the placed animated stickers'
    // files it is read looped and capped at its own
    // window: the strip's frames ARE the window's
    // animation, and its step shifts the loop onto the
    // window and enables it only there, so the loop
    // never shows outside it (see _factCardSteps).
    if (factCard != null) {
      // The window's length as ffmpeg time text.
      final windowText = seconds(
        Duration(
          milliseconds: (factCard.seconds * 1000).round(),
        ),
      );
      args
        ..addAll(['-stream_loop', '-1'])
        ..addAll(['-t', windowText])
        ..addAll(['-i', factCard.filePath]);
    }

    // The fact card input's index in the command, used
    // by its overlay step below: the title card's
    // index, plus the title card input itself when
    // there is one.
    final factCardIndex = titleCardIndex + (titleCard != null ? 1 : 0);

    // True when any overlay still has to be laid over the joined
    // video: the joins then hand their video out as [vjoined] and
    // step 4's overlay chain produces the final [vout].
    final hasOverlay = title != null ||
        sticker != null ||
        logo != null ||
        overlay != null ||
        effectiveCaptions.isNotEmpty ||
        captionStrip != null ||
        effectiveAnimatedStickers.isNotEmpty ||
        titleCard != null ||
        factCard != null;

    // The finished video's exact length: the clips' total, minus one
    // transition length per join when transitions apply. The music
    // is trimmed to THIS length, not the raw total, so it ends with
    // the picture instead of running past the last blend.
    final totalEffective = fade == null
        ? project.totalDuration
        : project.totalDuration - fade * (project.clips.length - 1);

    // True when the joined audio still needs finishing after the
    // join: music to mix in, the clips' own sound to mute, or
    // placed sounds to lay over it. When none applies, the join
    // names the final [aout] itself and the graph stays
    // byte-identical to the original builder.
    final finishAudio =
        audio.hasMusic || audio.originalMuted || effectiveSounds.isNotEmpty;

    // The label the join hands the clips' audio to: the finisher's
    // [aclip] when finishing applies, otherwise the final [aout].
    final joinedAudioLabel = finishAudio ? 'aclip' : 'aout';

    // The project's colour look, in the pieces the segment chains
    // compose: the whole chain for the plain path (null when the
    // project has no graded branch and neutral adjustments — then
    // segments stay exactly as they were before filters existed),
    // and the graded / adjustment chains separately for the
    // intensity blend. The graded branch is the grade source's
    // chain — a preset, or an imported LUT (its lut3d chain) —
    // followed by the Character bundle when its dose is above
    // zero; the blend below doses the whole branch identically.
    final look = project.filter;
    final lookChain = look.ffmpegChain;
    final gradedChain = look.gradedChain;
    final adjustChain = look.adjustChain;
    // True when the graded branch must be BLENDED with the
    // original picture instead of applied outright: a branch
    // exists and the intensity sits below full. At full intensity
    // (or with no branch) the plain path below produces exactly
    // the chain this builder has always produced.
    final blendLook = gradedChain != null && look.intensity < 1;

    // The project's Fix shelf as a chain fragment (leading comma
    // included), or '' when no fix applies — every segment chain
    // then stays byte-identical to the graph this builder has
    // always produced. The fix belongs to each clip's own chain,
    // ahead of the grade: it cleans the footage the grade then
    // styles, and living inside the segment (not after the join)
    // keeps transitions and fades working exactly as they do.
    final fixChain = project.fix.ffmpegChain;
    final fixPart = fixChain != null ? ',$fixChain' : '';

    // Step 2: the per-segment filter chains.
    final filter = StringBuffer();
    for (var i = 0; i < project.clips.length; i++) {
      final clip = project.clips[i];
      // This clip's speed curve pieces (null = no curve: the one
      // constant speed below rules, exactly as it always has).
      final curveSegments = clip.speedSegments;
      // Speed pieces for this clip, empty at normal speed: video
      // timestamps divided by the speed, audio tempo set to the speed.
      // A curved clip passes NO plain setpts/atempo anywhere — its
      // pieces carry their own (see _fitChainStart and the audio
      // branch below).
      final setpts = curveSegments == null && clip.speed != 1
          ? ',setpts=PTS/${_speedText(clip.speed)}'
          : '';
      final atempo = curveSegments == null && clip.speed != 1
          ? ',atempo=${_speedText(clip.speed)}'
          : '';
      // This clip's backwards stage for its sound ('' unless the
      // clip plays backwards — Clip.reverseApplies — so the
      // audio statement stays byte-identical for a forwards
      // clip): the window's sound reversed, placed BEFORE the
      // speed's atempo so the tempo applies to the reversed
      // sound as a whole, mirroring the video's
      // reverse-then-speed order (see _fitChainStart). It only
      // ever lands in the real-audio branch below: a clip with
      // no audio gets generated silence, and silence backwards
      // is silence, so its statement needs no stage at all. A
      // curved clip never carries it (curves and backwards are
      // mutually exclusive — see Clip.reversed).
      final areverse = clip.reverseApplies ? ',areverse' : '';
      // This clip's freeze tail (both '' unless the clip
      // freezes its ending — Clip.freezeDuration — so a
      // freeze-free segment stays byte-identical): the video
      // holds its last frame for the freeze (tpad clones it),
      // appended at the very END of the segment chain — after
      // the look and the effect, so the held frame is the
      // finished picture, grading and all, and after the
      // backwards stage inside the fit, so a backwards clip
      // holds its last PLAYED frame — and the audio pads
      // with exactly the same length of silence (apad's
      // pad_dur), so the segment lasts exactly
      // Clip.effectiveDuration and the joins below stay
      // seamless. Both were proven against the real ffmpeg
      // before they were written here: a 2-second clip with
      // a 2-second freeze exports at exactly 4.000 s, its
      // last frame still standing at 3.5 s and its held
      // stretch measuring silence (−91 dB) where the moving
      // part's tone read −24 dB.
      final freezeVideo = clip.freezeDuration > Duration.zero
          ? ',tpad=stop_mode=clone:stop_duration='
              '${seconds(clip.freezeDuration)}'
          : '';
      final freezeAudio = clip.freezeDuration > Duration.zero
          ? ',apad=pad_dur=${seconds(clip.freezeDuration)}'
          : '';
      // This clip's Voice Fix chain ('' when the fix is unused, so
      // the audio statement stays byte-identical to the one this
      // builder has always written). It lands INSIDE the clip's own
      // audio chain, after the speed stage (after the plain atempo
      // below; after the pieces' concat for a curved clip) and
      // before the join — so everything downstream, the music mix
      // and the ducking sidechain included, hears the FIXED voice.
      final audioFix = clip.audioFix.ffmpegChain.isEmpty
          ? ''
          : ',${clip.audioFix.ffmpegChain}';
      // This clip's sound fades ('' when both are off, so the
      // audio statement stays byte-identical for an unfaded
      // clip): the sound rises from silence over the fade in
      // and settles back over the fade out (ffmpeg's afade).
      // The fades measure in PLAYED time, so they land AFTER
      // the speed stages — after the plain atempo below, after
      // the pieces' concat for a curved clip — beside the
      // Voice Fix, and BEFORE the freeze pad: the fade out is
      // timed to complete at the played length (its start is
      // playedDuration − the fade), and the pad then appends
      // the hold's silence after it, so a frozen clip's sound
      // has already settled before its picture holds. The
      // lengths are the model's CLAMPED words
      // (Clip.effectiveFadeIn / effectiveFadeOut — never
      // longer than the played part), so the fade out's start
      // can never fall before the clip begins. Proven against
      // the real ffmpeg before it was written here: a 4 s
      // constant tone with 1 s fades at both ends measures
      // −37.9 dB over its first and last quarter-seconds
      // against −21.1 dB in its middle and at the unfaded
      // control's ends. The generated-silence branches below
      // take no fades at all: silence fading in or out is
      // still silence, so their statements stay untouched.
      final fadeIn = clip.effectiveFadeIn;
      final fadeOut = clip.effectiveFadeOut;
      final fadeAudio = StringBuffer();
      if (fadeIn > Duration.zero) {
        fadeAudio.write(',afade=t=in:st=0:d=${seconds(fadeIn)}');
      }
      if (fadeOut > Duration.zero) {
        // The fade out's start: where the moving part's last
        // fadeOut-length stretch begins.
        final fadeOutStart = clip.playedDuration - fadeOut;
        fadeAudio.write(
          ',afade=t=out:st=${seconds(fadeOutStart)}'
          ':d=${seconds(fadeOut)}',
        );
      }
      // When transitions are on, xfade also demands one shared
      // timebase on every segment: settb=AVTB at the very end of the
      // video chain normalises it. With plain cuts the chain is left
      // exactly as it has always been.
      final settb = fade != null ? ',settb=AVTB' : '';
      // This clip's effect chain ('' when it has none), applied
      // after the colour look — the filter step — in both paths.
      final effect = _effectChain(clip, size);
      // This clip's style zoom (wave 86 — '' unless the
      // build named one, and the guard above leaves at
      // most one clip standing when one is named):
      // appended right after the effect, the Slow Zoom's
      // own landing, so the movement applies to the
      // finished, graded picture.
      final zoomPart = zoom == null ? '' : _zoomChain(zoom, size);
      // The part of the video chain every path shares: fit into the
      // canvas without distortion (the leftover filled per the
      // project's Background choice), apply speed (the constant
      // setpts, or the curve composition when the clip is curved),
      // normalise so every clip has identical stream properties.
      final base = _fitChainStart(
        i,
        size,
        project.background,
        setpts,
        curveSegments: curveSegments,
        reversed: clip.reverseApplies,
        followCrop: followCrop,
      );
      if (blendLook) {
        // The intensity blend: the normalised picture splits in two
        // — the graded branch (preset or LUT, plus the Character
        // bundle) grades one branch, the
        // other stays the original — and blend mixes them at the
        // chosen strength. The fix stage sits BEFORE the split, so
        // both branches are the fixed picture: the blend doses the
        // GRADE, never the fix (a denoised "original" is the honest
        // original — the fix is not a look). The branch order is
        // load-bearing and was
        // verified against the real ffmpeg: blend's normal mode
        // lays its SECOND input under its first at (1 -
        // all_opacity), so the GRADED branch goes first and
        // all_opacity is the intensity itself (1 = fully graded, 0
        // = fully original, 0.5 = halfway). The hand adjustments
        // then apply AFTER the blend, in full, exactly as they
        // compose after the grade on the plain path; the clip's
        // effect and the timebase follow.
        filter.write(
          '$base$fixPart,split=2[org$i][grd$i];'
          '[grd$i]$gradedChain[prs$i];'
          '[prs$i][org$i]blend=all_mode=normal'
          ':all_opacity=${_volumeText(look.intensity)}'
          '${adjustChain != null ? ',$adjustChain' : ''}'
          '$effect$zoomPart$freezeVideo$settb[v$i];',
        );
      } else {
        // The plain path: the project's colour look appended to the
        // segment's video chain when the project has one — exactly
        // once per segment — then the clip's effect, then its
        // freeze hold. The fix stage rides between the fit and
        // the look: footage first, style second.
        final lookPart = lookChain != null ? ',$lookChain' : '';
        filter.write(
            '$base$fixPart$lookPart$effect$zoomPart$freezeVideo$settb[v$i];');
      }
      // Audio: real track normalised (and tempo-shifted with the
      // video), or generated silence of exactly the clip's trim length
      // when the source has no audio — tempo-shifted too, so a silent
      // clip still takes trim length / speed in the export. A curved
      // clip's audio mirrors its video piece by piece (split, trim,
      // per-piece tempo, concat — the video composition's twin,
      // verified with it), and a curved SILENT clip's silence is cut
      // straight to the curve's summed length (the model's
      // effectiveDuration), which is what the pieces would add to.
      // A frozen clip's audio ends where its moving part ends and
      // the hold is silence: $freezeAudio pads it (the curved
      // silent branch needs no pad — its atrim already spans the
      // hold, because effectiveDuration counts it). A faded clip's
      // real audio carries $fadeAudio at the same two landings
      // (after the speed stages, before the pad); the silence
      // branches take none — silence needs no fading.
      if (clip.hasAudio) {
        if (curveSegments != null) {
          // The normalised track, rebased and split once per piece.
          filter.write(
            '[$i:a]aresample=48000'
            ',aformat=sample_fmts=fltp:channel_layouts=stereo'
            ',asetpts=PTS-STARTPTS,asplit=${curveSegments.length}',
          );
          for (var k = 0; k < curveSegments.length; k++) {
            filter.write('[ca${i}_$k]');
          }
          filter.write(';');
          // Each piece: cut its window, rebase it, set its tempo.
          for (var k = 0; k < curveSegments.length; k++) {
            // This piece's window and speed.
            final piece = curveSegments[k];
            filter.write(
              '[ca${i}_$k]atrim=start=${seconds(piece.start)}'
              ':end=${seconds(piece.end)}'
              ',asetpts=PTS-STARTPTS,atempo=${_speedText(piece.factor)}'
              '[cap${i}_$k];',
            );
          }
          // The pieces rejoined in order as the clip's audio —
          // with its Voice Fix applied to the rejoined track, the
          // curve path's "after the speed stage" position.
          for (var k = 0; k < curveSegments.length; k++) {
            filter.write('[cap${i}_$k]');
          }
          filter.write(
            'concat=n=${curveSegments.length}:v=0:a=1'
            '$audioFix$fadeAudio$freezeAudio[a$i];',
          );
        } else {
          filter.write(
            '[$i:a]aresample=48000'
            ',aformat=sample_fmts=fltp:channel_layouts=stereo'
            '$areverse$atempo$audioFix$fadeAudio$freezeAudio[a$i];',
          );
        }
      } else {
        if (curveSegments != null) {
          // Silence of exactly the clip's exported length — the
          // curve's sum PLUS any freeze hold, because the atrim
          // reads effectiveDuration, which counts the hold. So
          // this branch needs no pad: the generated silence
          // spans the moving part and the hold in one statement.
          filter.write(
            'anullsrc=channel_layout=stereo:sample_rate=48000'
            ',atrim=0:${seconds(clip.effectiveDuration)}[a$i];',
          );
        } else {
          filter.write(
            'anullsrc=channel_layout=stereo:sample_rate=48000'
            ',atrim=0:${seconds(clip.trimLength)}'
            '$atempo$freezeAudio[a$i];',
          );
        }
      }
    }

    // Step 3: the join statements, collected and written after the
    // segments. Each statement is one filter chain link; they are
    // joined with ';' exactly the way the hand-written graph was.
    final joins = <String>[];
    if (fade == null) {
      // Plain cuts: interleave the prepared [v][a] pairs in timeline
      // order into one concat. With no overlay and no audio finishing
      // this writes [vout][aout] directly — the exact graph this
      // builder has always produced. With an overlay the video leaves
      // as [vjoined] so the overlay statements below can consume it;
      // with audio finishing the audio leaves as [aclip] so the
      // finisher below can consume it (the video is already final).
      final concat = StringBuffer();
      for (var i = 0; i < project.clips.length; i++) {
        concat.write('[v$i][a$i]');
      }
      concat.write('concat=n=${project.clips.length}:v=1:a=1');
      concat.write(hasOverlay ? '[vjoined]' : '[vout]');
      concat.write('[$joinedAudioLabel]');
      joins.add(concat.toString());
    } else {
      // Transitions: fold the segments together pairwise, left to
      // right. xfade's offset is the moment in the ACCUMULATED stream
      // where the blend starts: the accumulated length so far minus
      // one transition length. Each join then shrinks the running
      // total by that same length, so the finished video lasts
      // sum(clips) - (joins x fade).
      var videoLabel = 'v0';
      // The accumulated video length before the next join.
      var running = project.clips.first.effectiveDuration;
      for (var i = 1; i < project.clips.length; i++) {
        // The blend starts one transition length before the
        // accumulated stream would end.
        final offset = running - fade;
        // The last join names the finished video ([vout], or
        // [vjoined] when an overlay still has to consume it);
        // earlier joins get working labels.
        final outLabel = i == project.clips.length - 1
            ? (hasOverlay ? 'vjoined' : 'vout')
            : 'xv$i';
        joins.add(
          '[$videoLabel][v$i]xfade=transition=${project.transition.xfadeName}'
          ':duration=${seconds(fade)}:offset=${seconds(offset)}[$outLabel]',
        );
        videoLabel = outLabel;
        // The accumulated stream grows by this clip, minus the blend.
        running = running + project.clips[i].effectiveDuration - fade;
      }
      // Audio mirrors the video: acrossfade pairwise in the same
      // order with the same length, so sound and picture blend over
      // the same spans and stay in sync.
      var audioLabel = 'a0';
      for (var i = 1; i < project.clips.length; i++) {
        // The last acrossfade names the finished audio ([aout], or
        // [aclip] when the audio finisher still has to consume it);
        // earlier joins get working labels.
        final outLabel =
            i == project.clips.length - 1 ? joinedAudioLabel : 'xa$i';
        joins.add(
          '[$audioLabel][a$i]acrossfade=d=${seconds(fade)}[$outLabel]',
        );
        audioLabel = outLabel;
      }
    }

    // Step 4: the overlays, on the joined video, when the project
    // has a title, a sticker, a logo, a picture-in-picture
    // overlay, captions and/or placed animated stickers. Their
    // input indexes are the ones right after the clips, in the
    // order the inputs were added in step 1 (title first, sticker
    // second, logo after the music, the overlay next, the caption
    // PNGs, the placed sounds' files, the animated stickers'
    // files, the title card's PNG, and the fact card's strip
    // last), and the
    // statements chain: the first consumes
    // [vjoined], each later one consumes the previous overlay's
    // output, and the last one names the final [vout]. The title
    // contributes its step(s) from _titleOverlaySteps — one for a
    // plain/Rise/Fade title, one per prefix for a Typewriter
    // title, one per baked frame for a motion track — and the
    // sticker its step(s) from _stickerOverlaySteps (one plain
    // step, or one per baked frame). With exactly one plain
    // overlay this writes exactly the statement this builder has
    // always written.
    if (hasOverlay) {
      // The overlay steps to lay down, in order: each takes the
      // input label and the output label and returns its statement.
      final steps = <String Function(String inLabel, String outLabel)>[
        // The title's step(s), starting at the first input after
        // the clips.
        if (title != null)
          ..._titleOverlaySteps(
            firstIndex: project.clips.length,
            title: title,
          ),
        // The title card's step (wave 86), right after the
        // title's: the card holds the opening seconds (its
        // own enable window), and a Showcase moment title
        // is delayed until the card leaves, so the two
        // never fight over the frame. Its input is the
        // LAST one (see step 1). The captions still draw
        // over it — the words being said never hide.
        if (titleCard != null)
          ..._titleCardSteps(
            firstIndex: titleCardIndex,
            card: titleCard,
          ),
        // The sticker's step(s), starting at the input after the
        // title's input(s): one plain step, or one per baked frame
        // when the sticker carries a motion track.
        if (sticker != null)
          ..._stickerOverlaySteps(
            firstIndex: project.clips.length + titleInputCount,
            sticker: sticker,
          ),
        // The logo's step: the brand mark sits on top of the
        // title and the sticker, the way a watermark does.
        // Its input is the one after the music (see step 1).
        if (logo != null)
          ..._logoOverlaySteps(
            firstIndex: logoIndex,
            logo: logo,
            size: size,
          ),
        // The picture-in-picture overlay's step, after even the
        // logo: it is a piece of the picture's content, not a
        // mark on it, and it sits on top of everything but the
        // captions. Its input is the one before the caption
        // PNGs (see step 1).
        if (overlay != null)
          ..._mediaOverlaySteps(
            firstIndex: overlayIndex,
            overlay: overlay,
            size: size,
            totalDuration: project.totalDuration,
          ),
        // The placed animated stickers' steps (wave 78),
        // after the picture-in-picture overlay and before
        // the captions: a sticker is a piece of the
        // picture's decoration, laid over the content like
        // the overlay is, and the captions still draw over
        // IT (the words being said never hide). One step
        // per sticker, in the placements' sorted order (a
        // later placement draws over an earlier one). Their
        // inputs are the last ones (see step 1).
        if (effectiveAnimatedStickers.isNotEmpty)
          ..._animatedStickerSteps(
            firstIndex: animatedStickerIndex,
            stickers: effectiveAnimatedStickers,
            size: size,
            totalDuration: project.totalDuration,
          ),
        // The fact card's step (wave 88), after the
        // animated stickers and before the captions:
        // the card is a band of facts about the video,
        // laid over the picture in the lower-middle of
        // the frame — placed clear of the caption band
        // by the render (see FactCardOverlay), and the
        // captions still draw over everything, the
        // standing rule (the words being said never
        // hide). Its input is the LAST one (see step 1).
        if (factCard != null)
          ..._factCardSteps(
            firstIndex: factCardIndex,
            card: factCard,
          ),
        // The captions' steps, LAST of all: a caption is the
        // words being said and must never hide behind the
        // picture, so each line draws over everything beneath
        // it, one step per line in the settings' sorted order
        // (a later line draws over an earlier overlapping one).
        // Their inputs are the last ones (see step 1).
        //
        // A caption strip (wave 83) stands here instead as
        // ONE step reading its single input: the words are
        // already timed inside the file, so there is nothing
        // per-line left to chain — the step is the chain's
        // last either way, over everything beneath it.
        if (captionStrip != null)
          ..._captionStripSteps(
            firstIndex: captionIndex,
            strip: captionStrip,
          )
        else if (effectiveCaptions.isNotEmpty)
          ..._captionOverlaySteps(
            firstIndex: captionIndex,
            captions: effectiveCaptions,
          ),
      ];
      // The label the next step reads; the first reads [vjoined].
      var inLabel = 'vjoined';
      for (var k = 0; k < steps.length; k++) {
        // The last step produces the final video; any earlier one
        // hands its picture to the next under a working label.
        final outLabel = k == steps.length - 1 ? 'vout' : 'vov$k';
        joins.add(steps[k](inLabel, outLabel));
        // The next step consumes this one's output.
        inLabel = outLabel;
      }
    }

    // Step 5: the audio finishing, on the joined audio, when the
    // project has music, is muted, or carries placed sounds. The
    // join above named its audio [aclip] for exactly this; the
    // finisher turns it into [aout].
    if (finishAudio) {
      joins.addAll(_audioFinishStatements(
        project: project,
        musicIndex: musicIndex,
        totalEffective: totalEffective,
        sounds: effectiveSounds,
        soundIndices: [
          for (var i = 0; i < effectiveSounds.length; i++) soundIndex + i,
        ],
      ));
    }

    // Write the join statements after the segment chains.
    filter.write(joins.join(';'));

    // Step 5b: the loudness even-out, when the project asks for
    // it — one statement on the finished [aout], whichever path
    // produced it (plain join, audio finisher, transitions).
    // loudnorm aims the whole soundtrack at -14 LUFS integrated
    // with a -1.5 dB true-peak ceiling (the social platforms'
    // level), and its output is resampled back to 48 kHz —
    // loudnorm otherwise hands back its 192 kHz working rate.
    // VERIFIED against the real ffmpeg before it was written
    // here: sources at -55.8 and -22.8 LUFS both came out within
    // 0.1 LU of the -14 target. Off, no statement is added and
    // the output maps [aout] exactly as it always has.
    final audioOutLabel = project.evenOutLoudness ? 'afinal' : 'aout';
    if (project.evenOutLoudness) {
      filter.write(
        ';[aout]loudnorm=I=-14:TP=-1.5:LRA=11,aresample=48000[afinal]',
      );
    }

    args
      ..addAll(['-filter_complex', filter.toString()])
      ..addAll(['-map', '[vout]', '-map', '[$audioOutLabel]']);

    // Step 6: encoding settings. 1080p gets a lower CRF (better picture)
    // than 720p; both use a fast preset so phone exports do not crawl.
    // A draft overrides the preset with the encoder's fastest —
    // speed is the draft's whole point; the CRF still follows the
    // quality choice, so a draft pixel is graded like a final one.
    final crf = project.quality == ExportQuality.p1080 ? '18' : '20';
    args
      ..addAll([
        '-c:v', 'libx264',
        '-preset', presetOverride ?? 'veryfast',
        '-crf', crf,
      ])
      ..addAll(['-c:a', 'aac', '-b:a', '160k'])
      ..addAll(['-movflags', '+faststart'])
      ..add(outputPath);

    return args;
  }

  // Builds the MEASURE command for the Export panel's sound check:
  // the project's REAL export graph — every clip's Voice Fix, the
  // music, the ducking, the even-out stage when it is on — rendered
  // to a WAV file holding only the finished audio, which the sound
  // analyser then reads (loudness, true peak, quietest level). The
  // numbers therefore describe the video the user is about to
  // export, not a simplified mix.
  //
  // The command is DERIVED from build()'s own argument list rather
  // than built a second time, so the measured graph can never
  // drift from the exported one: same inputs, the same
  // -filter_complex with ONE statement appended — [vout] sunk into
  // ffmpeg's nullsink (ffmpeg refuses a filter output nothing
  // consumes, and the picture itself is not needed here; it is
  // filtered and thrown away, never encoded) — and only the audio
  // label mapped out, encoded as uncompressed PCM WAV so the
  // analyser hears exactly what the graph produced, with no codec
  // of its own in between.
  //
  // Throws whatever build() throws (no clips / every clip
  // ignored) — the panel shows those words plainly.
  List<String> buildAudioMeasure({
    required Project project,
    required String outputPath,
    TitleOverlay? title,
    StickerOverlay? sticker,
    LogoOverlay? logo,
    MediaOverlay? overlay,
    List<CaptionOverlay>? captions,
    ({int width, int height})? canvasSizeOverride,
  }) {
    // The full export command for this project (its output path
    // is discarded below — only its inputs and graph are kept).
    // The logo rides along so the measured graph is the exported
    // one, inputs and all (its picture is sunk like the rest).
    // The picture-in-picture overlay rides along for the same
    // reason, and the captions too — every input the export
    // reads rides, so the measured graph is the exported one.
    // The canvas override rides along too: when an
    // export preset is selected, the check must measure the
    // PRESET-APPLIED export — it goes through this same build()
    // call the export itself uses, never a second path. Null
    // (no preset) leaves every argument exactly as before.
    final full = build(
      project: project,
      outputPath: outputPath,
      title: title,
      sticker: sticker,
      logo: logo,
      overlay: overlay,
      captions: captions,
      canvasSizeOverride: canvasSizeOverride,
    );
    // Where the filter graph starts: everything before it is the
    // inputs (the '-y' included), kept exactly as build() wrote
    // them.
    final graphIndex = full.indexOf('-filter_complex');
    // The graph itself, plus the nullsink statement that consumes
    // the finished picture.
    final graph = '${full[graphIndex + 1]};[vout]nullsink';
    // The audio stream's map label: the LAST -map in the export
    // command (the first maps the video) — '[aout]', or '[afinal]'
    // when the even-out stage renames the finished audio.
    final audioLabel = full[full.lastIndexOf('-map') + 1];
    return [
      // The inputs, exactly as the export reads them.
      ...full.sublist(0, graphIndex),
      // The export's own graph, with the picture sunk.
      '-filter_complex', graph,
      // Only the finished audio leaves the command...
      '-map', audioLabel,
      // ...as uncompressed WAV: the analyser's ground truth.
      '-c:a', 'pcm_s16le',
      outputPath,
    ];
  }

  // Builds the DRAFT command: the project's real export — same
  // clips, same graph, same title and sticker — rendered at HALF
  // the canvas size (draftSizeOf) with the encoder's fastest
  // preset. A draft is for checking and sharing quickly, not for
  // posting: half the pixels at the fastest preset renders in a
  // fraction of the final export's time. It is build() itself
  // with the two draft overrides, so a draft can never drift
  // from the final export's composition — only its size and
  // speed differ. The caller draws the title/sticker PNGs at the
  // DRAFT width (draftSizeOf(project.canvasSize()).width), the
  // same rule the final export follows at its own width.
  //
  // Throws whatever build() throws (no clips / every clip
  // ignored) — the panel shows those words plainly.
  List<String> buildDraft({
    required Project project,
    required String outputPath,
    TitleOverlay? title,
    StickerOverlay? sticker,
    LogoOverlay? logo,
    MediaOverlay? overlay,
    List<CaptionOverlay>? captions,
    List<AnimatedStickerOverlay> animatedStickers = const [],
    ({int width, int height})? canvasSizeOverride,
  }) {
    return build(
      project: project,
      outputPath: outputPath,
      title: title,
      sticker: sticker,
      // The logo, scaled by build() against the DRAFT's canvas
      // (its size is a share of the frame, so a draft's logo is
      // the same share of the smaller frame).
      logo: logo,
      // The picture-in-picture overlay rides the draft too,
      // scaled the same way (its size is a frame share).
      overlay: overlay,
      // The captions ride the draft too — a draft is for
      // checking, and the captions are part of what is checked.
      // The caller draws their PNGs at the DRAFT width, the
      // title's rule.
      captions: captions,
      // The placed animated stickers ride the draft too —
      // they are part of the picture being checked, and
      // their sizes are frame shares, so build() draws them
      // at the same share of the smaller frame.
      animatedStickers: animatedStickers,
      // Half the canvas, each side rounded to even: the
      // OVERRIDE canvas when one rides in (an export preset's
      // frame — the draft halves the frame the final export
      // would use), otherwise the project's own canvas, exactly
      // as before.
      canvasSizeOverride:
          draftSizeOf(canvasSizeOverride ?? project.canvasSize()),
      // The fastest preset libx264 offers.
      presetOverride: 'ultrafast',
    );
  }

  // Builds the GIF command: the whole project as an animated GIF
  // — [gifWidth] pixels wide (the height follows the project's
  // aspect, kept even), [gifFps] frames a second, and a palette
  // generated from the video itself (palettegen/paletteuse), which
  // is what keeps a GIF's colours honest instead of dithered mush.
  //
  // Like the measure command, this is DERIVED from build()'s own
  // argument list, so the GIF shows exactly the video the export
  // would produce — title, sticker, transitions and all: same
  // inputs, the same -filter_complex with the GIF stage appended
  // (the finished [vout] is re-timed, scaled and palettised; the
  // finished audio is sunk into anullsink — a GIF has no sound,
  // and ffmpeg refuses a filter output nothing consumes), and
  // only the GIF stream mapped out. An output-side -t caps the
  // GIF at [gifMaxDuration]: a longer project contributes only
  // its first 20 seconds, the limit the Export panel prints.
  //
  // Throws whatever build() throws (no clips / every clip
  // ignored) — the panel shows those words plainly.
  List<String> buildGif({
    required Project project,
    required String outputPath,
    TitleOverlay? title,
    StickerOverlay? sticker,
    LogoOverlay? logo,
    MediaOverlay? overlay,
    List<CaptionOverlay>? captions,
    List<AnimatedStickerOverlay> animatedStickers = const [],
    ({int width, int height})? canvasSizeOverride,
  }) {
    // The full export command for this project (its output path
    // and encoding tail are discarded below — only its inputs
    // and graph are kept). The canvas override rides into that
    // build() call when an export preset supplies one, so the
    // GIF is made from the preset-applied export, like every
    // other render; null leaves every argument as before.
    final full = build(
      project: project,
      outputPath: outputPath,
      title: title,
      sticker: sticker,
      logo: logo,
      // The picture-in-picture overlay rides along — it is part
      // of the picture the GIF is made from.
      overlay: overlay,
      // The captions ride along for the same reason: they are
      // part of the picture too.
      captions: captions,
      // The placed animated stickers ride along for the same
      // reason — and a GIF is exactly where an animated
      // sticker belongs.
      animatedStickers: animatedStickers,
      canvasSizeOverride: canvasSizeOverride,
    );
    // Where the filter graph starts: everything before it is the
    // inputs (the '-y' included), kept exactly as build() wrote
    // them.
    final graphIndex = full.indexOf('-filter_complex');
    // The audio stream's label in the export graph: the LAST -map
    // of the export command (the first maps the video) — '[aout]',
    // or '[afinal]' when the even-out stage renames the audio.
    final audioLabel = full[full.lastIndexOf('-map') + 1];
    // The export's graph, plus the GIF stage on its picture and
    // the sink on its sound (see the note above).
    final graph = '${full[graphIndex + 1]}'
        ';[vout]fps=$gifFps,scale=$gifWidth:-2:flags=lanczos'
        ',split=2[gifva][gifvb]'
        ';[gifva]palettegen=stats_mode=diff[gifpal]'
        ';[gifvb][gifpal]paletteuse=dither=bayer:bayer_scale=5[gifout]'
        ';${audioLabel}anullsink';
    return [
      // The inputs, exactly as the export reads them.
      ...full.sublist(0, graphIndex),
      // The export's own graph, finished as a GIF.
      '-filter_complex', graph,
      // Only the GIF stream leaves the command (a GIF has no
      // audio stream to map)...
      '-map', '[gifout]',
      // ...and only the first [gifMaxDuration] of it is written:
      // the printed GIF length cap, enforced on the output side
      // so it holds whatever the graph produced.
      '-t', seconds(gifMaxDuration),
      outputPath,
    ];
  }

  // Builds the AUDIO-ONLY command ("Save audio only"): the
  // project's finished soundtrack — the clips' sound with every
  // Voice Fix, the background music, the ducking, the volume
  // envelope and the loudness even-out exactly as configured —
  // written as an AAC file (.m4a) with NO video stream at all.
  //
  // Derived from build()'s own argument list exactly the way the
  // measure command is (see buildAudioMeasure), so the saved
  // audio can never drift from the exported video's sound: same
  // inputs, the same -filter_complex with the picture sunk into
  // nullsink, and only the audio label mapped out. Two things
  // differ from the measure command: the audio is encoded as AAC
  // at the export's own bitrate (the measure's WAV is an
  // analyser's ground truth; this file is for LISTENING to), and
  // no title/sticker inputs ride along — their PNGs could only
  // feed the sunk picture.
  //
  // Throws whatever build() throws (no clips / every clip
  // ignored) — the panel shows those words plainly.
  List<String> buildAudioOnly({
    required Project project,
    required String outputPath,
    ({int width, int height})? canvasSizeOverride,
  }) {
    // The full export command for this project (its output path
    // and encoding tail are discarded below — only its inputs
    // and graph are kept). The canvas override rides into that
    // build() call when an export preset supplies one — the
    // picture is sunk either way, so the saved SOUND is the
    // same, but the command stays the preset-applied export's
    // own, never a variant of it. Null leaves it as before.
    final full = build(
      project: project,
      outputPath: outputPath,
      canvasSizeOverride: canvasSizeOverride,
    );
    // Where the filter graph starts: everything before it is the
    // inputs (the '-y' included), kept exactly as build() wrote
    // them.
    final graphIndex = full.indexOf('-filter_complex');
    // The audio stream's label in the export graph: the LAST -map
    // of the export command (the first maps the video) — '[aout]',
    // or '[afinal]' when the even-out stage renames the audio.
    final audioLabel = full[full.lastIndexOf('-map') + 1];
    // The export's graph, with the picture sunk (the measure
    // command's proven shape — see buildAudioMeasure).
    final graph = '${full[graphIndex + 1]};[vout]nullsink';
    return [
      // The inputs, exactly as the export reads them.
      ...full.sublist(0, graphIndex),
      // The export's own graph, with the picture sunk.
      '-filter_complex', graph,
      // Only the finished audio leaves the command...
      '-map', audioLabel,
      // ...as AAC at the export's own bitrate, in an .m4a file.
      '-c:a', 'aac', '-b:a', '160k',
      outputPath,
    ];
  }

  // Builds the SINGLE-CLIP command ("Export this clip"): [clip]
  // alone, rendered as its own finished video — its trim, its
  // speed or speed curve, its effect and its Voice Fix, under the
  // project's project-wide colour look, on the project's canvas
  // with the project's Background fill, at the project's quality.
  //
  // Title, sticker and music are PROJECT furniture, not the
  // clip's, so they are left out (the Trim panel's small print
  // says so where the button lives): the solo project below swaps
  // them for their empty defaults. Transitions go too — one clip
  // has no joins to blend. Everything else (the filter look, the
  // canvas, the background, the quality, the loudness even-out)
  // carries over untouched, because it is build() itself that
  // renders the solo project.
  //
  // An IGNORED [clip] still exports: the tap on "Export this
  // clip" is the user's explicit word for this one piece, so the
  // solo copy clears the flag the whole-project export honours.
  //
  // Throws whatever build() throws — for a solo project that can
  // only be a clip list build() refuses, which a single real clip
  // never is.
  List<String> buildSingleClip({
    required Project project,
    required Clip clip,
    required String outputPath,
  }) {
    // The solo project: this one clip under the project's own
    // settings, minus the project furniture named above.
    final solo = project.copyWith(
      // The one clip, its ignore flag cleared (see above).
      clips: [clip.copyWith(ignored: false)],
      // No joins exist in a one-clip video.
      transition: TransitionKind.none,
      // No title over a single clip.
      title: const TitleSettings(),
      // No music under it, and the clips' sound unmuted.
      audio: const AudioSettings(),
      // No sticker over it either.
      sticker: const StickerSettings(),
      // No logo over it: the logo is project furniture too (the
      // Trim panel's small print names title, sticker and music;
      // the logo stays behind with them).
      logo: const LogoSettings(),
      // No picture-in-picture overlay over it either: it is
      // project furniture like the logo (and the builder is
      // simply never handed one for a solo clip).
      overlay: const OverlaySettings(),
      // No captions over it either: they are project furniture
      // like the title (and, being drawn at export time, the
      // builder is simply never handed any for a solo clip —
      // this clear keeps the solo project's own record honest).
      captions: const CaptionSettings(),
    );
    // The ordinary export of that solo project IS the clip export.
    return build(project: solo, outputPath: outputPath);
  }
}
