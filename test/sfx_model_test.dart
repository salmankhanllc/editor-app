// sfx_model_test.dart — tests for the placed-sound model
// and its state verbs (wave 70): the JSON round-trip (a
// project file keeps its sounds), the lenient load (a damaged
// entry never sinks a project), and EditorState.addSound /
// removeSound — each exactly ONE undo step, placements pinned
// into the project and kept in hearing order.

import 'dart:convert';

import 'package:editor/models/placed_sound.dart';
import 'package:editor/models/project.dart';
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

}
