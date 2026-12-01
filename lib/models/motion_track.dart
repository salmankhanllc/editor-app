// motion_track.dart — keyframes for the title and the sticker:
// a REAL keyframe track (the After Effects / Blender shape —
// AFTER-EFFECTS-TEARDOWN.md, BLENDER-TEARDOWN.md), presented to
// beginners as named Moves (the VN / CapCut shape: one tap writes
// the whole track, VN-TEARDOWN.md).
//
// A track is a list of keys. Each key says where the item's CENTRE
// sits at one moment (as fractions of the frame), how big it is,
// and which easing carries it FROM that key to the next (Blender's
// convention: the interpolation lives on the segment's first key).
// Sampling the track at any moment gives the centre and scale for
// that moment; the export bakes the track by rendering one PNG per
// sampled moment and stepping through them (the Typewriter's
// per-state PNG pattern — see the command builder).
//
// The easings are Penner's families, as pure functions of a 0..1
// progress: linear, easeIn, easeOut, easeInOut, backOut (overshoots
// past the end, then settles — the pop), bounceOut (lands with
// bounces). Every one starts at 0 and ends at 1.

import 'title_settings.dart';

// One easing curve: how a segment's progress is shaped between
// its two keys. [apply] maps a linear 0..1 progress to the eased
// progress (which may leave 0..1 mid-way — backOut overshoots on
// purpose; the sampler's lerp carries the overshoot into the
// values, which is exactly the pop the curve exists for).
enum Easing {
  // Straight through at a constant rate.
  linear('Linear'),

  // Slow start, fast end (quadratic).
  easeIn('Ease In'),

  // Fast start, gentle landing (quadratic).
  easeOut('Ease Out'),

  // Slow at both ends, fast in the middle (quadratic).
  easeInOut('Ease In Out'),

  // Overshoots past the end value, then settles back onto it.
  backOut('Back Out'),

  // Falls to the end value with diminishing bounces.
  bounceOut('Bounce Out');

  // Enums with fields need a const constructor.
  const Easing(this.label);

  // The name shown wherever an easing is named.
  final String label;

  // The eased progress for a linear progress [t] (pinned to 0..1
  // first, so a stray caller can never ask outside the segment).
  // Penner's equations, in their standard quadratic/back/bounce
  // forms — the values at known points are pinned by tests.
  double apply(double t) {
    // The progress pinned to the segment, as promised above.
    final x = t < 0 ? 0.0 : (t > 1 ? 1.0 : t);
    return switch (this) {
      // No shaping at all.
      Easing.linear => x,
      // Quadratic in: progress squared.
      Easing.easeIn => x * x,
      // Quadratic out: the mirror of easeIn.
      Easing.easeOut => 1 - (1 - x) * (1 - x),
      // Quadratic in-out: squared first half, mirrored second.
      Easing.easeInOut =>
        x < 0.5 ? 2 * x * x : 1 - ((-2 * x + 2) * (-2 * x + 2)) / 2,
      // Back out: the cubic that swings past 1 (by about 9% at
      // its peak with the standard 1.70158 anticipation) before
      // settling — c3 is c1 + 1 in Penner's form.
      Easing.backOut =>
        1 + 2.70158 * _cube(x - 1) + 1.70158 * _square(x - 1),
      // Bounce out: Penner's piecewise parabolas (n1/d1 are his
      // constants: gravity and the bounce boundaries).
      Easing.bounceOut => _bounceOut(x),
    };
  }

  // [v] cubed (the back curve's shape).
  static double _cube(double v) => v * v * v;

  // [v] squared (the back curve's second term).
  static double _square(double v) => v * v;

  // Penner's bounce-out: four parabolic arcs of shrinking height
  // (1, then 3/4, 15/16, 63/64 of the way at each landing).
  static double _bounceOut(double x) {
    // Penner's gravity constant.
    const n1 = 7.5625;
    // Penner's bounce-boundary constant.
    const d1 = 2.75;
    if (x < 1 / d1) {
      // The first fall.
      return n1 * x * x;
    } else if (x < 2 / d1) {
      // The first bounce's arc.
      final u = x - 1.5 / d1;
      return n1 * u * u + 0.75;
    } else if (x < 2.5 / d1) {
      // The second bounce's arc.
      final u = x - 2.25 / d1;
      return n1 * u * u + 0.9375;
    }
    // The last, smallest bounce's arc.
    final u = x - 2.625 / d1;
    return n1 * u * u + 0.984375;
  }
}

// One keyframe: the item's centre and size at one moment, plus
// the easing that carries the track FROM this key to the next.
class MotionKey {
  // The moment, in seconds from the start of the item's own
  // window (the title's/sticker's timing window — see
  // [titleWindowSeconds]).
  final double t;

  // The item's CENTRE, as a fraction of the frame's width: 0 is
  // the left edge, 1 the right edge. Values outside 0..1 are how
  // a key parks the item off-canvas (a slide-in's first key).
  final double x;

  // The item's CENTRE, as a fraction of the frame's height:
  // 0 is the top edge, 1 the bottom edge.
  final double y;

  // How big the item is drawn at this key, as a multiplier of
  // its chosen size (1 = the size the panel picked).
  final double scale;

  // The easing of the segment FROM this key to the next (the
  // last key's easing is never used — it has no next).
  final Easing easing;

  const MotionKey({
    required this.t,
    required this.x,
    required this.y,
    required this.scale,
    this.easing = Easing.linear,
  });

  // This key as a plain JSON map for the project auto-save.
  Map<String, dynamic> toJson() {
    return {
      't': t,
      'x': x,
      'y': y,
      'scale': scale,
      'easing': easing.name,
    };
  }

  // Rebuilds a key from its toJson map. The numbers are read
  // leniently (a missing one becomes 0 — or 1 for scale, the
  // no-change size); an unknown easing name falls back to
  // linear, the same damaged-value habit as the other models.
  factory MotionKey.fromJson(Map<String, dynamic> json) {
    // The saved easing, matched by name (linear when unknown).
    var easing = Easing.linear;
    for (final value in Easing.values) {
      if (value.name == json['easing']) easing = value;
    }
    return MotionKey(
      t: (json['t'] as num?)?.toDouble() ?? 0,
      x: (json['x'] as num?)?.toDouble() ?? 0,
      y: (json['y'] as num?)?.toDouble() ?? 0,
      scale: (json['scale'] as num?)?.toDouble() ?? 1,
      easing: easing,
    );
  }
}

// A whole keyframe track: the keys, in time order. An empty
// track is no motion at all — the settings carry null instead
// (see TitleSettings.motion), but the sampler treats both the
// same so a hand-built empty track can never crash the export.
class MotionTrack {
  // The keys, earliest first (the move builders write them in
  // order; [sample] sorts its own copy, so even a stray order
  // samples in time order).
  final List<MotionKey> keys;

  // True when the user built this track key by key in the
  // panel's "Make my own" editor (wave 37); the named Moves
  // write custom=false tracks. The flag steers ONLY the panel
  // (whether the key editor shows under the move buttons) —
  // the sampler and the export never read it, so a custom
  // track renders exactly like a named one with the same keys.
  final bool custom;

  const MotionTrack({this.keys = const [], this.custom = false});

  // True when the track actually moves something.
  bool get hasMotion => keys.isNotEmpty;

  // The item's centre and scale at moment [t] (seconds from the
  // window's start), as a record: before the first key the first
  // key's values hold; after the last key the last key's hold;
  // between two keys the values are lerped by the eased progress
  // of the segment (the FIRST key's easing shapes the segment).
  // The keys are read in TIME order whatever order they were
  // stored in — the builders write them ordered, but a hand-made
  // or merged track must still sample right.
  ({double x, double y, double scale}) sample(double t) {
    // No keys: the neutral sample (centre, full size) — a
    // defensive answer; callers only sample a live track.
    if (keys.isEmpty) return (x: 0.5, y: 0.5, scale: 1);
    // The keys in time order (tracks are tiny; the copy is cheap
    // and the stored order is never disturbed).
    final ordered = [...keys]..sort((a, b) => a.t.compareTo(b.t));
    // Before (or exactly at) the first key: its values hold.
    final first = ordered.first;
    if (t <= first.t) return (x: first.x, y: first.y, scale: first.scale);
    // After (or exactly at) the last key: its values hold.
    final last = ordered.last;
    if (t >= last.t) return (x: last.x, y: last.y, scale: last.scale);
    // Between two keys: find the segment holding [t].
    for (var k = 0; k < ordered.length - 1; k++) {
      // The segment's two keys.
      final a = ordered[k];
      final b = ordered[k + 1];
      if (t >= a.t && t <= b.t) {
        // The linear progress through the segment (a zero-length
        // segment counts as finished — two keys on one moment
        // must never divide by zero).
        final span = b.t - a.t;
        final raw = span <= 0 ? 1.0 : (t - a.t) / span;
        // The segment's shape: its first key's easing.
        final e = a.easing.apply(raw);
        // Lerp every value by the eased progress.
        return (
          x: a.x + (b.x - a.x) * e,
          y: a.y + (b.y - a.y) * e,
          scale: a.scale + (b.scale - a.scale) * e,
        );
      }
    }
    // Unreachable for an ordered track (the guards above cover
    // the ends); the last key's values are the safe answer.
    return (x: last.x, y: last.y, scale: last.scale);
  }

  // This track as a plain JSON map for the project auto-save.
  // The custom flag rides along (the key stays either way, the
  // title map's habit), so a hand-built track reopens in the
  // key editor and a named Move's track does not.
  Map<String, dynamic> toJson() {
    return {
      'keys': [for (final key in keys) key.toJson()],
      'custom': custom,
    };
  }

  // Rebuilds a track from a saved value: its toJson map, or
  // null when the value is not a readable track at all — the
  // lenient habit of the whole model layer (a legacy save has no
  // motion key, a damaged one must not break the project).
  // Entries in the key list that are not maps are skipped; a
  // track left with no keys is no track, and reads as null.
  static MotionTrack? fromJson(Object? json) {
    // Not a map: nothing readable here.
    if (json is! Map) return null;
    // The saved key list, read key by key.
    final rawKeys = json['keys'];
    final keys = <MotionKey>[
      if (rawKeys is List)
        for (final raw in rawKeys)
          if (raw is Map)
            MotionKey.fromJson(raw.cast<String, dynamic>()),
    ];
    // No keys survived the read: no motion.
    if (keys.isEmpty) return null;
    // The custom flag, read strictly (only a saved true counts):
    // a legacy save has no custom key at all, and its tracks
    // were all written by the named Moves — they load false.
    return MotionTrack(keys: keys, custom: json['custom'] == true);
  }
}

// The CENTRE of a TitlePosition choice, as frame fractions — the
// one mapping the named moves are written against (and the
// resting place a move's final key returns the item to). The x is
// always the frame's middle (the overlay centres horizontally);
// the y sits a little inside the chosen edge, roughly where the
// enum-anchored overlay's own centre lands for an everyday title.
// The title and the sticker share the title's positions, so they
// share this mapping too.
({double x, double y}) titlePositionCentre(TitlePosition position) {
  return switch (position) {
    // Near the top edge.
    TitlePosition.top => (x: 0.5, y: 0.12),
    // The frame's middle.
    TitlePosition.center => (x: 0.5, y: 0.5),
    // Near the bottom edge.
    TitlePosition.bottom => (x: 0.5, y: 0.88),
  };
}

// The nine places a hand-built key can sit: a 3×3 grid over
// the frame, offered by the key editor (wave 37) and used to
// name a key's place in its panel row. The fractions are NOT a
// second grid: the rows are the very y values
// [titlePositionCentre] gives the named positions (top 0.12,
// centre 0.5, bottom 0.88), and the columns apply that same
// shelf to the x axis (left 0.12, centre 0.5, right 0.88). The
// named positions are the grid's middle column, so a key
// seeded from an item's position always lands exactly on a
// grid point.
enum MovePlace {
  // The grid's top row.
  topLeft('Top left', 0.12, 0.12),
  top('Top', 0.5, 0.12),
  topRight('Top right', 0.88, 0.12),

  // The grid's middle row.
  left('Left', 0.12, 0.5),
  centre('Centre', 0.5, 0.5),
  right('Right', 0.88, 0.5),

  // The grid's bottom row.
  bottomLeft('Bottom left', 0.12, 0.88),
  bottom('Bottom', 0.5, 0.88),
  bottomRight('Bottom right', 0.88, 0.88);

  // Enums with fields need a const constructor.
  const MovePlace(this.label, this.x, this.y);

  // The name shown for this place (the key rows, the editor's
  // readout) — the app's position vocabulary (Top left, Centre,
  // Bottom right…), matching the overlay panels' labels.
  final String label;

  // The item's CENTRE at this place, as a fraction of the
  // frame's width (see the enum's note for where it comes from).
  final double x;

  // The item's CENTRE at this place, as a fraction of the
  // frame's height.
  final double y;
}

// How close a key's centre must sit to a grid point to count
// as ON it, as a frame fraction: the grid's points are 0.38
// apart, so a hundredth is a snug, unambiguous fit — keys the
// editor itself writes land exactly, and a named Move's keys
// (off-canvas parks, the float's 3% bob) fall clearly outside.
const double _placeMatchTolerance = 0.01;

// The grid place a centre ([x], [y]) sits on, or null when it
// matches none — a slide key parked off-canvas, say. This is
// the naming test: a key row names its place only when the key
// truly sits there.
MovePlace? movePlaceAt(double x, double y) {
  for (final place in MovePlace.values) {
    // Both axes within the tolerance: the key sits on it.
    if ((x - place.x).abs() <= _placeMatchTolerance &&
        (y - place.y).abs() <= _placeMatchTolerance) {
      return place;
    }
  }
  return null;
}

// The name of the place a key with centre ([x], [y]) sits at —
// the grid point's own label, or 'Custom place' when the key
// matches no grid point (an off-canvas park, a float's bob).
// Said in the key rows, so a place is never guessed at.
String movePlaceName(double x, double y) {
  return movePlaceAt(x, y)?.label ?? 'Custom place';
}

// The grid place NEAREST a centre ([x], [y]) — the key
// editor's starting selection when a key sits off the grid
// (a hand-copied save, say): the dialog must open on SOME
// place, and the nearest is the honest one. Distance is plain
// Euclidean over the fractions.
MovePlace nearestMovePlace(double x, double y) {
  // The running nearest, and its squared distance.
  var best = MovePlace.centre;
  var bestDistance = double.infinity;
  for (final place in MovePlace.values) {
    // This place's squared distance from the centre.
    final dx = x - place.x;
    final dy = y - place.y;
    final distance = dx * dx + dy * dy;
    if (distance < bestDistance) {
      best = place;
      bestDistance = distance;
    }
  }
  return best;
}

// Writes the SEED of a custom track (wave 37): two keys, one
// at the window's start and one at its end, both resting at
// [position]'s centre at full size — "Make my own move" hands
// the user a real, still placement to edit into a move, never
// a blank void. Marked custom, so the panel opens its key
// editor on it. A zero-length window collapses both keys to
// t=0, which the sampler's zero-span guard keeps safe.
MotionTrack customMoveSeed({
  required TitlePosition position,
  required double windowSeconds,
}) {
  // The resting centre both keys sit at (a grid point — the
  // middle column, see MovePlace).
  final centre = titlePositionCentre(position);
  return customMoveSeedAtCentre(
    centreX: centre.x,
    centreY: centre.y,
    windowSeconds: windowSeconds,
  );
}

// The seed of a custom track resting at an ARBITRARY centre
// (wave 52): the overlay's resting centre is its spot's shelf
// point or its free place — not a title position — so its
// "Make my own move" seeds from the centre itself. The same
// two resting keys [customMoveSeed] writes, at the given
// point.
MotionTrack customMoveSeedAtCentre({
  required double centreX,
  required double centreY,
  required double windowSeconds,
}) {
  // The window's end, pinned at zero for an empty project.
  final end = windowSeconds < 0 ? 0.0 : windowSeconds;
  return MotionTrack(
    custom: true,
    keys: [
      // The window's start: resting, full size.
      MotionKey(t: 0, x: centreX, y: centreY, scale: 1),
      // The window's end: the same rest — a still, until the
      // user moves a key.
      MotionKey(t: end, x: centreX, y: centreY, scale: 1),
    ],
  );
}

// How long an overlay's window lasts, in seconds, for a video of
// [videoSeconds]: the whole video for the whole-video timing, or
// the timing's own 3 / 5 seconds — never longer than the video
// itself. The moves are authored against this window, and the
// export samples the track across exactly this span, so the two
// always agree.
double titleWindowSeconds(TitleTiming timing, double videoSeconds) {
  return switch (timing) {
    // The whole video is the window.
    TitleTiming.wholeVideo => videoSeconds,
    // The opening 3 seconds (or the video, when shorter).
    TitleTiming.first3s => videoSeconds < 3 ? videoSeconds : 3.0,
    // The opening 5 seconds (or the video, when shorter).
    TitleTiming.first5s => videoSeconds < 5 ? videoSeconds : 5.0,
  };
}

// The export's sampling step for a motion track over a window of
// [windowSeconds]: a tenth of a second, widened for long windows
// so a track never bakes more than about 120 PNGs (the cap the
// wave brief sets — beyond it the steps would be invisible
// anyway at these window lengths).
double motionSampleStep(double windowSeconds) {
  // The step that would give exactly 120 samples.
  final widened = windowSeconds / 120;
  return widened > 0.1 ? widened : 0.1;
}

// How many samples the export bakes for a window of
// [windowSeconds] at [motionSampleStep]: enough to cover the
// window (the last sample then holds to the window's end), and
// always at least one (a zero-length window still gets its
// single settled frame).
int motionSampleCount(double windowSeconds) {
  // The covering count at the shared step.
  final count = (windowSeconds / motionSampleStep(windowSeconds)).ceil();
  return count < 1 ? 1 : count;
}

// The title's named Moves, in the order the Text panel's
// Movement section shows them. Each move is a whole track
// written in one tap (see [titleMoveTrack]); Still is the
// absence of a track.
enum TitleMove {
  // No movement: the title sits at its chosen position.
  still('Still'),

  // Sweeps in from beyond the left edge to its place.
  slideInLeft('Slide In — from left'),

  // Rises in from below the bottom edge to its place.
  slideInBottom('Slide In — from bottom'),

  // Grows from a third of its size to full, with a pop.
  growIn('Grow In'),

  // Leaves through the right edge at the window's end.
  slideOutRight('Slide Out — to right'),

  // Bobs gently up and back across the whole window.
  float('Float');

  // Enums with fields need a const constructor.
  const TitleMove(this.label);

  // The name on the move's button in the Text panel.
  final String label;
}

// The sticker's named Moves, in the Sticker panel's order — the
// title's set minus the exits and the left slide (a sticker's
// entrances are the ones people reach for), with Pop In as its
// own name for the grow.
enum StickerMove {
  // No movement: the sticker sits at its chosen position.
  still('Still'),

  // Pops from a third of its size to full, with a bounce of
  // overshoot (the back-out curve).
  popIn('Pop In'),

  // Rises in from below the bottom edge to its place.
  slideInBottom('Slide In — from bottom'),

  // Bobs gently up and back across the whole window.
  float('Float');

  // Enums with fields need a const constructor.
  const StickerMove(this.label);

  // The name on the move's button in the Sticker panel.
  final String label;
}

// How far past an edge a slide key parks the item's CENTRE, as a
// frame fraction: half the frame (a full-width title PNG's own
// half) plus a margin, so even the widest overlay at full size
// is completely off-canvas — narrower overlays (a sticker) are
// simply further out, which costs them nothing but travel time.
const double _offCanvasCentre = 0.55;

// The slide-in's travel time, in seconds: brisk, like the
// entrance animations' 0.6s (a shorter window shortens it —
// the move builders clamp every key time into the window).
const double _slideInSeconds = 0.6;

// Writes the track for a TITLE [move] resting at [position]
// over a window of [windowSeconds] — null for Still (no track
// at all). Every key time is clamped into the window, so a move
// applied to a very short title still lands inside it. The
// resting keys sit at the position's centre (see
// [titlePositionCentre]).
MotionTrack? titleMoveTrack(
  TitleMove move, {
  required TitlePosition position,
  required double windowSeconds,
}) {
  // The resting centre every move starts from or returns to.
  final centre = titlePositionCentre(position);
  // Pins a key time into the window (never negative, never past
  // the end — a 0-length window collapses every key to 0, and
  // the sampler's zero-span guard keeps that safe).
  double at(double t) =>
      t < 0 ? 0 : (t > windowSeconds ? windowSeconds : t);
  return switch (move) {
    // Still: no track — the caller clears the title's motion.
    TitleMove.still => null,
    // From the left: parked off-canvas at the resting height,
    // easing out into the resting centre.
    TitleMove.slideInLeft => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: -_offCanvasCentre,
          y: centre.y,
          scale: 1,
          easing: Easing.easeOut,
        ),
        MotionKey(t: at(_slideInSeconds), x: centre.x, y: centre.y, scale: 1),
      ]),
    // From below: parked under the bottom edge, easing out up
    // into the resting centre.
    TitleMove.slideInBottom => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: centre.x,
          y: 1 + _offCanvasCentre,
          scale: 1,
          easing: Easing.easeOut,
        ),
        MotionKey(t: at(_slideInSeconds), x: centre.x, y: centre.y, scale: 1),
      ]),
    // Grow: a third of full size at the resting centre, popping
    // (back-out) to full over half a second.
    TitleMove.growIn => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: centre.x,
          y: centre.y,
          scale: 0.3,
          easing: Easing.backOut,
        ),
        MotionKey(t: at(0.5), x: centre.x, y: centre.y, scale: 1),
      ]),
    // Out to the right: resting until the window's last 0.6s,
    // then easing in (accelerating away) to off-canvas right.
    TitleMove.slideOutRight => MotionTrack(keys: [
        MotionKey(
          t: at(windowSeconds - _slideInSeconds),
          x: centre.x,
          y: centre.y,
          scale: 1,
          easing: Easing.easeIn,
        ),
        MotionKey(
          t: at(windowSeconds),
          x: 1 + _offCanvasCentre,
          y: centre.y,
          scale: 1,
        ),
      ]),
    // Float: resting, lifted a breath (3% of the frame's
    // height) at the window's middle, resting again at the end
    // — eased in-out both ways, so the bob never jerks.
    TitleMove.float => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: centre.x,
          y: centre.y,
          scale: 1,
          easing: Easing.easeInOut,
        ),
        MotionKey(
          t: at(windowSeconds / 2),
          x: centre.x,
          y: centre.y - 0.03,
          scale: 1,
          easing: Easing.easeInOut,
        ),
        MotionKey(t: at(windowSeconds), x: centre.x, y: centre.y, scale: 1),
      ]),
  };
}

// Writes the track for a STICKER [move] resting at [position]
// over a window of [windowSeconds] — null for Still. The same
// shapes as the title's moves (see [titleMoveTrack]), with Pop
// In's own 0.45s grow.
MotionTrack? stickerMoveTrack(
  StickerMove move, {
  required TitlePosition position,
  required double windowSeconds,
}) {
  // The resting centre every move starts from or returns to.
  final centre = titlePositionCentre(position);
  // Pins a key time into the window (see titleMoveTrack).
  double at(double t) =>
      t < 0 ? 0 : (t > windowSeconds ? windowSeconds : t);
  return switch (move) {
    // Still: no track — the caller clears the sticker's motion.
    StickerMove.still => null,
    // Pop: a third of full size at the resting centre, popping
    // (back-out) to full over 0.45s.
    StickerMove.popIn => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: centre.x,
          y: centre.y,
          scale: 0.3,
          easing: Easing.backOut,
        ),
        MotionKey(t: at(0.45), x: centre.x, y: centre.y, scale: 1),
      ]),
    // From below: parked under the bottom edge, easing out up
    // into the resting centre (the title's slide, same 0.6s).
    StickerMove.slideInBottom => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: centre.x,
          y: 1 + _offCanvasCentre,
          scale: 1,
          easing: Easing.easeOut,
        ),
        MotionKey(t: at(_slideInSeconds), x: centre.x, y: centre.y, scale: 1),
      ]),
    // Float: the title's gentle bob, unchanged.
    StickerMove.float => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: centre.x,
          y: centre.y,
          scale: 1,
          easing: Easing.easeInOut,
        ),
        MotionKey(
          t: at(windowSeconds / 2),
          x: centre.x,
          y: centre.y - 0.03,
          scale: 1,
          easing: Easing.easeInOut,
        ),
        MotionKey(t: at(windowSeconds), x: centre.x, y: centre.y, scale: 1),
      ]),
  };
}

// The overlay's named Moves, in the order the Overlay panel's
// Move row shows them (wave 52) — the title's set, whole: a
// second picture sliding in, growing, leaving or floating is
// as natural as a title doing it. Each move is a whole track
// written in one tap (see [overlayMoveTrack]); Still is the
// absence of a track.
enum OverlayMove {
  // No movement: the overlay sits at its chosen place.
  still('Still'),

  // Sweeps in from beyond the left edge to its place.
  slideInLeft('Slide In — from left'),

  // Rises in from below the bottom edge to its place.
  slideInBottom('Slide In — from bottom'),

  // Grows from a third of its size to full, with a pop.
  growIn('Grow In'),

  // Leaves through the right edge at the window's end.
  slideOutRight('Slide Out — to right'),

  // Bobs gently up and back across the whole window.
  float('Float');

  // Enums with fields need a const constructor.
  const OverlayMove(this.label);

  // The name on the move's button in the Overlay panel.
  final String label;
}

// Writes the track for an OVERLAY [move] resting at the
// centre ([centreX], [centreY]) over a window of
// [windowSeconds] — null for Still (no track at all).
//
// THE READING (the choice this wave had to make, stated
// once, here): a track's keys are ABSOLUTE centre fractions
// — that is what this whole file documents ("Each key says
// where the item's CENTRE sits") — and the named moves are
// authored AGAINST the item's resting centre, exactly as
// [titleMoveTrack] authors against the title's position.
// The overlay's resting centre is its effective centre (its
// named spot's shelf point, or its free place —
// models/overlay_settings.dart), so the panel hands that
// centre in and the move's slides park off-canvas at the
// resting height, its grow and float centre on the resting
// point, and its final keys return to it. The stored track
// itself is absolute, like every other item's: while a move
// is on, the track — not the spot or the free place —
// decides where the overlay sits, and re-picking the spot
// does not re-author the move (pick the move again and it
// does — the title's rule, unchanged).
//
// The shapes are the title's, key for key (see
// [titleMoveTrack]): the same park distance, the same 0.6s
// travels, the same grow and bob — only the resting centre
// differs, because an overlay can rest anywhere on the
// frame, not just on the title's middle column. Every key
// time is clamped into the window, as the title's are.
MotionTrack? overlayMoveTrack(
  OverlayMove move, {
  required double centreX,
  required double centreY,
  required double windowSeconds,
}) {
  // Pins a key time into the window (see titleMoveTrack).
  double at(double t) =>
      t < 0 ? 0 : (t > windowSeconds ? windowSeconds : t);
  return switch (move) {
    // Still: no track — the caller clears the overlay's
    // motion.
    OverlayMove.still => null,
    // From the left: parked off-canvas at the resting
    // height, easing out into the resting centre.
    OverlayMove.slideInLeft => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: -_offCanvasCentre,
          y: centreY,
          scale: 1,
          easing: Easing.easeOut,
        ),
        MotionKey(t: at(_slideInSeconds), x: centreX, y: centreY, scale: 1),
      ]),
    // From below: parked under the bottom edge, easing out
    // up into the resting centre.
    OverlayMove.slideInBottom => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: centreX,
          y: 1 + _offCanvasCentre,
          scale: 1,
          easing: Easing.easeOut,
        ),
        MotionKey(t: at(_slideInSeconds), x: centreX, y: centreY, scale: 1),
      ]),
    // Grow: a third of full size at the resting centre,
    // popping (back-out) to full over half a second.
    OverlayMove.growIn => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: centreX,
          y: centreY,
          scale: 0.3,
          easing: Easing.backOut,
        ),
        MotionKey(t: at(0.5), x: centreX, y: centreY, scale: 1),
      ]),
    // Out to the right: resting until the window's last
    // 0.6s, then easing in (accelerating away) to
    // off-canvas right.
    OverlayMove.slideOutRight => MotionTrack(keys: [
        MotionKey(
          t: at(windowSeconds - _slideInSeconds),
          x: centreX,
          y: centreY,
          scale: 1,
          easing: Easing.easeIn,
        ),
        MotionKey(
          t: at(windowSeconds),
          x: 1 + _offCanvasCentre,
          y: centreY,
          scale: 1,
        ),
      ]),
    // Float: resting, lifted a breath (3% of the frame's
    // height) at the window's middle, resting again at the
    // end — eased in-out both ways, so the bob never jerks.
    OverlayMove.float => MotionTrack(keys: [
        MotionKey(
          t: 0,
          x: centreX,
          y: centreY,
          scale: 1,
          easing: Easing.easeInOut,
        ),
        MotionKey(
          t: at(windowSeconds / 2),
          x: centreX,
          y: centreY - 0.03,
          scale: 1,
          easing: Easing.easeInOut,
        ),
        MotionKey(t: at(windowSeconds), x: centreX, y: centreY, scale: 1),
      ]),
  };
}
