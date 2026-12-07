// wave90_smoke_test.dart — WAVE 90 END-TO-END with
// the REAL ffmpeg, the REAL loudness measurer and
// the REAL render pipeline (the recogniser and the
// face reader stay behind their fakes — this
// machine has neither):
//   * BATCH: two synthetic videos, each with a loud
//     burst the finder can swear to, run through
//     the batch queue under one settings pass with
//     CENTRE captions — both videos land done, each
//     with real clips on disk whose probed lengths
//     match their moments, and the batch's memory
//     stands finished;
//   * CENTRE PIXELS: the first video's batch clip
//     is probed frame by frame — at a spoken word's
//     moment, bright caption letters stand in the
//     CENTRE band of the frame and NOT in the
//     standing top band;
//   * MEMORY: one centre render is watched from
//     outside (the ffmpeg processes' own RSS,
//     sampled while it runs) and stays in the
//     standing league — nowhere near the wave 83
//     blow-up's shape.
//
// Requires ffmpeg + ffprobe on the machine (present
// on this VM at /usr/bin). Skips itself on machines
// without them.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/batch_clip_queue.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const ffmpeg = '/usr/bin/ffmpeg';
const ffprobe = '/usr/bin/ffprobe';

// One synthetic source: 20 seconds, 640x360 — two
// 10-second colour blocks ([first] then [second]),
// a quiet tone throughout and a LOUD burst over
// seconds 6–10 (the wave 80 fixture's recipe: the
// burst is what the finder finds).
Future<String> makeSource(
  Directory dir,
  String name,
  String first,
  String second,
) async {
  final sourcePath = '${dir.path}/$name';
  final gen = await Process.run(ffmpeg, [
    '-y',
    '-f', 'lavfi', '-i',
    'color=c=$first:size=640x360:duration=10:rate=24',
    '-f', 'lavfi', '-i',
    'color=c=$second:size=640x360:duration=10:rate=24',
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
  expect(gen.exitCode, 0, reason: 'source failed: ${gen.stderr}');
  return sourcePath;
}

// The heard words over the burst (the recogniser's
// canned answer for both videos): four words across
// seconds 6.5–10.
List<RecognizedSegment> heardWords() {
  return [
    RecognizedSegment(
      text: 'the burst moment lands here',
      start: const Duration(milliseconds: 6500),
      end: const Duration(seconds: 10),
      words: [
        for (var i = 0; i < 4; i++)
          RecognizedWord(
            word: ['the', 'burst', 'moment', 'lands'][i],
            start: Duration(milliseconds: 6500 + i * 800),
            end: Duration(milliseconds: 7300 + i * 800),
          ),
      ],
    ),
  ];
}

// A file's probed length, in seconds.
Future<double> probeSeconds(String path) async {
  final probe = await Process.run(ffprobe, [
    '-v', 'error',
    '-show_entries', 'format=duration',
    '-of', 'csv=p=0',
    path,
  ]);
  expect(probe.exitCode, 0, reason: 'probe failed: ${probe.stderr}');
  return double.parse((probe.stdout as String).trim());
}

// One frame of [video] at [seconds], decoded to raw
// RGBA bytes (the wave 89 smoke's helper shape).
Future<ByteData> frameAt(
  String video,
  double seconds,
  Directory dir,
  String name,
) async {
  final out = '${dir.path}/$name.png';
  final grab = await Process.run(ffmpeg, [
    '-y',
    '-ss', '$seconds',
    '-i', video,
    '-frames:v', '1',
    out,
  ]);
  expect(grab.exitCode, 0, reason: 'grab failed: ${grab.stderr}');
  final bytes = await File(out).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final raw = await frame.image.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  );
  expect(raw, isNotNull);
  return raw!;
}

// How many bright pixels stand in a rectangle (all
// channels past 180: white/yellow caption type
// counts; the fixture's colours never do — the
// green is 0x00C000, whose red and blue stay dark).
int brightIn(
  ByteData raw,
  int width,
  int x0,
  int x1,
  int y0,
  int y1,
) {
  var count = 0;
  for (var y = y0; y < y1; y += 2) {
    for (var x = x0; x < x1; x += 2) {
      final at = (y * width + x) * 4;
      if (raw.getUint8(at) > 180 &&
          raw.getUint8(at + 1) > 180 &&
          raw.getUint8(at + 2) > 180) {
        count++;
      }
    }
  }
  return count;
}

// The two caption bands on the 1080x1920 canvas:
// the CENTRE band (the strip centred on 960, its
// letters at its top — the probe reads the stretch
// where a centred band's letters stand) and the
// STANDING band (under the title, at 0.17).
const _centreY0 = 880;
const _centreY1 = 1040;
const _topY0 = 330;
const _topY1 = 480;
const _bandX0 = 100;
const _bandX1 = 980;

void main() {
  setUpAll(() async {
    // The app's real faces, so the renders carry
    // true glyphs (the wave 89 smoke's loading).
    for (final asset in [
      'assets/fonts/Inter-Regular.ttf',
      'assets/fonts/Inter-Medium.ttf',
      'assets/fonts/Inter-SemiBold.ttf',
      'assets/fonts/Inter-Bold.ttf',
    ]) {
      final loader = FontLoader('Inter')..addFont(rootBundle.load(asset));
      await loader.load();
    }
    final anton = FontLoader('Anton')
      ..addFont(rootBundle.load('assets/fonts/Anton-Regular.ttf'));
    await anton.load();
    final montserrat = FontLoader('Montserrat')
      ..addFont(rootBundle.load('assets/fonts/Montserrat-Black.ttf'));
    await montserrat.load();
  });

  // The service over the REAL seams (recogniser and
  // face reader faked — this machine has neither).
  AppDirectClipService serviceFor(Directory dir) {
    return AppDirectClipService(
      runner: createDefaultRunner(),
      probe: createDefaultProbe(),
      momentFinder: createDefaultMomentFinder(),
      recognizer: FakeCaptionRecognizer(segments: heardWords()),
      faceFinder: FakeFaceFinder(),
      layoutService: FakeClipLayoutService(dir),
      filesDirPath: () async => dir.path,
    );
  }

  testWidgets('the batch: two videos in, real clips out, centre '
      'captions on the frame\u2019s centre', (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final results = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave90_batch_');
      final aPath = await makeSource(dir, 'a.mp4', '0x201030', '0x00C000');
      final bPath = await makeSource(dir, 'b.mp4', '0x101830', '0xC000C0');
      final service = serviceFor(dir);
      final batchStore = AppBatchClipSessionStore(
        filesDirPath: () async => dir.path,
      );
      final queue = BatchClipQueue(
        service: service,
        settings: const BatchClipSettings(
          styleId: 'classic',
          captionCentre: true,
          count: 2,
        ),
        videos: [
          BatchClipVideo(
            sourcePath: aPath,
            title: 'Video A',
            duration: const Duration(seconds: 20),
            width: 640,
            height: 360,
            author: 'Smoke Channel',
          ),
          BatchClipVideo(
            sourcePath: bPath,
            title: 'Video B',
            duration: const Duration(seconds: 20),
            width: 640,
            height: 360,
            author: 'Smoke Channel',
          ),
        ],
        style: ClipStyle.classic,
        sessionStore: FakeDirectClipSessionStore(),
        batchStore: batchStore,
      );
      await queue.start();
      // The outcomes, in plain data.
      final states = [for (final item in queue.items) item.state];
      final madeCounts = [for (final item in queue.items) item.madeCount];
      final clipPaths = [
        for (final item in queue.items)
          for (final entry in item.made) entry.clip.filePath,
      ];
      final clipSeconds = <double>[];
      for (final path in clipPaths) {
        clipSeconds.add(await probeSeconds(path));
      }
      final stored = await batchStore.load();
      queue.dispose();

      // The centre proof on A's first clip: walk its
      // seconds; a spoken word's frame must carry
      // bright letters in the centre band and none
      // in the standing band.
      final aClip = queue.items[0].made.first.clip.filePath;
      final aSeconds = await probeSeconds(aClip);
      var centreBright = 0;
      var topBrightAtThatFrame = 1 << 30;
      for (var t = 1.0; t < aSeconds - 0.5; t += 1.0) {
        final frame = await frameAt(aClip, t, dir, 'probe_$t');
        final centre = brightIn(frame, 1080, _bandX0, _bandX1, _centreY0, _centreY1);
        if (centre > centreBright) {
          centreBright = centre;
          topBrightAtThatFrame =
              brightIn(frame, 1080, _bandX0, _bandX1, _topY0, _topY1);
        }
      }
      return (
        states: states,
        madeCounts: madeCounts,
        clipPaths: clipPaths,
        clipSeconds: clipSeconds,
        storedFinished: stored != null && !stored.hasUnfinished,
        centreBright: centreBright,
        topBright: topBrightAtThatFrame,
      );
    }))!;

    // Both videos landed, each with clips.
    expect(results.states, [
      BatchClipItemState.done,
      BatchClipItemState.done,
    ]);
    expect(results.madeCounts[0], greaterThanOrEqualTo(1));
    expect(results.madeCounts[1], greaterThanOrEqualTo(1));
    // Every clip is a real file with a real length
    // (a found moment's span, never a stub).
    for (final path in results.clipPaths) {
      expect(File(path).existsSync(), isTrue, reason: path);
    }
    for (final seconds in results.clipSeconds) {
      expect(seconds, allOf(greaterThan(8), lessThan(21)),
          reason: 'clip length $seconds');
    }
    // The batch's memory stands finished.
    expect(results.storedFinished, isTrue);
    // The centre proof: a word's frame carries its
    // letters in the centre band…
    expect(results.centreBright, greaterThan(200),
        reason: 'centre band bright ${results.centreBright}');
    // …and the standing band stays quiet on it.
    expect(results.topBright, lessThan(60),
        reason: 'top band bright ${results.topBright}');
  });

  testWidgets('memory: one centre render stays in the standing '
      'league', (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final peakMb = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave90_mem_');
      final sourcePath = await makeSource(dir, 'a.mp4', '0x201030', '0x00C000');
      final service = serviceFor(dir);
      // A hand-made moment over the burst, with the
      // heard words riding it.
      final moment = ClipMoment(
        start: const Duration(seconds: 2),
        end: const Duration(seconds: 17),
        peakAt: const Duration(seconds: 8),
        peakDb: -6,
        louderDb: 24,
        score: 90,
        segments: heardWords(),
        title: 'the burst moment lands here',
      );
      // Watch the ffmpeg processes' own memory while
      // the render runs (sampled, so a lower bound —
      // the render's two passes are seconds long, far
      // longer than the sampling interval).
      var maxKb = 0;
      var sampling = true;
      final sampler = () async {
        while (sampling) {
          final ps = await Process.run('ps', ['-C', 'ffmpeg', '-o', 'rss=']);
          if (ps.exitCode == 0) {
            var sum = 0;
            for (final line in (ps.stdout as String).split('\n')) {
              sum += int.tryParse(line.trim()) ?? 0;
            }
            if (sum > maxKb) maxKb = sum;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }();
      final made = await service.render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 20),
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.classic,
        captionPlacement: DirectClipCaptionPlacement.centre,
      );
      sampling = false;
      await sampler;
      expect(File(made.filePath).existsSync(), isTrue);
      return maxKb / 1024;
    }))!;
    // ignore: avoid_print
    print('centre render peak ffmpeg RSS (sampled): '
        '${peakMb.toStringAsFixed(0)} MiB');
    // The standing league (wave 88's dense graph
    // measured 1,359 MiB): under the 2 GiB line the
    // wave 83 audit set, with room to spare.
    expect(peakMb, allOf(greaterThan(50), lessThan(2048)));
  });
}
