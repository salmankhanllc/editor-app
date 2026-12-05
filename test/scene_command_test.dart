// scene_command_test.dart — WAVE 79 command proof: the
// 3D Photo Scene's ffmpeg arguments, spelled exactly —
// the person layer's alphamerge prep, the frame grab,
// and the one render (camera as upscale + animated
// crop, never zoompan; the layers at their own rates;
// the focus blur; the light's placement; the grades),
// plus the expression maths the render's camera runs
// on (the ffmpeg twin of MotionTrack.sample).

import 'package:editor/engine/scene_command.dart';
import 'package:editor/models/motion_track.dart';
import 'package:editor/models/scene_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The builder under test (const, stateless).
  const builder = SceneCommandBuilder();

  // The graph out of a buildScene argument list.
  String graphOf(List<String> args) =>
      args[args.indexOf('-filter_complex') + 1];

  group('the number and easing spellings', () {
    test('sceneNumber trims padding and never prints -0', () {
      expect(sceneNumber(1), '1');
      expect(sceneNumber(1.5), '1.5');
      expect(sceneNumber(1.1575), '1.1575');
      expect(sceneNumber(2.5000001), '2.5');
      expect(sceneNumber(0.0000001), '0');
      expect(sceneNumber(-0.0), '0');
    });

    test('the easings spell Penner, as expressions', () {
      expect(sceneEasingExpression(Easing.linear, 'U'), 'U');
      expect(sceneEasingExpression(Easing.easeIn, 'U'), '(U)*(U)');
      expect(
        sceneEasingExpression(Easing.easeOut, 'U'),
        '(1-(1-U)*(1-U))',
      );
      expect(
        sceneEasingExpression(Easing.easeInOut, 'U'),
        'if(lt(U,0.5),2*(U)*(U),1-pow(-2*U+2,2)/2)',
      );
      expect(
        sceneEasingExpression(Easing.backOut, 'U'),
        contains('2.70158'),
      );
      expect(
        sceneEasingExpression(Easing.bounceOut, 'U'),
        contains('7.5625'),
      );
    });

    test('a value expression is the sampler, spelled out', () {
      // No keys: the resting constant. One key: its value.
      expect(sceneValueExpression(const [], (k) => k.scale), '1');
      expect(
        sceneValueExpression(
          const [MotionKey(t: 0, x: 0.5, y: 0.5, scale: 1.35)],
          (k) => k.scale,
        ),
        '1.35',
      );
      // Two keys, linear: before the first the first
      // holds; inside, the lerp; after, the last holds.
      expect(
        sceneValueExpression(
          const [
            MotionKey(t: 0, x: 0.25, y: 0.5, scale: 1, easing: Easing.linear),
            MotionKey(t: 2, x: 0.75, y: 0.5, scale: 1, easing: Easing.linear),
          ],
          (k) => k.x,
        ),
        'if(lt(t,0),0.25,if(lt(t,2),(0.25+0.5*((t-0)/2)),0.75))',
      );
      // A zero-length segment reads as its end value
      // (no division by zero).
      expect(
        sceneValueExpression(
          const [
            MotionKey(t: 1, x: 0.25, y: 0.5, scale: 1),
            MotionKey(t: 1, x: 0.75, y: 0.5, scale: 1),
          ],
          (k) => k.x,
        ),
        'if(lt(t,1),0.25,if(lt(t,1),0.75,0.75))',
      );
    });
  });

  group('the still commands', () {
    test('the person layer is the cutout alphamerge, standing alone', () {
      expect(
        builder.buildPersonLayer(
          photoPath: 'photo.jpg',
          maskPath: 'mask.png',
          photoWidth: 800,
          photoHeight: 600,
          outputPath: 'person.png',
        ),
        [
          '-i', 'photo.jpg',
          '-i', 'mask.png',
          '-filter_complex',
          '[0:v]format=rgba[fgmain];'
              '[1:v]scale=800:600,format=gray[mask];'
              '[fgmain][mask]alphamerge[outv]',
          '-map', '[outv]',
          '-frames:v', '1',
          'person.png',
        ],
      );
    });

    test('the frame grab seeks, takes one frame, and stops', () {
      expect(
        builder.buildFrameGrab(
          videoPath: 'clip.mp4',
          at: const Duration(milliseconds: 2500),
          outputPath: 'frame.jpg',
        ),
        [
          '-ss', '2.500',
          '-i', 'clip.mp4',
          '-frames:v', '1',
          '-q:v', '3',
          'frame.jpg',
        ],
      );
    });
  });

  group('the scene render', () {
    // A four-second Slow Push at strength 0.5 (travel
    // 0.35: zoom 1 → 1.35) on a 640x360 canvas.
    List<String> flat() => builder.buildScene(
          photoPath: 'photo.jpg',
          personPath: null,
          lightPath: null,
          settings: const SceneSettings(),
          cameraTrack: sceneCameraTrack(
            const SceneSettings(),
            4,
          ),
          duration: const Duration(seconds: 4),
          canvasWidth: 640,
          canvasHeight: 360,
          outputPath: 'scene.mp4',
        );

    test('a flat scene is one layer, one camera, no zoompan', () {
      final args = flat();
      // The inputs: the looped photo, then the silence.
      expect(args.sublist(0, 7),
          ['-y', '-loop', '1', '-t', '4.000', '-i', 'photo.jpg']);
      expect(args, contains('anullsrc=channel_layout=stereo:sample_rate=44100'));
      final graph = graphOf(args);
      // The camera is the scale + crop pair (the wave-45
      // proof), and zoompan appears nowhere. The crop's
      // corner is spelled from t and the canvas size
      // alone (centre*canvas*zoom - canvas/2) — never
      // from crop's iw, which ffmpeg reads once at setup
      // (the smoke test's lesson).
      expect(graph, contains("scale=w='iw*("));
      expect(graph, contains("crop=640:360:x='("));
      expect(graph, contains(')*640*('));
      expect(graph, contains('-320'));
      expect(graph, isNot(contains('*iw-')));
      expect(graph, isNot(contains('zoompan')));
      // No person: no overlay, no blur, no grade pieces.
      expect(graph, isNot(contains('overlay')));
      expect(graph, isNot(contains('gblur')));
      expect(graph, contains('[bg]fps=30,format=yuv420p[vout]'));
      // The maps and the finish: video, the silence at
      // input 1, the bake family's encoder, the cap.
      final mapAt = args.indexOf('-map');
      expect(args[mapAt + 1], '[vout]');
      expect(args[mapAt + 3], '1:a');
      expect(args, containsAllInOrder(['-c:v', 'libx264', '-crf', '18']));
      expect(args.sublist(args.length - 5),
          ['-t', '4.000', '-movflags', '+faststart', 'scene.mp4']);
    });

    test('the layers travel at different rates, the person at the camera',
        () {
      // Depth 1: the background's rate is 0.45, so its
      // end zoom is 1 + 0.35*0.45 = 1.1575 while the
      // person's is the camera's own 1.35.
      final args = builder.buildScene(
        photoPath: 'photo.jpg',
        personPath: 'person.png',
        lightPath: null,
        settings: const SceneSettings(depth: 1),
        cameraTrack: sceneCameraTrack(const SceneSettings(), 4),
        duration: const Duration(seconds: 4),
        canvasWidth: 640,
        canvasHeight: 360,
        outputPath: 'scene.mp4',
      );
      final graph = graphOf(args);
      expect(graph, contains('1.1575'));
      expect(graph, contains('1.35'));
      // The person rides over the background at rest.
      expect(graph, contains('[bg][fg]overlay=0:0:shortest=1[comp]'));
      // The person's alpha survives its fit.
      expect(graph, contains('format=rgba'));
      // Depth's own softening (no focus): sigma 8 at
      // full depth.
      expect(graph, contains('gblur=sigma=8'));
      // The silence moved to input 2.
      final mapAt = args.indexOf('-map');
      expect(args[mapAt + 3], '2:a');
    });

    test('focus blurs the background at the app full sigma', () {
      // Focus on a 640-wide canvas: the video builder's
      // own background sigma, max(10, round(640/28)) = 23.
      final args = builder.buildScene(
        photoPath: 'photo.jpg',
        personPath: 'person.png',
        lightPath: null,
        settings: const SceneSettings(depth: 0.5, focusPerson: true),
        cameraTrack: sceneCameraTrack(const SceneSettings(), 4),
        duration: const Duration(seconds: 4),
        canvasWidth: 640,
        canvasHeight: 360,
        outputPath: 'scene.mp4',
      );
      expect(graphOf(args), contains('gblur=sigma=23'));
    });

    test('the golden sweep crosses once, eased, over the whole span', () {
      final args = builder.buildScene(
        photoPath: 'photo.jpg',
        personPath: 'person.png',
        lightPath: 'light.png',
        settings: const SceneSettings(light: SceneLightKind.goldenSweep),
        cameraTrack: sceneCameraTrack(const SceneSettings(), 4),
        duration: const Duration(seconds: 4),
        canvasWidth: 640,
        canvasHeight: 360,
        outputPath: 'scene.mp4',
      );
      final graph = graphOf(args);
      // The light is input 2 (photo, person, light); the
      // sweep's x travels from off-left to off-right by
      // the eased progress over the 4-second span.
      expect(
        graph,
        contains("[comp][2:v]overlay=x='-640*1.1+640*1.3*("),
      );
      expect(graph, contains('(t/4)'));
      expect(graph, contains('[lit]'));
      // The silence moved to input 3.
      final mapAt = args.indexOf('-map');
      expect(args[mapAt + 3], '3:a');
    });

    test('the warm glow rests where it was drawn', () {
      final args = builder.buildScene(
        photoPath: 'photo.jpg',
        personPath: null,
        lightPath: 'light.png',
        settings: const SceneSettings(light: SceneLightKind.warmGlow),
        cameraTrack: sceneCameraTrack(const SceneSettings(), 4),
        duration: const Duration(seconds: 4),
        canvasWidth: 640,
        canvasHeight: 360,
        outputPath: 'scene.mp4',
      );
      // No person: the light (input 1) rests over the
      // background at 0:0.
      expect(
        graphOf(args),
        contains('[bg][1:v]overlay=0:0:shortest=1[lit]'),
      );
    });

    test('each grade spells its chain, and none spells nothing', () {
      // The chains, exactly as the builder writes them.
      expect(
        SceneCommandBuilder.gradeChain(SceneGrade.documentary),
        'eq=contrast=1.06:saturation=0.92,noise=alls=6:allf=t,'
        'vignette=angle=PI*0.14',
      );
      expect(
        SceneCommandBuilder.gradeChain(SceneGrade.goldenHour),
        contains('colorbalance=rs=0.10:gs=0.03:bs=-0.10'),
      );
      expect(
        SceneCommandBuilder.gradeChain(SceneGrade.noir),
        startsWith('hue=s=0,'),
      );
      expect(
        SceneCommandBuilder.gradeChain(SceneGrade.clean),
        'eq=contrast=1.04:saturation=1.05',
      );
      expect(SceneCommandBuilder.gradeChain(SceneGrade.none), '');
      // In the graph, the grade sits between the composed
      // picture and the finish.
      final args = builder.buildScene(
        photoPath: 'photo.jpg',
        personPath: null,
        lightPath: null,
        settings: const SceneSettings(grade: SceneGrade.noir),
        cameraTrack: sceneCameraTrack(const SceneSettings(), 4),
        duration: const Duration(seconds: 4),
        canvasWidth: 640,
        canvasHeight: 360,
        outputPath: 'scene.mp4',
      );
      expect(
        graphOf(args),
        contains('[bg]hue=s=0,eq=contrast=1.18:brightness=-0.02,'
            'noise=alls=8:allf=t,vignette=angle=PI*0.22,'
            'fps=30,format=yuv420p[vout]'),
      );
    });

    test('a recorded track drives the render, not the preset', () {
      // Two recorded views at a steady 2x: the window
      // starts at the left of zoom 2's box (centre 0.25)
      // and ends at its right (0.75). The x expression
      // must run between those centres (the preset's
      // 1.35 zoom nowhere in the graph).
      const recorded = SceneSettings(
        cameraTrack: MotionTrack(
          custom: true,
          keys: [
            MotionKey(t: 0, x: 0.25, y: 0.5, scale: 2, easing: Easing.linear),
            MotionKey(t: 4, x: 0.75, y: 0.5, scale: 2, easing: Easing.linear),
          ],
        ),
      );
      final args = builder.buildScene(
        photoPath: 'photo.jpg',
        personPath: null,
        lightPath: null,
        settings: recorded,
        cameraTrack: sceneCameraTrack(recorded, 4),
        duration: const Duration(seconds: 4),
        canvasWidth: 640,
        canvasHeight: 360,
        outputPath: 'scene.mp4',
      );
      final graph = graphOf(args);
      expect(graph, contains('(0.25+0.5*((t-0)/4))'));
      expect(graph, isNot(contains('1.35')));
    });
  });
}
