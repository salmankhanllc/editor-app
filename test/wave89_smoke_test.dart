// wave89_smoke_test.dart — WAVE 89's Hook Teaser and
// End Card END-TO-END with the REAL ffmpeg and the
// REAL render pipeline (the recogniser and the face
// reader stay behind their fakes — this machine has
// neither; the fixture frames full-frame).
//
// The source is blue except for seconds 8–12, which
// are red — so "the peak's content" is a colour a
// frame grab can swear to:
//   * TEASER render (moment 2–14, peak at 10): the
//     clip must run ~14 s (12 + the 2 s teaser);
//     t=1.0 is RED (the teaser: the peak's own
//     seconds, up front); t=3.0 is BLUE (the moment
//     playing from its own start); t=10.0 is RED
//     again (the peak at its natural place, teaser
//     length later); and the caption band carries
//     type at t=5.0 (a word's shifted time) but NONE
//     at t=1.0 (the teaser carries no captions).
//   * END CARD render (same moment, the card on):
//     the clip must run ~14 s (12 + the 2 s card);
//     t=11.0 is the moment's blue; t=13.0 is the
//     card — a near-black frame with the channel
//     name's white type standing on it.
//
// Requires ffmpeg + ffprobe on the machine (present
// on this VM at /usr/bin). Skips itself on machines
// without them.

import 'dart:io';
import 'dart:ui' as ui;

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

// The synthetic source: 20 seconds, 640x360 — blue
// (0x1E40FF) for 0–8 s and 12–20 s, red (0xFF2020)
// for 8–12 s, with a quiet tone throughout.
Future<String> makeSource(Directory dir) async {
  final sourcePath = '${dir.path}/source.mp4';
  final gen = await Process.run(ffmpeg, [
    '-y',
    '-f', 'lavfi', '-i',
    'color=c=0x1E40FF:size=640x360:duration=8:rate=24',
    '-f', 'lavfi', '-i',
    'color=c=0xFF2020:size=640x360:duration=4:rate=24',
    '-f', 'lavfi', '-i',
    'color=c=0x1E40FF:size=640x360:duration=8:rate=24',
    '-f', 'lavfi', '-i',
    'sine=frequency=200:sample_rate=44100:duration=20',
    '-filter_complex', '[0:v][1:v][2:v]concat=n=3:v=1:a=0[v]',
    '-map', '[v]', '-map', '3:a',
    '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
    '-c:a', 'aac',
    sourcePath,
  ]);
  expect(gen.exitCode, 0, reason: 'source failed: ${gen.stderr}');
  return sourcePath;
}

// The moment the renders use: seconds 2–14 (a 12 s
// clip), its peak at 10 — inside the red stretch —
// with heard words across source 4–8 so the caption
// strip has words to draw.
ClipMoment smokeMoment() {
  return ClipMoment(
    start: const Duration(seconds: 2),
    end: const Duration(seconds: 14),
    peakAt: const Duration(seconds: 10),
    peakDb: -6,
    louderDb: 24,
    score: 90,
    segments: [
      RecognizedSegment(
        text: 'the blue part plays here',
        start: const Duration(seconds: 4),
        end: const Duration(seconds: 8),
        words: [
          for (var i = 0; i < 4; i++)
            RecognizedWord(
              word: ['the', 'blue', 'part', 'plays'][i],
              start: Duration(seconds: 4 + i),
              end: Duration(seconds: 5 + i),
            ),
        ],
      ),
    ],
    title: 'the blue part plays here',
  );
}

// One frame of [video] at [seconds], decoded to raw
// RGBA bytes (the wave 88 smoke's own helper shape).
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

// The mean colour of a rectangle, as (r, g, b).
(int, int, int) meanColour(
  ByteData raw,
  int width,
  int x0,
  int x1,
  int y0,
  int y1,
) {
  var r = 0, g = 0, b = 0, n = 0;
  for (var y = y0; y < y1; y += 3) {
    for (var x = x0; x < x1; x += 3) {
      final at = (y * width + x) * 4;
      r += raw.getUint8(at);
      g += raw.getUint8(at + 1);
      b += raw.getUint8(at + 2);
      n++;
    }
  }
  return (r ~/ n, g ~/ n, b ~/ n);
}

// How many bright pixels stand in a rectangle (all
// channels past 180: white type counts; the red and
// the blue of the picture never do).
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

// How many near-black pixels stand in a rectangle
// (the end card's ground detector: the card is
// 0x11-dark; the picture never is).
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

// The picture's probe region on the tall canvas: the
// fitted 640x360 frame's middle (clear of the title
// at the top and the caption band below).
const _picX0 = 300;
const _picX1 = 780;
const _picY0 = 800;
const _picY1 = 1050;

// The caption band's region on this layout: the
// strip stands at 0.17 of the height (under the
// title, over the picture's top — the full-frame
// layout's standing place, read off the export
// graph), its letters at the strip's top.
const _capX0 = 100;
const _capX1 = 980;
const _capY0 = 330;
const _capY1 = 480;

void main() {
  setUpAll(() async {
    // The app's real faces, so the end card carries
    // true glyphs (the wave 88 smoke's own loading).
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
      recognizer: FakeCaptionRecognizer(),
      faceFinder: FakeFaceFinder(),
      layoutService: FakeClipLayoutService(dir),
      filesDirPath: () async => dir.path,
    );
  }

  testWidgets('the teaser opens the clip with the peak, then the '
      'moment plays whole', (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final results = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave89_teaser_');
      final sourcePath = await makeSource(dir);
      final moment = smokeMoment();
      final made = await serviceFor(dir).render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 20),
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.classic,
        hookTeaser: true,
      );
      // The frames the proof reads.
      final teaserFrame = await frameAt(made.filePath, 1.0, dir, 't1');
      final startFrame = await frameAt(made.filePath, 3.0, dir, 't3');
      final peakFrame = await frameAt(made.filePath, 10.0, dir, 't10');
      final wordFrame = await frameAt(made.filePath, 5.5, dir, 't5');
      return (
        duration: made.duration,
        teaserColour: meanColour(teaserFrame, 1080, _picX0, _picX1, _picY0, _picY1),
        startColour: meanColour(startFrame, 1080, _picX0, _picX1, _picY0, _picY1),
        peakColour: meanColour(peakFrame, 1080, _picX0, _picX1, _picY0, _picY1),
        teaserCaptions: brightIn(teaserFrame, 1080, _capX0, _capX1, _capY0, _capY1),
        wordCaptions: brightIn(wordFrame, 1080, _capX0, _capX1, _capY0, _capY1),
      );
    }))!;

    // The clip grew by the teaser: 12 s of moment +
    // ~2 s of teaser.
    expect(
      results.duration.inMilliseconds,
      allOf(greaterThan(13400), lessThan(14600)),
      reason: 'duration was ${results.duration}',
    );
    // t=1.0 is the teaser: the peak's red.
    expect(results.teaserColour.$1, greaterThan(150),
        reason: 'teaser colour ${results.teaserColour}');
    expect(results.teaserColour.$3, lessThan(110));
    // t=3.0 is the moment from its own start: blue.
    expect(results.startColour.$3, greaterThan(150),
        reason: 'start colour ${results.startColour}');
    expect(results.startColour.$1, lessThan(110));
    // t=10.0 is the peak at its natural place: red
    // again.
    expect(results.peakColour.$1, greaterThan(150),
        reason: 'peak colour ${results.peakColour}');
    expect(results.peakColour.$3, lessThan(110));
    // No captions over the teaser; captions stand at
    // the word's shifted time.
    expect(results.teaserCaptions, lessThan(40),
        reason: 'teaser captions ${results.teaserCaptions}');
    expect(results.wordCaptions, greaterThan(200),
        reason: 'word captions ${results.wordCaptions}');
  });

  testWidgets('the end card closes the clip with the channel\u2019s '
      'name', (tester) async {
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }
    final results = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('wave89_card_');
      final sourcePath = await makeSource(dir);
      final moment = smokeMoment();
      final made = await serviceFor(dir).render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 20),
        moment: moment,
        title: moment.title,
        token: DirectClipToken(),
        onProgress: (_, _) {},
        style: ClipStyle.classic,
        sourceAuthor: 'Aircraft Weekly',
        endCard: true,
      );
      // The frames the proof reads: the moment's own
      // picture late in the clip, then the card. The
      // dark counts read the band between the title
      // (top) and the caption band (below): picture
      // and blurred fill on the content frame, the
      // card's dark ground on the card frame.
      final content = await frameAt(made.filePath, 11.0, dir, 'c11');
      final card = await frameAt(made.filePath, 13.0, dir, 'c13');
      return (
        duration: made.duration,
        contentDark: darkIn(content, 1080, 60, 1020, 500, 1050),
        cardDark: darkIn(card, 1080, 60, 1020, 500, 1050),
        cardType: brightIn(card, 1080, 140, 940, 700, 1250),
        cardColour: meanColour(card, 1080, _picX0, _picX1, _picY0, _picY1),
      );
    }))!;

    // The clip grew by the card: 12 s of moment +
    // ~2 s of card.
    expect(
      results.duration.inMilliseconds,
      allOf(greaterThan(13400), lessThan(14600)),
      reason: 'duration was ${results.duration}',
    );
    // The moment's own frame is picture, not card:
    // almost nothing near-black across the frame.
    expect(results.contentDark, lessThan(3000),
        reason: 'content dark ${results.contentDark}');
    // The card frame is the near-black ground…
    expect(results.cardDark, greaterThan(60000),
        reason: 'card dark ${results.cardDark}');
    // …with the channel name's white type standing
    // on it, in the card's middle band.
    expect(results.cardType, greaterThan(150),
        reason: 'card type ${results.cardType}');
  });
}
