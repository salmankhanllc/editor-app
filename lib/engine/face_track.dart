// face_track.dart — WAVE 91: the Follow-Face crop
// path, the honest on-device version of the cloud
// clippers' "speaker framing". PlayCut has no
// diarisation — it cannot know WHO is speaking — so
// nothing here claims to follow a speaker. What it
// does: the render samples the moment's frames
// (about twice a second, through the standing face
// reader, editor/faces), notes the MAIN face's
// centre in each (the channel already answers the
// largest face in a frame), and this file turns
// those readings into the path of a 9:16 crop window
// that FOLLOWS THE FACE across the landscape frame.
//
// The path is built to GLIDE, never to jitter:
//   * gaps (frames where no face stood) are filled
//     by interpolation between the readings either
//     side — the window keeps moving the way the
//     face was moving instead of freezing or leaping;
//   * a weighted moving average smooths the raw
//     centres (a detector's box breathes by a few
//     pixels frame to frame; the window must not);
//   * a CHASE with a capped pan speed walks the
//     window toward the smoothed target, so even a
//     face that teleports (a cut inside the moment)
//     is arrived at by a glide, not a jump;
//   * a DEADBAND folds the chased path into few
//     keyframes: while the target stays inside the
//     band around the current line, no new keyframe
//     is set, so small movements read as stillness.
// The window is clamped inside the source at every
// step — it can never show anything outside the
// filmed frame.
//
// Pure Dart, no I/O: the render (engine/
// direct_clip_service.dart) does the sampling and
// hands the readings here; the command builder
// (engine/ffmpeg_command_builder.dart) spells the
// returned keyframes into the crop's x expression.

/// One sampled reading: the main face's centre at
/// [at] (clip-local time — second zero is the
/// moment's own start), as a fraction of the source
/// frame's width. Null [centreX] = no face stood in
/// that frame.
class FaceTrackSample {
  /// When the frame stood, clip-local.
  final Duration at;

  /// The main face's centre, as a fraction of the
  /// source width (0 = the frame's left edge, 1 =
  /// its right edge), or null when no face stood.
  final double? centreX;

  const FaceTrackSample({required this.at, required this.centreX});
}

/// One keyframe of a follow path: at [at]
/// (clip-local) the crop window's left edge stands
/// at [x] source pixels. Between keyframes the
/// window moves in a straight line (the builder
/// spells exactly that), so the path a viewer sees
/// is the piecewise line through these points.
class FollowCropKey {
  /// When this keyframe stands, clip-local.
  final Duration at;

  /// The crop window's left edge, in source pixels.
  final double x;

  const FollowCropKey({required this.at, required this.x});
}

/// A finished follow path: the crop window's size
/// and resting height, and the keyframes its left
/// edge travels through (see [FollowCropKey]).
/// [xAt] answers the same piecewise line the
/// rendered crop follows, so tests can swear to the
/// path without rendering.
class FollowCropPath {
  /// The crop window's size, in source pixels: the
  /// source's full height and 9/16 of it across (the
  /// tall canvas's own shape), both even.
  final int cropWidth;
  final int cropHeight;

  /// The window's top edge, in source pixels: the
  /// window is centred vertically, always — faces
  /// are followed across the frame, not up and down
  /// it (a vertical chase on a talking head reads as
  /// seasickness; the horizontal move is the one a
  /// viewer asked for).
  final int cropY;

  /// The keyframes, in time order, covering the
  /// whole span from second zero to its end.
  final List<FollowCropKey> keys;

  const FollowCropPath({
    required this.cropWidth,
    required this.cropHeight,
    required this.cropY,
    required this.keys,
  });

  /// The window's left edge at clip-local time [t]:
  /// the piecewise line through [keys], held flat
  /// outside their span.
  double xAt(Duration t) {
    if (keys.isEmpty) return 0;
    if (t <= keys.first.at) return keys.first.x;
    if (t >= keys.last.at) return keys.last.x;
    for (var i = 0; i < keys.length - 1; i++) {
      final a = keys[i];
      final b = keys[i + 1];
      if (t >= a.at && t <= b.at) {
        final spanUs = (b.at - a.at).inMicroseconds;
        if (spanUs <= 0) return b.x;
        final f = (t - a.at).inMicroseconds / spanUs;
        return a.x + (b.x - a.x) * f;
      }
    }
    return keys.last.x;
  }
}

/// The standing step between face samples while a
/// follow path is gathered: half a second — close
/// enough that a walking face is tracked honestly,
/// sparse enough that a minute's moment asks the
/// reader about a hundred small frames, not
/// thousands.
const Duration followSampleBaseStep = Duration(milliseconds: 500);

/// How many samples a follow path gathers at most:
/// past this the step grows instead (see
/// [followSampleStepFor]) — the path's shape barely
/// changes, and a long moment must not turn the
/// render into a frame-by-frame reading.
const int followSampleMaxCount = 90;

/// The sample step for a moment of [length]: the
/// base step, stretched when the moment is long so
/// the count stays under [followSampleMaxCount].
Duration followSampleStepFor(Duration length) {
  final base = followSampleBaseStep.inMilliseconds;
  if (length.inMilliseconds <= base * followSampleMaxCount) {
    return followSampleBaseStep;
  }
  return Duration(milliseconds: (length.inMilliseconds / followSampleMaxCount).ceil());
}

/// The 9:16 crop window a source of this size would
/// be followed through: the source's full height
/// (evened down) and 9/16 of it across (evened
/// down). Null when no honest window exists — the
/// source is degenerate, or the window would span
/// the whole width (a squarish or tall source has
/// no room to pan: its "follow" would be a still
/// crop wearing a moving name).
({int width, int height})? followCropSize(int sourceWidth, int sourceHeight) {
  if (sourceWidth <= 0 || sourceHeight <= 0) return null;
  var height = sourceHeight;
  if (height.isOdd) height -= 1;
  if (height <= 0) return null;
  var width = (height * 9) ~/ 16;
  if (width.isOdd) width -= 1;
  if (width <= 0 || width >= sourceWidth) return null;
  return (width: width, height: height);
}

/// The deadband a follow path folds its keyframes
/// with, in source pixels: while the chased target
/// stays within this of the current keyframe line,
/// no new keyframe is set (see the header). One
/// percent of the frame's width, never under three
/// pixels — big enough to swallow a detector's
/// breathing, small enough that a real move still
/// reads as a move.
double followDeadbandPx(int sourceWidth) {
  final band = sourceWidth * 0.01;
  return band < 3 ? 3 : band;
}

/// The fastest the window ever pans, as a fraction
/// of the source width per second: about a third of
/// the frame — a face crossing the whole picture is
/// arrived with in roughly three seconds of glide,
/// and nothing the detector does can whip the
/// window faster.
const double followMaxPanFractionPerSecond = 0.35;

/// Builds the follow path for one moment from its
/// sampled [samples] (clip-local times, any order),
/// or null when no path can honestly stand: no face
/// stood in ANY sampled frame, or the source has no
/// pan room (see [followCropSize]). [span] is the
/// moment's length — the keyframes cover it whole.
FollowCropPath? buildFollowCropPath({
  required List<FaceTrackSample> samples,
  required int sourceWidth,
  required int sourceHeight,
  required Duration span,
}) {
  final size = followCropSize(sourceWidth, sourceHeight);
  if (size == null || span <= Duration.zero || samples.isEmpty) {
    return null;
  }
  final cropWidth = size.width;
  final cropHeight = size.height;
  // The farthest right the window's left edge may
  // stand — the clamp every stage below obeys.
  final maxX = (sourceWidth - cropWidth).toDouble();

  // The readings in time order, and the ones where
  // a face actually stood.
  final ordered = [...samples]..sort((a, b) => a.at.compareTo(b.at));
  final known = [
    for (final sample in ordered)
      if (sample.centreX != null) sample,
  ];
  if (known.isEmpty) return null;

  // Stage 1 — the desired centre at EVERY sample:
  // the readings themselves where a face stood, and
  // between two readings the straight line joining
  // them (a gap is a face mid-move, not a face
  // vanished); outside the readings' span, the
  // nearest reading held.
  double centreAt(Duration at) {
    if (at <= known.first.at) return known.first.centreX!;
    if (at >= known.last.at) return known.last.centreX!;
    for (var i = 0; i < known.length - 1; i++) {
      final a = known[i];
      final b = known[i + 1];
      if (at >= a.at && at <= b.at) {
        final spanUs = (b.at - a.at).inMicroseconds;
        if (spanUs <= 0) return b.centreX!;
        final f = (at - a.at).inMicroseconds / spanUs;
        return a.centreX! + (b.centreX! - a.centreX!) * f;
      }
    }
    return known.last.centreX!;
  }

  // The desired left edge per sample: the centre
  // carried into pixels, the window centred on it,
  // clamped inside the frame.
  final times = [for (final sample in ordered) sample.at];
  final desired = [
    for (final sample in ordered)
      (centreAt(sample.at) * sourceWidth - cropWidth / 2)
          .clamp(0.0, maxX)
          .toDouble(),
  ];

  // Stage 2 — smoothing: a weighted moving average
  // (weights 1-2-3-2-1) over the desired path, the
  // taps renormalised at the ends where the window
  // runs off the series. A detector's few-pixel
  // breathing averages away; a real move, sustained
  // over several samples, passes through.
  const weights = [1.0, 2.0, 3.0, 2.0, 1.0];
  final smoothed = List<double>.filled(desired.length, 0);
  for (var i = 0; i < desired.length; i++) {
    var sum = 0.0;
    var weightSum = 0.0;
    for (var k = -2; k <= 2; k++) {
      final j = i + k;
      if (j < 0 || j >= desired.length) continue;
      final w = weights[k + 2];
      sum += desired[j] * w;
      weightSum += w;
    }
    smoothed[i] = sum / weightSum;
  }

  // Stage 3 — the chase: the window walks toward
  // the smoothed target but never faster than the
  // pan cap, so a sudden jump in the readings (a
  // cut inside the moment, a face swapped for
  // another) becomes a glide at the cap until the
  // window arrives.
  final maxSpeed = followMaxPanFractionPerSecond * sourceWidth; // px per second
  final chased = List<double>.filled(smoothed.length, 0);
  chased[0] = smoothed[0];
  for (var i = 1; i < smoothed.length; i++) {
    final dtSeconds =
        (times[i] - times[i - 1]).inMicroseconds / Duration.microsecondsPerSecond;
    final reach = maxSpeed * (dtSeconds > 0 ? dtSeconds : 0);
    final delta = smoothed[i] - chased[i - 1];
    chased[i] = chased[i - 1] + delta.clamp(-reach, reach).toDouble();
  }

  // Stage 4 — keyframe folding with the deadband:
  // walk the chased path holding a provisional
  // segment (last keyframe → latest sample); while
  // every sample stays within the deadband of that
  // segment's line, the segment simply extends.
  // The first sample that strays outside the band
  // closes the segment at the previous sample and
  // starts a new one there — so stillness and
  // steady glides cost one keyframe each, and only
  // a real change of course buys another.
  final deadband = followDeadbandPx(sourceWidth);
  final keys = <FollowCropKey>[FollowCropKey(at: times[0], x: chased[0])];
  var lastKeyIndex = 0;
  var endIndex = 0;
  double lineAt(int fromIndex, int toIndex, Duration at) {
    final t0 = times[fromIndex];
    final t1 = times[toIndex];
    final spanUs = (t1 - t0).inMicroseconds;
    if (spanUs <= 0) return chased[toIndex];
    final f = (at - t0).inMicroseconds / spanUs;
    return chased[fromIndex] + (chased[toIndex] - chased[fromIndex]) * f;
  }

  for (var i = 1; i < times.length; i++) {
    final predicted = lineAt(lastKeyIndex, endIndex, times[i]);
    if ((chased[i] - predicted).abs() > deadband && endIndex != lastKeyIndex) {
      keys.add(FollowCropKey(at: times[endIndex], x: chased[endIndex]));
      lastKeyIndex = endIndex;
    }
    endIndex = i;
  }
  if (endIndex != lastKeyIndex) {
    keys.add(FollowCropKey(at: times[endIndex], x: chased[endIndex]));
  }

  // The keyframes cover the whole span: a first
  // sample gathered a breath in still holds from
  // second zero, and the last value holds to the
  // moment's end.
  if (keys.first.at > Duration.zero) {
    keys.insert(0, FollowCropKey(at: Duration.zero, x: keys.first.x));
  }
  if (keys.last.at < span) {
    keys.add(FollowCropKey(at: span, x: keys.last.x));
  }

  return FollowCropPath(
    cropWidth: cropWidth,
    cropHeight: cropHeight,
    cropY: (sourceHeight - cropHeight) ~/ 2,
    keys: keys,
  );
}
