// media_probe.dart — reads the facts about a video file that the editor
// needs before it can put the file on the timeline: how long it is, its
// pixel size, and whether it has an audio track.
//
// Like the export runner, probing sits behind an interface: ffprobe as a
// process on desktop/tests, ffmpeg-kit's media information on Android.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ffmpeg_kit_probe.dart';

// The facts gathered about one video file.
class MediaInfo {
  final Duration duration;
  final int width;
  final int height;
  final bool hasAudio;

  const MediaInfo({
    required this.duration,
    required this.width,
    required this.height,
    required this.hasAudio,
  });
}

// What every prober must be able to do.
abstract class MediaProbe {
  // Reads [path] and returns its MediaInfo. Throws with a readable message
  // when the file cannot be read as a video.
  Future<MediaInfo> probe(String path);
}

// Picks the right prober for the platform (see ffmpeg_runner.dart for the
// same pattern on the export side).
MediaProbe createDefaultProbe() {
  if (!kIsWeb && Platform.isAndroid) {
    return FfmpegKitMediaProbe();
  }
  return FfprobeMediaProbe();
}

// Prober that runs the ffprobe binary (ships with ffmpeg on desktop).
class FfprobeMediaProbe implements MediaProbe {
  // Path or name of the ffprobe binary.
  final String ffprobePath;

  const FfprobeMediaProbe({this.ffprobePath = 'ffprobe'});

  @override
  Future<MediaInfo> probe(String path) async {
    // Ask ffprobe for the stream list and the format duration as JSON.
    final result = await Process.run(ffprobePath, [
      '-v', 'error',
      '-show_streams',
      '-show_format',
      '-of', 'json',
      path,
    ]);
    if (result.exitCode != 0) {
      // Show ffprobe's own words, not a generic failure (LESSONS rule 3).
      throw Exception('ffprobe could not read "$path": ${result.stderr}');
    }

    final json = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    final streams = (json['streams'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();

    // Find the first video stream (for size) and any audio stream.
    Map<String, dynamic>? video;
    var hasAudio = false;
    for (final stream in streams) {
      if (stream['codec_type'] == 'video' && video == null) {
        video = stream;
      }
      if (stream['codec_type'] == 'audio') {
        hasAudio = true;
      }
    }
    if (video == null) {
      throw Exception('No video stream found in "$path".');
    }

    // Duration: prefer the format-level value, fall back to the stream's.
    final format = json['format'] as Map<String, dynamic>?;
    final durationText =
        (format?['duration'] ?? video['duration'])?.toString();
    final durationSeconds = double.tryParse(durationText ?? '') ?? 0;
    if (durationSeconds <= 0) {
      throw Exception('Could not read the duration of "$path".');
    }

    return MediaInfo(
      duration: Duration(milliseconds: (durationSeconds * 1000).round()),
      width: (video['width'] as num?)?.toInt() ?? 0,
      height: (video['height'] as num?)?.toInt() ?? 0,
      hasAudio: hasAudio,
    );
  }
}
