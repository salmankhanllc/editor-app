// clip.dart — the model for ONE video clip on the timeline.
//
// A clip is a trimmed window into a source video file: the file itself is
// never changed, we only remember which part of it (trimStart..trimEnd)
// belongs in the final video, and at what speed it plays. All editing
// operations (trim, split, delete, speed) just create new Clip values —
// clips are immutable so the undo history in EditorState can safely keep
// old copies.

import 'clip_effect.dart';

// One trimmed piece of a source video.
class Clip {
  // The speeds the Speed tool offers, slowest to fastest. 1.0 is normal
  // speed. All four sit inside ffmpeg atempo's 0.5–2.0 range, so the
  // export needs exactly one atempo for any of them.
  static const List<double> allowedSpeeds = [0.5, 1.0, 1.5, 2.0];
  // Unique id so the UI and the state can find this clip even after
  // reordering. Given by the caller (EditorState generates it).
  final String id;

  // Full path of the source video file on the device.
  final String sourcePath;

  // Short display name shown on the timeline (usually the file name).
  final String fileName;

  // Total length of the source file (from the media probe).
  final Duration sourceDuration;

  // Where the used part starts inside the source file.
  final Duration trimStart;

  // Where the used part ends inside the source file.
  final Duration trimEnd;

  // Pixel size of the source video (0 when unknown). Needed for the
  // "original" canvas preset, which follows the first clip's size.
  final int sourceWidth;
  final int sourceHeight;

  // True when the source file has an audio track. The export engine needs
  // this: clips without audio get a silent track so all clips can be
  // joined with one simple concat.
  final bool hasAudio;

  // Playback speed of the used part (1.0 = normal). At 2.0 the clip
  // takes half the time in the export; at 0.5 it takes twice as long.
  // Only values from [allowedSpeeds] are ever stored (EditorState
  // enforces that).
  final double speed;

  // The one visual effect applied to THIS clip in the export (none
  // for most clips). Per-clip, unlike the project's filter look:
  // the Effects tool sets it on the selected clip only, and the
  // command builder applies its chain right after the filter step
  // of this clip's segment.
  final ClipEffect effect;

  const Clip({
    required this.id,
    required this.sourcePath,
    required this.fileName,
    required this.sourceDuration,
    required this.trimStart,
    required this.trimEnd,
    this.sourceWidth = 0,
    this.sourceHeight = 0,
    this.hasAudio = true,
    this.speed = 1.0,
    this.effect = ClipEffect.none,
  });

  // The length of the used window measured in SOURCE time: how much of
  // the file the export reads, before speed is applied. The command
  // builder windows its inputs with this.
  Duration get trimLength => trimEnd - trimStart;

  // The length this clip takes in the EXPORTED video — the one used
  // duration every screen and total must agree on (timeline card,
  // project total, preview). It is the trim length divided by the
  // speed: 2x halves it, 0.5x doubles it. The maths lives HERE, in this
  // one getter, so no caller ever divides by the speed itself.
  Duration get effectiveDuration =>
      Duration(microseconds: (trimLength.inMicroseconds / speed).round());

  // This clip as a plain JSON map — every stored field, durations as
  // whole microseconds (exact, no float dust). The project auto-save
  // (storage/project_store.dart) writes these maps to the phone so an
  // interrupted session resumes where it left off.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'sourcePath': sourcePath,
      'fileName': fileName,
      'sourceDurationUs': sourceDuration.inMicroseconds,
      'trimStartUs': trimStart.inMicroseconds,
      'trimEndUs': trimEnd.inMicroseconds,
      'sourceWidth': sourceWidth,
      'sourceHeight': sourceHeight,
      'hasAudio': hasAudio,
      'speed': speed,
      'effect': effect.name,
    };
  }

  // Rebuilds a clip from its toJson map. Throws when a field is
  // missing or of the wrong type — the project store catches that
  // and treats the whole saved project as unreadable rather than
  // resuming from half a clip. The ONE exception is the effect: it
  // is read leniently (absent or unknown = no effect), because saves
  // written before effects existed must still load.
  factory Clip.fromJson(Map<String, dynamic> json) {
    return Clip(
      id: json['id'] as String,
      sourcePath: json['sourcePath'] as String,
      fileName: json['fileName'] as String,
      sourceDuration:
          Duration(microseconds: (json['sourceDurationUs'] as num).toInt()),
      trimStart:
          Duration(microseconds: (json['trimStartUs'] as num).toInt()),
      trimEnd: Duration(microseconds: (json['trimEndUs'] as num).toInt()),
      sourceWidth: (json['sourceWidth'] as num).toInt(),
      sourceHeight: (json['sourceHeight'] as num).toInt(),
      hasAudio: json['hasAudio'] as bool,
      speed: (json['speed'] as num).toDouble(),
      effect: ClipEffect.values.firstWhere(
        (e) => e.name == json['effect'],
        orElse: () => ClipEffect.none,
      ),
    );
  }

  // Returns a copy of this clip with the given fields changed. Used by
  // trim, split and the speed tool so the original clip object is never
  // mutated.
  Clip copyWith({
    String? id,
    Duration? trimStart,
    Duration? trimEnd,
    double? speed,
    ClipEffect? effect,
  }) {
    return Clip(
      id: id ?? this.id,
      sourcePath: sourcePath,
      fileName: fileName,
      sourceDuration: sourceDuration,
      trimStart: trimStart ?? this.trimStart,
      trimEnd: trimEnd ?? this.trimEnd,
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      hasAudio: hasAudio,
      speed: speed ?? this.speed,
      effect: effect ?? this.effect,
    );
  }
}
