// audio_settings.dart — the project's background music: which file
// plays under the video, how loud it is, and whether the clips' own
// sound survives in the export.
//
// Like the filter look, the transition and the title, the audio
// choices are PROJECT-wide and live on the Project value, so editing
// them is an ordinary undoable edit. This file only DESCRIBES the
// choices; the command builder turns them into the music input and
// the mixing filters at export time.

// The whole background-audio setup of a project. Immutable, like
// every other model value here. No music file = no music at all.
class AudioSettings {
  // Path of the chosen music file (null = no music). The file itself
  // is never changed — the export only reads it.
  final String? musicPath;

  // Display name of the music file (usually its file name), shown in
  // the Audio panel so the user can see what they picked. Empty when
  // no music is chosen.
  final String musicName;

  // How loud the music plays in the export, 0.0 (silent) to 1.0
  // (full volume). Half volume by default, so the music sits UNDER
  // the video's own sound instead of drowning it.
  final double musicVolume;

  // True when the clips' own sound is muted in the export: the
  // finished video then carries only the music — or silence when no
  // music is chosen either.
  final bool originalMuted;

  // True when the music fades in over its first second instead of
  // starting at full volume. Only meaningful with a music file.
  final bool musicFadeIn;

  // True when the music fades out over its last second instead of
  // stopping abruptly. Only meaningful with a music file.
  final bool musicFadeOut;

  const AudioSettings({
    this.musicPath,
    this.musicName = '',
    this.musicVolume = 0.5,
    this.originalMuted = false,
    this.musicFadeIn = false,
    this.musicFadeOut = false,
  });

  // True when a music file is chosen.
  bool get hasMusic => musicPath != null;

  // This setup as a plain JSON map for the project auto-save. The
  // music path may be null (no music) — the map keeps the key with a
  // null value so the shape never changes.
  Map<String, dynamic> toJson() {
    return {
      'musicPath': musicPath,
      'musicName': musicName,
      'musicVolume': musicVolume,
      'originalMuted': originalMuted,
      'musicFadeIn': musicFadeIn,
      'musicFadeOut': musicFadeOut,
    };
  }

  // Rebuilds a setup from its toJson map. Throws on a missing or
  // wrongly-typed field (the project store treats that as an
  // unreadable save). The two fade keys are read leniently (absent
  // = no fade): saves written before fades existed must still load.
  factory AudioSettings.fromJson(Map<String, dynamic> json) {
    return AudioSettings(
      musicPath: json['musicPath'] as String?,
      musicName: json['musicName'] as String,
      musicVolume: (json['musicVolume'] as num).toDouble(),
      originalMuted: json['originalMuted'] as bool,
      musicFadeIn: json['musicFadeIn'] as bool? ?? false,
      musicFadeOut: json['musicFadeOut'] as bool? ?? false,
    );
  }

  // Returns a copy with the given fields changed. [clearMusic] is the
  // one way to REMOVE the music: a plain copyWith cannot express
  // "set musicPath back to null", so clearing is an explicit flag
  // that also empties the display name. Volume, mute and the fades
  // survive a clear — they are the user's levels, not the file's.
  AudioSettings copyWith({
    String? musicPath,
    String? musicName,
    double? musicVolume,
    bool? originalMuted,
    bool? musicFadeIn,
    bool? musicFadeOut,
    bool clearMusic = false,
  }) {
    return AudioSettings(
      musicPath: clearMusic ? null : (musicPath ?? this.musicPath),
      musicName: clearMusic ? '' : (musicName ?? this.musicName),
      musicVolume: musicVolume ?? this.musicVolume,
      originalMuted: originalMuted ?? this.originalMuted,
      musicFadeIn: musicFadeIn ?? this.musicFadeIn,
      musicFadeOut: musicFadeOut ?? this.musicFadeOut,
    );
  }
}
