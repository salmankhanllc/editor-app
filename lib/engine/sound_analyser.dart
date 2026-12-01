// sound_analyser.dart — measures one rendered audio file for the
// Export panel's sound check: its integrated loudness, its true
// peak and its quietest level, reported as a SoundLevels.
//
// Like the probe, the export runner and the silence finder,
// measuring sits behind an interface: an ffmpeg process on
// desktop/tests, ffmpeg-kit on Android
// (ffmpeg_kit_sound_analyser.dart). The analyser only ever READS
// the measure render the panel made from the project's real export
// graph (see FfmpegCommandBuilder.buildAudioMeasure) — it changes
// nothing, and the check never blocks an export: it is
// information, printed beside its targets (the Audition
// teardown's Measure step).
//
// Two passes over the render, because the two instruments cannot
// share one: loudnorm's own analysis printout gives the loudness
// and the true peak, and astats gives the quietest window's level.
// (Chaining astats after loudnorm would measure loudnorm's
// normalised output instead — loudnorm is a normaliser that also
// reports, not a passive meter.)

import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/sound_levels.dart';
import 'ffmpeg_kit_sound_analyser.dart';

// What every sound measurer must be able to do.
abstract class SoundAnalyser {
  // Measures the audio file at [audioPath] (the panel's WAV
  // render of the export graph) and answers its three levels.
  // Throws with ffmpeg's own words when the file cannot be
  // measured — the caller shows them plainly (LESSONS.md rule 3).
  Future<SoundLevels> analyse(String audioPath);
}

// Picks the right measurer for the platform (see media_probe.dart
// for the same pattern on the probing side).
SoundAnalyser createDefaultSoundAnalyser() {
  if (!kIsWeb && Platform.isAndroid) {
    return FfmpegKitSoundAnalyser();
  }
  return FfmpegSoundAnalyser();
}

// One loudnorm JSON number: ffmpeg prints values as quoted
// strings, and digital silence prints as "-inf" — which Dart's
// double.parse does not accept, so it is mapped by hand.
double _loudnormNumber(String text) =>
    text == '-inf' ? double.negativeInfinity : double.parse(text);

// Reads the integrated loudness out of a loudnorm log: the
// print_format=json block the filter leaves at the end. The keys
// on this ffmpeg (8.x, verified) are "input_i" / "input_tp" — the
// measured values of the INPUT, before the normaliser's own
// adjustments (the "output_*" keys beside them describe what a
// normalising render WOULD produce, which is not what is being
// measured). The dual-pass option spellings "measured_I" /
// "measured_TP" are accepted too, so a build that echoes those
// names still parses. Returns null when no block is found.
({double integrated, double truePeak})? parseLoudnormLevels(String output) {
  // One JSON number by key name, in either spelling.
  double? byKey(String spelled, String echoed) {
    // The key's match in the log (quoted string value).
    final match = RegExp('"$spelled"\\s*:\\s*"(-inf|-?[\\d.]+)"')
            .firstMatch(output) ??
        RegExp('"$echoed"\\s*:\\s*"(-inf|-?[\\d.]+)"').firstMatch(output);
    if (match == null) return null;
    return _loudnormNumber(match.group(1)!);
  }

  // The two numbers the check needs.
  final integrated = byKey('input_i', 'measured_I');
  final truePeak = byKey('input_tp', 'measured_TP');
  if (integrated == null || truePeak == null) return null;
  return (integrated: integrated, truePeak: truePeak);
}

// Reads the quietest level out of an astats log: the "RMS through
// dB" line of the Overall section — ffmpeg's own spelling is
// "through" (its short-window RMS trough: the lowest RMS any
// analysis window reached). The Overall section prints LAST, after
// the per-channel sections, so the last such line in the log is
// the whole-file one. "-inf" (digital silence) maps to negative
// infinity. Returns null when the log carries no such line.
double? parseAstatsQuietest(String output) {
  // Every "RMS through dB" value in the log, in order.
  final matches = RegExp(r'RMS through dB:\s*(-inf|-?[\d.]+)')
      .allMatches(output)
      .toList();
  if (matches.isEmpty) return null;
  // The Overall section's line is the last one printed.
  final text = matches.last.group(1)!;
  return text == '-inf' ? double.negativeInfinity : double.parse(text);
}

// Combines the two passes' logs into the measured levels. Shared
// by both platform measurers (the process one's stderr, the kit
// one's session output) so the two can never drift apart. Throws
// with a plain reason when a log carries nothing usable — a
// measure that cannot be read must say so, never invent numbers.
SoundLevels levelsFromLogs({
  required String loudnormLog,
  required String astatsLog,
}) {
  // The loudness + true peak, from loudnorm's printout.
  final loud = parseLoudnormLevels(loudnormLog);
  if (loud == null) {
    throw Exception(
      'ffmpeg reported no loudness for the sound '
      '(the loudnorm printout is missing).',
    );
  }
  // The quietest level, from astats' Overall section.
  final quietest = parseAstatsQuietest(astatsLog);
  if (quietest == null) {
    throw Exception(
      'ffmpeg reported no levels for the sound '
      '(the astats printout is missing).',
    );
  }
  return SoundLevels(
    integratedLufs: loud.integrated,
    truePeakDb: loud.truePeak,
    quietestDb: quietest,
  );
}

// The loudnorm pass's argument list, shared by both measurers:
// analyse only (the null muxer throws the audio away — the printed
// JSON is the product).
List<String> loudnormArgs(String audioPath) {
  return [
    '-i', audioPath,
    // The loudness instrument, printing its measurements as JSON.
    '-af', 'loudnorm=print_format=json',
    // Decode and discard: the log lines are the result.
    '-f', 'null', '-',
  ];
}

// The astats pass's argument list, shared by both measurers.
List<String> astatsArgs(String audioPath) {
  return [
    '-i', audioPath,
    // The level statistics (its Overall "RMS through" line is the
    // quietest level the check prints).
    '-af', 'astats',
    // Decode and discard: the log lines are the result.
    '-f', 'null', '-',
  ];
}

// The last stretch of a log — where ffmpeg's real error lives
// (the silence finder's tail habit).
String _logTail(String log) {
  // The log, trimmed of its trailing blank lines.
  final trimmed = log.trim();
  return trimmed.length <= 600
      ? trimmed
      : trimmed.substring(trimmed.length - 600);
}

// Measurer that runs the system ffmpeg binary as a child process.
// Used on desktop builds and by the tests on this machine.
class FfmpegSoundAnalyser implements SoundAnalyser {
  // Path or name of the ffmpeg binary. 'ffmpeg' finds it on the
  // PATH; tests pass the absolute path.
  final String ffmpegPath;

  const FfmpegSoundAnalyser({this.ffmpegPath = 'ffmpeg'});

  // Runs one analysis pass and returns its whole log, or throws
  // with ffmpeg's own words when the pass failed.
  Future<String> _runPass(List<String> args, String what) async {
    // Run the pass; ffmpeg writes its whole log to stderr.
    final result = await Process.run(ffmpegPath, args);
    if (result.exitCode != 0) {
      throw Exception(
        'ffmpeg could not $what: ${_logTail(result.stderr as String)}',
      );
    }
    return result.stderr as String;
  }

  @override
  Future<SoundLevels> analyse(String audioPath) async {
    // Pass 1: loudnorm's printout (loudness + true peak).
    final loudnormLog = await _runPass(
      loudnormArgs(audioPath),
      'measure the loudness',
    );
    // Pass 2: astats (the quietest level).
    final astatsLog = await _runPass(
      astatsArgs(audioPath),
      'measure the levels',
    );
    // The two logs together are the measurement.
    return levelsFromLogs(loudnormLog: loudnormLog, astatsLog: astatsLog);
  }
}
