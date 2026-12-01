// ffmpeg_kit_sound_analyser.dart — the Android sound measurer:
// runs the same two analysis passes as the process measurer
// (sound_analyser.dart) through ffmpeg-kit, because Android has no
// system ffmpeg binary to spawn. Both passes' logs are read from
// their finished sessions' output and combined by the same
// levelsFromLogs, so both platforms report identical levels for
// identical audio.

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

import '../models/sound_levels.dart';
import 'sound_analyser.dart';

class FfmpegKitSoundAnalyser implements SoundAnalyser {
  // Runs one analysis pass and returns its whole log, or throws
  // with ffmpeg's own words when the pass failed (LESSONS rule 3:
  // the tail of the log is where its error lives).
  Future<String> _runPass(List<String> args, String what) async {
    // Run the pass and wait for the session to finish.
    final session = await FFmpegKit.executeWithArguments(args);
    // The session's whole log: ffmpeg writes the instruments'
    // printouts into it, exactly as it writes them to stderr on
    // desktop.
    final output = await session.getOutput() ?? '';
    // A failed run reports ffmpeg's own words.
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      // The log's last stretch, like the process measurer's tail.
      final tail =
          output.length <= 600 ? output : output.substring(output.length - 600);
      throw Exception('ffmpeg could not $what: $tail');
    }
    return output;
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
