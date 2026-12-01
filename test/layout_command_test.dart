// layout_command_test.dart — WAVE 67: the Layout bake's ONE
// ffmpeg command, built purely from the geometry: the facecam
// crop scaled to its region, the gameplay scaled and
// centre-cropped into its own, the blurred darkened
// background filling the canvas, the stack over it, and the
// source's audio copied unchanged.

import 'package:editor/engine/layout_command.dart';
import 'package:editor/engine/layout_geometry.dart';
import 'package:editor/models/facecam_box.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The builder under test (const: it holds no state).
  const builder = LayoutCommandBuilder();

  test('the 16:9 default-box command, argument for argument', () {
    // The headline geometry (pinned in the geometry tests).
    final geometry = computeLayoutGeometry(
      sourceWidth: 1280,
      sourceHeight: 720,
      box: FacecamBox.defaultBox,
    );
    final args = builder.build(
      sourcePath: '/media/stream.mp4',
      geometry: geometry,
      outputPath: '/files/layouts/layout_1.mp4',
    );
    expect(args, [
      '-i', '/media/stream.mp4',
      '-filter_complex',
      // The facecam: crop 384x216 at (38, 22), scaled to
      // 1080x608.
      '[0:v]crop=384:216:38:22,scale=1080:608,setsar=1[cam];'
      // The gameplay: the full frame at 1080 wide (608 tall),
      // cropped to the 608 that shows, from y=0.
      '[0:v]scale=1080:-2,crop=1080:608:0:0,setsar=1[game];'
      // The background: the frame filling 1080x1920, blurred
      // and darkened.
      '[0:v]scale=1080:1920:force_original_aspect_ratio=increase,'
      'crop=1080:1920,gblur=sigma=24,eq=brightness=-0.12,setsar=1[bg];'
      // The stack, cam over gameplay…
      '[cam][game]vstack=inputs=2[fg];'
      // …over the background, top-aligned.
      '[bg][fg]overlay=0:0,format=yuv420p[outv]',
      '-map', '[outv]',
      // The sound: the source's own, when it has any.
      '-map', '0:a?',
      '-c:v', 'libx264',
      '-preset', 'veryfast',
      '-crf', '18',
      // Copied, never re-encoded.
      '-c:a', 'copy',
      '-movflags', '+faststart',
      '/files/layouts/layout_1.mp4',
    ]);
  });

  test('a cropped gameplay carries its centre-crop offset', () {
    // The square source (pinned in the geometry tests): the
    // gameplay crops 20 px, starting at y=10.
    final geometry = computeLayoutGeometry(
      sourceWidth: 1000,
      sourceHeight: 1000,
      box: FacecamBox.defaultBox,
    );
    final args = builder.build(
      sourcePath: '/media/square.mp4',
      geometry: geometry,
      outputPath: '/files/layouts/layout_2.mp4',
    );
    // The graph is the one argument that changes shape.
    final filter = args[args.indexOf('-filter_complex') + 1];
    expect(filter, contains('crop=1080:1060:0:10'));
    expect(filter, contains('scale=1080:860'));
    // The output is always the tall frame's stack.
    expect(filter, contains('overlay=0:0'));
  });
}
