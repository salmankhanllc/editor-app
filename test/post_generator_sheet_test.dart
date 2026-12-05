// post_generator_sheet_test.dart — WAVE 74: the Post
// Generator sheet, driven the way a user drives it: it
// opens on the generated pack (card preview, YouTube
// words, hashtag chips), switching platforms re-shapes
// the words and re-draws the card, a hand edit survives
// platform switches and title edits, an un-edited text
// re-fills under a new title, Save hands the card to the
// media route and stands its location, Copy puts the
// words on the clipboard — and the no-captions pack says
// plainly that its words came from the title alone.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/post_image_renderer.dart';
import 'package:editor/models/post_pack.dart';
import 'package:editor/ui/app_theme.dart';
import 'package:editor/ui/post_generator_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  // The scratch folder for the stand-in frame/render.
  late Directory dir;

  // A real small PNG on disk: the fake renderer's stand-in
  // (the sheet's preview paints it, like a real render).
  late File frameFile;

  // What the clipboard mock last received (Clipboard.setData).
  String? clipboardText;

  // Draws one small colourful frame PNG into [dir].
  Future<File> drawFrame() async {
    // The offscreen canvas the frame is drawn on.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 64, 36));
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 64, 36),
      Paint()..color = const Color(0xFF2743A6),
    );
    // Finish and rasterise.
    final picture = recorder.endRecording();
    final image = await picture.toImage(64, 36);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    // The PNG file the fakes serve.
    final file = File('${dir.path}/frame.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    return file;
  }

  setUpAll(() async {
    // The scratch folder, removed when the file is done.
    dir = await Directory.systemTemp.createTemp('post_sheet_');
    addTearDown(() => dir.deleteSync(recursive: true));
    frameFile = await drawFrame();
  });

  setUp(() {
    // The clipboard, mocked: setData is recorded, so the
    // Copy test can read what the sheet put there.
    clipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
  });

  // The captioned source most tests open on.
  const captioned = PostSource(
    title: 'Every US Aircraft Used In WWII',
    transcriptLines: [
      'The P51 Mustang changed the air war over Europe',
      'Its Merlin engine gave it the range to escort bombers',
    ],
    durationSeconds: 95,
  );

  // Pumps the sheet over a recording pair of media hands.
  // Answers the records the test asserts on.
  Future<
      ({
        FakePostImageRenderer renderer,
        List<File> saved,
        List<File> shared,
      })> pumpSheet(
    WidgetTester tester, {
    required PostSource source,
    FakePostImageRenderer? renderer,
    File? frame,
    bool withFrame = true,
  }) async {
    // The renderer (the test's own when given).
    final fake = renderer ?? FakePostImageRenderer(frameFile);
    // The media hands' records.
    final saved = <File>[];
    final shared = <File>[];
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: Scaffold(
            body: PostGeneratorSheet(
              source: source,
              frameFile: withFrame ? (frame ?? frameFile) : null,
              renderer: fake,
              // The save hand: record, answer a location.
              onSaveImage: (image) async {
                saved.add(image);
                return 'Pictures/Editor/Editor_Post_20261202_120000.png';
              },
              // The share hand: record only.
              onShareImage: (image) async {
                shared.add(image);
              },
            ),
          ),
        ),
      ),
    );
    // Let the first render land and the preview paint.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return (renderer: fake, saved: saved, shared: shared);
  }

  // The post-text field's current words.
  String textOf(WidgetTester tester) => tester
      .widget<TextField>(find.byKey(const ValueKey<String>('post-gen-text')))
      .controller!
      .text;

  testWidgets('opens on the pack: card, YouTube words, chips, honesty',
      (tester) async {
    // The sheet over the captioned source.
    final rig = await pumpSheet(tester, source: captioned);
    // The sheet and its pieces stand.
    expect(
      find.byKey(const ValueKey<String>('post-generator-sheet')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('post-gen-preview')),
      findsOneWidget,
    );
    // The first draw was asked for: YouTube's size, the
    // Clipper box, the video's own title, the frame.
    expect(rig.renderer.asks, hasLength(1));
    expect(rig.renderer.asks.single.platform, PostPlatform.youtube);
    expect(rig.renderer.asks.single.template, PostTemplate.clipperBox);
    expect(rig.renderer.asks.single.title, captioned.title);
    expect(rig.renderer.asks.single.frameFile, frameFile);
    // The YouTube text: a description carrying the hook.
    expect(textOf(tester), startsWith('Every US Aircraft Used In WWII'));
    expect(textOf(tester), contains('The P51 Mustang changed'));
    expect(textOf(tester), contains('Length: 1:35'));
    // The honesty line names the captions as the source.
    expect(
      find.textContaining('come from your title and this video'),
      findsOneWidget,
    );
    // The hashtag chips stand (the material's own words).
    expect(find.text('#Mustang'), findsWidgets);
    expect(find.text('Hashtags from your words'), findsOneWidget);
  });

  testWidgets('switching platforms re-shapes words and re-draws the card',
      (tester) async {
    // The sheet over the captioned source.
    final rig = await pumpSheet(tester, source: captioned);
    // Choose TikTok.
    await tester.tap(
      find.byKey(const ValueKey<String>('post-gen-platform-tiktok')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // The card was re-drawn at TikTok's size and shape.
    expect(rig.renderer.asks.last.platform, PostPlatform.tiktok);
    final preview = tester.widget<AspectRatio>(
      find.byKey(const ValueKey<String>('post-gen-preview')),
    );
    expect(preview.aspectRatio, closeTo(1080 / 1920, 0.001));
    // The words are TikTok's: one short line, hook + tags.
    final text = textOf(tester);
    expect(text.contains('\n'), isFalse);
    expect(text, startsWith('The P51 Mustang changed'));
    expect(text.length, lessThanOrEqualTo(300));
  });

  testWidgets('a hand edit survives platform switches and title edits',
      (tester) async {
    // The sheet over the captioned source.
    await pumpSheet(tester, source: captioned);
    // Go to TikTok and type over its words.
    await tester.tap(
      find.byKey(const ValueKey<String>('post-gen-platform-tiktok')),
    );
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('post-gen-text')),
    );
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('post-gen-text')),
      'My own words for TikTok',
    );
    await tester.pump();
    // Away to Facebook and back: the edit stands.
    await tester.tap(
      find.byKey(const ValueKey<String>('post-gen-platform-facebook')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('post-gen-platform-tiktok')),
    );
    await tester.pump();
    expect(textOf(tester), 'My own words for TikTok');
    // Edit the title and let the debounce land: the
    // hand-edited TikTok text STILL stands…
    await tester.enterText(
      find.byKey(const ValueKey<String>('post-gen-title')),
      'Mustang: The Fighter',
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(textOf(tester), 'My own words for TikTok');
    // …while the un-edited YouTube text re-filled under
    // the new title.
    final youtubeChip =
        find.byKey(const ValueKey<String>('post-gen-platform-youtube'));
    await tester.ensureVisible(youtubeChip);
    await tester.pump();
    await tester.tap(youtubeChip);
    await tester.pump();
    expect(textOf(tester), startsWith('Mustang: The Fighter'));
    expect(textOf(tester), contains('The P51 Mustang changed'));
  });

  testWidgets('Save hands the card to the media route and stands its place',
      (tester) async {
    // The sheet over the captioned source.
    final rig = await pumpSheet(tester, source: captioned);
    // Scroll the Save button in and tap it.
    final save = find.byKey(const ValueKey<String>('post-gen-save'));
    await tester.ensureVisible(save);
    await tester.pump();
    await tester.tap(save);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // The save hand got the rendered card (the stand-in).
    expect(rig.saved, [frameFile]);
    // Its location stands as the outcome.
    expect(
      find.text(
        'Saved to Pictures/Editor/Editor_Post_20261202_120000.png',
      ),
      findsOneWidget,
    );
    // Share, the same way: the hand got the card and the
    // sheet says the share sheet opened.
    final share = find.byKey(const ValueKey<String>('post-gen-share'));
    await tester.ensureVisible(share);
    await tester.pump();
    await tester.tap(share);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(rig.shared, [frameFile]);
    expect(
      find.textContaining('Share sheet opened'),
      findsOneWidget,
    );
  });

  testWidgets('Copy puts the current words on the clipboard', (tester) async {
    // The sheet over the captioned source.
    await pumpSheet(tester, source: captioned);
    // The words as they stand, for the comparison.
    final words = textOf(tester);
    // Scroll Copy in and tap it.
    final copy = find.byKey(const ValueKey<String>('post-gen-copy'));
    await tester.ensureVisible(copy);
    await tester.pump();
    await tester.tap(copy);
    await tester.pump();
    // The clipboard received exactly the field's words.
    expect(clipboardText, words);
    // The confirmation names the platform.
    expect(
      find.text('Text copied — paste it into YouTube.'),
      findsOneWidget,
    );
  });

  testWidgets('no captions: the pack says its words are the title\u2019s',
      (tester) async {
    // The sheet over a title-only source (no frame either,
    // so the plain-background line stands too).
    await pumpSheet(
      tester,
      source: const PostSource(
        title: 'Every US Aircraft Used In WWII',
        durationSeconds: 95,
      ),
      withFrame: false,
    );
    // The honesty lines, both of them.
    expect(
      find.textContaining('no captions yet, so the words come '
          'from your title only'),
      findsOneWidget,
    );
    expect(
      find.textContaining('card stands on a plain background'),
      findsOneWidget,
    );
    // The YouTube text is the title and its tags — no
    // paragraph, no length line was padded in.
    final text = textOf(tester);
    expect(text, startsWith('Every US Aircraft Used In WWII'));
    expect(text, isNot(contains('Length:')));
    expect(text, contains('#WWII'));
  });

  testWidgets('a failed draw stands its real reason', (tester) async {
    // The sheet over a renderer that refuses.
    await pumpSheet(
      tester,
      source: captioned,
      renderer: FakePostImageRenderer(
        frameFile,
        error: const PostImageException('The card could not be drawn here'),
      ),
    );
    // The reason stands; Save rests (there is no card).
    expect(find.text('The card could not be drawn here'), findsOneWidget);
    final save = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('post-gen-save')),
    );
    expect(save.onPressed, isNull);
  });

  testWidgets('an empty title rests the pack until a title is typed',
      (tester) async {
    // The sheet over a source whose title is blank.
    final rig = await pumpSheet(
      tester,
      source: const PostSource(title: '', durationSeconds: 30),
    );
    // No draw was asked for, and the need-a-title line stands.
    expect(rig.renderer.asks, isEmpty);
    expect(
      find.textContaining('Give your post a title first'),
      findsOneWidget,
    );
    // Type a title: the pack wakes — a draw is asked and
    // the texts fill.
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('post-gen-title')),
    );
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('post-gen-title')),
      'A Fresh Title',
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(rig.renderer.asks, hasLength(1));
    expect(rig.renderer.asks.single.title, 'A Fresh Title');
    expect(textOf(tester), startsWith('A Fresh Title'));
  });
}
