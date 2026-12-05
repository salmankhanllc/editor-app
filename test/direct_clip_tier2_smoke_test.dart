// direct_clip_tier2_smoke_test.dart — WAVE 81
// END-TO-END: the Direct Clips analysis over a
// MODEST-level file with the REAL ffmpeg and the REAL
// loudness measurer — the fixture wave 80's smoke test
// should have used. Wave 80 proved its finder against a
// burst 27 dB over the median, a gap no real video has;
// on sal's phone a normal spoken video (peaks ~3 dB
// over its median) found NOTHING. This fixture is that
// real shape: a -30 dB base tone with two bursts at
// only -27 dB. Tier 1 (the standing 6 dB line) must
// honestly find none of it; the tiered search the
// service runs must answer through Tier 2 — the
// loudest-parts fallback — flag the answer as such, and
// place both moments on the bursts.
//
// The recogniser stays behind its fake (this machine
// has no speech engine): it hears no words, so the
// analysis is the loudness-only kind sal's phone got,
// note and all.
//
// Requires ffmpeg + ffprobe on the machine (present on
// this VM at /usr/bin). Skips itself on machines
// without them.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_moments.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  testWidgets('modest bursts are found by Tier 2, honestly flagged',
      (tester) async {
    const ffmpeg = '/usr/bin/ffmpeg';
    const ffprobe = '/usr/bin/ffprobe';
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // Real async work (ffmpeg runs) inside runAsync, the
    // wave-80 smoke test's pattern.
    final results = await tester.runAsync(() async {
      // A scratch folder for the media and the clips.
      final dir = await Directory.systemTemp.createTemp('editor_dc2_');
      final sourcePath = '${dir.path}/source.mp4';

      // 1. The source: 120 seconds, 320x180 at 10 fps,
      //    one dark colour, and one audio track — a
      //    -30 dB base tone (amplitude 0.0447, a sine's
      //    RMS sits at amplitude/√2) with two 6-second
      //    bursts at -27 dB (0.0632) over seconds 30–36
      //    and 80–86. Only +3 dB over the base: the
      //    levels of an ordinary spoken video.
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=0x201030:size=320x180:duration=120:rate=10',
        '-f', 'lavfi', '-i',
        'aevalsrc=if(between(t\\,30\\,36)'
            '+between(t\\,80\\,86)\\,'
            '0.0632*sin(2*PI*880*t)\\,'
            '0.0447*sin(2*PI*200*t)):s=44100:d=120',
        '-map', '0:v', '-map', '1:a',
        '-c:v', 'libx264', '-preset', 'veryfast',
        '-pix_fmt', 'yuv420p',
        '-c:a', 'aac',
        sourcePath,
      ]);
      expect(gen.exitCode, 0,
          reason: 'source generation failed: ${gen.stderr}');
      const sourceDuration = Duration(seconds: 120);

      // 2. The measured series itself, read by the real
      //    measurer: Tier 1 over it must be empty (the
      //    honest proof this fixture is really modest),
      //    and the tiered search over it must answer
      //    through Tier 2.
      final finder = createDefaultMomentFinder();
      final series = await finder.measure(
        sourcePath,
        start: Duration.zero,
        duration: sourceDuration,
      );
      final tier1 = findClipMoments(
        seriesDb: series,
        segments: const [],
        duration: sourceDuration,
      );
      final search = searchClipMoments(
        seriesDb: series,
        segments: const [],
        duration: sourceDuration,
      );

      // 3. The full service analysis: the recogniser
      //    hears no words (its 'noWords' answer), so the
      //    moments stand on loudness alone, with the
      //    note — the exact shape of sal's phone run,
      //    except that now the moments EXIST.
      final runner = createDefaultRunner();
      final service = AppDirectClipService(
        runner: runner,
        probe: createDefaultProbe(),
        momentFinder: finder,
        recognizer: FakeCaptionRecognizer(
          error: const CaptionRecognitionException(
            'noWords',
            'No speech could be heard.',
          ),
        ),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        filesDirPath: () async => dir.path,
      );
      final analysis = await service.analyse(
        sourcePath: sourcePath,
        duration: sourceDuration,
        language: CaptionLanguage.english,
        token: DirectClipToken(),
        onProgress: (_, _) {},
      );

      // The scratch goes (the assertions read values).
      await dir.delete(recursive: true);
      return (tier1: tier1, search: search, analysis: analysis);
    });

    final r = results!;

    // The fixture is honestly modest: Tier 1's standing
    // line finds nothing in it.
    expect(r.tier1, isEmpty,
        reason: 'the fixture must sit under the 6 dB line');

    // The tiered search answers through Tier 2: both
    // bursts, flagged.
    expect(r.search.usedTier2, isTrue);
    expect(r.search.moments, hasLength(2));

    // The service's analysis carries the same answer:
    // two moments, the evenly-loud flag set, the
    // loudness-only note standing.
    expect(r.analysis.evenlyLoud, isTrue);
    expect(r.analysis.speechFound, isFalse);
    expect(r.analysis.speechNote, contains('loudness alone'));
    expect(r.analysis.moments, hasLength(2));
    // The peaks stand inside the bursts.
    final peaks = [
      for (final moment in r.analysis.moments) moment.peakAt.inSeconds,
    ]..sort();
    expect(peaks[0], inInclusiveRange(29, 37),
        reason: 'first burst peak: $peaks');
    expect(peaks[1], inInclusiveRange(79, 87),
        reason: 'second burst peak: $peaks');
    // Every window holds the clip length band.
    for (final moment in r.analysis.moments) {
      expect(moment.length.inSeconds, inInclusiveRange(15, 60));
      // And its height over the median is the modest
      // truth: at least Tier 2's 2 dB floor, under Tier
      // 1's 6 dB line.
      expect(moment.louderDb, inInclusiveRange(2, 6));
    }
  });
}
