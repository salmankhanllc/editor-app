// ffmpeg_kit_probe.dart — the Android media prober: reads duration, size
// and audio presence through ffmpeg-kit's media information, because
// Android has no ffprobe binary. Implements the same MediaProbe interface
// as FfprobeMediaProbe.

import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';

import 'media_probe.dart';

class FfmpegKitMediaProbe implements MediaProbe {
  @override
  Future<MediaInfo> probe(String path) async {
    // Ask ffprobe-kit to parse the file's media information.
    final session = await FFprobeKit.getMediaInformation(path);
    final info = session.getMediaInformation();
    if (info == null) {
      throw Exception('ffmpeg-kit could not read "$path".');
    }

    // Duration arrives as a string of seconds (e.g. "4.096").
    final durationSeconds = double.tryParse(info.getDuration() ?? '') ?? 0;
    if (durationSeconds <= 0) {
      throw Exception('Could not read the duration of "$path".');
    }

    // Walk the streams: first video stream gives the size, any audio
    // stream sets hasAudio.
    var width = 0;
    var height = 0;
    var hasAudio = false;
    for (final stream in info.getStreams()) {
      final type = stream.getType();
      if (type == 'video' && width == 0) {
        width = stream.getWidth() ?? 0;
        height = stream.getHeight() ?? 0;
      }
      if (type == 'audio') {
        hasAudio = true;
      }
    }
    if (width == 0 && height == 0) {
      throw Exception('No video stream found in "$path".');
    }

    return MediaInfo(
      duration: Duration(milliseconds: (durationSeconds * 1000).round()),
      width: width,
      height: height,
      hasAudio: hasAudio,
    );
  }
}
