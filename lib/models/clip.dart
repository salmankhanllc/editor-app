// clip.dart — the model for ONE video clip on the timeline.
//
// A clip is a trimmed window into a source video file: the file itself is
// never changed, we only remember which part of it (trimStart..trimEnd)
// belongs in the final video. All editing operations (trim, split, delete)
// just create new Clip values — clips are immutable so the undo history in
// EditorState can safely keep old copies.

// One trimmed piece of a source video.
class Clip {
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
  });

  // The length of the part that will actually appear in the export.
  Duration get effectiveDuration => trimEnd - trimStart;

  // Returns a copy of this clip with the given fields changed. Used by
  // trim and split so the original clip object is never mutated.
  Clip copyWith({
    String? id,
    Duration? trimStart,
    Duration? trimEnd,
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
    );
  }
}
