// ffmpeg_command_builder_test.dart — unit tests for the pure-Dart ffmpeg
// command builder. The headline case is the one sal's spec asks for:
// a 2-clip project exported at 9:16, 1080p.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final builder = FfmpegCommandBuilder();

  // The spec case: clip A uses 0–2s of its file, clip B uses 1–4s,
  // canvas 9:16, quality 1080p.
  Project twoClipProject() {
    return Project(
      canvas: CanvasPreset.portrait916,
      quality: ExportQuality.p1080,
      clips: const [
        Clip(
          id: 'a',
          sourcePath: '/videos/a.mp4',
          fileName: 'a.mp4',
          sourceDuration: Duration(seconds: 10),
          trimStart: Duration.zero,
          trimEnd: Duration(seconds: 2),
          sourceWidth: 1920,
          sourceHeight: 1080,
        ),
        Clip(
          id: 'b',
          sourcePath: '/videos/b.mp4',
          fileName: 'b.mp4',
          sourceDuration: Duration(seconds: 12),
          trimStart: Duration(seconds: 1),
          trimEnd: Duration(seconds: 4),
          sourceWidth: 1280,
          sourceHeight: 720,
          hasAudio: false,
        ),
      ],
    );
  }

  test('builds windowed inputs for each clip, in order', () {
    final args = builder.build(
      project: twoClipProject(),
      outputPath: '/out/final.mp4',
    );
    expect(args.first, '-y');
    // Clip A: -ss 0.000 -t 2.000 -i /videos/a.mp4
    expect(args.sublist(1, 7),
        ['-ss', '0.000', '-t', '2.000', '-i', '/videos/a.mp4']);
    // Clip B: -ss 1.000 -t 3.000 -i /videos/b.mp4
    expect(args.sublist(7, 13),
        ['-ss', '1.000', '-t', '3.000', '-i', '/videos/b.mp4']);
    expect(args.last, '/out/final.mp4');
  });

  test('filter graph scales to 1080x1920 and concats both clips', () {
    final args = builder.build(
      project: twoClipProject(),
      outputPath: '/out/final.mp4',
    );
    final filterIndex = args.indexOf('-filter_complex');
    expect(filterIndex, greaterThan(0));
    final filter = args[filterIndex + 1];
    // Both clips scaled/padded into the 9:16 1080p canvas.
    expect(filter, contains('scale=1080:1920'));
    expect(filter, contains('pad=1080:1920'));
    // Clip A has audio (normalised); clip B has none (generated silence
    // of exactly its used length, 3 seconds).
    expect(filter, contains('[0:a]aresample=48000'));
    expect(filter, contains('anullsrc=channel_layout=stereo'));
    expect(filter, contains('atrim=0:3.000'));
    // Joined in order and mapped out.
    expect(filter, contains('[v0][a0][v1][a1]concat=n=2:v=1:a=1'));
    expect(args, containsAllInOrder(['-map', '[vout]', '-map', '[aout]']));
  });

  test('1080p uses CRF 18 and H.264/AAC MP4 settings', () {
    final args = builder.build(
      project: twoClipProject(),
      outputPath: '/out/final.mp4',
    );
    expect(args, containsAllInOrder(['-c:v', 'libx264']));
    expect(args, containsAllInOrder(['-crf', '18']));
    expect(args, containsAllInOrder(['-c:a', 'aac']));
    expect(args, contains('+faststart'));
  });

  test('empty project is rejected with a clear error', () {
    expect(
      () => builder.build(project: Project.empty(), outputPath: '/x.mp4'),
      throwsArgumentError,
    );
  });
}
