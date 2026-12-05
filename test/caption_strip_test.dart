// caption_strip_test.dart — WAVE 83: the Direct Clips
// caption strip's pure pieces — the timeline walk that
// lays the drawn states and the blanks between them
// over the clip (captionStripSegments), the encode's
// argument list (captionStripArgs), and the PNG header
// reader the strip's canvas is sized by (pngSizeOf).

import 'dart:io';

import 'package:editor/engine/direct_clip_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A state standing [startMs]–[endMs] in the clip.
  CaptionStripState state(String path, int startMs, int endMs) =>
      CaptionStripState(pngPath: path, startMs: startMs, endMs: endMs);

  group('captionStripSegments', () {
    test('no states: no strip', () {
      expect(
        captionStripSegments(states: const [], gapPath: '/g.png', coverMs: 5000),
        isEmpty,
      );
    });

    test('one state over the whole span: one segment, '
        'no blanks', () {
      final segments = captionStripSegments(
        states: [state('/a.png', 0, 5000)],
        gapPath: '/g.png',
        coverMs: 5000,
      );
      expect(segments, [('/a.png', 5000)]);
    });

    test('blanks fill before, between and after the '
        'states', () {
      final segments = captionStripSegments(
        states: [state('/a.png', 1000, 2000), state('/b.png', 3500, 4000)],
        gapPath: '/g.png',
        coverMs: 5000,
      );
      expect(segments, [
        ('/g.png', 1000),
        ('/a.png', 1000),
        ('/g.png', 1500),
        ('/b.png', 500),
        ('/g.png', 1000),
      ]);
      // The segments tile the whole span exactly.
      expect(
        segments.fold<int>(0, (sum, s) => sum + s.$2),
        5000,
      );
    });

    test('the total rounds UP to the 100 ms frame tick', () {
      // A 1050 ms cover must not come back 1050: the
      // strip would end a frame-tick early against the
      // video it overlays.
      final segments = captionStripSegments(
        states: [state('/a.png', 0, 1050)],
        gapPath: '/g.png',
        coverMs: 1050,
      );
      expect(segments, [('/a.png', 1050), ('/g.png', 50)]);
      expect(segments.fold<int>(0, (sum, s) => sum + s.$2), 1100);
    });

    test('a state reaching past the cover stretches '
        'the total to its own end', () {
      final segments = captionStripSegments(
        states: [state('/a.png', 0, 1234)],
        gapPath: '/g.png',
        coverMs: 1000,
      );
      // 1234 rounds up to 1300; the state stands for
      // its full 1234 and a blank closes the tick.
      expect(segments, [('/a.png', 1234), ('/g.png', 66)]);
    });

    test('an overlap: the later state cuts the earlier '
        'one where it starts', () {
      final segments = captionStripSegments(
        states: [state('/a.png', 0, 2000), state('/b.png', 1200, 3000)],
        gapPath: '/g.png',
        coverMs: 3000,
      );
      expect(segments, [('/a.png', 1200), ('/b.png', 1800)]);
    });

    test('a state fully covered by a later one starting '
        'with it never appears', () {
      // Two lines starting together: the list's later
      // line draws on top in the per-line spelling, so
      // in the strip it simply IS the band there.
      final segments = captionStripSegments(
        states: [state('/a.png', 0, 2000), state('/b.png', 0, 800)],
        gapPath: '/g.png',
        coverMs: 2000,
      );
      expect(segments, [('/b.png', 800), ('/g.png', 1200)]);
    });

    test('states arrive out of order: the walk sorts '
        'them by their starts', () {
      final segments = captionStripSegments(
        states: [state('/b.png', 2000, 3000), state('/a.png', 0, 1000)],
        gapPath: '/g.png',
        coverMs: 3000,
      );
      expect(segments, [
        ('/a.png', 1000),
        ('/g.png', 1000),
        ('/b.png', 1000),
      ]);
    });

    test('a zero-length state shows nothing and breaks '
        'nothing', () {
      final segments = captionStripSegments(
        states: [state('/a.png', 1000, 1000), state('/b.png', 0, 2000)],
        gapPath: '/g.png',
        coverMs: 2000,
      );
      expect(segments, [('/b.png', 2000)]);
    });
  });

  group('captionStripArgs', () {
    test('the encode: concat in, padded RGBA frames at '
        'the strip rate, APNG out, capped at the total',
        () {
      final args = captionStripArgs(
        listPath: '/work/captions.txt',
        width: 1080,
        height: 132,
        total: const Duration(seconds: 45),
        outputPath: '/work/captions.apng',
      );
      expect(args, [
        '-f', 'concat',
        '-safe', '0',
        '-i', '/work/captions.txt',
        '-vf', 'format=rgba,pad=1080:132:0:0:color=0x00000000',
        '-r', '10',
        '-vsync', 'cfr',
        '-c:v', 'apng',
        '-pix_fmt', 'rgba',
        '-t', '45.000',
        '/work/captions.apng',
      ]);
    });
  });

  group('pngSizeOf', () {
    // A scratch folder for the header fixtures.
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('strip_png_test');
    });
    tearDown(() async {
      await dir.delete(recursive: true);
    });

    test('reads the width and height out of a real '
        'header', () async {
      // A minimal PNG: signature, then the IHDR chunk
      // (length, name, width, height big-endian).
      final path = '${dir.path}/a.png';
      await File(path).writeAsBytes([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
        0x00, 0x00, 0x00, 0x0D, // IHDR length
        0x49, 0x48, 0x44, 0x52, // 'IHDR'
        0x00, 0x00, 0x04, 0x38, // width 1080
        0x00, 0x00, 0x00, 0x84, // height 132
        0x08, 0x06, 0x00, 0x00, 0x00, // the rest of IHDR
      ]);
      expect(await pngSizeOf(path), (1080, 132));
    });

    test('a file that is not a PNG answers null', () async {
      final path = '${dir.path}/a.png';
      await File(path).writeAsBytes(List.filled(40, 7));
      expect(await pngSizeOf(path), isNull);
    });

    test('a missing file answers null', () async {
      expect(await pngSizeOf('${dir.path}/nope.png'), isNull);
    });
  });
}
