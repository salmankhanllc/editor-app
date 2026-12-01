// silence_finder.dart — listens to one clip's used window and lists
// the stretches of silence in it, for the Audio panel's Cut Silences
// section.
//
// Like the probe and the export runner, listening sits behind an
// interface: an ffmpeg process on desktop/tests, ffmpeg-kit on
// Android (ffmpeg_kit_silence_finder.dart). The finder only ever
// REPORTS ranges — it never cuts anything. Cutting is the user's
// confirmed choice in the panel, applied by EditorState; that
// separation is the feature's design law (the detector proposes,
// the user disposes — the shape the Audacity/Audition/Descript
// teardowns all converged on).
//
// What counts as silence is Audacity's Truncate Silence vocabulary:
// a stretch quieter than -35 dB lasting at least 0.5 seconds. Both
// numbers are printed in the panel as small print, not settings —
// v1 keeps the vocabulary fixed so the list the user confirms is
// the list the maths below describes.

import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/silence_range.dart';
import 'ffmpeg_command_builder.dart';
import 'ffmpeg_kit_silence_finder.dart';

// What every silence listener must be able to do.
abstract class SilenceFinder {
  // The loudness ceiling of a silence, in dB: anything quieter is
  // "silence" (Audacity's Truncate Silence threshold range is
  // -20…-80 dB; -35 sits in its conversational middle).
  static const double thresholdDb = -35;

  // The shortest stretch that counts as a silence. Shorter dips
  // (a breath, a beat between words) are not listed.
  static const Duration minSilence = Duration(milliseconds: 500);

  // Lists the silences in the window of [path] that starts at
  // [start] (a position inside the file) and runs for [duration].
  // The returned ranges are measured from the window's start, in
  // source time, clamped to the window, shortest first by position
  // (the order the detector met them). Throws with ffmpeg's own
  // words when the file cannot be listened to — the caller shows
  // them plainly (LESSONS.md rule 3).
  Future<List<SilenceRange>> find(
    String path, {
    required Duration start,
    required Duration duration,
  });
}

// Picks the right listener for the platform (see media_probe.dart
// for the same pattern on the probing side).
SilenceFinder createDefaultSilenceFinder() {
  if (!kIsWeb && Platform.isAndroid) {
    return FfmpegKitSilenceFinder();
  }
  return FfmpegSilenceFinder();
}

// Turns ffmpeg's silencedetect log into ranges. Shared by both
// platform listeners (the process one's stderr, the kit one's
// session output) so the two can never drift apart.
//
// The log's relevant lines look like:
//   [silencedetect @ 0x…] silence_start: 2.020136
//   [silencedetect @ 0x…] silence_end: 3.506213 | silence_duration: 1.486077
// (newer ffmpeg writes "Parsed_silencedetect_0" as the prefix; the
// parser matches the silence_start/silence_end words themselves, so
// both shapes parse.) A silence still running when the window ends
// may have no silence_end line at all on some builds — it is closed
// at the window's end here. Every range is then clamped to the
// window and any range shorter than SilenceFinder.minSilence is
// dropped: the filter is already asked for that minimum, so the
// drop is a second, testable line of defence.
List<SilenceRange> parseSilenceDetectOutput(
  String output, {
  required Duration window,
}) {
  // One detector event: the word, then its seconds value.
  final eventPattern = RegExp(r'silence_(start|end):\s*(-?[\d.]+)');
  // The window's length in seconds (the clamp's upper bound).
  final windowSeconds = window.inMicroseconds / 1e6;
  // The ranges as (start, end) seconds, in the order detected.
  final raw = <(double, double)>[];
  // The start of the silence currently open, if any.
  double? openStart;
  for (final match in eventPattern.allMatches(output)) {
    // This event's kind and its position in seconds.
    final isStart = match.group(1) == 'start';
    final at = double.parse(match.group(2)!);
    if (isStart) {
      // A new silence opens. (A start while one is already open
      // should never happen; the newer word wins, defensively.)
      openStart = at;
    } else {
      // A silence closes: from its remembered start (or the
      // window's start, if the log began mid-silence) to here.
      raw.add((openStart ?? 0, at));
      openStart = null;
    }
  }
  // A silence still open at the log's end runs to the window's end.
  if (openStart != null) raw.add((openStart, windowSeconds));
  // Clamp each range into the window and keep only the ones at
  // least the minimum length, as exact microsecond Durations.
  final ranges = <SilenceRange>[];
  for (final (start, end) in raw) {
    // The clamped ends, in seconds.
    final clampedStart = start.clamp(0.0, windowSeconds).toDouble();
    final clampedEnd = end.clamp(0.0, windowSeconds).toDouble();
    // The range as a SilenceRange (empty/inverted clamps vanish).
    final range = SilenceRange(
      start: Duration(microseconds: (clampedStart * 1e6).round()),
      end: Duration(microseconds: (clampedEnd * 1e6).round()),
    );
    if (range.length >= SilenceFinder.minSilence) ranges.add(range);
  }
  return ranges;
}

// The silencedetect filter argument both listeners run: the
// threshold and the minimum length from the interface's constants,
// so the filter and the parser enforce the same vocabulary.
String silenceDetectFilter() =>
    'silencedetect=noise=${SilenceFinder.thresholdDb.toStringAsFixed(0)}dB'
    ':d=${SilenceFinder.minSilence.inMilliseconds / 1000}';

// The ffmpeg argument list both listeners run for one window: read
// only the window (input seeking, the builder's own habit), drop
// the picture, detect, and throw the decoded audio away (the null
// muxer) — the LOG is the product.
List<String> silenceDetectArgs(
  String path, {
  required Duration start,
  required Duration duration,
}) {
  return [
    // Read only the used window of the file.
    '-ss', FfmpegCommandBuilder.seconds(start),
    '-t', FfmpegCommandBuilder.seconds(duration),
    '-i', path,
    // No picture is needed to hear silence.
    '-vn',
    // The detector itself.
    '-af', silenceDetectFilter(),
    // Decode and discard: the log lines are the result.
    '-f', 'null', '-',
  ];
}

// Listener that runs the system ffmpeg binary as a child process.
// Used on desktop builds and by the tests on this machine.
class FfmpegSilenceFinder implements SilenceFinder {
  // Path or name of the ffmpeg binary. 'ffmpeg' finds it on the
  // PATH; tests pass the absolute path.
  final String ffmpegPath;

  const FfmpegSilenceFinder({this.ffmpegPath = 'ffmpeg'});

  @override
  Future<List<SilenceRange>> find(
    String path, {
    required Duration start,
    required Duration duration,
  }) async {
    // Run the detection; ffmpeg writes its whole log to stderr.
    final result = await Process.run(
      ffmpegPath,
      silenceDetectArgs(path, start: start, duration: duration),
    );
    if (result.exitCode != 0) {
      // Show ffmpeg's own words, not a generic failure (LESSONS
      // rule 3): the tail of the log is where its error lives.
      final log = (result.stderr as String).trim();
      // The log's last stretch, like the export runner's tail.
      final tail = log.length <= 600 ? log : log.substring(log.length - 600);
      throw Exception('ffmpeg could not listen to the clip: $tail');
    }
    // The log is the result: parse its detector lines.
    return parseSilenceDetectOutput(
      result.stderr as String,
      window: duration,
    );
  }
}
