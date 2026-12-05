// scene_settings.dart — 3D Photo Scene (wave 79): the
// user's choices for turning one photo into a cinematic
// moving scene, and every pure decision the bake makes
// from them — the camera presets written as keyframe
// tracks, the legal framing box every camera key is
// clamped into, the rate the background layer travels at
// for a given depth, the four style bundles, and the
// feature's limits in plain words.
//
// The feature, in one paragraph (the Dinoctor shape,
// ANALYSIS-dinoctor.md): the photo is split — when the
// phone's person reader (wave 73) finds someone — into a
// person layer over the scene itself; ONE camera move is
// applied to the whole scene through the app's own
// keyframe system (models/motion_track.dart: a camera
// key is a centre + a zoom, the track's x/y/scale read as
// the camera's), the background layer travelling slower
// than the person when Depth asks for it, so a push-in
// feels three-dimensional instead of a flat scale; a
// Focus toggle keeps the person sharp over a blurred
// scene; an animated light and a colour look finish it.
// The bake is engine/scene_service.dart; the commands
// are engine/scene_command.dart; the sheet is
// ui/scene_sheet.dart.
//
// The honesty lines, stated plainly (the fence law: a
// cap is spoken, never silent):
//   * Depth comes from LAYER ORDER — the person in
//     front, the scene behind — never from a depth
//     estimate of the photo. There is no depth reading
//     on the phone (ML Kit has none); the sheet says so.
//   * The camera can only travel INSIDE the photo: a
//     zoom runs from the whole photo (1x) to
//     [sceneMaxZoom] (2.5x) in, and every view's centre
//     is clamped so the frame never reaches past the
//     photo's edges — there is nothing outside the photo
//     to pull back to.
//   * A scene is at most [sceneMaxDuration] long (the
//     photo clip's used part, or the door's chosen
//     length); the bake is one command, but an unbounded
//     still would make an unbounded file.
//   * Small photos soften when the camera pushes in:
//     the scene renders at the canvas size, and a photo
//     smaller than [sceneRecommendedLongSide] on its
//     long side is upscaled into it. The sheet prints
//     the photo's own size next to that advice.

import 'motion_track.dart';

/// The camera's one-tap moves, in the sheet's order.
/// Each is a whole keyframe track written in one tap
/// (see [scenePresetTrack]) — the named-Moves habit the
/// titles and stickers already speak.
enum SceneCameraPreset {
  // Pushes steadily in toward the view's centre.
  slowPush('Slow Push'),

  // Starts pushed in and settles back to the whole photo.
  pullBack('Pull Back'),

  // The camera travels left across the photo (its window
  // starts at the photo's right side and ends at its
  // left — the photo_video pans' own reading).
  panLeft('Pan Left'),

  // The camera travels right across the photo.
  panRight('Pan Right'),

  // A slow push with a gentle drift up and to the left —
  // the documentary drift the move is named for.
  kenBurns('Ken Burns');

  const SceneCameraPreset(this.label);

  /// The plain-words name the sheet's chips show.
  final String label;
}

/// The animated light laid over the scene.
enum SceneLightKind {
  // No light: the scene as the photo and the look give it.
  none('No light'),

  // A warm band of light that crosses the scene once,
  // over the scene's whole length, eased at both ends.
  goldenSweep('Golden Sweep'),

  // A steady warm glow resting over the scene's centre.
  warmGlow('Warm Glow');

  const SceneLightKind(this.label);

  /// The plain-words name the sheet's choices show.
  final String label;
}

/// The colour look graded over the finished scene. The
/// filter spellings live in engine/scene_command.dart
/// (the photo stack's own filters: eq, colorbalance,
/// noise, vignette — see models/photo_colour.dart).
enum SceneGrade {
  // The photo's own colours, untouched.
  none('No look'),

  // A muted, slightly grained factual look.
  documentary('Documentary'),

  // Warm, saturated, softly darkened corners.
  goldenHour('Golden Hour'),

  // Black and white, contrasty, heavy corners and grain.
  noir('Noir'),

  // A small lift of contrast and colour, nothing more.
  clean('Clean');

  const SceneGrade(this.label);

  /// The plain-words name the sheet's chips show.
  final String label;
}

/// The four one-tap styles. A style is NOT a black box:
/// it is a bundle of the very settings below (see
/// [sceneStyleSettings]) — tapping one writes its values
/// into the controls, and every control stays free to be
/// changed afterwards, which returns the sheet to no
/// style at all.
enum SceneStyle {
  // Muted grade, a gentle push, depth and focus on.
  documentary('Documentary'),

  // Warm grade, a drifting camera, the golden sweep.
  goldenHour('Golden Hour'),

  // Black-and-white grade, a slow push, no light.
  noir('Noir'),

  // A clean lift, a gentle pull back, a steady glow.
  clean('Clean');

  const SceneStyle(this.label);

  /// The plain-words name the sheet's chips show.
  final String label;
}

/// The user's scene choices, as the sheet collects them
/// and the bake reads them. A plain value: a scene is a
/// one-shot bake (its result is a new clip), so — like
/// the cutout's choices — it is not stored anywhere.
class SceneSettings {
  /// The one-tap camera move, used while [cameraTrack]
  /// is null.
  final SceneCameraPreset cameraPreset;

  /// How far the preset camera travels, 0.0–1.0 (the
  /// sheet's Strength slider; see [scenePresetTrack] for
  /// the travel it buys).
  final double strength;

  /// The user's own recorded camera track (the sheet's
  /// "My keyframes" mode), or null while a preset drives
  /// the camera. Its keys are camera views: a key's x/y
  /// is the view's CENTRE as frame fractions, its scale
  /// is the view's zoom (see [clampSceneCameraKey] for
  /// the legal box both are held to).
  final MotionTrack? cameraTrack;

  /// How far the background layer lags the person layer,
  /// 0.0–1.0 (the sheet's Depth slider): 0 moves the
  /// scene as one flat picture; 1 gives the background
  /// its slowest travel (see [sceneBackgroundRate]).
  /// Only means anything when a person layer exists.
  final double depth;

  /// True when the person stays sharp and the scene
  /// behind them is blurred (the app's own background
  /// blur strength). A still softness — NOT an animated
  /// focus pull; the sheet says so. Only means anything
  /// when a person layer exists.
  final bool focusPerson;

  /// The animated light over the scene.
  final SceneLightKind light;

  /// The colour look over the finished scene.
  final SceneGrade grade;

  const SceneSettings({
    this.cameraPreset = SceneCameraPreset.slowPush,
    this.strength = 0.5,
    this.cameraTrack,
    this.depth = 0.5,
    this.focusPerson = false,
    this.light = SceneLightKind.none,
    this.grade = SceneGrade.none,
  });

  /// True while the user's own keyframes drive the camera.
  bool get usesRecordedCamera => cameraTrack != null;

  /// Returns a copy with the given fields replaced.
  /// [clearCameraTrack] is the one way back to a preset
  /// (a plain copyWith cannot express "set to null").
  SceneSettings copyWith({
    SceneCameraPreset? cameraPreset,
    double? strength,
    MotionTrack? cameraTrack,
    bool clearCameraTrack = false,
    double? depth,
    bool? focusPerson,
    SceneLightKind? light,
    SceneGrade? grade,
  }) {
    return SceneSettings(
      cameraPreset: cameraPreset ?? this.cameraPreset,
      strength: strength ?? this.strength,
      cameraTrack: clearCameraTrack ? null : (cameraTrack ?? this.cameraTrack),
      depth: depth ?? this.depth,
      focusPerson: focusPerson ?? this.focusPerson,
      light: light ?? this.light,
      grade: grade ?? this.grade,
    );
  }
}

/// The settings a [style] writes into the controls (see
/// the enum's note: a bundle of real values, nothing
/// hidden). The camera is the style's preset at its own
/// strength; the recorded track is cleared, because a
/// style speaks in presets.
SceneSettings sceneStyleSettings(SceneStyle style) {
  return switch (style) {
    // A gentle push, depth and focus on, no light, the
    // muted grade.
    SceneStyle.documentary => const SceneSettings(
        cameraPreset: SceneCameraPreset.slowPush,
        strength: 0.5,
        depth: 0.6,
        focusPerson: true,
        light: SceneLightKind.none,
        grade: SceneGrade.documentary,
      ),
    // The drifting camera, the sweep over it, depth and
    // focus on, the warm grade.
    SceneStyle.goldenHour => const SceneSettings(
        cameraPreset: SceneCameraPreset.kenBurns,
        strength: 0.5,
        depth: 0.6,
        focusPerson: true,
        light: SceneLightKind.goldenSweep,
        grade: SceneGrade.goldenHour,
      ),
    // A slower push, a little depth, no focus, no light,
    // the black-and-white grade.
    SceneStyle.noir => const SceneSettings(
        cameraPreset: SceneCameraPreset.slowPush,
        strength: 0.35,
        depth: 0.3,
        focusPerson: false,
        light: SceneLightKind.none,
        grade: SceneGrade.noir,
      ),
    // A gentle pull back, a touch of depth, the steady
    // glow, the clean grade.
    SceneStyle.clean => const SceneSettings(
        cameraPreset: SceneCameraPreset.pullBack,
        strength: 0.4,
        depth: 0.2,
        focusPerson: false,
        light: SceneLightKind.warmGlow,
        grade: SceneGrade.clean,
      ),
  };
}

/// The deepest zoom a camera view may ask for: 2.5x into
/// the photo. Past it a phone photo has too few pixels
/// left inside the frame to stay honest.
const double sceneMaxZoom = 2.5;

/// The longest scene the bake accepts: one minute. The
/// sheet refuses a longer ask in words (see the header).
const Duration sceneMaxDuration = Duration(seconds: 60);

/// True when a scene of [duration] may be baked: a real
/// span, no longer than [sceneMaxDuration].
bool sceneDurationAllowed(Duration duration) =>
    duration > Duration.zero && duration <= sceneMaxDuration;

/// The long side a photo wants at least, in pixels, for
/// a push-in to stay crisp: the scenes render at the
/// app's 1080-class canvases, so a photo at least this
/// long on its long side feeds the frame its own pixels.
/// Smaller photos still work — they soften; the sheet
/// prints this as advice, not a block.
const int sceneRecommendedLongSide = 1080;

/// The framing box a zoom allows a view's centre: at
/// zoom [zoom] the visible window is 1/zoom of the
/// photo, so the centre must sit at least half a window
/// (1/(2*zoom)) from every edge — the window then never
/// reaches past the photo. Returns the (min, max) a
/// centre fraction may take on either axis.
({double min, double max}) sceneCentreBox(double zoom) {
  // The half-window at this zoom (a zoom under 1 would
  // show more than the photo — the clamp below holds
  // zooms at 1 or over, so the box is always real).
  final half = 1 / (2 * zoom);
  return (min: half, max: 1 - half);
}

/// One camera key held inside the legal box (see the
/// header): its zoom pinned to 1..[sceneMaxZoom], its
/// centre pinned into [sceneCentreBox] for that zoom.
/// The time and the easing pass through untouched. The
/// box is what makes the render safe: with every key
/// legal, the interpolated views stay legal too (the
/// box's edges bend the safe way under interpolation —
/// engine/scene_command.dart's header shows the maths).
MotionKey clampSceneCameraKey(MotionKey key) {
  // The zoom pinned first: the box is read from it.
  final zoom = key.scale.clamp(1.0, sceneMaxZoom).toDouble();
  // The legal centre span at that zoom.
  final box = sceneCentreBox(zoom);
  return MotionKey(
    t: key.t,
    x: key.x.clamp(box.min, box.max).toDouble(),
    y: key.y.clamp(box.min, box.max).toDouble(),
    scale: zoom,
    easing: key.easing,
  );
}

/// A whole camera track held inside the legal box, key
/// by key (the recorded mode's save, and the bake's own
/// guard — no caller can hand the render an illegal view).
MotionTrack clampSceneCameraTrack(MotionTrack track) {
  return MotionTrack(
    custom: track.custom,
    keys: [for (final key in track.keys) clampSceneCameraKey(key)],
  );
}

/// The travel a preset buys at [strength]: the zoom span
/// of a push (or pull), 0.1 at no strength to 0.6 at
/// full — even the gentlest preset visibly moves, and
/// full strength stays well inside the legal zoom.
double scenePresetTravel(double strength) =>
    0.1 + 0.5 * strength.clamp(0.0, 1.0).toDouble();

/// Writes the keyframe track for a camera [preset] over
/// a scene of [durationSeconds], at [strength] — the
/// named-Moves habit: one tap writes the whole track.
/// Every key passes through [clampSceneCameraKey], so a
/// pan's ends sit exactly at the photo's edges for its
/// zoom. All segments ease in-out (the presets never
/// overshoot — an overshooting camera could leave the
/// photo mid-segment; see clampSceneCameraKey's note).
MotionTrack scenePresetTrack(
  SceneCameraPreset preset, {
  required double strength,
  required double durationSeconds,
}) {
  // The scene's length, pinned at zero (a zero-length
  // scene collapses its keys to t=0, which the sampler's
  // zero-span guard keeps safe — the motion track's own
  // habit).
  final d = durationSeconds < 0 ? 0.0 : durationSeconds;
  // The zoom span this strength buys.
  final travel = scenePresetTravel(strength);
  // One key, clamped on its way into the track.
  MotionKey key(double t, double x, double y, double zoom) =>
      clampSceneCameraKey(MotionKey(
        t: t,
        x: x,
        y: y,
        scale: zoom,
        easing: Easing.easeInOut,
      ));
  return switch (preset) {
    // Push in: centred, from the whole photo to the
    // travelled zoom.
    SceneCameraPreset.slowPush => MotionTrack(keys: [
        key(0, 0.5, 0.5, 1),
        key(d, 0.5, 0.5, 1 + travel),
      ]),
    // Pull back: the same span run backwards — starts
    // pushed in, settles onto the whole photo.
    SceneCameraPreset.pullBack => MotionTrack(keys: [
        key(0, 0.5, 0.5, 1 + travel),
        key(d, 0.5, 0.5, 1),
      ]),
    // Pan left: the camera travels left, so its window
    // starts at the photo's right edge and ends at its
    // left, at a steady modest zoom (three-fifths of the
    // travel — a pan needs less push than a push).
    SceneCameraPreset.panLeft => MotionTrack(keys: [
        key(0, 1, 0.5, 1 + travel * 0.6),
        key(d, 0, 0.5, 1 + travel * 0.6),
      ]),
    // Pan right: the mirror travel.
    SceneCameraPreset.panRight => MotionTrack(keys: [
        key(0, 0, 0.5, 1 + travel * 0.6),
        key(d, 1, 0.5, 1 + travel * 0.6),
      ]),
    // Ken Burns: a push at four-fifths of the travel,
    // drifting up and to the left as it goes.
    SceneCameraPreset.kenBurns => MotionTrack(keys: [
        key(0, 0.5, 0.5, 1),
        key(d, 0.42, 0.44, 1 + travel * 0.8),
      ]),
  };
}

/// The camera track a bake renders for [settings] over
/// a scene of [durationSeconds]: the recorded track when
/// one stands (clamped), else the preset's written track.
MotionTrack sceneCameraTrack(SceneSettings settings, double durationSeconds) {
  // The recorded track wins, held legal.
  final recorded = settings.cameraTrack;
  if (recorded != null) return clampSceneCameraTrack(recorded);
  // The preset's track at the chosen strength.
  return scenePresetTrack(
    settings.cameraPreset,
    strength: settings.strength,
    durationSeconds: durationSeconds,
  );
}

/// The rate the BACKGROUND layer's camera travels at
/// for a Depth of [depth]: 1 (locked to the person) at
/// no depth, down to 0.45 at full depth. The person
/// layer always travels at rate 1 — it is the layer the
/// camera is "with".
double sceneBackgroundRate(double depth) =>
    1 - 0.55 * depth.clamp(0.0, 1.0).toDouble();

/// One layer's camera track: [track] with every key's
/// values pulled toward the resting view (centre, whole
/// photo) by [rate] — the parallax transform. The times
/// and easings pass through untouched, and because the
/// transform is a plain scaling of each key's distance
/// from rest, the sampled travel scales by exactly
/// [rate] at every moment (the interpolation commutes
/// with it). A rate of 1 returns the track unchanged in
/// effect; the person layer is rendered from the track
/// itself, never from a transform.
MotionTrack sceneLayerTrack(MotionTrack track, double rate) {
  return MotionTrack(
    custom: track.custom,
    keys: [
      for (final key in track.keys)
        MotionKey(
          t: key.t,
          x: 0.5 + (key.x - 0.5) * rate,
          y: 0.5 + (key.y - 0.5) * rate,
          scale: 1 + (key.scale - 1) * rate,
          easing: key.easing,
        ),
    ],
  );
}

/// The background blur a scene's background layer wears,
/// as an ffmpeg gblur sigma (0 = no blur filter at all):
/// the Focus choice wears the app's full background
/// blur (the caller passes its sigma in — it is the
/// video builder's own number); without Focus, Depth
/// alone still softens the background a little, growing
/// with the depth, so the person's edges sit cleanly
/// against the layer that lags behind them (a fully
/// sharp lagging background would show the person's
/// baked-in outline ghosting at their edges — the
/// softening is printed in the sheet, not hidden).
int sceneBackgroundBlurSigma({
  required bool focusPerson,
  required double depth,
  required int focusSigma,
}) {
  // Focus: the full spoken blur.
  if (focusPerson) return focusSigma;
  // Depth's own softening: up to a sigma of 8 at full
  // depth, nothing at none.
  return (depth.clamp(0.0, 1.0) * 8).round();
}

/// The limits line the sheet prints BEFORE the bake,
/// composed from the real numbers — the same words for
/// both of the sheet's homes (a picked photo, a clip's
/// frame), with the subject's own duration and size
/// filled in. [hasPerson] is the probe's answer, or null
/// while the probe has not landed: the depth words wait
/// for it rather than guessing.
String sceneLimitsText({
  required Duration duration,
  required int photoWidth,
  required int photoHeight,
  required bool? hasPerson,
}) {
  // The zoom's span, written out (2.5×).
  final zoomText = '${sceneMaxZoom.toStringAsFixed(1)}\u00d7';
  // The length and the spoken cap.
  final base = 'The scene runs ${duration.inSeconds} seconds '
      '(up to ${sceneMaxDuration.inSeconds} at a time). '
      'The camera travels inside the photo only \u2014 zoom '
      'runs from the whole photo to $zoomText in.';
  // The size advice, when the size is known: the photo's
  // own pixels against the recommended long side.
  final size = photoWidth > 0 && photoHeight > 0
      ? ' This photo is $photoWidth\u00d7$photoHeight; '
          '$sceneRecommendedLongSide or more on its long side '
          'stays crispest when the camera pushes in \u2014 smaller '
          'photos soften a little.'
      : '';
  // The depth words, once the probe has answered: layer
  // order, honestly — or the one-picture truth.
  final depth = switch (hasPerson) {
    true => ' Depth comes from the layers \u2014 the person in '
        'front, the scene behind \u2014 not from reading the '
        'photo\u2019s depth.',
    false => ' No person was found in this photo, so the '
        'scene moves as one picture \u2014 Depth and Focus need '
        'a person to work on.',
    null => '',
  };
  return '$base$size$depth';
}

/// The outcome line a finished bake reports (the panel's
/// words under the button, and the door's snackbar): the
/// scene exists, and where it landed — built purely, so
/// the words are unit-tested exactly. [inEditor] is true
/// for the Trim panel's bake (a new clip after the
/// original), false for the door's (a new project).
String sceneOutcomeNote({required bool inEditor}) {
  return inEditor
      ? '3D scene made \u2014 a new clip was added after this one.'
      : '3D scene made \u2014 it is the first clip of your new project.';
}
