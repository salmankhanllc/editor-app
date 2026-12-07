// wave88_fact_card_smoke_test.dart — WAVE 88's
// Animated Fact Card END-TO-END with the REAL
// ffmpeg and the REAL render pipeline (the
// recogniser and the face reader stay behind their
// fakes — this machine has neither; the fixture
// frames full-frame, so the reader's answer never
// changes the layout).
//
// The source is a mid-grey frame with a white box
// placed clear of the probe regions, so the card's
// life is measurable in the finished clip's pixels:
//   - before the card (t=2.0): the panel's place is
//     plain grey — no dark panel, no row type;
//   - mid-count (t=3.3): the panel stands, the last
//     row has NOT appeared yet (the stagger), and
//     the views value shows a running count;
//   - at rest (t=5.5): every row stands and the
//     views value is the true count — its pixels
//     differ from the mid-count frame's;
//   - after the card (t=8.0): the panel and its
//     type are gone again.
// The strip proof: the card's own APNG, encoded by
// the service's strip machinery from the renderer's
// frames, carries the expected frame count and
// duration. And the memory proof: a dense graph
// (48 caption states + the fact strip + the gentle
// zoom + a title card) rendered under a getrusage
// wrapper, its peak held against the wave 83 league
// (887 MiB; the ceiling is 2 GiB).
//
// Requires ffmpeg + ffprobe on the machine (present
// on this VM at /usr/bin). Skips itself on machines
// without them.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/fact_card.dart';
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
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const ffmpeg = '/usr/bin/ffmpeg';
const ffprobe = '/usr/bin/ffprobe';

// The synthetic source: 20 seconds, 640x360, mid
// grey with a white box at (240,100) sized 160x160
// — on the tall canvas the fitted box lands at
// x 114–967, y 533–1387, clear of every probe
// region below — a quiet tone and a loud burst over
// seconds 6–10.
Future<String> makeSource(Directory dir) async {
  final sourcePath = '${dir.path}/source.mp4';
  final gen = await Process.run(ffmpeg, [
    '-y',
    '-f', 'lavfi', '-i',
    'color=c=0x808080:size=640x360:duration=20:rate=24',
    '-f', 'lavfi', '-i',
    'aevalsrc=0.04*sin(2*PI*200*t)'
        '+if(between(t\\,6\\,10)\\,0.85*sin(2*PI*880*t)\\,0)'
        ':s=44100:d=20',
    '-vf', 'drawbox=x=240:y=100:w=160:h=160:color=white:t=fill',
    '-map', '0:v', '-map', '1:a',
    '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
    '-c:a', 'aac',
    sourcePath,
  ]);
  expect(gen.exitCode, 0, reason: 'source failed: ${gen.stderr}');
  return sourcePath;
}

// The moment the render uses: seconds 4–14 (a 10 s
// clip), its peak at 9, with heard words across it
// so the caption strip has words to draw.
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
// RGBA bytes.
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

// How many bright pixels stand in a rectangle (the
// card's type detector: the type is near-white, the
// panel near-black, the plain picture mid grey —
// none of the last two passes the threshold).
int brightIn(
  ByteData raw,
  int width,
  int x0,
  int x1,
  int y0,
  int y1, {
  int step = 2,
}) {
  var count = 0;
  for (var y = y0; y < y1; y += step) {
    for (var x = x0; x < x1; x += step) {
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

// How many near-black pixels stand in a rectangle
// (the panel detector: the panel is 0x11-dark, the
// plain picture is 0x80 grey).
int darkIn(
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
      if (raw.getUint8(at) < 60 &&
          raw.getUint8(at + 1) < 60 &&
          raw.getUint8(at + 2) < 60) {
        count++;
      }
    }
  }
  return count;
}

// The card's geometry on the tall canvas, from the
// shared metrics: the band's top is 0.56 of the
// height; the rows begin below the heading block;
// row 1 is VIEWS, row 4 is MOMENT AT.
const _panelX0 = 985;
const _panelX1 = 1010;
const _panelY0 = 1250;
const _panelY1 = 1500;
const _viewsX0 = 800;
const _viewsX1 = 975;
const _viewsY0 = 1265;
const _viewsY1 = 1305;
const _lastRowX0 = 110;
const _lastRowX1 = 980;
const _lastRowY0 = 1440;
const _lastRowY1 = 1480;

void main() {
  setUpAll(() async {
    // The app's real faces, so the rendered card
    // carries true glyphs — the count-up proof reads
    // the mid-count number against the resting one,
    // and the test font's identical boxes would make
    // any two same-length numbers pixel-identical.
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

  testWidgets('the fact card lives its life on schedule, for real',
      (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to render with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // The render does REAL async work: it runs
    // inside runAsync (the smoke tests' pattern).
    final results = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave88_smoke_');
      final sourcePath = await makeSource(dir);
      final moment = smokeMoment();

      // The service over the REAL seams (recogniser
      // and face reader faked — this machine has
      // neither).
      final service = AppDirectClipService(
        runner: createDefaultRunner(),
        probe: createDefaultProbe(),
        momentFinder: createDefaultMomentFinder(),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        filesDirPath: () async => dir.path,
      );

      // The render: the plain style, the fact card
      // on, every fact known (the title, the
      // channel, 950,000 views).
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
        sourceTitle: 'Big Jets of the World',
        sourceAuthor: 'Aircraft Weekly',
        factCard: true,
        sourceViewCount: 950000,
      );

      // The card's window on this clip: 2.5–7.0.
      final before = await frameAt(made.filePath, 2.0, dir, 'before');
      final mid = await frameAt(made.filePath, 3.3, dir, 'mid');
      final rest = await frameAt(made.filePath, 5.5, dir, 'rest');
      final after = await frameAt(made.filePath, 8.0, dir, 'after');

      // The mid-count and resting views values
      // compared pixel by pixel (full resolution —
      // the count's proof is in the glyphs).
      var viewsDiffer = 0;
      for (var y = _viewsY0; y < _viewsY1; y++) {
        for (var x = _viewsX0; x < _viewsX1; x++) {
          final at = (y * 1080 + x) * 4;
          if ((mid.getUint8(at) - rest.getUint8(at)).abs() > 40) {
            viewsDiffer++;
          }
        }
      }

      return (
        size: (made.width, made.height),
        beforePanel: darkIn(before, 1080, _panelX0, _panelX1,
            _panelY0, _panelY1),
        beforeRow: brightIn(before, 1080, _lastRowX0, _lastRowX1,
            _lastRowY0, _lastRowY1),
        midPanel: darkIn(mid, 1080, _panelX0, _panelX1, _panelY0,
            _panelY1),
        midRow: brightIn(mid, 1080, _lastRowX0, _lastRowX1,
            _lastRowY0, _lastRowY1),
        midViews: brightIn(mid, 1080, _viewsX0, _viewsX1, _viewsY0,
            _viewsY1),
        restPanel: darkIn(rest, 1080, _panelX0, _panelX1, _panelY0,
            _panelY1),
        restRow: brightIn(rest, 1080, _lastRowX0, _lastRowX1,
            _lastRowY0, _lastRowY1),
        viewsDiffer: viewsDiffer,
        afterPanel: darkIn(after, 1080, _panelX0, _panelX1,
            _panelY0, _panelY1),
        afterRow: brightIn(after, 1080, _lastRowX0, _lastRowX1,
            _lastRowY0, _lastRowY1),
      );
    }))!;

    // The clip is the tall canvas.
    expect(results.size, (1080, 1920));
    // Before the card: no panel, no last row.
    expect(results.beforePanel, 0,
        reason: 'no panel may stand before the card\u2019s window');
    expect(results.beforeRow, 0);
    // Mid-count: the panel stands; the last row has
    // not appeared yet (it lands at card-local
    // 1.07 s; this frame is at 0.8); the running
    // count stands in the views value's place.
    expect(results.midPanel, greaterThan(500),
        reason: 'the panel should stand mid-count');
    expect(results.midRow, 0,
        reason: 'the stagger: the last row is not in yet at 0.8 s');
    expect(results.midViews, greaterThan(15),
        reason: 'the running count should stand mid-count');
    // At rest: the panel and every row stand, and
    // the views value's glyphs differ from the
    // mid-count frame's — the count moved.
    expect(results.restPanel, greaterThan(500));
    expect(results.restRow, greaterThan(25),
        reason: 'the last row stands once the card settles');
    expect(results.viewsDiffer, greaterThan(100),
        reason: 'the mid-count number differs from the final one');
    // After the card: panel and type gone again.
    expect(results.afterPanel, 0,
        reason: 'the panel must leave with the card');
    expect(results.afterRow, 0);
  });

  testWidgets('the card strip encodes with its frames and duration',
      (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to encode with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    final results = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave88_strip_');
      final renderer = TitlePngRenderer();
      // The full fact set at half width (the strip's
      // shape is width-driven; the count is what
      // matters here).
      final data = buildFactCardData(
        title: 'Big Jets of the World',
        author: 'Aircraft Weekly',
        viewCount: 950000,
        sourceDuration: const Duration(seconds: 1200),
        sourceWidth: 1920,
        sourceHeight: 1080,
        momentStart: const Duration(seconds: 272),
      );
      // A two-second life at the strip's rate: twenty
      // frames, drawn and timed exactly as the
      // service times them.
      const lifeSeconds = 2.0;
      const frameSeconds = 1 / captionStripFps;
      final frameCount = (lifeSeconds * captionStripFps).round();
      final segments = <(String, int)>[];
      for (var k = 0; k < frameCount; k++) {
        final at = k * frameSeconds;
        final path = await renderer.renderFactCardFrame(
          data: data,
          state: factCardFrameAt(
            data,
            at,
            lifeSeconds: lifeSeconds,
            width: 540,
          ),
          width: 540,
          outputPath: '${dir.path}/fact_$k.png',
          accentArgb: 0xFFFFC24B,
        );
        final held = k == frameCount - 1
            ? lifeSeconds - at
            : frameSeconds;
        segments.add((path, (held * 1000).round()));
      }
      final stripPath = '${dir.path}/fact_card.apng';
      final encode = await Process.run(
        ffmpeg,
        captionStripArgs(
          segments: segments,
          width: 540,
          height: FactCardMetrics(540)
              .bandHeight(rowCount: 5, hasTitle: true)
              .round(),
          outputPath: stripPath,
        ),
      );
      expect(encode.exitCode, 0,
          reason: 'strip encode failed: ${encode.stderr}');

      // The strip's own numbers, from ffprobe: an
      // APNG carries no container duration (ffprobe
      // reports N/A for it), so the frame count at
      // the strip's known rate IS its duration.
      final framesRun = await Process.run(ffprobe, [
        '-v', 'error',
        '-count_frames',
        '-select_streams', 'v:0',
        '-show_entries', 'stream=nb_read_frames',
        '-of', 'csv=p=0',
        stripPath,
      ]);
      // A frame late in the strip: every row stands
      // (the count has landed by 1.53 s card-local).
      final frame = await frameAt(stripPath, 1.5, dir, 'stripframe');
      final metrics = FactCardMetrics(540);
      final rowsTop = (metrics.padTop +
              metrics.ruleHeight +
              metrics.gapAfterRule +
              metrics.titleLineHeight +
              metrics.gapAfterTitle)
          .round();
      final bandBottom = metrics
          .bandHeight(rowCount: 5, hasTitle: true)
          .round();
      return (
        frames: int.parse(framesRun.stdout.toString().trim()),
        rowsBright:
            brightIn(frame, 540, 30, 510, rowsTop + 4, bandBottom),
      );
    }))!;

    // The strip runs its two seconds at the strip's
    // rate: twenty frames (one either way is the
    // encoder's rounding, no more) — the frame count
    // at the known rate is the duration proof.
    expect(results.frames, inInclusiveRange(19, 21));
    expect(
      results.frames / captionStripFps,
      inInclusiveRange(1.9, 2.1),
    );
    // And its rows stand in the late frame.
    expect(results.rowsBright, greaterThan(30),
        reason: 'the strip\u2019s rows should stand in its late frame');
  });

  testWidgets('the dense graph\u2019s memory stays in the wave 83 league',
      (tester) async {
    if (!File(ffmpeg).existsSync()) {
      // Nothing to measure with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg not found at /usr/bin.');
      return;
    }

    final peakKb = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave88_mem_');
      final renderer = TitlePngRenderer();

      // A dense caption strip: 48 word states over a
      // 15-second clip (the wave 86 fixture's shape).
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
      // Wave 89: the strip encode takes the segments
      // themselves (looped inputs + the concat
      // filter) — no concat list any more.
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
          reason: 'caption strip encode failed: ${stripRun.stderr}');

      // The fact card's strip: its full 4.5 s life of
      // frames at the export width, encoded by the
      // same machinery.
      final data = buildFactCardData(
        title: 'Big Jets of the World',
        author: 'Aircraft Weekly',
        viewCount: 950000,
        sourceDuration: const Duration(seconds: 1200),
        sourceWidth: 1920,
        sourceHeight: 1080,
        momentStart: const Duration(seconds: 272),
      );
      const frameSeconds = 1 / captionStripFps;
      final factFrameCount =
          (factCardSeconds * captionStripFps).round();
      final factSegments = <(String, int)>[];
      for (var k = 0; k < factFrameCount; k++) {
        final at = k * frameSeconds;
        final path = await renderer.renderFactCardFrame(
          data: data,
          state: factCardFrameAt(
            data,
            at,
            lifeSeconds: factCardSeconds,
            width: 1080,
          ),
          width: 1080,
          outputPath: '${dir.path}/fact_$k.png',
          accentArgb: 0xFFFFC24B,
        );
        final held = k == factFrameCount - 1
            ? factCardSeconds - at
            : frameSeconds;
        factSegments.add((path, (held * 1000).round()));
      }
      final factStripPath = '${dir.path}/fact_card.apng';
      final factStripRun = await Process.run(
        ffmpeg,
        captionStripArgs(
          segments: factSegments,
          width: 1080,
          height: FactCardMetrics(1080)
              .bandHeight(rowCount: 5, hasTitle: true)
              .round(),
          outputPath: factStripPath,
        ),
      );
      expect(factStripRun.exitCode, 0,
          reason: 'fact strip encode failed: ${factStripRun.stderr}');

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

      // The title card and the title, drawn for real.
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

      // The export graph: the Showcase composition
      // PLUS the fact card — blur fill, the
      // brightClean grade, the gentle zoom, the
      // title card, the delayed title, the dense
      // caption strip, the fact strip, the loudness
      // even-out.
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
        factCard: FactCardOverlay(
          filePath: factStripPath,
          startSeconds: 2.5,
          seconds: factCardSeconds,
          topFraction: 0.56,
        ),
      );

      // The render under the measurer (the wave 86
      // wrapper: python + getrusage RUSAGE_CHILDREN).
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
          reason: 'the dense graph failed: ${run.stderr}');
      final match =
          RegExp(r'PEAK_KB (\d+)').firstMatch('${run.stdout}');
      expect(match, isNotNull,
          reason: 'the wrapper reported no peak: ${run.stdout}');
      return int.parse(match!.group(1)!);
    }))!;

    // ignore: avoid_print
    print('Dense graph with fact card peak RSS: '
        '${(peakKb / 1024).toStringAsFixed(0)} MiB');
    // The wave 83 league: the strip graph measured
    // 887 MiB; the ceiling is 2 GiB — far under the
    // 4.8 GB graph that died on the phone in wave 82.
    expect(peakKb, lessThan(2 * 1024 * 1024));
  });
}
