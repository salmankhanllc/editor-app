// direct_clip_smoke_test.dart — WAVE 80 END-TO-END:
// PlayCut Direct Clips with the REAL ffmpeg, the REAL
// loudness measurer and the REAL render pipeline (the
// recogniser and the face reader stay behind their
// fakes — this machine has no speech engine or ML Kit;
// everything else is the production path).
//
// A 20-second synthetic video: dark colour blocks, a
// bright green block over seconds 10–20, a quiet tone
// throughout and a LOUD burst over seconds 6–10. The
// loudness-only analysis (the recogniser hears no
// words) must still propose the burst's window; the
// speech analysis (canned heard words over the burst)
// must title the moment from those words. The found
// moment is then rendered for real, and the finished
// clip is pixel-probed: 1080x1920, the title's bright
// letters in the top band, the caption's bright
// letters in their band at a caption timestamp, and
// the green block framed at the frame's centre at the
// burst's own second.
//
// Requires ffmpeg + ffprobe on the machine (present on
// this VM at /usr/bin). Skips itself on machines
// without them.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  testWidgets('the burst is found and the made clip proves itself',
      (tester) async {
    const ffmpeg = '/usr/bin/ffmpeg';
    const ffprobe = '/usr/bin/ffprobe';
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // The whole flow does REAL async work (ffmpeg runs,
    // the title renderer's rasterising), which can never
    // complete inside a widget test's fake-async zone —
    // so it runs inside runAsync, where real futures
    // finish. It returns the numbers the assertions read.
    final results = await tester.runAsync(() async {
      // A scratch folder for the media and the clips.
      final dir = await Directory.systemTemp.createTemp('editor_dc_');
      final sourcePath = '${dir.path}/source.mp4';

      // 1. The source: 20 seconds, 640x360 at 24 fps.
      //    Two 10-second colour blocks (dark purple,
      //    then bright green) and one audio track: a
      //    quiet 200 Hz tone, with a loud 880 Hz burst
      //    added over seconds 6–10.
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=0x201030:size=640x360:duration=10:rate=24',
        '-f', 'lavfi', '-i',
        'color=c=0x00C000:size=640x360:duration=10:rate=24',
        '-f', 'lavfi', '-i',
        'aevalsrc=0.04*sin(2*PI*200*t)'
            '+if(between(t\\,6\\,10)\\,0.85*sin(2*PI*880*t)\\,0)'
            ':s=44100:d=20',
        '-filter_complex', '[0:v][1:v]concat=n=2:v=1:a=0[v]',
        '-map', '[v]', '-map', '2:a',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac',
        sourcePath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'source generation failed: ${gen.stderr}');
      const sourceDuration = Duration(seconds: 20);

      // The service over the REAL seams (the recogniser
      // is swapped per analysis below, so the service is
      // built per analysis by this little factory).
      AppDirectClipService buildService(CaptionRecognizer recognizer) {
        final runner = createDefaultRunner();
        return AppDirectClipService(
          runner: runner,
          probe: createDefaultProbe(),
          momentFinder: createDefaultMomentFinder(),
          recognizer: recognizer,
          faceFinder: FakeFaceFinder(),
          layoutService: FakeClipLayoutService(dir),
          filesDirPath: () async => dir.path,
        );
      }

      // 2. The loudness-only analysis: the recogniser
      //    hears no words (its 'noWords' answer), so the
      //    moment must come from loudness alone, with
      //    the note saying so.
      final quiet = await buildService(
        FakeCaptionRecognizer(
          error: const CaptionRecognitionException(
            'noWords',
            'No speech could be heard.',
          ),
        ),
      ).analyse(
        sourcePath: sourcePath,
        duration: sourceDuration,
        language: CaptionLanguage.english,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );

      // 3. The speech analysis: canned heard words over
      //    the burst (seconds 5–11, one word a second).
      final heardSegment = RecognizedSegment(
        text: 'the burst moment is here now',
        start: const Duration(seconds: 5),
        end: const Duration(seconds: 11),
        words: [
          for (var i = 0; i < 6; i++)
            RecognizedWord(
              word: ['the', 'burst', 'moment', 'is', 'here', 'now'][i],
              start: Duration(seconds: 5 + i),
              end: Duration(seconds: 6 + i),
            ),
        ],
      );
      final spoken = await buildService(
        FakeCaptionRecognizer(segments: [heardSegment]),
      ).analyse(
        sourcePath: sourcePath,
        duration: sourceDuration,
        language: CaptionLanguage.english,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );
      final moment = spoken.moments.first;

      // 4. The render: the found moment, wearing its
      //    own proposed title.
      final made = await buildService(
        FakeCaptionRecognizer(segments: [heardSegment]),
      ).render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: sourceDuration,
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );

      // 5. Pixel probes on the finished clip.
      //    Bright pixels (every channel over 180 — white
      //    letters, never the green block or the dark
      //    blocks) inside a crop band.
      Future<int> brightInBand(
        double t,
        int y,
        int height,
      ) async {
        final probeFile = '${dir.path}/band_${t}_$y.bin';
        final grab = await Process.run(ffmpeg, [
          '-y',
          '-ss', '$t',
          '-i', made.filePath,
          '-vf', 'crop=800:$height:140:$y',
          '-frames:v', '1',
          '-f', 'rawvideo',
          '-pix_fmt', 'rgb24',
          probeFile,
        ]);
        expect(grab.exitCode, 0,
            reason: 'band probe failed: ${grab.stderr}');
        final bytes = await File(probeFile).readAsBytes();
        var bright = 0;
        for (var i = 0; i + 2 < bytes.length; i += 3) {
          if (bytes[i] > 180 && bytes[i + 1] > 180 && bytes[i + 2] > 180) {
            bright++;
          }
        }
        return bright;
      }

      // The frame's centre at the burst's green second
      // (rendered t=13 = source 13, inside the green
      // block): the mean channels over a centre patch.
      Future<(int, int, int)> centreMeans(double t) async {
        final probeFile = '${dir.path}/centre_$t.bin';
        final grab = await Process.run(ffmpeg, [
          '-y',
          '-ss', '$t',
          '-i', made.filePath,
          '-vf', 'crop=200:200:440:860',
          '-frames:v', '1',
          '-f', 'rawvideo',
          '-pix_fmt', 'rgb24',
          probeFile,
        ]);
        expect(grab.exitCode, 0,
            reason: 'centre probe failed: ${grab.stderr}');
        final bytes = await File(probeFile).readAsBytes();
        var r = 0, g = 0, b = 0;
        final pixels = bytes.length ~/ 3;
        for (var i = 0; i + 2 < bytes.length; i += 3) {
          r += bytes[i];
          g += bytes[i + 1];
          b += bytes[i + 2];
        }
        return (r ~/ pixels, g ~/ pixels, b ~/ pixels);
      }

      // The title stands for the whole clip (t=13 is
      // past the captions): its band is y 60–320. The
      // captions stand just under it (top at 17% of
      // 1920 = 326) while their cue runs (t=8, inside
      // the heard segment's re-based 5–11 window).
      final titleBright = await brightInBand(13, 60, 260);
      final captionBright = await brightInBand(8, 330, 220);
      final centre = await centreMeans(13);

      // The scratch goes (the assertions below read
      // only numbers).
      await dir.delete(recursive: true);
      return (
        quiet: quiet,
        spoken: spoken,
        made: made,
        titleBright: titleBright,
        captionBright: captionBright,
        centre: centre,
      );
    });

    final r = results!;

    // The loudness-only analysis found the burst,
    // wordless, with its note.
    expect(r.quiet.speechFound, isFalse);
    expect(r.quiet.speechNote, contains('loudness alone'));
    expect(r.quiet.moments, hasLength(1));
    final quietMoment = r.quiet.moments.single;
    expect(quietMoment.hasSpeech, isFalse);
    // The peak stands inside the burst (seconds 6–10).
    expect(quietMoment.peakAt.inSeconds, inInclusiveRange(5, 11));

    // The speech analysis: one moment, titled from its
    // own heard words.
    expect(r.spoken.speechFound, isTrue);
    expect(r.spoken.moments, hasLength(1));
    final moment = r.spoken.moments.single;
    expect(moment.title, 'the burst moment is here now');
    expect(moment.peakAt.inSeconds, inInclusiveRange(5, 11));
    // The window covers the burst and holds the band:
    // it starts at or before the burst and runs at
    // least 15 seconds.
    expect(moment.start.inSeconds, lessThanOrEqualTo(6));
    expect(moment.length.inSeconds, greaterThanOrEqualTo(15));

    // The made clip: the tall frame, the moment's
    // length, sound present, the full-frame framing
    // (the fake face reader found no face).
    expect(r.made.width, 1080);
    expect(r.made.height, 1920);
    expect(r.made.hasAudio, isTrue);
    expect(r.made.faceLayout, isFalse);
    expect(
      (r.made.duration - moment.length).inMilliseconds.abs(),
      lessThan(1500),
    );

    // The title's letters stand in the top band.
    expect(r.titleBright, greaterThan(500),
        reason: 'title bright pixels: ${r.titleBright}');
    // The caption's letters stand in their band at the
    // caption timestamp.
    expect(r.captionBright, greaterThan(200),
        reason: 'caption bright pixels: ${r.captionBright}');
    // The green block is framed at the centre: green
    // dominant by a wide margin.
    final (cr, cg, cb) = r.centre;
    expect(cg, greaterThan(100), reason: 'centre means: ${r.centre}');
    expect(cg, greaterThan(cr + 40), reason: 'centre means: ${r.centre}');
    expect(cg, greaterThan(cb + 40), reason: 'centre means: ${r.centre}');
  });
}
