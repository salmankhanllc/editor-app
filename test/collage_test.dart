// collage_test.dart — the collage geometry and command builder,
// unit-tested exactly: canvas sizes per layout, cell positions
// with EXACT gaps (the last cell absorbs the division's
// leftover), the grid's 4-photo rule, and the ffmpeg argument
// list the builder composes (cells cover-scaled and cropped,
// the colour canvas input, the overlay chain, one JPEG frame).

import 'package:editor/engine/collage_command_builder.dart';
import 'package:editor/models/collage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('collage geometry', () {
    test('canvas sizes are the layout constants', () {
      // The row is wide, the column is tall, the grid is square.
      expect(collageCanvasSize(CollageLayout.sideBySide),
          (width: 1920, height: 1080));
      expect(collageCanvasSize(CollageLayout.stacked),
          (width: 1080, height: 1920));
      expect(
          collageCanvasSize(CollageLayout.grid), (width: 1600, height: 1600));
    });

    test('a row of 2 with no gap halves the canvas exactly', () {
      // The simplest division: two 960×1080 cells, edge to edge.
      final cells =
          collageCells(layout: CollageLayout.sideBySide, count: 2, gap: 0);
      expect(cells, [
        (x: 0, y: 0, width: 960, height: 1080),
        (x: 960, y: 0, width: 960, height: 1080),
      ]);
    });

    test('gaps are exact and the last cell absorbs the leftover', () {
      // 1920 wide, 3 photos, 7px gaps: the share is
      // (1920 − 14) ~/ 3 = 635, leaving 1 pixel — the last cell
      // is 636 wide, both gaps stay exactly 7.
      final cells =
          collageCells(layout: CollageLayout.sideBySide, count: 3, gap: 7);
      expect(cells.map((c) => c.width), [635, 635, 636]);
      expect(cells.map((c) => c.x), [0, 642, 1284]);
      // Gap 1: between cell 0's end and cell 1's start.
      expect(cells[1].x - (cells[0].x + cells[0].width), 7);
      // Gap 2: between cell 1's end and cell 2's start.
      expect(cells[2].x - (cells[1].x + cells[1].width), 7);
      // The last cell meets the canvas edge exactly.
      expect(cells[2].x + cells[2].width, 1920);
    });

    test('a column divides the height the same way', () {
      // 1920 tall, 4 photos, 40px gaps: share (1920 − 120) ~/ 4
      // = 450 exactly, so all four cells are equal.
      final cells =
          collageCells(layout: CollageLayout.stacked, count: 4, gap: 40);
      expect(cells.map((c) => c.height), [450, 450, 450, 450]);
      expect(cells.map((c) => c.y), [0, 490, 980, 1470]);
      expect(cells.every((c) => c.x == 0 && c.width == 1080), isTrue);
      // The last cell meets the bottom edge exactly.
      expect(cells[3].y + cells[3].height, 1920);
    });

    test('the grid is 2×2 over the square, row-major', () {
      // 1600 square, 20px gap: cells 790×790, one gap each way.
      final cells =
          collageCells(layout: CollageLayout.grid, count: 4, gap: 20);
      expect(cells, [
        (x: 0, y: 0, width: 790, height: 790),
        (x: 810, y: 0, width: 790, height: 790),
        (x: 0, y: 810, width: 790, height: 790),
        (x: 810, y: 810, width: 790, height: 790),
      ]);
    });

    test('the grid refuses any count but 4', () {
      // The geometry is the builder's seatbelt: a wrong count
      // throws instead of drawing a broken collage.
      expect(
        () => collageCells(layout: CollageLayout.grid, count: 3, gap: 8),
        throwsArgumentError,
      );
      expect(
        () => collageCells(layout: CollageLayout.sideBySide, count: 1, gap: 8),
        throwsArgumentError,
      );
      expect(
        () => collageCells(layout: CollageLayout.stacked, count: 5, gap: 8),
        throwsArgumentError,
      );
    });

    test('canRender follows the counts and the grid rule', () {
      // Too few photos: never.
      expect(
          const CollageSettings(photoPaths: ['a.jpg']).canRender, isFalse);
      // Two photos side by side: yes.
      expect(
          const CollageSettings(photoPaths: ['a.jpg', 'b.jpg']).canRender,
          isTrue);
      // Three photos in the grid: no — the grid needs its four.
      expect(
          const CollageSettings(
            photoPaths: ['a.jpg', 'b.jpg', 'c.jpg'],
            layout: CollageLayout.grid,
          ).canRender,
          isFalse);
      // Four in the grid: yes.
      expect(
          const CollageSettings(
            photoPaths: ['a.jpg', 'b.jpg', 'c.jpg', 'd.jpg'],
            layout: CollageLayout.grid,
          ).canRender,
          isTrue);
    });
  });

  group('collage command builder', () {
    // The builder under test (stateless).
    const builder = CollageCommandBuilder();

    // A 3-photo row with a 10px gap on red.
    const settings = CollageSettings(
      photoPaths: ['/photos/a.jpg', '/photos/b.jpg', '/photos/c.jpg'],
      layout: CollageLayout.sideBySide,
      gap: 10,
      background: CollageBackground.red,
    );

    test('inputs are the photos, then the colour canvas', () {
      // The full argument list's head: -y, one -i per photo,
      // then the lavfi colour source at the canvas size in the
      // gap colour (red = 0xE53935).
      final args = builder.build(settings: settings, outputPath: '/out.jpg');
      expect(args.sublist(0, 11), [
        '-y',
        '-i', '/photos/a.jpg',
        '-i', '/photos/b.jpg',
        '-i', '/photos/c.jpg',
        '-f', 'lavfi',
        '-i', 'color=c=0xE53935:s=1920x1080',
      ]);
    });

    test('each photo is cover-scaled and cropped to its cell', () {
      // Cells for 3 across 1920 with 10px gaps: the share is
      // (1920 − 20) ~/ 3 = 633, leftover 1: widths 633, 633, 634
      // at x 0, 643, 1286.
      final args = builder.build(settings: settings, outputPath: '/out.jpg');
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(
        graph,
        contains('[0:v]scale=633:1080:force_original_aspect_ratio=increase'
            ',crop=633:1080,setsar=1[cell0]'),
      );
      expect(
        graph,
        contains('[1:v]scale=633:1080:force_original_aspect_ratio=increase'
            ',crop=633:1080,setsar=1[cell1]'),
      );
      expect(
        graph,
        contains('[2:v]scale=634:1080:force_original_aspect_ratio=increase'
            ',crop=634:1080,setsar=1[cell2]'),
      );
    });

    test('the cells overlay the canvas at their exact positions', () {
      // The canvas is input 3 (after the three photos); the
      // overlays chain at the cells' x positions.
      final args = builder.build(settings: settings, outputPath: '/out.jpg');
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(graph, contains('[3:v]format=yuvj420p[canvas]'));
      expect(graph, contains('[canvas][cell0]overlay=x=0:y=0[cov0]'));
      expect(graph, contains('[cov0][cell1]overlay=x=643:y=0[cov1]'));
      expect(graph, contains('[cov1][cell2]overlay=x=1286:y=0[vpre]'));
      expect(graph, contains('[vpre]format=yuvj420p[vout]'));
    });

    test('the export takes one high-quality JPEG frame', () {
      // The argument list's tail: map the finished picture, one
      // frame, q:v 2, the output path.
      final args = builder.build(settings: settings, outputPath: '/out.jpg');
      expect(args.sublist(args.length - 7),
          ['-map', '[vout]', '-frames:v', '1', '-q:v', '2', '/out.jpg']);
    });

    test('the preview is the same graph, downscaled', () {
      // Same inputs and cell chains; a scale-down after [vpre]
      // and the preview's lower quality.
      final args =
          builder.buildPreview(settings: settings, outputPath: '/prev.jpg');
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(graph, contains('[canvas][cell0]overlay=x=0:y=0[cov0]'));
      expect(graph, contains("[vpre]scale=w='min(720,iw)':h=-2[pscaled]"));
      expect(graph, contains('[pscaled]format=yuvj420p[vout]'));
      expect(args.sublist(args.length - 7),
          ['-map', '[vout]', '-frames:v', '1', '-q:v', '4', '/prev.jpg']);
    });

    test('the grid canvas is the square in the chosen colour', () {
      // 4 photos, grid, black gaps: the colour source is
      // 1600x1600 black, and the last overlay lands at the
      // bottom-right cell (810, 810) for a 20px gap.
      const grid = CollageSettings(
        photoPaths: ['/p/1.jpg', '/p/2.jpg', '/p/3.jpg', '/p/4.jpg'],
        layout: CollageLayout.grid,
        gap: 20,
        background: CollageBackground.black,
      );
      final args = builder.build(settings: grid, outputPath: '/out.jpg');
      expect(args, contains('color=c=0x000000:s=1600x1600'));
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(graph, contains('overlay=x=810:y=810[vpre]'));
    });
  });
}
