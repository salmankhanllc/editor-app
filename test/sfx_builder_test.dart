// sfx_builder_test.dart — unit tests for the export
// builder's placed-sound mixing (wave 70): a project without
// sounds builds exactly as before (no sound inputs, no sound
// statements — the byte-identical promise), and a project
// with sounds gains one input per sound AFTER every other
// input, an adelay placement per sound, and one final mix
// over the finished track. A sound placed at or past the
// project's end is dropped without a trace.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/placed_sound.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The builder under test.
  final builder = FfmpegCommandBuilder();

  // One 4-second clip with sound.
  Clip clipA() => const Clip(
        id: 'a',
        sourcePath: '/videos/a.mp4',
        fileName: 'a.mp4',
        sourceDuration: Duration(seconds: 10),
        trimStart: Duration.zero,
        trimEnd: Duration(seconds: 4),
        sourceWidth: 1280,
        sourceHeight: 720,
      );

  // The project over that clip, varied per test.
  Project project({
    List<PlacedSound> sounds = const [],
    AudioSettings audio = const AudioSettings(),
  }) =>
      Project(
        clips: [clipA()],
        sounds: sounds,
        audio: audio,
      );

  // A placed sound at [at].
  PlacedSound sound(String id, Duration at) => PlacedSound(
        id: id,
        path: '/files/sfx/placed/$id.wav',
        name: id,
        at: at,
        duration: const Duration(milliseconds: 500),
      );

  // The one -filter_complex graph out of a build.
  String graphOf(List<String> args) =>
      args[args.indexOf('-filter_complex') + 1];

  test('a project without sounds gains no sound trace', () {
    // The plain project.
    final args = builder.build(
      project: project(),
      outputPath: '/out.mp4',
    );
    // No sound statements, no delays, one input (the clip).
    final graph = graphOf(args);
    expect(graph, isNot(contains('asfx')));
    expect(graph, isNot(contains('adelay')));
    expect(args.where((arg) => arg == '-i').length, 1);
  });

  test('one sound: input last, delayed to its moment, mixed '
      'over the track', () {
    // A Pop at 1.2 seconds.
    final args = builder.build(
      project: project(sounds: [sound('sound-1', const Duration(milliseconds: 1200))]),
      outputPath: '/out.mp4',
    );
    // Two inputs now: the clip, then the sound LAST.
    final inputPaths = [
      for (var i = 0; i < args.length; i++)
        if (args[i] == '-i') args[i + 1],
    ];
    expect(inputPaths, ['/videos/a.mp4', '/files/sfx/placed/sound-1.wav']);
    // The placement statement: input 1's audio, resampled,
    // delayed 1200 ms, trimmed to the project's 4 seconds.
    final graph = graphOf(args);
    expect(
      graph,
      contains('[1:a]aresample=48000,adelay=1200:all=1,'
          'atrim=0:4.000[asfx0]'),
    );
    // The final mix: the finished track plus the one sound,
    // un-normalised, ending at [aout].
    expect(
      graph,
      contains('[amain][asfx0]amix=inputs=2:duration=first:'
          'dropout_transition=0:normalize=0[aout]'),
    );
  });

  test('two sounds mix as three inputs in placement order', () {
    // Sounds at 0.5s and 2s.
    final args = builder.build(
      project: project(sounds: [
        sound('sound-1', const Duration(milliseconds: 500)),
        sound('sound-2', const Duration(seconds: 2)),
      ]),
      outputPath: '/out.mp4',
    );
    // Both placements and a three-way final mix.
    final graph = graphOf(args);
    expect(graph, contains('adelay=500:all=1'));
    expect(graph, contains('adelay=2000:all=1'));
    expect(
      graph,
      contains('[amain][asfx0][asfx1]amix=inputs=3'),
    );
  });

  test('with music, the music mix feeds the sound mix', () {
    // Music under the clip, plus one sound.
    final args = builder.build(
      project: project(
        audio: const AudioSettings(musicPath: '/music/song.mp3'),
        sounds: [sound('sound-1', const Duration(seconds: 1))],
      ),
      outputPath: '/out.mp4',
    );
    // The music mix ends at [amain] (not [aout]) and the
    // sound mix takes it from there.
    final graph = graphOf(args);
    expect(graph, contains('[amain]'));
    expect(
      graph,
      contains('[amain][asfx0]amix=inputs=2:duration=first:'
          'dropout_transition=0:normalize=0[aout]'),
    );
    // Inputs: clip, music, sound — the sound still last.
    final inputPaths = [
      for (var i = 0; i < args.length; i++)
        if (args[i] == '-i') args[i + 1],
    ];
    expect(inputPaths.last, '/files/sfx/placed/sound-1.wav');
  });

  test('a muted-only project still hears its sounds', () {
    // The clips' own sound muted, plus one sound.
    final args = builder.build(
      project: project(
        audio: const AudioSettings(originalMuted: true),
        sounds: [sound('sound-1', const Duration(seconds: 1))],
      ),
      outputPath: '/out.mp4',
    );
    // The muted track is still built (silenced, not dropped)
    // and the sound mixes over it.
    final graph = graphOf(args);
    expect(graph, contains('volume=0[amain]'));
    expect(graph, contains('[amain][asfx0]amix=inputs=2'));
  });

  test('a sound at the project\'s end is dropped entirely', () {
    // A sound placed exactly at the end (4s): nothing of it
    // may reach the command.
    final args = builder.build(
      project: project(sounds: [sound('sound-1', const Duration(seconds: 4))]),
      outputPath: '/out.mp4',
    );
    // No sound input, no sound statements.
    expect(args, isNot(contains('/files/sfx/placed/sound-1.wav')));
    expect(graphOf(args), isNot(contains('asfx')));
  });
}
