// brand_inheritance_test.dart — the My Brand title style seeds
// NEW projects only (wave 20): with a style chosen in the kit,
// the shell's New Video project starts with that recipe already
// in its title settings; a project that already existed keeps
// its own title untouched; and with no style chosen, a new
// project starts with the plain default title, exactly as
// before My Brand existed.

import 'package:editor/main.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/title_style_preset.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:editor/storage/project_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// Pumps the real app over [kv] with the fake media services and
// lets the shell's first loads land (the app shell tests' pump).
Future<void> pumpShell(WidgetTester tester, MemoryKeyValueStore kv) async {
  await tester.pumpWidget(EditorApp(
    keyValueStore: kv,
    thumbnailService: FakeThumbnailService(),
    filterPreviewService: FakeFilterPreviewService(),
  ));
  await tester.pumpAndSettle();
}

// Taps the Home tab's New Video card and lets the editor open
// (the project is created in the library at the tap).
Future<void> startNewVideo(WidgetTester tester) async {
  // The Home tab's big New Video card. (Since wave 46 the
  // first-video card stands above it on an empty library
  // and the card can sit below the fold — scroll it into
  // view before tapping, the shell tests' habit.)
  final newVideo = find.byKey(const ValueKey<String>('home-new-video'));
  expect(newVideo, findsOneWidget);
  await tester.ensureVisible(newVideo);
  await tester.pumpAndSettle();
  await tester.tap(newVideo);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a chosen style seeds a new project; an existing '
      'project keeps its own title', (tester) async {
    // The store, with Golden chosen as My title style.
    final kv = MemoryKeyValueStore();
    await BrandStore(kv).setTitleStyleId('golden');
    // A project that already exists, with its own plain title.
    final library = ProjectLibrary(kv);
    final existing = await library.create(
      name: 'Old One',
      project: Project.empty().copyWith(
        title: const TitleSettings(text: 'Mine'),
      ),
    );

    await pumpShell(tester, kv);
    await startNewVideo(tester);

    // Two projects now: the old one and the just-created one.
    final summaries = await library.list();
    expect(summaries.length, 2);
    final fresh = summaries.firstWhere((s) => s.id != existing.id);
    final freshProject = await library.load(fresh.id);
    expect(freshProject, isNotNull);
    // Its title IS the Golden recipe (the words stay unwritten).
    final recipe = titleStylePresetById('golden')!
        .applyTo(const TitleSettings());
    expect(freshProject!.title.text, '');
    expect(freshProject.title.style, recipe.style);
    expect(freshProject.title.color, recipe.color);
    expect(freshProject.title.size, recipe.size);
    expect(freshProject.title.letterSpacing, recipe.letterSpacing);
    expect(freshProject.title.allCaps, recipe.allCaps);
    expect(freshProject.title.animation, recipe.animation);
    expect(freshProject.title.customArgb, isNull);

    // The existing project is exactly as it was.
    final oldProject = await library.load(existing.id);
    expect(oldProject, isNotNull);
    expect(oldProject!.title.text, 'Mine');
    expect(oldProject.title.style, TitleStyle.plain);
    expect(oldProject.title.color, TitleColor.white);
  });

  testWidgets('no style chosen: a new project starts plainly',
      (tester) async {
    // A fresh store: no kit, no choice.
    final kv = MemoryKeyValueStore();
    await pumpShell(tester, kv);
    await startNewVideo(tester);

    // The one created project carries the default title.
    final library = ProjectLibrary(kv);
    final summaries = await library.list();
    expect(summaries.length, 1);
    final project = await library.load(summaries.single.id);
    expect(project, isNotNull);
    // The plain default title, field by field: no words, the
    // plain style, the built-in white, no brand colour.
    expect(project!.title.text, '');
    expect(project.title.style, TitleStyle.plain);
    expect(project.title.color, TitleColor.white);
    expect(project.title.customArgb, isNull);
  });
}
