// direct_clips_clipper_test.dart — WAVE 80: the
// PlayCut door's "Download and make clips" path.
//
// Over the fake clipper source and the fake Direct
// Clips service, proves: the button stands on the
// confirm card only when a service was handed in; the
// download lands first and the Make Clips sheet opens
// over the landed file; opening a made clip pops the
// screen with THE CLIP's facts (the shell starts its
// project from the made file); and closing the sheet
// without a pick pops with the download's own facts —
// the plain flow's outcome, the downloaded video
// untouched either way.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/ui/clipper_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// The link the tests paste (the fake source answers
// any valid id with its canned facts).
const _link = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';

// Steps out of the fake-async zone (runAsync) and pumps
// while polling until [condition] holds — the clipper
// flow tests' pattern, for flows that do real disk work
// (the fake download writes a real file).
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int tries = 160,
}) async {
  await tester.runAsync(() async {
    for (var i = 0; i < tries; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });
  await tester.pump();
}

// True when [finder] currently matches anything.
bool found(Finder finder) => finder.evaluate().isNotEmpty;

// One spoken moment for the sheet to list.
DirectClipAnalysis oneMoment() {
  return DirectClipAnalysis(
    moments: [
      ClipMoment(
        start: const Duration(seconds: 100),
        end: const Duration(seconds: 130),
        peakAt: const Duration(seconds: 110),
        peakDb: -10,
        louderDb: 20,
        score: 80,
        segments: const [
          RecognizedSegment(
            text: 'the big moment lands here',
            start: Duration(seconds: 102),
            end: Duration(seconds: 112),
          ),
        ],
        title: 'the big moment lands here',
      ),
    ],
    speechFound: true,
    speechNote: null,
  );
}

// What the pushed Clipper screen popped with, once it
// pops (the launcher records it here).
class _Door {
  // The popped result (null until the pop, and null
  // when the pop carried nothing).
  ClipperResult? result;

  // True once the screen has popped.
  bool popped = false;
}

// Pumps a launcher that pushes the Clipper screen,
// fetches the canned video onto its confirm card, and
// answers the door the pop will land in.
Future<_Door> _pumpDoor(
  WidgetTester tester, {
  required FakeClipperSource source,
  required FakeDirectClipService? service,
}) async {
  final door = _Door();
  // A tall phone surface, so the card and the sheet
  // stand fully on screen.
  tester.view.physicalSize = const Size(1080, 2800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () async {
                door.result =
                    await Navigator.of(context).push<ClipperResult>(
                  MaterialPageRoute(
                    builder: (_) => ClipperScreen(
                      source: source,
                      directClipService: service,
                    ),
                  ),
                );
                door.popped = true;
              },
              child: const Text('Open PlayCut'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open PlayCut'));
  await tester.pumpAndSettle();
  // Fetches the canned video onto the confirm card.
  await tester.enterText(
    find.byKey(const ValueKey<String>('clipper-link-field')),
    _link,
  );
  await tester.tap(find.byKey(const ValueKey<String>('clipper-fetch')));
  await tester.pumpAndSettle();
  return door;
}

void main() {
  // The scratch folder the fakes write into.
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dc_clipper_test');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  testWidgets('make clips: download → sheet → made clip pops the screen',
      (tester) async {
    final source = FakeClipperSource(dir);
    final service = FakeDirectClipService(dir, analysis: oneMoment());
    final door = await _pumpDoor(tester, source: source, service: service);
    // The button stands on the confirm card.
    expect(
      find.byKey(const ValueKey<String>('clipper-make-clips')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('clipper-make-clips')));
    // The download lands, then the sheet opens over it.
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('direct-clips-sheet'))),
    );
    // Let the sheet's slide-in finish before tapping
    // inside it (a mid-animation tap can miss its mark).
    await tester.pumpAndSettle();
    expect(service.analyseAsks, isEmpty);
    // Find, make, and open the clip.
    await tester.tap(find.byKey(const ValueKey<String>('direct-clips-find')));
    await tester.pumpAndSettle();
    // The analysis was asked about the DOWNLOADED file.
    expect(service.analyseAsks.single.$1, endsWith('.mp4'));
    // The sheet grew taller (the wave 93 template
    // cards): bring the Make button into view first.
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('direct-clips-make')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('direct-clips-make')));
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('direct-clips-result-0'))),
    );
    expect(service.renderAsks, hasLength(1));
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('direct-clips-use-0')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('direct-clips-use-0')));
    await tester.pumpAndSettle();
    // The screen popped with the MADE clip's facts.
    expect(door.popped, isTrue);
    final result = door.result!;
    expect(result.filePath, contains('dc_fake_'));
    expect(result.title, 'the big moment lands here');
    expect(result.width, 1080);
    expect(result.height, 1920);
  });

  testWidgets('closing the sheet without a pick pops with the download',
      (tester) async {
    final source = FakeClipperSource(dir);
    final service = FakeDirectClipService(dir, analysis: oneMoment());
    final door = await _pumpDoor(tester, source: source, service: service);
    await tester.tap(find.byKey(const ValueKey<String>('clipper-make-clips')));
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('direct-clips-sheet'))),
    );
    // Let the sheet's slide-in finish before tapping
    // inside it.
    await tester.pumpAndSettle();
    // Close the sheet untouched.
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    // The screen popped with the download's own facts:
    // the canned title and the picked quality's frame.
    expect(door.popped, isTrue);
    final result = door.result!;
    expect(result.title, 'Fake Stream Title');
    expect(result.width, 1280);
    expect(result.height, 720);
    expect(result.filePath, isNot(contains('dc_fake_')));
    // Nothing was analysed or rendered.
    expect(service.analyseAsks, isEmpty);
    expect(service.renderAsks, isEmpty);
  });

  testWidgets('no service handed in: no make-clips button', (tester) async {
    final source = FakeClipperSource(dir);
    await _pumpDoor(tester, source: source, service: null);
    expect(
      find.byKey(const ValueKey<String>('clipper-make-clips')),
      findsNothing,
    );
    // The plain Download button stands as ever.
    expect(
      find.byKey(const ValueKey<String>('clipper-download')),
      findsOneWidget,
    );
  });
}
