// noise_floor.dart — measures one clip's noise floor for the
// Audio panel's Noise Fix section: the RMS level of the QUIETEST
// half-second inside the clip's used window.
//
// This is step 1 of the two-step Noise Fix (Audacity's Noise
// Reduction shape: "Get Noise Profile" first, then reduce by an
// amount that knows the profile). Like the silence finder, the
// measuring sits behind an interface: an ffmpeg process on
// desktop/tests, ffmpeg-kit on Android
// (ffmpeg_kit_noise_floor.dart). The measurer only ever REPORTS
// a number — the panel stores it on the clip's fix and the
// reduction compiles from it; measuring alone changes nothing.
//
// How the quietest half-second is found, exactly: the window is
// resampled to 48 kHz and re-framed into consecutive half-second
// frames (asetnsamples), and astats — reset every frame, its
// per-frame RMS injected as metadata — reports each frame's RMS
// level. The smallest is the floor. Every step was verified
// against the real ffmpeg 8.1.2: a fixture of a -20 dB tone
// with a 1-second -50 dB noise gap measured its gap frames at
// -50.05 and -50.00 dB. The windows are consecutive half-seconds
// counted from the window's start; a trailing piece shorter
// than a half-second is not a half-second and is not scanned.
// A clip window shorter than one half-second is measured whole,
// with one plain astats pass (its Overall RMS level).
//
// The measurement is taken on the SOURCE audio inside the trim
// (the window the finder is handed), before any speed stage —
// the reduction stage in the export sits after the speed stage
// and hears the sped sound, so at non-1x speeds the floor is a
// guide for the amount, not an exact lab value. The panel's
// copy never claims more than that.

import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ffmpeg_command_builder.dart';
import 'ffmpeg_kit_noise_floor.dart';

// What every noise measurer must be able to do.
abstract class NoiseFloorMeasurer {
  // The length of one measurement window: the floor is the
  // quietest stretch of exactly this long.
  static const Duration windowLength = Duration(milliseconds: 500);

  // The sample rate the window is measured at, and the frame
  // size that makes one frame exactly one window at that rate
  // (48000 × 0.5 s). The chain and the frame size are one fact
  // stated in two places — they are defined together here so
  // they can never drift apart.
  static const int sampleRate = 48000;
  static const int samplesPerWindow = 24000;

  // The level digital silence reports as: astats prints "-inf"
  // for a window with no signal at all, which neither JSON nor
  // a slider can hold. -100 dB is below anything a microphone
  // produces and below afftdn's own floor range, so it is the
  // honest floor of the scale here.
  static const double silenceDb = -100;

  // Measures the noise floor of the window of [path] that
  // starts at [start] (a position inside the file, in SOURCE
  // time — the clip's trim start) and runs for [duration] (the
  // trim length). Answers the quietest half-second's RMS level
  // in dB, always inside -100…0. Throws with ffmpeg's own words
  // when the file cannot be listened to — the caller shows them
  // plainly (LESSONS.md rule 3).
  Future<double> measure(
    String path, {
    required Duration start,
    required Duration duration,
  });
}

// Picks the right measurer for the platform (see
// media_probe.dart for the same pattern on the probing side).
NoiseFloorMeasurer createDefaultNoiseFloorMeasurer() {
  if (!kIsWeb && Platform.isAndroid) {
    return FfmpegKitNoiseFloorMeasurer();
  }
  return FfmpegNoiseFloorMeasurer();
}

// Reads the per-window RMS levels out of an ametadata print
// log: one "lavfi.astats.Overall.RMS_level=<value>" line per
// half-second frame, in order. The value is a plain number, or
// "-inf" for a digitally silent frame (mapped to negative
// infinity here; [quietestFloorDb] gives it its stored form).
// Shared by both platform measurers so they can never drift.
List<double> parseWindowRmsLevels(String output) {
  // Every printed RMS value, in the order the frames ran.
  final matches = RegExp(r'lavfi\.astats\.Overall\.RMS_level=(-inf|-?[\d.]+)')
      .allMatches(output);
  return [
    for (final match in matches)
      match.group(1) == '-inf'
          ? double.negativeInfinity
          : double.parse(match.group(1)!),
  ];
}

// Reads the whole-window RMS out of a plain astats log: the
// "RMS level dB" line of the Overall section, which prints
// LAST (after the per-channel sections), so the last such line
// is the whole-window one. "-inf" maps to negative infinity.
// Null when the log carries no such line. Shared by both
// platform measurers, like the parser above.
double? parseOverallRmsDb(String output) {
  // Every "RMS level dB" value in the log, in order.
  final matches = RegExp(r'RMS level dB:\s*(-inf|-?[\d.]+)')
      .allMatches(output)
      .toList();
  if (matches.isEmpty) return null;
  // The Overall section's line is the last one printed.
  final text = matches.last.group(1)!;
  return text == '-inf' ? double.negativeInfinity : double.parse(text);
}

// The floor from a set of measured window levels: the quietest
// one, with digital silence (-inf) given its stored form
// ([NoiseFloorMeasurer.silenceDb]) and the answer clamped into
// -100…0 — an RMS level can never pass full scale, and a
// hand-fed value outside the scale must not reach the model.
double quietestFloorDb(Iterable<double> levels) {
  // The quietest level seen (the fold's running minimum).
  var quietest = double.infinity;
  for (final level in levels) {
    if (level < quietest) quietest = level;
  }
  // Digital silence takes its stored form.
  if (quietest == double.negativeInfinity) {
    return NoiseFloorMeasurer.silenceDb;
  }
  // Inside the scale, whatever the log claimed.
  return quietest
      .clamp(NoiseFloorMeasurer.silenceDb, 0.0)
      .toDouble();
}

// The per-window measurement chain both measurers run: resample
// to the measurement rate, re-frame into exact half-seconds,
// measure each frame on its own (reset=1) and print each
// frame's RMS as metadata. The printed lines are the product.
String noiseFloorWindowChain() =>
    'aresample=${NoiseFloorMeasurer.sampleRate}'
    ',asetnsamples=n=${NoiseFloorMeasurer.samplesPerWindow}:p=0'
    ',astats=metadata=1:reset=1'
    ',ametadata=mode=print:key=lavfi.astats.Overall.RMS_level';

// The argument list for measuring a window of at least one
// half-second: read only the window (input seeking, the
// builder's own habit), drop the picture, run the measurement
// chain, and throw the decoded audio away (the null muxer) —
// the printed metadata lines are the result.
List<String> noiseFloorWindowArgs(
  String path, {
  required Duration start,
  required Duration duration,
}) {
  return [
    // Read only the used window of the file.
    '-ss', FfmpegCommandBuilder.seconds(start),
    '-t', FfmpegCommandBuilder.seconds(duration),
    '-i', path,
    // No picture is needed to hear noise.
    '-vn',
    // The measurement chain (its lines are the product).
    '-af', noiseFloorWindowChain(),
    // Decode and discard: the log lines are the result.
    '-f', 'null', '-',
  ];
}

// The argument list for measuring a window SHORTER than one
// half-second: there is no half-second to find, so the whole
// window is measured as one plain astats pass and its Overall
// RMS level is the floor. Same windowing habit as above.
List<String> noiseFloorWholeArgs(
  String path, {
  required Duration start,
  required Duration duration,
}) {
  return [
    // Read only the used window of the file.
    '-ss', FfmpegCommandBuilder.seconds(start),
    '-t', FfmpegCommandBuilder.seconds(duration),
    '-i', path,
    // No picture is needed to hear noise.
    '-vn',
    // The level statistics (its Overall RMS line is the floor).
    '-af', 'astats',
    // Decode and discard: the log lines are the result.
    '-f', 'null', '-',
  ];
}

// Whether a window takes the whole-window pass: shorter than
// one half-second, there is no half-second to find, so the
// window's own RMS is the only floor it has. Both measurers and
// both argument lists are chosen by this one test.
bool noiseFloorWholeWindow(Duration duration) =>
    duration < NoiseFloorMeasurer.windowLength;

// The floor from one measurement pass's log. Shared by both
// platform measurers (the process one's stderr, the kit one's
// session output) so the two can never drift apart. Throws with
// a plain reason when the log carries nothing usable — a
// measure that cannot be read must say so, never invent a
// number (the sound analyser's rule).
double floorFromLog(String log, {required bool wholeWindow}) {
  if (wholeWindow) {
    // The whole-window pass: its Overall RMS is the floor.
    final rms = parseOverallRmsDb(log);
    if (rms == null) {
      throw Exception(
        'ffmpeg reported no level for the clip '
        '(the astats printout is missing).',
      );
    }
    return quietestFloorDb([rms]);
  }
  // The per-window pass: the quietest half-second is the floor.
  final levels = parseWindowRmsLevels(log);
  if (levels.isEmpty) {
    throw Exception(
      'ffmpeg reported no levels for the clip '
      '(the astats printout is missing).',
    );
  }
  return quietestFloorDb(levels);
}

// The last stretch of a log — where ffmpeg's real error lives
// (the sound analyser's tail habit).
String noiseFloorLogTail(String log) {
  // The log, trimmed of its trailing blank lines.
  final trimmed = log.trim();
  return trimmed.length <= 600
      ? trimmed
      : trimmed.substring(trimmed.length - 600);
}

// Measurer that runs the system ffmpeg binary as a child
// process. Used on desktop builds and by the tests on this
// machine.
class FfmpegNoiseFloorMeasurer implements NoiseFloorMeasurer {
  // Path or name of the ffmpeg binary. 'ffmpeg' finds it on the
  // PATH; tests pass the absolute path.
  final String ffmpegPath;

  const FfmpegNoiseFloorMeasurer({this.ffmpegPath = 'ffmpeg'});

  @override
  Future<double> measure(
    String path, {
    required Duration start,
    required Duration duration,
  }) async {
    // Which pass this window takes (see noiseFloorWholeWindow).
    final whole = noiseFloorWholeWindow(duration);
    // Run the pass; ffmpeg writes its whole log to stderr.
    final result = await Process.run(
      ffmpegPath,
      whole
          ? noiseFloorWholeArgs(path, start: start, duration: duration)
          : noiseFloorWindowArgs(path, start: start, duration: duration),
    );
    if (result.exitCode != 0) {
      // Show ffmpeg's own words, not a generic failure (LESSONS
      // rule 3): the tail of the log is where its error lives.
      throw Exception(
        'ffmpeg could not listen to the clip: '
        '${noiseFloorLogTail(result.stderr as String)}',
      );
    }
    // The log is the result: read the floor out of it.
    return floorFromLog(result.stderr as String, wholeWindow: whole);
  }
}
