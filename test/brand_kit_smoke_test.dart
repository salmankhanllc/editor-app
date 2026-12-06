// brand_kit_smoke_test.dart — WAVE 84 END-TO-END: a
// PlayCut direct clip made with the REAL ffmpeg through
// the production service, wearing the user's My Brand
// kit — and the finished frame proves all three pieces:
//
//   * the LOGO stands in its corner at its size and
//     solidity (its magenta, blended at 60% over the
//     dark frame, fills the corner's sample point, and
//     nowhere else);
//   * the ACCENT colours the captions: the lit word in
//     the caption band wears the kit's cyan, not the
//     standing yellow;
//   * the default TRACK is in the mix: the source's own
//     sound is SILENCE, so the finished clip's audible
//     tone can only be the kit's music.
//
// The frame at the caption moment is also saved to
// ui-shots/wave-84-brand-kit-frame.png for the owner's
// review. The recogniser and the face reader stay
// behind their fakes (this machine has no speech engine
// or ML Kit); everything else is the production path.
//
// Requires ffmpeg + ffprobe on the machine (present on
// this VM at /usr/bin). Skips itself on machines
// without them.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/models/logo_settings.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // The binding must exist before rootBundle and
  // FontLoader run.
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // The bundled display fonts, registered with the
    // test engine (the clipper title test's pattern):
    // without them the title and caption art renders in
    // the engine's block-glyph fallback, and the review
    // frame would show boxes instead of letters. Anton
    // draws the title; Montserrat Black the captions.
    final anton = FontLoader('Anton');
    anton.addFont(rootBundle.load('assets/fonts/Anton-Regular.ttf'));
    await anton.load();
    final montserrat = FontLoader('Montserrat');
    montserrat.addFont(
      rootBundle.load('assets/fonts/Montserrat-Black.ttf'),
    );
    await montserrat.load();
  });

  testWidgets('a branded direct clip proves its logo, '
      'accent and music on real ffmpeg', (tester) async {
    const ffmpeg = '/usr/bin/ffmpeg';
    const ffprobe = '/usr/bin/ffprobe';
    if (!File(ffmpeg).existsSync() || !File(ffprobe).existsSync()) {
      // Nothing to test with on this machine — say so and pass.
      // ignore: avoid_print
      print('SKIP: ffmpeg/ffprobe not found at /usr/bin.');
      return;
    }

    // The whole flow does REAL async work (ffmpeg runs,
    // the title renderer's rasterising), so it runs
    // inside runAsync. It returns the measured facts the
    // assertions read.
    final facts = await tester.runAsync(() async {
      // A scratch folder for the media and the clip.
      final dir = await Directory.systemTemp.createTemp(
        'editor_brand84_',
      );

      // 1. The source: 12 seconds of dark blue 640x360
      //    with a SILENT audio track (its own sound
      //    proves nothing — the music check below needs
      //    the clip's tone to be the track's alone).
      final sourcePath = '${dir.path}/source.mp4';
      final genSource = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i',
        'color=c=0x201030:size=640x360:duration=12:rate=24',
        '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
        '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-shortest',
        sourcePath,
      ]);
      expect(genSource.exitCode, 0,
          reason: 'source generation failed: ${genSource.stderr}');

      // 2. The kit's logo: a solid magenta 400x200 PNG.
      final logoPath = '${dir.path}/logo.png';
      final genLogo = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'color=c=0xFF00FF:size=400x200',
        '-frames:v', '1',
        logoPath,
      ]);
      expect(genLogo.exitCode, 0,
          reason: 'logo generation failed: ${genLogo.stderr}');

      // 3. The kit's default track: 30 seconds of a
      //    220 Hz tone, AAC in an .m4a (the My Sounds
      //    shape — a shelved audio file).
      final musicPath = '${dir.path}/track.m4a';
      final genMusic = await Process.run(ffmpeg, [
        '-y',
        '-f', 'lavfi', '-i', 'sine=frequency=220:duration=30',
        '-c:a', 'aac',
        musicPath,
      ]);
      expect(genMusic.exitCode, 0,
          reason: 'music generation failed: ${genMusic.stderr}');

      // The kit as the sheet would hand it in: the logo
      // in the DEFAULT corner at 25% and 60% solid, the
      // cyan accent, the tone as the default track.
      final kit = BrandKit(
        logoPath: logoPath,
        logoPosition: LogoPosition.bottomRight,
        logoSizePercent: 25,
        logoOpacity: 60,
        accent: const BrandColour(name: 'Cyan', argb: 0xFF00E5FF),
        musicPath: musicPath,
        musicName: 'track.m4a',
      );

      // The moment: seconds 2–10 of the source, with
      // five timed words heard across it (source time;
      // the render re-bases them onto the clip).
      final moment = ClipMoment(
        start: const Duration(seconds: 2),
        end: const Duration(seconds: 10),
        peakAt: const Duration(seconds: 5),
        peakDb: -10,
        louderDb: 20,
        score: 80,
        segments: [
          RecognizedSegment(
            text: 'we scored the winning goal',
            start: const Duration(seconds: 3),
            end: const Duration(seconds: 9),
            words: [
              for (var i = 0; i < 5; i++)
                RecognizedWord(
                  word: ['we', 'scored', 'the', 'winning', 'goal'][i],
                  start: Duration(milliseconds: 3000 + i * 1200),
                  end: Duration(milliseconds: 4200 + i * 1200),
                ),
            ],
          ),
        ],
        title: 'we scored the winning goal',
      );

      // The production service over the real seams (the
      // face reader faked to "no face" — the full-frame
      // path; the recogniser is never asked by a render).
      final runner = createDefaultRunner();
      final service = AppDirectClipService(
        runner: runner,
        probe: createDefaultProbe(),
        momentFinder: createDefaultMomentFinder(),
        recognizer: FakeCaptionRecognizer(),
        faceFinder: FakeFaceFinder(),
        layoutService: FakeClipLayoutService(dir),
        filesDirPath: () async => dir.path,
      );
      final made = await service.render(
        sourcePath: sourcePath,
        sourceWidth: 640,
        sourceHeight: 360,
        sourceDuration: const Duration(seconds: 12),
        moment: moment,
        title: 'The BIG Moment',
        token: DirectClipToken(),
        onProgress: (_, _) {},
        brandKit: kit,
      );

      // The finished clip's facts, from the real prober.
      final info = await createDefaultProbe().probe(made.filePath);

      // 4. A frame at clip t=3.0: the second word
      //    ('scored', clip window 2.2–3.4) is the lit one.
      final framePath = '${dir.path}/frame.png';
      final grab = await Process.run(ffmpeg, [
        '-y', '-ss', '3.0', '-i', made.filePath,
        '-frames:v', '1',
        framePath,
      ]);
      expect(grab.exitCode, 0,
          reason: 'frame grab failed: ${grab.stderr}');

      // The frame also goes to the review folder, as the
      // wave's second screenshot.
      final shotOut = File(
        '${Directory.current.path}/../ui-shots/'
        'wave-84-brand-kit-frame.png',
      );
      await shotOut.parent.create(recursive: true);
      await File(framePath).copy(shotOut.path);

      // Read the frame's pixels.
      final bytes = await File(framePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final data = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final rgba = data!.buffer.asUint8List();
      final width = image.width;
      // One pixel's (r, g, b) at (x, y).
      (int, int, int) pixelAt(int x, int y) {
        final at = (y * width + x) * 4;
        return (rgba[at], rgba[at + 1], rgba[at + 2]);
      }

      // The logo's sample point: its centre. The logo is
      // 270 px wide (25% of 1080) and 135 tall (its 2:1
      // shape), in the bottom-right corner at the 3%
      // margin (32 px across, 57 down the tall frame).
      final logoPixel = pixelAt(913, 1795);
      // A point far from the logo (the frame's middle):
      // the plain dark picture, for contrast.
      final plainPixel = pixelAt(540, 1000);
      // The caption band's cyan count: the strip stands
      // with its top at 17% of the tall frame (~y 326);
      // the band scanned runs below the title's ground
      // and through the captions' letters.
      var cyanCount = 0;
      for (var y = 340; y < 580; y += 2) {
        for (var x = 0; x < width; x += 2) {
          final (r, g, b) = pixelAt(x, y);
          // The kit's cyan (0, 229, 255), allowing the
          // letters' antialiased edges some slack: the
          // solid cores stand near it.
          if (g > 170 && b > 170 && r < 130) cyanCount++;
        }
      }
      image.dispose();
      codec.dispose();

      // 5. The mix's loudness: the source was silent, so
      //    an audible mean level is the track's alone.
      final volume = await Process.run(ffmpeg, [
        '-i', made.filePath,
        '-af', 'volumedetect',
        '-vn', '-sn', '-dn', '-f', 'null', '/dev/null',
      ]);
      final meanMatch = RegExp(r'mean_volume: ([-\d.]+) dB')
          .firstMatch(volume.stderr.toString());
      final meanDb = double.parse(meanMatch!.group(1)!);

      return (
        dirPath: dir.path,
        width: info.width,
        height: info.height,
        seconds: info.duration.inMilliseconds / 1000,
        hasAudio: info.hasAudio,
        logoPixel: logoPixel,
        plainPixel: plainPixel,
        cyanCount: cyanCount,
        meanDb: meanDb,
        shotBytes: await shotOut.length(),
      );
    });

    final f = facts!;
    addTearDown(() {
      // Synchronous delete: teardown must not await.
      final dir = Directory(f.dirPath);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    // The clip itself: the tall frame, the moment's
    // length, sound present.
    expect(f.width, 1080);
    expect(f.height, 1920);
    expect(f.seconds, closeTo(8.0, 0.6));
    expect(f.hasAudio, isTrue);

    // The logo: magenta at 60% over the dark picture —
    // red and blue high, green low, and far from the
    // plain frame's dark.
    final (lr, lg, lb) = f.logoPixel;
    expect(lr, greaterThan(130),
        reason: 'logo red channel: ${f.logoPixel}');
    expect(lb, greaterThan(130),
        reason: 'logo blue channel: ${f.logoPixel}');
    expect(lg, lessThan(90),
        reason: 'logo green channel: ${f.logoPixel}');
    final (pr, pg, pb) = f.plainPixel;
    expect(pr, lessThan(90), reason: 'plain pixel: ${f.plainPixel}');
    expect(pb, lessThan(110), reason: 'plain pixel: ${f.plainPixel}');

    // The accent: the lit word's cyan stands in the
    // caption band in real numbers (a yellow highlight
    // would leave this count at zero — its red channel
    // breaks the r < 130 rule everywhere).
    expect(f.cyanCount, greaterThan(40),
        reason: 'cyan pixels in the caption band');

    // The music: the silent source came out audible —
    // the track is in the mix.
    expect(f.meanDb, greaterThan(-45),
        reason: 'mean volume ${f.meanDb} dB');

    // The review frame really landed.
    expect(f.shotBytes, greaterThan(10000));
  });
}
