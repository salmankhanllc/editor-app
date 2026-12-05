// direct_clip.dart — the values of PlayCut's DIRECT CLIPS
// (wave 80): the moments the finder proposes from one
// downloaded video, and the finished clips rendered from
// the ticked ones.
//
// The design law is the app's standing one for automatic
// features (Cut Silences, Perfect Cuts): the finder only
// PROPOSES. A [ClipMoment] is a proposal — a window of the
// source, the evidence it rests on (a loudness peak, and
// the words heard inside it), a score the list prints
// plainly, and a title taken from the moment's OWN spoken
// words. Nothing renders until the user ticks the moment
// and taps Make. A [MadeClip] is a finished render: a new
// file of its own, never a change to the source video.
//
// Times here are SOURCE times (seconds from the start of
// the downloaded file): the finder reads the whole file,
// not a timeline, so no trim or speed mapping ever applies
// to these values — the LoudMoment model's base, restated
// for a whole file.

import '../engine/caption_recognizer.dart';

// One proposed moment: the window of the source the
// finder would cut into a clip.
class ClipMoment {
  // Where the moment begins inside the source file.
  final Duration start;

  // Where the moment ends inside the source file.
  final Duration end;

  // The loudest second inside the moment (the peak the
  // window was shaped around), in source time.
  final Duration peakAt;

  // The peak second's loudness, in dB (its RMS level).
  final double peakDb;

  // How far the peak stands above the video's usual
  // loudness (its median per-second level), in dB — the
  // loudness half of the score.
  final double louderDb;

  // The moment's score, 0–100: loudness and speech
  // combined by the finder's rule (engine/
  // direct_clip_moments.dart). Printed plainly on the
  // moment's row — it is a ranking aid, not a promise.
  final int score;

  // The speech heard inside this window, as the timed
  // segments the recogniser returned, clipped to the
  // window and still in SOURCE time (the render re-bases
  // them onto the clip). Empty when no words were heard
  // in the window.
  final List<RecognizedSegment> segments;

  // The proposed title: a short hook phrase from the
  // moment's own spoken words (the segment covering the
  // peak, up to six words — see titleForMoment in
  // engine/direct_clip_moments.dart). Empty when the
  // moment has no words: the sheet then leaves the title
  // field empty for the user to fill, and a clip made
  // with an empty title simply wears no title — the app
  // never invents words the video does not say.
  final String title;

  const ClipMoment({
    required this.start,
    required this.end,
    required this.peakAt,
    required this.peakDb,
    required this.louderDb,
    required this.score,
    required this.segments,
    required this.title,
  });

  // How long the moment lasts.
  Duration get length => end - start;

  // True when words were heard inside the window (the
  // score's speech half exists, and a title could be
  // proposed). False moments are the loudness-only kind:
  // the sheet labels them as such.
  bool get hasSpeech => segments.isNotEmpty;

  // Every word heard inside the window, in order, with
  // its source-time window (the timed split applied —
  // timedWordsForSegment): the caption cues and the
  // title both read from here.
  List<RecognizedWord> get words => [
        for (final segment in segments) ...timedWordsForSegment(segment),
      ];

  // Two moments are the same moment when their window,
  // peak and score match (keeps the sheet's tick set and
  // the tests' comparisons honest; the segments ride
  // along element by element, like CaptionLine's words).
  @override
  bool operator ==(Object other) {
    if (other is! ClipMoment) return false;
    if (other.start != start ||
        other.end != end ||
        other.peakAt != peakAt ||
        other.peakDb != peakDb ||
        other.louderDb != louderDb ||
        other.score != score ||
        other.title != title) {
      return false;
    }
    if (other.segments.length != segments.length) return false;
    for (var i = 0; i < segments.length; i++) {
      if (other.segments[i] != segments[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        start,
        end,
        peakAt,
        peakDb,
        louderDb,
        score,
        title,
        Object.hashAll(segments),
      );

  // Debug form: the span in seconds and the score (never
  // shown to the user — the sheet formats its own rows).
  @override
  String toString() =>
      'ClipMoment(${start.inMilliseconds / 1000}s–'
      '${end.inMilliseconds / 1000}s, score $score)';
}

// One finished direct clip: the rendered 9:16 file and
// its probed facts.
class MadeClip {
  // The rendered MP4's full path (in the app's files
  // folder — a permanent home, like the Layout bakes).
  final String filePath;

  // The title the clip was made with (the user's edited
  // words, or '' when the moment had none and the user
  // typed none — the clip then wears no title).
  final String title;

  // The finished file's true length, from the probe.
  final Duration duration;

  // The finished frame's true size, from the probe
  // (1080x1920 for a landed render).
  final int width;
  final int height;

  // True when the finished file carries sound.
  final bool hasAudio;

  // True when the clip was framed as the facecam split
  // (a face was found in the moment and the Layout bake
  // stacked it over the frame); false when the full
  // frame stands over the blurred fill.
  final bool faceLayout;

  const MadeClip({
    required this.filePath,
    required this.title,
    required this.duration,
    required this.width,
    required this.height,
    required this.hasAudio,
    required this.faceLayout,
  });
}

// What one analysis of a video answers: the proposed
// moments (ranked strongest first, at most the picker's
// cap), and the speech story — whether words were heard
// at all, and, when they were not, the plain-words note
// saying why (no speech in the video, or the phone could
// not listen — the language-pack wording rides in the
// recogniser's own message). The moments stand either
// way: a video with no usable speech gets loudness-only
// moments, labelled as such by the sheet.
class DirectClipAnalysis {
  // The proposed moments, strongest first.
  final List<ClipMoment> moments;

  // True when the recogniser heard words anywhere in
  // the video.
  final bool speechFound;

  // Why no words stand, in plain words, when
  // [speechFound] is false; null when speech was heard.
  final String? speechNote;

  // True when the moments came from the finder's
  // SECOND tier (wave 81): no second of the video stood
  // the standing 6 dB over its usual loudness, so the
  // finder fell back to the video's simply-loudest parts
  // (see searchClipMoments in engine/
  // direct_clip_moments.dart). The sheet prints the
  // plain-words line saying so — a list picked the
  // gentler way must never dress itself as the strong
  // kind. Always false when the list is empty (an empty
  // answer came from neither tier).
  final bool evenlyLoud;

  const DirectClipAnalysis({
    required this.moments,
    required this.speechFound,
    required this.speechNote,
    this.evenlyLoud = false,
  });
}
