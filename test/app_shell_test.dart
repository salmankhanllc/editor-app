// app_shell_test.dart — the app shell (shell wave): the app opens
// on Home with four tabs; every tab renders at the two smallest
// phone sizes without overflow; the Home recents row opens a
// saved project in the editor with its clips; New Video → editor
// → back leaves the project in the Library; the Library menu's
// rename/duplicate/delete flows work; a template start creates a
// project carrying the look; the Me tab tells the truth signed
// out and signed in.

import 'dart:io';

import 'package:editor/account/account_store.dart';
import 'package:editor/main.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/structural_template.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/project_library.dart';
import 'package:editor/ui/app_shell.dart';
import 'package:editor/ui/help_center_screen.dart';
import 'package:editor/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Pumps the real app over [kv] (a fresh fake when omitted), with
// the fake media services, and lets the shell's first loads land.
Future<MemoryKeyValueStore> pumpShell(
  WidgetTester tester, {
  MemoryKeyValueStore? kv,
}) async {
  // The store the app will run over.
  final store = kv ?? MemoryKeyValueStore();
  await tester.pumpWidget(EditorApp(
    keyValueStore: store,
    thumbnailService: FakeThumbnailService(),
    filterPreviewService: FakeFilterPreviewService(),
  ));
  await tester.pumpAndSettle();
  return store;
}

// Taps one destination in the bottom navigation bar, by its label.
Future<void> goToTab(WidgetTester tester, String label) async {
  // The label inside the NavigationBar (tab titles in the app bar
  // can share a word with a label; the bar is unambiguous).
  final destination = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
  expect(destination, findsOneWidget, reason: 'tab: $label');
  await tester.tap(destination);
  await tester.pumpAndSettle();
}

// Seeds the library with one project holding one real 10-second
// clip, the way a user's saved work looks. Returns the project's
// summary. The clip's file is a real (empty) temp file — the
// library's lenient load drops clips whose files are gone, so a
// fake path would silently empty the project.
Future<ProjectSummary> seedProject(
  WidgetTester tester,
  MemoryKeyValueStore kv, {
  String name = 'Beach Trip',
}) async {
  // The temp stand-in for the user's video.
  final dir = Directory.systemTemp.createTempSync('editor_shell_');
  addTearDown(() => dir.deleteSync(recursive: true));
  final video = File('${dir.path}/beach.mp4')..writeAsBytesSync([]);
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
  return ProjectLibrary(kv).create(name: name, project: project);
}

// Seeds the library with one project started from the Beat Cuts
// structural template, already holding [clipCount] clips (each a
// real temp file, trimmed to 1 second — the store drops clips
// whose files are gone, as in seedProject above). Returns the
// project's summary.
Future<ProjectSummary> seedPlannedProject(
  WidgetTester tester,
  MemoryKeyValueStore kv, {
  required int clipCount,
  String name = 'Beat Project',
}) async {
  // The temp stand-ins for the user's videos.
  final dir = Directory.systemTemp.createTempSync('editor_shell_');
  addTearDown(() => dir.deleteSync(recursive: true));
  // The project: Beat Cuts' seeded shape, with clips laid in.
  final template =
      structuralTemplates.firstWhere((t) => t.id == 'beat-cuts');
  final clips = <Clip>[];
  for (var i = 0; i < clipCount; i++) {
    // This clip's real (empty) file.
    final video = File('${dir.path}/clip$i.mp4')..writeAsBytesSync([]);
    clips.add(Clip(
      id: 'clip-${i + 1}',
      sourcePath: video.path,
      fileName: 'clip$i.mp4',
      sourceDuration: const Duration(seconds: 10),
      trimStart: Duration.zero,
      trimEnd: const Duration(seconds: 1),
    ));
  }
  final project =
      template.seedProject(Project.empty()).copyWith(clips: clips);
  return ProjectLibrary(kv).create(name: name, project: project);
}

void main() {
  testWidgets('the app opens on Home with four tabs', (tester) async {
    await pumpShell(tester);

    // The shell: a bottom navigation bar with the four tabs.
    expect(find.byType(NavigationBar), findsOneWidget);
    for (final label in ['Home', 'Templates', 'Library', 'Me']) {
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: 'tab: $label',
      );
    }
    // Home's furniture: the big New Video card, the recents
    // heading with its honest empty line, and the shortcuts.
    expect(
      find.byKey(const ValueKey<String>('home-new-video')),
      findsOneWidget,
    );
    expect(find.text('Recent projects'), findsOneWidget);
    expect(
      find.text('No projects yet — your videos will appear here.'),
      findsOneWidget,
    );
    expect(find.text('My Projects'), findsOneWidget);
    expect(find.text('Help'), findsOneWidget);
  });

  testWidgets('all four tabs render at 320x568 and 360x640',
      (tester) async {
    // Each supported small size gets the full tour: any
    // RenderFlex overflow on any tab fails the test.
    for (final size in [const Size(320, 568), const Size(360, 640)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // A fresh app at this size (with one project seeded, so the
      // Home row and the Library list render their full shapes).
      final kv = MemoryKeyValueStore();
      await seedProject(tester, kv);
      await pumpShell(tester, kv: kv);
      expect(tester.takeException(), isNull, reason: 'Home at $size');

      // Every tab in turn.
      for (final label in ['Templates', 'Library', 'Me', 'Home']) {
        await goToTab(tester, label);
        expect(tester.takeException(), isNull, reason: '$label at $size');
      }
    }
  });

  testWidgets(
      'damaged saved data everywhere: the app still opens cleanly '
      'on Home (QA wave data-safety pass)', (tester) async {
    // Every store the app reads at start-up holds garbage: the
    // library index, the pre-library single save, the accounts
    // list, a defaults value, and the saved photo edit. A real
    // phone can reach this state (a killed write, a restored
    // backup); the app must open on Home regardless — never on a
    // crash or a frozen first frame.
    final kv = MemoryKeyValueStore();
    kv.data['projects.index'] = 'this is not json {';
    kv.data['project.current'] = '{"clips": 42}';
    kv.data['accounts.list'] = 'not json either [';
    kv.data['defaults.canvas'] = 'sideways';
    kv.data['photo.current'] = '{"filter": ';
    await pumpShell(tester, kv: kv);

    // Home, whole and honest: the New Video card, and the empty
    // line (the damaged saves held nothing the app could use).
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('home-new-video')),
      findsOneWidget,
    );
    expect(
      find.text('No projects yet — your videos will appear here.'),
      findsOneWidget,
    );
    // The Library tab agrees: an empty, working library.
    await goToTab(tester, 'Library');
    expect(tester.takeException(), isNull);
    expect(
      find.text('No projects yet — start your first video.'),
      findsOneWidget,
    );
    // And the Me tab opens Settings without the damaged account
    // data taking anything down.
    await goToTab(tester, 'Me');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home recents show a saved project and open its editor',
      (tester) async {
    // One saved project with a real clip.
    final kv = MemoryKeyValueStore();
    await seedProject(tester, kv);
    await pumpShell(tester, kv: kv);

    // The recents row names it, dated Today.
    expect(find.text('Beach Trip'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);

    // Tapping the card opens the editor ON that project: its clip
    // is on the timeline (the card names the file) and the status
    // line totals its length. (The card sits low on the page
    // since the photo doors joined Home — scroll it into view.)
    await tester.ensureVisible(find.text('Beach Trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beach Trip'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('1. beach.mp4'), findsOneWidget);
    expect(find.text('Total length: 10.0s'), findsOneWidget);
  });

  testWidgets(
      'New Video opens the editor; back returns and the project '
      'is in the Library', (tester) async {
    final kv = await pumpShell(tester);

    // Start a video from Home's big card. (The card sits low
    // on the page since the first-video card joined Home
    // above it — scroll it into view, the recents test's
    // habit.)
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('home-new-video')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('home-new-video')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    // The header carries the back button and the accent Export
    // button (checklist item 70). The back finder is scoped to
    // the app bar: the tool line's Move Left tool wears the same
    // arrow icon.
    final backButton = find.descendant(
      of: find.byType(AppBar),
      matching: find.byIcon(Icons.arrow_back),
    );
    expect(backButton, findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('header-export')),
      findsOneWidget,
    );
    expect(find.text('Export'), findsWidgets);

    // Back to the shell.
    await tester.tap(backButton);
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);

    // The project the card created is in the Library, first-named.
    await goToTab(tester, 'Library');
    expect(find.text('My Project'), findsOneWidget);
    // And it really is in the store, not just painted.
    expect((await ProjectLibrary(kv).list()).length, 1);
  });

  testWidgets('Library rename flow renames the project',
      (tester) async {
    final kv = MemoryKeyValueStore();
    await seedProject(tester, kv);
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Library');
    expect(find.text('Beach Trip'), findsOneWidget);

    // The row's menu → Rename.
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();

    // The dialog holds the name in a field; type the new one, Save.
    // (The field is addressed inside the dialog: since wave 59
    // the Library tab carries a second TextField — its search
    // field — behind the dialog.)
    expect(find.text('Rename project'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Mountain Trip',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    // The list shows the new name, and the store agrees.
    expect(find.text('Mountain Trip'), findsOneWidget);
    expect(find.text('Beach Trip'), findsNothing);
    expect(
      (await ProjectLibrary(kv).list()).single.name,
      'Mountain Trip',
    );
  });

  testWidgets('Library duplicate flow adds a copy', (tester) async {
    final kv = MemoryKeyValueStore();
    await seedProject(tester, kv);
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Library');

    // The row's menu → Duplicate.
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();

    // Both the original and "<name> copy" are listed and stored.
    expect(find.text('Beach Trip'), findsOneWidget);
    expect(find.text('Beach Trip copy'), findsOneWidget);
    expect((await ProjectLibrary(kv).list()).length, 2);
  });

  testWidgets('Library delete flow removes only the project',
      (tester) async {
    final kv = MemoryKeyValueStore();
    await seedProject(tester, kv);
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Library');

    // The row's menu → Delete.
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    // The confirm dialog says the videos stay on the phone.
    expect(find.text('Delete this project?'), findsOneWidget);
    expect(
      find.textContaining('stay on your phone'),
      findsOneWidget,
    );
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    // Gone from the list (the empty state shows) and from the store.
    expect(find.text('Beach Trip'), findsNothing);
    expect(
      find.text('No projects yet — start your first video.'),
      findsOneWidget,
    );
    expect(await ProjectLibrary(kv).list(), isEmpty);
  });

  testWidgets('a template start creates a project with the look',
      (tester) async {
    final kv = await pumpShell(tester);
    await goToTab(tester, 'Templates');

    // The Looks section sits below the Video Templates: scroll
    // down to its honest framing line and the look's card.
    await tester.scrollUntilVisible(
      find.text(
        'Built-in looks — tap one to start a video with that style.',
      ),
      300,
      // The page's own Scrollable is the first of the list's
      // Scrollable descendants (the two grids have their own).
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey<String>('templates-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Built-in looks — tap one to start a video with that style.',
      ),
      findsOneWidget,
    );
    expect(find.text('Cinematic Fade'), findsOneWidget);

    // Tap the look: the confirm sheet asks first.
    await tester.tap(find.text('Cinematic Fade'));
    await tester.pumpAndSettle();
    expect(
      find.text('Start a new video with this look?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Start video'));
    await tester.pumpAndSettle();

    // The editor opened on the new project.
    expect(find.byType(HomeScreen), findsOneWidget);

    // And the project in the library carries the look: 16:9
    // canvas, Fade filter, Dissolve transition, Bar title.
    final library = ProjectLibrary(kv);
    final summaries = await library.list();
    expect(summaries.length, 1);
    final project = await library.load(summaries.single.id);
    expect(project, isNotNull);
    expect(project!.canvas, CanvasPreset.landscape169);
    expect(project.filter.preset, VideoFilterPreset.fade);
    expect(project.transition, TransitionKind.dissolve);
  });

  testWidgets(
      'the Templates tab shows Video Templates above the Looks',
      (tester) async {
    await pumpShell(tester);
    await goToTab(tester, 'Templates');

    // The structural section heads the page: its heading, its
    // framing line, the first template's card and its plan line.
    expect(find.text('Video Templates'), findsOneWidget);
    expect(
      find.text(
        'Ready-made edits — tap one, then add your clips '
        'into its places.',
      ),
      findsOneWidget,
    );
    // Scoped to the Templates page: since the Home template
    // strip (wave 40) the name also stands on Home, which the
    // IndexedStack keeps in the tree.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('templates-list')),
        matching: find.text('Beat Cuts'),
      ),
      findsOneWidget,
    );
    expect(find.text('6 clips • about 8 seconds'), findsOneWidget);

    // The Looks section lives further down the same page:
    // scrolling down to its heading proves it sits below. (The
    // scroll targets the heading itself — a look card sits a
    // whole tall cell below its heading, far enough that the
    // heading would already be gone from the tree again.)
    await tester.scrollUntilVisible(
      find.text('Looks'),
      300,
      // The page's own Scrollable is the first of the list's
      // Scrollable descendants (the two grids have their own).
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey<String>('templates-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Looks'), findsOneWidget);
    expect(
      find.text(
        'Built-in looks — tap one to start a video with that style.',
      ),
      findsOneWidget,
    );
    expect(find.text('Cinematic Fade'), findsOneWidget);
  });

  testWidgets(
      'a structural template start creates a planned project and '
      'the editor counts its places', (tester) async {
    final kv = await pumpShell(tester);
    await goToTab(tester, 'Templates');

    // Tap the template: the confirm sheet asks first, naming the
    // plan the user is agreeing to. (The finder is scoped to the
    // Templates page — Home's strip carries the same name since
    // wave 40, and the IndexedStack keeps both in the tree.)
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey<String>('templates-list')),
        matching: find.text('Beat Cuts'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Start a new video with this template?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Start video'));
    await tester.pumpAndSettle();

    // The editor opened, and its status line counts the places:
    // clip 1 of 6, about 1.2 seconds (Beat Cuts' first slot).
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(
      find.text('Clip 1 of 6 — about 1.2 seconds'),
      findsOneWidget,
    );

    // The project in the library carries the plan and the
    // template's pre-sets.
    final library = ProjectLibrary(kv);
    final summaries = await library.list();
    expect(summaries.length, 1);
    final project = await library.load(summaries.single.id);
    expect(project, isNotNull);
    expect(project!.templatePlan, isNotNull);
    expect(project.templatePlan!.templateId, 'beat-cuts');
    expect(
      project.templatePlan!.slots,
      [1.2, 0.8, 0.8, 1.6, 0.8, 2.4],
    );
    expect(project.title.text, 'WATCH THIS');
    expect(project.canvas, CanvasPreset.portrait916);
    expect(project.filter.preset, VideoFilterPreset.vivid);
  });

  // ---- Wave 40: Home's "Start from a template" strip -----------

  // The strip's own scrollable, for scrollUntilVisible (Home
  // keeps several scrollables alive at once).
  Finder stripScrollable() => find.descendant(
        of: find.byKey(const ValueKey<String>('home-template-strip')),
        matching: find.byType(Scrollable),
      );

  // One strip card, by its template id.
  Finder stripCard(String id) =>
      find.byKey(ValueKey<String>('home-template-$id'));

  // Scrolls the strip sideways until [card] is built and
  // visible. [delta] is signed: positive walks towards the last
  // card, negative back towards the first.
  Future<void> showStripCard(
    WidgetTester tester,
    Finder card, {
    double delta = 120,
  }) async {
    await tester.scrollUntilVisible(
      card,
      delta,
      scrollable: stripScrollable(),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Home\'s template strip shows all six templates with their '
      'slot counts in words', (tester) async {
    await pumpShell(tester);

    // The section stands on Home under its own heading.
    await tester.ensureVisible(find.text('Start from a template'));
    await tester.pumpAndSettle();
    expect(find.text('Start from a template'), findsOneWidget);

    // Every template has a card in the strip, wearing its name
    // and the slot count counted from its own slot list.
    for (final template in structuralTemplates) {
      await showStripCard(tester, stripCard(template.id));
      // The card, scoped by its key (the Templates tab carries
      // the same names elsewhere in the tree).
      final card = stripCard(template.id);
      expect(
        find.descendant(of: card, matching: find.text(template.name)),
        findsOneWidget,
        reason: template.name,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.text(template.slotsLabel),
        ),
        findsOneWidget,
        reason: '${template.name}: ${template.slotsLabel}',
      );
    }
    // The words themselves at the strip's two ends (the strip
    // builds only the cards in view, so each end is visited):
    // Beat Cuts counts 6, Before & After counts 2. (The exact
    // word for every template is pinned in the model tests.)
    final strip = find.byKey(const ValueKey<String>('home-template-strip'));
    await showStripCard(tester, stripCard('beat-cuts'), delta: -120);
    expect(
      find.descendant(of: strip, matching: find.text('6 clips')),
      findsOneWidget,
    );
    await showStripCard(tester, stripCard('before-after'));
    expect(
      find.descendant(of: strip, matching: find.text('2 clips')),
      findsOneWidget,
    );
  });

  testWidgets(
      'a Home template start creates a project named after the '
      'template and opens the editor on its first place',
      (tester) async {
    final kv = await pumpShell(tester);

    // Bring the strip into view and tap the Trailer card.
    await tester.ensureVisible(find.text('Start from a template'));
    await tester.pumpAndSettle();
    await showStripCard(tester, stripCard('trailer'));
    await tester.tap(stripCard('trailer'));
    await tester.pumpAndSettle();

    // The same confirm sheet the Templates tab shows, naming
    // the plan (Trailer: 4 slots totalling 11.5s → "about 12").
    expect(
      find.text('Start a new video with this template?'),
      findsOneWidget,
    );
    expect(find.text('4 clips • about 12 seconds'), findsOneWidget);
    await tester.tap(find.text('Start video'));
    await tester.pumpAndSettle();

    // The editor opened on the planned project, counting its
    // first place (Trailer's first slot is 3 seconds).
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(
      find.text('Clip 1 of 4 — about 3 seconds'),
      findsOneWidget,
    );

    // The project is in the library, named after its template,
    // carrying the template's plan and shape.
    final library = ProjectLibrary(kv);
    final summaries = await library.list();
    expect(summaries.length, 1);
    expect(summaries.single.name, 'Trailer 1');
    final project = await library.load(summaries.single.id);
    expect(project, isNotNull);
    expect(project!.templatePlan, isNotNull);
    expect(project.templatePlan!.templateId, 'trailer');
    expect(project.templatePlan!.slots, [3.0, 2.5, 2.0, 4.0]);
    expect(project.canvas, CanvasPreset.landscape169);

    // Back on the shell, the Library lists it under that name.
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.arrow_back),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsNothing);
    await goToTab(tester, 'Library');
    expect(find.text('Trailer 1'), findsOneWidget);
  });

  testWidgets(
      'a second Home start from the same template numbers the '
      'name (Trailer 2)', (tester) async {
    final kv = await pumpShell(tester);

    // Start Trailer from Home twice, returning to the shell
    // between the two starts.
    for (var round = 0; round < 2; round++) {
      await tester.ensureVisible(find.text('Start from a template'));
      await tester.pumpAndSettle();
      await showStripCard(tester, stripCard('trailer'));
      await tester.tap(stripCard('trailer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start video'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.arrow_back),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsNothing);
    }

    // Both projects are in the store, numbered without repeats.
    final names = [
      for (final summary in await ProjectLibrary(kv).list())
        summary.name,
    ];
    expect(names.toSet(), {'Trailer 1', 'Trailer 2'});
  });

  testWidgets(
      'cancelling the Home template confirm sheet creates nothing',
      (tester) async {
    final kv = await pumpShell(tester);

    // Tap the first strip card (Beat Cuts), then "Not now".
    await tester.ensureVisible(find.text('Start from a template'));
    await tester.pumpAndSettle();
    await tester.tap(stripCard('beat-cuts'));
    await tester.pumpAndSettle();
    expect(
      find.text('Start a new video with this template?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    // Still on the shell, and the library is still empty — the
    // cancelled start left no half-made project behind.
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(await ProjectLibrary(kv).list(), isEmpty);
  });

  testWidgets(
      'a partly filled template project counts its next place',
      (tester) async {
    // A Beat Cuts project with one clip already in.
    final kv = MemoryKeyValueStore();
    await seedPlannedProject(tester, kv, clipCount: 1);
    await pumpShell(tester, kv: kv);

    // Open it from Home's recents: the status line points at the
    // SECOND slot (0.8s), not the first. (Scroll the card into
    // view first — it sits low on the page now.)
    await tester.ensureVisible(find.text('Beat Project'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beat Project'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(
      find.text('Clip 2 of 6 — about 0.8 seconds'),
      findsOneWidget,
    );
  });

  testWidgets(
      'a fully filled template project shows its total length',
      (tester) async {
    // A Beat Cuts project with all six places filled (six
    // 1-second clips, so the total reads 6.0s).
    final kv = MemoryKeyValueStore();
    await seedPlannedProject(tester, kv, clipCount: 6);
    await pumpShell(tester, kv: kv);

    // Open it: no places left, so the status line is the plain
    // total length again — the plan has given up its place.
    // (Scroll the card into view first — it sits low now.)
    await tester.ensureVisible(find.text('Beat Project'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beat Project'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Total length: 6.0s'), findsOneWidget);
    expect(find.textContaining('Clip 1 of 6'), findsNothing);
  });

  testWidgets('the Help shortcut opens the Help Center',
      (tester) async {
    await pumpShell(tester);
    // Home's Help shortcut → the Help Center doorway. The
    // shortcuts grid sits low on Home's scrolling page, so bring
    // the tile into view first, like a user's thumb-scroll would.
    await tester.ensureVisible(find.text('Help'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Help'));
    await tester.pumpAndSettle();
    expect(find.byType(HelpCenterScreen), findsOneWidget);
    expect(find.text("Beginner's Guide"), findsOneWidget);
    expect(find.text('FAQ & troubleshooting'), findsOneWidget);
  });

  testWidgets('Me tab signed out offers sign-in, Help and Settings',
      (tester) async {
    await pumpShell(tester);
    await goToTab(tester, 'Me');

    // The signed-out header and the two real rows — and no
    // paid-tier card anywhere.
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Help Center'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.textContaining('Version'), findsOneWidget);
    expect(find.textContaining('Pro'), findsNothing);
  });

  testWidgets('Me tab signed in shows the name, email and initial',
      (tester) async {
    // An account, created and signed in through the real store.
    final kv = MemoryKeyValueStore();
    final error = await AccountStore(kv)
        .signUp('Test User', 'user@example.com', 'secret123');
    expect(error, isNull);
    await pumpShell(tester, kv: kv);
    await goToTab(tester, 'Me');

    // The header greets the user: initial, name, email.
    expect(find.text('Test User'), findsOneWidget);
    expect(find.text('user@example.com'), findsOneWidget);
    expect(find.text('T'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
  });

  group('formatRelativeDate', () {
    // A fixed "now" so the cases never drift with the clock.
    final now = DateTime(2026, 11, 29, 15, 30);

    test('today and yesterday', () {
      expect(formatRelativeDate(DateTime(2026, 11, 29, 9, 0), now),
          'Today');
      expect(formatRelativeDate(DateTime(2026, 11, 28, 23, 0), now),
          'Yesterday');
    });

    test('days and weeks', () {
      expect(formatRelativeDate(DateTime(2026, 11, 26), now),
          '3 days ago');
      expect(formatRelativeDate(DateTime(2026, 11, 22), now),
          '1 week ago');
      expect(formatRelativeDate(DateTime(2026, 11, 15), now),
          '2 weeks ago');
    });

    test('older than a month is a plain date', () {
      expect(formatRelativeDate(DateTime(2026, 10, 12), now),
          '12 October 2026');
    });
  });
}
