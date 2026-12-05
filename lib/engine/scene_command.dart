// scene_command.dart — builds the ffmpeg commands of a
// 3D Photo Scene bake (wave 79): the person layer's
// preparation (the photo wearing its mask as alpha), the
// still-frame grab the editor's flow builds a scene
// from, and the ONE render that films the scene — the
// camera, the parallax layers, the light and the colour
// look, in a single command.
//
// Like every builder in this app, this class is pure
// Dart: it only produces argument lists from facts, so
// each one is unit-tested exactly. The bake that runs
// them is engine/scene_service.dart; the decisions the
// arguments embody (presets, clamps, rates, limits) are
// models/scene_settings.dart's.
//
// THE CAMERA, and why it is safe. A camera view is a
// centre (x, y as frame fractions) and a zoom; the track
// (models/motion_track.dart) interpolates between views
// with Penner easings. The render turns each of the
// three values into an ffmpeg expression over t with the
// SAME maths (see sceneValueExpression): a per-layer
// animated scale grows the fitted layer to zoom times
// the canvas, and an animated crop cuts the canvas-sized
// window out of it at the view's centre — the wave-45
// photo pans' proven pair (scale evaluates its size per
// frame; crop evaluates its corner per frame), never
// zoompan (its per-frame rounding is the jitter the
// codebase avoids on purpose). One spelling rule the
// pair demands (the smoke test's lesson, matching the
// export builder's own verified note): crop's iw/ih
// are read once at setup, so the crop's corner is
// spelled from t and the canvas size alone —
// centre*(canvas*zoom) - canvas/2 — never from iw/ih,
// which would freeze the camera at the first frame's
// whole-photo view. The window can never
// leave the photo: every key is clamped so its centre
// sits at least half a window from each edge
// (sceneCentreBox), and the box is interpolation-proof —
// 1/(2z) is convex in z, so along a segment the lerped
// centre always stays at least the lerped half-window
// from the edge, which is itself at least the true
// half-window at the lerped zoom. (Overshooting easings
// could still extrapolate a view out of the box, which
// is why the sheet offers camera keys only the four
// non-overshooting easings, and the presets use
// easeInOut.)
//
// THE LAYERS. The background layer is the photo itself,
// cover-fitted to the canvas, wearing the Focus/Depth
// blur; the person layer is the same photo wearing its
// mask as alpha (buildPersonLayer), cover-fitted with
// the very same numbers, so the two align exactly
// before the camera touches them. Each layer then gets
// the camera at its own rate (the background's track is
// the camera track pulled toward rest — see
// sceneLayerTrack), and the person is overlaid at 0:0:
// both layers leave their crop at exactly the canvas
// size, so the overlay never has to move anything.

import '../models/motion_track.dart';
import '../models/scene_settings.dart';
import 'ffmpeg_command_builder.dart';

/// Formats a number for an ffmpeg expression: six
/// decimals at most, padding zeros stripped, and never
/// "-0" — the photo builder's decimal habit, so float
/// dust never reaches a command.
String sceneNumber(double value) {
  // The fixed-decimal text.
  var text = value.toStringAsFixed(6);
  if (text.contains('.')) {
    text = text.replaceAll(RegExp(r'0+$'), '');
    if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  }
  // A value that rounded to zero prints "0".
  if (text == '-0') return '0';
  return text;
}

/// One easing as an ffmpeg expression over the segment
/// progress [u] (an expression string itself): Penner's
/// equations, the very ones Easing.apply computes in
/// Dart (models/motion_track.dart) — the two are pinned
/// to each other by the command tests, which spell the
/// expected text, and by the smoke test, which measures
/// the rendered travel.
String sceneEasingExpression(Easing easing, String u) {
  return switch (easing) {
    // Straight through.
    Easing.linear => u,
    // Quadratic in.
    Easing.easeIn => '($u)*($u)',
    // Quadratic out: the mirror.
    Easing.easeOut => '(1-(1-$u)*(1-$u))',
    // Quadratic in-out: squared first half, mirrored second.
    Easing.easeInOut =>
      'if(lt($u,0.5),2*($u)*($u),1-pow(-2*$u+2,2)/2)',
    // Back out: the cubic that swings past 1 (c3 = c1 + 1
    // in Penner's form, c1 = 1.70158).
    Easing.backOut =>
      '(1+2.70158*pow($u-1,3)+1.70158*pow($u-1,2))',
    // Bounce out: Penner's four parabolic arcs (n1 is his
    // gravity constant, the boundaries his bounce points
    // over d1 = 2.75).
    Easing.bounceOut => 'if(lt($u,0.363636),7.5625*($u)*($u),'
        'if(lt($u,0.727273),7.5625*pow($u-0.545455,2)+0.75,'
        'if(lt($u,0.909091),7.5625*pow($u-0.818182,2)+0.9375,'
        '7.5625*pow($u-0.954545,2)+0.984375)))',
  };
}

/// The value of one camera channel (zoom, centre-x or
/// centre-y — [pick] reads it off a key) along [keys],
/// as ONE ffmpeg expression over t: the exact twin of
/// MotionTrack.sample — before the first key the first
/// value holds; between two keys the values are lerped
/// by the FIRST key's eased segment progress; after the
/// last key the last value holds. A zero-length segment
/// reads as its end value (the sampler's own guard, so
/// two keys on one moment never divide by zero here
/// either).
String sceneValueExpression(
  List<MotionKey> keys,
  double Function(MotionKey) pick,
) {
  // No keys: the resting value of an empty track (the
  // sampler's neutral answer) — callers only ever hand
  // in a real track, but a stray empty one must still
  // produce a working command.
  if (keys.isEmpty) return '1';
  // The keys in time order (the sampler sorts its own
  // copy the same way; the stored order is untouched).
  final ordered = [...keys]..sort((a, b) => a.t.compareTo(b.t));
  // A single key: its value, constant.
  if (ordered.length == 1) return sceneNumber(pick(ordered.first));
  // The expression, built from the end backwards: the
  // last key's value, wrapped segment by segment in
  // "before this segment's end, the segment — else …",
  // then wrapped once more in "before the first key,
  // the first value".
  var expr = sceneNumber(pick(ordered.last));
  for (var i = ordered.length - 2; i >= 0; i--) {
    // The segment's two keys.
    final a = ordered[i];
    final b = ordered[i + 1];
    // The segment's value expression: the lerp of its
    // two values by its first key's eased progress — or
    // simply the end value for a zero-length segment.
    final span = b.t - a.t;
    final String segment;
    if (span <= 0) {
      segment = sceneNumber(pick(b));
    } else {
      // The segment progress as an expression over t.
      final u = '((t-${sceneNumber(a.t)})/${sceneNumber(span)})';
      // The eased progress (the first key's easing).
      final e = sceneEasingExpression(a.easing, u);
      // The two values and their distance.
      final va = pick(a);
      final vb = pick(b);
      segment = '(${sceneNumber(va)}+${sceneNumber(vb - va)}*$e)';
    }
    expr = 'if(lt(t,${sceneNumber(b.t)}),$segment,$expr)';
  }
  // Before the first key, the first value holds.
  return 'if(lt(t,${sceneNumber(ordered.first.t)}),'
      '${sceneNumber(pick(ordered.first))},$expr)';
}

/// Builds the 3D Photo Scene bake's ffmpeg arguments.
class SceneCommandBuilder {
  /// Creates the builder (const: it holds no state).
  const SceneCommandBuilder();

  /// A Duration as ffmpeg's -t speaks it: seconds with
  /// millisecond precision ("5.000").
  static String _seconds(Duration d) =>
      (d.inMilliseconds / 1000).toStringAsFixed(3);

  /// The person layer: the photo at [photoPath] wearing
  /// the mask at [maskPath] as its alpha channel, as a
  /// PNG at [outputPath] — the cutout still composite's
  /// person branch standing alone (alphamerge: white in
  /// the mask = the person stays, black = see-through,
  /// grey = a soft edge). The mask is scaled to the
  /// photo's full size first (it was read smaller — see
  /// models/cutout_settings.dart). [photoWidth] and
  /// [photoHeight] are the photo's true size.
  List<String> buildPersonLayer({
    required String photoPath,
    required String maskPath,
    required int photoWidth,
    required int photoHeight,
    required String outputPath,
  }) {
    return [
      // The photo itself.
      '-i', photoPath,
      // Its mask.
      '-i', maskPath,
      // The photo gains an alpha channel from the mask's
      // brightness, stretched to the photo's full size.
      '-filter_complex',
      '[0:v]format=rgba[fgmain];'
          '[1:v]scale=$photoWidth:$photoHeight,format=gray[mask];'
          '[fgmain][mask]alphamerge[outv]',
      // The composed picture.
      '-map', '[outv]',
      // One frame: a still in, a still out (PNG by its
      // extension: lossless, alpha kept).
      '-frames:v', '1',
      outputPath,
    ];
  }

  /// The still-frame grab: one frame of the video at
  /// [videoPath], at [at] into it, written as a JPEG at
  /// [outputPath] — the picture the editor's scene flow
  /// builds its scene from (the clip's first used frame,
  /// at the clip's own size; no scaling is asked, so the
  /// frame keeps the source's true pixels).
  List<String> buildFrameGrab({
    required String videoPath,
    required Duration at,
    required String outputPath,
  }) {
    return [
      // Seek before opening the input (fast, and
      // frame-accurate in this ffmpeg).
      '-ss', _seconds(at),
      // The clip's file.
      '-i', videoPath,
      // One frame only.
      '-frames:v', '1',
      // JPEG quality 3, like the cutout's reading frames.
      '-q:v', '3',
      // The frame file.
      outputPath,
    ];
  }

  /// The grade chain for [grade] as comma-joined filter
  /// pieces ('' for no look): the photo stack's own
  /// spellings (eq / colorbalance / noise / vignette —
  /// models/photo_colour.dart, models/video_filter.dart),
  /// graded over the composed scene like the photo
  /// builder grades over its finished frame.
  static String gradeChain(SceneGrade grade) {
    return switch (grade) {
      // Untouched.
      SceneGrade.none => '',
      // Muted and factual: a touch of contrast, colour
      // pulled back, a whisper of grain, soft corners.
      SceneGrade.documentary =>
        'eq=contrast=1.06:saturation=0.92,noise=alls=6:allf=t,'
            'vignette=angle=PI*0.14',
      // Warm: colour up, the balance tipped toward red
      // and away from blue (the video filter shelf's own
      // warm spelling), corners softened.
      SceneGrade.goldenHour =>
        'eq=saturation=1.12:contrast=1.03,'
            'colorbalance=rs=0.10:gs=0.03:bs=-0.10,'
            'vignette=angle=PI*0.10',
      // Black and white: no colour at all, contrast up,
      // grain and heavy corners over it.
      SceneGrade.noir =>
        'hue=s=0,eq=contrast=1.18:brightness=-0.02,'
            'noise=alls=8:allf=t,vignette=angle=PI*0.22',
      // A small lift, nothing more.
      SceneGrade.clean => 'eq=contrast=1.04:saturation=1.05',
    };
  }

  /// One layer's camera chain: the layer stream [input]
  /// (a still, looped) fitted to the canvas, grown by
  /// its camera track's animated zoom, and windowed by
  /// the animated crop at the view's centre — leaving
  /// under [outLabel] at exactly the canvas size. [blur]
  /// (a gblur sigma, 0 for none) softens the fitted layer
  /// BEFORE the camera touches it, so the blur is part of
  /// the layer, not of the move. [alpha] keeps an alpha
  /// channel through the chain (the person layer: scale
  /// and crop both carry alpha, but the fit's crop must
  /// not drop it — format=rgba is restated after the fit).
  String _layerChain({
    required String input,
    required String outLabel,
    required MotionTrack track,
    required int canvasWidth,
    required int canvasHeight,
    required int blur,
    required bool alpha,
  }) {
    // The canvas size as the graph speaks it.
    final w = canvasWidth;
    final h = canvasHeight;
    // The three channel expressions along this layer's
    // track (see sceneValueExpression).
    final zoom = sceneValueExpression(track.keys, (k) => k.scale);
    final cx = sceneValueExpression(track.keys, (k) => k.x);
    final cy = sceneValueExpression(track.keys, (k) => k.y);
    // The chain's pieces, in order.
    final pieces = StringBuffer()
      // Fit: cover the canvas, centre-crop the overflow —
      // the photo_video fit, so a layer meets the canvas
      // exactly the way the door's stills do.
      ..write('scale=$w:$h:force_original_aspect_ratio=increase,'
          'crop=$w:$h,setsar=1');
    // The person's alpha, restated after the fit (the
    // fit's own format is the photo's; the mask's alpha
    // must survive into the scale and crop).
    if (alpha) pieces.write(',format=rgba');
    // The layer's softness, when any (see the header).
    if (blur > 0) pieces.write(',gblur=sigma=$blur');
    // The camera: the animated growth, then the animated
    // window. In the scale's expressions iw/ih are the
    // fitted layer's size (the canvas), so the layer
    // becomes canvas*zoom. The crop's corner is written
    // WITHOUT iw/ih on purpose: crop reads its iw/ih
    // ONCE at setup (the export builder's verified note,
    // ffmpeg_command_builder.dart's _effectChain) — with
    // the first frame's size, which is the canvas itself,
    // so a corner spelled with iw would freeze at the
    // whole-photo view forever. The scaled size at any
    // moment is exactly canvas*zoom, so the corner is
    // spelled from t alone: centre*(canvas*zoom) -
    // canvas/2 on each axis — the view's centre lands on
    // the frame's centre, exactly as the model's maths
    // promises (proven in pixels by the smoke test).
    pieces.write(",scale=w='iw*($zoom)':h='ih*($zoom)':eval=frame,"
        "crop=$w:$h:x='($cx)*$w*($zoom)-${sceneNumber(w / 2)}'"
        ":y='($cy)*$h*($zoom)-${sceneNumber(h / 2)}',setsar=1");
    return '[$input]$pieces[$outLabel]';
  }

  /// The scene render: the photo at [photoPath] filmed
  /// by [cameraTrack] over [duration] onto the
  /// [canvasWidth]x[canvasHeight] canvas, with the
  /// person layer at [personPath] riding over the
  /// background at [settings]' depth when one was made
  /// (null = the photo moves as one picture), the light
  /// picture at [lightPath] laid over when one was drawn
  /// (null = no light; its kind is [settings]' — the
  /// sweep's picture is drawn twice the canvas wide, the
  /// glow's at the canvas size), and [settings]' colour
  /// look graded over the whole. A silent stereo track
  /// rides along (the photo_video habit), so the scene
  /// clip joins any timeline like a camera clip.
  List<String> buildScene({
    required String photoPath,
    required String? personPath,
    required String? lightPath,
    required SceneSettings settings,
    required MotionTrack cameraTrack,
    required Duration duration,
    required int canvasWidth,
    required int canvasHeight,
    required String outputPath,
  }) {
    // The canvas size as the graph speaks it.
    final w = canvasWidth;
    final h = canvasHeight;
    // The length in seconds, for the loops and the cap.
    final span = _seconds(duration);
    // The scene's length as a bare number, for the
    // sweep's progress expression.
    final spanSeconds = duration.inMilliseconds / 1000;
    // The two layers' tracks: the person rides the
    // camera itself; the background rides it pulled
    // toward rest by the depth's rate. With no person
    // there is only the background, and it rides the
    // camera whole (depth has nothing to separate).
    final hasPerson = personPath != null;
    final backgroundTrack = hasPerson
        ? sceneLayerTrack(cameraTrack, sceneBackgroundRate(settings.depth))
        : cameraTrack;
    // The background's blur: the Focus/Depth decision
    // (models/scene_settings.dart), with the video
    // builder's own full sigma for Focus.
    final blur = sceneBackgroundBlurSigma(
      focusPerson: hasPerson && settings.focusPerson,
      depth: hasPerson ? settings.depth : 0,
      focusSigma: FfmpegCommandBuilder.backgroundBlurSigma(w),
    );

    // The inputs, in order: the photo (the background
    // layer), the person layer when one was made, the
    // light picture when one was drawn, the silent sound.
    final args = <String>['-y'];
    // A still, looped into a stream of exactly the length.
    args.addAll(['-loop', '1', '-t', span, '-i', photoPath]);
    if (hasPerson) {
      args.addAll(['-loop', '1', '-t', span, '-i', personPath]);
    }
    // The light picture's input index (after the photo
    // and the person, when both stand).
    final lightIndex = hasPerson ? 2 : 1;
    if (lightPath != null) {
      args.addAll(['-loop', '1', '-t', span, '-i', lightPath]);
    }
    args.addAll([
      '-f', 'lavfi', '-i',
      'anullsrc=channel_layout=stereo:sample_rate=44100',
    ]);

    // The graph: background layer, person over it when
    // there is one, light over that when one was drawn,
    // the look over the whole, then the shared finish.
    final statements = <String>[];
    statements.add(_layerChain(
      input: '0:v',
      outLabel: 'bg',
      track: backgroundTrack,
      canvasWidth: w,
      canvasHeight: h,
      blur: blur,
      alpha: false,
    ));
    // The picture the light and the look will meet.
    var composed = 'bg';
    if (hasPerson) {
      statements.add(_layerChain(
        input: '1:v',
        outLabel: 'fg',
        track: cameraTrack,
        canvasWidth: w,
        canvasHeight: h,
        blur: 0,
        alpha: true,
      ));
      statements.add('[bg][fg]overlay=0:0:shortest=1[comp]');
      composed = 'comp';
    }
    if (lightPath != null) {
      // The light's placement: the sweep's wide picture
      // crosses the frame once over the scene (its
      // progress eased in-out, the model's own easing
      // maths as an expression); the glow rests centred.
      final String placement;
      if (settings.light == SceneLightKind.goldenSweep) {
        // The eased crossing progress over the span.
        final u = '(t/${sceneNumber(spanSeconds)})';
        final e = sceneEasingExpression(Easing.easeInOut, u);
        // The picture is twice the canvas wide and its
        // warm band sits at its centre: at x = -1.1
        // canvases the band rests just off the left edge;
        // at x = +0.2 canvases just off the right — the
        // travel between them is the crossing.
        placement = "overlay=x='-$w*1.1+$w*1.3*($e)':y=0:shortest=1";
      } else {
        // The glow's picture is the canvas's own size and
        // rests where it was drawn.
        placement = 'overlay=0:0:shortest=1';
      }
      statements.add('[$composed][$lightIndex:v]$placement[lit]');
      composed = 'lit';
    }
    // The look, then the finish every export ends with:
    // 30 frames a second, the delivery pixel format.
    final grade = gradeChain(settings.grade);
    statements.add(
      '[$composed]${grade.isEmpty ? '' : '$grade,'}'
      'fps=30,format=yuv420p[vout]',
    );

    // The silent sound's input index: it rides last,
    // after the photo, the person (when one stands) and
    // the light (when one was drawn).
    final audioIndex =
        1 + (hasPerson ? 1 : 0) + (lightPath != null ? 1 : 0);
    args
      ..addAll(['-filter_complex', statements.join(';')])
      ..addAll(['-map', '[vout]'])
      // The silent sound.
      ..addAll(['-map', '$audioIndex:a'])
      // The bake family's encoder settings (the cutout /
      // photo_video family: H.264 veryfast at crf 18, AAC
      // for the sound) — a baked project source should not
      // be the weak link in a later export.
      ..addAll(['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18'])
      ..addAll(['-c:a', 'aac', '-b:a', '128k'])
      // Exactly the chosen length, whatever the looped
      // sources would run to.
      ..addAll(['-t', span])
      // Fast start, like every file the app writes.
      ..addAll(['-movflags', '+faststart'])
      ..add(outputPath);
    return args;
  }
}
