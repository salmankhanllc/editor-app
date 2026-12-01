// ffmpeg_kit_noise_floor.dart — the Android noise measurer:
// runs the same measurement passes as the process measurer
// (noise_floor.dart) through ffmpeg-kit, because Android has no
// system ffmpeg binary to spawn. The passes' logs are read from
// their finished sessions' output and read by the same
// floorFromLog, so both platforms report identical floors for
// identical audio.

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import 'noise_floor.dart';

class FfmpegKitNoiseFloorMeasurer implements NoiseFloorMeasurer {
  @override
  Future<double> measure(
    String path, {
    required Duration start,
    required Duration duration,
  }) async {
    // Which pass this window takes (see noiseFloorWholeWindow).
    final whole = noiseFloorWholeWindow(duration);
    // Run the pass and wait for the session to finish.
    final session = await FFmpegKit.executeWithArguments(
      whole
          ? noiseFloorWholeArgs(path, start: start, duration: duration)
          : noiseFloorWindowArgs(path, start: start, duration: duration),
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
        '${noiseFloorLogTail(output)}',
      );
    }
    // The log is the result: read the floor out of it.
    return floorFromLog(output, wholeWindow: whole);
  }
}
