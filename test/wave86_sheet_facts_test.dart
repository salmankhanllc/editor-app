// wave86_sheet_facts_test.dart — WAVE 86's sheet
// wiring: a Make Clips render is handed the source
// video's own title and its channel (for a style's
// title card), and the picked style rides along —
// proven through the fake service's recorded asks,
// the sheet tests' standing way.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  testWidgets('a Showcase render is handed the source facts',
      (tester) async {
    // A tall phone surface, so the whole sheet stands
    // on screen at once (the sheet tests' habit).
    tester.view.physicalSize = const Size(1080, 2800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // The scratch folder for the fake service.
    final dir = Directory.systemTemp.createTempSync('wave86_sheet_');
    addTearDown(() => dir.deleteSync(recursive: true));

    // One spoken moment for the sheet to list.
    final moment = ClipMoment(
      start: const Duration(seconds: 100),
      end: const Duration(seconds: 130),
      peakAt: const Duration(seconds: 110),
      peakDb: -10,
      louderDb: 20,
      score: 80,
      segments: const [
        RecognizedSegment(
          text: 'a big moment',
          start: Duration(seconds: 102),
          end: Duration(seconds: 112),
        ),
      ],
      title: 'a big moment',
    );
    final service = FakeDirectClipService(
      dir,
      analysis: DirectClipAnalysis(
        moments: [moment],
        speechFound: true,
        speechNote: null,
      ),
    );

    // Open the sheet over a launcher button, with the
    // source facts a download home hands in.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  enableDrag: false,
                  builder: (_) => DirectClipsSheet(
                    videoName: 'Big Jets of the World',
                    sourcePath: '/video.mp4',
                    sourceDuration: const Duration(seconds: 3600),
                    sourceWidth: 1920,
                    sourceHeight: 1080,
                    introText: 'Make short clips from this video.',
                    service: service,
                    sourceAuthor: 'Aircraft Weekly',
                    useLabel: 'Save to Gallery',
                    closeOnUse: false,
                    onUseClip: (_) async {},
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Pick Showcase in the Style picker.
    await tester.tap(
      find.byKey(const ValueKey<String>('direct-clips-style-showcase')),
    );
    await tester.pumpAndSettle();

    // Find the moments, then make the ticked one.
    await tester.tap(find.byKey(const ValueKey<String>('direct-clips-find')));
    await tester.pumpAndSettle();
    // The sheet grew taller (the wave 93 template
    // cards): bring the Make button into view first.
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('direct-clips-make')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('direct-clips-make')));
    await tester.pumpAndSettle();

    // The render was asked once, wearing Showcase,
    // and handed the source video's own title and its
    // channel for the style's title card.
    expect(service.renderStyles.length, 1);
    expect(service.renderStyles.single?.id, 'showcase');
    expect(
      service.renderSourceFacts.single,
      ('Big Jets of the World', 'Aircraft Weekly'),
    );
  });
}
