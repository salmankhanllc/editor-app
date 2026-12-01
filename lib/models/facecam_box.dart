// facecam_box.dart — the facecam rectangle for the Clipper
// Layout bake (wave 67): where the streamer's camera picture
// sits inside the source frame, remembered per clip so the
// Layout sheet reopens with the box where the user left it.
//
// The box is stored as FRACTIONS of the frame (x and w of the
// frame's width, y and h of its height), so the same box
// means the same place whatever the source's pixel size —
// the geometry (engine/layout_geometry.dart) turns the
// fractions into the bake's pixel crop. The default is the
// usual streamer corner: in from the top-left by 3%, taking
// 30% of the width and 30% of the height.

// One facecam rectangle, as fractions of the frame.
class FacecamBox {
  // The box's left edge, as a fraction of the frame's width.
  final double x;

  // The box's top edge, as a fraction of the frame's height.
  final double y;

  // The box's width, as a fraction of the frame's width.
  final double w;

  // The box's height, as a fraction of the frame's height.
  final double h;

  // Creates a box; the defaults are the streamer corner the
  // Layout sheet opens with (see the file note).
  const FacecamBox({
    this.x = 0.03,
    this.y = 0.03,
    this.w = 0.30,
    this.h = 0.30,
  });

  // The box every clip starts with, before the user moves it.
  static const FacecamBox defaultBox = FacecamBox();

  // The smallest box the sheet allows, as a frame fraction:
  // below this a drag handle would be unusable and a crop
  // would be a sliver. The state's setter and the JSON read
  // both pin to it, so a stored box is always one the sheet
  // can show.
  static const double minSize = 0.08;

  // This box pinned inside the frame: the size held to
  // [minSize]..1 of the frame, the position held so the box
  // never hangs off an edge. Every write path (the sheet's
  // drag, the state's setter, the JSON read) goes through
  // here, so no stored box can point outside the picture.
  FacecamBox clamped() {
    // The size first: the position's room depends on it.
    final cw = w.clamp(minSize, 1.0).toDouble();
    final ch = h.clamp(minSize, 1.0).toDouble();
    // Then the position, against the room the size leaves.
    return FacecamBox(
      x: x.clamp(0.0, 1.0 - cw).toDouble(),
      y: y.clamp(0.0, 1.0 - ch).toDouble(),
      w: cw,
      h: ch,
    );
  }

  // Returns a copy with the given fields changed (the sheet's
  // drag builds the moved box this way).
  FacecamBox copyWith({double? x, double? y, double? w, double? h}) {
    return FacecamBox(
      x: x ?? this.x,
      y: y ?? this.y,
      w: w ?? this.w,
      h: h ?? this.h,
    );
  }

  // This box as a plain JSON map — the four fractions, stored
  // with the clip (Clip.toJson carries it under 'facecam').
  Map<String, dynamic> toJson() {
    return {'x': x, 'y': y, 'w': w, 'h': h};
  }

  // Rebuilds a box from its toJson map, leniently: a missing
  // or non-numeric field falls back to the default box's
  // value for that field, and the whole is pinned by
  // [clamped] — a save written before the Layout existed (no
  // map at all is the caller's case) or a hand-mangled one
  // can never produce a box outside the frame.
  factory FacecamBox.fromJson(Map<String, dynamic> json) {
    // One field's read: a stored number, else the default.
    double read(String key, double fallback) {
      final value = json[key];
      return value is num ? value.toDouble() : fallback;
    }

    return FacecamBox(
      x: read('x', defaultBox.x),
      y: read('y', defaultBox.y),
      w: read('w', defaultBox.w),
      h: read('h', defaultBox.h),
    ).clamped();
  }
}
