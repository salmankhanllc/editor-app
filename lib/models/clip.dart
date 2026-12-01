// clip.dart — the model for ONE video clip on the timeline.
//
// A clip is a trimmed window into a source video file: the file itself is
// never changed, we only remember which part of it (trimStart..trimEnd)
// belongs in the final video, and at what speed it plays. All editing
// operations (trim, split, delete, speed) just create new Clip values —
// clips are immutable so the undo history in EditorState can safely keep
// old copies.

import 'audio_fix.dart';
import 'clip_effect.dart';
import 'facecam_box.dart';

// A named speed CURVE for one clip: instead of one constant speed,
// the clip's used window plays as a short list of pieces, each at
// its own constant speed — VN's preset-curve idea (VN-TEARDOWN.md
// V6), realised the honest way this engine can: piecewise-constant
// pieces (the command builder splits the segment at the piece
// boundaries and applies per-piece setpts/atempo), NOT a smooth
// ramp. Each curve is defined by its pieces as (end fraction of
// the trim window, speed) pairs — fractions of the USED window, so
// a curve stretches or shrinks with the trim, the way VN's curves
// stretch over a clip.
enum SpeedCurve {
  // No curve — the clip plays at its one constant speed.
  none('None', []),

  // Whip-fast / slow / whip-fast / slow quarters: the beat-montage
  // alternation (never a plain speed for long).
  montage('Montage', [(0.25, 2.0), (0.5, 0.5), (0.75, 2.0), (1.0, 0.5)]),

  // Fast in, a slow-motion middle, fast out — the hero moment
  // held in the centre. Its pieces happen to sum to the window's
  // own length, so the clip keeps its place on the timeline.
  heroTime('Hero Time', [(1 / 3, 2.0), (2 / 3, 0.5), (1.0, 2.0)]),

  // Fast, then a long slow centre (the "time stops" beat), then
  // fast out — Hero Time with a wider, deeper middle.
  bulletTime('Bullet Time', [(0.3, 2.0), (0.7, 0.5), (1.0, 2.0)]),

  // Short alternating fast / normal fifths — skipping through the
  // footage in jumps, never slowing below normal.
  jumpCut('Jump Cut', [
    (0.2, 2.0),
    (0.4, 1.0),
    (0.6, 2.0),
    (0.8, 1.0),
    (1.0, 2.0),
  ]),

  // Starts fast and settles to normal: 2x, 1.5x, 1x thirds.
  fastIn('Fast In', [(1 / 3, 2.0), (2 / 3, 1.5), (1.0, 1.0)]),

  // Starts normal and leaves fast: 1x, 1.5x, 2x thirds — Fast In
  // mirrored.
  fastOut('Fast Out', [(1 / 3, 1.0), (2 / 3, 1.5), (1.0, 2.0)]);

  // Enums with fields need a const constructor.
  const SpeedCurve(this.label, this.pieces);

  // The name shown on the curve's chip in the Speed panel.
  final String label;

  // The curve's pieces as (end fraction of the trim window,
  // speed) pairs, in order; the last pair's fraction is always
  // 1.0. Empty for [none] (no curve — the constant speed rules).
  final List<(double, double)> pieces;
}

// One trimmed piece of a source video.
class Clip {
  // The speeds the Speed tool offers, slowest to fastest. 1.0 is normal
  // speed. All four sit inside ffmpeg atempo's 0.5–2.0 range, so the
  // export needs exactly one atempo for any of them.
  static const List<double> allowedSpeeds = [0.5, 1.0, 1.5, 2.0];

  // The longest used window that may play backwards: ffmpeg's
  // reverse filter holds every frame of the window in memory
  // (and areverse every sample), so past this an export could
  // exhaust a phone's memory. Thirty seconds of used window is
  // the cap the Trim panel prints and EditorState enforces.
  static const Duration maxReversedLength = Duration(seconds: 30);

  // The freeze lengths the Trim panel offers for a clip's
  // ending, shortest first: no freeze, then holds of 1, 2, 3
  // and 5 seconds. EditorState.setClipFreeze accepts only
  // these, so a stored freeze is always one the panel's chips
  // can show selected (the allowedSpeeds habit).
  static const List<Duration> freezeChoices = [
    Duration.zero,
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 3),
    Duration(seconds: 5),
  ];

  // The sound-fade lengths the Audio panel offers for a
  // clip's own sound, shortest first: no fade, then fades of
  // half a second, 1 second and 2 seconds. The same list
  // serves the fade in and the fade out.
  // EditorState.setClipFadeIn / setClipFadeOut accept only
  // these, so a stored fade is always one the panel's chips
  // can show selected (the freezeChoices habit).
  static const List<Duration> fadeChoices = [
    Duration.zero,
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
  ];
  // Unique id so the UI and the state can find this clip even after
  // reordering. Given by the caller (EditorState generates it).
  final String id;

  // Full path of the source video file on the device.
  final String sourcePath;

  // Short display name shown on the timeline (usually the file name).
  final String fileName;

  // Total length of the source file (from the media probe).
  final Duration sourceDuration;

  // Where the used part starts inside the source file.
  final Duration trimStart;

  // Where the used part ends inside the source file.
  final Duration trimEnd;

  // Pixel size of the source video (0 when unknown). Needed for the
  // "original" canvas preset, which follows the first clip's size.
  final int sourceWidth;
  final int sourceHeight;

  // True when the source file has an audio track. The export engine needs
  // this: clips without audio get a silent track so all clips can be
  // joined with one simple concat.
  final bool hasAudio;

  // Playback speed of the used part (1.0 = normal). At 2.0 the clip
  // takes half the time in the export; at 0.5 it takes twice as long.
  // Only values from [allowedSpeeds] are ever stored (EditorState
  // enforces that).
  final double speed;

  // The named speed curve laid over the used part (none = play at
  // the one constant [speed]). While a curve is chosen it REPLACES
  // the constant speed everywhere — duration, export, split
  // maths — and the Speed panel greys the constant-speed choices
  // out; the stored [speed] stays parked, untouched, so clearing
  // the curve (choosing None) returns to exactly the speed the
  // user had. EditorState keeps the two mutually exclusive in
  // that sense: picking a plain speed clears the curve in the
  // same undo step.
  final SpeedCurve speedCurve;

  // The one visual effect applied to THIS clip in the export (none
  // for most clips). Per-clip, unlike the project's filter look:
  // the Effects tool sets it on the selected clip only, and the
  // command builder applies its chain right after the filter step
  // of this clip's segment.
  final ClipEffect effect;

  // How STRONGLY [effect] is applied, as a percentage (0–100,
  // 100 = the effect exactly as it has always rendered). Only
  // the doseable effects read it (Vignette, Soft Blur, Extra
  // Sharp, Slow Zoom — see ClipEffect.isDoseable): each one's
  // own parameter scales linearly with the dose, and a dose of
  // 0 leaves the clip un-effected. Mirror and Negative are
  // on/off effects and ignore the dose entirely. Per-clip,
  // like the effect itself: the Effects panel sets it on the
  // selected clip only.
  final int effectAmount;

  // The Voice Fix applied to THIS clip's own sound in the export
  // (all stages off for most clips): a noise gate, a compressor, a
  // 3-band EQ and a limiter, described by models/audio_fix.dart.
  // Per-clip, like the effect: the Audio panel sets it on the
  // selected clip only, and the command builder runs its chain
  // inside the clip's own audio segment, right after the speed
  // stage — before the join, so the project's ducking keys off the
  // fixed sound.
  final AudioFix audioFix;

  // True when this clip is IGNORED: it stays on the timeline (the
  // user can see it, re-trim it and restore it) but it is NOT part
  // of the export and counts for nothing in the project's total
  // length — a third state beside kept and deleted (Descript's
  // struck-through clip). Cut Silences puts the silent pieces it
  // cuts into this state instead of deleting them, so a cut is
  // always recoverable by restoring the piece. The Trim panel
  // holds the toggle; the command builder leaves ignored clips
  // out of the composition entirely.
  final bool ignored;

  // True when this clip plays BACKWARDS in the export: the used
  // window's picture and sound run in reverse (the command
  // builder puts ffmpeg's reverse / areverse on the trimmed
  // window, and the clip's plain speed then applies to the
  // reversed piece as a whole — the order verified against the
  // real ffmpeg). Reversing changes neither the window nor the
  // length: the clip takes exactly the timeline room it always
  // took; only the content runs the other way. The Trim panel
  // holds the switch (Play backwards).
  //
  // Two standing rules keep every stored clip inside what the
  // export honestly honours, both enforced where the flag is
  // set (EditorState.setClipReversed / setSpeedCurve / setTrim):
  //   * LENGTH CAP — reverse holds the whole window in memory,
  //     so the flag may only stand on a used window up to
  //     [maxReversedLength] long ([reverseApplies] is the
  //     model's own word for when the export reverses).
  //   * NO SPEED CURVE — a curve's pieces are laid over the
  //     window in SOURCE order (see [speedSegments]); over a
  //     reversed window the same pieces would land in playback
  //     order instead, a different curve than the one the
  //     model names. So the two are mutually exclusive, the
  //     setSpeed habit: turning one on retires the other in
  //     the same undo step. A plain constant speed is fine.
  final bool reversed;

  // How long this clip's last played picture HOLDS at its
  // end — the freeze-frame ending: the moving part plays as
  // it always has, then its final frame stands still for
  // this long while the sound stops (the command builder
  // pads the clip's audio with silence for exactly the
  // hold). Zero (the default) = no freeze: the clip renders
  // exactly as it always has. The Trim panel's chips hold
  // the choice (one of [freezeChoices]).
  //
  // The hold is added AFTER speed: [effectiveDuration] is
  // the played length (the window divided by the speed, or
  // the curve's sum) PLUS this — a 2x clip's window plays
  // fast, then the freeze holds for its full chosen
  // seconds, never halved by the speed. And the held
  // picture is the last PLAYED frame: with Play backwards
  // on, that is the window's FIRST source frame. The
  // command builder appends the hold at the very end of
  // the clip's segment chain — after the backwards stage —
  // so that reading falls out of the chain order and
  // needs no special case here.
  final Duration freezeDuration;

  // How long this clip's own sound takes to rise from
  // silence at its start (the fade in) and to settle back
  // to silence at its end (the fade out) — so the clip
  // joins its neighbours smoothly instead of its sound
  // jumping in and out. Zero (the default) = no fade: the
  // clip's sound renders exactly as it always has. The
  // Audio panel's Sound Fades chips hold the choices (one
  // of [fadeChoices] each).
  //
  // The fades measure in PLAYED time: the command builder
  // applies them after the speed stages, over the moving
  // part ([playedDuration]) — a fade out completes BEFORE
  // any freeze hold begins (the hold is silence already,
  // so there is nothing to fade in it). A stored fade
  // longer than the clip's played length — a long fade on
  // a short clip, or a trim since that shrank the clip —
  // CLAMPS to the played length when read: [effectiveFadeIn]
  // and [effectiveFadeOut] are the clamped words, and they
  // are the only fade values the command builder ever
  // reads, so no stored state can make a fade start before
  // the clip does.
  final Duration fadeInDuration;
  final Duration fadeOutDuration;

  // Where this clip's facecam sits in its frame, for the
  // Clipper Layout bake (wave 67, models/facecam_box.dart):
  // the rectangle the Layout sheet shows over the frame and
  // the bake crops as the tall video's top region. It is a
  // SETTING, not an edit: moving it changes no file and no
  // duration — it only steers the next Layout bake — and it
  // rides through a bake untouched (the baked file's own
  // facecam IS this box's crop, full-frame at the top, so a
  // re-bake of a baked clip is refused by the bake's
  // already-tall rule, never silently double-applied).
  final FacecamBox facecamBox;

  const Clip({
    required this.id,
    required this.sourcePath,
    required this.fileName,
    required this.sourceDuration,
    required this.trimStart,
    required this.trimEnd,
    this.sourceWidth = 0,
    this.sourceHeight = 0,
    this.hasAudio = true,
    this.speed = 1.0,
    this.speedCurve = SpeedCurve.none,
    this.effect = ClipEffect.none,
    this.effectAmount = 100,
    this.audioFix = const AudioFix(),
    this.ignored = false,
    this.reversed = false,
    this.freezeDuration = Duration.zero,
    this.fadeInDuration = Duration.zero,
    this.fadeOutDuration = Duration.zero,
    this.facecamBox = FacecamBox.defaultBox,
  });

  // The length of the used window measured in SOURCE time: how much of
  // the file the export reads, before speed is applied. The command
  // builder windows its inputs with this.
  Duration get trimLength => trimEnd - trimStart;

  // True when this clip's export actually runs backwards: the
  // flag is on, no speed curve stands (the two are mutually
  // exclusive — see [reversed]), and the used window is within
  // the length cap. The command builder reads THIS, never the
  // bare flag, so no stored state — a save written any way at
  // all — can make an export buffer an over-long window or
  // reverse a curved clip's pieces into the wrong order.
  bool get reverseApplies =>
      reversed &&
      speedCurve == SpeedCurve.none &&
      trimLength <= maxReversedLength;

  // The speed curve laid out over the used window: one entry per
  // piece, as (start, end, speed) with start/end measured from the
  // window's start in SOURCE time — the exact pieces the command
  // builder cuts the segment into. Null when no curve is chosen
  // (the constant [speed] then rules, and every chain stays what
  // it has always been). The last piece always ends exactly at
  // the window's end, whatever the fractions' float dust says.
  List<({Duration start, Duration end, double factor})>? get speedSegments {
    // The chosen curve's piece table (empty for no curve).
    final pieces = speedCurve.pieces;
    if (pieces.isEmpty) return null;
    // The window's length in microseconds — the fractions' base.
    final totalUs = trimLength.inMicroseconds;
    // The pieces, in order, each starting where the last ended.
    final segments = <({Duration start, Duration end, double factor})>[];
    var startUs = 0;
    for (var k = 0; k < pieces.length; k++) {
      // This piece's end: its fraction of the window — or, for
      // the last piece, the window's end itself, exactly.
      final endUs = k == pieces.length - 1
          ? totalUs
          : (totalUs * pieces[k].$1).round();
      segments.add((
        start: Duration(microseconds: startUs),
        end: Duration(microseconds: endUs),
        factor: pieces[k].$2,
      ));
      startUs = endUs;
    }
    return segments;
  }

  // The length of this clip's MOVING part in the exported
  // video: with no curve it is the trim length divided by the
  // speed (2x halves it, 0.5x doubles it); with a curve it is
  // the SUM of the pieces' lengths, each divided by its own
  // speed. The freeze hold is NOT in here — this is the span
  // that actually moves, so the readers that live inside the
  // moving window (the preview player's bar, the split point,
  // the Slow Zoom's span in the command builder) read THIS,
  // and say why at the call site. Everything that speaks of
  // the finished video reads [effectiveDuration] instead.
  // The maths lives HERE, in this one getter, so no caller
  // ever divides by a speed itself.
  Duration get playedDuration {
    // The curve's pieces, when a curve is chosen.
    final segments = speedSegments;
    if (segments == null) {
      return Duration(microseconds: (trimLength.inMicroseconds / speed).round());
    }
    // Sum the pieces' exported lengths (microseconds as a double,
    // rounded once at the end so the pieces never drift apart).
    var outUs = 0.0;
    for (final segment in segments) {
      outUs += (segment.end - segment.start).inMicroseconds / segment.factor;
    }
    return Duration(microseconds: outUs.round());
  }

  // The length this clip takes in the EXPORTED video — the
  // one used duration every screen and total must agree on
  // (timeline card, project total, the status line, the
  // export's joins): the moving part PLUS the freeze hold
  // at its end. The moving part's maths lives in
  // [playedDuration]; this getter only adds the hold, so
  // the freeze is counted in exactly ONE place and every
  // downstream total follows from it.
  Duration get effectiveDuration => playedDuration + freezeDuration;

  // The fade in as the export applies it: the stored
  // [fadeInDuration] pinned to the clip's played length, so
  // a fade chosen for a longer clip (or left standing by a
  // trim that shrank the clip) fades over the whole moving
  // part and no further. The command builder reads THIS,
  // never the stored value — the clamp lives in exactly one
  // place, like the duration maths above.
  Duration get effectiveFadeIn => fadeInDuration > playedDuration
      ? playedDuration
      : fadeInDuration;

  // The fade out as the export applies it: [effectiveFadeIn]'s
  // twin at the clip's end. The command builder starts it at
  // playedDuration − effectiveFadeOut, so the fade completes
  // exactly where the moving part ends — before any freeze
  // hold, whose stretch is silence already.
  Duration get effectiveFadeOut => fadeOutDuration > playedDuration
      ? playedDuration
      : fadeOutDuration;

  // Maps a position in EXPORT time (seconds along this clip as it
  // appears in the finished video) back to the position in SOURCE
  // time inside the used window — the split tool's question: "the
  // user tapped here in the export; where is that in the file?"
  // With no curve it is the offset × the constant speed (the maths
  // split has always done). With a curve it walks the pieces,
  // spending the offset piece by piece at each piece's speed.
  // Offsets past the end clamp to the window's end.
  Duration sourceOffsetForOutputOffset(Duration outputOffset) {
    // The curve's pieces, when a curve is chosen.
    final segments = speedSegments;
    if (segments == null) {
      // The offset played at the constant speed, pinned to
      // the window's end: a position inside the freeze tail
      // (past the played length) is the window's end in
      // source time — the held frame IS the window's last
      // frame, so every moment of the hold maps there.
      // Within the played part the pin never bites: offset
      // × speed is the window position itself.
      final mapped = Duration(
        microseconds: (outputOffset.inMicroseconds * speed).round(),
      );
      return mapped > trimLength ? trimLength : mapped;
    }
    // How much export time is still unspent (microseconds).
    var remainingUs = outputOffset.inMicroseconds.toDouble();
    for (final segment in segments) {
      // This piece's length in EXPORT time.
      final pieceOutUs =
          (segment.end - segment.start).inMicroseconds / segment.factor;
      if (remainingUs <= pieceOutUs) {
        // The position lands inside this piece: its start plus
        // the unspent offset played at this piece's speed.
        return segment.start +
            Duration(microseconds: (remainingUs * segment.factor).round());
      }
      // The whole piece is behind the position: spend it and walk on.
      remainingUs -= pieceOutUs;
    }
    // Past the end: the window's end.
    return trimLength;
  }

  // This clip as a plain JSON map — every stored field, durations as
  // whole microseconds (exact, no float dust). The project auto-save
  // (storage/project_store.dart) writes these maps to the phone so an
  // interrupted session resumes where it left off.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'sourcePath': sourcePath,
      'fileName': fileName,
      'sourceDurationUs': sourceDuration.inMicroseconds,
      'trimStartUs': trimStart.inMicroseconds,
      'trimEndUs': trimEnd.inMicroseconds,
      'sourceWidth': sourceWidth,
      'sourceHeight': sourceHeight,
      'hasAudio': hasAudio,
      'speed': speed,
      'speedCurve': speedCurve.name,
      'effect': effect.name,
      'effectAmount': effectAmount,
      'audioFix': audioFix.toJson(),
      'ignored': ignored,
      'reversed': reversed,
      'freezeUs': freezeDuration.inMicroseconds,
      'fadeInUs': fadeInDuration.inMicroseconds,
      'fadeOutUs': fadeOutDuration.inMicroseconds,
      'facecam': facecamBox.toJson(),
    };
  }

  // Rebuilds a clip from its toJson map. Throws when a field is
  // missing or of the wrong type — the project store catches that
  // and treats the whole saved project as unreadable rather than
  // resuming from half a clip. The exceptions are the effect, the
  // effect's amount, the speed curve, the Voice Fix, the
  // ignored flag, the backwards flag, the freeze, the two
  // sound fades and the facecam box: all ten are read leniently
  // (absent or unknown = none / full strength / unfixed / not
  // ignored / forwards / no hold / no fades / the default box),
  // because saves written before they existed must still load.
  factory Clip.fromJson(Map<String, dynamic> json) {
    // The stored curve, read first: the backwards flag below
    // defers to it (the two never stand together — see
    // [reversed] — and a save this app writes never carries
    // both; one that somehow does keeps the curve, the state
    // its durations and split maths already follow).
    final curve = SpeedCurve.values.firstWhere(
      (c) => c.name == json['speedCurve'],
      orElse: () => SpeedCurve.none,
    );
    return Clip(
      id: json['id'] as String,
      sourcePath: json['sourcePath'] as String,
      fileName: json['fileName'] as String,
      sourceDuration:
          Duration(microseconds: (json['sourceDurationUs'] as num).toInt()),
      trimStart:
          Duration(microseconds: (json['trimStartUs'] as num).toInt()),
      trimEnd: Duration(microseconds: (json['trimEndUs'] as num).toInt()),
      sourceWidth: (json['sourceWidth'] as num).toInt(),
      sourceHeight: (json['sourceHeight'] as num).toInt(),
      hasAudio: json['hasAudio'] as bool,
      speed: (json['speed'] as num).toDouble(),
      speedCurve: curve,
      effect: ClipEffect.values.firstWhere(
        (e) => e.name == json['effect'],
        orElse: () => ClipEffect.none,
      ),
      // Lenient like the effect: a save from before the Amount
      // slider existed carries no key, and its effects were all
      // applied at full strength. A stored value outside the
      // slider's range is pinned back into it.
      effectAmount: ((json['effectAmount'] as num?)?.toInt() ?? 100)
          .clamp(0, 100)
          .toInt(),
      // Lenient like the effect: a save from before Voice Fix
      // existed carries no key, and its clips were all unfixed.
      audioFix: json['audioFix'] is Map
          ? AudioFix.fromJson(
              (json['audioFix'] as Map).cast<String, dynamic>(),
            )
          : const AudioFix(),
      // Lenient like the effect: a save from before the Ignore
      // state existed carries no key, and its clips were all kept.
      ignored: json['ignored'] as bool? ?? false,
      // Lenient like the effect: a save from before Play
      // backwards existed carries no key, and its clips all
      // played forwards. A stored curve retires the flag (see
      // the note at the top of this factory).
      reversed:
          (json['reversed'] as bool? ?? false) && curve == SpeedCurve.none,
      // Lenient like the effect: a save from before Freeze
      // existed carries no key, and its clips all ended
      // without a hold. A stored value is pinned into the
      // offered range — nothing below none, nothing past the
      // longest choice — so a damaged save cannot invent a
      // hold the panel never offered.
      freezeDuration: Duration(
        microseconds: ((json['freezeUs'] as num?)?.toInt() ?? 0)
            .clamp(0, freezeChoices.last.inMicroseconds)
            .toInt(),
      ),
      // Lenient like the freeze: a save from before Sound
      // Fades existed carries no keys, and its clips' sound
      // all started and ended at full volume. A stored value
      // is pinned into the offered range — nothing below
      // none, nothing past the longest choice — so a damaged
      // save cannot invent a fade the panel never offered.
      fadeInDuration: Duration(
        microseconds: ((json['fadeInUs'] as num?)?.toInt() ?? 0)
            .clamp(0, fadeChoices.last.inMicroseconds)
            .toInt(),
      ),
      fadeOutDuration: Duration(
        microseconds: ((json['fadeOutUs'] as num?)?.toInt() ?? 0)
            .clamp(0, fadeChoices.last.inMicroseconds)
            .toInt(),
      ),
      // Lenient like the fades: a save from before the Layout
      // bake existed carries no key, and its clips all wear
      // the default streamer-corner box. A stored map is read
      // by FacecamBox.fromJson, which pins it inside the
      // frame field by field.
      facecamBox: json['facecam'] is Map
          ? FacecamBox.fromJson(
              (json['facecam'] as Map).cast<String, dynamic>(),
            )
          : FacecamBox.defaultBox,
    );
  }

  // Returns a copy of this clip with the given fields changed. Used by
  // trim, split and the speed tool so the original clip object is never
  // mutated. The SOURCE facts (path, name, source duration, pixel
  // size, has-audio) are changeable too — for exactly one caller:
  // EditorState.replaceClipSource (wave 57), which swaps the file
  // under a clip while every EDIT fact (the trim window, the speed
  // setup, the effect, the Voice Fix, the flags) rides through
  // untouched unless that caller itself adjusts it.
  Clip copyWith({
    String? id,
    String? sourcePath,
    String? fileName,
    Duration? sourceDuration,
    int? sourceWidth,
    int? sourceHeight,
    bool? hasAudio,
    Duration? trimStart,
    Duration? trimEnd,
    double? speed,
    SpeedCurve? speedCurve,
    ClipEffect? effect,
    int? effectAmount,
    AudioFix? audioFix,
    bool? ignored,
    bool? reversed,
    Duration? freezeDuration,
    Duration? fadeInDuration,
    Duration? fadeOutDuration,
    FacecamBox? facecamBox,
  }) {
    return Clip(
      id: id ?? this.id,
      sourcePath: sourcePath ?? this.sourcePath,
      fileName: fileName ?? this.fileName,
      sourceDuration: sourceDuration ?? this.sourceDuration,
      trimStart: trimStart ?? this.trimStart,
      trimEnd: trimEnd ?? this.trimEnd,
      sourceWidth: sourceWidth ?? this.sourceWidth,
      sourceHeight: sourceHeight ?? this.sourceHeight,
      hasAudio: hasAudio ?? this.hasAudio,
      speed: speed ?? this.speed,
      speedCurve: speedCurve ?? this.speedCurve,
      effect: effect ?? this.effect,
      effectAmount: effectAmount ?? this.effectAmount,
      audioFix: audioFix ?? this.audioFix,
      ignored: ignored ?? this.ignored,
      reversed: reversed ?? this.reversed,
      freezeDuration: freezeDuration ?? this.freezeDuration,
      fadeInDuration: fadeInDuration ?? this.fadeInDuration,
      fadeOutDuration: fadeOutDuration ?? this.fadeOutDuration,
      facecamBox: facecamBox ?? this.facecamBox,
    );
  }
}
