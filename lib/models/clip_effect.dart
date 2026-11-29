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
}
