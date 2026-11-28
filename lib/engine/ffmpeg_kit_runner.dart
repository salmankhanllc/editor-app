// ffmpeg_kit_runner.dart — the Android runner: executes the builder's
// argument list through the ffmpeg-kit library (ffmpeg_kit_flutter_new),
// because Android has no system ffmpeg binary to spawn as a process.
//
// It implements the same FfmpegRunner interface as ProcessFfmpegRunner, so
// the builder and the UI do not care which one is active.

import 'dart:async';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import 'ffmpeg_runner.dart';

class FfmpegKitRunner implements FfmpegRunner {
  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    // ffmpeg-kit runs asynchronously; a Completer turns its callbacks
    // back into the Future this interface promises.
    final completer = Completer<ExportResult>();

    await FFmpegKit.executeWithArgumentsAsync(
      arguments,
      // Complete callback: the session has finished one way or another.
      (session) async {
        final returnCode = await session.getReturnCode();
        if (ReturnCode.isSuccess(returnCode)) {
          onProgress?.call(1.0);
          completer.complete(
            ExportResult(success: true, outputPath: outputPath),
          );
        } else {
          // Report the REAL failure: the stack trace ffmpeg-kit recorded,
          // falling back to the session's own output text.
          final failStack = await session.getFailStackTrace();
          final output = await session.getOutput();
          completer.complete(
            ExportResult(
              success: false,
              outputPath: outputPath,
              errorMessage: (failStack != null && failStack.isNotEmpty)
                  ? failStack
                  : (output ?? 'ffmpeg-kit failed with no message.'),
            ),
          );
        }
      },
      // Log callback: not needed — errors come from the session above.
      null,
      // Statistics callback: ffmpeg-kit reports the time processed so
      // far, which becomes the 0.0–1.0 progress fraction.
      (statistics) {
        if (onProgress != null && totalDuration != null) {
          final totalMs = totalDuration.inMilliseconds;
          if (totalMs > 0) {
            onProgress(
              (statistics.getTime() / totalMs).clamp(0.0, 1.0),
            );
          }
        }
      },
    );

    return completer.future;
  }
}
