// ffmpeg_kit_silence_finder.dart — the Android pause
// listener (wave 87): runs the same silencedetect pass
// as the process listener (engine/silence_finder.dart)
// through ffmpeg-kit, because Android has no system
// ffmpeg binary to spawn. The pass's log is read from
// the finished session's output and read by the same
// silenceSpansFromLog, so both platforms report
// identical spans for identical audio.

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import 'moment_finder.dart' show momentLogTail;
import 'silence_finder.dart';

class FfmpegKitSilenceFinder implements SilenceFinder {
  @override
  Future<List<SilenceSpan>> findSilences({
    required String sourcePath,
    required Duration windowStart,
    required Duration windowLength,
  }) async {
    // Run the pass and wait for the session to finish.
    final session = await FFmpegKit.executeWithArguments(
      silenceDetectArgs(
        sourcePath,
        windowStart: windowStart,
        windowLength: windowLength,
      ),
    );
    // The session's whole log: ffmpeg writes the
    // detection lines into it, exactly as it writes
    // them to stderr on desktop.
    final output = await session.getOutput() ?? '';
    // A failed run reports ffmpeg's own words (LESSONS
    // rule 3): the tail of the log is where its error
    // lives.
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      throw Exception(
        'ffmpeg could not listen for pauses: '
        '${momentLogTail(output)}',
      );
    }
    // The log is the result: read the spans out of it.
    return silenceSpansFromLog(output, windowLength: windowLength);
  }
}
