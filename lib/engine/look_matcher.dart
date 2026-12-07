// look_matcher.dart — WAVE 89: Match a Look's pure
// heart. CreatorSuite sells "give us a video you
// like and we match its edit." A phone cannot copy
// another creator's cuts, pacing or captions — and
// this app does not pretend to. What a phone CAN
// honestly measure from a reference video is its
// COLOUR and its TONE: the main colour its frames
// keep coming back to, how saturated they run, how
// warm or bright they sit. This file measures
// exactly that from sampled frame pixels and builds
// a reusable style from the measurement — the
// accent from the dominant colour, the grade from
// the tone — and names what it measured in plain
// words, so the user reads the same facts the style
// was built from.
//
// The measurement is pure: frames arrive as raw
// pixel buffers (engine/look_service.dart grabs and
// decodes them), and every threshold below is a
// named constant, so the tests can pin the rules
// with synthetic frames whose truth is known.

import 'dart:math' as math;
import 'dart:typed_data';

import '../models/captions.dart';
import '../models/clip_style.dart';
import '../models/title_settings.dart';
import '../models/video_filter.dart';

/// One sampled frame's pixels: [width] x [height]
/// RGBA bytes, row by row (the shape the platform
/// decoder hands back). The analysis reads a stride
/// of them — a colour does not need every pixel to
/// be counted, and a stride keeps a big frame cheap.
class FramePixels {
  /// The frame's size in pixels.
  final int width;
  final int height;

  /// The frame's RGBA bytes (width × height × 4).
  final Uint8List rgba;

  const FramePixels({
    required this.width,
    required this.height,
    required this.rgba,
  });
}

/// How many frames of the reference the look is read
/// from: spread across its length (see
/// [lookFramePositions]) — enough for a video whose
/// colour changes between scenes to still answer
/// with the colour it MOSTLY wears.
const int lookFrameCount = 6;

/// The saturation a pixel must reach to count as
/// COLOURED at all (HSV saturation, 0–1): below it a
/// pixel is a grey wearing a whisper of hue, and its
/// hue says nothing about the video's colour.
const double lookColourSaturationMin = 0.25;

/// The value floor a coloured pixel must clear
/// (HSV value, 0–1): near-black pixels carry no
/// readable colour. There is NO ceiling: a fully
/// vivid colour sits at value 1.0 and is the most
/// colour there is — near-WHITE pixels, the ones a
/// ceiling might seem to guard against, carry almost
/// no saturation and are kept out by the saturation
/// floor above.
const double lookColourValueMin = 0.12;

/// How much of all the coloured weight the winning
/// hue's neighbourhood must hold for the video to
/// HAVE a main colour: under this share the hues are
/// a crowd with no leader, and the honest answer is
/// "no single colour" — never an invented one.
const double lookDominanceMinShare = 0.30;

/// The half-width of the winning hue's neighbourhood
/// (degrees): pixels within this distance of the
/// winning bucket's centre count as the same colour
/// (a red that leans orange is still the video's
/// red).
const double lookClusterHalfWidthDegrees = 20;

/// The mean saturation under which a video reads as
/// MONOCHROME: its frames carry essentially no
/// colour, so the look is a white accent over the
/// black-and-white grade — measured, not guessed.
const double lookMonochromeSaturationMax = 0.12;

/// The warmth (mean red-minus-blue, −1..1) past
/// which a video's tone counts as clearly WARM: the
/// warm grade then carries the tone.
const double lookWarmthMin = 0.045;

/// The mean brightness (HSV value, 0–1) past which a
/// neutral-toned video counts as BRIGHT: the clean
/// bright grade then carries the tone.
const double lookBrightValueMin = 0.60;

/// Where in a video of [duration] the look's frames
/// are taken: [lookFrameCount] positions spread
/// evenly across it (each at the middle of its
/// sixth), the last pinned a breath inside the end
/// (a grab at the very end can find no frame — the
/// cover choices' own rule). A video with no length
/// offers only its start.
List<Duration> lookFramePositions(Duration duration) {
  if (duration <= Duration.zero) {
    return const [Duration.zero];
  }
  final positions = <Duration>[];
  final lastSafe = duration - const Duration(milliseconds: 120);
  for (var i = 0; i < lookFrameCount; i++) {
    var at = Duration(
      microseconds:
          (duration.inMicroseconds * (i + 0.5) / lookFrameCount).round(),
    );
    if (lastSafe > Duration.zero && at > lastSafe) at = lastSafe;
    positions.add(at);
  }
  return positions;
}

/// One pixel's colour in HSV: hue in degrees
/// (0–360), saturation and value in 0–1. The
/// conversion every rule above speaks.
({double h, double s, double v}) rgbToHsv(int r, int g, int b) {
  // The channels as fractions.
  final rf = r / 255, gf = g / 255, bf = b / 255;
  final maxC = math.max(rf, math.max(gf, bf));
  final minC = math.min(rf, math.min(gf, bf));
  final delta = maxC - minC;
  // Hue: which stretch of the wheel the colour sits
  // on (a grey has no hue — 0 by convention, and its
  // saturation of 0 keeps it out of every hue rule).
  var h = 0.0;
  if (delta > 0) {
    if (maxC == rf) {
      h = 60 * (((gf - bf) / delta) % 6);
    } else if (maxC == gf) {
      h = 60 * (((bf - rf) / delta) + 2);
    } else {
      h = 60 * (((rf - gf) / delta) + 4);
    }
  }
  if (h < 0) h += 360;
  return (
    h: h,
    s: maxC == 0 ? 0.0 : delta / maxC,
    v: maxC,
  );
}

/// A colour built from HSV (hue in degrees,
/// saturation and value in 0–1), as an opaque ARGB
/// integer — how a measured hue becomes the accent a
/// style wears.
int hsvToArgb(double h, double s, double v) {
  // The wheel position and the sector inside it.
  final hue = h % 360;
  final c = v * s;
  final x = c * (1 - ((hue / 60) % 2 - 1).abs());
  final m = v - c;
  // The sector's channel shape.
  final (rf, gf, bf) = switch (hue) {
    < 60 => (c, x, 0.0),
    < 120 => (x, c, 0.0),
    < 180 => (0.0, c, x),
    < 240 => (0.0, x, c),
    < 300 => (x, 0.0, c),
    _ => (c, 0.0, x),
  };
  // Back to bytes, with the match's own alpha full.
  int byte(double f) => (f * 255).round().clamp(0, 255);
  return 0xFF000000 |
      (byte(rf + m) << 16) |
      (byte(gf + m) << 8) |
      byte(bf + m);
}

/// A hue's plain name, the words the match result
/// speaks: the wheel in eight stretches (teal gets
/// its own — the blue-green a camera loves sits
/// between green and blue and is neither).
String lookColourName(double hueDegrees) {
  final h = hueDegrees % 360;
  if (h < 15 || h >= 345) return 'red';
  if (h < 45) return 'orange';
  if (h < 75) return 'yellow';
  if (h < 165) return 'green';
  if (h < 195) return 'teal';
  if (h < 255) return 'blue';
  if (h < 290) return 'purple';
  return 'pink';
}

/// What the measurement found, whole: the accent a
/// style should wear (null = no main colour stood
/// out — the style then wears the standing yellow,
/// never an invented colour), the grade its tone
/// earned (null = no grade), whether the reference
/// read as monochrome, the raw measures the words
/// rest on, and the words themselves.
class LookMeasurement {
  /// The accent colour (ARGB) the look wears: the
  /// dominant colour, white for a monochrome
  /// reference, null when no single colour stood
  /// out.
  final int? accentArgb;

  /// The grade the tone earned, or null for no
  /// grade (a mid-bright, un-warm colour video's
  /// picture stands as filmed).
  final VideoFilterPreset? grade;

  /// True when the reference read as monochrome
  /// (see [lookMonochromeSaturationMax]).
  final bool monochrome;

  /// The measured means the words rest on:
  /// saturation and brightness in 0–1, warmth in
  /// −1..1 (red-minus-blue).
  final double meanSaturation;
  final double warmth;
  final double brightness;

  /// The main colour in plain words ('strong red',
  /// 'teal', 'no single colour', 'monochrome').
  final String colourName;

  /// The tone in plain words ('warm', 'bright and
  /// clean', 'monochrome', 'neutral').
  final String toneName;

  const LookMeasurement({
    required this.accentArgb,
    required this.grade,
    required this.monochrome,
    required this.meanSaturation,
    required this.warmth,
    required this.brightness,
    required this.colourName,
    required this.toneName,
  });

  /// The result in one line — the words the match
  /// screen shows and the saved look's picker blurb
  /// carries: "Main colour: strong red · Tone: warm".
  String get summaryLine => 'Main colour: $colourName · Tone: $toneName';
}

/// Measures a reference's look from its sampled
/// [frames] (see the file header for what is and is
/// not measured). Pure: the same frames always
/// answer the same measurement.
LookMeasurement measureLook(List<FramePixels> frames) {
  // The running sums over every sampled pixel.
  var samples = 0;
  var sumSaturation = 0.0;
  var sumValue = 0.0;
  var sumWarmth = 0.0;
  // The coloured pixels' hue evidence: the bucket
  // weights (36 buckets of 10 degrees) and the
  // pixels themselves, for the winning cluster's
  // mean (kept as (hue, saturation, weight) — a few
  // thousand entries at most, by the stride below).
  final bucketWeights = List<double>.filled(36, 0);
  final coloured = <(double, double, double)>[];
  var colouredWeight = 0.0;
  for (final frame in frames) {
    // The stride: about four thousand samples per
    // frame, however big the frame is.
    final pixelCount = frame.width * frame.height;
    if (pixelCount <= 0 || frame.rgba.length < pixelCount * 4) {
      continue;
    }
    final stride = math.max(1, pixelCount ~/ 4096);
    for (var p = 0; p < pixelCount; p += stride) {
      final at = p * 4;
      final r = frame.rgba[at];
      final g = frame.rgba[at + 1];
      final b = frame.rgba[at + 2];
      final hsv = rgbToHsv(r, g, b);
      samples++;
      sumSaturation += hsv.s;
      sumValue += hsv.v;
      sumWarmth += (r - b) / 255;
      // A coloured pixel (see the constants): its
      // hue votes, weighted by how much colour it
      // carries and how much light it stands in.
      if (hsv.s >= lookColourSaturationMin &&
          hsv.v >= lookColourValueMin) {
        final weight = hsv.s * hsv.v;
        bucketWeights[(hsv.h / 10).floor() % 36] += weight;
        coloured.add((hsv.h, hsv.s, weight));
        colouredWeight += weight;
      }
    }
  }
  // No readable pixels at all: the neutral answer —
  // nothing measured, nothing invented.
  if (samples == 0) {
    return const LookMeasurement(
      accentArgb: null,
      grade: null,
      monochrome: false,
      meanSaturation: 0,
      warmth: 0,
      brightness: 0,
      colourName: 'no single colour',
      toneName: 'neutral',
    );
  }
  final meanSaturation = sumSaturation / samples;
  final brightness = sumValue / samples;
  final warmth = sumWarmth / samples;

  // Monochrome first: a reference with essentially
  // no colour anywhere is a black-and-white look,
  // whatever its tone — white accent, the Mono
  // style's own grade.
  if (meanSaturation < lookMonochromeSaturationMax) {
    return LookMeasurement(
      accentArgb: 0xFFFFFFFF,
      grade: VideoFilterPreset.blackAndWhite,
      monochrome: true,
      meanSaturation: meanSaturation,
      warmth: warmth,
      brightness: brightness,
      colourName: 'monochrome',
      toneName: 'monochrome',
    );
  }

  // The dominant colour: the fullest bucket, then
  // its neighbourhood's circular mean (a hue is a
  // wheel — the mean of 350° and 10° is 0°, not
  // 180°).
  int? accentArgb;
  var colourName = 'no single colour';
  if (colouredWeight > 0) {
    // The winning bucket.
    var best = 0;
    for (var i = 1; i < bucketWeights.length; i++) {
      if (bucketWeights[i] > bucketWeights[best]) best = i;
    }
    final centre = best * 10 + 5.0;
    // The cluster: the coloured pixels within the
    // half-width of the centre, around the wheel.
    var clusterWeight = 0.0;
    var clusterSaturation = 0.0;
    var sinSum = 0.0;
    var cosSum = 0.0;
    for (final (hue, saturation, weight) in coloured) {
      // The circular distance to the centre.
      var distance = (hue - centre).abs() % 360;
      if (distance > 180) distance = 360 - distance;
      if (distance > lookClusterHalfWidthDegrees) continue;
      clusterWeight += weight;
      clusterSaturation += saturation * weight;
      final radians = hue * math.pi / 180;
      sinSum += math.sin(radians) * weight;
      cosSum += math.cos(radians) * weight;
    }
    // The neighbourhood must lead the crowd (see
    // the dominance constant) for a main colour to
    // be named at all.
    if (clusterWeight / colouredWeight >= lookDominanceMinShare) {
      final hue = (math.atan2(sinSum, cosSum) * 180 / math.pi + 360) % 360;
      final clusterMeanSaturation = clusterSaturation / clusterWeight;
      // The accent: the measured hue at a wearable
      // strength — the cluster's own saturation,
      // lifted to a floor so a washed colour still
      // reads as itself on a title, capped so a
      // neon one does not shout past its source.
      accentArgb = hsvToArgb(
        hue,
        clusterMeanSaturation.clamp(0.65, 0.95).toDouble(),
        1.0,
      );
      // The colour's words: its name, strengthened
      // by how much colour the cluster carries.
      final name = lookColourName(hue);
      colourName = clusterMeanSaturation >= 0.6
          ? 'strong $name'
          : clusterMeanSaturation >= 0.4
              ? name
              : 'soft $name';
    }
  }

  // The tone, measured independently of the colour
  // (a warm video is warm whatever hues it mixes):
  // clearly warm earns the warm grade; bright and
  // not-warm earns the clean bright grade; anything
  // else stands ungraded, as filmed.
  final VideoFilterPreset? grade;
  final String toneName;
  if (warmth >= lookWarmthMin) {
    grade = VideoFilterPreset.warm;
    toneName = 'warm';
  } else if (brightness >= lookBrightValueMin && warmth > -lookWarmthMin) {
    grade = VideoFilterPreset.brightClean;
    toneName = 'bright and clean';
  } else {
    grade = null;
    toneName = 'neutral';
  }

  return LookMeasurement(
    accentArgb: accentArgb,
    grade: grade,
    monochrome: false,
    meanSaturation: meanSaturation,
    warmth: warmth,
    brightness: brightness,
    colourName: colourName,
    toneName: toneName,
  );
}

/// The style a measurement builds: the measured
/// accent and grade on the standing clip shape — a
/// boxed title, medium captions, the framing left to
/// the face reading like Classic (the brief's own
/// recipe). The style is ordinary ClipStyle data:
/// the render reads it exactly like a built-in.
ClipStyle buildLookStyle({
  required String id,
  required String name,
  required LookMeasurement measurement,
}) {
  return ClipStyle(
    id: id,
    name: name,
    blurb: measurement.summaryLine,
    accentArgb: measurement.accentArgb,
    titleStyle: TitleStyle.clipper,
    titleSize: TitleSize.large,
    titleTiming: TitleTiming.wholeVideo,
    captionSize: CaptionSize.medium,
    layout: ClipLayoutPreference.autoFace,
    grade: measurement.grade,
  );
}

/// A saved look's name from its reference's title:
/// "Look — " and the title, shortened to a picker's
/// width (a long video title is cut with an
/// ellipsis, never wrapped into a paragraph). A
/// title with nothing in it names the look for the
/// reference it was, plainly.
String lookNameFor(String referenceTitle) {
  // The title, cleaned of its edges.
  final title = referenceTitle.trim();
  if (title.isEmpty) return 'Look — a video';
  // The picker's width: thirty-two characters of
  // the title ride the name.
  final short = title.length <= 32 ? title : '${title.substring(0, 31)}…';
  return 'Look — $short';
}
