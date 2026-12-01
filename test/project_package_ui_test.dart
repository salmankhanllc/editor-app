// project_package_ui_test.dart — Project packages (wave 15) in
// the Library tab: the menu's Share project package item, the
// size-first confirm dialog (with a missing file named), the
// build + share hand-off, and the header's Import package
// button bringing a project back into the library.
//
// The package flows do REAL file work (measuring, zipping,
// unpacking), which the widget tests' fake-async zone cannot
// finish on its own — so, like the TikTok and export-shelf
// tests, the flows are driven with runAsync polling: tap, then
// pump in real time until the flow's result is on screen.

import 'dart:io';

import 'package:editor/engine/project_package.dart';
import 'package:editor/main.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// The media channel the built package is shared through.
const MethodChannel _mediaChannel = MethodChannel('editor/media');

// A scratch folder for one test, removed when the test ends.
Directory scratch(String label) {
  // A fresh temp folder under the system's temp.
  final dir = Directory.systemTemp.createTempSync('editor_pkgui_${label}_');
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

// Pumps the real app over [kv], with the fake media services, a
// package service working over the given scratch folders, and
// the given package picker. Lets the shell's first loads land.
Future<void> pumpShell(
  WidgetTester tester, {
  required MemoryKeyValueStore kv,
  required Directory filesDir,
  required Directory cacheDir,
  Future<String?> Function()? packagePicker,
}) async {
  await tester.pumpWidget(EditorApp(
    keyValueStore: kv,
    thumbnailService: FakeThumbnailService(),
    filterPreviewService: FakeFilterPreviewService(),
    packageService: AppProjectPackageService(
      filesDirPath: () async => filesDir.path,
      cacheDirPath: () async => cacheDir.path,
    ),
    packagePicker: packagePicker,
  ));
  await tester.pumpAndSettle();
}

// Taps one destination in the bottom navigation bar, by its label.
Future<void> goToTab(WidgetTester tester, String label) async {
  // The label inside the NavigationBar (unambiguous).
  final destination = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
  expect(destination, findsOneWidget, reason: 'tab: $label');
  await tester.tap(destination);
  await tester.pumpAndSettle();
}

// Waits, in REAL time, until [condition] holds: the package
// flows' disk work finishes on the real event loop, so the wait
// steps out of the fake-async zone (runAsync) and pumps while
// polling — the TikTok test's pattern.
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

// Seeds the library with one project holding one real clip file
// of [bytes] bytes, named "Beach Trip".
Future<ProjectSummary> seedProject(
  MemoryKeyValueStore kv,
  Directory dir, {
  int bytes = 2048,
}) async {
  // The clip's file: real bytes on disk, so the package plan
  // measures a real size.
  final video = File('${dir.path}/beach.mp4')
    ..writeAsBytesSync(List.filled(bytes, 3));
  // The project: one clip, ten seconds.
  final project = Project(clips: [
    Clip(
      id: 'clip-1',
      sourcePath: video.path,
      fileName: 'beach.mp4',
      sourceDuration: const Duration(seconds: 10),
      trimStart: Duration.zero,
      trimEnd: const Duration(seconds: 10),
    ),
  ]);
  return ProjectLibrary(kv).create(name: 'Beach Trip', project: project);
}

// Opens the (single) project's Library menu.
Future<void> openMenu(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
}

// From the open menu, taps Share project package and waits for
// the confirm dialog (its Make package button) to arrive — the
// plan's disk measuring happens in between, in real time.
Future<void> openShareDialog(WidgetTester tester) async {
  await tester.tap(find.text('Share project package'));
  await pumpUntil(tester, () => found(find.text('Make package')));
  expect(find.text('Make package'), findsOneWidget);
}

void main() {
  // The share calls the media channel received, per test.
  final shareCalls = <String>[];

  setUp(() {
    shareCalls.clear();
    // The media channel: record shareFile, answer everything
    // with success (null).
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, (call) async {
      if (call.method == 'shareFile') {
        shareCalls.add((call.arguments as Map)['path'] as String);
      }
      return null;
    });
  });

  tearDown(() {
    // Unmock the channel again.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mediaChannel, null);
  });

  testWidgets('the Library menu offers Share project package',
      (tester) async {
    final kv = MemoryKeyValueStore();
    final dir = scratch('menu');
    await seedProject(kv, dir);
    await pumpShell(tester, kv: kv, filesDir: dir, cacheDir: dir);
    await goToTab(tester, 'Library');

    // The menu carries the package action beside the old ones.
    await openMenu(tester);
    expect(find.text('Share project package'), findsOneWidget);
    expect(find.text('Save this moment'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
  });

  testWidgets('the share dialog shows the size before anything '
      'is built — and Not now builds nothing', (tester) async {
    final kv = MemoryKeyValueStore();
    final dir = scratch('dialog');
    final cacheDir = scratch('dialogcache');
    await seedProject(kv, dir, bytes: 2048);
    await pumpShell(tester, kv: kv, filesDir: dir, cacheDir: cacheDir);
    await goToTab(tester, 'Library');

    // Menu → Share project package → the dialog.
    await openMenu(tester);
    await openShareDialog(tester);

    // The dialog leads with the measured size (2048 bytes =
    // "2 KB") and the promise that originals are untouched.
    expect(find.textContaining('copies of its 1 video/song file'),
        findsOneWidget);
    expect(find.textContaining('about 2 KB in total'), findsOneWidget);
    expect(
      find.textContaining('Your original files are not changed.'),
      findsOneWidget,
    );
    // Nothing was built or shared yet.
    expect(shareCalls, isEmpty);
    expect(cacheDir.listSync(), isEmpty);

    // Not now: still nothing built, still nothing shared.
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(shareCalls, isEmpty);
    expect(cacheDir.listSync(), isEmpty);
  });

  testWidgets('Make package builds the ZIP in the cache folder '
      'and hands it to the share sheet', (tester) async {
    final kv = MemoryKeyValueStore();
    final dir = scratch('build');
    final cacheDir = scratch('buildcache');
    await seedProject(kv, dir);
    await pumpShell(tester, kv: kv, filesDir: dir, cacheDir: cacheDir);
    await goToTab(tester, 'Library');

    // Menu → Share project package → Make package.
    await openMenu(tester);
    await openShareDialog(tester);
    await tester.tap(find.text('Make package'));
    // The build (real zipping) and the share hand-off land in
    // real time.
    await pumpUntil(tester, () => shareCalls.isNotEmpty);

    // One share, of a real package file inside the cache folder.
    expect(shareCalls.length, 1);
    final shared = File(shareCalls.single);
    expect(shared.path.startsWith(cacheDir.path), isTrue);
    expect(shared.path.endsWith('_package.zip'), isTrue);
    // The checks below read the file for real — inside runAsync,
    // where real futures can complete (a plain await here would
    // wait forever in the fake-async zone).
    final exists = await tester.runAsync(() => shared.exists());
    expect(exists, isTrue);
    // And it really is one of our packages.
    final reader = await tester.runAsync(() => StoredZipReader.open(shared));
    expect(reader!.hasEntry('package.json'), isTrue);
    expect(reader.hasEntry('project.json'), isTrue);
    expect(reader.hasEntry('media/0_beach.mp4'), isTrue);
  });

  testWidgets('the share dialog names a missing file before '
      'anything is built', (tester) async {
    final kv = MemoryKeyValueStore();
    final dir = scratch('gone');
    final summary = await seedProject(kv, dir);
    // The clip's file leaves the phone AFTER the project was
    // saved: the stored payload still names it.
    final payload = await ProjectLibrary(kv).loadPayloadJson(summary.id);
    final clipPath =
        (payload!['clips'] as List).single['sourcePath'] as String;
    File(clipPath).deleteSync();
    await pumpShell(tester, kv: kv, filesDir: dir, cacheDir: dir);
    await goToTab(tester, 'Library');

    // Menu → Share project package → the dialog.
    await openMenu(tester);
    await openShareDialog(tester);

    // The dialog names the missing file and what its absence
    // means for the imported project.
    expect(
      find.textContaining('One file is missing: beach.mp4'),
      findsOneWidget,
    );
    expect(
      find.textContaining('that clip will be empty in the imported project'),
      findsOneWidget,
    );
  });

  testWidgets('Import package adds the project to the library '
      'and it opens in the editor', (tester) async {
    // A package prepared BEFORE the app starts: a project with
    // one (empty) clip file, exported by the service itself.
    final dir = scratch('import');
    final senderKv = MemoryKeyValueStore();
    await seedProject(senderKv, dir, bytes: 0);
    final senderLibrary = ProjectLibrary(senderKv);
    final summaries = await senderLibrary.list();
    final payload =
        await senderLibrary.loadPayloadJson(summaries.single.id);
    // The payload the package will be built from (the seed just
    // wrote it, so it is certainly there).
    final payloadMap = payload!;
    final service = AppProjectPackageService(
      filesDirPath: () async => dir.path,
      cacheDirPath: () async => dir.path,
    );
    // The build does real disk work — inside runAsync, where
    // real futures can complete.
    final zipFile = (await tester.runAsync(() async {
      // Measure, then build.
      final plan = await service.planExport(payloadMap);
      return service.buildExport(
        projectName: 'Beach Trip',
        payloadJson: payloadMap,
        plan: plan,
      );
    }))!;

    // The app under test: an empty library, a picker that hands
    // back the prepared package.
    final kv = MemoryKeyValueStore();
    final filesDir = scratch('importfiles');
    await pumpShell(
      tester,
      kv: kv,
      filesDir: filesDir,
      cacheDir: dir,
      packagePicker: () async => zipFile.path,
    );
    await goToTab(tester, 'Library');
    expect(find.text('No projects yet — start your first video.'),
        findsOneWidget);

    // Import package (the header button) — the unpacking is
    // real disk work, so the result line is awaited in real time.
    await tester
        .tap(find.byKey(const ValueKey<String>('library-import-package')));
    await pumpUntil(
      tester,
      () => found(find.text('Imported “Beach Trip”.')),
    );

    // The result line names the imported project...
    expect(find.text('Imported “Beach Trip”.'), findsOneWidget);
    // ...the library really holds it...
    final library = ProjectLibrary(kv);
    final imported = await library.list();
    expect(imported.length, 1);
    expect(imported.single.name, 'Beach Trip');
    // ...and its row is on the Library tab.
    final row = find.descendant(
      of: find.byType(ListTile),
      matching: find.text('Beach Trip'),
    );
    expect(row, findsOneWidget);

    // Tapping the row opens the project in the editor.
    await tester.tap(row);
    await pumpUntil(tester, () => found(find.byType(HomeScreen)));
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('Import package refuses a file that is not a '
      'package, in plain words', (tester) async {
    // A text file wearing a .zip name.
    final dir = scratch('refuse');
    final fake = File('${dir.path}/notes.zip')
      ..writeAsStringSync('just some notes');
    final kv = MemoryKeyValueStore();
    await pumpShell(
      tester,
      kv: kv,
      filesDir: dir,
      cacheDir: dir,
      packagePicker: () async => fake.path,
    );
    await goToTab(tester, 'Library');

    // Import package → the plain refusal, and no project.
    await tester
        .tap(find.byKey(const ValueKey<String>('library-import-package')));
    await pumpUntil(
      tester,
      () => found(find.text('This file is not an Editor project package.')),
    );
    expect(
      find.text('This file is not an Editor project package.'),
      findsOneWidget,
    );
    expect(await ProjectLibrary(kv).list(), isEmpty);
  });
}
