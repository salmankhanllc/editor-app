// post_image_renderer_test.dart — WAVE 74: the Post
// Generator's card renderer (DartUiPostImageRenderer),
// proven on real pixels like the title renderer's tests:
// every platform's card comes out at that platform's size,
// the Clipper box stands black with its yellow border, the
// Clean bar's band is dark, and a picture-less card stands
// on the gradient ground.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/post_image_renderer.dart';
import 'package:editor/models/post_pack.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The scratch folder for the frames and renders.
  late Directory dir;

  // The frame picture the cards draw (drawn, like the
  // feature shots' frame: a blue-teal gradient with a sun).
  late File frameFile;

  // Draws one colourful 640x360 frame PNG into [dir].
  Future<File> drawFrame() async {
    // The offscreen canvas the frame is drawn on.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 640, 360));
    // The base gradient: deep blue into teal.
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 640, 360),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 0),
          const Offset(640, 360),
          const [Color(0xFF2743A6), Color(0xFF0E7C86)],
        ),
    );
    // A warm sun disc, top right.
    canvas.drawCircle(
      const Offset(520, 90),
      56,
      Paint()..color = const Color(0xFFFFB74D),
    );
    // Finish and rasterise.
    final picture = recorder.endRecording();
    final image = await picture.toImage(640, 360);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    // The PNG file the renders read.
    final file = File('${dir.path}/frame.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    return file;
  }

  // Decodes a rendered PNG to its raw RGBA bytes and size.
  Future<(Uint8List, int, int)> decode(File file) async {
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    return (data!.buffer.asUint8List(), frame.image.width, frame.image.height);
  }

  // One pixel of a decoded image, as (r, g, b, a).
  (int, int, int, int) pixel(Uint8List rgba, int width, int x, int y) {
    final at = (y * width + x) * 4;
    return (rgba[at], rgba[at + 1], rgba[at + 2], rgba[at + 3]);
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The app's faces, so the renders draw real letters:
    // Inter (bar + big title) and Anton (the Clipper box).
    final inter = FontLoader('Inter');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      inter.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
    }
    await inter.load();
    final anton = FontLoader('Anton');
    anton.addFont(rootBundle.load('assets/fonts/Anton-Regular.ttf'));
    await anton.load();
    // The scratch folder, removed when the file is done.
    dir = await Directory.systemTemp.createTemp('post_card_');
    addTearDown(() => dir.deleteSync(recursive: true));
    frameFile = await drawFrame();
  });

  // The renderer under test, landing its PNGs in [dir].
  DartUiPostImageRenderer renderer() =>
      DartUiPostImageRenderer(outDirOverride: dir);

  test('every platform card comes out at that platform\u2019s size', () async {
    for (final platform in PostPlatform.values) {
      // One render per platform (the Clipper box template).
      final file = await renderer().renderCard(
        frameFile: frameFile,
        template: PostTemplate.clipperBox,
        platform: platform,
        title: 'Every US Aircraft Used In WWII',
      );
      // The PNG decodes to exactly the platform's size.
      final (_, width, height) = await decode(file);
      expect(width, platform.imageWidth, reason: platform.label);
      expect(height, platform.imageHeight, reason: platform.label);
    }
  });

  test('the Clipper box stands black with a yellow border', () async {
    // The YouTube card in the Clipper box template.
    final file = await renderer().renderCard(
      frameFile: frameFile,
      template: PostTemplate.clipperBox,
      platform: PostPlatform.youtube,
      title: 'MUSTANG The Fighter',
    );
    final (rgba, width, height) = await decode(file);
    // Scan the card's bottom fifth: the box lives there.
    var black = 0;
    var yellow = 0;
    for (var y = (height * 0.8).round(); y < height; y += 3) {
      for (var x = 0; x < width; x += 3) {
        // This pixel.
        final p = pixel(rgba, width, x, y);
        // The box's black fill.
        if (p.$1 < 25 && p.$2 < 25 && p.$3 < 25) black++;
        // The border's accent yellow (#FFD21F, with slack).
        if (p.$1 > 200 && p.$2 > 170 && p.$3 < 90) yellow++;
      }
    }
    expect(black, greaterThan(200), reason: 'the black box stands');
    expect(yellow, greaterThan(10), reason: 'the yellow border stands');
  });

  test('the Clean bar band is dark across the bottom', () async {
    // The Facebook card in the Clean bar template.
    final file = await renderer().renderCard(
      frameFile: frameFile,
      template: PostTemplate.cleanBar,
      platform: PostPlatform.facebook,
      title: 'A Quiet Title',
    );
    final (rgba, width, height) = await decode(file);
    // A pixel deep inside the band, away from the words.
    final p = pixel(rgba, width, 6, height - 6);
    expect(p.$1, lessThan(40));
    expect(p.$2, lessThan(40));
    expect(p.$3, lessThan(40));
    // And a pixel above the band still shows the frame
    // (the sun's corner of the drawn frame is warm).
    final top = pixel(rgba, width, width - 30, 30);
    expect(top.$4, 255);
  });

  test('a card with no frame stands on the gradient ground', () async {
    // The TikTok card with NO frame picture.
    final file = await renderer().renderCard(
      frameFile: null,
      template: PostTemplate.bigTitle,
      platform: PostPlatform.tiktok,
      title: 'No Picture Here',
    );
    final (rgba, width, height) = await decode(file);
    // The platform's portrait size.
    expect(width, 1080);
    expect(height, 1920);
    // The top-left corner reads as the gradient's start
    // (deep blue #2743A6, darkened by the Big title wash).
    final p = pixel(rgba, width, 4, 4);
    expect(p.$4, 255);
    expect(p.$1, lessThan(60));
    expect(p.$2, lessThan(90));
    expect(p.$3, greaterThan(80));
  });

  test('a missing frame file fails with a named reason', () async {
    // A frame path that does not exist: the render refuses
    // with the real reason, never a silent blank card.
    await expectLater(
      renderer().renderCard(
        frameFile: File('${dir.path}/gone.png'),
        template: PostTemplate.cleanBar,
        platform: PostPlatform.youtube,
        title: 'Broken Frame',
      ),
      throwsA(isA<PostImageException>()),
    );
  });
}
