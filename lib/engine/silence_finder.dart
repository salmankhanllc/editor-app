// silence_finder.dart — WAVE 87: the pause listener
// behind Make Clips' "Cut the pauses" (CreatorSuite's
// "cuts the dead air", in this app's honest on-device
// shape). It listens to ONE window of a video with
// ffmpeg's silencedetect and answers the spans inside
// that window where the sound stays under the noise
// line for at least [SilenceFinder.minPauseSeconds] —
// the pauses the tightener (engine/clip_tightener.dart)
// then cuts out of the moment.
//
// The shape mirrors the loudness measurer's
// (engine/moment_finder.dart): an interface, a process
// implementation for desktop and tests, an ffmpeg-kit
// implementation for Android, ONE argument list and
// ONE log parser both platforms share, so the two can
// never drift apart. Spans are WINDOW-LOCAL: the pass
// input-seeks to the window's start, so the log's own
// timestamps already count from the window's first
// second — the cut map's home ground.

import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ffmpeg_command_builder.dart';
import 'ffmpeg_kit_silence_finder.dart';
import 'moment_finder.dart' show momentLogTail;

/// One silent span inside a listened window: from
/// [start] to [end], both counted from the WINDOW's
/// start (see the file header). Immutable, with value
/// equality so tests can compare span lists directly.
class SilenceSpan {
  /// Where the silence starts, from the window's start.
  final Duration start;

  /// Where the silence ends, from the window's start.
  final Duration end;

  const SilenceSpan({required this.start, required this.end});

  /// How long the silence lasts.
  Duration get length => end - start;

  @override
  bool operator ==(Object other) =>
      other is SilenceSpan && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() =>
      'SilenceSpan(${start.inMilliseconds / 1000}s–'
      '${end.inMilliseconds / 1000}s)';
}

/// What a pause listener must be able to do: answer
/// the silent spans inside one window of a video.
abstract class SilenceFinder {
  /// The level a stretch of sound must stay under to
  /// count as silence, in dB. Speech pauses in real
  /// recordings sit near the room's own noise; -45 dB
  /// is under any spoken word and above most rooms'
  /// floors, so breaths and room tone do not read as
  /// pauses but a true gap does.
  static const double noiseDb = -45;

  /// The shortest stretch of silence that counts as a
  /// pause worth cutting, in seconds (the brief's
  /// "~0.6 s"): shorter gaps are the natural breath
  /// between words, and cutting them would chop the
  /// speech itself.
  static const double minPauseSeconds = 0.6;

  /// Listens to the window of [sourcePath] starting at
  /// [windowStart] (SOURCE time) and running for
  /// [windowLength], and answers its silent spans in
  /// WINDOW-LOCAL time (see the file header), in time
  /// order. Throws with ffmpeg's own words when the
  /// file cannot be listened to — the caller shows
  /// them plainly (LESSONS.md rule 3).
  Future<List<SilenceSpan>> findSilences({
    required String sourcePath,
    required Duration windowStart,
    required Duration windowLength,
  });
}

/// Picks the platform's listener, mirroring
/// createDefaultMomentFinder: ffmpeg-kit on Android
/// (there is no system binary to spawn), the process
/// listener everywhere else.
SilenceFinder createDefaultSilenceFinder() {
  if (!kIsWeb && Platform.isAndroid) {
    return FfmpegKitSilenceFinder();
  }
  return FfmpegSilenceFinder();
}

/// The silencedetect argument list both listeners run:
/// read only the window (input seeking, the measurer's
/// own habit), drop the picture, run silencedetect at
/// the standing noise line and minimum length, and
/// throw the decoded audio away (the null muxer) — the
/// printed silence_start / silence_end lines are the
/// result.
List<String> silenceDetectArgs(
  String path, {
  required Duration windowStart,
  required Duration windowLength,
}) {
  return [
    // Read only the used window of the file.
    '-ss', FfmpegCommandBuilder.seconds(windowStart),
    '-t', FfmpegCommandBuilder.seconds(windowLength),
    '-i', path,
    // No picture is needed to hear silence.
    '-vn',
    // The detection: under the noise line, for at
    // least the minimum pause, counts as silence.
    '-af', 'silencedetect=noise=${SilenceFinder.noiseDb}dB'
        ':d=${SilenceFinder.minPauseSeconds}',
    // Decode and discard: the log lines are the result.
    '-f', 'null', '-',
  ];
}

/// The silent spans in one detection pass's log (the
/// process listener's stderr, the kit listener's
/// session output — the same lines either way). Pure:
/// the two listeners share it so they can never drift.
///
/// ffmpeg prints a pair of lines per silence —
/// "silence_start: 2.003" where it begins and
/// "silence_end: 5.011 | silence_duration: 3.008"
/// where it ends — counted from the window's start
/// (the pass input-seeks). A silence still standing
/// when the window ends prints only its start; it
/// closes at [windowLength]. Spans shorter than the
/// minimum pause are dropped (the pass's own d= asks
/// for the same line; this is the second guard, and
/// it keeps a hand-fed log honest), spans are clipped
/// into the window, and the answer is in time order.
List<SilenceSpan> silenceSpansFromLog(
  String log, {
  required Duration windowLength,
}) {
  // The line shapes ffmpeg prints (the timestamps are
  // plain seconds with up to six decimals).
  final startPattern = RegExp(r'silence_start:\s*(-?[\d.]+)');
  final endPattern = RegExp(r'silence_end:\s*(-?[\d.]+)');
  // The window's length in seconds: every span is
  // clipped inside it.
  final windowSeconds = windowLength.inMicroseconds / 1e6;
  // The spans, in the order the log names them.
  final spans = <SilenceSpan>[];
  // The standing silence's start, in seconds (null
  // between silences).
  double? openStart;
  // Closes the standing silence at [endSeconds] and
  // keeps it when it clears the minimum pause.
  void close(double endSeconds) {
    final start = openStart;
    openStart = null;
    if (start == null) return;
    // The span, clipped into the window at both ends.
    final clippedStart = start.clamp(0.0, windowSeconds).toDouble();
    final clippedEnd = endSeconds.clamp(0.0, windowSeconds).toDouble();
    // The minimum-pause guard (see the header): a hair
    // of slack for the log's own rounding (a true 0.6 s
    // pause can print as 0.598 of measured samples).
    if (clippedEnd - clippedStart <
        SilenceFinder.minPauseSeconds - 0.02) {
      return;
    }
    spans.add(
      SilenceSpan(
        start: Duration(microseconds: (clippedStart * 1e6).round()),
        end: Duration(microseconds: (clippedEnd * 1e6).round()),
      ),
    );
  }

  // Line by line: a start opens a silence, an end
  // closes the standing one.
  for (final line in log.split('\n')) {
    final startMatch = startPattern.firstMatch(line);
    if (startMatch != null) {
      openStart = double.tryParse(startMatch.group(1)!);
      continue;
    }
    final endMatch = endPattern.firstMatch(line);
    if (endMatch != null) {
      final end = double.tryParse(endMatch.group(1)!);
      if (end != null) close(end);
    }
  }
  // A silence still standing at the log's end runs to
  // the window's end (see the header).
  if (openStart != null) close(windowSeconds);
  // In time order, whatever order the log printed.
  spans.sort((a, b) => a.start.compareTo(b.start));
  return spans;
}

/// The process listener: runs the system ffmpeg binary
/// as a child process. Used on desktop builds and by
/// the tests on this machine.
class FfmpegSilenceFinder implements SilenceFinder {
  /// Path or name of the ffmpeg binary. 'ffmpeg' finds
  /// it on the PATH; tests pass the absolute path.
  final String ffmpegPath;

  const FfmpegSilenceFinder({this.ffmpegPath = 'ffmpeg'});

  @override
  Future<List<SilenceSpan>> findSilences({
    required String sourcePath,
    required Duration windowStart,
    required Duration windowLength,
  }) async {
    // Run the detection pass over the window.
    final result = await Process.run(
      ffmpegPath,
      silenceDetectArgs(
        sourcePath,
        windowStart: windowStart,
        windowLength: windowLength,
      ),
    );
    // A failed run reports ffmpeg's own words (LESSONS
    // rule 3): the tail of the log is where its error
    // lives.
    if (result.exitCode != 0) {
      throw Exception(
        'ffmpeg could not listen for pauses: '
        '${momentLogTail(result.stderr as String)}',
      );
    }
    // The log is the result: read the spans out of it.
    return silenceSpansFromLog(
      result.stderr as String,
      windowLength: windowLength,
    );
  }
}
