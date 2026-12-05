// photo_video_test.dart — the Photo to Video door's pure
// pieces, unit-tested exactly: the canvas bucketing (nearest
// of the three app canvases by aspect ratio), the render sizes,
// the command builder's argument list for Still and every
// camera move (wave 45 added Zoom out and the four pans to
// wave 17's Still / Zoom in pair), the moves' chip labels,
// and the name a photo-to-video takes from its photo.

import 'package:editor/engine/photo_video_builder.dart';
import 'package:editor/engine/photo_video_service.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('canvas bucketing', () {
    test('tall photos go portrait, wide photos go landscape', () {
      // A phone portrait and a landscape still.
      expect(photoVideoCanvasFor(1000, 2000), CanvasPreset.portrait916);
      expect(photoVideoCanvasFor(2000, 1000), CanvasPreset.landscape169);
    });

    test('near-square photos go square', () {
      // Exactly square, and both sides of square within the
      // near-square band (0.75 … 4/3).
      expect(photoVideoCanvasFor(1000, 1000), CanvasPreset.square11);
      expect(photoVideoCanvasFor(800, 1000), CanvasPreset.square11);
      expect(photoVideoCanvasFor(1300, 1000), CanvasPreset.square11);
    });

    test('the boundaries are the geometric means', () {
      // Just under 0.75 is portrait; just over 4/3 is landscape.
      expect(photoVideoCanvasFor(749, 1000), CanvasPreset.portrait916);
      expect(photoVideoCanvasFor(1334, 1000), CanvasPreset.landscape169);
    });

    test('an unknown size buckets to the portrait default', () {
      expect(photoVideoCanvasFor(0, 0), CanvasPreset.portrait916);
      expect(photoVideoCanvasFor(0, 1200), CanvasPreset.portrait916);
    });

    test('render sizes are the canvases at 1080p', () {
      // The still is rendered at the very size its project
      // exports at, so it fills the frame exactly.
      expect(photoVideoCanvasSize(CanvasPreset.portrait916),
          (width: 1080, height: 1920));
      expect(photoVideoCanvasSize(CanvasPreset.landscape169),
          (width: 1920, height: 1080));
      expect(photoVideoCanvasSize(CanvasPreset.square11),
          (width: 1080, height: 1080));
    });
  });

  group('photo video command builder', () {
    // The builder under test (stateless).
    const builder = PhotoVideoCommandBuilder();

    test('a Still render loops the photo and adds silent sound', () {
      // 5 seconds, portrait canvas.
      final args = builder.build(
        photoPath: '/photos/a.jpg',
        length: const Duration(seconds: 5),
        movement: PhotoVideoMovement.still,
        canvasSize: (width: 1080, height: 1920),
        outputPath: '/out.mp4',
      );
      // The inputs: the looped photo, then the silent source.
      expect(args.sublist(0, 9), [
        '-y', '-loop', '1', '-t', '5.000', '-i', '/photos/a.jpg',
        '-f', 'lavfi',
      ]);
      expect(args, contains('anullsrc=channel_layout=stereo:sample_rate=44100'));
      // The graph fits the photo to the canvas, nothing moves.
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(
        graph,
        '[0:v]scale=1080:1920:force_original_aspect_ratio=increase'
        ',crop=1080:1920,setsar=1,fps=30,format=yuv420p[vout]',
      );
      // Both streams mapped, the export encoder settings, and
      // the output capped at the length.
      expect(args, containsAllInOrder(['-map', '[vout]', '-map', '1:a']));
      expect(args, containsAllInOrder(['-c:v', 'libx264', '-crf', '18']));
      expect(args.sublist(args.length - 3), ['-t', '5.000', '/out.mp4']);
    });

    test('Slow Zoom reuses the clip Slow Zoom maths over the span', () {
      // 10 seconds: the growth expression spans the whole clip,
      // growing to 130% — the video builder's own expression.
      final args = builder.build(
        photoPath: '/photos/a.jpg',
        length: const Duration(seconds: 10),
        movement: PhotoVideoMovement.slowZoom,
        canvasSize: (width: 1080, height: 1920),
        outputPath: '/out.mp4',
      );
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(
        graph,
        contains(",scale=w='iw*(1+0.3*t/10.000)':h='ih*(1+0.3*t/10.000)'"
            ':eval=frame,crop=1080:1920'
            ":x='0.5*1080*(1+0.3*t/10.000)-540'"
            ":y='0.5*1920*(1+0.3*t/10.000)-960',setsar=1"),
      );
    });

    // The graph a 5-second portrait render of [movement]
    // builds — the wave-45 pins below read it.
    String graphFor(PhotoVideoMovement movement) {
      final args = builder.build(
        photoPath: '/photos/a.jpg',
        length: const Duration(seconds: 5),
        movement: movement,
        canvasSize: (width: 1080, height: 1920),
        outputPath: '/out.mp4',
      );
      return args[args.indexOf('-filter_complex') + 1];
    }

    test('Zoom out is Zoom in run backwards over the span', () {
      // The scale factor starts at 1.3 and falls to 1.0 behind
      // the same centred crop (its corner spelled from t, so
      // the window stays centred as it widens) — the full
      // graph, pinned exactly.
      expect(
        graphFor(PhotoVideoMovement.zoomOut),
        '[0:v]scale=1080:1920:force_original_aspect_ratio=increase'
        ',crop=1080:1920,setsar=1'
        ",scale=w='iw*(1.3-0.3*t/5.000)':h='ih*(1.3-0.3*t/5.000)'"
        ':eval=frame,crop=1080:1920'
        ":x='0.5*1080*(1.3-0.3*t/5.000)-540'"
        ":y='0.5*1920*(1.3-0.3*t/5.000)-960',setsar=1"
        ',fps=30,format=yuv420p[vout]',
      );
    });

    test('the pans pre-scale to 130% and slide the crop window', () {
      // The shared head of every pan graph: fit, then grow to
      // 130% (1404×2496 for the portrait canvas).
      const head = '[0:v]scale=1080:1920'
          ':force_original_aspect_ratio=increase'
          ',crop=1080:1920,setsar=1,scale=1404:2496';
      const tail = ',fps=30,format=yuv420p[vout]';
      // Pan right: x travels 0 → the whole spare width, y held
      // at the middle.
      expect(
        graphFor(PhotoVideoMovement.panRight),
        "$head,crop=1080:1920:x='(iw-ow)*t/5.000':y='(ih-oh)/2'"
        ',setsar=1$tail',
      );
      // Pan left: the same travel run backwards.
      expect(
        graphFor(PhotoVideoMovement.panLeft),
        "$head,crop=1080:1920:x='(iw-ow)*(1-t/5.000)':y='(ih-oh)/2'"
        ',setsar=1$tail',
      );
      // Pan down: y travels 0 → the whole spare height, x held
      // at the middle.
      expect(
        graphFor(PhotoVideoMovement.panDown),
        "$head,crop=1080:1920:x='(iw-ow)/2':y='(ih-oh)*t/5.000'"
        ',setsar=1$tail',
      );
      // Pan up: the same travel run backwards.
      expect(
        graphFor(PhotoVideoMovement.panUp),
        "$head,crop=1080:1920:x='(iw-ow)/2':y='(ih-oh)*(1-t/5.000)'"
        ',setsar=1$tail',
      );
    });

    test('the seven camera moves carry the sheet\'s exact labels', () {
      // The chips' words, in the sheet's order — the panel
      // contract ("Camera move" + these seven).
      expect(
        PhotoVideoMovement.values.map((m) => m.label).toList(),
        [
          'Still',
          'Zoom in',
          'Zoom out',
          'Pan left',
          'Pan right',
          'Pan up',
          'Pan down',
        ],
      );
    });
  });

  group('photo video base name', () {
    test('the name comes from the photo, without its extension', () {
      expect(photoVideoBaseName('/photos/IMG_2041.jpg'), 'IMG_2041');
      expect(photoVideoBaseName('/photos/my holiday.png'), 'my holiday');
    });

    test('unsafe characters become underscores', () {
      expect(photoVideoBaseName('/photos/a!b@c.jpg'), 'a_b_c');
    });

    test('a nameless path falls back to Photo', () {
      expect(photoVideoBaseName('/photos/'), 'Photo');
    });
  });
}
