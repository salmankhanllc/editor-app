// noise_residual.dart — renders the "Hear what's removed"
// preview of the Audio panel's Noise Fix section: a few seconds
// of ONLY the noise the fix takes out of the selected clip.
//
// The honest route to the removed part is the filter's own:
// afftdn has an output mode (om=noise, verified in its help on
// the real ffmpeg 8.1.2) that outputs exactly the noise it
// removed — no subtraction trick, no phase games. The render
// runs the clip's own afftdn fragment in that mode (see
// AudioFix.noiseRemovedChain) over the window from the clip's
// trim start, capped at five seconds, normalised the way the
// export normalises a clip's audio first. It is the noise fix's
// removed part only — the Voice Fix's other stages are not part
// of what this button promises, and the window plays at the
// source's own speed (the export applies the fix after the
// speed stage; the hiss itself is the same hiss).
//
// The file lands in the app's CACHE folder, asked from the
// platform through the "editor/storage" channel — never
// Directory.systemTemp, which on Android is the app's code
// cache, a folder no share sheet can serve (the v2.0.1 lesson,
// applied here the project package's way). The panel hands the
// finished file to the share sheet so the user can open it in
// a player and actually hear it.

import 'dart:io';

import 'package:flutter/services.dart';

import '../models/clip.dart';
import 'ffmpeg_command_builder.dart';
import 'ffmpeg_runner.dart';

// The longest preview the button renders: enough to hear the
// hiss clearly, short enough to render in a breath.
const Duration noiseResidualMaxLength = Duration(seconds: 5);

// The length a preview of a clip trimmed to [trimLength] runs:
// the trim itself, capped at [noiseResidualMaxLength].
Duration noiseResidualDuration(Duration trimLength) =>
    trimLength > noiseResidualMaxLength ? noiseResidualMaxLength : trimLength;

// The argument list for one preview render: read the window
// from the clip's trim start (input seeking, the builder's own
// habit), drop the picture, normalise the audio the export's
// way, run the fix's removed-noise fragment, and write a WAV
// (a format every player on the phone can open from a share).
List<String> noiseResidualArgs({
  required String sourcePath,
  required Duration start,
  required Duration duration,
  required String removedChain,
  required String outputPath,
}) {
  return [
    // Overwrite the output (the builder's first argument).
    '-y',
    // Read only the preview window of the file.
    '-ss', FfmpegCommandBuilder.seconds(start),
    '-t', FfmpegCommandBuilder.seconds(duration),
    '-i', sourcePath,
    // No picture is needed to hear noise.
    '-vn',
    // The export's own normalisation, then the removed noise.
    '-af',
    'aresample=48000'
        ',aformat=sample_fmts=fltp:channel_layouts=stereo'
        ',$removedChain',
    // The preview file itself.
    outputPath,
  ];
}

// What every removed-noise renderer must be able to do.
abstract class NoiseResidualService {
  // Renders the preview for [clip] — from its trim start, at
  // most [noiseResidualMaxLength] long, with the clip's stored
  // noise fix — and answers the finished file's path. Throws
  // with the real reason (ffmpeg's own words, or the folder's
  // refusal) when the render cannot be made.
  Future<String> renderRemovedNoise(Clip clip);
}

// Picks the right renderer for the platform: the platform's
// own runner (ffmpeg-kit on Android, a process elsewhere) and
// the platform's cache folder.
NoiseResidualService createDefaultNoiseResidualService() {
  return AppNoiseResidualService(runner: createDefaultRunner());
}

// The production renderer: runs through the handed-in runner
// into the app's cache folder.
class AppNoiseResidualService implements NoiseResidualService {
  // The platform channel that answers the app's folders. The
  // name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The executor the render runs through.
  final FfmpegRunner runner;

  // The cache-folder answer, injected by tests (null = ask the
  // platform).
  final Future<String?> Function()? _cacheDirOverride;

  AppNoiseResidualService({
    required this.runner,
    Future<String?> Function()? cacheDirPath,
  }) : _cacheDirOverride = cacheDirPath;

  // The app's cache folder, asked from the platform. A platform
  // that cannot answer answers null — the render then refuses
  // plainly: writing into a guessed folder (Dart's systemTemp
  // is the app's code cache on Android, which no share sheet
  // can serve) would produce a file the user can never hear,
  // which is worse than not rendering (the project package's
  // reasoning, applied verbatim).
  Future<String?> _cacheDir() async {
    // The injected answer wins (tests).
    if (_cacheDirOverride != null) return _cacheDirOverride();
    try {
      return await _channel.invokeMethod<String>('cacheDirPath');
    } catch (_) {
      // No answer is an answer: the folder is unknown.
      return null;
    }
  }

  // The preview file's name for one clip + fix: an FNV-1a hash
  // of everything that changes the sound (the source, the trim
  // window, the dose, the measured floor), so a changed fix
  // renders a fresh file and an unchanged one reuses its own.
  // (String.hashCode is only stable within one run — the
  // thumbnail service's reason for the same tiny hash.)
  static String _previewName(Clip clip) {
    // The text being hashed: everything the preview hears.
    final fix = clip.audioFix;
    final text = '${clip.sourcePath}|'
        '${clip.trimStart.inMicroseconds}|'
        '${clip.trimEnd.inMicroseconds}|'
        '${fix.noiseAmount}|${fix.noiseFloorDb}';
    // FNV-1a 32-bit: xor each code unit in, then multiply.
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return 'noise_removed_${hash.toRadixString(16)}.wav';
  }

  @override
  Future<String> renderRemovedNoise(Clip clip) async {
    // The clip's removed-noise fragment ('' at dose 0 — the
    // panel gates that tap with its own plain words, and this
    // is the service's word of the same rule).
    final removedChain = clip.audioFix.noiseRemovedChain;
    if (removedChain.isEmpty) {
      throw Exception(
        'Nothing is being removed yet — set an Amount above '
        'zero first.',
      );
    }
    // The cache folder the preview waits in.
    final cache = await _cacheDir();
    if (cache == null) {
      throw Exception(
        'There is no room on this phone to make the preview.',
      );
    }
    final folder = Directory(cache);
    await folder.create(recursive: true);
    // The preview's path, named by its content (see above).
    final outputPath = '${folder.path}/${_previewName(clip)}';
    // Build and run the ONE render command.
    final result = await runner.run(
      noiseResidualArgs(
        sourcePath: clip.sourcePath,
        start: clip.trimStart,
        duration: noiseResidualDuration(clip.trimLength),
        removedChain: removedChain,
        outputPath: outputPath,
      ),
      outputPath: outputPath,
      totalDuration: noiseResidualDuration(clip.trimLength),
    );
    // The render failed: ffmpeg's real words.
    if (!result.success) {
      throw Exception(result.errorMessage);
    }
    // The finished preview's path.
    return outputPath;
  }
}
