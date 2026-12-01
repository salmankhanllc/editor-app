// audio_settings.dart — the project's background music: which file
// plays under the video, how loud it is, whether the clips' own
// sound survives in the export, how hard the music dips under that
// sound (ducking), and how its level travels over time (envelope).
//
// The music file is usually an audio file, but it may also be a
// VIDEO whose sound alone is used (wave 54): the export reads the
// music input through its audio stream only (see the command
// builder's [musicIndex:a]), so a video in this slot contributes
// its sound and never its picture. [AudioSettings.musicFromVideo]
// is the one stored fact that remembers which kind was picked —
// the Audio panel words the row from it ("Sound from: …"), and
// nothing in the engine branches on it.
//
// Like the filter look, the transition and the title, the audio
// choices are PROJECT-wide and live on the Project value, so editing
// them is an ordinary undoable edit. This file only DESCRIBES the
// choices; the command builder turns them into the music input and
// the mixing filters at export time.

// How hard the background music dips by itself while the clips'
// own sound is playing (auto-ducking). Off = the music holds its
// level throughout, exactly as before ducking existed. The three
// strengths are sidechaincompress parameter sets, each VERIFIED
// against the real ffmpeg with a synthetic voice-over-music proof
// (a steady music tone under a tone "voice" that comes and goes):
// measured on the ducked music alone, the dip during the voice was
// about 6.5 dB (weak), 14.5 dB (medium) and 22 dB (strong), and the
// music returned to its exact level once the voice stopped.
enum DuckingStrength {
  off,
  weak,
  medium,
  strong;

  // The sidechaincompress parameters for this strength, as an
  // ffmpeg filter argument fragment (null for off — no compressor
  // enters the graph at all then). Thresholds are low because real
  // clip audio is usually well under full scale; the ratio is what
  // mostly sets the dip's depth, the attack/release how quickly
  // the music steps aside and comes back.
  String? get sidechainParams => switch (this) {
        DuckingStrength.off => null,
        DuckingStrength.weak =>
          'threshold=0.02:ratio=2:attack=40:release=400',
        DuckingStrength.medium =>
          'threshold=0.01:ratio=4:attack=20:release=300',
        DuckingStrength.strong =>
          'threshold=0.005:ratio=8:attack=10:release=250',
      };

  // The name the Audio panel shows for this strength.
  String get label => switch (this) {
        DuckingStrength.off => 'Off',
        DuckingStrength.weak => 'Weak',
        DuckingStrength.medium => 'Medium',
        DuckingStrength.strong => 'Strong',
      };
}

// The shape of one envelope segment: how the level travels from
// one point to the next (FL Studio's automation lesson — a segment
// is not just a line, it has a SHAPE). The shape is stored on the
// point the segment STARTS at; the last point's curve is never
// used, because after it the level simply holds. Linear is the
// original wave-5 behaviour and the default everywhere, so an
// envelope saved before curves existed compiles to the exact same
// expression as before.
enum EnvelopeCurve {
  linear,
  smooth,
  fast,
  slow,
  hold;

  // The name the Audio panel shows for this shape.
  String get label => switch (this) {
        EnvelopeCurve.linear => 'Linear',
        EnvelopeCurve.smooth => 'Smooth',
        EnvelopeCurve.fast => 'Fast',
        EnvelopeCurve.slow => 'Slow',
        EnvelopeCurve.hold => 'Hold',
      };

  // The curve after this one, in the panel's cycle order — the
  // point rows' curve button walks this order and wraps around.
  EnvelopeCurve get next =>
      EnvelopeCurve.values[(index + 1) % EnvelopeCurve.values.length];

  // This segment's level expression: the level while travelling
  // from [l0] to [l1] (both pre-formatted expression numbers) at
  // normalised position [u] — an ffmpeg expression for
  // (t - T0) / (T1 - T0), 0 at the segment's start and 1 at its
  // end. Every shape is plain arithmetic, no pow() needed:
  //   linear: u — the straight line (the wave-5 formula itself,
  //     reproduced character for character);
  //   smooth: u*u*(3 - 2*u) — the smoothstep: leaves slowly,
  //     arrives slowly, steepest in the middle;
  //   fast: 1 - (1 - u)*(1 - u) — rushes up early, then settles
  //     into the end;
  //   slow: u*u — hangs low, then climbs at the end;
  //   hold: the start level for the whole segment — the jump to
  //     the next level happens AT the next point (the surrounding
  //     if() hands over there, so the body is just l0).
  // All five were measured against the real ffmpeg before they
  // shipped (the wave-25 smoke test): over a 0-to-1 segment the
  // first quarter's mean level orders fast > linear > smooth >
  // slow, smooth's middle is steeper than linear's, and hold
  // stays at the start level until the segment ends.
  String segmentExpression(String l0, String l1, String u) =>
      switch (this) {
        EnvelopeCurve.linear => '$l0+($l1-$l0)*$u',
        EnvelopeCurve.smooth => '$l0+($l1-$l0)*($u*$u*(3-2*$u))',
        EnvelopeCurve.fast => '$l0+($l1-$l0)*(1-(1-$u)*(1-$u))',
        EnvelopeCurve.slow => '$l0+($l1-$l0)*($u*$u)',
        EnvelopeCurve.hold => l0,
      };
}

// One point of the music's volume envelope: at time [at] (measured
// from the start of the finished video) the music plays at [level]
// (0.0 silent to 1.0 full). Between this point and the next, the
// level travels by this point's [curve]. Before the first point
// and after the last, the level holds at that point's level.
class EnvelopePoint {
  // Where in the finished video this point sits.
  final Duration at;

  // The music's level at that moment, 0.0 to 1.0.
  final double level;

  // The shape of the segment FROM this point to the next one.
  // Linear unless the user (or a one-tap shape) chose otherwise.
  final EnvelopeCurve curve;

  const EnvelopePoint({
    required this.at,
    required this.level,
    this.curve = EnvelopeCurve.linear,
  });

  // Returns a copy with the given fields changed.
  EnvelopePoint copyWith({
    Duration? at,
    double? level,
    EnvelopeCurve? curve,
  }) {
    return EnvelopePoint(
      at: at ?? this.at,
      level: level ?? this.level,
      curve: curve ?? this.curve,
    );
  }

  // This point as a plain JSON map for the project auto-save.
  Map<String, dynamic> toJson() {
    return {
      'atMs': at.inMilliseconds,
      'level': level,
      'curve': curve.name,
    };
  }

  // Rebuilds a point from its toJson map. The curve key is read
  // leniently (absent — a save from before curves — or unknown =
  // linear): the original straight-line behaviour is the safe
  // reading of an old save.
  factory EnvelopePoint.fromJson(Map<String, dynamic> json) {
    // The saved curve, matched by enum name.
    var curve = EnvelopeCurve.linear;
    for (final value in EnvelopeCurve.values) {
      if (value.name == json['curve']) curve = value;
    }
    return EnvelopePoint(
      at: Duration(milliseconds: json['atMs'] as int),
      level: (json['level'] as num).toDouble(),
      curve: curve,
    );
  }

  // Two points are the same point when they sit at the same time
  // with the same level travelling the same way (keeps test
  // comparisons and list handling honest — the state replaces a
  // point added at an existing time).
  @override
  bool operator ==(Object other) =>
      other is EnvelopePoint &&
      other.at == at &&
      other.level == level &&
      other.curve == curve;

  @override
  int get hashCode => Object.hash(at, level, curve);
}

// A one-tap envelope shape for the whole video (the Music panel's
// chips): a named, ready-made set of points over the project's
// length, so a beginner gets a proper fade or dip without placing
// points by hand. Every point a preset places travels Smooth —
// fades should ease, not slide. The points land through
// EditorState.applyEnvelopePreset as ONE undo step, and afterwards
// they are ordinary points: the user can move, re-curve or delete
// every one of them.
enum EnvelopePreset {
  fadeIn,
  fadeOut,
  fadeInOut,
  dipMiddle,
  swell;

  // The name the Audio panel's chip shows for this shape.
  String get label => switch (this) {
        EnvelopePreset.fadeIn => 'Fade In',
        EnvelopePreset.fadeOut => 'Fade Out',
        EnvelopePreset.fadeInOut => 'Fade In + Out',
        EnvelopePreset.dipMiddle => 'Dip in the Middle',
        EnvelopePreset.swell => 'Swell',
      };

  // The points this shape places over a video [total] long, in
  // time order. "Full" is level 1.0 (envelope levels are absolute
  // — with points set, they replace the flat Music volume). An
  // empty or negative length gets no points at all. The fades run
  // over two seconds — or over half the video when the video is
  // shorter than four seconds, so a 1-second video still fades
  // (over its first/last half-second) instead of snapping. Any
  // points that land on the same moment on a very short video
  // collapse into one (the later point wins — the compiler's own
  // rule for shared times), so the result is always a valid,
  // strictly-rising list of times inside the video.
  List<EnvelopePoint> pointsFor(Duration total) {
    // No length, no shape.
    if (total <= Duration.zero) return const [];
    // The video's length and the fade span, in milliseconds.
    final totalMs = total.inMilliseconds;
    final halfMs = totalMs ~/ 2;
    final spanMs = halfMs < 2000 ? halfMs : 2000;
    // One preset point: [ms] into the video, at [level], easing.
    EnvelopePoint point(int ms, double level) => EnvelopePoint(
          at: Duration(milliseconds: ms),
          level: level,
          curve: EnvelopeCurve.smooth,
        );
    // The shape's raw points (times may coincide on short videos;
    // they are collapsed below).
    final raw = switch (this) {
      EnvelopePreset.fadeIn => [
          point(0, 0),
          point(spanMs, 1),
          point(totalMs, 1),
        ],
      EnvelopePreset.fadeOut => [
          point(0, 1),
          point(totalMs - spanMs, 1),
          point(totalMs, 0),
        ],
      EnvelopePreset.fadeInOut => [
          point(0, 0),
          point(spanMs, 1),
          point(totalMs - spanMs, 1),
          point(totalMs, 0),
        ],
      EnvelopePreset.dipMiddle => [
          point(0, 1),
          point(halfMs, 0.3),
          point(totalMs, 1),
        ],
      EnvelopePreset.swell => [
          point(0, 0.3),
          point((totalMs * 3) ~/ 5, 1),
          point(totalMs, 0.6),
        ],
    };
    // Collapse points sharing a moment, later one winning.
    final points = <EnvelopePoint>[];
    for (final p in raw) {
      if (points.isNotEmpty && points.last.at == p.at) {
        points[points.length - 1] = p;
      } else {
        points.add(p);
      }
    }
    return points;
  }
}

// The whole background-audio setup of a project. Immutable, like
// every other model value here. No music file = no music at all.
class AudioSettings {
  // Path of the chosen music file (null = no music). The file itself
  // is never changed — the export only reads it.
  final String? musicPath;

  // Display name of the music file (usually its file name), shown in
  // the Audio panel so the user can see what they picked. Empty when
  // no music is chosen.
  final String musicName;

  // True when the music file is a VIDEO whose sound alone plays
  // (wave 54): the panel picked it through "Use sound from a
  // video", probed it to prove it HAS sound, and words its row
  // "Sound from: <name>". False for an ordinary audio file — and
  // for every save written before the fact existed (the JSON read
  // is lenient, like the fades'). The export never reads this
  // flag: the music input's audio stream is the music either way.
  final bool musicFromVideo;

  // How loud the music plays in the export, 0.0 (silent) to 1.0
  // (full volume). Half volume by default, so the music sits UNDER
  // the video's own sound instead of drowning it.
  final double musicVolume;

  // True when the clips' own sound is muted in the export: the
  // finished video then carries only the music — or silence when no
  // music is chosen either.
  final bool originalMuted;

  // True when the music fades in over its first second instead of
  // starting at full volume. Only meaningful with a music file.
  final bool musicFadeIn;

  // True when the music fades out over its last second instead of
  // stopping abruptly. Only meaningful with a music file.
  final bool musicFadeOut;

  // How hard the music dips under the clips' own sound (off = it
  // never dips). Only meaningful with a music file — and with the
  // clips' sound kept: a muted original gives the compressor
  // nothing to listen to, so the music simply holds its level.
  final DuckingStrength ducking;

  // The music's volume envelope: the user's points, in the order
  // they were added (the expression compiler sorts its own copy).
  // Empty = the music plays at [musicVolume] throughout, exactly
  // as before envelopes existed. With points, the envelope REPLACES
  // the flat volume in the export: the points' levels are the
  // music's levels (the fades still apply on top, at the ends).
  final List<EnvelopePoint> envelope;

  const AudioSettings({
    this.musicPath,
    this.musicName = '',
    this.musicFromVideo = false,
    this.musicVolume = 0.5,
    this.originalMuted = false,
    this.musicFadeIn = false,
    this.musicFadeOut = false,
    this.ducking = DuckingStrength.off,
    this.envelope = const [],
  });

  // True when a music file is chosen.
  bool get hasMusic => musicPath != null;

  // True when the user has placed at least one envelope point.
  bool get hasEnvelope => envelope.isNotEmpty;

  // Formats a number for an ffmpeg expression: whole numbers print
  // plainly ("3"), fractions keep up to three decimals with the
  // padding stripped ("0.25", "1.5") — the volume formatter's habit
  // in the command builder, kept here so the compiled expression
  // stays short and stable.
  static String _exprNum(double value) {
    var text = value.toStringAsFixed(3);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text;
  }

  // The envelope compiled to an ffmpeg volume expression over the
  // variable t (seconds into the finished video), or null when
  // there are no points. The shape is a nest of if(lt(t,...),...)
  // steps: before the first point the level holds at the first
  // point's level; between two points it travels by the FIRST
  // point's curve (see EnvelopeCurve.segmentExpression — Linear
  // reproduces the wave-5 formula character for character, so an
  // all-Linear envelope compiles exactly as it always has); after
  // the last point it holds at the last level. A single point
  // compiles to its constant level. Points are sorted by time
  // here (the stored order never matters), and a later point at
  // the same time as an earlier one replaces it, so no segment
  // ever divides by zero.
  //
  // VERIFIED against the real ffmpeg before it was written here:
  // points (0s, 1.0), (3s, 0.25), (6s, 1.0) over a constant tone
  // measured within 0.1 dB of the straight-line maths at five
  // windows across the dip and the recovery; the wave-25 smoke
  // test re-measures every curve's ordering the same way.
  String? get envelopeExpression {
    if (envelope.isEmpty) return null;
    // Sort by time; on a tie the LATER stored point wins (it was
    // the user's most recent word for that moment).
    final sorted = [...envelope]..sort((a, b) => a.at.compareTo(b.at));
    final points = <EnvelopePoint>[];
    for (final point in sorted) {
      if (points.isNotEmpty && points.last.at == point.at) {
        points[points.length - 1] = point;
      } else {
        points.add(point);
      }
    }
    // One point: a constant level, no expression machinery.
    if (points.length == 1) return _exprNum(points.first.level);
    // The fallback tail: the last point's level, held to the end.
    var expr = _exprNum(points.last.level);
    // Wrap the segments around the tail, last segment first, so
    // the earliest test ends up outermost.
    for (var i = points.length - 2; i >= 0; i--) {
      // This segment runs from point i to point i + 1.
      final from = points[i];
      final to = points[i + 1];
      // The segment's endpoints as expression numbers.
      final t0 = _exprNum(from.at.inMilliseconds / 1000);
      final t1 = _exprNum(to.at.inMilliseconds / 1000);
      final l0 = _exprNum(from.level);
      final l1 = _exprNum(to.level);
      // The segment's normalised position (0 at its start, 1 at
      // its end) and its shaped level expression.
      final u = '((t-$t0)/($t1-$t0))';
      final body = from.curve.segmentExpression(l0, l1, u);
      expr = 'if(lt(t,$t1),$body,$expr)';
    }
    // Before the first point, hold its level (the first segment's
    // formula would otherwise keep sliding backwards past it).
    final first = points.first;
    expr = 'if(lt(t,${_exprNum(first.at.inMilliseconds / 1000)}),'
        '${_exprNum(first.level)},$expr)';
    return expr;
  }

  // This setup as a plain JSON map for the project auto-save. The
  // music path may be null (no music) — the map keeps the key with a
  // null value so the shape never changes.
  Map<String, dynamic> toJson() {
    return {
      'musicPath': musicPath,
      'musicName': musicName,
      'musicFromVideo': musicFromVideo,
      'musicVolume': musicVolume,
      'originalMuted': originalMuted,
      'musicFadeIn': musicFadeIn,
      'musicFadeOut': musicFadeOut,
      'ducking': ducking.name,
      'envelope': [for (final point in envelope) point.toJson()],
    };
  }

  // Rebuilds a setup from its toJson map. Throws on a missing or
  // wrongly-typed field (the project store treats that as an
  // unreadable save). The two fade keys are read leniently (absent
  // = no fade): saves written before fades existed must still load.
  // The ducking and envelope keys are read leniently the same way
  // (absent = off / no points; an unknown ducking name = off). The
  // musicFromVideo key is read leniently too (absent = an ordinary
  // audio file): saves written before wave 54 must still load.
  factory AudioSettings.fromJson(Map<String, dynamic> json) {
    // The saved ducking strength, matched by enum name.
    var ducking = DuckingStrength.off;
    for (final value in DuckingStrength.values) {
      if (value.name == json['ducking']) ducking = value;
    }
    return AudioSettings(
      musicPath: json['musicPath'] as String?,
      musicName: json['musicName'] as String,
      musicFromVideo: json['musicFromVideo'] as bool? ?? false,
      musicVolume: (json['musicVolume'] as num).toDouble(),
      originalMuted: json['originalMuted'] as bool,
      musicFadeIn: json['musicFadeIn'] as bool? ?? false,
      musicFadeOut: json['musicFadeOut'] as bool? ?? false,
      ducking: ducking,
      envelope: json['envelope'] is List
          ? [
              for (final raw in json['envelope'] as List<dynamic>)
                EnvelopePoint.fromJson(
                  (raw as Map).cast<String, dynamic>(),
                ),
            ]
          : const [],
    );
  }

  // Returns a copy with the given fields changed. [clearMusic] is the
  // one way to REMOVE the music: a plain copyWith cannot express
  // "set musicPath back to null", so clearing is an explicit flag
  // that also empties the display name and forgets the file was a
  // video. Volume, mute and the fades survive a clear — they are
  // the user's levels, not the file's.
  AudioSettings copyWith({
    String? musicPath,
    String? musicName,
    bool? musicFromVideo,
    double? musicVolume,
    bool? originalMuted,
    bool? musicFadeIn,
    bool? musicFadeOut,
    DuckingStrength? ducking,
    List<EnvelopePoint>? envelope,
    bool clearMusic = false,
  }) {
    return AudioSettings(
      musicPath: clearMusic ? null : (musicPath ?? this.musicPath),
      musicName: clearMusic ? '' : (musicName ?? this.musicName),
      musicFromVideo:
          clearMusic ? false : (musicFromVideo ?? this.musicFromVideo),
      musicVolume: musicVolume ?? this.musicVolume,
      originalMuted: originalMuted ?? this.originalMuted,
      musicFadeIn: musicFadeIn ?? this.musicFadeIn,
      musicFadeOut: musicFadeOut ?? this.musicFadeOut,
      ducking: ducking ?? this.ducking,
      envelope: envelope ?? this.envelope,
    );
  }
}
