// layout_smoke_test.dart — WAVE 67: END-TO-END Layout bake
// test with the real ffmpeg: a real 16:9 clip runs through
// AppClipLayoutService (the exact code the Trim panel's
// Layout uses — geometry, command builder,
// ProcessFfmpegRunner, ffprobe facts) and the output is
// probed and pixel-checked: the baked file is 1080x1920,
// its sound is the source's own, the top region is the
// facecam crop (a red box drawn exactly where the default
// box crops), the gameplay sits below it, and the canvas
// under the stack is the blurred background, not black.
//
// Requires ffmpeg + ffprobe on the machine (present on this
// VM at /usr/bin). Skips itself on machines without them.

import 'dart:io';

import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/layout_service.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/models/facecam_box.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ffmpeg = '/usr/bin/ffmpeg';
  const ffprobe = '/usr/bin/ffprobe';

  // True when this machine has the tools the test needs.
  bool toolsPresent() =>
      File(ffmpeg).existsSync() && File(ffprobe).existsSync();

  // Generates the test clip in [dir]: 1280x720, two seconds,
  // dark blue, with a RED box drawn exactly over the default
  // facecam crop (x 38, y 22, 384x216 — the geometry tests'
  // numbers), plus a sine tone for sound. Returns its path.
  Future<String> makeClip(Directory dir) async {
    // The clip's path.
    final path = '${dir.path}/stream.mp4';
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f', 'lavfi', '-i',
      'color=c=0x102040:s=1280x720:duration=2:rate=30',
      '-f', 'lavfi', '-i', 'sine=frequency=440:duration=2',
      '-vf', 'drawbox=x=38:y=22:w=384:h=216:color=0xFF0000:t=fill',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-shortest',
      path,
    ]);
    expect(gen.exitCode, 0,
        reason: 'clip generation failed: ${gen.stderr}');
    return path;
  }

  // One pixel of [video]'s first frame at (x, y), as
  // (r, g, b): the frame decoded to raw RGB.
  Future<(int, int, int)> pixelAt(
    Directory dir,
    String video,
    int x,
    int y,
    int width,
    int height,
  ) async {
    // The frame, decoded to raw RGB bytes.
    final rawPath = '${dir.path}/frame_${x}_$y.raw';
    final run = await Process.run(ffmpeg, [
      '-y', '-v', 'error',
      '-i', video,
      '-frames:v', '1',
      '-f', 'rawvideo', '-pix_fmt', 'rgb24',
      rawPath,
    ]);
    expect(run.exitCode, 0, reason: 'frame decode failed');
    final bytes = await File(rawPath).readAsBytes();
    // The pixel's offset in the raw frame.
    final at = (y * width + x) * 3;
    return (bytes[at], bytes[at + 1], bytes[at + 2]);
  }

  test('the real bake: tall file, copied sound, cam on top',
      () async {
    // No tools, no test (see the file note).
    if (!toolsPresent()) {
      markTestSkipped('ffmpeg/ffprobe not present');
      return;
    }
    // The scratch folder, removed when the test is done.
    final dir = await Directory.systemTemp.createTemp('editor_layoutsmoke_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    // The colour-coded source clip.
    final source = await makeClip(dir);

    // The REAL service over the real runner and probe, its
    // files folder the scratch folder.
    final service = AppClipLayoutService(
      runner: ProcessFfmpegRunner(),
      probe: FfprobeMediaProbe(),
      filesDirPath: () async => dir.path,
    );
    final result = await service.bake(
      sourcePath: source,
      sourceWidth: 1280,
      sourceHeight: 720,
      sourceDuration: const Duration(seconds: 2),
      box: FacecamBox.defaultBox,
    );

    // The probed facts: the tall frame, the source's length
    // and sound.
    expect(result.width, 1080);
    expect(result.height, 1920);
    expect(result.duration.inSeconds, 2);
    expect(result.hasAudio, isTrue);

    // The cam region (y 300, mid-frame): the red crop,
    // scaled up — strongly red.
    final cam = await pixelAt(dir, result.filePath, 540, 300, 1080, 1920);
    expect(cam.$1, greaterThan(150), reason: 'cam region is red: $cam');
    expect(cam.$3, lessThan(100), reason: 'cam region is red: $cam');
    // The gameplay region (y 1000, mid-frame — below the
    // red box's place in the scaled gameplay): the source's
    // dark blue.
    final game = await pixelAt(dir, result.filePath, 540, 1000, 1080, 1920);
    expect(game.$3, greaterThan(30), reason: 'gameplay is blue: $game');
    expect(game.$1, lessThan(100), reason: 'gameplay is blue: $game');
    // Below the stack (y 1700): the blurred background —
    // the source's blue, blurred and darkened, NOT black
    // bars and NOT red.
    final bg = await pixelAt(dir, result.filePath, 540, 1700, 1080, 1920);
    expect(bg.$1, lessThan(80), reason: 'background is dim blue: $bg');
    expect(bg.$3, greaterThan(15), reason: 'background is dim blue: $bg');
  });
}
