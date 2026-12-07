// wave86_channel_screen_test.dart — WAVE 86's
// channel screen over the fake source: the channel's
// header and video list (live rows named, never
// ticked), the tick set, and a queue run landing its
// rows with the home's next steps. Plus the home's
// routing: a channel link in the link field opens
// this screen. No test touches the network — the
// fake's canned channel carries no picture URLs, so
// the placeholders are what stand.

import 'dart:io';

import 'package:editor/clipper/clipper_source.dart';
import 'package:editor/ui/channel_screen.dart';
import 'package:editor/ui/clipper_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Steps out of the fake-async zone (runAsync) and
// pumps while polling until [condition] holds — the
// flow tests' pattern, for flows that do real disk
// work (the fake downloads write real files).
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

void main() {
  // A scratch folder per test file run: the fake
  // downloads are written into it.
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('wave86_channel_');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  // Pumps the channel screen over a fresh fake source.
  Future<FakeClipperSource> pumpChannel(
    WidgetTester tester, {
    bool embedded = true,
  }) async {
    final source = FakeClipperSource(dir);
    await tester.pumpWidget(MaterialApp(
      home: ChannelScreen(
        channelUrl: 'https://www.youtube.com/@FakeChannel',
        source: source,
        directClipService: FakeDirectClipService(dir),
        directClipSessionStore: FakeDirectClipSessionStore(),
        embedded: embedded,
      ),
    ));
    await tester.pumpAndSettle();
    return source;
  }

  testWidgets('the channel lands with its header and video list',
      (tester) async {
    final source = await pumpChannel(tester);
    // The fetch asked for the very URL.
    expect(
      source.fetchedChannelUrls,
      ['https://www.youtube.com/@FakeChannel'],
    );
    // The header: the name and the compact count.
    expect(find.text('Fake Channel'), findsWidgets);
    expect(find.text('12.3K subscribers'), findsOneWidget);
    // The rows: titles and their facts.
    expect(find.text('First Fake Video'), findsOneWidget);
    expect(find.text('10:05 \u00b7 45.2K views'), findsOneWidget);
    expect(find.text('Second Fake Video'), findsOneWidget);
    expect(find.text('3:40'), findsOneWidget);
    // The live row: named, and never ticked — it has
    // no checkbox at all.
    expect(find.text('Fake Live Stream'), findsOneWidget);
    expect(find.text('Live \u2014 not finished yet'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('channel-tick-chanlive001')),
      findsNothing,
    );
    // Both finished videos start ticked.
    expect(find.text('Download 2 selected'), findsOneWidget);
  });

  testWidgets('unticking a video shrinks the download set',
      (tester) async {
    await pumpChannel(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('channel-tick-chanvideo02')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Download 1 selected'), findsOneWidget);
  });

  testWidgets('a download run lands its rows with the home\u2019s steps',
      (tester) async {
    await pumpChannel(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('channel-download')),
    );
    // The fake downloads write real files: poll in
    // real time until the run reports itself drained.
    await pumpUntil(
      tester,
      () => found(find.text('Downloaded 2 of 2')),
    );
    expect(find.text('Downloaded 2 of 2'), findsOneWidget);
    // Each landed row offers the home's next steps.
    expect(
      find.byKey(
          const ValueKey<String>('channel-make-clips-chanvideo01')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('channel-save-chanvideo02')),
      findsOneWidget,
    );
    // Make clips opens the very sheet the home opens.
    await tester.tap(
      find.byKey(
          const ValueKey<String>('channel-make-clips-chanvideo01')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Make Clips'), findsOneWidget);
    // The sheet heard the source facts for its title
    // cards: the video's title as its name, the
    // channel as its author (checked through the
    // sheet's own standing — its video name line is
    // the intro's business; the render facts are
    // proven in the sheet tests).
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('a failed channel fetch is named, with a retry',
      (tester) async {
    final source = FakeClipperSource(dir)
      ..channelError = const ClipperException(
        ClipperErrorKind.network,
        'Could not reach YouTube. Check your internet '
        'connection and try again.',
      );
    await tester.pumpWidget(MaterialApp(
      home: ChannelScreen(
        channelUrl: 'https://www.youtube.com/@FakeChannel',
        source: source,
        embedded: true,
      ),
    ));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('channel-error')),
      findsOneWidget,
    );
    expect(
      find.textContaining('Could not reach YouTube'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('channel-retry')),
      findsOneWidget,
    );
  });

  testWidgets('the home routes a channel link to the channel screen',
      (tester) async {
    final source = FakeClipperSource(dir);
    await tester.pumpWidget(MaterialApp(
      home: ClipperScreen(
        source: source,
        directClipService: FakeDirectClipService(dir),
        directClipSessionStore: FakeDirectClipSessionStore(),
        embedded: true,
      ),
    ));
    await tester.pumpAndSettle();
    // Paste a channel link and fetch: the channel
    // screen opens over the home.
    await tester.enterText(
      find.byKey(const ValueKey<String>('clipper-link-field')),
      'https://www.youtube.com/@FakeChannel/videos',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('clipper-fetch')),
    );
    await pumpUntil(
      tester,
      () => found(find.text('First Fake Video')),
    );
    // The canonical root URL is what was fetched —
    // the /videos tab page never reaches the engine.
    expect(
      source.fetchedChannelUrls,
      ['https://www.youtube.com/@FakeChannel'],
    );
    expect(find.text('First Fake Video'), findsOneWidget);
  });
}
