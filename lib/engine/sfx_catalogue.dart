// sfx_catalogue.dart — the built-in sound effects library
// (wave 70): twenty-five short sounds in four categories,
// every one SYNTHESISED by the app's own ffmpeg engine from
// tones and noise when the user first asks for it.
//
// Why synthesised: creators leave their editor to hunt sound
// effects on websites (the owner's research found two of the
// five most-shared creator websites are sound libraries), and
// bundling downloaded audio files would carry other people's
// recordings — and their licences — into the app. A sine sweep
// or a shaped noise burst is nobody's recording: the app makes
// it on the phone, from numbers, and it works fully offline.
// The honest limit, printed in the library itself: these sound
// clean and classic, like the tones and noise shapes they are —
// not like recorded real-world sounds.
//
// This file is pure data plus a pure command builder: each
// effect is a list of lavfi source strings and one
// filter_complex graph, and [buildSfxArgs] turns an effect and
// an output path into the ffmpeg argument list that renders
// it. Every graph was checked against the ffmpeg build this
// app ships with (the filters used — sine, anoisesrc, aevalsrc,
// bandpass, lowpass, highpass, volume with eval=frame, afade,
// tremolo, aecho, concat, amix — are all in that build's
// `ffmpeg -filters` list), and the wave-70 smoke test renders
// EVERY effect with the real binary and probes the results, so
// a graph that stops working fails the suite, not the user.
//
// Every render is 48 kHz stereo WAV (pcm_s16le): the rate the
// export engine normalises to, in a lossless container, so a
// cached render never needs re-encoding when it is mixed in.

// The library's shelves, in the order the chips show them.
enum SfxCategory {
  transitions('Transitions'),
  hits('Hits'),
  fun('Fun'),
  alerts('Alerts & Reactions');

  // The name the library's category chip shows.
  final String label;

  const SfxCategory(this.label);
}

// One built-in effect: its identity, its shelf, how long it
// runs, and the recipe (sources + graph) that synthesises it.
class SfxEffect {
  // The stable id: the rendered file's name on disk
  // (<filesDir>/sfx/<id>.wav) and the row's key in tests.
  // Never renamed once shipped — a rename would orphan the
  // cached render (harmless, but pointless).
  final String id;

  // The name the library row shows.
  final String name;

  // The shelf this effect stands on.
  final SfxCategory category;

  // How long the rendered file runs. The sources are built to
  // exactly this length, and the smoke test probes every
  // render against it (±15%).
  final Duration duration;

  // The lavfi source strings, one per ffmpeg input, in input
  // order (the graph reads them as [0:a], [1:a], ...). Every
  // source is generated at 48 kHz so no resampling stands
  // between the recipe and the render.
  final List<String> sources;

  // The filter_complex graph: reads the sources and produces
  // exactly one stream, labelled [out].
  final String graph;

  const SfxEffect({
    required this.id,
    required this.name,
    required this.category,
    required this.duration,
    required this.sources,
    required this.graph,
  });
}

// The whole built-in library, shelf by shelf. Every source
// string below is written literally, exactly as ffmpeg
// receives it, so a recipe can be read — and unit-tested —
// without chasing builders. Expression sources (aevalsrc)
// never carry commas in their formulas (piecewise sounds are
// built from separate sources joined with concat instead),
// so nothing in them needs filtergraph escaping. The recipes'
// shared shapes:
//   * a pitch sweep is one aevalsrc whose phase is the
//     integral of the frequency ramp (for f(t) = f0 + k·t the
//     phase is 2π·(f0·t + k/2·t²) — the constants below are
//     that arithmetic, done once, here);
//   * a decay is volume='exp(-N*t)':eval=frame — the level
//     falls exponentially, the way real struck sounds fade;
//   * a swell is volume='sin(PI*t/D)':eval=frame — up and back
//     down over the sound's whole length D.
const List<SfxEffect> sfxCatalogue = [
  // ---------------------------------------------------------
  // Transitions
  // ---------------------------------------------------------

  // Whoosh: two band-passed noise layers (a low body, a quiet
  // high sheen) under one smooth swell — air moving past.
  SfxEffect(
    id: 'whoosh',
    name: 'Whoosh',
    category: SfxCategory.transitions,
    duration: Duration(milliseconds: 700),
    sources: [
      'anoisesrc=duration=0.7:sample_rate=48000:amplitude=0.9',
      'anoisesrc=duration=0.7:sample_rate=48000:amplitude=0.5',
    ],
    graph: '[0:a]bandpass=f=700:width_type=h:width=500[a];'
        '[1:a]bandpass=f=1900:width_type=h:width=900,volume=0.5[b];'
        '[a][b]amix=inputs=2:duration=first:dropout_transition=0'
        ':normalize=0,volume=\'sin(PI*t/0.7)\':eval=frame[out]',
  ),

  // Fast Whoosh: the whoosh's quicker, higher sibling for
  // snappy cuts.
  SfxEffect(
    id: 'fast-whoosh',
    name: 'Fast Whoosh',
    category: SfxCategory.transitions,
    duration: Duration(milliseconds: 350),
    sources: [
      'anoisesrc=duration=0.35:sample_rate=48000:amplitude=0.9',
    ],
    graph: '[0:a]bandpass=f=1200:width_type=h:width=800,'
        'volume=\'sin(PI*t/0.35)\':eval=frame[out]',
  ),

  // Riser: a tone climbing 200 → 1200 Hz over a second and a
  // half, its level rising all the way and cut dead at the
  // top — it is meant to run INTO the next sound.
  // Phase: ∫(200 + 666.67t) dt = 200t + 333.33t².
  SfxEffect(
    id: 'riser',
    name: 'Riser',
    category: SfxCategory.transitions,
    duration: Duration(milliseconds: 1500),
    sources: [
      'aevalsrc=0.6*sin(2*PI*(200*t+333.33*t*t)):s=48000:d=1.5',
    ],
    graph: '[0:a]afade=t=in:st=0:d=1.3[out]',
  ),

  // Reverse Riser: the same climb run backwards in pitch —
  // 1200 → 200 Hz — with the level still rising to a dead
  // stop, the classic "something is coming" settle.
  // Phase: ∫(1200 − 666.67t) dt = 1200t − 333.33t².
  SfxEffect(
    id: 'reverse-riser',
    name: 'Reverse Riser',
    category: SfxCategory.transitions,
    duration: Duration(milliseconds: 1500),
    sources: [
      'aevalsrc=0.6*sin(2*PI*(1200*t-333.33*t*t)):s=48000:d=1.5',
    ],
    graph: '[0:a]afade=t=in:st=0:d=1.3[out]',
  ),

  // Swipe: a very short, high noise flick — a finger across
  // glass.
  SfxEffect(
    id: 'swipe',
    name: 'Swipe',
    category: SfxCategory.transitions,
    duration: Duration(milliseconds: 300),
    sources: [
      'anoisesrc=duration=0.3:sample_rate=48000:amplitude=0.8',
    ],
    graph: '[0:a]bandpass=f=2400:width_type=h:width=1200,'
        'volume=\'sin(PI*t/0.3)\':eval=frame[out]',
  ),

  // ---------------------------------------------------------
  // Hits
  // ---------------------------------------------------------

  // Impact Boom: a sine dropping 110 → 40 Hz with a long
  // exponential decay, plus a low noise thump that dies fast —
  // the weight is the tone, the attack is the noise.
  // Phase: ∫(110 − 58.33t) dt = 110t − 29.17t².
  SfxEffect(
    id: 'impact-boom',
    name: 'Impact Boom',
    category: SfxCategory.hits,
    duration: Duration(milliseconds: 1200),
    sources: [
      'aevalsrc=0.9*sin(2*PI*(110*t-29.17*t*t)):s=48000:d=1.2',
      'anoisesrc=duration=1.2:sample_rate=48000:amplitude=0.6',
    ],
    graph: '[0:a]volume=\'exp(-2.8*t)\':eval=frame[a];'
        '[1:a]lowpass=f=240,volume=\'exp(-14*t)\':eval=frame[b];'
        '[a][b]amix=inputs=2:duration=first:dropout_transition=0'
        ':normalize=0[out]',
  ),

  // Thud: a short low sine thump with a breath of low noise,
  // both dying in a third of a second.
  SfxEffect(
    id: 'thud',
    name: 'Thud',
    category: SfxCategory.hits,
    duration: Duration(milliseconds: 350),
    sources: [
      'sine=frequency=95:sample_rate=48000:duration=0.35',
      'anoisesrc=duration=0.35:sample_rate=48000:amplitude=0.4',
    ],
    graph: '[0:a]volume=\'exp(-11*t)\':eval=frame[a];'
        '[1:a]lowpass=f=400,volume=\'exp(-25*t)\':eval=frame[b];'
        '[a][b]amix=inputs=2:duration=first:dropout_transition=0'
        ':normalize=0[out]',
  ),

  // Punch Hit: a mid-band noise crack over a low sine knock,
  // over in a quarter second.
  SfxEffect(
    id: 'punch-hit',
    name: 'Punch Hit',
    category: SfxCategory.hits,
    duration: Duration(milliseconds: 250),
    sources: [
      'anoisesrc=duration=0.25:sample_rate=48000:amplitude=0.9',
      'sine=frequency=160:sample_rate=48000:duration=0.25',
    ],
    graph: '[0:a]bandpass=f=350:width_type=h:width=250,'
        'volume=\'exp(-16*t)\':eval=frame[a];'
        '[1:a]volume=\'exp(-14*t)\':eval=frame[b];'
        '[a][b]amix=inputs=2:duration=first:dropout_transition=0'
        ':normalize=0[out]',
  ),

  // Slam: a deep sine and a low noise burst decaying
  // together, finished with one short room echo — a heavy
  // door in a hard room.
  SfxEffect(
    id: 'slam',
    name: 'Slam',
    category: SfxCategory.hits,
    duration: Duration(milliseconds: 800),
    sources: [
      'sine=frequency=65:sample_rate=48000:duration=0.8',
      'anoisesrc=duration=0.8:sample_rate=48000:amplitude=0.7',
    ],
    graph: '[0:a]volume=\'exp(-5*t)\':eval=frame[a];'
        '[1:a]lowpass=f=600,volume=\'exp(-9*t)\':eval=frame[b];'
        '[a][b]amix=inputs=2:duration=first:dropout_transition=0'
        ':normalize=0,aecho=0.8:0.6:55:0.25[out]',
  ),

  // ---------------------------------------------------------
  // Fun
  // ---------------------------------------------------------

  // Pop: a sine burst pitching down 950 → 300 Hz in a tenth
  // of a second — lips popping.
  // Phase: ∫(950 − 5416.67t) dt = 950t − 2708.33t².
  SfxEffect(
    id: 'pop',
    name: 'Pop',
    category: SfxCategory.fun,
    duration: Duration(milliseconds: 120),
    sources: [
      'aevalsrc=0.8*sin(2*PI*(950*t-2708.33*t*t)):s=48000:d=0.12',
    ],
    graph: '[0:a]volume=\'exp(-18*t)\':eval=frame[out]',
  ),

  // Bubble Pop: the pop's rounder cousin, pitching UP
  // 350 → 900 Hz as it decays — a bubble rising and bursting.
  // Phase: ∫(350 + 1833.33t) dt = 350t + 916.67t².
  SfxEffect(
    id: 'bubble-pop',
    name: 'Bubble Pop',
    category: SfxCategory.fun,
    duration: Duration(milliseconds: 300),
    sources: [
      'aevalsrc=0.7*sin(2*PI*(350*t+916.67*t*t)):s=48000:d=0.3',
    ],
    graph: '[0:a]volume=\'exp(-7*t)\':eval=frame[out]',
  ),

  // Ding: a bright 1568 Hz sine (E6) with a quiet octave
  // above it, both decaying — a service bell.
  SfxEffect(
    id: 'ding',
    name: 'Ding',
    category: SfxCategory.fun,
    duration: Duration(seconds: 1),
    sources: [
      'sine=frequency=1568:sample_rate=48000:duration=1',
      'sine=frequency=3136:sample_rate=48000:duration=1',
    ],
    graph: '[0:a]volume=\'exp(-4.5*t)\':eval=frame[a];'
        '[1:a]volume=0.35,volume=\'exp(-7*t)\':eval=frame[b];'
        '[a][b]amix=inputs=2:duration=first:dropout_transition=0'
        ':normalize=0[out]',
  ),

  // Bell Chime: three sines (880, 1318, 1760 Hz) decaying at
  // different rates — the higher partials die first, the way
  // a real bell's do.
  SfxEffect(
    id: 'bell-chime',
    name: 'Bell Chime',
    category: SfxCategory.fun,
    duration: Duration(milliseconds: 1800),
    sources: [
      'sine=frequency=880:sample_rate=48000:duration=1.8',
      'sine=frequency=1318:sample_rate=48000:duration=1.8',
      'sine=frequency=1760:sample_rate=48000:duration=1.8',
    ],
    graph: '[0:a]volume=0.7,volume=\'exp(-2.2*t)\':eval=frame[a];'
        '[1:a]volume=0.4,volume=\'exp(-3.2*t)\':eval=frame[b];'
        '[2:a]volume=0.25,volume=\'exp(-4.5*t)\':eval=frame[c];'
        '[a][b][c]amix=inputs=3:duration=first:dropout_transition=0'
        ':normalize=0[out]',
  ),

  // Coin: the arcade two-step — 988 Hz for a blink, then
  // 1319 Hz ringing out with a decay.
  SfxEffect(
    id: 'coin',
    name: 'Coin',
    category: SfxCategory.fun,
    duration: Duration(milliseconds: 550),
    sources: [
      'sine=frequency=988:sample_rate=48000:duration=0.08',
      'sine=frequency=1319:sample_rate=48000:duration=0.47',
    ],
    graph: '[0:a][1:a]concat=n=2:v=0:a=1,'
        'volume=\'exp(-2.5*max(0,t-0.08))\':eval=frame[out]',
  ),

  // Click: fifty milliseconds of high-passed noise — a mouse
  // click, a button, a switch.
  SfxEffect(
    id: 'click',
    name: 'Click',
    category: SfxCategory.fun,
    duration: Duration(milliseconds: 50),
    sources: [
      'anoisesrc=duration=0.05:sample_rate=48000:amplitude=0.9',
    ],
    graph: '[0:a]highpass=f=1800[out]',
  ),

  // Camera Shutter: two high noise snaps a blink apart —
  // the mirror slap and the curtain.
  SfxEffect(
    id: 'camera-shutter',
    name: 'Camera Shutter',
    category: SfxCategory.fun,
    duration: Duration(milliseconds: 300),
    sources: [
      'anoisesrc=duration=0.3:sample_rate=48000:amplitude=0.9',
    ],
    graph: '[0:a]highpass=f=1500,'
        'volume=\'if(lt(t,0.03),1,if(between(t,0.13,0.17),0.85,0))\''
        ':eval=frame[out]',
  ),

  // Record Scratch: a frequency-wobbling tone (FM: the pitch
  // swings ±30 radians of phase at 2.2 Hz) over a band of
  // surface noise — a record rocked back and forth.
  SfxEffect(
    id: 'record-scratch',
    name: 'Record Scratch',
    category: SfxCategory.fun,
    duration: Duration(milliseconds: 600),
    sources: [
      'aevalsrc=0.55*sin(2*PI*380*t+30*sin(2*PI*2.2*t)):s=48000:d=0.6',
      'anoisesrc=duration=0.6:sample_rate=48000:amplitude=0.25',
    ],
    graph: '[0:a]volume=0.8[a];'
        '[1:a]bandpass=f=1600:width_type=h:width=700,volume=0.5[b];'
        '[a][b]amix=inputs=2:duration=first:dropout_transition=0'
        ':normalize=0,afade=t=in:st=0:d=0.05,'
        'afade=t=out:st=0.5:d=0.1[out]',
  ),

  // Boing: a sine whose pitch falls 260 → 120 Hz while a
  // decaying wobble rides on it — a cartoon spring.
  // Phase: ∫(260 − 233.33t) dt = 260t − 116.67t², plus the
  // wobble term.
  SfxEffect(
    id: 'boing',
    name: 'Boing',
    category: SfxCategory.fun,
    duration: Duration(milliseconds: 600),
    sources: [
      'aevalsrc=0.7*sin(2*PI*(260*t-116.67*t*t)'
          '+5*sin(2*PI*9*t)*exp(-3*t)):s=48000:d=0.6',
    ],
    graph: '[0:a]volume=\'exp(-2.5*t)\':eval=frame[out]',
  ),

  // Slide Whistle: a sine gliding up 500 → 1100 Hz, then
  // straight back down.
  // Phases: up ∫(500 + 1500t) dt = 500t + 750t²;
  // down ∫(1100 − 1500t) dt = 1100t − 750t².
  SfxEffect(
    id: 'slide-whistle',
    name: 'Slide Whistle',
    category: SfxCategory.fun,
    duration: Duration(milliseconds: 800),
    sources: [
      'aevalsrc=0.6*sin(2*PI*(500*t+750*t*t)):s=48000:d=0.4',
      'aevalsrc=0.6*sin(2*PI*(1100*t-750*t*t)):s=48000:d=0.4',
    ],
    graph: '[0:a][1:a]concat=n=2:v=0:a=1,'
        'afade=t=in:st=0:d=0.06,afade=t=out:st=0.7:d=0.1[out]',
  ),

  // ---------------------------------------------------------
  // Alerts & Reactions
  // ---------------------------------------------------------

  // Success Chime: three rising notes (523, 659, 784 Hz),
  // the last ringing out — done, well done.
  SfxEffect(
    id: 'success-chime',
    name: 'Success Chime',
    category: SfxCategory.alerts,
    duration: Duration(milliseconds: 900),
    sources: [
      'sine=frequency=523:sample_rate=48000:duration=0.16',
      'sine=frequency=659:sample_rate=48000:duration=0.16',
      'sine=frequency=784:sample_rate=48000:duration=0.58',
    ],
    graph: '[0:a][1:a][2:a]concat=n=3:v=0:a=1,'
        'volume=\'exp(-1.8*max(0,t-0.32))\':eval=frame[out]',
  ),

  // Error Buzz: two detuned low tones (138 + 147 Hz) beating
  // against each other — a harsh buzz — in two pulses with a
  // gap between them: wrong, try again. (A square wave would
  // want sign(), which this ffmpeg's expression evaluator
  // does not have — the detuned pair is the honest route to
  // the same harshness, verified on the real engine.)
  SfxEffect(
    id: 'error-buzz',
    name: 'Error Buzz',
    category: SfxCategory.alerts,
    duration: Duration(milliseconds: 450),
    sources: [
      'aevalsrc=0.30*sin(2*PI*138*t)+0.30*sin(2*PI*147*t)'
          ':s=48000:d=0.45',
    ],
    graph: '[0:a]volume=\'if(lt(t,0.18),1,if(lt(t,0.24),0,1))\''
        ':eval=frame,afade=t=out:st=0.38:d=0.07[out]',
  ),

  // Drum Roll: low noise chopped 26 times a second by a
  // tremolo (the sticks), swelling up and cut short.
  SfxEffect(
    id: 'drum-roll',
    name: 'Drum Roll',
    category: SfxCategory.alerts,
    duration: Duration(milliseconds: 1200),
    sources: [
      'anoisesrc=duration=1.2:sample_rate=48000:amplitude=0.55',
    ],
    graph: '[0:a]lowpass=f=850,tremolo=f=26:d=0.85,'
        'afade=t=in:st=0:d=0.9,afade=t=out:st=1.02:d=0.18[out]',
  ),

  // Cymbal Crash: high-passed noise with a long bright
  // decay — all shimmer, no body.
  SfxEffect(
    id: 'cymbal-crash',
    name: 'Cymbal Crash',
    category: SfxCategory.alerts,
    duration: Duration(milliseconds: 1500),
    sources: [
      'anoisesrc=duration=1.5:sample_rate=48000:amplitude=0.8',
    ],
    graph: '[0:a]highpass=f=5200,volume=\'exp(-2*t)\':eval=frame[out]',
  ),

  // Applause Swell: band-passed noise with a slow patter
  // (an 8 Hz tremolo — many hands, none of them regular)
  // swelling up and settling back — a crowd's shape, made
  // of noise, not of anyone's recording.
  SfxEffect(
    id: 'applause-swell',
    name: 'Applause Swell',
    category: SfxCategory.alerts,
    duration: Duration(seconds: 2),
    sources: [
      'anoisesrc=duration=2:sample_rate=48000:amplitude=0.6',
    ],
    graph: '[0:a]bandpass=f=1100:width_type=h:width=800,'
        'tremolo=f=8:d=0.55,volume=\'sin(PI*t/2)\':eval=frame[out]',
  ),

  // Heartbeat: two low thumps — a strong one, a softer one
  // just after — then quiet.
  SfxEffect(
    id: 'heartbeat',
    name: 'Heartbeat',
    category: SfxCategory.alerts,
    duration: Duration(seconds: 1),
    sources: [
      'sine=frequency=55:sample_rate=48000:duration=1',
    ],
    graph: '[0:a]volume=\'if(lt(t,0.12),exp(-6*t),'
        'if(between(t,0.28,0.42),0.8*exp(-6*(t-0.28)),0))\':eval=frame[out]',
  ),
];

// The built-in effects standing on one shelf (the whole
// catalogue for SfxCategory.values order in the sheet's All
// view — the sheet reads sfxCatalogue itself there).
List<SfxEffect> sfxInCategory(SfxCategory category) => [
      for (final effect in sfxCatalogue)
        if (effect.category == category) effect,
    ];

// The built-in effect with this catalogue id, or null
// when no effect carries it. The Auto SFX review
// (wave 76) names its suggestions by id (see
// models/auto_sfx.dart), and the sheet and the apply
// step resolve the id back to the effect through here
// — one lookup, so an id can never resolve two ways.
SfxEffect? sfxEffectById(String id) {
  for (final effect in sfxCatalogue) {
    if (effect.id == id) return effect;
  }
  return null;
}

// The ffmpeg argument list that renders [effect] into
// [outputPath]: each source becomes one lavfi input, the
// graph runs once, and the [out] stream is written as 48 kHz
// stereo WAV. Pure — the same effect and path always build
// the same list, which is what the unit tests pin.
List<String> buildSfxArgs(SfxEffect effect, String outputPath) {
  return [
    // Overwrite a half-finished earlier render without asking.
    '-y',
    // One lavfi input per recipe source, in the graph's order.
    for (final source in effect.sources) ...[
      '-f', 'lavfi',
      '-i', source,
    ],
    // The recipe itself.
    '-filter_complex', effect.graph,
    // The graph's one product is the file's audio.
    '-map', '[out]',
    // The export engine's own format: 48 kHz stereo, lossless
    // WAV — a render is cached and mixed in later, never
    // re-encoded on the way.
    '-ar', '48000',
    '-ac', '2',
    '-c:a', 'pcm_s16le',
    outputPath,
  ];
}
