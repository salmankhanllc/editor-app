// photo_video_builder.dart — builds the ONE ffmpeg command that
// turns a single photo into a short silent MP4: the still clip
// the Photo to Video door starts a new project with.
//
// Like the other builders this class is pure Dart: it only
// produces the argument list, so it is unit-tested exactly.
//
// The canvas choice: the photo's shape is bucketed to the
// NEAREST of the app's three fixed canvases, by aspect ratio —
// the boundaries are the geometric means of the neighbouring
// shapes (9:16 = 0.5625, 1:1 = 1.0, 16:9 ≈ 1.7778), so a photo
// lands on the canvas its shape is closest to:
//   * width/height < 0.75  → portrait 9:16
//   * width/height > 4/3   → landscape 16:9
//   * in between           → square 1:1 (the near-square photos)
// The still is then rendered at exactly the size a project with
// that canvas exports at 1080p (Project.canvasSize), so the
// clip fills its new project's frame exactly — no bars, no
// second scaling at export time.
//
// The camera-move choice (wave 45 widened wave 17's pair):
// Still holds the photo; Zoom in grows it to about 130% over
// the clip — the very same animated scale + centre-crop maths
// the video builder composes for the clip Slow Zoom effect
// (ffmpeg_command_builder.dart's _effectChain), applied here
// to the canvas-sized still; Zoom out is that growth run
// backwards (the still starts at 130% and settles to 100%
// behind the same centred crop — its corner spelled from
// t and the canvas alone, never crop's setup-latched
// defaults, so the window stays centred at every moment
// (see _centredZoomCrop) — and the window over the picture
// widens — the crop window growing, composed through the
// scale because ffmpeg's crop filter fixes its w/h when the
// graph is configured: 't' is refused in those expressions,
// measured on the real binary). The four pans pre-scale the
// still to 130% and slide a canvas-sized crop window across
// it with animated x/y (crop DOES evaluate x/y per frame —
// also measured on the real binary, frames sampled at both
// ends of the travel in the smoke tests).
//
// The sound: a silent stereo track is generated alongside, so
// the clip carries audio like a camera video does and joins
// any timeline without special handling (its Clip is created
// with hasAudio = true).

import '../models/project.dart';

/// How the photo moves inside its video: the camera moves
/// the sheet offers, in the sheet's order. The pans name the
/// direction the CAMERA travels over the photo (a Pan right
/// starts on the photo's left side and ends on its right
/// side — the picture itself appears to slide the other way,
/// the way a real camera pan reads).
enum PhotoVideoMovement {
  // The photo simply holds for the whole length.
  still('Still'),

  // The photo grows slowly to about 130% over the length —
  // wave 17's Slow Zoom, renamed on the chips to "Zoom in"
  // when wave 45 gave it its mirror. The value keeps its
  // wave-17 name so the sheet's chip keys (and every test
  // that addresses them) stay exactly what they were.
  slowZoom('Zoom in'),

  // The mirror of Zoom in: the photo starts at about 130%
  // and settles back to exactly filling the frame.
  zoomOut('Zoom out'),

  // The camera travels left across the enlarged still:
  // the crop window starts at the still's right edge and
  // ends at its left edge.
  panLeft('Pan left'),

  // The camera travels right across the enlarged still:
  // the crop window starts at its left edge and ends at
  // its right edge.
  panRight('Pan right'),

  // The camera travels up the enlarged still: the crop
  // window starts at the still's bottom edge and ends at
  // its top edge.
  panUp('Pan up'),

  // The camera travels down the enlarged still: the crop
  // window starts at its top edge and ends at its bottom
  // edge.
  panDown('Pan down');

  const PhotoVideoMovement(this.label);

  /// The plain-words name the choice chips show.
  final String label;
}

/// The canvas a photo of [sourceWidth]×[sourceHeight] is
/// bucketed to (see the file header for the boundaries). An
/// unknown size (0 on either side — a photo whose size could
/// not be read) buckets to portrait 9:16, the phone-photo shape
/// and the app's own default canvas.
CanvasPreset photoVideoCanvasFor(int sourceWidth, int sourceHeight) {
  // No readable size: the phone-photo default.
  if (sourceWidth <= 0 || sourceHeight <= 0) {
    return CanvasPreset.portrait916;
  }
  // The photo's aspect ratio (width over height).
  final ratio = sourceWidth / sourceHeight;
  // Clearly tall: the portrait canvas.
  if (ratio < 0.75) return CanvasPreset.portrait916;
  // Clearly wide: the landscape canvas.
  if (ratio > 4 / 3) return CanvasPreset.landscape169;
  // Near-square: the square canvas.
  return CanvasPreset.square11;
}

/// The frame size a photo-video is rendered at for [canvas]:
/// the size a project with that canvas exports at 1080p, read
/// from the project model itself so the two can never drift.
({int width, int height}) photoVideoCanvasSize(CanvasPreset canvas) {
  return Project(
    clips: const [],
    canvas: canvas,
    quality: ExportQuality.p1080,
  ).canvasSize();
}

class PhotoVideoCommandBuilder {
  // The builder is stateless — one const instance serves everyone.
  const PhotoVideoCommandBuilder();

  // Formats a Duration as seconds with milliseconds, the way
  // ffmpeg expects it — the video builder's own seconds()
  // format, so every command in the app speaks alike.
  static String _seconds(Duration d) =>
      (d.inMilliseconds / 1000).toStringAsFixed(3);

  // Formats a plain number for an ffmpeg expression: at
  // most six decimals, padding zeros stripped, never "-0"
  // — the scene builder's sceneNumber habit, so float dust
  // never reaches a command.
  static String _plain(double value) {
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

  // The centred window over one of the animated zoom
  // scales: the crop that brings the grown (Zoom in) or
  // shrinking (Zoom out) still back to exactly the canvas,
  // centred on the picture's middle at every moment.
  // [zoom] is the scale's growth expression over t. The
  // corner is spelled from t and the canvas alone —
  // centre*(canvas*zoom) - canvas/2 — never left to crop's
  // defaults: those read crop's iw/ih ONCE when the graph
  // is configured (with the canvas size itself), so a
  // default corner froze at the first frame's geometry
  // and Zoom in anchored at the scaled frame's top-left,
  // the picture drifting toward the bottom-right as it
  // grew (measured on the real binary: a centre marker
  // wandered +46/+26 px over a 320x180 render). This is
  // the wave-79 scene camera's proven spelling, shared by
  // both zoom directions here.
  String _centredZoomCrop(
    String zoom,
    ({int width, int height}) canvasSize,
  ) {
    // The canvas size as the graph speaks it.
    final w = canvasSize.width;
    final h = canvasSize.height;
    return 'crop=$w:$h'
        ":x='0.5*$w*($zoom)-${_plain(w / 2)}'"
        ":y='0.5*$h*($zoom)-${_plain(h / 2)}',setsar=1";
  }

  // Builds the full ffmpeg argument list for rendering the
  // photo at [photoPath] as a silent MP4 of [length] at
  // [outputPath], on the [canvasSize] frame, with [movement].
  List<String> build({
    required String photoPath,
    required Duration length,
    required PhotoVideoMovement movement,
    required ({int width, int height}) canvasSize,
    required String outputPath,
  }) {
    // The length in seconds, for the loop, the zoom span and
    // the output cap.
    final span = _seconds(length);
    // The video chain: the photo first fitted to the canvas
    // whole-frame (cover-scale + centre-crop, square pixels) —
    // then, for Slow Zoom, the animated growth over the span
    // and the centred crop back to the canvas (the clip
    // Slow Zoom's exact maths; the crop's corner spelled
    // from t — see _centredZoomCrop) — then the shared frame
    // rate and pixel format every export in the app ends with.
    final chain = StringBuffer(
      '[0:v]scale=${canvasSize.width}:${canvasSize.height}'
      ':force_original_aspect_ratio=increase'
      ',crop=${canvasSize.width}:${canvasSize.height},setsar=1',
    );
    if (movement == PhotoVideoMovement.slowZoom) {
      chain.write(
        ",scale=w='iw*(1+0.3*t/$span)':h='ih*(1+0.3*t/$span)'"
        ':eval=frame'
        ',${_centredZoomCrop('1+0.3*t/$span', canvasSize)}',
      );
    } else if (movement == PhotoVideoMovement.zoomOut) {
      // Zoom out: Zoom in's growth run backwards — the scale
      // factor starts at 1.3 and falls to 1.0 over the span,
      // behind the same centred crop (its corner spelled
      // from t — see _centredZoomCrop), so the window the
      // crop cuts out of the picture grows from 1/1.3 of the
      // photo to the whole photo.
      chain.write(
        ",scale=w='iw*(1.3-0.3*t/$span)':h='ih*(1.3-0.3*t/$span)'"
        ':eval=frame'
        ',${_centredZoomCrop('1.3-0.3*t/$span', canvasSize)}',
      );
    } else if (movement != PhotoVideoMovement.still) {
      // A pan: the still is first grown to 130% (the same
      // growth Zoom in ends at), then a canvas-sized crop
      // window slides across it — x (or y) animated over the
      // span, the other axis held at the middle. In crop's
      // expressions iw/ih are the enlarged still and ow/oh
      // the window, so (iw-ow) is the whole travel.
      final wide = (canvasSize.width * 1.3).round();
      final tall = (canvasSize.height * 1.3).round();
      chain.write(',scale=$wide:$tall');
      // The window's animated corner, per direction (see the
      // enum for the travel each name promises).
      final (x, y) = switch (movement) {
        // Travel left: start flush right, end flush left.
        PhotoVideoMovement.panLeft =>
          ("(iw-ow)*(1-t/$span)", '(ih-oh)/2'),
        // Travel right: start flush left, end flush right.
        PhotoVideoMovement.panRight => ("(iw-ow)*t/$span", '(ih-oh)/2'),
        // Travel up: start flush bottom, end flush top.
        PhotoVideoMovement.panUp =>
          ('(iw-ow)/2', "(ih-oh)*(1-t/$span)"),
        // Travel down: start flush top, end flush bottom.
        PhotoVideoMovement.panDown => ('(iw-ow)/2', "(ih-oh)*t/$span"),
        // The still and zoom branches never reach this code.
        _ => ('(iw-ow)/2', '(ih-oh)/2'),
      };
      chain.write(
        ',crop=${canvasSize.width}:${canvasSize.height}'
        ":x='$x':y='$y',setsar=1",
      );
    }
    chain.write(',fps=30,format=yuv420p[vout]');

    return [
      '-y',
      // The photo, looped into a stream of exactly the length.
      '-loop', '1', '-t', span, '-i', photoPath,
      // The silent sound: an endless null source (the output
      // cap below gives it the video's length).
      '-f', 'lavfi', '-i',
      'anullsrc=channel_layout=stereo:sample_rate=44100',
      '-filter_complex', chain.toString(),
      '-map', '[vout]',
      '-map', '1:a',
      // The export encoder settings the video exports use at
      // 1080p (libx264, veryfast, crf 18), AAC for the sound.
      '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18',
      '-c:a', 'aac', '-b:a', '128k',
      // The output is exactly the chosen length, whatever the
      // silent source would run to.
      '-t', span,
      outputPath,
    ];
  }
}
