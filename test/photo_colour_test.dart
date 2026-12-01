// photo_colour_test.dart — unit tests for the photo editor's
// deep-colour shelf (lib/models/photo_colour.dart): the chain
// strings each stage compiles to (every mapping below was
// measured against the real ffmpeg 8.x binary first — see the
// model's comments), the JSON round-trip and lenient legacy
// load, the PhotoEdit carriage, and the photo preview service's
// asks (the colour chain rides the preview command, and the
// cache key separates shelves).

import 'dart:io';

import 'package:editor/engine/photo_preview_service.dart';
import 'package:editor/models/photo_colour.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  group('PhotoColourSettings chains', () {
    test('all defaults compile to no chain at all', () {
      // The byte-identical promise: a default shelf is invisible
      // to the builders.
      const shelf = PhotoColourSettings();
      expect(shelf.isDefault, isTrue);
      expect(shelf.ffmpegChain, isNull);
    });

    test('vibrance maps the dose onto intensity dose/100', () {
      // The filter's range is -2..2; the shelf caps at half of
      // it (measured: intensity 1 lifts a muted colour without
      // clipping it, intensity 2 clips even muted colours).
      expect(
        const PhotoColourSettings(vibrance: 100).ffmpegChain,
        'vibrance=1',
      );
      expect(
        const PhotoColourSettings(vibrance: -50).ffmpegChain,
        'vibrance=-0.5',
      );
      expect(
        const PhotoColourSettings(vibrance: 25).ffmpegChain,
        'vibrance=0.25',
      );
    });

    test('each mix band emits its own huesaturation flag', () {
      // The six honest bands of this ffmpeg build (r/y/g/c/b/m —
      // no separate orange or purple exists in the filter).
      expect(
        const PhotoColourSettings(mixReds: 100).ffmpegChain,
        'huesaturation=colors=r:saturation=1',
      );
      expect(
        const PhotoColourSettings(mixYellows: -50).ffmpegChain,
        'huesaturation=colors=y:saturation=-0.5',
      );
      expect(
        const PhotoColourSettings(mixGreens: 50).ffmpegChain,
        'huesaturation=colors=g:saturation=0.5',
      );
      expect(
        const PhotoColourSettings(mixCyans: -100).ffmpegChain,
        'huesaturation=colors=c:saturation=-1',
      );
      expect(
        const PhotoColourSettings(mixBlues: 25).ffmpegChain,
        'huesaturation=colors=b:saturation=0.25',
      );
      expect(
        const PhotoColourSettings(mixMagentas: 75).ffmpegChain,
        'huesaturation=colors=m:saturation=0.75',
      );
    });

    test('mix bands chain in the enum order, not the set order', () {
      // Magentas set "after" reds in the value, but the chain
      // always walks r,y,g,c,b,m so equal shelves speak equally.
      const shelf = PhotoColourSettings(mixMagentas: 50, mixReds: 50);
      expect(
        shelf.ffmpegChain,
        'huesaturation=colors=r:saturation=0.5,'
        'huesaturation=colors=m:saturation=0.5',
      );
    });

    test('grading is ONE colorbalance with the moved axes only', () {
      // Warmth: red with the slider, blue against it, at /500
      // (the FilterSettings tint scale: full slider = 0.2).
      expect(
        const PhotoColourSettings(shadowsWarmth: 100).ffmpegChain,
        'colorbalance=rs=0.2:bs=-0.2',
      );
      // Tint: green AGAINST the slider (positive = magenta =
      // less green — the house convention).
      expect(
        const PhotoColourSettings(shadowsTint: 100).ffmpegChain,
        'colorbalance=gs=-0.2',
      );
      expect(
        const PhotoColourSettings(shadowsTint: -100).ffmpegChain,
        'colorbalance=gs=0.2',
      );
      // A fractional dose keeps its decimals (33/500 = 0.066).
      expect(
        const PhotoColourSettings(midtonesWarmth: 33).ffmpegChain,
        'colorbalance=rm=0.066:bm=-0.066',
      );
    });

    test('grading prints all nine components in filter order', () {
      const shelf = PhotoColourSettings(
        shadowsWarmth: 100,
        shadowsTint: 100,
        midtonesWarmth: 100,
        midtonesTint: 100,
        highlightsWarmth: 100,
        highlightsTint: 100,
      );
      expect(
        shelf.ffmpegChain,
        'colorbalance=rs=0.2:gs=-0.2:bs=-0.2'
        ':rm=0.2:gm=-0.2:bm=-0.2'
        ':rh=0.2:gh=-0.2:bh=-0.2',
      );
      // And it is exactly one colorbalance filter.
      expect('colorbalance'.allMatches(shelf.ffmpegChain!).length, 1);
    });

    test('grain maps the dose onto noise strength dose*40/100', () {
      expect(
        const PhotoColourSettings(grain: 100).ffmpegChain,
        'noise=alls=40:allf=t',
      );
      expect(
        const PhotoColourSettings(grain: 50).ffmpegChain,
        'noise=alls=20:allf=t',
      );
      // The smallest dose whose rounded strength is visible.
      expect(
        const PhotoColourSettings(grain: 2).ffmpegChain,
        'noise=alls=1:allf=t',
      );
    });

    test('a grain dose of 1 rounds away to no chain', () {
      // (1 * 40 / 100) rounds to strength 0 — a noise that could
      // not be seen. The shelf is off its defaults (the Reset
      // colour line still shows) but speaks no chain, exactly
      // like the Character bundle's sub-visible grain.
      const shelf = PhotoColourSettings(grain: 1);
      expect(shelf.isDefault, isFalse);
      expect(shelf.ffmpegChain, isNull);
    });

    test('vignette maps the dose linearly onto the angle', () {
      // angle = PI/3 * dose/100, printed as PI*<dose/300>. The
      // direction is MEASURED, opposite to the natural guess: on
      // this ffmpeg a LARGER angle darkens MORE (flat-grey
      // corner: 57 at PI/5, 34 at PI/4, 9 at PI/3), so full dose
      // lands on PI/3 — stronger than the video clips' fixed
      // PI/4 Vignette effect.
      expect(
        const PhotoColourSettings(vignette: 100).ffmpegChain,
        'vignette=angle=PI*0.333333',
      );
      expect(
        const PhotoColourSettings(vignette: 50).ffmpegChain,
        'vignette=angle=PI*0.166667',
      );
      expect(
        const PhotoColourSettings(vignette: 30).ffmpegChain,
        'vignette=angle=PI*0.1',
      );
    });

    test('the full shelf chains in its one order', () {
      // Vibrance, mix, grading, grain, vignette — the order the
      // model documents and the smoke tests measure.
      const shelf = PhotoColourSettings(
        vibrance: 50,
        mixReds: 50,
        shadowsWarmth: 50,
        grain: 50,
        vignette: 50,
      );
      expect(
        shelf.ffmpegChain,
        'vibrance=0.5,'
        'huesaturation=colors=r:saturation=0.5,'
        'colorbalance=rs=0.1:bs=-0.1,'
        'noise=alls=20:allf=t,'
        'vignette=angle=PI*0.166667',
      );
    });
  });

  group('PhotoColourSettings values', () {
    test('mixDose and withMixDose walk the six bands', () {
      const shelf = PhotoColourSettings(mixGreens: 40);
      expect(shelf.mixDose(ColourMixBand.greens), 40);
      expect(shelf.mixDose(ColourMixBand.reds), 0);
      // Setting one band leaves the others exactly as they were.
      final moved = shelf.withMixDose(ColourMixBand.blues, -70);
      expect(moved.mixDose(ColourMixBand.blues), -70);
      expect(moved.mixDose(ColourMixBand.greens), 40);
      expect(moved, isNot(shelf));
    });

    test('clamped pins every dose into its range', () {
      const wild = PhotoColourSettings(
        vibrance: 250,
        mixReds: -250,
        grain: 250,
        vignette: -5,
      );
      final pinned = wild.clamped();
      expect(pinned.vibrance, 100);
      expect(pinned.mixReds, -100);
      expect(pinned.grain, 100);
      expect(pinned.vignette, 0);
    });

    test('a full shelf round-trips through JSON exactly', () {
      const shelf = PhotoColourSettings(
        vibrance: 10,
        mixReds: -20,
        mixYellows: 30,
        mixGreens: -40,
        mixCyans: 50,
        mixBlues: -60,
        mixMagentas: 70,
        shadowsWarmth: -80,
        shadowsTint: 90,
        midtonesWarmth: -100,
        midtonesTint: 15,
        highlightsWarmth: -25,
        highlightsTint: 35,
        grain: 45,
        vignette: 55,
      );
      expect(PhotoColourSettings.fromJson(shelf.toJson()), shelf);
    });

    test('an empty or partial map loads as defaults', () {
      // Saves written before the shelf existed (or partially
      // written ones) must load, never sink the photo's save.
      expect(
        PhotoColourSettings.fromJson(const {}),
        const PhotoColourSettings(),
      );
      expect(
        PhotoColourSettings.fromJson(const {'vibrance': 42}),
        const PhotoColourSettings(vibrance: 42),
      );
    });
  });

  group('PhotoEdit carriage', () {
    test('the colour shelf round-trips on the edit', () {
      const edit = PhotoEdit(
        sourcePath: '/p.jpg',
        colour: PhotoColourSettings(mixReds: 60, grain: 20),
      );
      final back = PhotoEdit.fromJson(edit.toJson());
      expect(back.colour, edit.colour);
      expect(back.colour.mixReds, 60);
    });

    test('a legacy edit JSON without a colour key loads defaults', () {
      // The wave-19 leniency: a save from before the shelf
      // existed has no 'colour' key at all.
      final back = PhotoEdit.fromJson(const {'sourcePath': '/p.jpg'});
      expect(back.colour, const PhotoColourSettings());
      expect(back.isNeutral, isTrue);
    });

    test('a non-default shelf makes the edit non-neutral', () {
      const edit = PhotoEdit(
        sourcePath: '/p.jpg',
        colour: PhotoColourSettings(vignette: 10),
      );
      expect(edit.isNeutral, isFalse);
    });
  });

  group('photo preview service', () {
    test('the preview ask carries the colour chain, and the '
        'cache separates shelves', () async {
      // A real source file (the service stats it) and a scratch
      // cache folder, both in a temp dir.
      final dir = await Directory.systemTemp.createTemp('colour_prev_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final source = File('${dir.path}/photo.jpg');
      await source.writeAsBytes(const [1, 2, 3]);

      // The recording runner: every ask is remembered, and it
      // leaves dummy bytes where the render was asked to land.
      final runner = FakeFfmpegRunner();
      final previews = FfmpegPhotoPreviewService(
        runner: runner,
        cacheDirOverride: dir,
      );

      // The same photo under two different shelves.
      final plain = PhotoEdit(sourcePath: source.path);
      final coloured = PhotoEdit(
        sourcePath: source.path,
        colour: const PhotoColourSettings(vibrance: 100, grain: 50),
      );
      final plainFile = await previews.previewFor(plain);
      final colourFile = await previews.previewFor(coloured);

      // Both rendered, into DIFFERENT cache files (the key
      // hashes the shelf, so a colour change re-renders instead
      // of serving the un-coloured preview).
      expect(plainFile, isNotNull);
      expect(colourFile, isNotNull);
      expect(colourFile!.path, isNot(plainFile!.path));
      expect(runner.calls, hasLength(2));

      // The coloured ask's graph carries the shelf's chain; the
      // plain ask's graph carries none of it.
      String graphOf(List<String> args) =>
          args[args.indexOf('-filter_complex') + 1];
      expect(graphOf(runner.calls[0]), isNot(contains('vibrance')));
      expect(
        graphOf(runner.calls[1]),
        contains('vibrance=1,noise=alls=20:allf=t'),
      );

      // Asking again for the same shelf is a cache hit: no
      // third run.
      final again = await previews.previewFor(coloured);
      expect(again!.path, colourFile.path);
      expect(runner.calls, hasLength(2));
    });
  });
}
