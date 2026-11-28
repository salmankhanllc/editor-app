// ffmpeg_runner.dart — runs an ffmpeg argument list and reports the result.
//
// The export engine is split in two on purpose:
//   * FfmpegCommandBuilder (pure Dart) decides WHAT the command is.
//   * FfmpegRunner (this file) decides HOW it is executed.
// On desktop and in tests the command runs as a normal process (system
// ffmpeg). On Android there is no system ffmpeg, so FfmpegKitRunner (in
// ffmpeg_kit_runner.dart) executes the same argument list through the
// ffmpeg-kit library instead. The UI only talks to this interface, so
// swapping the runner never touches the builder or the screens.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ffmpeg_kit_runner.dart';

// The outcome of one export run.
class ExportResult {
  // True when ffmpeg finished with exit code / return code 0.
  final bool success;

  // Where the finished MP4 was written (the path that was requested).
  final String outputPath;

  // On failure: the REAL error text from ffmpeg (never a generic
  // "failed" — see LESSONS.md rule 3). Empty on success.
  final String errorMessage;

  const ExportResult({
    required this.success,
    required this.outputPath,
    this.errorMessage = '',
  });
}

// What every ffmpeg executor must be able to do.
abstract class FfmpegRunner {
  // Runs [arguments] (produced by FfmpegCommandBuilder) and completes with
  // the result. [totalDuration] is the expected output length, used only
  // to turn ffmpeg's progress reports into a 0.0–1.0 fraction for
  // [onProgress].
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  });
}

// Picks the right runner for the platform the app is running on:
// ffmpeg-kit on Android, a system ffmpeg process everywhere else.
FfmpegRunner createDefaultRunner() {
  if (!kIsWeb && Platform.isAndroid) {
    return FfmpegKitRunner();
  }
  return ProcessFfmpegRunner();
}

// Runner that executes a real ffmpeg binary as a child process.
// Used on desktop builds and by the engine smoke test on this machine.
class ProcessFfmpegRunner implements FfmpegRunner {
  // Path or name of the ffmpeg binary. 'ffmpeg' finds it on the PATH;
  // tests pass the absolute path.
  final String ffmpegPath;

  const ProcessFfmpegRunner({this.ffmpegPath = 'ffmpeg'});

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    // Start ffmpeg. If the binary itself is missing, Process.start throws
    // — catch it and report the real reason instead of crashing.
    final Process process;
    try {
      process = await Process.start(ffmpegPath, arguments);
    } on ProcessException catch (e) {
      return ExportResult(
        success: false,
        outputPath: outputPath,
        errorMessage: 'Could not start ffmpeg ($ffmpegPath): ${e.message}',
      );
    }

    // ffmpeg writes ALL of its progress and error output to stderr.
    // Collect it: progress comes from the "time=HH:MM:SS.xx" markers, and
    // on failure the tail of this text is the real error we show the user.
    final stderrBuffer = StringBuffer();
    final stderrDone = process.stderr
        .transform(utf8.decoder)
        .listen((chunk) {
          stderrBuffer.write(chunk);
          if (onProgress != null && totalDuration != null) {
            final t = _lastTimeMarker(stderrBuffer.toString());
            if (t != null && totalDuration.inMilliseconds > 0) {
              onProgress(
                (t.inMilliseconds / totalDuration.inMilliseconds)
                    .clamp(0.0, 1.0),
              );
            }
          }
        })
        .asFuture<void>();

    final exitCode = await process.exitCode;
    await stderrDone;

    if (exitCode == 0) {
      onProgress?.call(1.0);
      return ExportResult(success: true, outputPath: outputPath);
    }
    return ExportResult(
      success: false,
      outputPath: outputPath,
      errorMessage: _tail(stderrBuffer.toString()),
    );
  }

  // Finds the last "time=HH:MM:SS.xx" progress marker in ffmpeg's output
  // and converts it to a Duration. Returns null when none has appeared.
  static Duration? _lastTimeMarker(String text) {
    final matches = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)').allMatches(text);
    if (matches.isEmpty) return null;
    final m = matches.last;
    final hours = int.parse(m.group(1)!);
    final minutes = int.parse(m.group(2)!);
    final seconds = double.parse(m.group(3)!);
    return Duration(
      hours: hours,
      minutes: minutes,
      milliseconds: (seconds * 1000).round(),
    );
  }

  // The last part of ffmpeg's output — where the actual error line lives.
  static String _tail(String text) {
    final trimmed = text.trim();
    const maxChars = 600;
    if (trimmed.length <= maxChars) return trimmed;
    return trimmed.substring(trimmed.length - maxChars);
  }
}
