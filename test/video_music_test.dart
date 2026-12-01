// video_music_test.dart — WAVE 54: "Use a video's sound as
// music". The model fact (AudioSettings.musicFromVideo), its
// JSON leniency, the state door (setMusic's fromVideo), the
// builder dealing (a video in the music slot changes NO
// argument — the graph reads the input's audio stream only),
// and the Audio panel flows through the picker + probe seams:
// pick → probe → store, a soundless video refused in plain
// words, an unreadable one refused with the real reason, a
// cancelled pick storing nothing, and the one-tap swap
// between the two kinds of source.
//
// The engine proof on real files (the beep lands, loops, and
// the picture stays the project's own) lives in
// video_music_smoke_test.dart.

import 'dart:convert';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  group('model: the musicFromVideo fact', () {
    test('defaults to false (an ordinary audio file)', () {
      expect(const AudioSettings().musicFromVideo, isFalse);
    });

    test('round-trips through JSON', () {
      const audio = AudioSettings(
        musicPath: '/media/song-video.mp4',
        musicName: 'song-video.mp4',
        musicFromVideo: true,
        musicVolume: 0.7,
      );
      final json =
          jsonDecode(jsonEncode(audio.toJson())) as Map<String, dynamic>;
      // The fact is written under its own key.
      expect(json['musicFromVideo'], isTrue);
      final back = AudioSettings.fromJson(json);
      expect(back.musicFromVideo, isTrue);
      expect(back.musicPath, '/media/song-video.mp4');
      expect(back.musicName, 'song-video.mp4');
      expect(back.musicVolume, 0.7);
    });

    test('a legacy save (no musicFromVideo key) loads as an audio file',
        () {
      // A save written before wave 54: the key is absent, the
      // way the fades' keys were absent before theirs.
      final legacy = {
        'musicPath': '/music/song.mp3',
        'musicName': 'song.mp3',
        'musicVolume': 0.5,
        'originalMuted': false,
        'musicFadeIn': false,
        'musicFadeOut': false,
      };
      final audio = AudioSettings.fromJson(legacy);
      expect(audio.hasMusic, isTrue);
      expect(audio.musicFromVideo, isFalse);
    });

    test('clearMusic forgets the file was a video', () {
      const audio = AudioSettings(
        musicPath: '/media/song-video.mp4',
        musicName: 'song-video.mp4',
        musicFromVideo: true,
      );
      final cleared = audio.copyWith(clearMusic: true);
      expect(cleared.musicPath, isNull);
      expect(cleared.musicName, '');
      expect(cleared.musicFromVideo, isFalse);
    });

    test('copyWith can set and unset the fact on its own', () {
      const audio = AudioSettings(
        musicPath: '/media/song-video.mp4',
        musicName: 'song-video.mp4',
      );
      expect(audio.copyWith(musicFromVideo: true).musicFromVideo, isTrue);
      expect(
        audio
            .copyWith(musicFromVideo: true)
            .copyWith(musicFromVideo: false)
            .musicFromVideo,
        isFalse,
      );
    });
  });

  group('state: setMusic carries the fact', () {
    test('an audio pick stores fromVideo false', () {
      final state = EditorState();
      state.setMusic('/music/song.mp3', 'song.mp3');
      expect(state.project.audio.musicPath, '/music/song.mp3');
      expect(state.project.audio.musicFromVideo, isFalse);
    });

    test('a video pick stores fromVideo true, and replacing it with '
        'an audio file flips the fact back', () {
      final state = EditorState();
      state.setMusic('/media/song-video.mp4', 'song-video.mp4',
          fromVideo: true);
      expect(state.project.audio.musicFromVideo, isTrue);
      // The vice-versa replacement: an ordinary audio pick
      // afterwards (what _pickMusic does) replaces path AND kind.
      state.setMusic('/music/song.mp3', 'song.mp3');
      expect(state.project.audio.musicPath, '/music/song.mp3');
      expect(state.project.audio.musicFromVideo, isFalse);
      // And one Undo returns to the video pick — each pick is a
      // single undo step, kind included.
      state.undo();
      expect(state.project.audio.musicPath, '/media/song-video.mp4');
      expect(state.project.audio.musicFromVideo, isTrue);
    });

    test('clearMusic clears the fact with the file', () {
      final state = EditorState();
      state.setMusic('/media/song-video.mp4', 'song-video.mp4',
          fromVideo: true);
      state.clearMusic();
      expect(state.project.audio.hasMusic, isFalse);
      expect(state.project.audio.musicFromVideo, isFalse);
    });
  });

  group('builder: a video in the music slot changes no argument', () {
    // A one-clip project whose music is [path], as an audio
    // file or as a video — the ONLY difference between the two
    // projects is the stored fact.
    Project project({required bool fromVideo}) => Project(
          clips: const [
            Clip(
              id: 'a',
              sourcePath: '/media/clip.mp4',
              fileName: 'clip.mp4',
              sourceDuration: Duration(seconds: 10),
              trimStart: Duration.zero,
              trimEnd: Duration(seconds: 10),
              sourceWidth: 320,
              sourceHeight: 180,
            ),
          ],
          audio: AudioSettings(
            musicPath: '/media/song-video.mp4',
            musicName: 'song-video.mp4',
            musicFromVideo: fromVideo,
          ),
        );

    test('the argument lists are identical, flag on or off', () {
      final asVideo = FfmpegCommandBuilder().build(
        project: project(fromVideo: true),
        outputPath: '/out.mp4',
      );
      final asAudio = FfmpegCommandBuilder().build(
        project: project(fromVideo: false),
        outputPath: '/out.mp4',
      );
      expect(asVideo, asAudio);
    });

    test('the music input is the looped file, read by its audio stream',
        () {
      final args = FfmpegCommandBuilder().build(
        project: project(fromVideo: true),
        outputPath: '/out.mp4',
      );
      // The input: -stream_loop -1 -i <path>, in that order —
      // the same shape an audio file has always had.
      final loopAt = args.indexOf('-stream_loop');
      expect(loopAt, greaterThanOrEqualTo(0));
      expect(
        args.sublist(loopAt, loopAt + 4),
        ['-stream_loop', '-1', '-i', '/media/song-video.mp4'],
      );
      // The graph reads input 1 (the one clip is input 0)
      // through its AUDIO stream only, trimmed to the video.
      final graph = args[args.indexOf('-filter_complex') + 1];
      expect(graph, contains('[1:a]atrim=0:10'));
      // Nothing anywhere maps the music input's video stream:
      // the only -map pair is the graph's own two outputs.
      final mapArgs = [
        for (var i = 0; i < args.length; i++)
          if (args[i] == '-map') args[i + 1],
      ];
      expect(mapArgs, ['[vout]', '[aout]']);
    });
  });

  group('panel: the video pick flows', () {
    // A one-clip state, the widget tests' seeded shape.
    EditorState seededState() {
      final state = EditorState();
      state.addClips([
        state.makeClip(
          sourcePath: '/tmp/test_clip.mp4',
          fileName: 'test_clip.mp4',
          sourceDuration: const Duration(seconds: 10),
          sourceWidth: 1280,
          sourceHeight: 720,
        ),
      ]);
      return state;
    }

    // The Scrollable inside the video tool line.
    Finder toolLineScrollable() => find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.byType(Scrollable),
        );

    // One tool's label inside the video tool line.
    Finder toolLabel(String label) => find.descendant(
          of: find.byKey(const ValueKey<String>('tool-line')),
          matching: find.text(label),
        );

    // Pumps a fixed stretch of frames (the seeded editor's
    // preview spinner never settles — the feature shots'
    // shape).
    Future<void> pumpFrames(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    // Opens the Audio tool from the tool line.
    Future<void> openAudio(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        toolLabel('Audio'),
        120,
        scrollable: toolLineScrollable(),
      );
      await tester.ensureVisible(toolLabel('Audio'));
      await tester.pump();
      await tester.tap(toolLabel('Audio'));
      await pumpFrames(tester);
    }

    // Pumps the editor with the wave-54 seams: [probe] answers
    // the facts, [pick] is what the video picker hands back
    // (null = the user cancelled).
    Future<void> pumpEditor(
      WidgetTester tester,
      EditorState state, {
      required FakeMediaProbe probe,
      required MusicVideoPick? pick,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            state: state,
            thumbnailService: FakeThumbnailService(),
            mediaProbe: probe,
            musicVideoPicker: () async => pick,
          ),
        ),
      );
      await tester.pump();
    }

    // Lets a shown SnackBar finish and leave, so no timer is
    // left pending when the test ends.
    Future<void> drainSnackBar(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await pumpFrames(tester);
    }

    testWidgets('both pick buttons stand while no music is chosen',
        (tester) async {
      final state = seededState();
      await pumpEditor(
        tester,
        state,
        probe: FakeMediaProbe(),
        pick: null,
      );
      await openAudio(tester);
      expect(find.text('Add music'), findsOneWidget);
      expect(find.text('Use sound from a video'), findsOneWidget);
    });

    testWidgets('picking a video with sound stores it as the music, '
        'worded "Sound from:"', (tester) async {
      final state = seededState();
      final probe = FakeMediaProbe();
      await pumpEditor(
        tester,
        state,
        probe: probe,
        pick: (path: '/media/song-video.mp4', name: 'song-video.mp4'),
      );
      await openAudio(tester);
      await tester.tap(find.text('Use sound from a video'));
      await pumpFrames(tester);

      // The pick was probed before anything was stored.
      expect(probe.asks, ['/media/song-video.mp4']);
      // The video IS the music now, kind and all.
      final audio = state.project.audio;
      expect(audio.musicPath, '/media/song-video.mp4');
      expect(audio.musicName, 'song-video.mp4');
      expect(audio.musicFromVideo, isTrue);
      // The row words it as a sound source, and the swap to the
      // other kind is offered under it.
      expect(find.text('Sound from: song-video.mp4'), findsOneWidget);
      expect(find.text('Use a music file instead'), findsOneWidget);
      expect(find.text('Add music'), findsNothing);
    });

    testWidgets('a video with no sound is refused in plain words and '
        'nothing is stored', (tester) async {
      final state = seededState();
      // A prober whose every answer is a silent video.
      final probe = FakeMediaProbe(
        fallback: const MediaInfo(
          duration: Duration(seconds: 6),
          width: 1280,
          height: 720,
          hasAudio: false,
        ),
      );
      await pumpEditor(
        tester,
        state,
        probe: probe,
        pick: (path: '/media/silent.mp4', name: 'silent.mp4'),
      );
      await openAudio(tester);
      await tester.tap(find.text('Use sound from a video'));
      await pumpFrames(tester);

      expect(probe.asks, ['/media/silent.mp4']);
      expect(find.text('That video has no sound to use.'), findsOneWidget);
      // Nothing was stored: no music, and both picks still stand.
      expect(state.project.audio.hasMusic, isFalse);
      expect(find.text('Add music'), findsOneWidget);
      expect(find.text('Use sound from a video'), findsOneWidget);
      await drainSnackBar(tester);
    });

    testWidgets('an unreadable video is refused with the real reason',
        (tester) async {
      final state = seededState();
      final probe = FakeMediaProbe(
        failures: {
          '/media/broken.mp4':
              Exception('ffprobe could not read the file'),
        },
      );
      await pumpEditor(
        tester,
        state,
        probe: probe,
        pick: (path: '/media/broken.mp4', name: 'broken.mp4'),
      );
      await openAudio(tester);
      await tester.tap(find.text('Use sound from a video'));
      await pumpFrames(tester);

      // The refusal carries the prober's own words, not a
      // generic "failed" (LESSONS rule 3).
      expect(
        find.textContaining('Could not use broken.mp4 as music:'),
        findsOneWidget,
      );
      expect(
        find.textContaining('ffprobe could not read the file'),
        findsOneWidget,
      );
      expect(state.project.audio.hasMusic, isFalse);
      await drainSnackBar(tester);
    });

    testWidgets('a cancelled pick stores nothing and never probes',
        (tester) async {
      final state = seededState();
      final probe = FakeMediaProbe();
      await pumpEditor(tester, state, probe: probe, pick: null);
      await openAudio(tester);
      await tester.tap(find.text('Use sound from a video'));
      await pumpFrames(tester);
      expect(probe.asks, isEmpty);
      expect(state.project.audio.hasMusic, isFalse);
    });

    testWidgets('the swap button replaces audio music with a video\'s '
        'sound in one tap', (tester) async {
      final state = seededState();
      // Music already chosen the ordinary way (what _pickMusic
      // stores), before the panel opens.
      state.setMusic('/music/song.mp3', 'song.mp3');
      final probe = FakeMediaProbe();
      await pumpEditor(
        tester,
        state,
        probe: probe,
        pick: (path: '/media/song-video.mp4', name: 'song-video.mp4'),
      );
      await openAudio(tester);
      expect(find.text('song.mp3'), findsOneWidget);
      expect(
        find.text('Use sound from a video instead'),
        findsOneWidget,
      );
      await tester.tap(find.text('Use sound from a video instead'));
      await pumpFrames(tester);

      // One tap replaced the file AND the kind.
      final audio = state.project.audio;
      expect(audio.musicPath, '/media/song-video.mp4');
      expect(audio.musicFromVideo, isTrue);
      expect(find.text('Sound from: song-video.mp4'), findsOneWidget);
      expect(find.text('Use a music file instead'), findsOneWidget);
    });
  });
}
