// audio_fix.dart — the Voice Fix toolbox of ONE clip: a noise gate,
// a two-step noise reduction, a compressor, a 3-band EQ and a
// limiter, applied to the clip's own sound in the export, before
// the project's music is mixed in.
//
// Like the clip's effect, the fix belongs to a single clip: it lives
// on the Clip value, so each clip can carry a different fix (or
// none), and changing it is an ordinary undoable edit. This file
// only DESCRIBES the settings; the command builder puts the chain
// into the clip's own audio segment, right after the speed stage —
// so the project's ducking, which keys off the clips' sound as it
// reaches the mix, hears the FIXED voice, not the raw one.
//
// The toolbox is the Audacity/Audition teardowns' shape: a small set
// of honest tools with named presets whose numbers are printed —
// nothing here is a magic "enhance" button, and every stage can be
// opened up and set by hand.
//
// Every chain below was verified against the real ffmpeg 8.x binary
// before being written here — filter names, option spellings and
// behaviours are the exact ones that binary accepts and performs.

import 'dart:math' as math;

// One clip's Voice Fix settings. Immutable, like every model value.
class AudioFix {
  // True when the noise gate is on: stretches quieter than
  // [gateThresholdDb] are pushed further down, so the hiss and room
  // noise BETWEEN words fades away while the words stay.
  final bool gateOn;

  // The gate's threshold in dB: sound below this level counts as
  // "quiet" for the gate. ffmpeg's agate takes the threshold as a
  // LINEAR amplitude, so [ffmpegChain] converts (see
  // [gateThresholdLinear]).
  final double gateThresholdDb;

  // How much steady noise (hiss, hum, room tone) the noise
  // reduction takes out, as a 0–100 dose: 0 = the stage is off and
  // never enters the chain. The dose compiles to ffmpeg afftdn's
  // noise reduction in dB — see [noiseReductionDb] for the map.
  // This is step 2 of the Noise Fix's two steps (Audacity's Noise
  // Reduction shape): step 1 is measuring the clip's own noise,
  // whose answer is [noiseFloorDb].
  final int noiseAmount;

  // The clip's measured noise floor in dB: the RMS level of the
  // quietest half-second inside the clip's trim, measured on the
  // SOURCE audio (before any speed stage) by the Noise Fix's
  // "Measure the noise" step (engine/noise_floor.dart). Null =
  // never measured — the reduction then runs on afftdn's own
  // default floor, which the panel says plainly works less well.
  //
  // The stored value is the true measurement. afftdn only
  // accepts a floor between -80 and -20 dB, so the CHAIN clamps
  // its copy into that range (see [ffmpegChain]); the stored
  // number the panel prints is never falsified to fit.
  //
  // A measured floor is a guide for the reduction, not a lab
  // value: the reduction stage sits AFTER the clip's speed stage
  // in the export chain, so at non-1x speeds it hears the sped
  // sound while the floor was measured on the source. The two
  // still describe the same hiss — only its pitch moved — and
  // the panel's copy never claims more than that.
  final double? noiseFloorDb;

  // True when the compressor is on: loud parts are pulled down
  // toward the quiet ones, then a fixed makeup gain lifts the whole
  // thing back up — the voice ends up steadier and louder overall.
  final bool compOn;

  // The compressor's ratio: how hard the loud parts are pulled
  // down (3 = a part 9 dB over the threshold comes out 3 dB over).
  final double compRatio;

  // True when the limiter is on: nothing in the clip's sound may
  // pass -1 dB, the ceiling every platform's player expects. This
  // is the one stage that can only ever turn things DOWN.
  final bool limiterOn;

  // The EQ gains in dB: the low shelf (bass, around 200 Hz), the
  // peaking band (the voice's body, 1 kHz) and the high shelf
  // (brightness, 4 kHz). Zero = that band leaves the sound alone
  // and its filter never enters the chain.
  final double eqLow;
  final double eqMid;
  final double eqHigh;

  const AudioFix({
    this.gateOn = false,
    this.gateThresholdDb = -35,
    this.noiseAmount = 0,
    this.noiseFloorDb,
    this.compOn = false,
    this.compRatio = 3,
    this.limiterOn = false,
    this.eqLow = 0,
    this.eqMid = 0,
    this.eqHigh = 0,
  });

  // The ranges, named once so the state (clamping), the UI (slider
  // min/max) and this model can never disagree about them — the
  // FilterSettings habit.
  static const double gateMinDb = -60;
  static const double gateMaxDb = -20;
  static const int noiseAmountMin = 0;
  static const int noiseAmountMax = 100;
  static const double ratioMin = 1.5;
  static const double ratioMax = 10;
  static const double eqMinDb = -12;
  static const double eqMaxDb = 12;

  // The noise dose's map: at 100 the reduction asks afftdn for
  // this many dB of noise reduction — the dose is a straight
  // fraction of it (60 → 14.4 dB). 24 dB is strong without being
  // destructive: measured on the real binary, a 60 dose with a
  // measured floor took a -35 dB hiss down by about 11.5 dB
  // while the voice above it moved by less than 0.1 dB.
  static const double noiseMaxReductionDb = 24;

  // The floor range afftdn itself accepts for its nf option
  // (its help: -80 to -20). The chain clamps the measured floor
  // into this range; the stored measurement is untouched.
  static const double afftdnFloorMinDb = -80;
  static const double afftdnFloorMaxDb = -20;

  // The sane range a stored floor is clamped into: an RMS level
  // can never pass 0 dB (full scale), and -100 dB is the noise
  // measurer's own "digital silence" answer (see
  // engine/noise_floor.dart), so nothing real lives outside.
  static const double floorMinDb = -100;
  static const double floorMaxDb = 0;

  // The limiter's ceiling as an ffmpeg amplitude: 0.89 is -1 dB
  // (20·log10(0.89) ≈ -1.01) — the "Master -1 dB" promise in one
  // number.
  static const double limiterCeiling = 0.89;

  // ── The named presets ──────────────────────────────────────────
  // Each preset is just a set of the same numbers the panel's own
  // switches and sliders set — choosing one fills the controls in,
  // and moving any control afterwards simply leaves the preset
  // behind (there is no hidden "preset mode"). The panel prints
  // the numbers, so a preset is a starting point the user can read,
  // not a black box.

  // No fix at all — the constructor's own values.
  static const AudioFix off = AudioFix();

  // The spoken-word starting point: gate at -35 dB to hush the
  // gaps, a gentle 3:1 compressor to steady the level, and a
  // little presence in the EQ's mid and top.
  static const AudioFix voice = AudioFix(
    gateOn: true,
    compOn: true,
    eqMid: 2,
    eqHigh: 1,
  );

  // For a voice recorded on a phone in a noisy room: a higher gate
  // (-30 dB) and a firmer compressor (4:1), the bass trimmed back
  // (room rumble lives there) and more presence up top.
  static const AudioFix voiceMemo = AudioFix(
    gateOn: true,
    gateThresholdDb: -30,
    compOn: true,
    compRatio: 4,
    eqLow: -2,
    eqMid: 3,
    eqHigh: 2,
  );

  // The finishing touch only: the -1 dB limiter, nothing else —
  // for a clip that already sounds right but peaks too hot for
  // posting.
  static const AudioFix master = AudioFix(limiterOn: true);

  // True when at least one stage would change the sound: a switch
  // on, a noise dose above zero, or an EQ band off zero. False =
  // the export's audio chain must stay byte-identical to the
  // chain from before Voice Fix existed (the builder checks
  // exactly this). A measured floor on its own is NOT a change:
  // it only guides the reduction, so a floor with the dose at 0
  // still exports byte-identical sound.
  bool get isUsed =>
      gateOn ||
      noiseAmount > 0 ||
      compOn ||
      limiterOn ||
      eqLow != 0 ||
      eqMid != 0 ||
      eqHigh != 0;

  // The gate threshold as the LINEAR amplitude ffmpeg's agate
  // expects: amplitude = 10^(dB/20). -35 dB → 0.017783. (pow
  // answers a num; the getter's contract is a double.)
  double get gateThresholdLinear =>
      math.pow(10, gateThresholdDb / 20).toDouble();

  // The dose as afftdn's noise reduction in dB: the straight
  // fraction of [noiseMaxReductionDb] (60 → 14.4).
  double get noiseReductionDb =>
      noiseAmount / noiseAmountMax * noiseMaxReductionDb;

  // The measured floor as afftdn's nf value: the measurement
  // clamped into the range the filter accepts (-80…-20). Only
  // called when a floor exists.
  double get _afftdnFloorDb => noiseFloorDb!
      .clamp(afftdnFloorMinDb, afftdnFloorMaxDb)
      .toDouble();

  // The noise reduction as an afftdn fragment, or '' when the
  // dose is 0 (the stage then never enters any chain — the
  // byte-identical promise). With [removedOnly] the fragment
  // carries afftdn's own noise output mode (om=noise, verified
  // in the filter's help on the real binary): the filter then
  // outputs ONLY the noise it took out — that is the "Hear
  // what's removed" preview's whole graph (engine/noise_
  // residual.dart), the exact removed part rather than a
  // subtraction trick.
  //
  // The nf option is spelled only when a floor was measured:
  // without one the filter keeps its own -50 dB default, and
  // the difference is the feature's honest core — measured on
  // the real binary, the same 14.4 dB reduction on a -35 dB
  // hiss removed about 11.5 dB with the measured floor and
  // about 0.3 dB without it.
  String _afftdn({required bool removedOnly}) {
    // No dose: no stage, in either mode.
    if (noiseAmount <= 0) return '';
    // The reduction itself, at the dose's dB.
    var fragment = 'afftdn=nr=${_num(noiseReductionDb)}';
    // The measured floor, when step 1 has been done.
    if (noiseFloorDb != null) fragment += ':nf=${_num(_afftdnFloorDb)}';
    // The removed-noise output mode, for the preview only.
    if (removedOnly) fragment += ':om=noise';
    return fragment;
  }

  // The reduction fragment as the EXPORT hears it: the cleaned
  // sound (afftdn's default output mode).
  String get noiseChain => _afftdn(removedOnly: false);

  // The reduction fragment as the PREVIEW hears it: only the
  // noise that was taken out.
  String get noiseRemovedChain => _afftdn(removedOnly: true);

  // Formats a chain number the stable way: whole numbers print
  // plainly ("3", "-2"), fractions keep their decimals ("1.5",
  // "0.017783") — fixed to six decimals first so float dust never
  // reaches the command, then padding zeros stripped.
  static String _num(double value) {
    // Six decimals of truth, then the padding goes away.
    var text = value.toStringAsFixed(6);
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text;
  }

  // This fix as an ffmpeg audio filter chain (filters joined by
  // commas, NO leading comma — the builder adds it), in the one
  // honest order: gate first (clean the quiet before anything
  // amplifies it), then the noise reduction (take the steady
  // floor out of the gated sound, BEFORE the compressor — its
  // makeup gain would otherwise lift the hiss along with the
  // voice), then the compressor (steady the level), then the EQ
  // bands low→mid→high (shape the tone of the steadied sound),
  // then the limiter last (the ceiling guards everything before
  // it, makeup gain included). Every stage that existed before
  // the noise reduction keeps its relative order — the new stage
  // is spliced in, nothing is reshuffled. '' when the fix is
  // unused — the builder then writes exactly the chain it
  // always has.
  //
  // Stage spellings, each verified against the real ffmpeg:
  //   * agate threshold is a linear amplitude (its help: 0 to 1),
  //     hence the dB conversion; ratio 2 with a 5 ms attack and a
  //     120 ms release opens and closes around words without
  //     chewing their edges.
  //   * afftdn's nr is the reduction in dB (its help: 0.01 to
  //     97) and nf the noise floor in dB (-80 to -20) — see
  //     [_afftdn] for the dose map and the measured difference
  //     the floor makes.
  //   * acompressor accepts its threshold and makeup in dB
  //     spelling ("-18dB", "6dB") — measured identical output to
  //     the linear spelling of the same values. The -18 dB
  //     threshold with 6 dB of makeup is the fixed, printed recipe:
  //     voices sit well above -18 dB, room noise mostly below it.
  //   * lowshelf / equalizer / highshelf are ffmpeg's own shelf
  //     and peaking filters; the mid band is one octave wide.
  //   * alimiter's "level" auto-levelling must be OFF: left on
  //     (its default) it normalises the limited sound back up and
  //     the -1 dB ceiling silently stops being a ceiling —
  //     measured on the real binary: limit=0.89 alone let a
  //     0 dB peak through at 0 dB; with level=false the same peak
  //     came out at exactly -1.01 dB, and a full export through
  //     AAC measured -1.00 dB true peak.
  String get ffmpegChain {
    // Unused: no chain at all (the byte-identical promise).
    if (!isUsed) return '';
    // The stages that apply, in order.
    final parts = <String>[];
    if (gateOn) {
      parts.add(
        'agate=threshold=${_num(gateThresholdLinear)}'
        ':ratio=2:attack=5:release=120',
      );
    }
    // The noise reduction, right after the gate (see the order
    // note above); '' at dose 0, so it simply never appears.
    final noise = noiseChain;
    if (noise.isNotEmpty) parts.add(noise);
    if (compOn) {
      parts.add(
        'acompressor=threshold=-18dB:ratio=${_num(compRatio)}'
        ':attack=10:release=200:makeup=6dB',
      );
    }
    if (eqLow != 0) parts.add('lowshelf=g=${_num(eqLow)}:f=200');
    if (eqMid != 0) {
      parts.add('equalizer=f=1000:width_type=o:width=1:g=${_num(eqMid)}');
    }
    if (eqHigh != 0) parts.add('highshelf=g=${_num(eqHigh)}:f=4000');
    if (limiterOn) parts.add('alimiter=limit=$limiterCeiling:level=false');
    return parts.join(',');
  }

  // A copy of this fix with every value pinned into its range —
  // the state runs incoming fixes through this so a stored fix is
  // always one the panel's sliders can show and the chain can
  // speak (the setMusicVolume clamping habit).
  AudioFix clamped() {
    return AudioFix(
      gateOn: gateOn,
      gateThresholdDb:
          gateThresholdDb.clamp(gateMinDb, gateMaxDb).toDouble(),
      // The dose pinned to its slider's range; the floor pinned
      // to the sane measurement range (never to afftdn's tighter
      // one — the stored number stays the true measurement).
      noiseAmount:
          noiseAmount.clamp(noiseAmountMin, noiseAmountMax).toInt(),
      noiseFloorDb: noiseFloorDb
          ?.clamp(floorMinDb, floorMaxDb)
          .toDouble(),
      compOn: compOn,
      compRatio: compRatio.clamp(ratioMin, ratioMax).toDouble(),
      limiterOn: limiterOn,
      eqLow: eqLow.clamp(eqMinDb, eqMaxDb).toDouble(),
      eqMid: eqMid.clamp(eqMinDb, eqMaxDb).toDouble(),
      eqHigh: eqHigh.clamp(eqMinDb, eqMaxDb).toDouble(),
    );
  }

  // This fix as a plain JSON map for the project auto-save.
  Map<String, dynamic> toJson() {
    return {
      'gateOn': gateOn,
      'gateThresholdDb': gateThresholdDb,
      'noiseAmount': noiseAmount,
      'noiseFloorDb': noiseFloorDb,
      'compOn': compOn,
      'compRatio': compRatio,
      'limiterOn': limiterOn,
      'eqLow': eqLow,
      'eqMid': eqMid,
      'eqHigh': eqHigh,
    };
  }

  // Rebuilds a fix from its toJson map. Every field is read
  // leniently (absent = the constructor's default): the map is a
  // newer key on an old clip, and a partially-written one must
  // still load as "the fix it mostly describes" rather than
  // sinking the whole project save.
  factory AudioFix.fromJson(Map<String, dynamic> json) {
    return AudioFix(
      gateOn: json['gateOn'] as bool? ?? false,
      gateThresholdDb: (json['gateThresholdDb'] as num?)?.toDouble() ?? -35,
      // Lenient like the rest: a save from before the Noise Fix
      // existed carries neither key — dose 0, never measured.
      noiseAmount: (json['noiseAmount'] as num?)?.toInt() ?? 0,
      noiseFloorDb: (json['noiseFloorDb'] as num?)?.toDouble(),
      compOn: json['compOn'] as bool? ?? false,
      compRatio: (json['compRatio'] as num?)?.toDouble() ?? 3,
      limiterOn: json['limiterOn'] as bool? ?? false,
      eqLow: (json['eqLow'] as num?)?.toDouble() ?? 0,
      eqMid: (json['eqMid'] as num?)?.toDouble() ?? 0,
      eqHigh: (json['eqHigh'] as num?)?.toDouble() ?? 0,
    );
  }

  // Returns a copy with the given fields changed — the panel builds
  // each edit from the clip's current fix this way, so one control
  // changes exactly its own field. [clearNoiseFloor] is the one
  // explicit exception to the "null means keep" rule: it sets the
  // measured floor back to null ("never measured"), the
  // FilterSettings clearLut habit — a nullable field cannot be
  // cleared by passing null, because null already means "keep".
  AudioFix copyWith({
    bool? gateOn,
    double? gateThresholdDb,
    int? noiseAmount,
    double? noiseFloorDb,
    bool clearNoiseFloor = false,
    bool? compOn,
    double? compRatio,
    bool? limiterOn,
    double? eqLow,
    double? eqMid,
    double? eqHigh,
  }) {
    return AudioFix(
      gateOn: gateOn ?? this.gateOn,
      gateThresholdDb: gateThresholdDb ?? this.gateThresholdDb,
      noiseAmount: noiseAmount ?? this.noiseAmount,
      noiseFloorDb:
          clearNoiseFloor ? null : (noiseFloorDb ?? this.noiseFloorDb),
      compOn: compOn ?? this.compOn,
      compRatio: compRatio ?? this.compRatio,
      limiterOn: limiterOn ?? this.limiterOn,
      eqLow: eqLow ?? this.eqLow,
      eqMid: eqMid ?? this.eqMid,
      eqHigh: eqHigh ?? this.eqHigh,
    );
  }

  // Two fixes are the same fix when every stage and number match —
  // the panel's preset chips judge "is this preset the current
  // values?" by exactly this, and the state spends no undo step on
  // a fix that changes nothing.
  @override
  bool operator ==(Object other) =>
      other is AudioFix &&
      other.gateOn == gateOn &&
      other.gateThresholdDb == gateThresholdDb &&
      other.noiseAmount == noiseAmount &&
      other.noiseFloorDb == noiseFloorDb &&
      other.compOn == compOn &&
      other.compRatio == compRatio &&
      other.limiterOn == limiterOn &&
      other.eqLow == eqLow &&
      other.eqMid == eqMid &&
      other.eqHigh == eqHigh;

  @override
  int get hashCode => Object.hash(
        gateOn,
        gateThresholdDb,
        noiseAmount,
        noiseFloorDb,
        compOn,
        compRatio,
        limiterOn,
        eqLow,
        eqMid,
        eqHigh,
      );
}
