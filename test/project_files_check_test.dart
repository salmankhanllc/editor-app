// project_files_check_test.dart — the open-time missing-files
// check (wave 44), unit side: which files a project references
// (and the friendly labels it names them by), in the check's
// stable order, and which of them the existence seam finds
// gone. The check is pure — a project value in, a list out —
// so these tests build projects from model values directly
// and answer existence from a set of surviving paths.

import 'dart:io';

import 'package:editor/engine/project_files_check.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/logo_settings.dart';
import 'package:editor/models/overlay_settings.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

// One clip value pointing at [path] (the probe facts are
// filler — the check only reads the path).
Clip clipAt(String path, {bool ignored = false}) {
  return Clip(
    id: 'clip-$path',
    sourcePath: path,
    fileName: path.split('/').last,
    sourceDuration: const Duration(seconds: 10),
    trimStart: Duration.zero,
    trimEnd: const Duration(seconds: 10),
    ignored: ignored,
  );
}

// A project carrying every kind of reference at once: two
// clips, music, a video overlay, a LUT, a photo sticker, and
// the logo placement switched on.
Project fullProject() {
  return Project(
    clips: [clipAt('/media/one.mp4'), clipAt('/media/two.mp4')],
    audio: const AudioSettings(
      musicPath: '/media/song.mp3',
      musicName: 'song.mp3',
    ),
    overlay: const OverlaySettings(
      enabled: true,
      sourcePath: '/media/overlay.mp4',
    ),
    filter: const FilterSettings(
      lutPath: '/media/look.cube',
      lutName: 'look.cube',
    ),
    sticker: const StickerSettings(imagePath: '/media/sticker.png'),
    logo: const LogoSettings(enabled: true),
  );
}

// The labels of a reference list, in order — the notice's own
// words, so most assertions read at that level.
List<String> labels(List<ProjectFileRef> refs) =>
    [for (final ref in refs) ref.label];

// An existence seam that finds every path present except the
// ones in [gone].
bool Function(String) existsExcept(Set<String> gone) =>
    (path) => !gone.contains(path);

void main() {
  group('projectFileRefs', () {
    test('an empty project references nothing', () {
      expect(projectFileRefs(Project.empty()), isEmpty);
      expect(
        projectFileRefs(Project.empty(), brandLogoPath: '/media/logo.png'),
        isEmpty,
      );
    });

    test('clips are listed first, in timeline order, numbered from 1',
        () {
      // Three clips, the middle one ignored: an ignored clip
      // still sits on the timeline, so it is still a reference.
      final project = Project(clips: [
        clipAt('/media/a.mp4'),
        clipAt('/media/b.mp4', ignored: true),
        clipAt('/media/c.mp4'),
      ]);
      final refs = projectFileRefs(project);
      expect(labels(refs), ['Clip 1', 'Clip 2', 'Clip 3']);
      expect(
        [for (final ref in refs) ref.path],
        ['/media/a.mp4', '/media/b.mp4', '/media/c.mp4'],
      );
    });

    test('music is a reference only while a file is chosen', () {
      // No music chosen: nothing.
      expect(projectFileRefs(Project.empty()), isEmpty);
      // A music file chosen: the Music reference, at its path.
      final project = Project(
        clips: const [],
        audio: const AudioSettings(
          musicPath: '/media/song.mp3',
          musicName: 'song.mp3',
        ),
      );
      expect(projectFileRefs(project), [
        const ProjectFileRef(label: 'Music', path: '/media/song.mp3'),
      ]);
    });

    test('the overlay is named for what it is — video or photo', () {
      // A video overlay.
      final video = Project(
        clips: const [],
        overlay: const OverlaySettings(
          enabled: true,
          sourcePath: '/media/face.mp4',
        ),
      );
      expect(labels(projectFileRefs(video)), ['Overlay video']);
      // A photo overlay.
      final photo = Project(
        clips: const [],
        overlay: const OverlaySettings(
          enabled: true,
          sourcePath: '/media/still.png',
          isImage: true,
        ),
      );
      expect(labels(projectFileRefs(photo)), ['Overlay photo']);
      // No file picked yet: no reference, switched on or not.
      final unpicked = Project(
        clips: const [],
        overlay: const OverlaySettings(enabled: true),
      );
      expect(projectFileRefs(unpicked), isEmpty);
    });

    test('a loaded LUT is the Colour LUT reference; a preset is not',
        () {
      // A LUT loaded on the look.
      final withLut = Project(
        clips: const [],
        filter: const FilterSettings(
          lutPath: '/media/look.cube',
          lutName: 'look.cube',
        ),
      );
      expect(projectFileRefs(withLut), [
        const ProjectFileRef(label: 'Colour LUT', path: '/media/look.cube'),
      ]);
      // A plain preset grade reads no file.
      final presetOnly = Project(
        clips: const [],
        filter: const FilterSettings(preset: VideoFilterPreset.warm),
      );
      expect(projectFileRefs(presetOnly), isEmpty);
    });

    test('only a photo sticker is a reference — emoji and badges '
        'are drawn, not read', () {
      // A photo sticker.
      final photo = Project(
        clips: const [],
        sticker: const StickerSettings(imagePath: '/media/star.png'),
      );
      expect(projectFileRefs(photo), [
        const ProjectFileRef(label: 'Sticker photo', path: '/media/star.png'),
      ]);
      // An emoji sticker: no file behind it.
      final emoji = Project(
        clips: const [],
        sticker: const StickerSettings(emoji: '🔥'),
      );
      expect(projectFileRefs(emoji), isEmpty);
    });

    test('the brand logo is a reference only while this project '
        'shows it and the kit holds a file', () {
      // Placement on + a kit path handed in: the reference.
      final on = Project(
        clips: const [],
        logo: const LogoSettings(enabled: true),
      );
      expect(
        projectFileRefs(on, brandLogoPath: '/media/logo.png'),
        [const ProjectFileRef(label: 'Brand logo', path: '/media/logo.png')],
      );
      // Placement off: the project does not use the kit's file,
      // whatever the kit holds.
      final off = Project(clips: const []);
      expect(projectFileRefs(off, brandLogoPath: '/media/logo.png'),
          isEmpty);
      // Placement on but the kit holds no logo: nothing to check.
      expect(projectFileRefs(on), isEmpty);
      expect(projectFileRefs(on, brandLogoPath: ''), isEmpty);
    });

    test('the full order: clips, music, overlay, LUT, sticker, logo',
        () {
      final refs = projectFileRefs(
        fullProject(),
        brandLogoPath: '/media/logo.png',
      );
      expect(labels(refs), [
        'Clip 1',
        'Clip 2',
        'Music',
        'Overlay video',
        'Colour LUT',
        'Sticker photo',
        'Brand logo',
      ]);
    });
  });

  group('missingProjectFiles', () {
    test('everything present: nothing is missing', () {
      expect(
        missingProjectFiles(
          fullProject(),
          brandLogoPath: '/media/logo.png',
          fileExists: existsExcept(const {}),
        ),
        isEmpty,
      );
    });

    test('gone files are named, in the reference order', () {
      // The second clip, the music and the sticker photo are
      // gone; the rest survive.
      final missing = missingProjectFiles(
        fullProject(),
        brandLogoPath: '/media/logo.png',
        fileExists: existsExcept(
          {'/media/two.mp4', '/media/song.mp3', '/media/sticker.png'},
        ),
      );
      expect(labels(missing), ['Clip 2', 'Music', 'Sticker photo']);
      expect(
        [for (final ref in missing) ref.path],
        ['/media/two.mp4', '/media/song.mp3', '/media/sticker.png'],
      );
    });

    test('every reference kind can be found missing', () {
      // Nothing survives: the whole reference list comes back.
      final missing = missingProjectFiles(
        fullProject(),
        brandLogoPath: '/media/logo.png',
        fileExists: existsExcept({
          '/media/one.mp4',
          '/media/two.mp4',
          '/media/song.mp3',
          '/media/overlay.mp4',
          '/media/look.cube',
          '/media/sticker.png',
          '/media/logo.png',
        }),
      );
      expect(labels(missing), [
        'Clip 1',
        'Clip 2',
        'Music',
        'Overlay video',
        'Colour LUT',
        'Sticker photo',
        'Brand logo',
      ]);
    });

    test('the seam is asked about each referenced path exactly once',
        () {
      // The paths the seam was asked about, in order.
      final asked = <String>[];
      missingProjectFiles(
        fullProject(),
        brandLogoPath: '/media/logo.png',
        fileExists: (path) {
          asked.add(path);
          return true;
        },
      );
      expect(asked, [
        '/media/one.mp4',
        '/media/two.mp4',
        '/media/song.mp3',
        '/media/overlay.mp4',
        '/media/look.cube',
        '/media/sticker.png',
        '/media/logo.png',
      ]);
    });
  });

  group('diskFileExists (the real seam)', () {
    test('a file that was written is found; a made-up path is not',
        () async {
      // A real file in a scratch folder.
      final dir = await Directory.systemTemp.createTemp('files_check_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/present.mp4')..writeAsBytesSync([]);
      expect(diskFileExists(file.path), isTrue);
      expect(diskFileExists('${dir.path}/gone.mp4'), isFalse);
    });
  });
}
