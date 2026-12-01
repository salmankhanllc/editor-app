// ffmpeg_kit_moment_finder.dart — the Android loudness
// measurer: runs the same measurement passes as the process
// measurer (moment_finder.dart) through ffmpeg-kit, because
// Android has no system ffmpeg binary to spawn. The passes'
// logs are read from their finished sessions' output and read
// by the same seriesFromLog, so both platforms report
// identical series for identical audio.

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import 'moment_finder.dart';

class FfmpegKitMomentFinder implements MomentFinder {
  @override
  Future<List<double>> measure(
    String path, {
    required Duration start,
    required Duration duration,
  }) async {
    // Which pass this window takes (see momentWholeWindow).
    final whole = momentWholeWindow(duration);
    // Run the pass and wait for the session to finish.
    final session = await FFmpegKit.executeWithArguments(
      whole
          ? momentWholeArgs(path, start: start, duration: duration)
          : momentWindowArgs(path, start: start, duration: duration),
    );
    // The session's whole log: ffmpeg writes the measurement
    // lines into it, exactly as it writes them to stderr on
    // desktop.
    final output = await session.getOutput() ?? '';
    // A failed run reports ffmpeg's own words (LESSONS rule 3):
    // the tail of the log is where its error lives.
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      throw Exception(
        'ffmpeg could not listen to the clip: '
        '${momentLogTail(output)}',
      );
    }
    // The log is the result: read the series out of it.
    return seriesFromLog(output, wholeWindow: whole);
  }
}
