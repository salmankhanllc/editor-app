// clip_effect.dart — the one visual effect applied to ONE clip.
//
// Unlike the filter look (which covers the whole project), an effect
// belongs to a single clip: it lives on the Clip value, so each clip
// on the timeline can carry a different one (or none), and changing
// it is an ordinary undoable edit like the clip's speed. This file
// only DESCRIBES the choice; the command builder puts the chain into
// the clip's segment graph, right after the filter step.
//
// Every chain below was verified against the real ffmpeg 8.x binary
// before being written here — filter names and options are the exact
// spellings that ffmpeg accepts.

// The named effects the Effects tool offers, one per clip.
enum ClipEffect {
  // No effect — the clip exports exactly as the filter step left it.
  none('None', ''),

  // Darkened corners that pull the eye to the middle of the frame.
  // PI/4 is a stronger angle (darker corners) than the vintage
  // filter preset's PI/5.
  vignette('Vignette', 'vignette=PI/4'),

  // The picture flipped left-to-right, like a mirror.
  mirror('Mirror', 'hflip'),

  // Colours inverted — the photographic negative.
  negative('Negative', 'negate'),

  // A gentle overall blur that softens hard edges.
  softBlur('Soft Blur', 'gblur=sigma=1.5'),

  // A strong sharpening pass — crisper edges than the Bright Clean
  // filter's light touch (5:5:0.8 there, 7:7:1.5 here).
  extraSharp('Extra Sharp', 'unsharp=7:7:1.5:7:7:0.0'),

  // A slow push-in: the picture grows smoothly by about 30% over
  // the clip's length, always centred. There is NO fixed chain for
  // this one — the growth is animated per frame and sized to the
  // clip, so the command builder composes it (scale with per-frame
  // evaluation, then a centre crop back to the canvas). [chain]
  // stays empty; [isSlowZoom] is how the builder recognises it.
  slowZoom('Slow Zoom', '');

  // Enums with fields need a const constructor.
  const ClipEffect(this.label, this.chain);

  // The name shown on the effect card in the Effects panel.
  final String label;

  // The ffmpeg filter chain for this effect ('' for none — and for
  // slowZoom, whose chain the builder composes per clip).
  final String chain;

  // True only for Slow Zoom, whose animated chain the builder must
  // compose from the clip's size and length.
  bool get isSlowZoom => this == ClipEffect.slowZoom;

  // True when this effect has a STRENGTH the Amount slider can
  // dose (Clip.effectAmount): its one parameter scales linearly
  // from nothing at 0 to the full [chain] at 100. Mirror and
  // Negative are NOT doseable — a flip and an inversion are on
  // or off, with no halfway state — and None has nothing to dose.
  bool get isDoseable =>
      this == ClipEffect.vignette ||
      this == ClipEffect.softBlur ||
      this == ClipEffect.extraSharp ||
      this == ClipEffect.slowZoom;

  // This effect's static chain at the given Amount dose
  // (0–100): each doseable effect's own parameter scaled
  // linearly — Vignette's angle, Soft Blur's sigma, Extra
  // Sharp's luma amount — so 100 returns [chain] EXACTLY as it
  // has always been spelled (the byte-identity the export tests
  // pin) and 0 returns '' (the effect leaves no trace in the
  // segment). The binary effects (Mirror, Negative) return
  // [chain] at every dose: the dose never reaches them. Slow
  // Zoom returns '' at every dose — its chain is animated, so
  // the command builder composes it from the dose itself.
  String chainForAmount(int amount) {
    switch (this) {
      // Nothing to apply, at any dose.
      case ClipEffect.none:
      // Animated: the builder composes this one (see above).
      case ClipEffect.slowZoom:
        return '';
      // Binary effects: the dose is ignored by design.
      case ClipEffect.mirror:
      case ClipEffect.negative:
        return chain;
      // Darkened corners: the angle is PI/4 at full dose.
      case ClipEffect.vignette:
        if (amount <= 0) return '';
        if (amount >= 100) return chain;
        // PI/4 × dose = PI × (amount / 400).
        return 'vignette=PI*${_doseText(amount / 400)}';
      // Overall blur: the sigma is 1.5 at full dose.
      case ClipEffect.softBlur:
        if (amount <= 0) return '';
        if (amount >= 100) return chain;
        return 'gblur=sigma=${_doseText(1.5 * amount / 100)}';
      // Sharpening: the luma amount is 1.5 at full dose (the
      // 7:7 kernel and the 0.0 chroma amount never change).
      case ClipEffect.extraSharp:
        if (amount <= 0) return '';
        if (amount >= 100) return chain;
        return 'unsharp=7:7:${_doseText(1.5 * amount / 100)}:7:7:0.0';
    }
  }
}

// Formats a dose-scaled parameter for an ffmpeg chain: at most
// four decimals and no trailing-zero dust (0.125 -> "0.125",
// 0.75 -> "0.75"), so generated commands stay short and stable.
// Four decimals is far finer than any of the scaled parameters
// can visibly differ by. (The command builder keeps its own
// copy of this habit for its expressions.)
String _doseText(double value) {
  // Four decimals at most, then strip the padding zeros and a
  // possibly orphaned decimal point.
  var text = value.toStringAsFixed(4);
  if (text.contains('.')) {
    text = text.replaceAll(RegExp(r'0+$'), '');
    if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  }
  return text;
}
