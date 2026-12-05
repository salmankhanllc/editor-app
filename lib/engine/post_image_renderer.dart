// post_image_renderer.dart — draws the Post Generator's
// card image (wave 74): the project's own frame with its
// title laid over it in one of the three templates
// (models/post_pack.dart's PostTemplate), at the chosen
// platform's post size.
//
// The drawing follows title_png.dart's route — dart:ui
// directly (Canvas + TextPainter), no ffmpeg — so the card
// looks the same everywhere and renders instantly. The
// frame is drawn cover-fit (cropped to the card's shape,
// never stretched); with no frame to draw (a project whose
// frame could not be read), the card stands on a dark
// gradient instead — the title still reads, and the sheet
// says the card has no picture (it never pretends a frame
// is there when it is not).
//
// Rendering sits behind an interface, like every engine
// service here: the app draws through
// DartUiPostImageRenderer, and tests hand the sheet a fake
// (test/fakes.dart's FakePostImageRenderer). The PNG lands
// in <filesDir>/post-packs/ — the app's private files
// folder, reached through the "editor/storage" channel
// (the SFX service's route) — because the card is a
// delivery the user saves and shares, and the FileProvider
// covers the files folder for the share sheet. A platform
// that cannot name its files folder gets a plain refusal,
// never a guessed location.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import '../models/post_pack.dart';

// A card render failure with the real reason in [message].
// toString() returns just the message, so showing the
// exception directly never adds "Exception:" noise (the
// house shape — MediaSaveException, FrameSaveException).
class PostImageException implements Exception {
  // The real reason, exactly as it was reported.
  final String message;

  const PostImageException(this.message);

  @override
  String toString() => message;
}

// What every post-image renderer must be able to do.
abstract class PostImageRenderer {
  // Draws the card for [platform]'s size in [template]'s
  // look: [frameFile]'s picture cover-fit under [title]'s
  // words (a null [frameFile] draws the no-picture card).
  // Answers the written PNG file. Throws a
  // PostImageException with the real reason when the card
  // cannot be drawn.
  Future<File> renderCard({
    required File? frameFile,
    required PostTemplate template,
    required PostPlatform platform,
    required String title,
  });
}

// The real renderer: dart:ui drawing, files-folder output.
class DartUiPostImageRenderer implements PostImageRenderer {
  // The channel the platform side answers filesDirPath on
  // — the name must match MainActivity.kt exactly (the SFX
  // and Photo-to-Video services share it).
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // A test seam for the files-folder answer (the
  // Photo-to-Video service's shape): when set, it answers
  // instead of the platform channel.
  final Future<String?> Function()? _filesDirOverride;

  // Where renders land instead of <filesDir>/post-packs/
  // (tests pass their own temp folder).
  final Directory? outDirOverride;

  DartUiPostImageRenderer({
    Future<String?> Function()? filesDirPath,
    this.outDirOverride,
  }) : _filesDirOverride = filesDirPath;

  // The folder renders land in: the override when given,
  // else <filesDir>/post-packs/, created on first use.
  // Throws a PostImageException when the platform cannot
  // name its files folder (see the file header).
  Future<Directory> _outDir() async {
    // The test override wins outright.
    final override = outDirOverride;
    if (override != null) {
      await override.create(recursive: true);
      return override;
    }
    // The app's private files folder, from the platform.
    final filesDir = _filesDirOverride != null
        ? await _filesDirOverride()
        : await _channel.invokeMethod<String>('filesDirPath');
    if (filesDir == null || filesDir.isEmpty) {
      throw const PostImageException(
        'The phone did not provide a folder to keep the post image in',
      );
    }
    // The post-packs folder inside it, created on first use.
    final dir = Directory('$filesDir/post-packs');
    await dir.create(recursive: true);
    return dir;
  }

  @override
  Future<File> renderCard({
    required File? frameFile,
    required PostTemplate template,
    required PostPlatform platform,
    required String title,
  }) async {
    try {
      // The card's pixel size is the platform's own.
      final width = platform.imageWidth;
      final height = platform.imageHeight;
      // The drawing surface and its canvas.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      );
      // The frame (or the no-picture ground) first.
      await _drawGround(canvas, frameFile, width, height);
      // The template's title work over it.
      switch (template) {
        case PostTemplate.clipperBox:
          _drawClipperBox(canvas, title, width, height);
        case PostTemplate.cleanBar:
          _drawCleanBar(canvas, title, width, height);
        case PostTemplate.bigTitle:
          _drawBigTitle(canvas, title, width, height);
      }
      // Rasterise and encode the finished card.
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      final bytes = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (bytes == null) {
        throw const PostImageException('The post image could not be drawn');
      }
      // The file: platform + template + the moment, so two
      // cards never share a name (LESSONS.md rule 5's habit).
      final dir = await _outDir();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = File(
        '${dir.path}/post-${platform.name}-${template.name}-$stamp.png',
      );
      await file.writeAsBytes(bytes.buffer.asUint8List());
      return file;
    } on PostImageException {
      // Our own named refusal passes through untouched.
      rethrow;
    } catch (e) {
      // Anything else (a broken frame file, an engine
      // failure) is reported with its real words.
      throw PostImageException(e.toString());
    }
  }

  // The card's ground: the frame picture cover-fit, or —
  // with no frame — a dark blue-to-teal gradient (the
  // review frame's own colours, so a picture-less card
  // still looks like this app made it).
  Future<void> _drawGround(
    Canvas canvas,
    File? frameFile,
    int width,
    int height,
  ) async {
    // The card's full rect, the ground's canvas.
    final full = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    if (frameFile == null) {
      // The gradient ground (see above).
      canvas.drawRect(
        full,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(width.toDouble(), height.toDouble()),
            const [Color(0xFF2743A6), Color(0xFF0E7C86)],
          ),
      );
      return;
    }
    // Decode the frame picture.
    final bytes = await frameFile.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    // Cover-fit: scale the picture so it covers the card,
    // centred, the overflow cropped — never stretched.
    final scale = (width / image.width) > (height / image.height)
        ? width / image.width
        : height / image.height;
    final srcW = width / scale;
    final srcH = height / scale;
    final src = Rect.fromLTWH(
      (image.width - srcW) / 2,
      (image.height - srcH) / 2,
      srcW,
      srcH,
    );
    canvas.drawImageRect(image, src, full, Paint());
    image.dispose();
  }

  // Lays a title out within [maxWidth], shrinking the font
  // from [startSize] until the block fits [maxLines] lines
  // and [maxHeight] — a card title must never spill off its
  // card, whatever the user typed. [buildSpan] builds the
  // words' span at a given size (each template's spans
  // differ — the Clipper box colours its words separately).
  // Answers the laid-out painter, ready to paint.
  TextPainter _fitText({
    required TextSpan Function(double fontSize) buildSpan,
    required double startSize,
    required double maxWidth,
    required int maxLines,
    required double maxHeight,
    required TextAlign align,
  }) {
    // The size being tried (never under a readable floor).
    var size = startSize;
    while (true) {
      // Lay the words out at this size.
      final painter = TextPainter(
        text: buildSpan(size),
        textAlign: align,
        textDirection: TextDirection.ltr,
        maxLines: maxLines,
      )..layout(maxWidth: maxWidth);
      // Fits: within the line count and the height.
      if (!painter.didExceedMaxLines && painter.height <= maxHeight) {
        return painter;
      }
      // The floor: draw what fits at the smallest size
      // (the painter ellipsises the rest — a card that
      // shows most of a very long title, honestly).
      if (size <= 14) return painter;
      size *= 0.88;
    }
  }

  // The Clipper box template: the title in the black box
  // with the thin yellow border along the card's bottom —
  // the wave-67 heading's drawing, at card scale. The
  // words are drawn in capitals; a word the user typed in
  // ALL CAPS stands in the accent yellow, the rest white
  // (the Clipper style's own rule).
  void _drawClipperBox(Canvas canvas, String title, int width, int height) {
    // The box's metrics, scaled from the card's width: its
    // side margins, its text padding, its border's weight.
    final margin = width * 0.05;
    final padX = width * 0.045;
    final padY = width * 0.028;
    final borderWidth = (width * 0.004).clamp(2.0, 6.0);
    // The title's spans: capitals throughout; a word typed
    // in ALL CAPS (two letters or more, with at least one
    // letter) in yellow, the rest in white.
    final words = title.trim().split(RegExp(r'\s+'));
    // One span per word, coloured by the rule above, at the
    // size the fit is trying.
    TextSpan buildSpan(double fontSize) {
      return TextSpan(
        style: TextStyle(fontFamily: 'Anton', fontSize: fontSize),
        children: [
          for (var i = 0; i < words.length; i++)
            TextSpan(
              text: (i == 0 ? '' : ' ') + words[i].toUpperCase(),
              style: TextStyle(
                color: (words[i].length >= 2 &&
                        words[i] == words[i].toUpperCase() &&
                        words[i] != words[i].toLowerCase())
                    ? const Color(0xFFFFD21F)
                    : const Color(0xFFFFFFFF),
              ),
            ),
        ],
      );
    }

    // The text block, fitted inside the box's inner width.
    final painter = _fitText(
      buildSpan: buildSpan,
      startSize: width * 0.085,
      maxWidth: width - margin * 2 - padX * 2,
      maxLines: 3,
      maxHeight: height * 0.30,
      align: TextAlign.center,
    );
    // The box: hugging the text, standing off the card's
    // bottom edge by the margin.
    final boxHeight = painter.height + padY * 2;
    final boxRect = Rect.fromLTWH(
      margin,
      height - margin - boxHeight,
      width - margin * 2,
      boxHeight,
    );
    // The black fill, then the thin yellow border.
    final rrect = RRect.fromRectAndRadius(
      boxRect,
      Radius.circular(width * 0.02),
    );
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFF000000));
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = const Color(0xFFFFD21F)
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth,
    );
    // The words, centred in the box.
    painter.paint(
      canvas,
      Offset(
        margin + padX,
        boxRect.top + padY,
      ),
    );
  }

  // The Clean bar template: a solid dark band across the
  // card's bottom quarter, the title in bold white inside
  // it, left-aligned — the quiet, readable card.
  void _drawCleanBar(Canvas canvas, String title, int width, int height) {
    // The band: the card's bottom 26%.
    final bandHeight = height * 0.26;
    final bandTop = height - bandHeight;
    canvas.drawRect(
      Rect.fromLTWH(0, bandTop, width.toDouble(), bandHeight),
      Paint()..color = const Color(0xE6000000),
    );
    // The title's padding inside the band.
    final pad = width * 0.055;
    // The words, fitted to the band, left-aligned in it.
    final painter = _fitText(
      buildSpan: (fontSize) => TextSpan(
        text: title.trim(),
        style: TextStyle(
          fontFamily: 'Inter',
          fontWeight: FontWeight.w700,
          color: const Color(0xFFFFFFFF),
          fontSize: fontSize,
        ),
      ),
      startSize: width * 0.062,
      maxWidth: width - pad * 2,
      maxLines: 3,
      maxHeight: bandHeight - pad,
      align: TextAlign.left,
    );
    // Vertically centred in the band.
    painter.paint(
      canvas,
      Offset(pad, bandTop + (bandHeight - painter.height) / 2),
    );
  }

  // The Big title template: the frame darkened under a
  // translucent black wash, the title large and centred
  // with a soft shadow — the poster card.
  void _drawBigTitle(Canvas canvas, String title, int width, int height) {
    // The darkening wash over the whole frame.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = const Color(0x73000000),
    );
    // The side breathing room.
    final pad = width * 0.07;
    // The words, fitted to the card's middle.
    final painter = _fitText(
      buildSpan: (fontSize) => TextSpan(
        text: title.trim(),
        style: TextStyle(
          fontFamily: 'Inter',
          fontWeight: FontWeight.w700,
          color: const Color(0xFFFFFFFF),
          fontSize: fontSize,
          shadows: const [
            Shadow(
              color: Color(0xAA000000),
              offset: Offset(0, 4),
              blurRadius: 12,
            ),
          ],
        ),
      ),
      startSize: width * 0.095,
      maxWidth: width - pad * 2,
      maxLines: 4,
      maxHeight: height * 0.6,
      align: TextAlign.center,
    );
    // Centred on the card, both ways.
    painter.paint(
      canvas,
      Offset(
        (width - painter.width) / 2,
        (height - painter.height) / 2,
      ),
    );
  }
}
