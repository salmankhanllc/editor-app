// wave91_face_track_test.dart — WAVE 91: the
// Follow-Face crop path (engine/face_track.dart)
// and its spelling in the command builder.
//
// The path's promises, pinned: a jittering detector
// reading becomes a gliding window (few keyframes,
// small travel); a move smaller than the deadband
// buys NO keyframes; the window never leaves the
// source (edge clamps); a gap with no face is
// travelled through, not frozen on; the pan never
// exceeds its speed cap even when the face
// teleports; and a source with no pan room — or no
// face anywhere — answers no path at all. In the
// builder: one crop at the head of the segment
// chain with its x spelled over t, and a multi-clip
// build refuses a follow crop like it refuses a
// zoom.

import 'package:editor/engine/face_track.dart';
import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

// Samples every half second over [seconds], the
// centre read from [centreAt] (null = no face).
List<FaceTrackSample> samplesFor(
  double seconds,
  double? Function(double t) centreAt,
) {
  final samples = <FaceTrackSample>[];
  for (var t = 0.0; t <= seconds; t += 0.5) {
    samples.add(
      FaceTrackSample(
        at: Duration(milliseconds: (t * 1000).round()),
        centreX: centreAt(t),
      ),
    );
  }
  return samples;
}

void main() {
  group('followCropSize', () {
    test('a landscape source: full height, 9/16 across, evened', () {
      // 1080 * 9/16 = 607.5, floored then evened.
      expect(followCropSize(1920, 1080), (width: 606, height: 1080));
      // 720 * 9/16 = 405, evened to 404.
      expect(followCropSize(1280, 720), (width: 404, height: 720));
    });

    test('no pan room answers null', () {
      // A tall source: the window would span the
      // whole width.
      expect(followCropSize(720, 1280), isNull);
      // A square source: 100 * 9/16 = 56 < 100 — this
      // one HAS room (the window is narrower than the
      // frame), so it answers a size.
      expect(followCropSize(100, 100), (width: 56, height: 100));
      // Degenerate sizes answer null.
      expect(followCropSize(0, 1080), isNull);
      expect(followCropSize(1920, 0), isNull);
    });
  });

  group('buildFollowCropPath', () {
    // The 1920x1080 stage: crop 606 wide, max left
    // edge 1314, a centre-0.5 face rests at 657.
    FollowCropPath? pathFor(double? Function(double t) centreAt) {
      return buildFollowCropPath(
        samples: samplesFor(10, centreAt),
        sourceWidth: 1920,
        sourceHeight: 1080,
        span: const Duration(seconds: 10),
      );
    }

    test('no face in any frame answers null', () {
      expect(pathFor((_) => null), isNull);
    });

    test('jitter in, glide out: few keyframes, small travel', () {
      // The detector's centre breathing ±0.01 of the
      // frame (±19 px) around the middle, every
      // sample flipping side.
      var flip = false;
      final path = pathFor((_) {
        flip = !flip;
        return flip ? 0.51 : 0.49;
      })!;
      // The window barely buys keyframes for noise…
      expect(path.keys.length, lessThanOrEqualTo(3));
      // …and never wanders far from the resting place.
      for (var t = 0.0; t <= 10; t += 0.5) {
        final x = path.xAt(Duration(milliseconds: (t * 1000).round()));
        expect((x - 657).abs(), lessThan(20), reason: 'x at $t: $x');
      }
    });

    test('a move inside the deadband buys no keyframes', () {
      // A slow drift of 0.005 of the frame (9.6 px —
      // under the 19.2 px deadband) across the whole
      // moment.
      final path = pathFor((t) => 0.5 + 0.005 * (t / 10))!;
      // Only the covering pair stands: the start and
      // the span's end. No intermediate keyframe was
      // bought by a sub-deadband move.
      expect(path.keys.length, 2);
      expect(path.keys.first.at, Duration.zero);
      expect(path.keys.last.at, const Duration(seconds: 10));
    });

    test('the window clamps at the frame\u2019s edges', () {
      // A face hard against the left edge: the window
      // rests at 0, never negative.
      final left = pathFor((_) => 0.0)!;
      for (var t = 0.0; t <= 10; t += 1) {
        expect(left.xAt(Duration(seconds: t.round())), 0);
      }
      // A face hard against the right edge: the
      // window rests at the max left, never past it.
      final right = pathFor((_) => 1.0)!;
      for (var t = 0.0; t <= 10; t += 1) {
        expect(right.xAt(Duration(seconds: t.round())), 1314);
      }
    });

    test('a gap with no face is travelled through', () {
      // The face stands left, vanishes for four
      // seconds, and reappears right: the window
      // keeps moving through the gap on the line
      // between the two readings.
      final path = pathFor((t) {
        if (t < 4) return 0.3;
        if (t < 8) return null;
        return 0.7;
      })!;
      final early = path.xAt(const Duration(seconds: 2));
      final midGap = path.xAt(const Duration(seconds: 6));
      final late = path.xAt(const Duration(seconds: 9));
      // Well on its way by mid-gap — not frozen at
      // the last sighting, not teleported to the
      // next.
      expect(midGap, greaterThan(early + 100));
      expect(midGap, lessThan(late - 50));
      expect(late, greaterThan(900));
    });

    test('a teleporting face is arrived at by a capped glide', () {
      // The face jumps from 0.1 to 0.9 at 5 s (a cut
      // inside the moment): the window chases at the
      // cap — 0.35 of the width per second — and
      // still arrives.
      final path = pathFor((t) => t < 5 ? 0.1 : 0.9)!;
      var previous = path.xAt(Duration.zero);
      for (var ms = 100; ms <= 12000; ms += 100) {
        final x = path.xAt(Duration(milliseconds: ms));
        final speed = (x - previous).abs() / 0.1;
        expect(
          speed,
          lessThan(0.35 * 1920 * 1.05),
          reason: 'pan speed at ${ms}ms: $speed px/s',
        );
        previous = x;
      }
      // Arrived (at the clamped target, 1314) well
      // before the end.
      expect(path.xAt(const Duration(seconds: 10)), greaterThan(1300));
    });

    test('the keyframes cover the whole span', () {
      final path = pathFor((_) => 0.5)!;
      expect(path.keys.first.at, Duration.zero);
      expect(path.keys.last.at, const Duration(seconds: 10));
      expect(path.cropY, 0);
      expect(path.cropWidth, 606);
      expect(path.cropHeight, 1080);
    });
  });

  group('the builder\u2019s follow crop', () {
    // A one-clip project on a 1920x1080 source.
    Project oneClip() {
      return Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p1080,
        clips: const [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 12),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 12),
            sourceWidth: 1920,
            sourceHeight: 1080,
          ),
        ],
      );
    }

    // The export's filter graph, from the built args.
    String graphOf(List<String> args) =>
        args[args.indexOf('-filter_complex') + 1];

    test('one crop at the chain\u2019s head, x spelled over t', () {
      final args = FfmpegCommandBuilder().build(
        project: oneClip(),
        outputPath: '/out.mp4',
        followCrop: const ClipFollowCrop(
          width: 606,
          height: 1080,
          y: 0,
          keys: [
            (atSeconds: 0, x: 100),
            (atSeconds: 6, x: 700),
            (atSeconds: 12, x: 1300),
          ],
        ),
      );
      final graph = graphOf(args);
      // The crop opens the graph, reading the raw
      // input, writing the followed stream the fit
      // then reads. Its x stands quoted (the
      // expression's commas are not argument
      // separators) with the spans nested inside.
      expect(
        graph,
        startsWith("[0:v]crop=w=606:h=1080:x='if(lt(t,6),"),
      );
      expect(graph, contains('[fc0];[fc0]scale='));
      // Both spans stand in the nested ifs.
      expect(graph, contains('if(lt(t,12),'));
    });

    test('no follow crop: no crop statement, the standing chain', () {
      final args = FfmpegCommandBuilder().build(
        project: oneClip(),
        outputPath: '/out.mp4',
      );
      final graph = graphOf(args);
      expect(graph, isNot(contains('[fc0]')));
      expect(graph, startsWith('[0:v]scale='));
    });

    test('a single keyframe spells a constant x', () {
      const crop = ClipFollowCrop(
        width: 606,
        height: 1080,
        y: 0,
        keys: [(atSeconds: 0, x: 250)],
      );
      expect(crop.xExpression, '250');
    });

    test('a multi-clip build refuses a follow crop', () {
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p1080,
        clips: const [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 2),
            sourceWidth: 1920,
            sourceHeight: 1080,
          ),
          Clip(
            id: 'b',
            sourcePath: '/videos/b.mp4',
            fileName: 'b.mp4',
            sourceDuration: Duration(seconds: 12),
            trimStart: Duration(seconds: 1),
            trimEnd: Duration(seconds: 4),
            sourceWidth: 1280,
            sourceHeight: 720,
            hasAudio: false,
          ),
        ],
      );
      expect(
        () => FfmpegCommandBuilder().build(
          project: project,
          outputPath: '/out.mp4',
          followCrop: const ClipFollowCrop(
            width: 606,
            height: 1080,
            y: 0,
            keys: [(atSeconds: 0, x: 0)],
          ),
        ),
        throwsArgumentError,
      );
    });
  });
}
