// sfx_model_test.dart — tests for the placed-sound model
// and its state verbs (wave 70): the JSON round-trip (a
// project file keeps its sounds), the lenient load (a damaged
// entry never sinks a project), and EditorState.addSound /
// removeSound — each exactly ONE undo step, placements pinned
// into the project and kept in hearing order.

import 'dart:convert';

import 'package:editor/models/placed_sound.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PlacedSound', () {
    test('round-trips through JSON', () {
      // A placement as the library makes one.
      const sound = PlacedSound(
        id: 'sound-3',
        path: '/files/sfx/placed/placed_1_pop.wav',
        name: 'Pop',
        at: Duration(milliseconds: 12500),
        duration: Duration(milliseconds: 120),
      );
      // Out to JSON and back.
      final back = PlacedSound.fromJson(
        jsonDecode(jsonEncode(sound.toJson())) as Map<String, dynamic>,
      );
      expect(back, sound);
      // The end is start plus length.
      expect(sound.end, const Duration(milliseconds: 12620));
    });

    test('negative times clamp to zero on load', () {
      // A damaged entry with negative times.
      final back = PlacedSound.fromJson(const {
        'id': 'x',
        'path': '/p.wav',
        'name': 'X',
        'atUs': -5,
        'durationUs': -9,
      });
      expect(back.at, Duration.zero);
      expect(back.duration, Duration.zero);
    });
  });

  group('Project sounds', () {
    test('a project keeps its sounds through JSON', () {
      // A project with one placed sound.
      const project = Project(
        clips: [],
        sounds: [
          PlacedSound(
            id: 'sound-1',
            path: '/files/sfx/placed/a.wav',
            name: 'Whoosh',
            at: Duration(seconds: 2),
            duration: Duration(milliseconds: 700),
          ),
        ],
      );
      // Out to JSON and back.
      final back = Project.fromJson(
        jsonDecode(jsonEncode(project.toJson()))
            as Map<String, dynamic>,
      );
      expect(back.sounds, project.sounds);
    });

    test('an older save without sounds loads with none', () {
      // A complete project save from before wave 70: every
      // key a real save carries, minus 'sounds'.
      final saved = Project(clips: const []).toJson()
        ..remove('sounds');
      // It loads, with no sounds.
      final back = Project.fromJson(saved);
      expect(back.sounds, isEmpty);
    });

    test('a damaged sound entry is skipped, never fatal', () {
      // A complete save whose sounds list holds one good
      // entry, one broken map and one non-map.
      final saved = Project(clips: const []).toJson();
      saved['sounds'] = [
        {
          'id': 'ok',
          'path': '/a.wav',
          'name': 'Pop',
          'atUs': 1000000,
          'durationUs': 120000,
        },
        {'id': 'broken'},
        'not a map',
      ];
      final back = Project.fromJson(saved);
      // Only the good entry survives.
      expect(back.sounds.length, 1);
      expect(back.sounds.single.id, 'ok');
    });
  });

  group('EditorState sound verbs', () {
    // A state with one 30-second clip, so placements have a
    // project to land in.
    EditorState seeded() {
      // A fresh state with one clip on the timeline.
      final state = EditorState();
      state.addClips([
        state.makeClip(
          sourcePath: '/tmp/clip.mp4',
          fileName: 'clip.mp4',
          sourceDuration: const Duration(seconds: 30),
          sourceWidth: 1280,
          sourceHeight: 720,
          hasAudio: true,
        ),
      ]);
      return state;
    }

    test('addSound places at the playhead as ONE undo step', () {
      // The seeded state.
      final state = seeded();
      // Place a sound at 12 seconds.
      final placed = state.addSound(
        path: '/files/sfx/placed/pop.wav',
        name: 'Pop',
        at: const Duration(seconds: 12),
        duration: const Duration(milliseconds: 120),
      );
      // The placement stands, with a fresh id.
      expect(state.project.sounds, [placed]);
      expect(placed.at, const Duration(seconds: 12));
      expect(placed.id, startsWith('sound-'));
      // ONE undo takes the placement back out and leaves the
      // clip standing — proof the placement was exactly one
      // step (zero steps would have undone the clip's adding;
      // two would have left the sound in place).
      state.undo();
      expect(state.project.sounds, isEmpty);
      expect(state.project.clips.length, 1);
    });

    test('addSound pins the start into the project and keeps '
        'hearing order', () {
      // The seeded state.
      final state = seeded();
      // A late sound, then an earlier one, then one past the
      // project's end.
      state.addSound(
        path: '/a.wav',
        name: 'Late',
        at: const Duration(seconds: 20),
        duration: const Duration(seconds: 1),
      );
      state.addSound(
        path: '/b.wav',
        name: 'Early',
        at: const Duration(seconds: 5),
        duration: const Duration(seconds: 1),
      );
      final pinned = state.addSound(
        path: '/c.wav',
        name: 'Past end',
        at: const Duration(seconds: 45),
        duration: const Duration(seconds: 1),
      );
      // Hearing order: earliest first.
      expect(
        state.project.sounds.map((sound) => sound.name),
        ['Early', 'Late', 'Past end'],
      );
      // The past-end start was pinned to the project's end.
      expect(pinned.at, const Duration(seconds: 30));
    });

    test('removeSound removes as ONE undo step; an unknown '
        'id spends none', () {
      // The seeded state with one placement.
      final state = seeded();
      final placed = state.addSound(
        path: '/a.wav',
        name: 'Pop',
        at: const Duration(seconds: 3),
        duration: const Duration(milliseconds: 120),
      );
      // An unknown id changes nothing — and spends no step:
      // the undo that follows still reaches the PLACEMENT
      // (had the no-op pushed a step, this undo would have
      // restored the with-sound state instead).
      state.removeSound('sound-999');
      expect(state.project.sounds, [placed]);
      state.undo();
      expect(state.project.sounds, isEmpty);
      // Place again, then remove for real: one step, and one
      // undo restores the placement whole.
      final again = state.addSound(
        path: '/a.wav',
        name: 'Pop',
        at: const Duration(seconds: 3),
        duration: const Duration(milliseconds: 120),
      );
      state.removeSound(again.id);
      expect(state.project.sounds, isEmpty);
      state.undo();
      expect(state.project.sounds, [again]);
    });
  });
}
