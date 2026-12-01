// clipper_screen_test.dart — the Clipper door's screen
// states and its flow through the real shell (wave 63),
// all over the fake source: the link field's refusal, the
// fetch failures named, the confirm card with the fake's
// facts, the download's progress and Cancel, the failure
// note, and — through the real app — a finished download
// becoming a project named after the video, open in the
// editor with the downloaded file as its first clip.
// Wave 66 adds the quality flow: the picker listing every
// option with the tallest selected, a pick retargeting
// the chips and the download, a pair's Merging phase and
// part cleanup (on success, on a mid-sound cancel, and on
// a failed merge that starts no project).
//
// No test touches the network: the source is
// FakeClipperSource throughout, and its canned thumbnail
// URL is unroutable, so the card's picture fallback is what
// stands in for the thumbnail.

import 'dart:io';

import 'package:editor/clipper/clipper_source.dart';
import 'package:editor/main.dart';
import 'package:editor/models/project.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/clipper_screen.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// The link the tests paste: a valid watch link for the id
// the fake answers to.
const _link = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';

// Pumps a fixed stretch of frames instead of
// pumpAndSettle: a screen mid-download can hold an
// animating progress bar, which never settles.
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// Steps out of the fake-async zone (runAsync) and pumps
// while polling until [condition] holds — the flow tests'
// pattern, for flows that do real disk work (the fake
// download writes a real file).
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

// Pumps the Clipper screen alone over [source] in a plain
// app (the state tests' stage).
Future<void> pumpScreen(WidgetTester tester, FakeClipperSource source) async {
  await tester.pumpWidget(MaterialApp(
    home: ClipperScreen(source: source),
  ));
  await tester.pumpAndSettle();
}

// Types the link and taps Fetch, then lets the fetch land.
Future<void> fetchLink(WidgetTester tester, String link) async {
  await tester.enterText(
    find.byKey(const ValueKey<String>('clipper-link-field')),
    link,
  );
  await tester.tap(find.byKey(const ValueKey<String>('clipper-fetch')));
  await tester.pumpAndSettle();
}

void main() {
  // A scratch folder per test file run: the fake downloads
  // are written into it.
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('editor_clipper_');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  setUp(() {
    // The clipboard the Paste button reads (wave 65): the
    // platform channel is mocked to hand back the tests'
    // link, and the mock is retired after each test.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': _link};
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
  });

  testWidgets('the empty screen: the field, Fetch, and no card',
      (tester) async {
    await pumpScreen(tester, FakeClipperSource(dir));
    // The door's one-line promise and its controls stand.
    expect(find.text('YouTube link'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('clipper-fetch')),
      findsOneWidget,
    );
    // No fetch yet: no card, no error.
    expect(
      find.byKey(const ValueKey<String>('clipper-confirm-card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('clipper-error')),
      findsNothing,
    );
  });

  testWidgets('a link that is not YouTube is refused in plain words',
      (tester) async {
    final source = FakeClipperSource(dir);
    await pumpScreen(tester, source);
    await fetchLink(tester, 'https://vimeo.com/123456');
    // The refusal stands, naming what a real link looks like.
    expect(
      find.byKey(const ValueKey<String>('clipper-error')),
      findsOneWidget,
    );
    expect(find.textContaining('That is not a YouTube link'), findsOneWidget);
    // Nothing was fetched and no card stands.
    expect(source.fetchedIds, isEmpty);
    expect(
      find.byKey(const ValueKey<String>('clipper-confirm-card')),
      findsNothing,
    );
  });

  testWidgets('a failed fetch shows its own named reason', (tester) async {
    // The fake refuses the way a private video refuses.
    final source = FakeClipperSource(dir)
      ..fetchError = const ClipperException(
        ClipperErrorKind.unavailable,
        'This video is unavailable — it may be private or deleted.',
      );
    await pumpScreen(tester, source);
    await fetchLink(tester, _link);
    // The failure's own words are the line; no card stands.
    expect(
      find.text(
        'This video is unavailable — it may be private or deleted.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('clipper-confirm-card')),
      findsNothing,
    );
    // The fetch was asked for the link's id.
    expect(source.fetchedIds, ['dQw4w9WgXcQ']);
  });

  testWidgets('an age-restricted fetch says the app cannot sign in',
      (tester) async {
    final source = FakeClipperSource(dir)
      ..fetchError = const ClipperException(
        ClipperErrorKind.ageRestricted,
        'This video is age-restricted. This app cannot sign '
        'in to YouTube, so age-restricted videos cannot be '
        'fetched.',
      );
    await pumpScreen(tester, source);
    await fetchLink(tester, _link);
    expect(
      find.textContaining('cannot sign in to YouTube'),
      findsOneWidget,
    );
  });

  testWidgets('the confirm card shows the fetched video and its file',
      (tester) async {
    final source = FakeClipperSource(dir);
    await pumpScreen(tester, source);
    await fetchLink(tester, _link);
    // The card stands with the fake's facts: title, channel,
    // length, and the exact file (frame size, container,
    // size).
    expect(
      find.byKey(const ValueKey<String>('clipper-confirm-card')),
      findsOneWidget,
    );
    expect(find.text('Fake Stream Title'), findsOneWidget);
    expect(find.text('Fake Channel'), findsOneWidget);
    // Wave 65's dress: the length stands on the thumbnail
    // as its duration badge, and the file's facts stand as
    // spec chips (length, frame size, container, size).
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('clipper-duration-badge')),
        matching: find.text('12:34'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('clipper-spec-chips')),
      findsOneWidget,
    );
    expect(find.text('1280 × 720'), findsOneWidget);
    expect(find.text('MP4'), findsOneWidget);
    expect(find.text('about 10 MB'), findsOneWidget);
    // The Download button stands ready.
    expect(
      find.byKey(const ValueKey<String>('clipper-download')),
      findsOneWidget,
    );
  });

  testWidgets('the Paste button fills the field from the clipboard, '
      'and the pasted link fetches like a typed one', (tester) async {
    final source = FakeClipperSource(dir);
    await pumpScreen(tester, source);
    // The Paste button stands in the field's tail.
    expect(
      find.byKey(const ValueKey<String>('clipper-paste')),
      findsOneWidget,
    );
    // Press it: the clipboard's link lands in the field.
    await tester.tap(find.byKey(const ValueKey<String>('clipper-paste')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('clipper-link-field')),
    );
    expect(field.controller?.text, _link);
    // And the pasted link fetches exactly as a typed one
    // does: the card stands, asked for the link's id.
    await tester.tap(find.byKey(const ValueKey<String>('clipper-fetch')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('clipper-confirm-card')),
      findsOneWidget,
    );
    expect(source.fetchedIds, ['dQw4w9WgXcQ']);
  });

  testWidgets('the clear button stands over a full field and empties it',
      (tester) async {
    final source = FakeClipperSource(dir);
    await pumpScreen(tester, source);
    // An empty field carries no clear button.
    expect(
      find.byKey(const ValueKey<String>('clipper-clear')),
      findsNothing,
    );
    // Type: the button stands.
    await tester.enterText(
      find.byKey(const ValueKey<String>('clipper-link-field')),
      _link,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('clipper-clear')),
      findsOneWidget,
    );
    // Press it: the field empties and the button retires.
    await tester.tap(find.byKey(const ValueKey<String>('clipper-clear')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('clipper-link-field')),
    );
    expect(field.controller?.text, '');
    expect(
      find.byKey(const ValueKey<String>('clipper-clear')),
      findsNothing,
    );
  });

  testWidgets('Use a different link returns to the field', (tester) async {
    final source = FakeClipperSource(dir);
    await pumpScreen(tester, source);
    await fetchLink(tester, _link);
    // The button stands below the fold: scroll it into view
    // before the tap, the codebase's habit.
    await tester.ensureVisible(find.text('Use a different link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use a different link'));
    await tester.pumpAndSettle();
    // The card is gone; the field kept its text for a fix.
    expect(
      find.byKey(const ValueKey<String>('clipper-confirm-card')),
      findsNothing,
    );
    expect(find.text(_link), findsOneWidget);
  });

  testWidgets('a hanging download shows progress, and Cancel writes '
      'its outcome on the card', (tester) async {
    // The download hangs: only Cancel can end it.
    final source = FakeClipperSource(dir)..downloadsHang = true;
    await pumpScreen(tester, source);
    await fetchLink(tester, _link);
    // Start the download and let its first fraction land.
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-download')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('clipper-download')));
    await pumpFrames(tester);
    // The progress bar and the Cancel button stand; the
    // percentage speaks the fake's halfway fraction.
    expect(
      find.byKey(const ValueKey<String>('clipper-progress')),
      findsOneWidget,
    );
    expect(find.text('Downloading… 50%'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('clipper-cancel')),
      findsOneWidget,
    );
    // Cancel: the download is told, and the card returns
    // with the outcome written on it.
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-cancel')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey<String>('clipper-cancel')));
    await pumpFrames(tester);
    expect(source.downloads.single.cancelled, isTrue);
    expect(
      find.byKey(const ValueKey<String>('clipper-note')),
      findsOneWidget,
    );
    expect(find.text('Download cancelled.'), findsOneWidget);
    // Download stands ready again.
    expect(
      find.byKey(const ValueKey<String>('clipper-download')),
      findsOneWidget,
    );
  });

  testWidgets('a failed download writes its reason on the card',
      (tester) async {
    // The download fails the network way.
    final source = FakeClipperSource(dir)
      ..downloadError = const ClipperException(
        ClipperErrorKind.network,
        'Could not reach YouTube. Check your internet '
        'connection and try again.',
      );
    await pumpScreen(tester, source);
    await fetchLink(tester, _link);
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-download')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('clipper-download')));
    await pumpFrames(tester);
    // The card stands with the failure's own words, ready
    // to retry.
    expect(
      find.text(
        'Could not reach YouTube. Check your internet '
        'connection and try again.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('clipper-download')),
      findsOneWidget,
    );
  });

  testWidgets('a finished download pops the screen with its result',
      (tester) async {
    final source = FakeClipperSource(dir);
    // The result the push answers with (null until it pops).
    ClipperResult? popped;
    var poppedSet = false;
    // A host that pushes the screen the way the shell does
    // and keeps its answer.
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            popped = await Navigator.of(context).push<ClipperResult>(
              MaterialPageRoute<ClipperResult>(
                builder: (_) => ClipperScreen(source: source),
              ),
            );
            poppedSet = true;
          },
          child: const Text('Open Clipper'),
        ),
      ),
    ));
    await tester.tap(find.text('Open Clipper'));
    await tester.pumpAndSettle();
    // Fetch, then download (the fake writes a real file, so
    // the landing is polled in real time).
    await fetchLink(tester, _link);
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-download')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('clipper-download')));
    await pumpUntil(tester, () => poppedSet);
    // The screen popped with the file and the video's facts.
    expect(popped, isNotNull);
    expect(popped!.title, 'Fake Stream Title');
    expect(popped!.duration, const Duration(minutes: 12, seconds: 34));
    expect(popped!.width, 1280);
    expect(popped!.height, 720);
    expect(File(popped!.filePath).existsSync(), isTrue);
    expect(popped!.filePath, contains('dQw4w9WgXcQ'));
    // And the screen itself is gone (its exit animation is
    // given the frames to finish first — the pop's future
    // completes before the route leaves the tree).
    await pumpFrames(tester);
    expect(find.byType(ClipperScreen), findsNothing);
  });

  testWidgets('the quality picker lists every option, the tallest '
      'standing selected, and the chips speak for it', (tester) async {
    // The wave-66 facts: 1080p pair, 720p file, 360p WebM.
    final source = FakeClipperSource(dir)
      ..info = fakeClipperQualityInfo('dQw4w9WgXcQ');
    await pumpScreen(tester, source);
    await fetchLink(tester, _link);
    // The picker stands with one row per option.
    expect(
      find.byKey(const ValueKey<String>('clipper-quality-picker')),
      findsOneWidget,
    );
    for (var i = 0; i < 3; i++) {
      expect(
        find.byKey(ValueKey<String>('clipper-quality-$i')),
        findsOneWidget,
      );
    }
    expect(find.text('1080p'), findsOneWidget);
    expect(find.text('720p'), findsOneWidget);
    expect(find.text('360p'), findsOneWidget);
    // Each row names its finished container and total size.
    expect(find.text('MP4 · about 200 MB'), findsOneWidget);
    expect(find.text('MP4 · about 45 MB'), findsOneWidget);
    expect(find.text('WEBM · about 12 MB'), findsOneWidget);
    // The default is the tallest: the chips speak for the
    // 1080p pair (its frame, its container, its total).
    expect(find.text('1920 × 1080'), findsOneWidget);
    expect(find.text('about 200 MB'), findsOneWidget);
  });

  testWidgets('picking another quality retargets the chips and '
      'the download', (tester) async {
    // Downloads hang, so the started download can be read
    // without the flow running on.
    final source = FakeClipperSource(dir)
      ..info = fakeClipperQualityInfo('dQw4w9WgXcQ')
      ..downloadsHang = true;
    await pumpScreen(tester, source);
    await fetchLink(tester, _link);
    // Pick the 720p row: the chips re-speak for it at once.
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-quality-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('clipper-quality-1')));
    await tester.pumpAndSettle();
    expect(find.text('1280 × 720'), findsOneWidget);
    expect(find.text('about 45 MB'), findsOneWidget);
    // Download: the download that starts is for the PICKED
    // option, not the default.
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-download')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('clipper-download')));
    await pumpFrames(tester);
    expect(source.downloads, hasLength(1));
    expect(source.downloads.single.option.heightLabel, '720p');
    expect(source.downloads.single.option.isPair, isFalse);
  });

  testWidgets('a pair download shows its Merging phase, removes '
      'its parts, and pops with the pair facts', (tester) async {
    // The pair hangs in its merge, so the phase can be seen
    // standing before the test lets it finish.
    final source = FakeClipperSource(dir)
      ..info = fakeClipperQualityInfo('dQw4w9WgXcQ')
      ..hangDuringMerge = true;
    // The result the push answers with (null until it pops).
    ClipperResult? popped;
    var poppedSet = false;
    // A host that pushes the screen the way the shell does
    // and keeps its answer.
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            popped = await Navigator.of(context).push<ClipperResult>(
              MaterialPageRoute<ClipperResult>(
                builder: (_) => ClipperScreen(source: source),
              ),
            );
            poppedSet = true;
          },
          child: const Text('Open Clipper'),
        ),
      ),
    ));
    await tester.tap(find.text('Open Clipper'));
    await tester.pumpAndSettle();
    await fetchLink(tester, _link);
    // Download the default (the 1080p pair).
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-download')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('clipper-download')));
    // The pair's parts land (real dummy files — polled),
    // and the card turns to its merging line.
    await pumpUntil(tester, () => found(find.textContaining('Merging…')));
    expect(find.textContaining('Merging…'), findsOneWidget);
    final download = source.downloads.single;
    expect(download.option.isPair, isTrue);
    expect(download.currentStage, ClipperDownloadStage.merging);
    // Both part files stand on the disk mid-merge.
    expect(download.writtenPartPaths, hasLength(2));
    for (final path in download.writtenPartPaths) {
      expect(File(path).existsSync(), isTrue);
    }
    // Let the merge finish: the screen pops with the file.
    // (runAsync: the fake merge does real file work, which
    // the fake-async zone cannot advance on its own.)
    await tester.runAsync(() => download.succeed());
    await pumpUntil(tester, () => poppedSet);
    expect(popped, isNotNull);
    expect(popped!.width, 1920);
    expect(popped!.height, 1080);
    expect(File(popped!.filePath).existsSync(), isTrue);
    // The parts are gone: only the joined file stays.
    for (final path in download.writtenPartPaths) {
      expect(File(path).existsSync(), isFalse);
    }
  });

  testWidgets('cancelling during the sound part removes both '
      'parts and writes the outcome on the card', (tester) async {
    // The pair hangs mid-sound-part with a partial written.
    final source = FakeClipperSource(dir)
      ..info = fakeClipperQualityInfo('dQw4w9WgXcQ')
      ..hangDuringAudioPart = true;
    await pumpScreen(tester, source);
    await fetchLink(tester, _link);
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-download')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('clipper-download')));
    // The combined 60% lands (the hang's mark — polled,
    // the parts are real files).
    await pumpUntil(tester, () => found(find.text('Downloading… 60%')));
    final download = source.downloads.single;
    // Both part files stand: the whole picture part and
    // the partial sound part.
    expect(download.writtenPartPaths, hasLength(2));
    for (final path in download.writtenPartPaths) {
      expect(File(path).existsSync(), isTrue);
    }
    // Cancel: the download is told, both parts are removed,
    // and the card carries the outcome (the removal is real
    // file work, so the outcome is polled the runAsync way).
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-cancel')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey<String>('clipper-cancel')));
    await pumpUntil(tester, () => found(find.text('Download cancelled.')));
    expect(download.cancelled, isTrue);
    for (final path in download.writtenPartPaths) {
      expect(File(path).existsSync(), isFalse);
    }
    expect(find.text('Download cancelled.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('clipper-download')),
      findsOneWidget,
    );
  });

  testWidgets('a failed merge names its reason on the card and '
      'no project is started', (tester) async {
    // The merge fails with ffmpeg's (planted) real reason.
    final source = FakeClipperSource(dir)
      ..info = fakeClipperQualityInfo('dQw4w9WgXcQ')
      ..mergeError = const ClipperException(
        ClipperErrorKind.mergeFailed,
        'The picture and sound could not be joined into one '
        'file: Invalid data found when processing input',
      );
    // The host pattern: a pop would set the flag.
    var poppedSet = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            await Navigator.of(context).push<ClipperResult>(
              MaterialPageRoute<ClipperResult>(
                builder: (_) => ClipperScreen(source: source),
              ),
            );
            poppedSet = true;
          },
          child: const Text('Open Clipper'),
        ),
      ),
    ));
    await tester.tap(find.text('Open Clipper'));
    await tester.pumpAndSettle();
    await fetchLink(tester, _link);
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-download')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('clipper-download')));
    // The failure lands on the card as its note (the pair's
    // course does real file work — polled).
    await pumpUntil(
      tester,
      () => found(find.byKey(const ValueKey<String>('clipper-note'))),
    );
    // The named outcome, with ffmpeg's reason inside it.
    expect(
      find.text(
        'The picture and sound could not be joined into one '
        'file: Invalid data found when processing input',
      ),
      findsOneWidget,
    );
    // Nothing popped (no project is started from a failed
    // merge), the card stands, Download is ready again, and
    // the parts were removed.
    expect(poppedSet, isFalse);
    expect(find.byType(ClipperScreen), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('clipper-download')),
      findsOneWidget,
    );
    for (final path in source.downloads.single.writtenPartPaths) {
      expect(File(path).existsSync(), isFalse);
    }
  });

  testWidgets('through the real app: a download becomes a project '
      'open in the editor', (tester) async {
    // The real app over the fake store and media services,
    // with the fake Clipper source.
    final kv = MemoryKeyValueStore();
    final source = FakeClipperSource(dir);
    await tester.pumpWidget(EditorApp(
      keyValueStore: kv,
      thumbnailService: FakeThumbnailService(),
      filterPreviewService: FakeFilterPreviewService(),
      clipperSource: source,
    ));
    await tester.pumpAndSettle();

    // Home carries the Clipper door.
    await tester.ensureVisible(find.byKey(const ValueKey('home-clipper')));
    await tester.pumpAndSettle();
    expect(find.text('Clips from a stream link'), findsOneWidget);

    // Open the door, paste the link, fetch.
    await tester.tap(find.byKey(const ValueKey('home-clipper')));
    await tester.pumpAndSettle();
    expect(find.byType(ClipperScreen), findsOneWidget);
    await fetchLink(tester, _link);
    expect(find.text('Fake Stream Title'), findsOneWidget);

    // Download: the project is created and the editor opens
    // on it (real disk work — polled).
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clipper-download')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('clipper-download')));
    await pumpUntil(tester, () => found(find.byType(HomeScreen)));

    // The editor is open, and the Clipper screen is gone
    // (the routes' animations are given frames to finish —
    // a popped route leaves the tree only when its exit
    // animation ends).
    expect(find.byType(HomeScreen), findsOneWidget);
    await pumpFrames(tester);
    expect(find.byType(ClipperScreen), findsNothing);

    // The library holds exactly the new project: named
    // after the video, one clip — the downloaded file — on
    // the landscape canvas its frame asks for.
    final library = ProjectLibrary(kv);
    final summaries = await library.list();
    expect(summaries, hasLength(1));
    expect(summaries.single.name, 'Fake Stream Title');
    final project = await library.load(summaries.single.id);
    expect(project, isNotNull);
    expect(project!.canvas, CanvasPreset.landscape169);
    expect(project.clips, hasLength(1));
    final clip = project.clips.single;
    expect(clip.sourcePath, contains('dQw4w9WgXcQ_fake.mp4'));
    expect(clip.sourceDuration, const Duration(minutes: 12, seconds: 34));
    expect(clip.sourceWidth, 1280);
    expect(clip.sourceHeight, 720);
    expect(clip.hasAudio, isTrue);
    expect(File(clip.sourcePath).existsSync(), isTrue);
  });
}
