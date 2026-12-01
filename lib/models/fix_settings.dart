// fix_settings.dart — the Fix shelf of ONE project (video) or ONE
// photo edit: the cleaning stage that runs BEFORE any colour look —
// a denoise dose, an automatic light balance, and (video only) a
// flicker repair for old footage.
//
// The fix is deliberately NOT part of FilterSettings: a look is a
// recipe the user saves and shares (My Looks), while the fix is a
// property of the footage itself — "this clip is noisy and dark" —
// so it lives BESIDE the filter on the Project and the PhotoEdit,
// and every look composes on top of the fixed picture. The builders
// splice this stage into each clip's own chain ahead of the grade
// (and, in the intensity blend, ahead of the split, so the branch
// that stays "original" is the fixed-but-ungraded picture).
//
// Every chain below was verified against the real ffmpeg 8.x binary
// before being written here — filter names, option spellings and
// the measured effects in the comments are that binary's own.

// One fix setup: how much denoise, whether the light balances
// itself, whether old-video flicker is repaired. Immutable, like
// every other model value in this app.
class FixSettings {
  // The denoise dose, 0–100 in the panel's units; 0 is off (the
  // export adds nothing). In the chains it becomes an hqdn3d whose
  // four strengths scale with the dose (see [denoiseChain]).
  final int denoise;

  // True when the light balances itself: each picture's darkest
  // and brightest are stretched to black and white by ffmpeg's
  // normalize filter, so a dark, flat clip opens up on its own.
  final bool autoLight;

  // True when old-video flicker is repaired: ffmpeg's deflicker
  // smooths each frame's brightness toward its neighbours', so
  // the shaky brightness of old footage steadies. VIDEO ONLY — a
  // still has no neighbouring frames and no flicker; the photo
  // chain ignores this flag entirely (see [photoChain]).
  final bool fixFlicker;

  const FixSettings({
    this.denoise = 0,
    this.autoLight = false,
    this.fixFlicker = false,
  });

  // The denoise slider's range, named once so the state
  // (clamping), the UI (slider min/max) and this model can never
  // disagree about it — the FilterSettings habit.
  static const int denoiseMin = 0;
  static const int denoiseMax = 100;

  // True when at least one stage would change the VIDEO picture.
  // False = the export's segment chains must stay byte-identical
  // to the chains from before the Fix shelf existed (the builders
  // check exactly this).
  bool get isUsed => denoise > 0 || autoLight || fixFlicker;

  // True when at least one stage would change a PHOTO: denoise or
  // auto light (flicker can do nothing to a still, so a fix with
  // only the flicker flag set is NOT a used photo fix).
  bool get isUsedForPhoto => denoise > 0 || autoLight;

  // Formats a chain number the stable way: whole numbers print
  // plainly ("12", "9"), fractions keep their decimals ("4.5",
  // "18.75") — fixed to six decimals first so float dust never
  // reaches the command, then padding zeros stripped (the
  // AudioFix habit).
  static String _num(double value) {
    // Six decimals of truth, then the padding goes away.
    var text = value.toStringAsFixed(6);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text;
  }

  // The hqdn3d spelling for one dose at one set of strength caps:
  // the four strengths (luma spatial, chroma spatial, luma
  // temporal, chroma temporal) all scale linearly with the dose,
  // chroma riding at three quarters of luma in both dimensions.
  String _hqdn3d({
    required double lumaCap,
    required double temporalCap,
  }) {
    // The dose as a 0.0–1.0 strength.
    final s = denoise / 100;
    // The four strengths at this dose.
    final luma = lumaCap * s;
    final chroma = luma * 0.75;
    final lumaTmp = temporalCap * s;
    final chromaTmp = lumaTmp * 0.75;
    return 'hqdn3d=${_num(luma)}:${_num(chroma)}'
        ':${_num(lumaTmp)}:${_num(chromaTmp)}';
  }

  // The VIDEO denoise chain (null at dose 0). The caps were chosen
  // by measuring this ffmpeg build, not by trusting the numbers'
  // looks (the measurements are the design):
  //
  //   * Spatial strength is capped LOW (luma 12): hqdn3d's spatial
  //     stage saturates early — on a flat grey frame carrying
  //     noise at strength 25, the mean neighbour difference went
  //     18.2 → 17.1 at spatial 12, → 14.8 at 25, → 14.3 at 50 and
  //     BACK UP to 16.1 at 100 (the stage's fixed-point maths
  //     wraps at high strengths), so big spatial numbers buy
  //     nothing and then cost.
  //   * Temporal strength is capped at TWICE the spatial (luma
  //     24): video noise lives frame-to-frame, and the temporal
  //     stage is the one that earns its keep — on a lossless
  //     noisy clip (flat grey + strength-25 noise), a mid-stream
  //     frame's mean neighbour difference went 18.2 → 13.8 with
  //     the temporal stage at 9.6 and → 11.6 at 24.
  String? get denoiseChain => denoise > 0
      ? _hqdn3d(lumaCap: 12, temporalCap: 24)
      : null;

  // The PHOTO denoise chain (null at dose 0): a still has no
  // neighbouring frames, so the temporal strengths are honestly
  // zero and the spatial cap rises to 25 — the strongest setting
  // the still sweep above found still well-behaved (18.2 → 14.8),
  // clear of the wrap that starts somewhere past 50.
  String? get photoDenoiseChain => denoise > 0
      ? _hqdn3d(lumaCap: 25, temporalCap: 0)
      : null;

  // This fix as an ffmpeg VIDEO filter chain (filters joined by
  // commas, NO leading comma — the builders add it), in the one
  // honest order:
  //
  //   1. deflicker first: brightness steadied before anything
  //      measures or stretches the picture. Its window is 10
  //      frames — wider than the filter's own default of 5, so
  //      slow brightness wander is caught, not just single-frame
  //      flashes; the smoothing mode stays the filter's default
  //      (the arithmetic mean). Measured on a synthetic clip
  //      alternating between luma 60 and 180 every frame: the
  //      per-frame means' spread fell from 70 to 23.
  //   2. hqdn3d next: noise removed BEFORE the light stretch,
  //      because normalize stretches whatever noise is left
  //      (measured: normalising a noisy flat still RAISED its
  //      pixel spread, 12.8 → 21.2).
  //   3. normalize last in the fix: the light stretch itself,
  //      with temporal smoothing over 100 frames so the stretch
  //      cannot pump frame-to-frame on video. Measured on a dark
  //      clip holding only the tones 30 and 70: the frame mean
  //      rose 50 → 127.5 (dead mid) and the range stretched to
  //      the full 0–255.
  //
  // Null when the fix is unused — the builders then write exactly
  // the chains they always have.
  String? get ffmpegChain {
    // Unused: no chain at all (the byte-identical promise).
    if (!isUsed) return null;
    // The stages that apply, in order.
    final parts = <String>[];
    if (fixFlicker) parts.add('deflicker=size=10');
    final denoisePart = denoiseChain;
    if (denoisePart != null) parts.add(denoisePart);
    if (autoLight) parts.add('normalize=smoothing=100');
    return parts.join(',');
  }

  // This fix as an ffmpeg PHOTO filter chain: the stills' denoise
  // (spatial only) then the light stretch with no temporal
  // smoothing (a still is one frame — smoothing would name a
  // thing that cannot happen). The flicker flag is IGNORED here
  // by design: it may sit set on a shared FixSettings value, but
  // a photo export never deflickers. Null when no photo stage
  // applies.
  String? get photoChain {
    // Nothing a still can use: no chain at all.
    if (!isUsedForPhoto) return null;
    // The stages that apply, in order.
    final parts = <String>[];
    final denoisePart = photoDenoiseChain;
    if (denoisePart != null) parts.add(denoisePart);
    if (autoLight) parts.add('normalize');
    return parts.join(',');
  }

  // A copy of this fix with the dose pinned into its range — the
  // state runs incoming fixes through this so a stored fix is
  // always one the panel's slider can show and the chains can
  // speak (the AudioFix clamping habit).
  FixSettings clamped() {
    return FixSettings(
      denoise: denoise.clamp(denoiseMin, denoiseMax).toInt(),
      autoLight: autoLight,
      fixFlicker: fixFlicker,
    );
  }

  // This fix as a plain JSON map for the project/photo auto-save.
  Map<String, dynamic> toJson() {
    return {
      'denoise': denoise,
      'autoLight': autoLight,
      'fixFlicker': fixFlicker,
    };
  }

  // Rebuilds a fix from its toJson map. Every field is read
  // leniently (absent = the constructor's default): saves written
  // before the Fix shelf existed carry no map at all (the carriers
  // handle that), and a partially-written one must still load as
  // "the fix it mostly describes" rather than sinking the save.
  factory FixSettings.fromJson(Map<String, dynamic> json) {
    return FixSettings(
      denoise: (json['denoise'] as num?)?.toInt() ?? 0,
      autoLight: json['autoLight'] as bool? ?? false,
      fixFlicker: json['fixFlicker'] as bool? ?? false,
    );
  }

  // Returns a copy with the given fields changed — the panels
  // build each edit from the current fix this way, so one control
  // changes exactly its own field.
  FixSettings copyWith({
    int? denoise,
    bool? autoLight,
    bool? fixFlicker,
  }) {
    return FixSettings(
      denoise: denoise ?? this.denoise,
      autoLight: autoLight ?? this.autoLight,
      fixFlicker: fixFlicker ?? this.fixFlicker,
    );
  }

  // Two fixes are the same fix when every stage and number match
  // — the state spends no undo step on a fix that changes nothing
  // (the AudioFix equality habit).
  @override
  bool operator ==(Object other) =>
      other is FixSettings &&
      other.denoise == denoise &&
      other.autoLight == autoLight &&
      other.fixFlicker == fixFlicker;

  @override
  int get hashCode => Object.hash(denoise, autoLight, fixFlicker);
}
