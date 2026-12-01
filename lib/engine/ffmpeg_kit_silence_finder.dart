// ffmpeg_kit_silence_finder.dart — the Android silence listener:
// runs the same silencedetect argument list as the process listener
// (silence_finder.dart) through ffmpeg-kit, because Android has no
// system ffmpeg binary to spawn. The detector's log lines are read
// from the finished session's output and parsed by the same parser,
// so both platforms report identical ranges for identical audio.

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import '../models/silence_range.dart';
import 'silence_finder.dart';

class FfmpegKitSilenceFinder implements SilenceFinder {
  @override
  Future<List<SilenceRange>> find(
    String path, {
    required Duration start,
    required Duration duration,
  }) async {
    // Run the detection and wait for the session to finish.
    final session = await FFmpegKit.executeWithArguments(
      silenceDetectArgs(path, start: start, duration: duration),
    );
    // The session's whole log: ffmpeg writes the detector's lines
    // into it, exactly as it writes them to stderr on desktop.
    final output = await session.getOutput() ?? '';
    // A failed run reports ffmpeg's own words (LESSONS rule 3):
    // the tail of the log is where its error lives.
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      // The log's last stretch, like the process listener's tail.
      final tail =
          output.length <= 600 ? output : output.substring(output.length - 600);
      throw Exception('ffmpeg could not listen to the clip: $tail');
    }
    // The log is the result: parse its detector lines.
    return parseSilenceDetectOutput(output, window: duration);
  }
}
