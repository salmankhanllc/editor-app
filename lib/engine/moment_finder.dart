// moment_finder.dart — measures one clip's loudness second by
// second and picks its loud moments, for the Audio panel's Loud
// moments section (wave 64).
//
// This is step 2 of bringing the GTA 6 Clipper skill's moment
// hunting into the app. The skill reads a whole stream's
// transcript with [LOUD +NdB] marks where the streamer got
// loud; here the same idea stands on its own inside the editor:
// the clip's used window is measured one second at a time, and
// the seconds that stand well above the clip's OWN usual
// loudness become the moments. (The skill's other signals —
// the transcript and the chat speed — belong to later waves.)
//
// Like the silence finder and the noise measurer, listening
// sits behind an interface: an ffmpeg process on desktop/tests,
// ffmpeg-kit on Android (ffmpeg_kit_moment_finder.dart). The
// finder only ever REPORTS — a per-second loudness series, and
// the pure peak picking over it below. Trimming to a moment is
// the user's tap in the panel, applied by EditorState; that
// separation is the feature's design law, inherited from Cut
// Silences (the detector proposes, the user disposes).
//
// How the loudness is measured, exactly: the window is
// resampled to 48 kHz and re-framed into consecutive ONE-SECOND
// frames (asetnsamples), and astats — reset every frame, its
// per-frame RMS injected as metadata — reports each second's
// RMS level: the noise floor measurer's chain with a one-second
// frame instead of a half-second one. The seconds are counted
// from the window's start; a trailing piece shorter than one
// second is not a second and is not measured (the noise floor's
// framing rule). A window shorter than one second is measured
// whole instead, with one plain astats pass, and its series is
// that single level — such a window can hold no peak, and the
// picker below honestly finds none in it.

import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/loud_moment.dart';
import 'ffmpeg_command_builder.dart';
import 'ffmpeg_kit_moment_finder.dart';
import 'noise_floor.dart';

// What every loudness measurer must be able to do.
abstract class MomentFinder {
  // How far a peak must stand above the clip's usual (median)
  // loudness to count as a loud moment, in dB. +6 dB is a
  // clearly audible jump — roughly "suddenly shouting over
  // talking" — and it is printed in the panel as small print,
  // not a setting: the vocabulary stays fixed so the list the
  // user sees is the list the maths below describes.
  static const double thresholdDb = 6;

  // Peaks closer together than this belong to ONE moment: a
  // streamer who yells, breathes and yells again ten seconds
  // later is having one moment, not two.
  static const Duration mergeGap = Duration(seconds: 20);

  // The moment's shape around its peak second: a few seconds
  // of run-up before it, and the rest after it — about thirty
  // seconds in all, the length a short clip wants to be.
  static const Duration beforePeak = Duration(seconds: 3);
  static const Duration afterPeak = Duration(seconds: 27);

  // The most moments one scan lists. A clip with more peaks
  // than this keeps its ten strongest; the rest are not hidden
  // failures, they are simply weaker than the ten shown.
  static const int maxMoments = 10;

  // The length of one measurement frame: the series holds one
  // loudness value per second of the window.
  static const Duration frameLength = Duration(seconds: 1);

  // The sample rate the window is measured at, and the frame
  // size that makes one frame exactly one second at that rate
  // (48000 × 1 s). The chain and the frame size are one fact
  // stated in two places — they are defined together here so
  // they can never drift apart.
  static const int sampleRate = 48000;
  static const int samplesPerFrame = 48000;

  // The level digital silence is stored as in the series:
  // astats prints "-inf" for a second with no signal at all,
  // which no median can be taken over. -100 dB is below
  // anything a microphone produces (the noise floor's stored
  // form, NoiseFloorMeasurer.silenceDb, for the same reason).
  static const double silenceDb = -100;

  // Measures the window of [path] that starts at [start] (a
  // position inside the file, in SOURCE time — the clip's trim
  // start) and runs for [duration] (the trim length), one
  // loudness value per second, in order. Digitally silent
  // seconds read [silenceDb]. Throws with ffmpeg's own words
  // when the file cannot be listened to — the caller shows
  // them plainly (LESSONS.md rule 3).
  Future<List<double>> measure(
    String path, {
    required Duration start,
    required Duration duration,
  });
}

// Picks the right measurer for the platform (see
// media_probe.dart for the same pattern on the probing side).
MomentFinder createDefaultMomentFinder() {
  if (!kIsWeb && Platform.isAndroid) {
    return FfmpegKitMomentFinder();
  }
  return FfmpegMomentFinder();
}

// Whether a window takes the whole-window pass: shorter than
// one frame, there is no second to measure, so the window's
// own RMS is the only loudness it has. Both measurers and both
// argument lists are chosen by this one test (the noise
// floor's whole-window rule, at this frame length).
bool momentWholeWindow(Duration duration) =>
    duration < MomentFinder.frameLength;

// The per-second measurement chain both measurers run:
// resample to the measurement rate, re-frame into exact
// seconds, measure each frame on its own (reset=1) and print
// each frame's RMS as metadata. The printed lines are the
// product.
String momentChain() =>
    'aresample=${MomentFinder.sampleRate}'
    ',asetnsamples=n=${MomentFinder.samplesPerFrame}:p=0'
    ',astats=metadata=1:reset=1'
    ',ametadata=mode=print:key=lavfi.astats.Overall.RMS_level';

// The argument list for measuring a window of at least one
// second: read only the window (input seeking, the builder's
// own habit), drop the picture, run the measurement chain, and
// throw the decoded audio away (the null muxer) — the printed
// metadata lines are the result.
List<String> momentWindowArgs(
  String path, {
  required Duration start,
  required Duration duration,
}) {
  return [
    // Read only the used window of the file.
    '-ss', FfmpegCommandBuilder.seconds(start),
    '-t', FfmpegCommandBuilder.seconds(duration),
    '-i', path,
    // No picture is needed to hear loudness.
    '-vn',
    // The measurement chain (its lines are the product).
    '-af', momentChain(),
    // Decode and discard: the log lines are the result.
    '-f', 'null', '-',
  ];
}

// The argument list for measuring a window SHORTER than one
// second: there is no second to frame, so the whole window is
// measured as one plain astats pass and its Overall RMS level
// is the series' single value. Same windowing habit as above.
List<String> momentWholeArgs(
  String path, {
  required Duration start,
  required Duration duration,
}) {
  return [
    // Read only the used window of the file.
    '-ss', FfmpegCommandBuilder.seconds(start),
    '-t', FfmpegCommandBuilder.seconds(duration),
    '-i', path,
    // No picture is needed to hear loudness.
    '-vn',
    // The level statistics (its Overall RMS line is the value).
    '-af', 'astats',
    // Decode and discard: the log lines are the result.
    '-f', 'null', '-',
  ];
}

// One measured level in its stored form: digital silence
// (-inf) becomes [MomentFinder.silenceDb], and every value is
// clamped into -100…0 — an RMS level can never pass full
// scale, and a hand-fed value outside the scale must not
// reach the picker.
double _storedLevel(double level) {
  // Digital silence takes its stored form.
  if (level == double.negativeInfinity) return MomentFinder.silenceDb;
  // Inside the scale, whatever the log claimed.
  return level.clamp(MomentFinder.silenceDb, 0.0).toDouble();
}

// The loudness series from one measurement pass's log. Shared
// by both platform measurers (the process one's stderr, the
// kit one's session output) so the two can never drift apart.
// Throws with a plain reason when the log carries nothing
// usable — a measure that cannot be read must say so, never
// invent numbers (the sound analyser's rule).
List<double> seriesFromLog(String log, {required bool wholeWindow}) {
  if (wholeWindow) {
    // The whole-window pass: its Overall RMS is the one value.
    final rms = parseOverallRmsDb(log);
    if (rms == null) {
      throw Exception(
        'ffmpeg reported no level for the clip '
        '(the astats printout is missing).',
      );
    }
    return [_storedLevel(rms)];
  }
  // The per-second pass: one printed RMS per second, read by
  // the noise floor's parser (the two chains print the same
  // metadata key) and stored in this feature's form.
  final levels = parseWindowRmsLevels(log);
  if (levels.isEmpty) {
    throw Exception(
      'ffmpeg reported no levels for the clip '
      '(the astats printout is missing).',
    );
  }
  return [for (final level in levels) _storedLevel(level)];
}

// The last stretch of a log — where ffmpeg's real error lives
// (the sound analyser's tail habit).
String momentLogTail(String log) {
  // The log, trimmed of its trailing blank lines.
  final trimmed = log.trim();
  return trimmed.length <= 600
      ? trimmed
      : trimmed.substring(trimmed.length - 600);
}

// THE PEAK PICKING — pure Dart, no ffmpeg: from a per-second
// loudness series (value i is second i of the window) to the
// window's loud moments.
//
// The usual loudness is the series' MEDIAN — the level half
// the seconds sit at or below — because a clip's own baseline
// is the honest yardstick: a peak is a second standing at
// least [MomentFinder.thresholdDb] above it. Seconds above
// that line that follow each other within
// [MomentFinder.mergeGap] form ONE moment, whose peak is the
// group's loudest second; the moment spans the peak minus
// [MomentFinder.beforePeak] to the peak plus
// [MomentFinder.afterPeak], clamped to the window. The list
// is strongest first and capped at [MomentFinder.maxMoments].
// A flat series (or one where nothing clears the line) gives
// an empty list — the honest answer, printed as such.
List<LoudMoment> findLoudMoments(
  List<double> seriesDb, {
  required Duration window,
}) {
  // No seconds measured: no moments.
  if (seriesDb.isEmpty) return const [];
  // The clip's usual loudness: the median of the series (for
  // an even count, the average of the two middle values).
  final sorted = [...seriesDb]..sort();
  // The middle index of the sorted series.
  final middle = sorted.length ~/ 2;
  // The median itself.
  final median = sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2;
  // The window's length in whole seconds (the clamp's bound;
  // a window's fractional tail can end a moment but a peak —
  // a whole measured second — never sits inside it).
  final windowSeconds = window.inMicroseconds / 1e6;
  // The candidate seconds: indices standing at or above the
  // threshold line over the median, in time order.
  final candidates = <int>[
    for (var i = 0; i < seriesDb.length; i++)
      if (seriesDb[i] - median >= MomentFinder.thresholdDb) i,
  ];
  // No second clears the line: the honest empty answer.
  if (candidates.isEmpty) return const [];
  // Group the candidates: a candidate joins the group before
  // it when it follows that group's last candidate by less
  // than the merge gap; otherwise it opens a new group.
  final groups = <List<int>>[];
  for (final index in candidates) {
    // The group this candidate may extend.
    final last = groups.isEmpty ? null : groups.last;
    if (last != null &&
        index - last.last <
            MomentFinder.mergeGap.inSeconds) {
      last.add(index);
    } else {
      groups.add([index]);
    }
  }
  // One moment per group, around its loudest second.
  final moments = <LoudMoment>[];
  for (final group in groups) {
    // The group's peak: its loudest second (the FIRST one, on
    // a tie — the moment starts at the first shout, not a
    // later equal one).
    var peak = group.first;
    for (final index in group) {
      if (seriesDb[index] > seriesDb[peak]) peak = index;
    }
    // The moment's span: the peak second's position minus the
    // run-up, to the peak second's position plus the tail —
    // thirty seconds in all — clamped into the window at both
    // ends.
    final startSeconds =
        (peak - MomentFinder.beforePeak.inSeconds).clamp(0, windowSeconds);
    final endSeconds =
        (peak + MomentFinder.afterPeak.inSeconds).clamp(0, windowSeconds);
    moments.add(
      LoudMoment(
        start: Duration(
          microseconds: (startSeconds * 1e6).round(),
        ),
        end: Duration(microseconds: (endSeconds * 1e6).round()),
        peakDb: seriesDb[peak],
        louderDb: seriesDb[peak] - median,
      ),
    );
  }
  // Strongest first (an earlier peak wins a tie), then the cap.
  moments.sort((a, b) {
    // By height over the usual loudness, descending.
    final byHeight = b.louderDb.compareTo(a.louderDb);
    if (byHeight != 0) return byHeight;
    // Equal heights: the earlier moment first.
    return a.start.compareTo(b.start);
  });
  // The cap: the strongest ten stand, the rest fall away.
  return moments.length <= MomentFinder.maxMoments
      ? moments
      : moments.sublist(0, MomentFinder.maxMoments);
}

// Measurer that runs the system ffmpeg binary as a child
// process. Used on desktop builds and by the tests on this
// machine.
class FfmpegMomentFinder implements MomentFinder {
  // Path or name of the ffmpeg binary. 'ffmpeg' finds it on the
  // PATH; tests pass the absolute path.
  final String ffmpegPath;

  const FfmpegMomentFinder({this.ffmpegPath = 'ffmpeg'});

  @override
  Future<List<double>> measure(
    String path, {
    required Duration start,
    required Duration duration,
  }) async {
    // Which pass this window takes (see momentWholeWindow).
    final whole = momentWholeWindow(duration);
    // Run the pass; ffmpeg writes its whole log to stderr.
    final result = await Process.run(
      ffmpegPath,
      whole
          ? momentWholeArgs(path, start: start, duration: duration)
          : momentWindowArgs(path, start: start, duration: duration),
    );
    if (result.exitCode != 0) {
      // Show ffmpeg's own words, not a generic failure (LESSONS
      // rule 3): the tail of the log is where its error lives.
      throw Exception(
        'ffmpeg could not listen to the clip: '
        '${momentLogTail(result.stderr as String)}',
      );
    }
    // The log is the result: read the series out of it.
    return seriesFromLog(result.stderr as String, wholeWindow: whole);
  }
}
