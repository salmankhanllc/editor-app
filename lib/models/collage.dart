// collage.dart — the model for ONE collage: 2–4 photos laid into
// equal cells on one canvas, with a gap between the cells drawn
// in one flat background colour.
//
// A collage is deliberately NOT a photo edit and NOT a video
// project: it is a one-job door (Kapwing's one-job doors,
// KAPWING-TEARDOWN.md) — pick the photos, pick the shape, save.
// It therefore lives in its own model, with its own screen and
// its own command builder, and never touches the remembered
// photo edit or the project library.
//
// The geometry is defined HERE, once, as exact pixel maths, and
// both the command builder and the tests read it from here:
//   * Side by side — a 1920×1080 canvas; the photos stand in a
//     row, each cell the full height, the widths sharing 1920
//     with (count − 1) gaps of [gap] pixels between them.
//   * Stacked — the same idea turned: a 1080×1920 canvas, the
//     photos in a column sharing 1920 of height.
//   * Grid — a 1600×1600 canvas, 2×2, one gap each way.
// Cells are equal-sized: the shared length is divided evenly and
// the LAST cell absorbs the few leftover pixels (at most
// count − 1 of them), so every gap is EXACTLY [gap] wide and the
// canvas is EXACTLY the size above — the two facts a saved
// picture must never fudge.

/// How the photos are laid out on the collage canvas.
enum CollageLayout {
  // 2–4 photos standing in one row.
  sideBySide('Side by side'),

  // 2–4 photos stacked in one column.
  stacked('Stacked'),

  // Exactly 4 photos in a 2×2 grid.
  grid('Grid');

  const CollageLayout(this.label);

  /// The plain-words name the layout tiles show.
  final String label;
}

/// The flat colour the gaps (and only the gaps) are drawn in:
/// the video Background swatch set (the BackgroundColour values
/// in models/background_settings.dart) plus Black, which a
/// collage frame wants and the video background never needs
/// (its black is the bars themselves).
enum CollageBackground {
  white('White', 0xFFFFFFFF),
  yellow('Yellow', 0xFFFFEB3B),
  red('Red', 0xFFE53935),
  blue('Blue', 0xFF1E88E5),
  green('Green', 0xFF43A047),
  pink('Pink', 0xFFEC407A),
  black('Black', 0xFF000000);

  const CollageBackground(this.label, this.argb);

  /// The plain-words name the swatches show.
  final String label;

  /// The colour as a 32-bit ARGB value (the panels build a
  /// Flutter Color from it directly).
  final int argb;

  /// The colour as ffmpeg wants it: '0xRRGGBB' (uppercase hex,
  /// alpha dropped — the canvas is opaque by nature). The same
  /// format BackgroundColour.ffmpegColour produces.
  String get ffmpegColour =>
      '0x${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// The most photos a collage can hold (the grid's four).
const int collageMaxPhotos = 4;

/// The fewest photos a collage can hold (one photo is not a
/// collage — that is the photo editor's job).
const int collageMinPhotos = 2;

/// Everything a collage render needs, as one immutable value:
/// the photos in layout order, the layout, the gap in pixels
/// (0–40) and the gap colour. The screen holds one of these as
/// its state; the command builder and the preview service both
/// consume it, so the preview and the save can never disagree
/// about what the collage is.
class CollageSettings {
  /// The photo files, in the order they fill the cells.
  final List<String> photoPaths;

  /// How the photos are laid out.
  final CollageLayout layout;

  /// The gap between cells, in pixels (0–40).
  final int gap;

  /// The colour the gaps are drawn in.
  final CollageBackground background;

  const CollageSettings({
    this.photoPaths = const [],
    this.layout = CollageLayout.sideBySide,
    this.gap = 16,
    this.background = CollageBackground.white,
  });

  /// True when these settings can actually render: enough
  /// photos, and the grid only with its four.
  bool get canRender =>
      photoPaths.length >= collageMinPhotos &&
      photoPaths.length <= collageMaxPhotos &&
      (layout != CollageLayout.grid ||
          photoPaths.length == collageMaxPhotos);

  /// Returns a copy with the given fields replaced.
  CollageSettings copyWith({
    List<String>? photoPaths,
    CollageLayout? layout,
    int? gap,
    CollageBackground? background,
  }) {
    return CollageSettings(
      photoPaths: photoPaths ?? this.photoPaths,
      layout: layout ?? this.layout,
      gap: gap ?? this.gap,
      background: background ?? this.background,
    );
  }
}

/// The collage canvas's exact size for [layout] (the photo count
/// does not change it: a row is always 1920×1080, however many
/// photos share it).
({int width, int height}) collageCanvasSize(CollageLayout layout) {
  return switch (layout) {
    // The wide canvas: 1920 across, 1080 tall.
    CollageLayout.sideBySide => (width: 1920, height: 1080),
    // The tall canvas: the row turned on its side.
    CollageLayout.stacked => (width: 1080, height: 1920),
    // The square canvas.
    CollageLayout.grid => (width: 1600, height: 1600),
  };
}

/// The cells of a collage with [count] photos, in fill order:
/// each cell's position (x, y) and exact size. The shared length
/// (the canvas width for a row, the height for a column, both
/// for the grid) is divided evenly after the gaps are taken out;
/// the LAST cell along each axis absorbs the leftover pixels
/// (fewer than the cell count), so every gap is exactly [gap]
/// and the cells together meet the canvas edges exactly.
///
/// Throws an ArgumentError for a count the layout cannot hold
/// (the screen never asks: it only enables layouts that fit the
/// photos it has — this throw is the builder's seatbelt, not a
/// user-facing path).
List<({int x, int y, int width, int height})> collageCells({
  required CollageLayout layout,
  required int count,
  required int gap,
}) {
  // Divides [total] into [parts] cell lengths with [gap] pixels
  // between neighbours: the even share for every part but the
  // last, which absorbs the remainder — and each part's start
  // offset along the axis.
  List<({int start, int size})> divide(int total, int parts) {
    // The even share of what is left after the gaps.
    final share = (total - (parts - 1) * gap) ~/ parts;
    // The cells along the axis, in order.
    final cells = <({int start, int size})>[];
    for (var i = 0; i < parts; i++) {
      // This cell's start: the shares and gaps before it.
      final start = i * (share + gap);
      // This cell's size: the share, or — for the last cell —
      // everything up to the far edge (the share plus the
      // leftover pixels the even division could not place).
      final size =
          i == parts - 1 ? total - (parts - 1) * gap - (parts - 1) * share : share;
      cells.add((start: start, size: size));
    }
    return cells;
  }

  // The canvas this layout draws on.
  final canvas = collageCanvasSize(layout);
  switch (layout) {
    case CollageLayout.sideBySide:
      // A row needs 2–4 photos.
      if (count < collageMinPhotos || count > collageMaxPhotos) {
        throw ArgumentError('Side by side needs 2–4 photos, got $count');
      }
      // The widths share the canvas width; the height is whole.
      final widths = divide(canvas.width, count);
      return [
        for (final cell in widths)
          (x: cell.start, y: 0, width: cell.size, height: canvas.height),
      ];
    case CollageLayout.stacked:
      // A column needs 2–4 photos.
      if (count < collageMinPhotos || count > collageMaxPhotos) {
        throw ArgumentError('Stacked needs 2–4 photos, got $count');
      }
      // The heights share the canvas height; the width is whole.
      final heights = divide(canvas.height, count);
      return [
        for (final cell in heights)
          (x: 0, y: cell.start, width: canvas.width, height: cell.size),
      ];
    case CollageLayout.grid:
      // The grid is exactly 2×2.
      if (count != collageMaxPhotos) {
        throw ArgumentError('Grid needs 4 photos, got $count');
      }
      // The columns and the rows divide the square the same way.
      final cols = divide(canvas.width, 2);
      final rows = divide(canvas.height, 2);
      return [
        // Row-major: top-left, top-right, bottom-left, bottom-right.
        for (final row in rows)
          for (final col in cols)
            (x: col.start, y: row.start, width: col.size, height: row.size),
      ];
  }
}
