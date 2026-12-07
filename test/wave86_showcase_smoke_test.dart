// wave86_showcase_smoke_test.dart — WAVE 86's
// pro-finish styles END-TO-END with the REAL ffmpeg
// and the REAL render pipeline (the recogniser and
// the face reader stay behind their fakes — this
// machine has no speech engine or ML Kit; the
// Showcase and Impact styles frame full-frame, so
// the face reader is never even asked).
//
// The source is a black frame with a centred white
// box of KNOWN size, so the zooms are measurable in
// the finished clips' pixels, not just believed:
//   - Showcase: the title card stands at t=1 (bright
//     type left of the box, where the plain picture
//     is black), is gone at t=5, and the box is wider
//     late in the clip than early (the gentle push-in
//     grew it).
//   - Impact: the box at the peak second is at full
//     punch width, and back to plain width away from
//     the peak.
// And the memory proof: the Showcase graph (zoom +
// card + a DENSE caption strip) rendered under a
// getrusage wrapper (this VM has no GNU time; the
// wrapper reports the child's own peak resident set
// from the kernel), its peak held against the wave
// 83 league (the strip graph measured 887 MiB; the
// ceiling here is 2 GiB — the wave 82 graph that
// died on the phone measured 4.8 GB).
//
// Requires ffmpeg + ffprobe on the machine (present
// on this VM at /usr/bin). Skips itself on machines
// without them.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/engine/title_png.dart';
import 'package:editor/models/background_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const ffmpeg = '/usr/bin/ffmpeg';
const ffprobe = '/usr/bin/ffprobe';

// The synthetic source: 20 seconds, 640x360, black
// with a centred white box 160x160 (its output width
// is the zoom's ruler), a quiet tone and a loud burst
// over seconds 6–10.
Future<String> makeSource(Directory dir) async {
  final sourcePath = '${dir.path}/source.mp4';
  final gen = await Process.run(ffmpeg, [
    '-y',
    '-f', 'lavfi', '-i',
    'color=c=black:size=640x360:duration=20:rate=24',
    '-f', 'lavfi', '-i',
    'aevalsrc=0.04*sin(2*PI*200*t)'
        '+if(between(t\\,6\\,10)\\,0.85*sin(2*PI*880*t)\\,0)'
        ':s=44100:d=20',
    '-vf', 'drawbox=x=(iw-160)/2:y=(ih-160)/2:w=160:h=160'
        ':color=white:t=fill',
    '-map', '0:v', '-map', '1:a',
    '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
    '-c:a', 'aac',
    sourcePath,
  ]);
  expect(gen.exitCode, 0, reason: 'source failed: ${gen.stderr}');
  return sourcePath;
}

// The moment both renders use: seconds 4–14, its
// peak at 9 (the burst's middle), with heard words
// across it so the caption strip has words to draw.
ClipMoment smokeMoment() {
  return ClipMoment(
    start: const Duration(seconds: 4),
    end: const Duration(seconds: 14),
    peakAt: const Duration(seconds: 9),
    peakDb: -6,
    louderDb: 24,
    score: 90,
    segments: [
      RecognizedSegment(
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
      ),
    ],
    title: 'the burst moment is here now',
  );
}

// One frame of [video] at [seconds], decoded to raw
// RGBA bytes (with the frame's size).
Future<(ui.Image, ByteData)> frameAt(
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
  return (frame.image, raw!);
}

// How many bright pixels stand in a rectangle of the
// frame (the card's type detector).
int brightIn(
  ByteData raw,
  int width,
  int x0,
  int x1,
  int y0,
  int y1,
) {
  var count = 0;
  for (var y = y0; y < y1; y += 3) {
    for (var x = x0; x < x1; x += 3) {
      final at = (y * width + x) * 4;
      if (raw.getUint8(at) > 200 &&
          raw.getUint8(at + 1) > 200 &&
          raw.getUint8(at + 2) > 200) {
        count++;
      }
    }
  }
  return count;
}

// The white box's width on the frame's centre
// scanline: first to last bright pixel (the zoom's
// ruler).
int boxWidthAtCentre(ByteData raw, int width, int height) {
  final y = height ~/ 2;
  var first = -1;
  var last = -1;
  for (var x = 0; x < width; x++) {
    final at = (y * width + x) * 4;
    if (raw.getUint8(at) > 200 &&
        raw.getUint8(at + 1) > 200 &&
        raw.getUint8(at + 2) > 200) {
      if (first < 0) first = x;
      last = x;
    }
  }
  if (first < 0) return 0;
  return last - first + 1;
}

void main() {
  testWidgets('Showcase and Impact render their finishes for real',
      (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to render with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // The renders do REAL async work: they run inside
    // runAsync (the smoke tests' pattern). The numbers
    // the assertions read come back out.
    final results = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave86_smoke_');
      final sourcePath = await makeSource(dir);
      final moment = smokeMoment();

      // The service over the REAL seams (recogniser
      // and face reader faked — this machine has
      // neither; the styles never ask the reader).
      final service = AppDirectClipService(
        runner: createDefaultRunner(),
        probe: createDefaultProbe(),
        momentFinder: createDefaultMomentFinder(),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        filesDirPath: () async => dir.path,
      );

      // ---- Showcase --------------------------------
      final showcase = await service.render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 20),
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.showcase,
        sourceTitle: 'Big Jets of the World',
        sourceAuthor: 'Aircraft Weekly',
      );

      // The card at t=1: bright type in the region
      // left of the fitted box (x 60–380), in the
      // card's band (y 700–1150) — a region the plain
      // picture leaves black.
      final (_, cardRaw) =
          await frameAt(showcase.filePath, 1.0, dir, 'card');
      final cardBright = brightIn(cardRaw, 1080, 60, 380, 700, 1150);
      // The same region at t=5: the card is gone (the
      // title stands at the top, the captions at
      // 0.17 of the height — neither reaches here).
      final (_, goneRaw) =
          await frameAt(showcase.filePath, 5.0, dir, 'gone');
      final goneBright = brightIn(goneRaw, 1080, 60, 380, 700, 1150);

      // The gentle push-in: the box's width early
      // (t=3, factor ~1.036) vs late (t=9.5, ~1.114).
      final (_, earlyRaw) =
          await frameAt(showcase.filePath, 3.0, dir, 'early');
      final earlyWidth = boxWidthAtCentre(earlyRaw, 1080, 1920);
      final (_, lateRaw) =
          await frameAt(showcase.filePath, 9.5, dir, 'late');
      final lateWidth = boxWidthAtCentre(lateRaw, 1080, 1920);

      // ---- Impact ----------------------------------
      final impact = await service.render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 20),
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.impact,
      );
      // The peak's clip-local second is 9 − 4 = 5:
      // full punch there (factor 1.18), plain width
      // at t=2 (outside the ±0.45 s triangle).
      final (_, peakRaw) =
          await frameAt(impact.filePath, 5.0, dir, 'peak');
      final peakWidth = boxWidthAtCentre(peakRaw, 1080, 1920);
      final (_, plainRaw) =
          await frameAt(impact.filePath, 2.0, dir, 'plain');
      final plainWidth = boxWidthAtCentre(plainRaw, 1080, 1920);

      return (
        showcaseSize: (showcase.width, showcase.height),
        cardBright: cardBright,
        goneBright: goneBright,
        earlyWidth: earlyWidth,
        lateWidth: lateWidth,
        peakWidth: peakWidth,
        plainWidth: plainWidth,
      );
    }))!;

    // Both clips are the tall canvas.
    expect(results.showcaseSize, (1080, 1920));
    // The card stood at t=1 and was gone at t=5.
    expect(results.cardBright, greaterThan(60),
        reason: 'the title card\u2019s type should stand at t=1');
    expect(results.goneBright, lessThan(10),
        reason: 'the card should be gone by t=5');
    // The gentle zoom grew the box across the clip.
    expect(results.earlyWidth, greaterThan(200));
    expect(
      results.lateWidth,
      greaterThan(results.earlyWidth * 1.05),
      reason: 'box ${results.earlyWidth} -> ${results.lateWidth}',
    );
    // The punch: full width at the peak, plain away
    // from it.
    expect(results.plainWidth, greaterThan(200));
    expect(
      results.peakWidth,
      greaterThan(results.plainWidth * 1.10),
      reason: 'box ${results.plainWidth} -> ${results.peakWidth}',
    );
  });

  testWidgets('the Showcase graph\u2019s memory stays in the wave 83 league',
      (tester) async {
    if (!File(ffmpeg).existsSync()) {
      // Nothing to measure with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg not found at /usr/bin.');
      return;
    }

    final peakKb = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave86_mem_');
      final renderer = TitlePngRenderer();

      // A dense caption strip: 48 word states over a
      // 15-second clip (the wave 82 killer's density
      // class), composited by the service's own strip
      // machinery.
      final states = <CaptionStripState>[];
      for (var k = 0; k < 48; k++) {
        final png = await renderer.renderCaption(
          text: 'word ${k % 6} of the dense caption fixture',
          size: TitleSize.large,
          exportWidth: 1080,
          highlightWord: k % 6,
          outputPath: '${dir.path}/cap_$k.png',
        );
        states.add(CaptionStripState(
          pngPath: png,
          startMs: k * 300,
          endMs: k * 300 + 280,
        ));
      }
      final gap = await renderer.renderBlank(
        width: 1080,
        height: 200,
        outputPath: '${dir.path}/gap.png',
      );
      // The strip's canvas is sized from the drawn
      // states, exactly as the service sizes it.
      var stripHeight = 200;
      for (final state in states) {
        final size = await pngSizeOf(state.pngPath);
        if (size != null && size.$2 > stripHeight) {
          stripHeight = size.$2;
        }
      }
      final segments = captionStripSegments(
        states: states,
        gapPath: gap,
        coverMs: 15000,
      );
      final stripPath = '${dir.path}/captions.apng';
      final stripRun = await Process.run(
        ffmpeg,
        captionStripArgs(
          segments: segments,
          width: 1080,
          height: stripHeight,
          outputPath: stripPath,
        ),
      );
      expect(stripRun.exitCode, 0,
          reason: 'strip encode failed: ${stripRun.stderr}');

      // A 1080p source, 15 seconds — the honest
      // phone case.
      final sourcePath = '${dir.path}/big.mp4';
      final gen = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'testsrc2=size=1920x1080:duration=15:rate=30',
        '-f', 'lavfi', '-i',
        'sine=frequency=440:sample_rate=48000:duration=15',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac',
        sourcePath,
      ]);
      expect(gen.exitCode, 0, reason: 'source failed: ${gen.stderr}');

      // The card and the title, drawn for real.
      final card = await renderer.renderTitleCard(
        title: 'Big Jets of the World',
        author: 'Aircraft Weekly',
        width: 1080,
        height: 1920,
        outputPath: '${dir.path}/card.png',
      );
      final titlePng = await renderer.render(
        settings: const TitleSettings(
          text: 'the burst moment',
          position: TitlePosition.top,
          size: TitleSize.medium,
          style: TitleStyle.solidBar,
        ),
        exportWidth: 1080,
        outputPath: '${dir.path}/title.png',
      );

      // The export graph: the Showcase composition —
      // blur fill, the brightClean grade, the gentle
      // zoom, the card, the delayed title, the dense
      // strip, the loudness even-out.
      final project = Project(
        canvas: CanvasPreset.portrait916,
        quality: ExportQuality.p1080,
        background: const BackgroundSettings(fill: BackgroundFill.blur),
        evenOutLoudness: true,
        filter: const FilterSettings(
          preset: VideoFilterPreset.brightClean,
        ),
        clips: [
          Clip(
            id: 'big',
            sourcePath: sourcePath,
            fileName: 'big.mp4',
            sourceDuration: const Duration(seconds: 15),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 15),
            sourceWidth: 1920,
            sourceHeight: 1080,
            hasAudio: true,
          ),
        ],
      );
      final outPath = '${dir.path}/out.mp4';
      final args = FfmpegCommandBuilder().build(
        project: project,
        outputPath: outPath,
        title: TitleOverlay(
          pngPath: titlePng,
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          startSeconds: titleCardSeconds,
        ),
        captionStrip: CaptionStripOverlay(
          filePath: stripPath,
          topFraction: 0.17,
        ),
        zoom: ClipZoom.gentle(span: const Duration(seconds: 15)),
        titleCard: TitleCardOverlay(pngPath: card, seconds: 2),
      );

      // The render under the measurer: a python
      // wrapper runs ffmpeg and reports the child's
      // peak resident set from the kernel's own
      // accounting (getrusage RUSAGE_CHILDREN — this
      // VM carries no GNU time).
      final run = await Process.run(
        'python3',
        [
          '-c',
          'import subprocess, resource, sys\n'
              'rc = subprocess.run(sys.argv[1:]).returncode\n'
              'print("PEAK_KB", '
              'resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss)\n'
              'sys.exit(rc)',
          ffmpeg,
          ...args,
        ],
      );
      expect(run.exitCode, 0,
          reason: 'the Showcase graph failed: ${run.stderr}');
      // The peak resident set, from the wrapper's
      // report (kilobytes, the kernel's own number).
      final match =
          RegExp(r'PEAK_KB (\d+)').firstMatch('${run.stdout}');
      expect(match, isNotNull,
          reason: 'the wrapper reported no peak: ${run.stdout}');
      return int.parse(match!.group(1)!);
    }))!;

    // ignore: avoid_print
    print('Showcase graph peak RSS: '
        '${(peakKb / 1024).toStringAsFixed(0)} MiB');
    // The wave 83 league: the strip graph measured
    // 887 MiB; the ceiling is 2 GiB — far under the
    // 4.8 GB graph that died on the phone in wave 82.
    expect(peakKb, lessThan(2 * 1024 * 1024));
  });
}
