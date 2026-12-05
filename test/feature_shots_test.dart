// feature_shots_test.dart — the owner's review captures
// (sal's standing rule from wave 45: every wave ships
// screenshots of what it added). These are NOT goldens —
// nothing here is compared against a stored image; each test
// drives the real app to the feature's screen and writes a
// PNG into ~/workspace/editor-app/ui-shots/ for the owner to
// look at. The harness follows ui_shots_test.dart's pattern
// (the real Inter font loaded, a drawn frame for the media
// fakes, the review phone size), kept self-contained so this
// file stands on its own.
//
// Captures in this file:
//   wave-45-camera-move.png    — the Photo to Video sheet
//                                with the Camera move choices.
//   wave-44-missing-files.png  — the editor open on a project
//                                with missing files, its
//                                notice standing (wave 44's
//                                shot, owed when it shipped).
//   wave-46-first-video-home.png — Home with an empty
//                                library: the Make your first
//                                video card standing.
//   wave-46-first-video-step.png — the editor on the empty
//                                first project, its step 1
//                                line under the status line.
//   wave-47-photo-edits.png    — the photo editor's Edits
//                                list, one step's eye shut.
//   wave-32-captions.png       — the Captions panel with a
//                                written caption (wave 32's
//                                shot, owed when it shipped).
//   wave-37-custom-move.png    — the Text panel's own-move
//                                key list (wave 37's shot).
//   wave-39-my-stickers.png    — the Sticker panel's My
//                                Stickers shelf, a sticker
//                                chosen (wave 39's shot).
//   wave-42-batch-photos.png   — the photo editor's Batch
//                                panel after a run (wave 42's
//                                shot).
//   wave-43-overlay-free-place.png — the Overlay panel's
//                                Across/Down free-place
//                                sliders (wave 43's shot).
//   wave-48-takes.png          — the Takes screen with two
//                                takes listed (wave 48).
//   wave-49-overlay-mix.png    — the Overlay panel's Mix
//                                row, Multiply chosen
//                                (wave 49).
//   wave-50-polish.png         — the Polish confirm sheet
//                                over the Filters panel: the
//                                change list and the replace
//                                line standing (wave 50).
//   wave-51-my-setups.png      — the Filters panel's My
//                                Setups shelf with two saved
//                                setups standing (wave 51).
//   wave-52-overlay-move.png   — the Overlay panel's Move
//                                row with a hand-built move
//                                standing (wave 52).
//   wave-53-reverse.png        — the Trim panel's Play
//                                backwards switch standing
//                                ON (wave 53).
//   wave-54-video-sound.png    — the Audio panel's music
//                                row worded "Sound from:"
//                                for a video whose sound is
//                                the music (wave 54).
//   wave-55-freeze.png         — the Trim panel's Freeze
//                                the ending chips with 3s
//                                chosen (wave 55).
//   wave-56-compare-video.png  — the Filters panel's
//                                Before/After compare strip
//                                mid-hold: the plain frame on
//                                show under its Original tag
//                                (wave 56).
//   wave-56-compare-photo.png  — the photo editor's preview
//                                mid-hold: the all-rested
//                                original under its tag, the
//                                title rested away (wave 56).
//   wave-57-replace-clip.png   — the Trim panel's Replace
//                                row after a swap onto a
//                                shorter video: the pulled-in
//                                outcome line standing under
//                                the button (wave 57).
//   wave-58-save-frame.png     — the Filters panel's Save
//                                this frame as a photo button
//                                under the compare strip, its
//                                "Saved to Pictures." line
//                                standing (wave 58).
//   wave-59-library-search.png — the Library with four
//                                projects, "beach" typed in
//                                the search field: the two
//                                Beach projects standing,
//                                sorted Name A–Z (wave 59).
//   wave-60-clip-fades.png     — the Audio panel's Sound
//                                Fades rows with 1s chosen
//                                on both ends (wave 60).
//   wave-61-copy-clip.png      — the editor after a Copy
//                                tap: two identical timeline
//                                cards standing together, the
//                                total doubled, the Trim
//                                panel's Copy row (wave 61).
//   wave-62-photo-frame.png    — the photo editor's Frame
//                                panel open, a Medium white
//                                border standing on the
//                                preview (wave 62).
//   wave-63-clipper.png        — the Clipper screen's
//                                confirm card over the fake
//                                source's fetched stream:
//                                picture, title, length and
//                                the exact file to download
//                                (wave 63).
//   wave-64-loud-moments.png   — the Audio panel's Loud
//                                moments list after a scan:
//                                two moments standing with
//                                their starts, lengths and
//                                heights over the clip's
//                                usual loudness (wave 64).
//   wave-65-clipper-pro.png    — the Clipper screen in
//                                its professional dress:
//                                branded header, filled
//                                link field with Paste,
//                                the elevated confirm card
//                                with its duration badge,
//                                play badge, channel avatar
//                                and spec chips (wave 65).
//   wave-66-clipper-quality.png — the Clipper confirm
//                                card's quality picker:
//                                the 1080p MP4 pair standing
//                                selected (the tallest) over
//                                the 720p and 360p rows,
//                                the spec chips speaking for
//                                the pair (wave 66).
//   wave-67-layout.png         — the Layout setup sheet
//                                over the Trim panel: the
//                                clip's frame with the yellow
//                                facecam box standing at the
//                                streamer corner (wave 67).
//   wave-67-clipper-title.png  — the Text panel with the
//                                Clipper title style applied:
//                                its Styles tile renders the
//                                real heading sample — Anton
//                                capitals on the bordered
//                                black box (wave 67).
//   wave-68-auto-captions.png  — the Auto captions sheet
//                                over the Captions panel: the
//                                on-phone promise, the
//                                selected clip, the language
//                                picker and Start (wave 68).
//   wave-68-caption-style.png  — a preview frame wearing a
//                                Clipper caption: the real
//                                renderer's PNG — Montserrat
//                                Black capitals, white with a
//                                black outline, the spoken
//                                word yellow (wave 68).
//   wave-69-export-name.png    — the Export panel's File
//                                name field holding a typed
//                                name ("My First Reel") with
//                                its ".mp4" suffix standing
//                                outside the text, the
//                                success line below naming
//                                the file it saved (wave 69).
//   wave-70-sfx-library.png    — the Sound effects library
//                                sheet open on the Fun shelf:
//                                the search field standing,
//                                the shelf chips, and the
//                                effects with their lengths
//                                (wave 70).
//   hotfix-download-progress.png — the Clipper screen
//                                mid-download after the
//                                download hotfix: the bar
//                                standing at 50% with its
//                                percentage and the Cancel
//                                download button under it
//                                (Dec 2026 hotfix).
//   wave-72-teleprompter.png   — the Teleprompter record
//                                view mid-read: the fake
//                                camera's stand-in preview,
//                                the script band scrolled a
//                                few lines in with the
//                                reading line lit, the
//                                recording light and clock
//                                standing, and the speed /
//                                size steppers with the
//                                stop button below
//                                (wave 72).
//   wave-73-person-cutout.png  — the Person Cutout sheet
//                                open over the clip's frame:
//                                the Colour background
//                                chosen with its swatches
//                                standing, the honesty intro
//                                and the printed limits
//                                under it, and the Make
//                                button below (wave 73).
//   wave-74-post-generator.png — the Post Generator sheet
//                                over the Export panel after
//                                an export: the title field
//                                holding the project's
//                                title, the platform chips
//                                with YouTube chosen, the
//                                card style chips, and the
//                                card preview standing at
//                                the platform's shape
//                                (wave 74).
//   wave-75-perfect-cuts.png   — the Perfect Cuts sheet
//                                over the Audio panel after
//                                a review: the suggested
//                                cuts standing ticked — a
//                                repeated line, an
//                                unfinished try and a
//                                pause, each with the
//                                words it rests on — and
//                                the before/after line
//                                above the Apply button
//                                (wave 75).
//   wave-76-auto-sfx.png       — the Auto SFX sheet over
//                                the Audio panel after a
//                                review: the suggested
//                                sounds standing ticked —
//                                a Pop on a caption word,
//                                an Impact Boom on each
//                                clip's loudest moment, a
//                                Whoosh on the cut and a
//                                Ding on a question line,
//                                each with its evidence —
//                                and the will-be-placed
//                                line above the Place
//                                button (wave 76).
//   wave-77-ask.png            — the Ask sheet over the
//                                editor: "remove the
//                                pauses" typed, and the
//                                confirm card standing —
//                                the picked tool named in
//                                words (Perfect Cuts,
//                                with its list-first
//                                promise) above the Do
//                                it button, the quick
//                                chips above the card
//                                and the command list
//                                below (wave 77).
//   wave-78-stickers.png       — the Animated Stickers
//                                studio over the editor:
//                                "WAIT FOR IT" typed in
//                                the Your words shelf,
//                                the Pop style chosen, and
//                                the words playing on the
//                                stage in the app yellow
//                                above the style chips —
//                                stickers the app draws
//                                itself from the user's
//                                own words (wave 78).
//   wave-79-3d-photo-scene.png — the 3D Photo Scene
//                                sheet over the editor:
//                                the clip's frame on the
//                                stage with the camera's
//                                view box drawn over it,
//                                the Golden Hour style
//                                chosen (its camera, sweep
//                                light and warm look set
//                                into the real controls
//                                below), the person found
//                                and Depth & Focus
//                                standing ready, and the
//                                printed limits (wave 79).
//   wave-80-playcut-clips.png  — the Make Clips sheet
//                                over the editor: the
//                                moment list standing
//                                after Find — three
//                                moments with their
//                                thumbnails, spans,
//                                scores and their own
//                                spoken words as titles
//                                in the editable fields,
//                                all ticked, the honesty
//                                line (loudness + speech
//                                on this phone, no AI)
//                                printed at the top, and
//                                the Make button waiting
//                                — nothing rendered yet
//                                (wave 80).
//   wave-81-direct-clips-fix.png — the same sheet after
//                                wave 81's fix, standing
//                                in sal's real phone
//                                situation: the phone
//                                could not listen (the
//                                listener note in the
//                                open), the video is
//                                evenly loud, and the
//                                list is the Tier 2
//                                loudest-parts fallback —
//                                the evenly-loud line
//                                printed, wordless rows
//                                wearing their loudness-
//                                only labels and modest
//                                +3 dB facts (wave 81).

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:editor/engine/direct_clip_session.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/title_png.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/main.dart';
import 'package:editor/ui/clipper_screen.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/models/audio_settings.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/fix_settings.dart';
import 'package:editor/models/motion_track.dart';
import 'package:editor/models/overlay_settings.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/photo_frame.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/prompter_script.dart';
import 'package:editor/models/saved_setup.dart';
import 'package:editor/models/silence_range.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/state/editor_state.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/storage/prompter_scripts_store.dart';
import 'package:editor/storage/setups_store.dart';
import 'package:editor/ui/app_theme.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:editor/ui/photo_editor_screen.dart';
import 'package:editor/ui/project_takes_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// The folder holding this file's generated media (the drawn
// frame the fakes serve, and the fake renders' home).
late final Directory shotDir;

// The drawn frame handed to the fake thumbnail/preview
// services — and picked as the photo in the Photo to Video
// capture (it is a real PNG, so the door's size decode works).
late final File frameFile;

// The drawn PLAIN frame (wave 56): a muted, desaturated twin
// of the frame above — the "original" the compare fakes hand
// back while a hold stands, so the captures show the swap.
late final File plainFrameFile;

// The drawn FRAMED frame (wave 62): the colourful frame with
// a white border ring drawn around it — the picture the
// preview fake hands back for a framed edit, so the capture
// shows the border standing on the preview.
late final File framedFrameFile;

// Loads the bundled Inter weights and the Material Icons font
// into the test engine, so captures show the app's real type
// and glyphs instead of the test font's boxes (the ui_shots
// harness, copied).
Future<void> loadDesignFonts() async {
  // Inter: the four bundled weights, under their family name.
  final inter = FontLoader('Inter');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
  }
  await inter.load();
  // Anton (wave 67): the Clipper title style's face, so its
  // Styles-tile sample renders in the real letters.
  final anton = FontLoader('Anton');
  anton.addFont(rootBundle.load('assets/fonts/Anton-Regular.ttf'));
  await anton.load();
  // Montserrat (wave 68): the Clipper caption style's face,
  // so its preview-frame capture renders in the real letters.
  final montserrat = FontLoader('Montserrat');
  montserrat.addFont(
    rootBundle.load('assets/fonts/Montserrat-Black.ttf'),
  );
  await montserrat.load();
  // Material Icons: the font behind every Icons.* glyph.
  final icons = FontLoader('MaterialIcons');
  icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

// Draws one colourful 640x360 frame (gradient, circles, a
// white band) and writes it as a PNG the fake services can
// hand back (the ui_shots harness, copied).
Future<File> drawFrameFile() async {
  // The offscreen canvas the frame is drawn on.
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 640, 360));
  // The base gradient: deep blue into teal.
  final base = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(0, 0),
      const Offset(640, 360),
      const [Color(0xFF2743A6), Color(0xFF0E7C86)],
    );
  canvas.drawRect(const Rect.fromLTWH(0, 0, 640, 360), base);
  // A warm sun disc, top right.
  canvas.drawCircle(
    const Offset(520, 90),
    56,
    Paint()..color = const Color(0xFFFFB74D),
  );
  // A coral hill band along the bottom.
  canvas.drawCircle(
    const Offset(120, 390),
    190,
    Paint()..color = const Color(0xFFE86A5E),
  );
  // A soft white card in the middle, like a subject in frame.
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(230, 110, 180, 140),
      const Radius.circular(18),
    ),
    Paint()..color = const Color(0xFFF5F5F7),
  );
  // Finish the drawing and rasterise it.
  final picture = recorder.endRecording();
  final image = await picture.toImage(640, 360);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  // The PNG file the fakes will serve.
  final file = File('${shotDir.path}/frame.png');
  await file.writeAsBytes(bytes!.buffer.asUint8List());
  return file;
}

// Draws the plain twin of the frame above (wave 56): the same
// composition in flat, desaturated greys — no sun, no coral —
// so a compare capture reads at a glance as "the same picture
// with nothing on it".
Future<File> drawPlainFrameFile() async {
  // The offscreen canvas the frame is drawn on.
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 640, 360));
  // The base gradient: flat blue-grey into grey.
  final base = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(0, 0),
      const Offset(640, 360),
      const [Color(0xFF5A6472), Color(0xFF7A8288)],
    );
  canvas.drawRect(const Rect.fromLTWH(0, 0, 640, 360), base);
  // A pale grey disc where the sun stood.
  canvas.drawCircle(
    const Offset(520, 90),
    56,
    Paint()..color = const Color(0xFFB9BEC4),
  );
  // A dull grey hill band along the bottom.
  canvas.drawCircle(
    const Offset(120, 390),
    190,
    Paint()..color = const Color(0xFF666C74),
  );
  // The same white card in the middle.
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(230, 110, 180, 140),
      const Radius.circular(18),
    ),
    Paint()..color = const Color(0xFFD8D8DA),
  );
  // Finish the drawing and rasterise it.
  final picture = recorder.endRecording();
  final image = await picture.toImage(640, 360);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  // The PNG file the compare fakes will serve.
  final file = File('${shotDir.path}/frame-plain.png');
  await file.writeAsBytes(bytes!.buffer.asUint8List());
  return file;
}

// Draws the FRAMED twin of the colourful frame (wave 62): the
// same composition with a white border ring around it — what
// the real builder's pad leaves around a framed photo — so
// the wave-62 capture's preview shows the border standing.
Future<File> drawFramedFrameFile() async {
  // The offscreen canvas the frame is drawn on.
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 640, 360));
  // The base gradient: deep blue into teal.
  final base = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(0, 0),
      const Offset(640, 360),
      const [Color(0xFF2743A6), Color(0xFF0E7C86)],
    );
  canvas.drawRect(const Rect.fromLTWH(0, 0, 640, 360), base);
  // A warm sun disc, top right.
  canvas.drawCircle(
    const Offset(520, 90),
    56,
    Paint()..color = const Color(0xFFFFB74D),
  );
  // A coral hill band along the bottom.
  canvas.drawCircle(
    const Offset(120, 390),
    190,
    Paint()..color = const Color(0xFFE86A5E),
  );
  // A soft white card in the middle, like a subject in frame.
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(230, 110, 180, 140),
      const Radius.circular(18),
    ),
    Paint()..color = const Color(0xFFF5F5F7),
  );
  // The border ring: a thick white stroke centred on the
  // canvas edge, so half its width (18 px) stands inside the
  // picture — the drawn twin of a Medium white frame.
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 640, 360),
    Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 36,
  );
  // Finish the drawing and rasterise it.
  final picture = recorder.endRecording();
  final image = await picture.toImage(640, 360);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  // The PNG file the wave-62 fake will serve.
  final file = File('${shotDir.path}/frame-framed.png');
  await file.writeAsBytes(bytes!.buffer.asUint8List());
  return file;
}

// Steps out of the fake-async zone (runAsync) and pumps while
// polling until [condition] holds — the photo-video flow
// test's pattern, for flows that do real disk work.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int tries = 160,
}) async {
  // Poll inside runAsync, where real futures can complete.
  await tester.runAsync(() async {
    for (var i = 0; i < tries; i++) {
      // Let the tree paint whatever the flow produced so far.
      await tester.pump(const Duration(milliseconds: 50));
      if (condition()) return;
      // A real breath for the disk work to run in.
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });
  // One last plain pump for the final state.
  await tester.pump();
}

// True when [finder] currently matches anything.
bool found(Finder finder) => finder.evaluate().isNotEmpty;

// Gives the engine real time to decode the frame PNG (image
// decoding is real-async work the fake test clock cannot do),
// then paints the decoded pictures (the ui_shots harness,
// copied).
Future<void> letImagesDecode(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pump();
}

// Pumps a fixed stretch of frames instead of pumpAndSettle:
// the seeded editor's preview spinner never settles, so the
// captures settle by hand (the panel tests' own shape).
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// Gives the engine's image codecs a fixed stretch of REAL
// time with frames pumped through it (wave 56): a freshly
// swapped-in picture (a compare hold's plain frame, a tile's
// first paint) decodes only while real time passes — the
// fake-async pumps and the short decode wait above cannot
// advance it, as the wave-56 captures proved (their pictures
// stood black until this poll ran).
Future<void> letPicturesPaint(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });
  await tester.pump();
}

// The Scrollable inside the video tool line.
Finder videoToolLineScrollable() => find.descendant(
      of: find.byKey(const ValueKey<String>('tool-line')),
      matching: find.byType(Scrollable),
    );

// One tool's label inside the video tool line (panels carry
// their own copies of the same words).
Finder videoToolLabel(String label) => find.descendant(
      of: find.byKey(const ValueKey<String>('tool-line')),
      matching: find.text(label),
    );

// Opens a video tool from the tool line: slide the label
// into view, tap it, let the panel build.
Future<void> openVideoTool(WidgetTester tester, String label) async {
  await tester.scrollUntilVisible(
    videoToolLabel(label),
    120,
    scrollable: videoToolLineScrollable(),
  );
  await tester.ensureVisible(videoToolLabel(label));
  await tester.pump();
  await tester.tap(videoToolLabel(label));
  await pumpFrames(tester);
}

// Scrolls inside the named video panel until [finder] shows.
Future<void> revealInVideoPanel(
  WidgetTester tester,
  String panelScrollKey,
  Finder finder,
) async {
  final scrollable = find
      .descendant(
        of: find.byKey(ValueKey<String>(panelScrollKey)),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(finder, 80, scrollable: scrollable);
  await tester.ensureVisible(finder);
  await pumpFrames(tester);
}

// A one-clip editor state: the seeded state the video
// captures open on (a ten-second clip, nothing else done).
EditorState oneClipState() {
  final state = EditorState();
  state.addClips([
    state.makeClip(
      sourcePath: '/media/clip.mp4',
      fileName: 'clip.mp4',
      sourceDuration: const Duration(seconds: 10),
      sourceWidth: 1280,
      sourceHeight: 720,
    ),
  ]);
  return state;
}

// Captures the whole app surface to ~/workspace/editor-app/
// ui-shots/[fileName] — the review copy the owner reads. The
// test working folder is the package root, so the shots
// folder is its sibling.
Future<void> captureApp(WidgetTester tester, String fileName) async {
  // The app's root element, captured the way the golden
  // machinery captures it — but written straight to the
  // review folder, never compared.
  final element = find.byType(MaterialApp).evaluate().single;
  // The capture, the PNG encode and the file write all run
  // inside runAsync: they are engine/disk work, whose futures
  // never complete in the widget test's fake-async zone (the
  // hang this shape avoids — the flow tests' disk work rides
  // runAsync for the same reason).
  final out = File('${Directory.current.path}/../ui-shots/$fileName');
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    // The review folder (created if a fresh checkout lacks it).
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  // The capture really landed and is a real picture's size.
  expect(out.lengthSync(), greaterThan(10000),
      reason: '$fileName should be a real screenshot, not a stub');
}

// Sets the review phone's size (390x844 logical at 2x), the
// ui_shots captures' surface.
void useReviewPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(780, 1688);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  // The binding must exist before rootBundle and FontLoader run.
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // This file's scratch folder, removed when the file is done.
    shotDir = await Directory.systemTemp.createTemp('editor_fshots_');
    addTearDown(() => shotDir.deleteSync(recursive: true));
    // Real fonts first (the drawn frame does not need them, but
    // every capture below does).
    await loadDesignFonts();
    // The shared frame for thumbnails and filter previews.
    frameFile = await drawFrameFile();
    // Its plain twin, for the wave-56 compare captures.
    plainFrameFile = await drawPlainFrameFile();
    // Its framed twin, for the wave-62 capture.
    framedFrameFile = await drawFramedFrameFile();
  });

  testWidgets('capture: the Photo to Video Camera move choices',
      (tester) async {
    // The review phone.
    useReviewPhone(tester);

    // The real app over the fake store and media services,
    // with the Photo to Video seams answering the drawn frame
    // as the picked photo.
    await tester.pumpWidget(EditorApp(
      keyValueStore: MemoryKeyValueStore(),
      thumbnailService: FakeThumbnailService([frameFile]),
      filterPreviewService: FakeFilterPreviewService(frameFile),
      photoVideoService: FakePhotoToVideoService(shotDir),
      photoVideoPicker: () async => frameFile.path,
    ));
    await tester.pumpAndSettle();

    // Open the door: the sheet arrives after the photo's size
    // is decoded from the real file — real disk work, so poll
    // for the sheet (the flow test's pattern). The door is
    // scrolled into view first: since wave 46 the first-video
    // card stands above the doors on an empty library, and
    // the Photo to Video door can sit at the fold.
    await tester.ensureVisible(
      find.byKey(const ValueKey('home-photo-to-video')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-photo-to-video')));
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey('photo-video-make'))),
    );
    // The wave-45 section stands on the sheet.
    expect(find.text('Camera move'), findsOneWidget);

    // Frame the section: scroll the sheet so the Camera move
    // heading and its chips are in view, and choose Pan right
    // so the capture shows a move picked, the way a user
    // would leave the sheet.
    await tester.ensureVisible(find.text('Camera move'));
    await tester.pumpAndSettle();
    final panRight =
        find.byKey(const ValueKey('photo-video-movement-panRight'));
    await tester.ensureVisible(panRight);
    await tester.pumpAndSettle();
    await tester.tap(panRight);
    await tester.pumpAndSettle();
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-45-camera-move.png');
  });

  testWidgets('capture: the missing-files notice on open', (tester) async {
    // The review phone.
    useReviewPhone(tester);

    // The seeded project (the missing-files notice test's
    // seed): two clips — the second's file gone — plus a
    // music file that is gone too.
    final state = EditorState();
    final present = state.makeClip(
      sourcePath: '/media/present.mp4',
      fileName: 'present.mp4',
      sourceDuration: const Duration(seconds: 10),
      sourceWidth: 1280,
      sourceHeight: 720,
    );
    final gone = state.makeClip(
      sourcePath: '/media/gone.mp4',
      fileName: 'gone.mp4',
      sourceDuration: const Duration(seconds: 10),
      sourceWidth: 1280,
      sourceHeight: 720,
    );
    state.addClips([present, gone]);
    state.setMusic('/media/gone-song.mp3', 'gone-song.mp3');

    // The editor pumped the way the shell pushes it: wrapped
    // in the dark editor theme, with the fake engine. Only
    // the first clip's file is on the phone.
    await tester.pumpWidget(
      MaterialApp(
        // No debug banner ribbon — the real app turns it off
        // too, and the ribbon is not part of the design.
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService: FakeFilterPreviewService(frameFile),
            fileExists: (path) => path == '/media/present.mp4',
          ),
        ),
      ),
    );
    // Bounded pumps, not pumpAndSettle: the preview spinner
    // animates forever on the fake clips (the notice test's
    // pattern); the open-time check lands within these.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // The notice stands, naming both gaps.
    expect(
      find.byKey(const ValueKey<String>('missing-files-notice')),
      findsOneWidget,
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-44-missing-files.png');
  });

  testWidgets('capture: the Make your first video card on Home',
      (tester) async {
    // The review phone.
    useReviewPhone(tester);

    // The real app over an EMPTY store — a brand-new user's
    // Home, where the first-video card stands (wave 46).
    await tester.pumpWidget(EditorApp(
      keyValueStore: MemoryKeyValueStore(),
      thumbnailService: FakeThumbnailService([frameFile]),
      filterPreviewService: FakeFilterPreviewService(frameFile),
    ));
    await tester.pumpAndSettle();

    // The card stands with its three steps and Start button.
    expect(
      find.byKey(const ValueKey<String>('home-first-video-card')),
      findsOneWidget,
    );
    expect(find.text('Add your clips'), findsOneWidget);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-46-first-video-home.png');
  });

  testWidgets('capture: the first-video step line in the editor',
      (tester) async {
    // The review phone.
    useReviewPhone(tester);

    // A store whose library holds exactly ONE project — the
    // first-project condition the step line speaks under.
    final kv = MemoryKeyValueStore();
    await ProjectLibrary(kv).create(
      name: 'My Project',
      project: Project.empty(),
    );

    // The editor pumped the way the shell pushes it: wrapped
    // in the dark editor theme, an empty first project, the
    // fake media services, and every file present (so the
    // wave-44 notice stays out of this capture).
    await tester.pumpWidget(
      MaterialApp(
        // No debug banner ribbon — the real app turns it off
        // too, and the ribbon is not part of the design.
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: EditorState(),
            keyValueStore: kv,
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService: FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    // Poll until the guide load lands and the step line
    // stands — the load is async over the store (the flow
    // tests' polling pattern).
    await pumpUntil(
      tester,
      () => found(
        find.byKey(const ValueKey<String>('first-video-guide-line')),
      ),
      tries: 40,
    );
    // Step 1 stands, in its exact words.
    expect(
      find.byKey(const ValueKey<String>('first-video-guide-line')),
      findsOneWidget,
    );
    expect(
      find.text(
          'Step 1 — add your clips with the Add Video button below.'),
      findsOneWidget,
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-46-first-video-step.png');
  });

  testWidgets('capture: the photo Edits list, one eye shut',
      (tester) async {
    useReviewPhone(tester);
    // An edit with four steps: a grade, a brightness (its eye
    // SHUT — the row stands dimmed), a title and a sticker.
    // The photo screen opens the way the shell pushes it, in
    // the dark theme, on the drawn frame.
    final edit = PhotoEdit(
      sourcePath: frameFile.path,
      sourceWidth: 640,
      sourceHeight: 360,
      filter: const FilterSettings(
        preset: VideoFilterPreset.goldenHour,
        brightness: 0.1,
      ),
      title: const TitleSettings(text: 'Beach Day'),
      sticker: const StickerSettings(emoji: '🔥'),
      disabledSteps: const {PhotoEditStep.brightness},
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: PhotoEditorScreen(
            initialEdit: edit,
            keyValueStore: MemoryKeyValueStore(),
            previewService: FakePhotoPreviewService(frameFile),
            runner: FakeFfmpegRunner(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Open the Edits tool from the photo tool line (the
    // photo tests' openTool shape: scroll, settle the label
    // fully into view, then tap).
    final editsLabel = find.descendant(
      of: find.byKey(const ValueKey<String>('photo-tool-line')),
      matching: find.text('Edits'),
    );
    await tester.scrollUntilVisible(
      editsLabel,
      60,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey<String>('photo-tool-line')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(editsLabel);
    await tester.pump();
    await tester.tap(editsLabel);
    await tester.pumpAndSettle();
    // The list stands: four rows, exactly one eye shut.
    expect(find.text('Filter: Golden Hour'), findsOneWidget);
    expect(find.text('Brightness +10'), findsOneWidget);
    expect(find.byIcon(Icons.visibility_off), findsOneWidget);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-47-photo-edits.png');
  });

  testWidgets('capture: the Captions panel with a written '
      'caption', (tester) async {
    useReviewPhone(tester);
    // A clip with captions ON and one line already written.
    final state = oneClipState();
    state.setCaptions(
      const CaptionSettings(
        enabled: true,
        lines: [
          CaptionLine(
            startSeconds: 0,
            endSeconds: 2,
            text: 'Hello world',
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Captions');
    // The written line stands in the panel.
    expect(find.text('Hello world'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('caption-row-0')),
      findsOneWidget,
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-32-captions.png');
  });

  testWidgets('capture: the Text panel\'s own-move key list',
      (tester) async {
    useReviewPhone(tester);
    // A title carrying a hand-built move (wave 37's seed: two
    // keys at the top, whole video).
    final state = oneClipState();
    state.setTitle(
      TitleSettings(
        text: 'Hello',
        motion: customMoveSeed(
          position: TitlePosition.top,
          windowSeconds: 10,
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Text');
    // Bring the Custom move section into view; unfold the
    // key list when it starts folded.
    final seedButton =
        find.byKey(const ValueKey<String>('title-custom-move'));
    await revealInVideoPanel(tester, 'text-panel-scroll', seedButton);
    expect(find.text('Your own move — 2 keys.'), findsOneWidget);
    if (!found(find.byKey(
        const ValueKey<String>('title-custom-key-0')))) {
      await tester.tap(seedButton);
      await pumpFrames(tester);
    }
    expect(
      find.byKey(const ValueKey<String>('title-custom-key-0')),
      findsOneWidget,
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-37-custom-move.png');
  });

  testWidgets('capture: the My Stickers shelf, a sticker '
      'chosen', (tester) async {
    useReviewPhone(tester);
    // The shelf holds the drawn frame as the user's own
    // sticker (wave 39's fake store).
    final state = oneClipState();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
            myStickersStore: FakeMyStickersStore([frameFile.path]),
            stickerImagePicker: () async =>
                (path: frameFile.path, name: 'frame.png'),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Sticker');
    // The shelf stands with its sticker; choose it, so the
    // shot shows the shelf in use.
    final tile = find.byKey(
      ValueKey<String>('my-sticker-${frameFile.path}'),
    );
    await revealInVideoPanel(tester, 'sticker-panel-scroll', tile);
    await tester.tap(tile);
    await pumpFrames(tester);
    expect(state.project.sticker.imagePath, frameFile.path);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-39-my-stickers.png');
  });

  testWidgets('capture: the Batch panel after a run',
      (tester) async {
    useReviewPhone(tester);
    // The Gallery channel, mocked for this capture: the
    // batch's saves land in the album, like the real side.
    const channel = MethodChannel('editor/media');
    final messenger = TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'saveImageToGallery') {
        final args = call.arguments as Map;
        return 'Pictures/Editor/${args['name']}';
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(channel, null),
    );
    // A graded edit on the drawn frame, applied to the same
    // frame twice through the batch door.
    final edit = PhotoEdit(
      sourcePath: frameFile.path,
      sourceWidth: 640,
      sourceHeight: 360,
      filter: const FilterSettings(preset: VideoFilterPreset.warm),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: PhotoEditorScreen(
            initialEdit: edit,
            keyValueStore: MemoryKeyValueStore(),
            previewService: FakePhotoPreviewService(frameFile),
            runner: FakeFfmpegRunner(),
            manyPhotosPicker: () async =>
                [frameFile.path, frameFile.path],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Run the batch (the tap starts real async work, so it
    // rides in runAsync), then poll for the summary.
    await tester.runAsync(() async {
      await tester.tap(
        find.byKey(
          const ValueKey<String>('use-edit-on-many-photos'),
        ),
      );
    });
    await pumpUntil(
      tester,
      () => found(
        find.byKey(const ValueKey<String>('batch-summary')),
      ),
      tries: 40,
    );
    expect(find.text('Done — 2 saved.'), findsOneWidget);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-42-batch-photos.png');
  });

  testWidgets('capture: the Overlay panel\'s free-place '
      'sliders', (tester) async {
    useReviewPhone(tester);
    // An overlay already placed by hand (30% across, 70%
    // down): the panel opens on the Free place choice with
    // its two sliders standing.
    final state = oneClipState();
    state.setOverlay(
      const OverlaySettings(
        enabled: true,
        sourcePath: '/media/overlay.mp4',
        freeX: 0.3,
        freeY: 0.7,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Overlay');
    // Bring the free place into view: the line speaks the
    // place, and the Across slider stands under it.
    await revealInVideoPanel(
      tester,
      'overlay-panel-scroll',
      find.byKey(const ValueKey<String>('overlay-free-x')),
    );
    expect(find.textContaining('Free place — '), findsOneWidget);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-43-overlay-free-place.png');
  });

  testWidgets('capture: the Overlay panel\'s Mix row with '
      'Multiply chosen', (tester) async {
    useReviewPhone(tester);
    // An overlay already placed, with Multiply chosen as
    // its mix: the panel opens on the shaping rows with the
    // Mix row standing among them.
    final state = oneClipState();
    state.setOverlay(
      const OverlaySettings(
        enabled: true,
        sourcePath: '/media/overlay.mp4',
        blend: OverlayBlend.multiply,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Overlay');
    // Bring the Mix row into view: its heading and the
    // three choices, Multiply the chosen one.
    await revealInVideoPanel(
      tester,
      'overlay-panel-scroll',
      find.byKey(const ValueKey<String>('overlay-blend')),
    );
    expect(find.text('How it mixes'), findsOneWidget);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-49-overlay-mix.png');
  });

  testWidgets('capture: the Overlay panel\'s Move row with '
      'a hand-built move standing', (tester) async {
    useReviewPhone(tester);
    // An overlay already placed, carrying a hand-built
    // move: from its bottom-right rest to the top-left
    // across the clip — the panel opens with the Move row
    // standing and the move's own key list under it.
    final state = oneClipState();
    state.setOverlay(
      const OverlaySettings(
        enabled: true,
        sourcePath: '/media/overlay.mp4',
        motion: MotionTrack(
          custom: true,
          keys: [
            MotionKey(t: 0, x: 0.88, y: 0.88, scale: 1),
            MotionKey(t: 10, x: 0.12, y: 0.12, scale: 1),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Overlay');
    // Bring the Move row into view: its heading, the named
    // moves, and the hand-built move's key list under them.
    await revealInVideoPanel(
      tester,
      'overlay-panel-scroll',
      find.text('Move'),
    );
    expect(find.text('Move'), findsOneWidget);
    expect(find.text('Your own move — 2 keys.'), findsOneWidget);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-52-overlay-move.png');
  });

  testWidgets('capture: the Takes screen with two takes listed',
      (tester) async {
    // The review phone.
    useReviewPhone(tester);

    // The seeded library: one project ('Beach Trip', one clip)
    // with two takes kept — the first of the one-clip version,
    // the second of a two-clip version, so the rows' facts
    // differ. The clips point at the drawn frame file: a real
    // file on disk, so the takes' lenient decode keeps them
    // and the editor's open-time check finds nothing missing.
    final kv = MemoryKeyValueStore();
    final library = ProjectLibrary(kv);
    // One clip, ten seconds, standing in the drawn frame.
    Clip frameClip(String id, int seconds) => Clip(
          id: id,
          sourcePath: frameFile.path,
          fileName: 'frame.png',
          sourceDuration: Duration(seconds: seconds),
          trimStart: Duration.zero,
          trimEnd: Duration(seconds: seconds),
        );
    final summary = await library.create(
      name: 'Beach Trip',
      project: Project(clips: [frameClip('clip-1', 10)]),
    );
    await library.saveTake(
      summary.id,
      projectJson: Project(clips: [frameClip('clip-1', 10)]).toJson(),
      savedAt: DateTime(2026, 11, 30, 9, 15),
    );
    await library.saveTake(
      summary.id,
      projectJson: Project(
        clips: [frameClip('clip-1', 10), frameClip('clip-2', 5)],
      ).toJson(),
      savedAt: DateTime(2026, 11, 30, 10, 2),
    );

    // The real app over the seeded store: the capture goes
    // the user's own way — Home's recents open the project in
    // the editor (the shell hands it its library id, so the
    // header carries its Takes button), and the button opens
    // the Takes screen. The app's own theme wraps both worlds,
    // so the screen renders in its real type.
    await tester.pumpWidget(EditorApp(
      keyValueStore: kv,
      thumbnailService: FakeThumbnailService([frameFile]),
      filterPreviewService: FakeFilterPreviewService(frameFile),
    ));
    await tester.pumpAndSettle();

    // Open the project from Home's recents row.
    await tester.ensureVisible(find.text('Beach Trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beach Trip'));
    // Bounded pumps, not pumpAndSettle: the editor's preview
    // spinner never settles on the fake clips.
    await pumpFrames(tester);
    expect(find.byType(HomeScreen), findsOneWidget);

    // Open the Takes screen from the header button and poll
    // until its list stands (its load is async over the store).
    await tester.tap(
      find.byKey(const ValueKey<String>('header-takes')),
    );
    await pumpUntil(
      tester,
      () => found(find.byType(ProjectTakesScreen)) &&
          found(find.text('Take 2')),
      tries: 40,
    );
    // The screen is in the tree from the first frame of its
    // slide-in; let the transition finish so the capture shows
    // the screen at rest, not ghosted over the editor.
    await pumpFrames(tester);
    // Both takes stand, newest first, with their facts.
    expect(find.byType(ProjectTakesScreen), findsOneWidget);
    expect(find.text('Take 2'), findsOneWidget);
    expect(find.text('Take 1'), findsOneWidget);
    expect(find.textContaining('2 clips · 15.0s total'), findsOneWidget);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-48-takes.png');
  });

  testWidgets('capture: the Polish confirm sheet over the '
      'Filters panel', (tester) async {
    useReviewPhone(tester);
    // A clip already carrying a grade (Golden Hour): the
    // sheet then shows BOTH halves of its honesty — the
    // change list and the line naming the look it replaces.
    final state = oneClipState();
    state.setFilterPreset(VideoFilterPreset.goldenHour);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            // The fake scope service: opening the Filters
            // panel builds its Scopes section, and the REAL
            // scope service would start a real ffmpeg process
            // in the fake-async zone (its timer never fires —
            // the ui_shots harness passes the fake for the
            // same reason).
            scopeService: FakeScopeService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Filters');
    // Polish stands at the panel's very top: tap its button
    // and let the confirm sheet open over the panel.
    final polishButton =
        find.byKey(const ValueKey<String>('polish-button'));
    await tester.ensureVisible(polishButton);
    await tester.pump();
    await tester.tap(polishButton);
    await pumpFrames(tester);
    // The sheet stands with its change list and the replace
    // line naming the standing grade.
    expect(find.text('Polish will add:'), findsOneWidget);
    expect(
      find.text(
        'This will replace your current look (Golden Hour).',
      ),
      findsOneWidget,
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-50-polish.png');
  });

  testWidgets('capture: the My Setups shelf with two saved '
      'setups', (tester) async {
    useReviewPhone(tester);
    // Two setups on the shared shelf, captured from two
    // differently-set-up projects (wave 51): the shelf is
    // seeded through the real store over the fake key-value
    // store, so the rows the capture shows are the store's
    // own round-trip.
    final kv = MemoryKeyValueStore();
    final store = SetupsStore(kv);
    await store.addSetup(SavedSetup.capture(
      name: 'Beach Day',
      project: const Project(
        clips: [],
        filter: FilterSettings(preset: VideoFilterPreset.warm),
        transition: TransitionKind.dissolve,
        audio: AudioSettings(ducking: DuckingStrength.medium),
        evenOutLoudness: true,
      ),
    ));
    await store.addSetup(SavedSetup.capture(
      name: 'Golden Hour Tea',
      project: const Project(
        clips: [],
        filter: FilterSettings(
          preset: VideoFilterPreset.goldenHour,
          intensity: 0.8,
        ),
        fix: FixSettings(denoise: 30),
        transition: TransitionKind.fadeBlack,
      ),
    ));
    // The editor on a plain one-clip project, pumped the way
    // the other panel captures pump it.
    final state = oneClipState();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: kv,
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            // The fake scope service, for the same reason as
            // the Polish capture: opening Filters builds the
            // Scopes section.
            scopeService: FakeScopeService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Filters');
    // Bring the My Setups shelf into view from its top: the
    // heading, the save button and both rows standing
    // (newest first) in one frame.
    await revealInVideoPanel(
      tester,
      'filters-panel-scroll',
      find.byKey(const ValueKey<String>('save-this-setup')),
    );
    expect(find.text('My Setups'), findsOneWidget);
    expect(find.text('Golden Hour Tea'), findsOneWidget);
    expect(find.text('Beach Day'), findsOneWidget);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-51-my-setups.png');
  });

  testWidgets('capture: the Trim panel\'s Play backwards '
      'switch standing ON', (tester) async {
    useReviewPhone(tester);
    // The seeded clip already plays backwards (set through
    // the state, the panel's own road): the Trim panel opens
    // with the switch standing ON and its plain-words line
    // under it.
    final state = oneClipState();
    state.setClipReversed(state.project.clips.single.id, true);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Trim');
    // Bring the switch into view inside the panel: its label
    // and the line that says what it does.
    await revealInVideoPanel(
      tester,
      'trim-panel-scroll',
      find.byKey(const ValueKey<String>('trim-play-backwards')),
    );
    expect(find.text('Play backwards'), findsOneWidget);
    expect(
      tester
          .widget<Switch>(
            find.byKey(
              const ValueKey<String>('trim-play-backwards'),
            ),
          )
          .value,
      isTrue,
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-53-reverse.png');
  });

  testWidgets('capture: the Audio panel\'s music row worded '
      '"Sound from:" for a video\'s sound', (tester) async {
    useReviewPhone(tester);
    // The seeded project already uses a video's sound as its
    // music (set through the state, the pick flow's own road):
    // the Audio panel opens with the row worded "Sound from:"
    // and the swap to a music file offered under it.
    final state = oneClipState();
    state.setMusic(
      '/media/holiday-video.mp4',
      'holiday-video.mp4',
      fromVideo: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            // Every file "exists": the seeded music path is a
            // made-up one, and the open-time missing-files
            // check must not flag it over the capture.
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Audio');
    // Bring the music row into view inside the panel: the
    // "Sound from:" name and the swap button under it.
    await revealInVideoPanel(
      tester,
      'audio-panel-scroll',
      find.text('Sound from: holiday-video.mp4'),
    );
    expect(find.text('Sound from: holiday-video.mp4'), findsOneWidget);
    expect(find.text('Use a music file instead'), findsOneWidget);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-54-video-sound.png');
  });

  testWidgets('capture: the Trim panel\'s Freeze the ending '
      'chips with 3s chosen', (tester) async {
    useReviewPhone(tester);
    // The seeded clip already freezes its ending for 3
    // seconds (set through the state, the panel's own road):
    // the Trim panel opens with the Freeze row standing and
    // the 3s chip selected.
    final state = oneClipState();
    state.setClipFreeze(
      state.project.clips.single.id,
      const Duration(seconds: 3),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Trim');
    // Bring the Freeze row into view inside the panel: the
    // heading and the chosen chip.
    await revealInVideoPanel(
      tester,
      'trim-panel-scroll',
      find.byKey(const ValueKey<String>('trim-freeze-3')),
    );
    expect(find.text('Freeze the ending'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(
              const ValueKey<String>('trim-freeze-3'),
            ),
          )
          .selected,
      isTrue,
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-55-freeze.png');
  });

  testWidgets('capture: the Filters panel\'s Before/After '
      'compare strip mid-hold', (tester) async {
    useReviewPhone(tester);
    // A one-clip project with the Warm look standing: the
    // compare strip shows the colourful frame graded, and the
    // fake answers the neutral (None) ask with the muted
    // plain frame, so the mid-hold capture shows the swap.
    final state = oneClipState();
    state.setFilterPreset(VideoFilterPreset.warm);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile, plainFrameFile),
            // The fake scope service, for the same reason as
            // the other Filters captures: opening the panel
            // builds its Scopes section.
            scopeService: FakeScopeService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Filters');
    // Bring the compare strip into view inside the panel.
    await revealInVideoPanel(
      tester,
      'filters-panel-scroll',
      find.byKey(const ValueKey<String>('filters-compare')),
    );
    expect(find.text('Your look'), findsOneWidget);
    // Real time for the strip's and tiles' pictures to paint.
    await letPicturesPaint(tester);

    // Hold the button: the plain frame comes on show under
    // its Original tag, and the capture is taken mid-hold.
    final gesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(const ValueKey<String>('filters-compare-hold')),
      ),
    );
    await pumpFrames(tester);
    expect(find.text('Original'), findsOneWidget);
    // The swapped picture's decode gets the same real time.
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-56-compare-video.png');
    // The finger leaves after the shot.
    await gesture.up();
    await pumpFrames(tester);
  });

  testWidgets('capture: the photo editor\'s preview mid-hold, '
      'the original standing', (tester) async {
    useReviewPhone(tester);
    // A graded, titled edit on the drawn frame. The fake
    // answers the stored edit with the colourful frame and
    // any rested ask (its shut eyes tell them apart) with the
    // muted plain frame, so the mid-hold capture shows the
    // all-rested original: plain picture, no title, its tag
    // standing.
    final edit = PhotoEdit(
      sourcePath: frameFile.path,
      sourceWidth: 640,
      sourceHeight: 360,
      filter: const FilterSettings(
        preset: VideoFilterPreset.goldenHour,
      ),
      title: const TitleSettings(text: 'Beach Day'),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: PhotoEditorScreen(
            initialEdit: edit,
            keyValueStore: MemoryKeyValueStore(),
            previewService: FakePhotoPreviewService(
              frameFile,
              (asked) => asked.disabledSteps.isEmpty
                  ? frameFile
                  : plainFrameFile,
            ),
            runner: FakeFfmpegRunner(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Wait (in real time) for the title overlay to land: it
    // rides a real file write.
    await pumpUntil(
      tester,
      () => found(find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is FileImage &&
            (widget.image as FileImage)
                .file
                .path
                .endsWith('editor_photo_title.png'),
      )),
    );
    // Open the Filters tool: the capture then shows the
    // compare in its real context — a panel open below, the
    // hold standing over the preview — and the Edit file row
    // (which stands only while no panel is open) steps aside.
    final filtersLabel = find.descendant(
      of: find.byKey(const ValueKey<String>('photo-tool-line')),
      matching: find.text('Filters'),
    );
    await tester.scrollUntilVisible(
      filtersLabel,
      60,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey<String>('photo-tool-line')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(filtersLabel);
    await tester.pump();
    await tester.tap(filtersLabel);
    await tester.pumpAndSettle();

    // Hold the button over the preview, and wait for the
    // rested picture to land under its tag.
    final gesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(const ValueKey<String>('photo-compare-hold')),
      ),
    );
    await pumpUntil(tester, () => found(find.text('Original')));
    expect(find.text('Original'), findsOneWidget);
    // The swapped picture's decode gets real time, twice over.
    await letImagesDecode(tester);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-56-compare-photo.png');
    // The finger leaves after the shot.
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('capture: the Trim panel\'s Replace row after a '
      'swap onto a shorter video', (tester) async {
    useReviewPhone(tester);
    // The swap is driven through the panel's own road: the
    // picker seam hands back a made-up video and the probe
    // seam answers it SHORTER than the seeded clip's used
    // part (8 s against the whole 10 s), so the capture shows
    // the Replace row with the pulled-in outcome line
    // standing under it — the honest telling of what the
    // swap did to the window.
    final state = oneClipState();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            mediaProbe: FakeMediaProbe(
              facts: const {
                '/media/holiday-take-2.mp4': MediaInfo(
                  duration: Duration(seconds: 8),
                  width: 1280,
                  height: 720,
                  hasAudio: true,
                ),
              },
            ),
            replaceClipPicker: () async => (
              path: '/media/holiday-take-2.mp4',
              name: 'holiday-take-2.mp4',
            ),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Trim');
    // Bring the Replace button into view and tap it: the
    // pick → probe → swap flow runs through the seams.
    await revealInVideoPanel(
      tester,
      'trim-panel-scroll',
      find.byKey(const ValueKey<String>('trim-replace-clip')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('trim-replace-clip')),
    );
    await pumpFrames(tester);
    // The swap landed: the clip wears the new file's name,
    // its window pulled in to the new length, and the
    // outcome line stands under the button.
    final clip = state.project.clips.single;
    expect(clip.sourcePath, '/media/holiday-take-2.mp4');
    expect(clip.trimEnd, const Duration(seconds: 8));
    expect(
      find.text(
        'The new video is shorter, so this clip\u2019s used '
        'part was pulled in to fit.',
      ),
      findsOneWidget,
    );
    await revealInVideoPanel(
      tester,
      'trim-panel-scroll',
      find.byKey(const ValueKey<String>('trim-replace-clip')),
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-57-replace-clip.png');
  });

  testWidgets('capture: the Filters panel\u2019s Save this '
      'frame as a photo, saved', (tester) async {
    useReviewPhone(tester);
    // The Gallery channel, mocked for this capture: the
    // frame's delivery lands in the Pictures/Editor album,
    // like the real side answers.
    const channel = MethodChannel('editor/media');
    final messenger = TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'saveImageToGallery') {
        final args = call.arguments as Map;
        return 'Pictures/Editor/${args['name']}';
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(channel, null),
    );
    // A one-clip project with the Warm look standing, and
    // the fake frame service "rendering" the photo (dummy
    // bytes — the capture shows the panel, not the photo).
    final state = oneClipState();
    state.setFilterPreset(VideoFilterPreset.warm);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile, plainFrameFile),
            frameSaveService: FakeFrameSaveService(),
            // The fake scope service, for the same reason as
            // the other Filters captures: opening the panel
            // builds its Scopes section.
            scopeService: FakeScopeService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Filters');
    // Bring the save button into view inside the panel and
    // tap it: the render → Gallery flow runs through the
    // seams.
    await revealInVideoPanel(
      tester,
      'filters-panel-scroll',
      find.byKey(const ValueKey<String>('filters-save-frame')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('filters-save-frame')),
    );
    // The outcome line lands on real futures (the fake
    // service writes a real temp file): poll in real time
    // until it stands.
    await pumpUntil(
      tester,
      () => found(find.text('Saved to Pictures.')),
    );
    expect(find.text('Saved to Pictures.'), findsOneWidget);
    await revealInVideoPanel(
      tester,
      'filters-panel-scroll',
      find.byKey(const ValueKey<String>('filters-save-frame')),
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-58-save-frame.png');
  });

  testWidgets('capture: the Library search, filtered and sorted',
      (tester) async {
    // The review phone.
    useReviewPhone(tester);

    // A library of four projects, each holding one clip (a
    // real file in the scratch folder — the library's lenient
    // load drops clips whose files are gone, and the cards
    // should show their frames and totals).
    final kv = MemoryKeyValueStore();
    final library = ProjectLibrary(kv);
    const names = [
      'Beach Trip',
      'Beach Wedding',
      'Mountain Hike',
      'City Walk',
    ];
    for (var i = 0; i < names.length; i++) {
      // This project's clip file.
      final video = File('${shotDir.path}/library-clip-$i.mp4')
        ..writeAsBytesSync([]);
      await library.create(
        name: names[i],
        project: Project(clips: [
          Clip(
            id: 'clip-1',
            sourcePath: video.path,
            fileName: 'library-clip-$i.mp4',
            sourceDuration: const Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 10),
          ),
        ]),
      );
    }

    // The real app over the seeded store and the fake media
    // services.
    await tester.pumpWidget(EditorApp(
      keyValueStore: kv,
      thumbnailService: FakeThumbnailService([frameFile]),
      filterPreviewService: FakeFilterPreviewService(frameFile),
    ));
    await tester.pumpAndSettle();

    // To the Library tab.
    await tester.tap(find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Library'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Mountain Hike'), findsOneWidget);

    // Type "beach": the two Beach projects stay, the other
    // two go.
    await tester.enterText(
      find.byKey(const ValueKey<String>('library-search')),
      'beach',
    );
    await tester.pumpAndSettle();
    expect(find.text('Mountain Hike'), findsNothing);
    expect(find.text('Beach Wedding'), findsOneWidget);

    // Sort by name, so the choice stands on "Name A–Z".
    await tester.tap(find.byKey(const ValueKey<String>('library-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Name A–Z'));
    await tester.pumpAndSettle();

    // Let the card frames decode and paint.
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-59-library-search.png');
  });

  testWidgets('capture: the Audio panel\'s Sound Fades rows '
      'with 1s chosen on both ends', (tester) async {
    useReviewPhone(tester);
    // The seeded clip already carries a 1-second fade at
    // both ends (set through the state, the panel's own
    // road): the Audio panel opens with the Sound Fades
    // section standing and both 1s chips selected.
    final state = oneClipState();
    final clipId = state.project.clips.single.id;
    state.setClipFadeIn(clipId, const Duration(seconds: 1));
    state.setClipFadeOut(clipId, const Duration(seconds: 1));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            // Every file "exists": the open-time
            // missing-files check must not flag the seeded
            // clip's made-up path over the capture.
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Audio');
    // Bring the Sound Fades rows into view inside the
    // panel: the heading and the two chosen chips.
    await revealInVideoPanel(
      tester,
      'audio-panel-scroll',
      find.byKey(const ValueKey<String>('audio-fade-in-1000')),
    );
    expect(find.text('Sound Fades'), findsOneWidget);
    expect(find.text('Sound fades in'), findsOneWidget);
    expect(find.text('Sound fades out'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(
              const ValueKey<String>('audio-fade-in-1000'),
            ),
          )
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(
              const ValueKey<String>('audio-fade-out-1000'),
            ),
          )
          .selected,
      isTrue,
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-60-clip-fades.png');
  });

  testWidgets('capture: the timeline after a Copy tap — '
      'two identical cards, the total doubled', (tester) async {
    useReviewPhone(tester);
    // The copy is made through the panel's own road: the
    // seeded one-clip editor opens, the Trim panel's Copy
    // button is tapped, and the capture shows what the tap
    // left behind — the two identical cards standing
    // together on the timeline, the project's total doubled
    // (10 s of clip, twice), and the Copy row standing in
    // the panel under Replace.
    final state = oneClipState();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            // Every file "exists": the open-time
            // missing-files check must not flag the seeded
            // clip's made-up path over the capture.
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Trim');
    // Bring the Copy button into view and tap it.
    await revealInVideoPanel(
      tester,
      'trim-panel-scroll',
      find.byKey(const ValueKey<String>('trim-copy-clip')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('trim-copy-clip')),
    );
    await pumpFrames(tester);
    // The copy landed: two clips, the total doubled, the
    // selection on the copy. Both cards stand on the
    // timeline as filmstrips (the fake service hands every
    // clip the drawn frame), each wearing its used-length
    // chip — two '10.0s' chips, one per identical card.
    expect(state.project.clips, hasLength(2));
    expect(
      state.project.totalDuration,
      const Duration(seconds: 20),
    );
    expect(state.selectedClipId, state.project.clips[1].id);
    expect(find.text('10.0s'), findsNWidgets(2));
    // The Copy row back in view for the shot.
    await revealInVideoPanel(
      tester,
      'trim-panel-scroll',
      find.byKey(const ValueKey<String>('trim-copy-clip')),
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-61-copy-clip.png');
  });

  testWidgets('capture: the photo editor\'s Frame panel with a '
      'Medium white border on the preview', (tester) async {
    useReviewPhone(tester);
    // A framed edit on the drawn frame. The fake answers a
    // framed ask with the bordered picture and anything else
    // with the plain frame, so the capture shows the border
    // standing on the preview — the drawn twin of what the
    // real builder's pad produces.
    final edit = PhotoEdit(
      sourcePath: frameFile.path,
      sourceWidth: 640,
      sourceHeight: 360,
      frame: const PhotoFrameSettings(
        thickness: PhotoFrameThickness.medium,
        colour: PhotoFrameColour.white,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: PhotoEditorScreen(
            initialEdit: edit,
            keyValueStore: MemoryKeyValueStore(),
            previewService: FakePhotoPreviewService(
              frameFile,
              (asked) =>
                  asked.frame.isActive ? framedFrameFile : frameFile,
            ),
            runner: FakeFfmpegRunner(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Open the Frame tool from the photo tool line (scroll,
    // settle the label fully into view, then tap — the photo
    // captures' openTool shape).
    final frameLabel = find.descendant(
      of: find.byKey(const ValueKey<String>('photo-tool-line')),
      matching: find.text('Frame'),
    );
    await tester.scrollUntilVisible(
      frameLabel,
      60,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey<String>('photo-tool-line')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(frameLabel);
    await tester.pump();
    await tester.tap(frameLabel);
    await tester.pumpAndSettle();
    // The panel stands: Medium and White chosen, both rows up.
    expect(
      find.byKey(const ValueKey<String>('photo-frame-thickness')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('photo-frame-colour')),
      findsOneWidget,
    );
    // The bordered picture paints the wave-56 way: real time
    // with frames pumped through it — fake-async pumps cannot
    // advance the image codecs, and a shorter wait leaves the
    // preview black (the older captures' standing quirk).
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-62-photo-frame.png');
  });

  testWidgets('capture: the Clipper confirm card', (tester) async {
    // The review phone.
    useReviewPhone(tester);

    // The whole capture runs inside an HTTP-override zone
    // that serves the drawn frame for every ask, so the
    // confirm card's thumbnail paints in the capture (the
    // test binding's own HTTP answer is an error, which
    // would leave the card's fallback tile standing
    // instead; the binding's mock zone shadows a plain
    // HttpOverrides.global assignment, so the zone is the
    // way in).
    await HttpOverrides.runZoned(
      () async {
        // The real app over the fake store and media
        // services, with the fake Clipper source answering
        // the fetch.
        final source = FakeClipperSource(shotDir);
        await tester.pumpWidget(EditorApp(
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService([frameFile]),
          filterPreviewService: FakeFilterPreviewService(frameFile),
          clipperSource: source,
        ));
        await tester.pumpAndSettle();

        // Open the Clipper door from Home (scrolled into
        // view first — the door rows stand below the fold).
        await tester.ensureVisible(
          find.byKey(const ValueKey('home-clipper')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('home-clipper')));
        await tester.pumpAndSettle();
        expect(find.byType(ClipperScreen), findsOneWidget);

        // Paste the stream link and fetch: the confirm
        // card stands with the fake's facts.
        await tester.enterText(
          find.byKey(const ValueKey<String>('clipper-link-field')),
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('clipper-fetch')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('clipper-confirm-card')),
          findsOneWidget,
        );
        expect(find.text('Fake Stream Title'), findsOneWidget);
        // Wave 65's dress: the length stands on the
        // thumbnail as its duration badge.
        expect(
          find.descendant(
            of: find.byKey(
                const ValueKey<String>('clipper-duration-badge')),
            matching: find.text('12:34'),
          ),
          findsOneWidget,
        );
        // The thumbnail paints the real-time way (image
        // codecs need real time, the wave-56 lesson).
        await letPicturesPaint(tester);

        // Write the review capture.
        await captureApp(tester, 'wave-63-clipper.png');
      },
      createHttpClient: (context) =>
          _ThumbnailHttpClient(frameFile.readAsBytesSync()),
    );
  });

  testWidgets('capture: the Clipper screen in its professional dress',
      (tester) async {
    // The review phone.
    useReviewPhone(tester);

    // The same HTTP-override zone as the wave-63 capture,
    // so the confirm card's thumbnail paints.
    await HttpOverrides.runZoned(
      () async {
        // The real app over the fake store and media
        // services, with the fake Clipper source answering
        // the fetch.
        final source = FakeClipperSource(shotDir);
        await tester.pumpWidget(EditorApp(
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService([frameFile]),
          filterPreviewService: FakeFilterPreviewService(frameFile),
          clipperSource: source,
        ));
        await tester.pumpAndSettle();

        // Open the Clipper door from Home (scrolled into
        // view first — the door rows stand below the fold).
        await tester.ensureVisible(
          find.byKey(const ValueKey('home-clipper')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('home-clipper')));
        await tester.pumpAndSettle();
        expect(find.byType(ClipperScreen), findsOneWidget);

        // Paste the stream link and fetch: the confirm
        // card stands in wave 65's dress — the duration
        // badge on the thumbnail and the file's facts as
        // spec chips.
        await tester.enterText(
          find.byKey(const ValueKey<String>('clipper-link-field')),
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('clipper-fetch')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('clipper-confirm-card')),
          findsOneWidget,
        );
        expect(find.text('Fake Stream Title'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(
                const ValueKey<String>('clipper-duration-badge')),
            matching: find.text('12:34'),
          ),
          findsOneWidget,
        );
        expect(find.text('1280 × 720'), findsOneWidget);
        expect(find.text('MP4'), findsOneWidget);
        expect(find.text('about 10 MB'), findsOneWidget);
        // The thumbnail paints the real-time way (image
        // codecs need real time, the wave-56 lesson).
        await letPicturesPaint(tester);

        // Write the review capture.
        await captureApp(tester, 'wave-65-clipper-pro.png');
      },
      createHttpClient: (context) =>
          _ThumbnailHttpClient(frameFile.readAsBytesSync()),
    );
  });

  testWidgets('capture: the Clipper quality picker — 1080p '
      'standing selected', (tester) async {
    // The review phone.
    useReviewPhone(tester);

    // The same HTTP-override zone as the other Clipper
    // captures, so the confirm card's thumbnail paints.
    await HttpOverrides.runZoned(
      () async {
        // The real app over the fake store and media
        // services, with the fake Clipper source answering
        // the wave-66 quality facts (a 1080p MP4 pair over
        // 720p and 360p singles).
        final source = FakeClipperSource(shotDir)
          ..info = fakeClipperQualityInfo('dQw4w9WgXcQ');
        await tester.pumpWidget(EditorApp(
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService([frameFile]),
          filterPreviewService: FakeFilterPreviewService(frameFile),
          clipperSource: source,
        ));
        await tester.pumpAndSettle();

        // Open the Clipper door from Home (scrolled into
        // view first — the door rows stand below the fold).
        await tester.ensureVisible(
          find.byKey(const ValueKey('home-clipper')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('home-clipper')));
        await tester.pumpAndSettle();
        expect(find.byType(ClipperScreen), findsOneWidget);

        // Paste the stream link and fetch: the confirm
        // card stands with the quality picker under its
        // chips, the tallest (1080p) standing selected.
        await tester.enterText(
          find.byKey(const ValueKey<String>('clipper-link-field')),
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('clipper-fetch')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('clipper-confirm-card')),
          findsOneWidget,
        );
        // The picker stands with all three rows, and the
        // chips speak for the selected pair.
        expect(
          find.byKey(const ValueKey<String>('clipper-quality-picker')),
          findsOneWidget,
        );
        expect(find.text('1080p'), findsOneWidget);
        expect(find.text('MP4 · about 200 MB'), findsOneWidget);
        expect(find.text('1920 × 1080'), findsOneWidget);
        // Bring the picker into the frame for the capture
        // (the card is tall; the picker stands below the
        // chips).
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('clipper-quality-picker')),
        );
        await tester.pumpAndSettle();
        // The thumbnail paints the real-time way (image
        // codecs need real time, the wave-56 lesson).
        await letPicturesPaint(tester);

        // Write the review capture.
        await captureApp(tester, 'wave-66-clipper-quality.png');
      },
      createHttpClient: (context) =>
          _ThumbnailHttpClient(frameFile.readAsBytesSync()),
    );
  });

  testWidgets('capture: the Audio panel\u2019s Loud moments '
      'list — two moments found', (tester) async {
    useReviewPhone(tester);
    // A ninety-second clip, scanned by the fake finder: its
    // canned series sits at -45 dB with a burst at second 12
    // (-8 dB) and a smaller one at second 55 (-14 dB), so the
    // panel's real picker lists two moments — [9s, 39s] at
    // +37 and [52s, 82s] at +31 — and the capture shows the
    // list standing in the section.
    final state = EditorState();
    state.addClips([
      state.makeClip(
        sourcePath: '/media/stream.mp4',
        fileName: 'stream.mp4',
        sourceDuration: const Duration(seconds: 90),
        sourceWidth: 1280,
        sourceHeight: 720,
      ),
    ]);
    // The canned per-second series (ninety values).
    final series = List<double>.filled(90, -45);
    series[12] = -8;
    series[55] = -14;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            momentFinder: FakeMomentFinder(series: series),
            // Every file "exists": the open-time
            // missing-files check must not flag the seeded
            // clip's made-up path over the capture.
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Audio');
    // Bring the section into view and run its scan.
    await revealInVideoPanel(
      tester,
      'audio-panel-scroll',
      find.text('Loud moments'),
    );
    expect(find.text('Loud moments'), findsOneWidget);
    await revealInVideoPanel(
      tester,
      'audio-panel-scroll',
      find.text('Find loud moments'),
    );
    await tester.tap(find.text('Find loud moments'));
    await pumpFrames(tester);
    // The found list stands: the count line and both rows.
    await revealInVideoPanel(
      tester,
      'audio-panel-scroll',
      find.text('Found 2 loud moments'),
    );
    expect(find.text('Found 2 loud moments'), findsOneWidget);
    expect(
      find.text('0:09.0 · 30.0s · +37 dB louder than usual'),
      findsOneWidget,
    );
    expect(
      find.text('0:52.0 · 30.0s · +31 dB louder than usual'),
      findsOneWidget,
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-64-loud-moments.png');
  });

  testWidgets('capture: the Layout setup sheet with the '
      'facecam box standing', (tester) async {
    useReviewPhone(tester);
    // A one-clip editor (16:9), the Layout seam faked: the
    // Trim panel's Layout button opens the setup sheet over
    // the clip's frame (the fake thumbnails' drawn frame).
    final state = oneClipState();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            layoutService: FakeClipLayoutService(shotDir),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Trim');
    // The Layout row stands low in the panel: scroll it in
    // and open the sheet (its open awaits the frame, so poll
    // for the sheet).
    final layoutButton =
        find.byKey(const ValueKey<String>('trim-layout'));
    await revealInVideoPanel(tester, 'trim-panel-scroll', layoutButton);
    await tester.tap(layoutButton);
    await pumpUntil(
      tester,
      () => found(
          find.byKey(const ValueKey<String>('trim-layout-sheet'))),
    );
    await pumpFrames(tester);
    // The sheet stands: the frame, the yellow box at the
    // streamer corner, and its size readout.
    expect(
      find.byKey(const ValueKey<String>('trim-layout-box')),
      findsOneWidget,
    );
    expect(find.text('Camera box: 30% wide, 30% tall'), findsOneWidget);
    // The frame picture paints the real-time way — TWICE
    // the usual rounds: under a full-suite run's CPU
    // contention one round left this capture's frame
    // undecoded (a black stage), and the frame standing
    // painted is the whole point of the shot.
    await letPicturesPaint(tester);
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-67-layout.png');
  });

  testWidgets('capture: the Text panel with the Clipper '
      'title style applied', (tester) async {
    useReviewPhone(tester);
    // A clip whose title is a stream heading with one word
    // shouted in capitals — the Clipper style's home ground.
    final state = oneClipState();
    state.setTitle(const TitleSettings(text: 'CRAZY clutch win'));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Text');
    // The Styles row: bring the Clipper tile in and tap it —
    // the recipe applies (one undo step), and its tile shows
    // the renderer's real sample: Anton capitals on the
    // bordered black box. (The tile is found by its key: the
    // Style choices below the row carry a "Clipper" chip of
    // their own since wave 67, so the bare name matches
    // twice.) The samples render as real files, so poll for
    // the tile, then give the pictures real time to paint.
    final clipperTile =
        find.byKey(const ValueKey<String>('title-preset-Clipper'));
    await revealInVideoPanel(tester, 'text-panel-scroll', clipperTile);
    await tester.tap(clipperTile);
    await pumpFrames(tester);
    expect(state.project.title.style, TitleStyle.clipper);
    // Frame the whole Styles shelf for the capture: scroll
    // back to its heading, so all seven tiles stand in the
    // frame — the Clipper tile among them, its sample the
    // bordered black box.
    await revealInVideoPanel(
      tester,
      'text-panel-scroll',
      find.text('Styles'),
    );
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-67-clipper-title.png');
  });

  // WAVE 68: the Auto captions sheet over the Captions
  // panel — the on-phone promise, the selected clip, the
  // language picker with English chosen, and Start.
  testWidgets('wave 68 auto captions sheet capture', (tester) async {
    // The review phone.
    useReviewPhone(tester);
    // One clip on the timeline, captions untouched.
    final state = oneClipState();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService: FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
            captionRecognizer: FakeCaptionRecognizer(),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Captions');
    // Open the sheet and let it stand.
    await tester.tap(find.byKey(const ValueKey<String>('captions-auto')));
    await pumpFrames(tester);
    await pumpUntil(
      tester,
      () => found(
        find.byKey(const ValueKey<String>('auto-captions-sheet')),
      ),
    );
    await pumpFrames(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-68-auto-captions.png');
  });

  // WAVE 68: a preview frame wearing a Clipper caption —
  // the real renderer's PNG (Montserrat Black capitals,
  // white with a black outline) over the drawn frame, with
  // the word being spoken standing yellow.
  testWidgets('wave 68 clipper caption style capture', (tester) async {
    // The review phone.
    useReviewPhone(tester);
    // Render the caption line for real, with its third word
    // lit — real file work, so it runs inside runAsync.
    final captionPath = await tester.runAsync(() async {
      final path = '${shotDir.path}/wave68_caption.png';
      await TitlePngRenderer().renderCaption(
        text: 'THIS IS INSANE',
        size: TitleSize.large,
        exportWidth: 1080,
        highlightWord: 2,
        outputPath: path,
      );
      return path;
    });
    // The scene: the drawn frame full-bleed (as the preview
    // would show the clip), the caption PNG standing where
    // captions stand, low on the frame.
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFF000000),
          body: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: Image.file(frameFile, fit: BoxFit.cover),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 150,
                child: Image.file(File(captionPath!)),
              ),
            ],
          ),
        ),
      ),
    );
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-68-caption-style.png');
  });

  // WAVE 69: the Export panel's File name field holding a
  // user-typed name — the project remembers "My First Reel",
  // so the field opens with it (the ".mp4" standing as the
  // suffix, outside the text), and the export the capture
  // runs lands under exactly that name, its success line
  // naming the file.
  testWidgets('capture: the Export panel File name field '
      'with a typed name', (tester) async {
    useReviewPhone(tester);
    // The Gallery channel, mocked for this capture: saves
    // land with plausible locations, and the name probe
    // answers "not there" (an empty album).
    const channel = MethodChannel('editor/media');
    final messenger = TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'saveToGallery') {
        final args = call.arguments as Map;
        return 'Movies/Editor/${args['name']}';
      }
      if (call.method == 'galleryNameExists') return false;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(channel, null),
    );
    // A one-clip project whose owner already chose the name
    // (the remembered words on the project — the field's
    // pre-fill when the editor opens).
    final state = oneClipState();
    state.setExportName('My First Reel');
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            runner: FakeFfmpegRunner(),
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    // Run the export from the header pill: the panel opens
    // as it runs, and the save lands under the typed name.
    await tester.tap(
      find.byKey(const ValueKey<String>('header-export')),
    );
    // The flow runs on real futures: poll in real time until
    // the success line stands.
    await pumpUntil(
      tester,
      () => found(find.text(
        'Saved as My First Reel.mp4 — look in the album '
        'Movies/Editor',
      )),
    );
    await pumpFrames(tester);
    // The field stands at the panel's top, holding the typed
    // name (no extension in the text — it is the suffix).
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('export-file-name')),
    );
    expect(field.controller!.text, 'My First Reel');
    expect(field.decoration!.suffixText, '.mp4');

    // Write the review capture.
    await captureApp(tester, 'wave-69-export-name.png');
  });

  testWidgets('capture: the Sound effects library open on '
      'the Fun shelf', (tester) async {
    useReviewPhone(tester);
    // A temp folder for the wave-70 fakes' dummy files.
    final sfxDir =
        Directory.systemTemp.createTempSync('feature_shot_sfx_');
    addTearDown(() => sfxDir.delete(recursive: true));
    // A one-clip project, as the review captures seed it.
    final state = oneClipState();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            // The wave-70 seams, faked: nothing renders and
            // nothing sounds for a capture.
            sfxService: FakeSfxService(sfxDir),
            mySoundsStore: FakeMySoundsStore(sfxDir),
            sfxPreviewPlayerFactory: () => FakeSfxPreviewPlayer(),
            // Every file "exists": the open-time
            // missing-files check must not flag the seeded
            // clip's made-up path over the capture.
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Audio');
    // Bring the section's Browse button into view and open
    // the library.
    await revealInVideoPanel(
      tester,
      'audio-panel-scroll',
      find.byKey(const ValueKey<String>('audio-sfx-browse')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('audio-sfx-browse')),
    );
    await pumpFrames(tester);
    // The Fun shelf: several effects with their lengths.
    await tester.tap(
      find.byKey(const ValueKey<String>('sfx-chip-fun')),
    );
    await pumpFrames(tester);
    expect(find.text('Pop'), findsOneWidget);
    expect(find.text('Bell Chime'), findsOneWidget);
    expect(find.text('1.8s'), findsOneWidget);

    // Write the review capture.
    await captureApp(tester, 'wave-70-sfx-library.png');
  });

  testWidgets('capture: the Clipper screen mid-download — '
      'progress standing, Cancel standing', (tester) async {
    // The review phone.
    useReviewPhone(tester);

    // The same HTTP-override zone as the other Clipper
    // captures, so the confirm card's thumbnail paints.
    await HttpOverrides.runZoned(
      () async {
        // The real app over the fake Clipper source, whose
        // download hangs at its halfway fraction: the
        // screen stands mid-download for the capture, the
        // state the hotfix's progress and Cancel serve.
        final source = FakeClipperSource(shotDir)..downloadsHang = true;
        await tester.pumpWidget(EditorApp(
          keyValueStore: MemoryKeyValueStore(),
          thumbnailService: FakeThumbnailService([frameFile]),
          filterPreviewService: FakeFilterPreviewService(frameFile),
          clipperSource: source,
        ));
        await tester.pumpAndSettle();

        // Open the Clipper door from Home.
        await tester.ensureVisible(
          find.byKey(const ValueKey('home-clipper')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('home-clipper')));
        await tester.pumpAndSettle();
        expect(find.byType(ClipperScreen), findsOneWidget);

        // Fetch the fake's stream, then start the download.
        await tester.enterText(
          find.byKey(const ValueKey<String>('clipper-link-field')),
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('clipper-fetch')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('clipper-download')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('clipper-download')),
        );
        // Pump (never settle — the download hangs by
        // design) until the halfway fraction stands.
        await pumpFrames(tester);
        expect(find.text('Downloading… 50%'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('clipper-cancel')),
          findsOneWidget,
        );
        expect(find.text('Cancel download'), findsOneWidget);
        // The thumbnail paints the real-time way.
        await letPicturesPaint(tester);

        // Write the review capture.
        await captureApp(tester, 'hotfix-download-progress.png');
      },
      createHttpClient: (context) =>
          _ThumbnailHttpClient(frameFile.readAsBytesSync()),
    );
  });

  testWidgets('capture: the Teleprompter record view mid-read',
      (tester) async {
    // The review phone.
    useReviewPhone(tester);
    // A memory shelf holding one script, seeded through
    // the store itself (the app's own save shape).
    final kv = MemoryKeyValueStore();
    final store = PrompterScriptsStore(kv);
    await store.addScript(const PrompterScript(
      id: 'script-shot',
      name: 'My channel intro',
      text: 'Welcome back to my channel.\n'
          'Today we are building a small wooden table.\n'
          'I will show you every step, from the first cut '
          'to the final polish.\n'
          'You do not need expensive tools for this project.\n'
          'A saw, a drill, and some sandpaper are enough.\n'
          'First, we measure the wood and mark the lines.\n'
          'Then we cut each piece slowly and carefully.\n'
          'Watch your fingers, and keep the blade straight.\n'
          'Next, we join the legs to the top with screws.\n'
          'Finally, we sand it smooth and add the finish.',
      updatedAtMs: 1,
    ));
    // The real app over the fake camera: its preview is a
    // stand-in panel, so the capture shows the record
    // view's own furniture honestly.
    await tester.pumpWidget(EditorApp(
      keyValueStore: kv,
      thumbnailService: FakeThumbnailService([frameFile]),
      filterPreviewService: FakeFilterPreviewService(frameFile),
      prompterCamera: FakePrompterCamera(),
    ));
    await tester.pumpAndSettle();

    // Open the Teleprompter door from Home.
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('home-teleprompter')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('home-teleprompter')),
    );
    await tester.pumpAndSettle();
    // The seeded script stands on the shelf.
    expect(find.text('My channel intro'), findsOneWidget);

    // Record with it: the record view stands.
    await tester.tap(
      find.byKey(const ValueKey<String>('prompter-record-script-shot')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('prompter-band')),
      findsOneWidget,
    );

    // Start the recording and let the read run: the
    // three-second countdown, then eight seconds of
    // scrolling, so the capture stands mid-read — the
    // band a few lines in, the recording light and clock
    // standing.
    await tester.tap(
      find.byKey(const ValueKey<String>('prompter-record-button')),
    );
    await tester.pump();
    for (var i = 0; i < 11; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(
      find.byKey(const ValueKey<String>('prompter-elapsed')),
      findsOneWidget,
    );
    expect(find.text('0:08'), findsOneWidget);

    // Write the review capture.
    await captureApp(tester, 'wave-72-teleprompter.png');
  });

  testWidgets('capture: the Person Cutout sheet with the '
      'Colour background chosen', (tester) async {
    useReviewPhone(tester);
    // A one-clip editor (16:9), the cutout seam faked: the
    // Trim panel's Person Cutout button opens the sheet
    // over the clip's frame (the fake thumbnails' drawn
    // frame).
    final state = oneClipState();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            cutoutService: FakePersonCutoutService(shotDir),
            // Every file "exists": the open-time
            // missing-files check must not flag the seeded
            // clip's made-up path over the capture.
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Trim');
    // The Person Cutout row stands low in the panel:
    // scroll it in and open the sheet (its open awaits the
    // frame, so poll for the sheet).
    final cutoutButton =
        find.byKey(const ValueKey<String>('trim-cutout'));
    await revealInVideoPanel(
        tester, 'trim-panel-scroll', cutoutButton);
    await tester.tap(cutoutButton);
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('cutout-sheet'))),
    );
    await pumpFrames(tester);
    // Choose the Colour background so the swatch row
    // stands in the capture.
    final sheet = find.byKey(const ValueKey<String>('cutout-sheet'));
    await tester.tap(
      find.descendant(of: sheet, matching: find.text('Colour')),
    );
    await pumpFrames(tester);
    // The sheet stands: the frame, the three background
    // choices, the swatches, and the honesty lines.
    expect(sheet, findsOneWidget);
    expect(find.text('Person Cutout'), findsOneWidget);
    expect(
      find.textContaining('Keeps the person in this clip'),
      findsOneWidget,
    );
    expect(find.textContaining('up to 3 minutes'), findsOneWidget);
    // The frame picture paints the real-time way (see the
    // Layout capture's note): two rounds, so the stage is
    // painted, not black.
    await letPicturesPaint(tester);
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-73-person-cutout.png');
  });

  // WAVE 74: the Post Generator sheet over the Export
  // panel, opened the user's own way — an export first
  // (the button is a finished export's companion), then
  // the button beside Post to TikTok. The project carries
  // a title and captions, so the sheet stands on the
  // video's own material: the title in its field, the
  // captions named as the words' source, the card preview
  // drawn from the frame (the fake renderer answers the
  // drawn frame as the card).
  testWidgets('capture: the Post Generator sheet after an '
      'export', (tester) async {
    useReviewPhone(tester);
    // The Gallery channel, mocked for this capture: the
    // export's save lands with a plausible location, and
    // the name probe answers "not there".
    const channel = MethodChannel('editor/media');
    final messenger = TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'saveToGallery') {
        final args = call.arguments as Map;
        return 'Movies/Editor/${args['name']}';
      }
      if (call.method == 'galleryNameExists') return false;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(channel, null),
    );
    // A one-clip project with a title and captions on —
    // the material the pack is built from.
    final state = oneClipState();
    state.setTitle(
      const TitleSettings(text: 'Every US Aircraft Used In WWII'),
    );
    state.setCaptions(
      const CaptionSettings(
        enabled: true,
        lines: [
          CaptionLine(
            startSeconds: 0,
            endSeconds: 4,
            text: 'The P51 Mustang changed the air war over Europe',
          ),
          CaptionLine(
            startSeconds: 4,
            endSeconds: 9,
            text: 'Its Merlin engine gave it the range to escort bombers',
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            runner: FakeFfmpegRunner(),
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            postImageRenderer: FakePostImageRenderer(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    // Run the export from the header pill: the panel opens
    // as it runs, and the Post Generator button arrives
    // with the finished file.
    await tester.tap(
      find.byKey(const ValueKey<String>('header-export')),
    );
    await pumpUntil(
      tester,
      () => found(
        find.byKey(const ValueKey<String>('post-generator-open')),
      ),
    );
    // Open the sheet: scroll the button in and tap it; the
    // open gathers the frame first, so poll for the sheet.
    final openButton =
        find.byKey(const ValueKey<String>('post-generator-open'));
    await tester.scrollUntilVisible(
      openButton,
      120,
      scrollable: find
          .descendant(
            of: find.byKey(
              const ValueKey<String>('export-panel-scroll'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(openButton);
    await tester.pump();
    await tester.tap(openButton);
    await pumpUntil(
      tester,
      () => found(
        find.byKey(const ValueKey<String>('post-generator-sheet')),
      ),
    );
    // Let the sheet's entrance finish and its first card
    // land, then let the preview picture paint.
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester);
    // The sheet stands on the project's own material.
    final sheet =
        find.byKey(const ValueKey<String>('post-generator-sheet'));
    expect(sheet, findsOneWidget);
    // The sheet's own title (the panel's button carries
    // the same words — the finder is scoped to the sheet).
    expect(
      find.descendant(of: sheet, matching: find.text('Post Generator')),
      findsOneWidget,
    );
    expect(
      find.textContaining('come from your title and this video'),
      findsOneWidget,
    );
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-74-post-generator.png');
  });

  // Wave 75: the Perfect Cuts sheet after a review. The
  // project is one 40-second clip whose captions hold a
  // repeated line and an unfinished try, and the fake
  // silence scan hears one long pause — so the sheet's
  // list stands with all three kinds of suggested cut,
  // each ticked, with the before/after line above Apply.
  testWidgets('capture: the Perfect Cuts sheet after a '
      'review', (tester) async {
    useReviewPhone(tester);
    // The seeded state: one 40-second clip, selected,
    // with captions standing inside it (the clip stands
    // first on the timeline, so timeline and window
    // seconds agree).
    final state = EditorState();
    final clip = state.makeClip(
      sourcePath: '/media/clip.mp4',
      fileName: 'clip.mp4',
      sourceDuration: const Duration(seconds: 40),
      sourceWidth: 1280,
      sourceHeight: 720,
    );
    state.addClips([clip]);
    state.setCaptions(
      const CaptionSettings(
        enabled: true,
        lines: [
          CaptionLine(
            startSeconds: 2,
            endSeconds: 5,
            text: 'welcome back to the channel everyone',
          ),
          CaptionLine(
            startSeconds: 7,
            endSeconds: 10,
            text: 'welcome back to the channel everyone',
          ),
          CaptionLine(
            startSeconds: 14,
            endSeconds: 15.2,
            text: 'i went to the',
          ),
          CaptionLine(
            startSeconds: 16,
            endSeconds: 19,
            text: 'i went to the store yesterday',
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
            // The scan's hearing: one 4-second pause at
            // 30–34s of the window.
            silenceFinder: FakeSilenceFinder(const [
              SilenceRange(
                start: Duration(seconds: 30),
                end: Duration(seconds: 34),
              ),
            ]),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Audio');
    // Open the sheet from the Perfect Cuts section.
    final openButton =
        find.byKey(const ValueKey<String>('perfect-cuts-open'));
    await revealInVideoPanel(tester, 'audio-panel-scroll', openButton);
    await tester.tap(openButton);
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('perfect-cuts-sheet')),
      findsOneWidget,
    );
    // Run the review: the fake scan lands and the list
    // is built from it and the captions.
    await tester.tap(
      find.byKey(const ValueKey<String>('perfect-cuts-review')),
    );
    await pumpFrames(tester);
    // All three kinds stand, ticked.
    expect(find.text('Found 3 suggested cuts'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('perfect-cut-row-0')),
      findsOneWidget,
    );
    // Frame the list: scroll the sheet so the rows and
    // the before/after line stand in view together.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('perfect-cuts-summary')),
      80,
      scrollable: find
          .descendant(
            of: find.byKey(
              const ValueKey<String>('perfect-cuts-sheet'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await pumpFrames(tester);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-75-perfect-cuts.png');
  });

  // Wave 76: the Auto SFX sheet after a review — two
  // clips and captions stand on the project, the fake
  // loudness listener hears a peak in each clip, so the
  // sheet's list stands with all three kinds of
  // suggested sound, each ticked, with the
  // will-be-placed line above Place sounds.
  testWidgets('capture: the Auto SFX sheet after a '
      'review', (tester) async {
    useReviewPhone(tester);
    // A temp folder for the sound fakes' dummy files.
    final sfxDir =
        Directory.systemTemp.createTempSync('feature_shot_sfx76_');
    addTearDown(() => sfxDir.delete(recursive: true));
    // The seeded state: two 20-second clips, with
    // captions standing on the timeline (a "wow" line
    // at 2–5s, a question line at 25–28s).
    final state = EditorState();
    final clipA = state.makeClip(
      sourcePath: '/media/clip-a.mp4',
      fileName: 'clip-a.mp4',
      sourceDuration: const Duration(seconds: 20),
      sourceWidth: 1280,
      sourceHeight: 720,
    );
    final clipB = state.makeClip(
      sourcePath: '/media/clip-b.mp4',
      fileName: 'clip-b.mp4',
      sourceDuration: const Duration(seconds: 20),
      sourceWidth: 1280,
      sourceHeight: 720,
    );
    state.addClips([clipA, clipB]);
    state.setCaptions(
      const CaptionSettings(
        enabled: true,
        lines: [
          CaptionLine(
            startSeconds: 2,
            endSeconds: 5,
            text: 'wow this is great',
          ),
          CaptionLine(
            startSeconds: 25,
            endSeconds: 28,
            text: 'where are we?',
          ),
        ],
      ),
    );
    // The loudness the fake listener answers for every
    // window: flat with one loud second at index 15.
    final series = List<double>.filled(20, -30);
    series[15] = -6;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            momentFinder: FakeMomentFinder(series: series),
            sfxService: FakeSfxService(sfxDir),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Audio');
    // Open the sheet from the Sound effects section.
    final openButton =
        find.byKey(const ValueKey<String>('audio-auto-sfx-open'));
    await revealInVideoPanel(tester, 'audio-panel-scroll', openButton);
    await tester.tap(openButton);
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('auto-sfx-sheet')),
      findsOneWidget,
    );
    // Run the review: the fake listening lands and the
    // list is built from it, the captions and the cut.
    await tester.tap(
      find.byKey(const ValueKey<String>('auto-sfx-review')),
    );
    await pumpFrames(tester);
    // All five suggestions stand, ticked.
    expect(find.text('Found 5 suggested sounds'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('auto-sfx-row-0')),
      findsOneWidget,
    );
    // Frame the list: scroll the sheet so the rows and
    // the will-be-placed line stand in view together.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('auto-sfx-summary')),
      80,
      scrollable: find
          .descendant(
            of: find.byKey(
              const ValueKey<String>('auto-sfx-sheet'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await pumpFrames(tester);
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-76-auto-sfx.png');
  });

  // Wave 77: the Ask sheet over the editor — "remove
  // the pauses" typed, and the confirm card standing:
  // the picked tool named in words above its Do it
  // button, the quick chips above the card and the
  // command list below.
  testWidgets('capture: the Ask sheet with a matched '
      'command', (tester) async {
    useReviewPhone(tester);
    // The seeded state: one 40-second clip, selected
    // (the editor the sheet opens over).
    final state = EditorState();
    final clip = state.makeClip(
      sourcePath: '/media/clip.mp4',
      fileName: 'clip.mp4',
      sourceDuration: const Duration(seconds: 40),
      sourceWidth: 1280,
      sourceHeight: 720,
    );
    state.addClips([clip]);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    // Open Ask from the header button and ask for the
    // pauses to be removed.
    await tester.tap(
      find.byKey(const ValueKey<String>('header-ask')),
    );
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('ask-sheet')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('ask-input')),
      'remove the pauses',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('ask-submit')),
    );
    await pumpFrames(tester);
    // The confirm card stands with its promise and
    // its Do it button.
    expect(
      find.byKey(const ValueKey<String>('ask-match')),
      findsOneWidget,
    );
    await letImagesDecode(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-77-ask.png');
  });

  // The wave-78 capture: the Animated Stickers studio over
  // the editor — the Sticker panel's section opened the
  // sheet, "WAIT FOR IT" typed in the Your words shelf
  // with the Pop style standing chosen, and the words
  // themselves playing on the stage above in the app
  // yellow: the studio's whole promise in one frame —
  // stickers made from the user's own words, drawn by the
  // app itself.
  testWidgets('capture: the Animated Stickers studio with '
      'typed words playing', (tester) async {
    useReviewPhone(tester);
    // The seeded editor: one ten-second clip on a
    // LANDSCAPE canvas, so the studio's stage stands at
    // the sheet's full width and the words read at the
    // size a landscape video would really show them.
    final state = oneClipState();
    state.setCanvas(CanvasPreset.landscape169);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            animatedStickerService:
                FakeAnimatedStickerService(shotDir),
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    // Open the Sticker tool and its Animated stickers
    // section, then the studio itself.
    await openVideoTool(tester, 'Sticker');
    final openButton =
        find.byKey(const ValueKey<String>('sticker-animated-open'));
    await revealInVideoPanel(tester, 'sticker-panel-scroll', openButton);
    await tester.tap(openButton);
    await pumpFrames(tester);
    expect(
      find.byKey(const ValueKey<String>('animated-sticker-sheet')),
      findsOneWidget,
    );
    // Type the words the stage will play: scroll the
    // sheet's controls to the field and type.
    final sheetScrollable = find
        .descendant(
          of: find.byKey(
            const ValueKey<String>('animated-sticker-sheet'),
          ),
          matching: find.byType(Scrollable),
        )
        .first;
    final wordsField =
        find.byKey(const ValueKey<String>('sticker-words-field'));
    await tester.scrollUntilVisible(
      wordsField,
      80,
      scrollable: sheetScrollable,
    );
    await tester.ensureVisible(wordsField);
    await tester.pump();
    await tester.enterText(wordsField, 'WAIT FOR IT');
    // Let the preview clock run into the loop's full-size
    // stretch (the Pop arrival finishes early; the words
    // then stand at full size, breathing).
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-78-stickers.png');
  });

  // The wave-79 capture: the 3D Photo Scene sheet over
  // the editor — the Trim panel's button opens the sheet
  // over the clip's grabbed frame (the shot service
  // hands back the drawn frame), the probe has found
  // the person, and the Golden Hour style stands chosen
  // so its bundle (the drifting camera, the sweep, the
  // warm look, Focus on) shows set into the real
  // controls.
  testWidgets('capture: the 3D Photo Scene sheet with '
      'the Golden Hour style chosen', (tester) async {
    useReviewPhone(tester);
    // A one-clip editor (16:9), the scene seam faked.
    final state = oneClipState();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            sceneService: _ShotSceneService(shotDir, frameFile.path),
            // Every file "exists": the open-time
            // missing-files check must not flag the seeded
            // clip's made-up path over the capture.
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Trim');
    // The Scene row stands low in the panel: scroll it
    // in and open the sheet (its open awaits the frame
    // grab, so poll for the sheet).
    final sceneButton =
        find.byKey(const ValueKey<String>('trim-scene'));
    await revealInVideoPanel(tester, 'trim-panel-scroll', sceneButton);
    await tester.tap(sceneButton);
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('scene-sheet'))),
    );
    // The probe lands a beat after the sheet stands.
    await pumpUntil(
      tester,
      () => found(find.textContaining('A person was found')),
    );
    await pumpFrames(tester);
    // Choose the Golden Hour style: its values land in
    // the controls (the Ken Burns camera, the sweep, the
    // warm look, Focus on).
    await tester.tap(
      find.byKey(const ValueKey<String>('scene-style-goldenHour')),
    );
    await pumpFrames(tester);
    // The sheet stands: the stage with its view box, the
    // found-person line, and the printed limits.
    expect(
      find.byKey(const ValueKey<String>('scene-sheet')),
      findsOneWidget,
    );
    expect(find.text('3D Photo Scene'), findsOneWidget);
    expect(find.textContaining('up to 60'), findsOneWidget);
    // The frame picture paints the real-time way (see
    // the Layout capture's note): two rounds, so the
    // stage is painted, not black.
    await letPicturesPaint(tester);
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-79-3d-photo-scene.png');
  });

  // The wave-80 capture: the Make Clips sheet over the
  // editor — the Trim panel's Make Clips button opens
  // the sheet over a long video's clip, Find has run
  // (the shot service answers the canned analysis), and
  // the moment list stands: three moments, thumbnails
  // painted from the drawn frame, their spans, scores
  // and spoken-word titles in the editable fields, all
  // ticked, with the Make button waiting — the
  // list-first moment, before anything is rendered.
  testWidgets('capture: the Make Clips moment list after Find',
      (tester) async {
    useReviewPhone(tester);
    // A one-clip editor over a long video (12:34), the
    // Direct Clips seam faked with a canned analysis.
    final state = EditorState();
    state.addClips([
      state.makeClip(
        sourcePath: '/media/match_final.mp4',
        fileName: 'match_final.mp4',
        sourceDuration: const Duration(seconds: 754),
        sourceWidth: 1920,
        sourceHeight: 1080,
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            directClipService: _ShotDirectClipService(
              shotDir,
              frameFile.path,
              analysis: DirectClipAnalysis(
                moments: [
                  ClipMoment(
                    start: const Duration(seconds: 155),
                    end: const Duration(seconds: 185),
                    peakAt: const Duration(seconds: 165),
                    peakDb: -9,
                    louderDb: 18.4,
                    score: 92,
                    segments: const [
                      RecognizedSegment(
                        text: 'and that is the moment '
                            'everything changed',
                        start: Duration(seconds: 157),
                        end: Duration(seconds: 170),
                      ),
                    ],
                    title: 'and that is the moment '
                        'everything changed',
                  ),
                  ClipMoment(
                    start: const Duration(seconds: 430),
                    end: const Duration(seconds: 458),
                    peakAt: const Duration(seconds: 441),
                    peakDb: -12,
                    louderDb: 14.2,
                    score: 85,
                    segments: const [
                      RecognizedSegment(
                        text: 'you will not believe '
                            'what happens next',
                        start: Duration(seconds: 432),
                        end: Duration(seconds: 445),
                      ),
                    ],
                    title: 'you will not believe '
                        'what happens next',
                  ),
                  ClipMoment(
                    start: const Duration(seconds: 602),
                    end: const Duration(seconds: 631),
                    peakAt: const Duration(seconds: 612),
                    peakDb: -14,
                    louderDb: 11.6,
                    score: 78,
                    segments: const [
                      RecognizedSegment(
                        text: 'the crowd goes '
                            'absolutely wild tonight',
                        start: Duration(seconds: 604),
                        end: Duration(seconds: 616),
                      ),
                    ],
                    title: 'the crowd goes '
                        'absolutely wild tonight',
                  ),
                ],
                speechFound: true,
                speechNote: null,
              ),
            ),
            // Every file "exists": the open-time
            // missing-files check must not flag the seeded
            // clip's made-up path over the capture.
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Trim');
    // The Make Clips row stands low in the panel: scroll
    // it in and open the sheet.
    final clipsButton =
        find.byKey(const ValueKey<String>('trim-direct-clips'));
    await revealInVideoPanel(tester, 'trim-panel-scroll', clipsButton);
    await tester.tap(clipsButton);
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('direct-clips-sheet'))),
    );
    await pumpFrames(tester);
    // Run the Find: the canned analysis lands and the
    // list stands (the rows' thumbnails land a beat
    // after — the poll waits for the third row).
    await tester.tap(
      find.byKey(const ValueKey<String>('direct-clips-find')),
    );
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('direct-clips-row-2'))),
    );
    await pumpFrames(tester);
    // The sheet stands with its list: the honesty line,
    // the heard-words line, the scores in the open and
    // the Make button counting the three ticks.
    expect(
      find.byKey(const ValueKey<String>('direct-clips-sheet')),
      findsOneWidget,
    );
    expect(find.text('Make Clips'), findsOneWidget);
    expect(find.textContaining('no AI picks them'), findsOneWidget);
    expect(find.textContaining('Score 92'), findsOneWidget);
    expect(find.text('Make 3 clips'), findsOneWidget);
    // The thumbnails paint the real-time way (see the
    // Layout capture's note): two rounds, so the rows'
    // pictures are painted, not placeholders.
    await letPicturesPaint(tester);
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-80-playcut-clips.png');
  });

  // The wave-81 capture: the Make Clips sheet in sal's
  // real first-run situation — the phone's listener
  // does not support the chosen language (its note
  // standing in the open, the way his screenshot showed
  // it) and the video is evenly loud, so the list is
  // the Tier 2 loudest-parts fallback: the evenly-loud
  // line printed under the speech note, three wordless
  // moments with modest +3 dB facts, their loudness-
  // only labels standing, and their title fields
  // waiting empty for the user's own words.
  testWidgets('capture: the Make Clips Tier 2 list (evenly loud)',
      (tester) async {
    useReviewPhone(tester);
    // The same one-clip editor over a long video, the
    // Direct Clips seam faked with the Tier 2 analysis.
    final state = EditorState();
    state.addClips([
      state.makeClip(
        sourcePath: '/media/match_final.mp4',
        fileName: 'match_final.mp4',
        sourceDuration: const Duration(seconds: 754),
        sourceWidth: 1920,
        sourceHeight: 1080,
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            directClipService: _ShotDirectClipService(
              shotDir,
              frameFile.path,
              analysis: const DirectClipAnalysis(
                moments: [
                  ClipMoment(
                    start: Duration(seconds: 155),
                    end: Duration(seconds: 185),
                    peakAt: Duration(seconds: 165),
                    peakDb: -26.8,
                    louderDb: 3.2,
                    score: 9,
                    segments: [],
                    title: '',
                  ),
                  ClipMoment(
                    start: Duration(seconds: 430),
                    end: Duration(seconds: 460),
                    peakAt: Duration(seconds: 441),
                    peakDb: -27.2,
                    louderDb: 2.8,
                    score: 7,
                    segments: [],
                    title: '',
                  ),
                  ClipMoment(
                    start: Duration(seconds: 602),
                    end: Duration(seconds: 632),
                    peakAt: Duration(seconds: 612),
                    peakDb: -27.6,
                    louderDb: 2.4,
                    score: 6,
                    segments: [],
                    title: '',
                  ),
                ],
                speechFound: false,
                speechNote: 'This phone\u2019s speech listener '
                    'does not support English. These moments '
                    'are picked from loudness alone.',
                evenlyLoud: true,
              ),
            ),
            // Every file "exists": the open-time
            // missing-files check must not flag the seeded
            // clip's made-up path over the capture.
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Trim');
    // The Make Clips row stands low in the panel: scroll
    // it in and open the sheet.
    final clipsButton =
        find.byKey(const ValueKey<String>('trim-direct-clips'));
    await revealInVideoPanel(tester, 'trim-panel-scroll', clipsButton);
    await tester.tap(clipsButton);
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('direct-clips-sheet'))),
    );
    await pumpFrames(tester);
    // Run the Find: the Tier 2 list stands (the rows'
    // thumbnails land a beat after — the poll waits for
    // the third row).
    await tester.tap(
      find.byKey(const ValueKey<String>('direct-clips-find')),
    );
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('direct-clips-row-2'))),
    );
    await pumpFrames(tester);
    // The sheet stands with its fallback list: the
    // listener's note, the evenly-loud line, the modest
    // facts in the open and the Make button counting
    // the three ticks.
    expect(
      find.byKey(const ValueKey<String>('direct-clips-sheet')),
      findsOneWidget,
    );
    expect(find.text('Make Clips'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('direct-clips-tier-note')),
      findsOneWidget,
    );
    expect(
      find.text('This video is evenly loud, so these are '
          'simply its loudest parts.'),
      findsOneWidget,
    );
    expect(find.textContaining('does not support English'),
        findsOneWidget);
    expect(find.textContaining('Score 9'), findsOneWidget);
    expect(find.text('Make 3 clips'), findsOneWidget);
    // The thumbnails paint the real-time way: two
    // rounds, so the rows' pictures are painted, not
    // placeholders.
    await letPicturesPaint(tester);
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-81-direct-clips-fix.png');
  });

  // The wave-82 capture: the Make Clips sheet REOPENED
  // after the app died mid-batch on the phone — the
  // recovery state. The store is seeded with the dead
  // visit: its analysis, clip 1 made and saved, and a
  // step log that stops while drawing clip 2. The sheet
  // must stand the list and the finished clip back up,
  // print the recovery line naming the step, and hold
  // the other two moments ticked under a Make 2 clips
  // button.
  testWidgets('capture: the Make Clips recovery after a stopped batch',
      (tester) async {
    useReviewPhone(tester);
    // The made clip's file: it must really stand on
    // disk, or the restore honestly drops it. Written
    // synchronously — a test body's awaited IO never
    // completes in the fake-async zone.
    final madeFile = File('${shotDir.path}/dc_made_1.mp4');
    madeFile.writeAsBytesSync(const [1, 2, 3]);
    // The three spoken moments the dead visit listed.
    ClipMoment shotMoment(int startSec, String title) {
      return ClipMoment(
        start: Duration(seconds: startSec),
        end: Duration(seconds: startSec + 30),
        peakAt: Duration(seconds: startSec + 10),
        peakDb: -10,
        louderDb: 20,
        score: 90 - startSec ~/ 100,
        segments: [
          RecognizedSegment(
            text: title,
            start: Duration(seconds: startSec + 2),
            end: Duration(seconds: startSec + 12),
          ),
        ],
        title: title,
      );
    }

    final moments = [
      shotMoment(100, 'the charge begins at dawn'),
      shotMoment(1000, 'the bridge cannot hold'),
      shotMoment(2000, 'the last stand at the river'),
    ];
    final analysis = DirectClipAnalysis(
      moments: moments,
      speechFound: true,
      speechNote: null,
    );
    // The dead visit, as the store holds it.
    final store = FakeDirectClipSessionStore(
      session: DirectClipSession(
        sourcePath: '/media/match_final.mp4',
        sourceDurationMs: 754000,
        sourceWidth: 1920,
        sourceHeight: 1080,
        languageTag: 'en',
        analysis: analysis,
        count: 3,
        tickedStartsMs: {100000, 1000000, 2000000},
        titles: const {},
        made: [
          DirectClipMadeEntry(
            momentStartMs: 100000,
            clip: MadeClip(
              filePath: madeFile.path,
              title: 'the charge begins at dawn',
              duration: const Duration(seconds: 30),
              width: 1080,
              height: 1920,
              hasAudio: true,
              faceLayout: false,
            ),
            used: false,
          ),
        ],
      ),
      logLines: const [
        'analysis started',
        'analysis done',
        'batch started: 3',
        'clip 1 of 3: working',
        'clip 1 of 3: face',
        'clip 1 of 3: saved',
        'clip 2 of 3: working',
        'clip 2 of 3: draw',
      ],
    );
    final state = EditorState();
    state.addClips([
      state.makeClip(
        sourcePath: '/media/match_final.mp4',
        fileName: 'match_final.mp4',
        sourceDuration: const Duration(seconds: 754),
        sourceWidth: 1920,
        sourceHeight: 1080,
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: MemoryKeyValueStore(),
            thumbnailService: FakeThumbnailService([frameFile]),
            filterPreviewService:
                FakeFilterPreviewService(frameFile),
            directClipService: _ShotDirectClipService(
              shotDir,
              frameFile.path,
              analysis: analysis,
            ),
            directClipSessionStore: store,
            // Every file "exists" (see the wave-81 shot).
            fileExists: (_) => true,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await openVideoTool(tester, 'Trim');
    final clipsButton =
        find.byKey(const ValueKey<String>('trim-direct-clips'));
    await revealInVideoPanel(tester, 'trim-panel-scroll', clipsButton);
    await tester.tap(clipsButton);
    // The restore lands: the recovery line stands.
    await pumpUntil(
      tester,
      () => found(
          find.byKey(const ValueKey<String>('direct-clips-recovery'))),
    );
    await pumpFrames(tester);
    // The state the capture must show: the line naming
    // the step and clip, the finished clip standing,
    // and the rest still ticked under Make 2 clips.
    expect(
      find.text('Last time, making clips stopped while '
          'drawing the title and captions for clip 2 of 3. '
          'The finished clip is saved below — the rest are '
          'still ticked, so tap Make to carry on.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('direct-clips-result-0')),
      findsOneWidget,
    );
    expect(find.text('Make 2 clips'), findsOneWidget);
    // The pictures paint the real-time way.
    await letPicturesPaint(tester);
    await letPicturesPaint(tester);

    // Write the review capture.
    await captureApp(tester, 'wave-82-make-clips-recovery.png');
  });
}

// The shot's scene service (wave 79): the flow fake,
// except its frame grab hands back the harness's drawn
// frame — so the sheet's stage in the capture shows the
// same picture the other sheets show, not the fake's
// 1x1 placeholder.
class _ShotSceneService extends FakePhotoSceneService {
  _ShotSceneService(super.dir, this.framePath);

  // The drawn frame the grab copies.
  final String framePath;

  @override
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
  }) async {
    // Remember the ask, like the fake's own grab does.
    grabAsks.add((videoPath, at));
    // The grabbed frame: a copy of the drawn frame.
    final out = '${dir.path}/grab_shot.jpg';
    await File(framePath).copy(out);
    return out;
  }
}

// The shot's Direct Clips service (wave 80): the flow
// fake, except its frame grab hands back a copy of the
// harness's drawn frame — so the moment rows in the
// capture show the same picture the other sheets show,
// not the fake's 1x1 placeholder. (Each grab copies to
// its own name: the sheet deletes its thumbnails when
// it closes, and the shared frame must survive.)
class _ShotDirectClipService extends FakeDirectClipService {
  _ShotDirectClipService(super.dir, this.framePath, {super.analysis});

  // The drawn frame the grabs copy.
  final String framePath;

  @override
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
    int? maxLongSide,
  }) async {
    // Remember the ask, like the fake's own grab does.
    grabAsks.add((videoPath, at));
    grabMaxLongSides.add(maxLongSide);
    // The grabbed frame: a copy of the drawn frame,
    // under this grab's own name.
    final out = '${dir.path}/dc_grab_shot_${grabAsks.length}.jpg';
    await File(framePath).copy(out);
    return out;
  }
}

// An HTTP client that answers every request with the
// given PNG bytes (the wave-63 capture's thumbnail): the
// test binding's built-in HTTP answer is an error page, so
// without this the confirm card's picture could never
// paint in a capture. Only the members the image loader
// touches are real; the rest fall to Fake's noSuchMethod.

// The override's client: every URL opens the one request.
class _ThumbnailHttpClient extends Fake implements HttpClient {
  // The bytes the request's response serves.
  final List<int> bytes;

  _ThumbnailHttpClient(this.bytes);

  // The framework's shared image client is created with
  // autoUncompress set to false: the setter must exist and
  // accept, or the client creation itself throws and every
  // picture falls back.
  @override
  bool get autoUncompress => false;

  @override
  set autoUncompress(bool value) {}

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _ThumbnailHttpRequest(bytes);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _ThumbnailHttpRequest(bytes);

  @override
  void close({bool force = false}) {}
}

// The override's request: closing it answers the response.
class _ThumbnailHttpRequest extends Fake implements HttpClientRequest {
  // The bytes the response serves.
  final List<int> bytes;

  _ThumbnailHttpRequest(this.bytes);

  @override
  HttpHeaders get headers => _ThumbnailHttpHeaders();

  @override
  Future<HttpClientResponse> close() async =>
      _ThumbnailHttpResponse(bytes);
}

// The override's headers: the image loader sets none that
// matter here, so every write is simply accepted.
class _ThumbnailHttpHeaders extends Fake implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
}

// The override's response: a 200 stream of the PNG bytes.
class _ThumbnailHttpResponse extends Fake implements HttpClientResponse {
  // The bytes this response streams.
  final List<int> bytes;

  _ThumbnailHttpResponse(this.bytes);

  @override
  int get statusCode => 200;

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}
