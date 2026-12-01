// placed_sound.dart — ONE sound effect placed on a project's
// timeline (wave 70): a short audio file (a built-in effect the
// app synthesised itself, or one of the user's own sounds) that
// the export mixes in at one moment, on top of the clips' sound
// and the background music.
//
// A placed sound is described, never stored as audio data: the
// file path, the name the user knows it by, where it starts on
// the project timeline (export time — the same clock the
// markers and Project.totalDuration read) and how long the file
// is. The export's audio finishing (the command builder) delays
// each placed sound to its moment and mixes it in; a sound
// placed past the video's end simply never sounds, exactly like
// a caption line outside the video (the builder drops it).
//
// Immutable, like every other model value here, so the undo
// history can keep old copies safely. Adding or removing one is
// an ordinary undoable edit (EditorState.addSound /
// removeSound — one undo step each).

// One sound effect placed on the timeline.
class PlacedSound {
  // Unique id so the UI and the state can find this placement
  // even after reordering (EditorState generates it).
  final String id;

  // Full path of the sound file on the device. For a sound the
  // user added from the library this is the placement's OWN
  // copy inside the app's files folder (see
  // engine/sfx_service.dart's copyForProject): the library can
  // change or be cleared without ever touching a project.
  final String path;

  // The name shown in the Audio panel's placed list — the
  // library entry's display name ("Whoosh", or the user's own
  // file name for a My Sounds pick).
  final String name;

  // Where the sound starts on the project timeline, in export
  // time: zero is the finished video's first frame.
  final Duration at;

  // How long the sound file is. The export trims a sound that
  // would run past the video's end; the value is kept so the
  // panel (and any future trimming) can speak honestly about
  // the sound's span.
  final Duration duration;

  const PlacedSound({
    required this.id,
    required this.path,
    required this.name,
    required this.at,
    required this.duration,
  });

  // The moment the sound ends on the timeline.
  Duration get end => at + duration;

  // Returns a copy with the given fields changed.
  PlacedSound copyWith({
    String? id,
    String? path,
    String? name,
    Duration? at,
    Duration? duration,
  }) {
    return PlacedSound(
      id: id ?? this.id,
      path: path ?? this.path,
      name: name ?? this.name,
      at: at ?? this.at,
      duration: duration ?? this.duration,
    );
  }

  // This placement as a plain JSON map for the project
  // auto-save: durations as whole microseconds, exact like the
  // clips' maps.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'path': path,
      'name': name,
      'atUs': at.inMicroseconds,
      'durationUs': duration.inMicroseconds,
    };
  }

  // Rebuilds a placement from its toJson map. Throws when a
  // field is missing or of the wrong type — the project store
  // treats that as an unreadable save (the clips' rule). A
  // negative start or length is pinned to zero rather than
  // thrown: a damaged value should not lose the whole project
  // over one sound's position.
  factory PlacedSound.fromJson(Map<String, dynamic> json) {
    return PlacedSound(
      id: json['id'] as String,
      path: json['path'] as String,
      name: json['name'] as String,
      at: Duration(
        microseconds:
            (json['atUs'] as num).toInt().clamp(0, 1 << 62).toInt(),
      ),
      duration: Duration(
        microseconds:
            (json['durationUs'] as num).toInt().clamp(0, 1 << 62).toInt(),
      ),
    );
  }

  // Two placements are the same placement when every fact
  // matches (keeps test comparisons and list handling honest).
  @override
  bool operator ==(Object other) =>
      other is PlacedSound &&
      other.id == id &&
      other.path == path &&
      other.name == name &&
      other.at == at &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(id, path, name, at, duration);
}
