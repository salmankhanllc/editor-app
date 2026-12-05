// app_shell.dart — the app's root screen since the shell wave:
// a bottom NavigationBar with four tabs — Home, Templates,
// Library, Me — in the app's dark theme with the user's accent.
//
// Before this wave the app opened straight into the editor with
// ONE auto-saved project. The professional editors this app is
// modelled on (DEEP-TEARDOWN C1/C2, E1) all open on a shell: a
// home screen with a big New button and the recent drafts, a
// place where all drafts live, and an account tab. This shell is
// that shape, built only from things that are REAL here:
//
//   * Home — while the library is empty, a "Make your first
//     video" card (the three beginner steps, its Start running
//     the New Video flow — it never shows again once a project
//     exists); a big accent "New Video" card beside an
//     "Edit Photo" card (the photo editor's door: a remembered photo edit
//     resumes, a first tap picks a photo), and a second row of
//     one-job doors: "Make a Collage" (2–4 photos in one picture
//     — ui/collage_screen.dart) and "Photo to Video" (one photo
//     rendered into a silent clip that starts a new project),
//     and a third row's wide "Clipper" door (a YouTube stream
//     link downloaded into a new project — ui/clipper_screen.dart,
//     wave 63), a fourth row's wide "Teleprompter" door (wave 72),
//     and a fifth row's wide "Ask" door (wave 77 — quick commands
//     typed in plain words, routed into the real tools: its own
//     two doors from here, project jobs by opening the most
//     recent project with the command riding in),
//     a "Start from a template" strip (the six structural
//     templates as sideways cards — the Templates tab's own
//     start, without leaving Home; a project started here is
//     named after its template), the recent projects
//     (real thumbnails: the first frame of each project's first
//     clip, from the same ThumbnailService the timeline uses),
//     and a shortcuts grid whose tiles all go somewhere real.
//   * Templates — two sections: the structural Video Templates
//     (models/structural_template.dart — ready-made edits whose
//     slot plan rides in the project they start) above the
//     built-in look packages (models/template_package.dart):
//     honest built-in styles, not a fake cloud catalogue. Picking
//     either confirms, then creates a project pre-set with the
//     template or the look and opens the editor.
//   * Library — every project in the ProjectLibrary: thumbnail,
//     name, relative date, total length, and a menu (Open,
//     Rename, Duplicate, Save this moment, History, Share
//     project package, Delete). Deleting a project never deletes
//     the videos it used, and the dialog says so. History is the
//     project's saved moments
//     (ui/project_history_screen.dart): the project as a visit to
//     the editor found it, moments the user kept by hand, and the
//     present kept before each restore — each restorable in one
//     tap, so work survives the user's own mistakes. A project
//     can also leave the phone as ONE package file (its payload
//     plus copies of its media — engine/project_package.dart),
//     from the menu's Share project package; the tab's header
//     Import package button brings such a file back in. The
//     package's size is always shown before anything is built.
//   * Me — who is signed in on this phone (or the way to sign
//     in), the Help Center, Settings, and the version line. No
//     paid-tier card: the app is free (SPEC).
//
// The editor itself (ui/home_screen.dart's HomeScreen) is PUSHED
// from here for one project at a time: the shell builds its
// EditorState over the project's library slot, so every edit
// auto-saves into that slot (through the Settings auto-save
// switch, exactly as before), and the editor's back button pops
// back here, where the lists reload.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../account/account_store.dart';
import '../account/key_value_store.dart';
import '../clipper/clipper_source.dart';
import '../clipper/youtube_clipper_source.dart';
import '../engine/filter_preview_service.dart';
import '../engine/photo_preview_service.dart';
import '../engine/prompter_camera.dart';
import '../engine/photo_video_builder.dart';
import '../engine/photo_video_service.dart';
import '../engine/scene_service.dart';
import '../engine/direct_clip_service.dart';
import '../engine/direct_clip_session.dart';
import 'scene_sheet.dart';
import '../engine/project_package.dart';
import '../engine/thumbnail_service.dart';
import '../models/ask_commands.dart';
import '../models/clip.dart' as clip_model;
import '../models/photo_edit.dart';
import '../models/project.dart';
import '../models/structural_template.dart';
import '../models/template_package.dart';
import '../models/title_style_preset.dart';
import '../settings/editor_defaults.dart';
import '../settings/tool_line.dart';
import '../state/editor_state.dart';
import '../storage/brand_store.dart';
import '../storage/cache_store.dart';
import '../storage/media_saver.dart';
import '../storage/photo_store.dart';
import '../storage/project_library.dart';
import '../storage/prompter_scripts_store.dart';
import '../updates/update_service.dart';
import 'ask_sheet.dart';
import 'brand_screen.dart';
import 'help_center_screen.dart';
import 'clipper_screen.dart';
import 'collage_screen.dart';
import 'home_screen.dart';
import 'photo_editor_screen.dart';
import 'project_history_screen.dart';
import 'teleprompter_screen.dart';
import 'settings_screen.dart';
import 'app_theme.dart';
import 'design_widgets.dart';

// A project's library summary paired with its loaded payload, the
// way the lists need it (the payload gives the first clip for the
// thumbnail and the total length). A null project means the
// payload could not be read; the entry still lists, by name and
// date, and opening it starts from an empty project.
class _ProjectEntry {
  // The catalogue card (id, name, dates).
  final ProjectSummary summary;

  // The loaded project, or null when its payload was unreadable.
  final Project? project;

  const _ProjectEntry({required this.summary, required this.project});
}

// What a project's Library menu offers. (Open is also the row's
// own tap; it is in the menu too so the menu is the complete list
// of things you can do to a project.)
enum _ProjectMenuAction {
  open,
  rename,
  duplicate,
  saveMoment,
  history,
  sharePackage,
  delete,
}

// How the Library list is ordered (wave 59): the order the user
// picked from the sort choice beside the search field. The
// choice is remembered across restarts (the shell keeps it in
// the key-value store under "library.sort", saved as the enum's
// name — the DefaultsStore habit); the search text is NOT
// remembered, so a fresh visit always starts unfiltered.
enum LibrarySort {
  // Last changed first — the library's standing order, and the
  // fallback when no choice was ever saved (or the saved word
  // is one this build does not know).
  newestFirst('Newest first'),

  // Last changed LAST — the longest-untouched project leads,
  // so the list reads as a timeline of the work.
  oldestFirst('Oldest first'),

  // By name, A to Z, case folded ("apple" before "Banana").
  nameAZ('Name A–Z');

  // The words the sort choice shows for this order.
  final String label;

  const LibrarySort(this.label);

  // The order a stored word names. A missing or unknown word
  // reads as the standing order — a damaged preference can
  // never scramble the list (the DefaultsStore leniency).
  static LibrarySort fromStored(String? value) => values.firstWhere(
        (sort) => sort.name == value,
        orElse: () => newestFirst,
      );
}

// The Library list as the user currently sees it: [entries]
// filtered by the search words, then ordered by [sort]. This
// is a VIEW of copies — the given list is never reordered and
// nothing stored is ever touched: searching and sorting are
// looking, not editing (wave 59). The rows the tab builds from
// the result carry their whole entry, so every row action
// still lands on the project it names, by id, wherever the
// view has moved it.
List<_ProjectEntry> _libraryVisibleEntries(
  List<_ProjectEntry> entries,
  String query,
  LibrarySort sort,
) {
  // The search words, folded the way the names fold below:
  // surrounding spaces are not part of the search, and case
  // never matters ("BEACH" finds "Beach Trip").
  final needle = query.trim().toLowerCase();
  // Filter first: a NEW list holding the entries whose name
  // contains the words (an empty needle keeps everything).
  final visible = <_ProjectEntry>[
    for (final entry in entries)
      if (needle.isEmpty ||
          entry.summary.name.toLowerCase().contains(needle))
        entry,
  ];
  // Then order the copy. Every order ends in an id comparison,
  // so two projects that tie on the ordering fact still stand
  // in one fixed order, never in sort-algorithm weather.
  switch (sort) {
    case LibrarySort.newestFirst:
      visible.sort((a, b) {
        // Last changed first; a tie falls to the id.
        final byDate = b.summary.updatedAt.compareTo(a.summary.updatedAt);
        return byDate != 0
            ? byDate
            : a.summary.id.compareTo(b.summary.id);
      });
    case LibrarySort.oldestFirst:
      visible.sort((a, b) {
        // Last changed last; a tie falls to the id.
        final byDate = a.summary.updatedAt.compareTo(b.summary.updatedAt);
        return byDate != 0
            ? byDate
            : a.summary.id.compareTo(b.summary.id);
      });
    case LibrarySort.nameAZ:
      visible.sort((a, b) {
        // Names A to Z, case folded; ties (the same name
        // twice) fall to newest first, then the id.
        final byName = a.summary.name
            .toLowerCase()
            .compareTo(b.summary.name.toLowerCase());
        if (byName != 0) return byName;
        final byDate = b.summary.updatedAt.compareTo(a.summary.updatedAt);
        return byDate != 0
            ? byDate
            : a.summary.id.compareTo(b.summary.id);
      });
  }
  return visible;
}

// The "3 days ago" wording for a date, the way the project lists
// speak: Today / Yesterday / N days ago / N weeks ago for the
// recent past, then a plain full date. Calendar days are counted,
// not 24-hour spans, so something saved late last night is
// "Yesterday" this morning, as a person would say it.
String formatRelativeDate(DateTime then, DateTime now) {
  // Both dates at their calendar day's start.
  final thenDay = DateTime(then.year, then.month, then.day);
  final nowDay = DateTime(now.year, now.month, now.day);
  // Whole calendar days between them (never negative here — a
  // future date, e.g. a clock change, reads as Today).
  final days = nowDay.difference(thenDay).inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return '$days days ago';
  if (days < 30) {
    // Whole weeks: 1 week ago, 2 weeks ago, ...
    final weeks = days ~/ 7;
    return weeks == 1 ? '1 week ago' : '$weeks weeks ago';
  }
  // Older than a month: the plain date, "12 March 2026".
  const monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December',
  ];
  return '${then.day} ${monthNames[then.month - 1]} ${then.year}';
}

// The root shell widget. The app root (main.dart's EditorApp)
// builds it with the phone's real store; tests build it with a
// memory store and fake media services.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.keyValueStore,
    required this.autoSaveSwitch,
    this.thumbnailService,
    this.filterPreviewService,
    this.photoPreviewService,
    this.packageService,
    this.packagePicker,
    this.photoVideoService,
    this.photoVideoPicker,
    this.sceneService,
    this.clipperSource,
    this.directClipService,
    this.directClipSessionStore,
    this.prompterCamera,
    this.onAccentChanged,
  });

  // The key-value store the library, the defaults and the
  // accounts all live in.
  final KeyValueStore keyValueStore;

  // The Settings auto-save switch, shared with the editor: the
  // editor's auto-save writes through it into the open project's
  // library slot.
  final AutoSaveSwitch autoSaveSwitch;

  // Optional thumbnail service for the project cards (tests pass
  // a fake). Null = the real ffmpeg-backed service.
  final ThumbnailService? thumbnailService;

  // Optional filter-preview service, handed on to the editor.
  // Null = the real one.
  final FilterPreviewService? filterPreviewService;

  // Optional photo-preview service, handed on to the photo
  // editor. Null = the real one.
  final PhotoPreviewService? photoPreviewService;

  // Optional project-package service (Library's Share project
  // package / Import package). Null = the real one, which packs
  // into the platform's cache folder and unpacks into its files
  // folder.
  final ProjectPackageService? packageService;

  // Optional package-file picker for Import package: answers the
  // picked file's path, or null when the user cancels. Null =
  // the real file picker, pinned to .zip files.
  final Future<String?> Function()? packagePicker;

  // Optional photo-to-video renderer (Home's Photo to Video
  // door). Null = the real one, which renders into the app's
  // files folder through the platform runner.
  final PhotoToVideoService? photoVideoService;

  // Optional photo picker for the Photo to Video door: answers
  // the picked photo's path, or null when the user cancels.
  // Null = the real file picker, images only.
  final Future<String?> Function()? photoVideoPicker;

  // Optional 3D Photo Scene baker for the Photo to Video
  // door's scene choice (wave 79): films the picked photo
  // into a cinematic moving scene and opens a new project
  // holding it. Null = the real one, over the platform
  // runner and probe with the platform person segmenter.
  final PhotoSceneService? sceneService;

  // Optional YouTube source for the Clipper door (Home's
  // Clipper card): fetches a linked video's facts and
  // downloads it into a new project. Null = the real
  // YouTube source; tests pass a fake, so the door's flow
  // runs without the network.
  final ClipperSource? clipperSource;

  // Optional Direct Clips service (wave 80): the Clipper
  // door's "make clips" path and the editor's Trim panel
  // Make Clips section both run over it. Null = the real
  // platform service; tests pass a fake, so both flows
  // run without a real render.
  final DirectClipService? directClipService;

  // Optional Direct Clips session store (wave 82): the
  // sheet's on-disk memory, handed on to both homes with
  // the service. Null = the real app-files store.
  final DirectClipSessionStore? directClipSessionStore;

  // Optional camera for the Teleprompter door (Home's
  // Teleprompter card): the phone's camera behind its seam.
  // Null = the real plugin camera; tests pass a fake, so the
  // door's record flow runs without a phone.
  final PrompterCamera? prompterCamera;

  // Optional accent-change callback, handed on to Settings (via
  // the editor and the Me tab) so a pick recolours the app at once.
  final void Function(int argb)? onAccentChanged;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  // The store every project lives in.
  late final ProjectLibrary _library = ProjectLibrary(widget.keyValueStore);

  // The defaults new projects start from.
  late final DefaultsStore _defaultsStore =
      DefaultsStore(widget.keyValueStore);

  // The My Brand kit, over the same store: its chosen title
  // style seeds new projects (see _projectFromDefaults), and
  // its screen is a Me tab / Settings door away.
  late final BrandStore _brandStore = BrandStore(widget.keyValueStore);

  // The thumbnail service the project cards use.
  late final ThumbnailService _thumbnails =
      widget.thumbnailService ?? createDefaultThumbnailService();

  // The photo-preview service the photo editor uses.
  late final PhotoPreviewService _photoPreviews =
      widget.photoPreviewService ?? createDefaultPhotoPreviewService();

  // The project-package service (Share project package / Import
  // package): the one handed in, or the real platform one.
  late final ProjectPackageService _packages =
      widget.packageService ?? AppProjectPackageService();

  // The photo-to-video renderer (Home's Photo to Video door):
  // the one handed in, or the real platform one.
  late final PhotoToVideoService _photoVideos =
      widget.photoVideoService ?? createDefaultPhotoToVideoService();

  // The 3D Photo Scene baker (the Photo to Video door's
  // scene choice, wave 79): the one handed in, or the
  // real platform one.
  late final PhotoSceneService _scenes =
      widget.sceneService ?? createDefaultSceneService();

  // The YouTube source behind the Clipper door (Home's
  // Clipper card): the one handed in, or the real one.
  late final ClipperSource _clipper =
      widget.clipperSource ?? createDefaultClipperSource();

  // The Direct Clips service behind the Clipper door's
  // "make clips" path (wave 80): the one handed in, or
  // the real platform one. (The editor builds its own
  // over its own engine pieces when none is handed in —
  // the thumbnail-service pattern — so this instance
  // serves the Clipper door.)
  late final DirectClipService _directClips =
      widget.directClipService ?? createDefaultDirectClipService();

  // The Direct Clips session store (wave 82) both homes
  // hand the sheet: the one handed in, or the real
  // app-files store.
  late final DirectClipSessionStore _directClipSession =
      widget.directClipSessionStore ??
          createDefaultDirectClipSessionStore();

  // The camera behind the Teleprompter door (Home's
  // Teleprompter card): the one handed in, or the real one.
  late final PrompterCamera _prompterCamera =
      widget.prompterCamera ?? createDefaultPrompterCamera();

  // The Teleprompter's script shelf, over the shell's own
  // key-value store (the shelf other small saves live in).
  late final PrompterScriptsStore _prompterScripts =
      PrompterScriptsStore(widget.keyValueStore);

  // The media bridge the built package is handed to for sharing
  // (its shareFile route — the data export's own route).
  late final MediaSaver _mediaSaver = MediaSaver();

  // Which tab is showing: 0 Home, 1 Templates, 2 Library, 3 Me.
  int _tabIndex = 0;

  // The key the Library's sort choice is remembered under
  // (wave 59) — the app's dotted-key habit (cf. "defaults.*",
  // "projects.index"); the choice rides as the enum's name.
  static const String _librarySortKey = 'library.sort';

  // The Library list's current order (wave 59). Starts at the
  // standing order; the remembered choice replaces it when its
  // read lands (see _loadLibrarySort).
  LibrarySort _librarySort = LibrarySort.newestFirst;

  // The loaded library entries, newest first (empty until the
  // first load lands — the tabs show their empty states meanwhile,
  // which on a fresh install is also the truth).
  List<_ProjectEntry> _entries = const [];

  // Card thumbnails by project id: the first frame file of the
  // project's first clip, once the service has made it.
  final Map<String, File> _thumbFiles = {};

  // The signed-in user on this phone, or null (Me tab header).
  Account? _user;

  // The running version's label for the Me tab's version line
  // ('' until the read lands).
  String _versionLabel = '';

  // A counter that keeps a slow older reload from overwriting a
  // newer one's results.
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    // First load: the library (running the one-time migration of
    // the old single save), the account, and the version line.
    unawaited(_reload());
    unawaited(_loadAccount());
    unawaited(_loadVersion());
    // The Library's remembered sort choice (wave 59).
    unawaited(_loadLibrarySort());
  }

  // ---- loading ---------------------------------------------------

  // Reloads the project lists: the summaries, each payload, and
  // then (in the background) any missing card thumbnails. Any
  // failure leaves the previous entries in place — a store hiccup
  // must never blank the user's library.
  Future<void> _reload() async {
    // This load's ticket; a newer load invalidates it.
    final generation = ++_loadGeneration;
    try {
      // The summaries, newest first.
      final summaries = await _library.list();
      // Each summary's payload (null when unreadable).
      final loaded = <_ProjectEntry>[];
      for (final summary in summaries) {
        loaded.add(_ProjectEntry(
          summary: summary,
          project: await _library.load(summary.id),
        ));
      }
      // A newer load started meanwhile: let it win.
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _entries = loaded);
      // Thumbnails arrive as they are made.
      unawaited(_loadThumbnails(generation, loaded));
    } catch (_) {
      // Deliberately silent: the lists keep what they had (on the
      // first load, their honest empty states).
    }
  }

  // Makes the card thumbnails that are missing: for each project
  // with clips, the first frame of its first clip — the same
  // service and frames the editor's timeline shows.
  Future<void> _loadThumbnails(
    int generation,
    List<_ProjectEntry> entries,
  ) async {
    for (final entry in entries) {
      // Only projects with a readable payload and at least one
      // clip can have a frame; the rest keep the placeholder icon.
      final project = entry.project;
      if (project == null || project.clips.isEmpty) continue;
      // Already have this card's picture.
      if (_thumbFiles.containsKey(entry.summary.id)) continue;
      try {
        // The clip's frames; the card uses the first.
        final frames = await _thumbnails.thumbnailsFor(project.clips.first);
        // The shell moved on (or closed) while this was made.
        if (!mounted || generation != _loadGeneration) return;
        if (frames.isNotEmpty) {
          setState(() => _thumbFiles[entry.summary.id] = frames.first);
        }
      } catch (_) {
        // The service promises never to throw; if it ever did, the
        // card simply keeps its placeholder icon.
      }
    }
  }

  // Reads the Library's remembered sort choice (wave 59). A
  // store failure — or a word this build does not know — leaves
  // the standing order standing (LibrarySort.fromStored).
  Future<void> _loadLibrarySort() async {
    try {
      // The stored word (null = never chosen).
      final stored = await widget.keyValueStore.getString(_librarySortKey);
      if (!mounted) return;
      // The choice it names (the standing order when unnamed).
      final sort = LibrarySort.fromStored(stored);
      if (sort != _librarySort) setState(() => _librarySort = sort);
    } catch (_) {
      // Deliberately silent: the list simply opens newest first.
    }
  }

  // The user picked a Library order (wave 59): show it at once,
  // and remember it for the next launch. Picking the order that
  // already stands changes nothing and writes nothing.
  void _setLibrarySort(LibrarySort sort) {
    if (sort == _librarySort) return;
    setState(() => _librarySort = sort);
    unawaited(_persistLibrarySort(sort));
  }

  // Writes the sort choice to the store, in the background: a
  // failed write only means the next launch opens on the
  // standing order again — never worth breaking the list over.
  Future<void> _persistLibrarySort(LibrarySort sort) async {
    try {
      await widget.keyValueStore.setString(_librarySortKey, sort.name);
    } catch (_) {
      // Deliberately silent (see _setLibrarySort).
    }
  }

  // Reads who is signed in on this phone (Me tab header).
  Future<void> _loadAccount() async {
    try {
      // The current user, or null when signed out.
      final user = await AccountStore(widget.keyValueStore).currentUser();
      if (mounted) setState(() => _user = user);
    } catch (_) {
      // A store failure reads as signed out; Settings remains the
      // place that reports account problems properly.
    }
  }

  // Reads the running version for the Me tab's version line (the
  // same service and label Settings' About section shows).
  Future<void> _loadVersion() async {
    try {
      // The running version, e.g. "2.0.1 (build 15)".
      final version = await UpdateService().currentVersion();
      if (mounted) setState(() => _versionLabel = version.label);
    } catch (_) {
      // The line simply stays unlabelled.
    }
  }

  // ---- starting and opening projects ------------------------------

  // A fresh project seeded from the user's defaults (Settings →
  // Editing): their starting canvas and export quality.
  Future<Project> _projectFromDefaults() async {
    // The saved defaults (or the fallback when never saved).
    final defaults = await _defaultsStore.load();
    // The project as the defaults seed it.
    var project = Project.empty()
        .copyWith(canvas: defaults.canvas, quality: defaults.quality);
    // My Brand: when the kit names a title style, a NEW project
    // starts with that recipe already in its title settings
    // (the words stay the user's to type). An id this build
    // does not know — a kit saved by a newer build — simply
    // starts the project plainly. Existing projects are never
    // touched: this seed is the only place the choice lands.
    // (A template pick then lays its own look over this seed —
    // the template the user just tapped wins for its project,
    // title included, the way it always has.)
    final kit = await _brandStore.load();
    final styleId = kit.titleStyleId;
    if (styleId != null) {
      // The recipe the id names, when this build has it.
      final preset = titleStylePresetById(styleId);
      if (preset != null) {
        project = project.copyWith(title: preset.applyTo(project.title));
      }
    }
    return project;
  }

  // The name the next new project gets: "My Project" for the
  // first, then "My Project 2", "My Project 3", ... — always one
  // past the highest number already in the library, so names
  // never repeat even after renames and deletions.
  String _nextProjectName() {
    // The highest "My Project N" number in use (1 = plain).
    var highest = 0;
    // The plain and numbered name shapes.
    final pattern = RegExp(r'^My Project(?: (\d+))?$');
    for (final entry in _entries) {
      // This entry's number, when its name follows the pattern.
      final match = pattern.firstMatch(entry.summary.name);
      if (match == null) continue;
      final number =
          match.group(1) == null ? 1 : int.tryParse(match.group(1)!) ?? 1;
      if (number > highest) highest = number;
    }
    return highest == 0 ? 'My Project' : 'My Project ${highest + 1}';
  }

  // Home's New Video and the Library's + New: create a fresh
  // project from the defaults and open it in the editor.
  Future<void> _startNewVideo() async {
    // The seeded project and its library entry (created first, so
    // the project exists in the lists from the start — the way a
    // new draft exists the moment it is begun).
    final project = await _projectFromDefaults();
    final summary =
        await _library.create(name: _nextProjectName(), project: project);
    if (!mounted) return;
    await _openEditor(summary.id, project, summary.name);
  }

  // A Templates pick, confirmed: create a project pre-set with
  // the look and open it in the editor.
  Future<void> _startFromTemplate(TemplatePackage package) async {
    // The defaults-seeded project, with the look laid over it.
    final seeded = package.seedProject(await _projectFromDefaults());
    final summary =
        await _library.create(name: _nextProjectName(), project: seeded);
    if (!mounted) return;
    await _openEditor(summary.id, seeded, summary.name);
  }

  // A structural-template pick, confirmed: create a project
  // carrying the template's shape (its slot plan rides in the
  // project) and open it in the editor, where the user fills the
  // places with their own clips. [projectName] is the name the
  // new project is created under — Home's template strip passes
  // the template's own next name (see _nextTemplateProjectName);
  // the Templates tab passes nothing and keeps the plain
  // next-project name it has always used.
  Future<void> _startFromStructuralTemplate(
    StructuralTemplate template, {
    String? projectName,
  }) async {
    // The defaults-seeded project, with the template laid over it.
    final seeded = template.seedProject(await _projectFromDefaults());
    final summary = await _library.create(
      name: projectName ?? _nextProjectName(),
      project: seeded,
    );
    if (!mounted) return;
    await _openEditor(summary.id, seeded, summary.name);
  }

  // The name the next project started from [template] ON HOME
  // gets: the template's name, numbered — "Trailer 1", then
  // "Trailer 2", ... — the library's own naming habit (one past
  // the highest number already in use, so names never repeat)
  // with the template's name as the base instead of "My
  // Project". A project the user renamed to the plain template
  // name counts as number 1, like the plain "My Project" does in
  // _nextProjectName.
  String _nextTemplateProjectName(StructuralTemplate template) {
    // The highest "<Template> N" number in use (a plain
    // "<Template>" counts as 1).
    var highest = 0;
    // The plain and numbered name shapes for THIS template (its
    // name is escaped: "Before & After" carries no regex
    // specials today, but a future template's name might).
    final pattern =
        RegExp('^${RegExp.escape(template.name)}(?: (\\d+))?\$');
    for (final entry in _entries) {
      // This entry's number, when its name follows the pattern.
      final match = pattern.firstMatch(entry.summary.name);
      if (match == null) continue;
      final number =
          match.group(1) == null ? 1 : int.tryParse(match.group(1)!) ?? 1;
      if (number > highest) highest = number;
    }
    return '${template.name} ${highest + 1}';
  }

  // Opens one listed project in the editor.
  Future<void> _openProject(_ProjectEntry entry) async {
    // The payload as loaded by the lists; an unreadable one opens
    // as an empty project (its slot heals on the first edit's
    // auto-save).
    await _openEditor(
      entry.summary.id,
      entry.project ?? Project.empty(),
      entry.summary.name,
    );
  }

  // Pushes the editor for one project id. The EditorState is
  // built here, over the project's library slot: every committed
  // edit auto-saves into that slot while the Settings auto-save
  // switch is on. The shell owns the state and disposes it when
  // the editor pops; the lists then reload, so the project's new
  // date and thumbnail meet the user on the way back. The
  // project's library NAME rides along for the export presets'
  // {project} file-name token (the payload itself is nameless —
  // the name lives only in the library's index).
  Future<void> _openEditor(
    String projectId,
    Project project,
    String projectName, {
    // An Ask command chosen on Home (wave 77), riding
    // in to run as the editor opens (see _openAsk).
    AskIntent? askIntent,
  }) async {
    // The project as this visit opens it, encoded the same way
    // the stored payload is encoded: when the visit is over, the
    // stored payload is encoded and compared against this — a
    // difference means the visit changed the project, and the
    // OPENING state is then kept as a History moment, so the user
    // can always put the project back how it was when they
    // opened it (see _keepOpeningMoment below).
    final openingJson = jsonEncode(project.toJson());
    // The editing state for THIS project — a fresh one per open,
    // so a different project's clips, selection and undo history
    // can never leak into this session, and clip-id numbering
    // continues from this project's own clips (EditorState reads
    // them in its constructor).
    final state = EditorState(
      initialProject: project,
      onProjectChanged: (changed) {
        // The Settings auto-save switch gates every write.
        if (!widget.autoSaveSwitch.enabled) return;
        // Fire-and-forget into this project's own slot; a failed
        // write must never disturb the editing itself.
        unawaited(_library.save(projectId, changed));
      },
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        // The editor lives in the DARK world (wave 28): the
        // route is wrapped in the editor theme, so the editor
        // and everything it opens in place (dialogs, sheets —
        // modal routes capture this theme) are dark with the
        // fixed design cyan, whatever shell accent is picked.
        // Screens pushed ON from the editor as pages (Settings)
        // still land in the light shell theme, per the design.
        builder: (_) => Theme(
          data: buildEditorTheme(),
          child: HomeScreen(
            state: state,
            keyValueStore: widget.keyValueStore,
            thumbnailService: widget.thumbnailService,
            filterPreviewService: widget.filterPreviewService,
            autoSaveSwitch: widget.autoSaveSwitch,
            onAccentChanged: widget.onAccentChanged,
            // The header's back button returns here.
            onClose: () => Navigator.of(context).pop(),
            // The project's name, for the {project} name token.
            projectName: projectName,
            // The project's library id, for the header's Takes
            // button (wave 48): its takes live beside this slot.
            projectId: projectId,
            // The Ask command riding in from Home (wave
            // 77), if one does: the editor runs it as it
            // opens.
            initialAskIntent: askIntent,
            // The Direct Clips service for the Trim
            // panel's Make Clips section (wave 80): the
            // one handed in, or the editor's own over its
            // engine pieces.
            directClipService: widget.directClipService,
            // The session store rides with it (wave 82).
            directClipSessionStore: _directClipSession,
          ),
        ),
      ),
    );
    // The editor is gone: its state goes with it (the screen only
    // disposes states it created itself, and this one is ours).
    state.dispose();
    // If the visit changed the project, keep the opening state as
    // a History moment before the lists reload.
    await _keepOpeningMoment(projectId, project, openingJson);
    // The project's date (and maybe thumbnail) changed in there.
    if (mounted) unawaited(_reload());
  }

  // Keeps the state a just-finished editor visit OPENED with as a
  // History moment — but only when the visit actually changed the
  // project: the stored payload now must differ from the opening
  // payload. Both sides are compared as decoded-then-re-encoded
  // JSON, so the comparison is about the project's content, never
  // about stored formatting. An unchanged visit keeps nothing (a
  // moment of exactly what the project still is would be noise),
  // and with the auto-save switch off no write ever lands, so the
  // two sides always match and nothing is kept either. A failure
  // here is swallowed: History is a safety net, never a blocker
  // on the way back to the shell.
  Future<void> _keepOpeningMoment(
    String projectId,
    Project openingProject,
    String openingJson,
  ) async {
    try {
      // The project as it stands now, read back through the same
      // lenient decode the visit opened with.
      final current = await _library.load(projectId);
      // Encoded for the comparison (null when nothing readable is
      // stored — which also differs from any opening state).
      final currentJson =
          current == null ? null : jsonEncode(current.toJson());
      // Nothing changed in there: no moment to keep.
      if (currentJson == openingJson) return;
      // Keep the OPENING state: "put it back how it was when I
      // opened it" is the recovery that matters.
      await _library.addHistoryEntry(
        projectId,
        projectJson: openingProject.toJson(),
        note: ProjectLibrary.noteBeforeVisit,
      );
    } catch (_) {
      // Deliberately silent, like _reload: the return to the
      // shell must never be disturbed by the safety net.
    }
  }

  // ---- photo editing -------------------------------------------------

  // Home's Edit Photo card (and its shortcut): the photo editor's
  // door. A remembered photo edit (its photo still on the phone)
  // resumes straight away — "resume where you left off"; with
  // none, the first tap picks a photo and starts a fresh edit.
  Future<void> _startPhotoEdit() async {
    // The remembered edit, when there is a usable one.
    final saved = await PhotoStore(widget.keyValueStore).load();
    if (!mounted) return;
    if (saved != null) {
      await _openPhotoEditor(saved);
      return;
    }
    // First time: pick a photo from the phone.
    final files = await FilePicker.pickFiles(type: FileType.image);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty || !mounted) return;
    // The one chosen file (single pick — one photo per edit).
    final path = files.first.path;
    if (path == null) return;
    // The photo's displayed size, for the editor's canvas maths.
    final size = await decodePhotoSize(path);
    if (!mounted) return;
    await _openPhotoEditor(PhotoEdit(
      sourcePath: path,
      sourceWidth: size?.width.round() ?? 0,
      sourceHeight: size?.height.round() ?? 0,
    ));
  }

  // Pushes the photo editor for one photo edit. Its changes
  // auto-save into the remembered photo slot (through the
  // Settings auto-save switch), so the next Edit Photo tap
  // resumes this very edit.
  Future<void> _openPhotoEditor(PhotoEdit edit) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        // The photo editor is an editor: it lives in the DARK
        // world too (wave 28), wrapped like the video editor.
        builder: (_) => Theme(
          data: buildEditorTheme(),
          child: PhotoEditorScreen(
            initialEdit: edit,
            keyValueStore: widget.keyValueStore,
            previewService: _photoPreviews,
            autoSaveSwitch: widget.autoSaveSwitch,
            // The header's back button returns here.
            onClose: () => Navigator.of(context).pop(),
          ),
        ),
      ),
    );
  }

  // Home's Make a Collage card (and its shortcut): the collage
  // screen's door. The collage is a one-job door — nothing is
  // remembered between visits; the screen starts empty and the
  // user picks the photos inside it.
  Future<void> _openCollage() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CollageScreen(
          // The header's back button returns here.
          onClose: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  // Home's Photo to Video card (and its shortcut): pick ONE
  // photo, choose its length and movement in a small sheet,
  // render it into a silent clip kept in the app's files
  // folder, and open a NEW project holding that clip — named
  // from the photo — in the editor, where music and titles are
  // added like any other project's.
  Future<void> _startPhotoToVideo() async {
    // Pick the one photo: the injected picker in tests, the
    // platform's image picker in the app.
    final String? path;
    if (widget.photoVideoPicker != null) {
      path = await widget.photoVideoPicker!();
    } else {
      // The picked files (an empty list when the user cancels).
      final files = await FilePicker.pickFiles(type: FileType.image);
      // Cancelled, or a pick without a path: nothing to do.
      if (files.isEmpty) return;
      path = files.first.path;
    }
    if (path == null || !mounted) return;
    // The photo's displayed size, for the canvas bucketing.
    final size = await decodePhotoSize(path);
    if (!mounted) return;
    // The choices sheet: length + movement, or not now.
    // Its answer also carries the scene flag (wave 79):
    // the sheet's second door, "Make a 3D Photo Scene…",
    // which hands the same photo and length to the scene
    // flow below instead of the still render.
    final choice = await showModalBottomSheet<
        ({Duration length, PhotoVideoMovement movement, bool scene})>(
      context: context,
      builder: (_) => _PhotoToVideoSheet(photoName: photoVideoBaseName(path!)),
    );
    if (choice == null || !mounted) return;
    // The scene door: the photo and its chosen length go
    // to the 3D Photo Scene flow (its own sheet, its own
    // bake, its own new project).
    if (choice.scene) {
      await _startPhotoScene(path, size, choice.length);
      return;
    }
    // The render takes a few seconds: a plain busy dialog over
    // the shell while it runs (not dismissible — the wait is
    // short and the outcome is a new editor opening).
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _MakingVideoDialog(),
    ));
    // Render the still clip into the app's files folder.
    final PhotoVideoResult result;
    try {
      result = await _photoVideos.render(
        photoPath: path,
        photoWidth: size?.width.round() ?? 0,
        photoHeight: size?.height.round() ?? 0,
        length: choice.length,
        movement: choice.movement,
      );
    } catch (e) {
      // The render failed: close the busy dialog and say why,
      // with the real reason.
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not make the video: $e')),
      );
      return;
    }
    if (!mounted) return;
    // Close the busy dialog before the editor opens.
    Navigator.of(context, rootNavigator: true).pop();
    // The new project: the user's defaults, on the bucketed
    // canvas, holding the one rendered clip. The clip's facts
    // (length, frame size) are the probe's answers about the
    // rendered file; its sound is the silent track the render
    // carries, so hasAudio is honestly true.
    final seeded = (await _projectFromDefaults()).copyWith(
      canvas: result.canvas,
      clips: [
        // Prefixed: this file also uses dart:ui's Clip (the
        // cards' clip behaviour), so the model rides in under
        // its own name.
        clip_model.Clip(
          id: 'clip-1',
          sourcePath: result.filePath,
          fileName: result.filePath.split('/').last,
          sourceDuration: result.duration,
          trimStart: Duration.zero,
          trimEnd: result.duration,
          sourceWidth: result.width,
          sourceHeight: result.height,
          hasAudio: true,
        ),
      ],
    );
    // The project is named from the photo, and exists in the
    // lists from the start, like every new project.
    final summary = await _library.create(
      name: photoVideoBaseName(path),
      project: seeded,
    );
    if (!mounted) return;
    await _openEditor(summary.id, seeded, summary.name);
  }

  // The Photo to Video door's 3D Photo Scene choice
  // (wave 79): the scene setup sheet opens over the
  // picked photo (its stage IS the photo; its probe
  // reads it on the phone), and a landed bake becomes a
  // NEW project holding the scene as its one clip —
  // named from the photo, on the photo's bucketed
  // canvas — opened in the editor, exactly like the
  // door's still render above. The photo itself is
  // never changed: the bake reads it and writes a new
  // file in the app's files folder.
  Future<void> _startPhotoScene(
    String path,
    Size? size,
    Duration length,
  ) async {
    // The photo's size as whole pixels (0 when the
    // decode could not answer — the canvas bucketing
    // and the limits line both read 0 as "unknown").
    final photoWidth = size?.width.round() ?? 0;
    final photoHeight = size?.height.round() ?? 0;
    // The canvas the scene is filmed at: the door's own
    // bucketing of the photo's shape, at its full size.
    final canvas = photoVideoCanvasFor(photoWidth, photoHeight);
    // The bucketed canvas's pixel size (a named record:
    // width and height ride by name).
    final canvasSize = photoVideoCanvasSize(canvas);
    final canvasWidth = canvasSize.width;
    final canvasHeight = canvasSize.height;
    // The bake's answer, filled by the sheet's Make when
    // a scene lands (null every other way out: closed,
    // or cancelled — the sheet closes on both, and this
    // flow simply ends).
    SceneResult? baked;
    // The setup sheet: it owns the choice, the probe,
    // the progress and the Cancel, and calls back to
    // bake through the shell's scene seam. The project
    // is made only AFTER the sheet closes (below): the
    // sheet pops itself when the bake lands, and the
    // editor must not be pushed under it.
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (sheetContext) => SceneSheet(
        frameFile: File(path),
        aspect: photoWidth > 0 && photoHeight > 0
            ? photoWidth / photoHeight
            : 16 / 9,
        introText: 'Turns this photo into a short film \u2014 '
            'a camera moving over the picture, with depth '
            'when a person stands in it, animated light '
            'and a colour look. It runs on this phone \u2014 '
            'nothing is uploaded. A new project is made '
            'with the scene as its first clip; the photo '
            'itself is not changed.',
        duration: length,
        photoWidth: photoWidth,
        photoHeight: photoHeight,
        blockedReason: null,
        probePerson: () => _scenes.probePerson(
          imagePath: path,
          imageWidth: photoWidth,
          imageHeight: photoHeight,
        ),
        onDiscardProbe: _scenes.discardProbe,
        onApply: (settings, maskPath, onProgress, token) async {
          // The bake, through the shell's seam: film the
          // photo at the bucketed canvas over the chosen
          // length. Its answer rides back to the sheet:
          // null when it landed (the facts wait in
          // [baked] for the project below), the failure's
          // words when it did not.
          try {
            baked = await _scenes.renderScene(
              photoPath: path,
              photoWidth: photoWidth,
              photoHeight: photoHeight,
              canvasWidth: canvasWidth,
              canvasHeight: canvasHeight,
              duration: length,
              settings: settings,
              maskPath: maskPath,
              token: token,
              onProgress: onProgress,
            );
            return null;
          } on SceneCancelled {
            // The user's own stop: the sheet closes on
            // its token; no project is made.
            return 'cancelled';
          } on SceneException catch (e) {
            // A named refusal or failure, in its words.
            return e.message;
          } catch (e) {
            // Anything else is still reported in words.
            return '$e';
          }
        },
        onCancelRun: _scenes.cancelCurrentRun,
      ),
    );
    // No bake landed (closed or cancelled): the door ends.
    if (baked == null || !mounted) return;
    // The landed scene, for the project's clip below.
    final result = baked!;
    // The new project: the user's defaults, on the
    // bucketed canvas, holding the one scene clip. The
    // clip's facts are the bake's own answers, its sound
    // included (the silent track the bake carries).
    final seeded = (await _projectFromDefaults()).copyWith(
      canvas: canvas,
      clips: [
        // Prefixed: this file also uses dart:ui's Clip,
        // so the model rides in under its own name.
        clip_model.Clip(
          id: 'clip-1',
          sourcePath: result.filePath,
          fileName: result.filePath.split('/').last,
          sourceDuration: result.duration,
          trimStart: Duration.zero,
          trimEnd: result.duration,
          sourceWidth: result.width,
          sourceHeight: result.height,
          hasAudio: result.hasAudio,
        ),
      ],
    );
    // The project is named from the photo, and exists in
    // the lists from the start, like every new project.
    final summary = await _library.create(
      name: photoVideoBaseName(path),
      project: seeded,
    );
    if (!mounted) return;
    await _openEditor(summary.id, seeded, summary.name);
  }

  // ---- ask ----------------------------------------------------------

  // Home's Ask card (wave 77): the quick-commands sheet
  // in the shell's own theme. Its two Home doors
  // (PlayCut, the Teleprompter) run from here directly;
  // a project job opens the most recent project in the
  // editor with the intent riding in, and the editor
  // runs it there (see _openEditor's askIntent). With
  // no project yet, the project jobs stand with their
  // reason instead of a "Do it" — recognised,
  // explained, never faked. Undo and Redo belong to an
  // open editor, so here they carry their reason too.
  Future<void> _openAsk() async {
    // The most recent project (the lists load newest
    // first): the one a project job would open, named
    // in its confirm line.
    final recent = _entries.isEmpty ? null : _entries.first;
    // The sheet's answer: the intent its "Do it"
    // chose, or null every other way out.
    final intent = await showModalBottomSheet<AskIntent>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => AskSheet(
        // The whole set stands in the list.
        commands: askCommands,
        // The common jobs as one-tap chips: Home's own
        // doors first, then the project jobs.
        chipIntents: const [
          AskIntent.clipper,
          AskIntent.teleprompter,
          AskIntent.perfectCuts,
          AskIntent.autoCaptions,
          AskIntent.postGenerator,
          AskIntent.export,
        ],
        // No editor stands open here, so nothing runs
        // in place.
        onRunInPlace: null,
        unavailableReasons: {
          // Undo and Redo live in an open editor.
          AskIntent.undo: 'Undo works inside a project '
              '\u2014 open one and ask there; the '
              'editor\u2019s Ask button is in its top '
              'bar.',
          AskIntent.redo: 'Redo works inside a project '
              '\u2014 open one and ask there; the '
              'editor\u2019s Ask button is in its top '
              'bar.',
          // No project yet: every project job waits
          // for one (Undo and Redo keep their own
          // reason above).
          if (recent == null)
            for (final command in askCommands)
              if (command.needsProject &&
                  command.intent != AskIntent.undo &&
                  command.intent != AskIntent.redo)
                command.intent: 'You have no project yet '
                    '\u2014 start a New Video first, then '
                    'ask inside the editor.',
        },
        // The project a project job would open, folded
        // into its confirm line.
        projectName: recent?.summary.name,
      ),
    );
    // Closed without a choice, or the screen is gone:
    // nothing to route.
    if (intent == null || !mounted) return;
    switch (intent) {
      case AskIntent.clipper:
        await _openClipper();
      case AskIntent.teleprompter:
        await _openTeleprompter();
      default:
        // A project job: open the most recent project
        // with the intent riding in. (With no project
        // the sheet never offered it — see the reasons
        // above — so a recent project stands here.)
        if (recent == null) return;
        await _openEditor(
          recent.summary.id,
          recent.project ?? Project.empty(),
          recent.summary.name,
          askIntent: intent,
        );
    }
  }

  // ---- clipper ------------------------------------------------------

  // Home's Clipper card (and its shortcut): the Clipper
  // screen's door (wave 63). The screen takes the link,
  // fetches the video and downloads it; a finished download
  // comes back as a ClipperResult, and the project is then
  // started here, the way Photo to Video starts its project
  // in this file. Backing out of the screen answers null —
  // nothing is created, nothing is said.
  Future<void> _openClipper() async {
    // The screen's answer: the downloaded file and its
    // facts, or null when the user left without one.
    final result = await Navigator.of(context).push<ClipperResult>(
      MaterialPageRoute<ClipperResult>(
        builder: (_) => ClipperScreen(
            source: _clipper,
            directClipService: _directClips,
            directClipSessionStore: _directClipSession),
      ),
    );
    if (result == null || !mounted) return;
    await _startClipperProject(result);
  }

  // A finished Clipper download becomes a project: the
  // user's defaults, on the canvas the downloaded frame's
  // shape asks for, holding the one downloaded clip — named
  // after the video — and opened in the editor, where the
  // stream is trimmed and cut like any other project's.
  Future<void> _startClipperProject(ClipperResult result) async {
    // The canvas that fits the downloaded frame: a tall
    // frame asks for the portrait canvas, a wide one for
    // landscape, a square one for square — the photo-to-
    // video door's bucketing, in the clip's own shape.
    final canvas = result.height > result.width
        ? CanvasPreset.portrait916
        : result.width > result.height
            ? CanvasPreset.landscape169
            : CanvasPreset.square11;
    // The new project: the defaults, on that canvas,
    // holding the one downloaded clip. The clip's facts are
    // the fetched video's own (it IS that exact stream);
    // a muxed stream always carries sound, so hasAudio is
    // honestly true.
    final seeded = (await _projectFromDefaults()).copyWith(
      canvas: canvas,
      clips: [
        // Prefixed like the photo-to-video clip: this file
        // also uses dart:ui's Clip.
        clip_model.Clip(
          id: 'clip-1',
          sourcePath: result.filePath,
          fileName: result.filePath.split('/').last,
          sourceDuration: result.duration,
          trimStart: Duration.zero,
          trimEnd: result.duration,
          sourceWidth: result.width,
          sourceHeight: result.height,
          hasAudio: true,
        ),
      ],
    );
    // The project is named after the video (a title-less
    // answer — never expected from YouTube — falls back to
    // a plain name), and exists in the lists from the
    // start, like every new project.
    final title = result.title.trim();
    final summary = await _library.create(
      name: title.isEmpty ? 'YouTube clip' : title,
      project: seeded,
    );
    if (!mounted) return;
    await _openEditor(summary.id, seeded, summary.name);
  }

  // ---- teleprompter -------------------------------------------------

  // Home's Teleprompter card: the Teleprompter screen's door
  // (wave 72). The screen keeps the script shelf, walks to
  // the camera and records; a finished recording comes back
  // as a TeleprompterResult, and the project is then started
  // here, the way the Clipper starts its project. Backing
  // out of the screen answers null — nothing is created,
  // nothing is said.
  Future<void> _openTeleprompter() async {
    // The screen's answer: the recorded file and its facts,
    // or null when the user left without one.
    final result = await Navigator.of(context).push<TeleprompterResult>(
      MaterialPageRoute<TeleprompterResult>(
        builder: (_) => TeleprompterScreen(
          store: _prompterScripts,
          camera: _prompterCamera,
        ),
      ),
    );
    if (result == null || !mounted) return;
    await _startTeleprompterProject(result);
  }

  // A finished Teleprompter recording becomes a project:
  // the user's defaults, on the canvas the recorded frame's
  // shape asks for (the Clipper's bucketing — a phone held
  // upright records a tall frame, and gets the portrait
  // canvas), holding the one recorded clip — named after
  // the script that was read — and opened in the editor,
  // where the take is trimmed and cut like any other
  // project's.
  Future<void> _startTeleprompterProject(TeleprompterResult result) async {
    // The canvas that fits the recorded frame.
    final canvas = result.height > result.width
        ? CanvasPreset.portrait916
        : result.width > result.height
            ? CanvasPreset.landscape169
            : CanvasPreset.square11;
    // The new project: the defaults, on that canvas,
    // holding the one recorded clip. The clip's facts are
    // the probe's answers about the recorded file; a
    // camera recording always carries the voice, so
    // hasAudio is honestly true.
    final seeded = (await _projectFromDefaults()).copyWith(
      canvas: canvas,
      clips: [
        // Prefixed like the clipper's clip: this file also
        // uses dart:ui's Clip.
        clip_model.Clip(
          id: 'clip-1',
          sourcePath: result.filePath,
          fileName: result.filePath.split('/').last,
          sourceDuration: result.duration,
          trimStart: Duration.zero,
          trimEnd: result.duration,
          sourceWidth: result.width,
          sourceHeight: result.height,
          hasAudio: true,
        ),
      ],
    );
    // The project is named after the script that was read
    // (a blank name — never expected from the shelf —
    // falls back to a plain one), and exists in the lists
    // from the start, like every new project.
    final name = result.scriptName.trim();
    final summary = await _library.create(
      name: name.isEmpty ? 'Teleprompter recording' : name,
      project: seeded,
    );
    if (!mounted) return;
    await _openEditor(summary.id, seeded, summary.name);
  }

  // ---- Templates ----------------------------------------------------

  // A tapped look: the confirm sheet first ("Start a new video
  // with this look?"), then the new project.
  Future<void> _confirmTemplate(TemplatePackage package) async {
    // The sheet's answer (null/false = not now).
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The question.
              const Text(
                'Start a new video with this look?',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              // What the look is, in its ingredients.
              Text('${package.name}: ${package.ingredientsLabel}'),
              const SizedBox(height: 20),
              // Not now / Start video, side by side.
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheetContext).pop(false),
                      child: const Text('Not now'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                      child: const Text('Start video'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _startFromTemplate(package);
  }

  // A tapped structural template: the same confirm-first habit as
  // the looks ("Start a new video with this template?"), with the
  // plan named in the sheet — how many clips it takes and about
  // how long it runs — then the new project. [projectName] rides
  // through to the start (Home's strip names the project after
  // its template; the Templates tab passes nothing).
  Future<void> _confirmStructuralTemplate(
    StructuralTemplate template, {
    String? projectName,
  }) async {
    // The sheet's answer (null/false = not now).
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The question.
              const Text(
                'Start a new video with this template?',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              // What the template is: its ingredients, then its
              // plan — the two things the user is agreeing to.
              Text('${template.name}: ${template.ingredientsLabel}'),
              const SizedBox(height: 4),
              Text(template.planLabel),
              const SizedBox(height: 20),
              // Not now / Start video, side by side.
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheetContext).pop(false),
                      child: const Text('Not now'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                      child: const Text('Start video'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _startFromStructuralTemplate(template, projectName: projectName);
  }

  // ---- Library menu actions -----------------------------------------

  // One project's menu choice, dispatched.
  Future<void> _onMenuAction(
    _ProjectEntry entry,
    _ProjectMenuAction action,
  ) async {
    switch (action) {
      case _ProjectMenuAction.open:
        await _openProject(entry);
      case _ProjectMenuAction.rename:
        await _renameProject(entry);
      case _ProjectMenuAction.duplicate:
        // The copy lands in the library ("<name> copy"); the
        // lists reload to show it.
        await _library.duplicate(entry.summary.id);
        if (mounted) unawaited(_reload());
      case _ProjectMenuAction.saveMoment:
        await _saveMoment(entry);
      case _ProjectMenuAction.history:
        await _openHistory(entry);
      case _ProjectMenuAction.sharePackage:
        await _shareProjectPackage(entry);
      case _ProjectMenuAction.delete:
        await _deleteProject(entry);
    }
  }

  // Save this moment: the project's payload as it stands becomes
  // a History moment the user kept with their own hand. A plain
  // line at the bottom says it landed (or why it could not).
  Future<void> _saveMoment(_ProjectEntry entry) async {
    // The keep itself (false = no stored payload to keep).
    final saved = await _library.snapshotCurrent(
      entry.summary.id,
      note: ProjectLibrary.noteSavedByHand,
    );
    if (!mounted) return;
    // The confirmation line, worded for what actually happened.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? 'This moment is saved — find it in History.'
              : 'There is nothing to save yet.',
        ),
      ),
    );
  }

  // History: the project's saved moments, each restorable. The
  // screen hands back the moment it restored (if any); the lists
  // then reload (the project's date and length changed) and a
  // plain line says which version is back.
  Future<void> _openHistory(_ProjectEntry entry) async {
    // The restored moment, when the user put one back.
    final restored = await Navigator.of(context).push<ProjectHistoryEntry>(
      MaterialPageRoute<ProjectHistoryEntry>(
        builder: (_) => ProjectHistoryScreen(
          library: _library,
          projectId: entry.summary.id,
          projectName: entry.summary.name,
        ),
      ),
    );
    if (!mounted) return;
    // Nothing restored: the library is exactly as it was.
    if (restored == null) return;
    // The project's payload changed under the lists: reload them.
    unawaited(_reload());
    // And say, plainly, what is back.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Restored the version from '
          '${formatHistoryDateTime(restored.savedAt)}.',
        ),
      ),
    );
  }

  // Share project package: the whole project as ONE file — its
  // payload plus copies of every video, song and LUT it uses.
  // The size is measured and shown FIRST (the plan), with any
  // missing file named; only on the user's word is the package
  // built, and it is then handed to the share sheet.
  Future<void> _shareProjectPackage(_ProjectEntry entry) async {
    // The payload as stored (the package carries the save as it
    // stands — a clip whose file left the phone is still named
    // in the plan, never silently dropped).
    final payload = await _library.loadPayloadJson(entry.summary.id);
    if (!mounted) return;
    if (payload == null) {
      // Nothing readable to pack: say so plainly.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This project could not be read, so it cannot be '
            'shared as a package.',
          ),
        ),
      );
      return;
    }
    // Measure the export BEFORE anything is built.
    final plan = await _packages.planExport(payload);
    if (!mounted) return;
    // The dialog's lines: the size first, then the missing files
    // by name — nothing is skipped in silence.
    final lines = <String>[
      if (plan.presentCount > 0)
        'The package holds the project and copies of its '
            '${plan.presentCount} '
            '${plan.presentCount == 1 ? 'video/song file' : 'video/song files'}'
            ' — about ${formatBytes(plan.totalBytes)} in total. '
            'Your original files are not changed.'
      else
        'The package holds the project itself — it uses no video '
            'or song files. Your original files are not changed.',
      if (plan.missing.length == 1)
        'One file is missing: ${plan.missing.single.ref.displayName}'
            ' — the package will be made without it, and that '
            'clip will be empty in the imported project.',
      if (plan.missing.length > 1)
        'Some files are missing: '
            '${plan.missing.map((m) => m.ref.displayName).join(', ')}'
            ' — the package will be made without them, and those '
            'clips will be empty in the imported project.',
    ];
    // The user's word, asked with the numbers on the table.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Share “${entry.summary.name}” as a package?'),
        content: Text(lines.join('\n\n')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Make package'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      // Build the package in the cache folder...
      final file = await _packages.buildExport(
        projectName: entry.summary.name,
        payloadJson: payload,
        plan: plan,
      );
      if (!mounted) return;
      // ...and hand it to the share sheet.
      await _mediaSaver.shareFile(file.path);
    } on ProjectPackageException catch (e) {
      // The package service's own plain words.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } on MediaSaveException catch (e) {
      // The platform's real reason the share could not open.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e) {
      // Anything else: the real error, never a silent failure.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('The package could not be made: $e')),
      );
    }
  }

  // The real package picker: the platform file picker pinned to
  // .zip files (packages are ZIPs). Answers the picked file's
  // path, or null when the user cancels (or the platform hands
  // back no path).
  Future<String?> _pickPackageFile() async {
    // file_picker 13.x: pickFiles returns the chosen files
    // directly (an empty list when the user cancels).
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (files.isEmpty) return null;
    return files.first.path;
  }

  // Import package: pick a package file, check it, unpack it,
  // and add its project to the library. The result line names
  // the project — and, when the package did not hold every file
  // the project uses, says how many were missing.
  Future<void> _importPackage() async {
    // The pick (the injected picker in tests, the real one here).
    final pick = widget.packagePicker ?? _pickPackageFile;
    final path = await pick();
    // Cancelled: nothing to do, nothing to say.
    if (path == null || !mounted) return;
    try {
      // The import itself: manifest checked, media unpacked,
      // project created in the library.
      final imported = await _packages.importPackage(
        packagePath: path,
        library: _library,
      );
      if (!mounted) return;
      // The new project is in the lists now.
      unawaited(_reload());
      // The plain result line, with the missing count when the
      // package had gaps.
      final missing = imported.missingCount;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            missing == 0
                ? 'Imported “${imported.summary.name}”.'
                : 'Imported “${imported.summary.name}” — '
                    '$missing ${missing == 1 ? 'file was' : 'files were'} '
                    'missing from the package.',
          ),
        ),
      );
    } on ProjectPackageException catch (e) {
      // The refusal (or the damage report), in its plain words.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e) {
      // Anything else: the real error, never a silent failure.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('That package could not be imported: $e')),
      );
    }
  }

  // Rename: a dialog with the current name in a text field; Save
  // writes it (a blank name is refused by the library too). The
  // dialog is its own StatefulWidget so its text controller lives
  // and dies with the dialog itself — disposing a controller the
  // moment showDialog returns races the dialog's exit animation,
  // which still has the field on screen.
  Future<void> _renameProject(_ProjectEntry entry) async {
    // The dialog's answer (null = cancelled).
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _RenameProjectDialog(currentName: entry.summary.name),
    );
    if (newName == null || !mounted) return;
    await _library.rename(entry.summary.id, newName);
    if (mounted) unawaited(_reload());
  }

  // Delete: a confirm dialog that says plainly what is and is NOT
  // deleted — the project goes; the videos it used stay on the
  // phone. (A project is a recipe, never the footage.)
  Future<void> _deleteProject(_ProjectEntry entry) async {
    // The dialog's answer (null/false = keep).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this project?'),
        content: Text(
          '“${entry.summary.name}” will be removed from your library. '
          'Only the project is deleted — the videos it used stay on '
          'your phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            // The destructive choice wears the error colour.
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _library.delete(entry.summary.id);
    // The deleted card's thumbnail goes with it.
    _thumbFiles.remove(entry.summary.id);
    if (mounted) unawaited(_reload());
  }

  // ---- Settings and Help --------------------------------------------

  // Opens the full Settings screen (the Me tab's Settings row, and
  // its account header — signing in IS the Settings account
  // section's flow). The account header refreshes on return, so a
  // sign-in shows at once.
  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          accountStore: AccountStore(widget.keyValueStore),
          defaultsStore: _defaultsStore,
          projectLibrary: ProjectLibrary(widget.keyValueStore),
          autoSaveSwitch: widget.autoSaveSwitch,
          onAccentChanged: widget.onAccentChanged,
          brandStore: _brandStore,
          // The tool-line store, so Settings' Editing defaults
          // carries its Tool line row (wave 41) — over the same
          // strings the editor reads its layout from.
          toolLineStore: ToolLineStore(widget.keyValueStore),
        ),
      ),
    );
    if (mounted) unawaited(_loadAccount());
  }

  // Opens the My Brand screen (the Me tab's My Brand row): the
  // user's brand kit — colours, logo, title style.
  void _openBrand() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BrandScreen(brandStore: _brandStore),
      ),
    );
  }

  // Opens the Help Center (the guide and the FAQ doorway).
  void _openHelpCenter() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const HelpCenterScreen(),
      ),
    );
  }

  // ---- build ----------------------------------------------------------

  // A tab switch: show the tab, and refresh what it shows (the
  // project lists on Home/Library, the account on Me) — cheap
  // reads that keep every tab current without a pull-to-refresh.
  void _selectTab(int index) {
    setState(() => _tabIndex = index);
    if (index == 0 || index == 2) unawaited(_reload());
    if (index == 3) unawaited(_loadAccount());
  }

  @override
  Widget build(BuildContext context) {
    // The bar's title follows the tab.
    const titles = ['Cutroom', 'Templates', 'My Projects', 'Me'];
    return Scaffold(
      appBar: AppBar(title: Text(titles[_tabIndex])),
      // All four tabs stay built (IndexedStack), so each keeps its
      // scroll place when the user hops between them.
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _HomeTab(
            entries: _entries,
            thumbFiles: _thumbFiles,
            onNewVideo: () => unawaited(_startNewVideo()),
            onEditPhoto: () => unawaited(_startPhotoEdit()),
            onMakeCollage: () => unawaited(_openCollage()),
            onPhotoToVideo: () => unawaited(_startPhotoToVideo()),
            onClipper: () => unawaited(_openClipper()),
            onTeleprompter: () => unawaited(_openTeleprompter()),
            onAsk: () => unawaited(_openAsk()),
            // A strip card tapped: the Templates tab's own start
            // (confirm sheet, then the planned project in the
            // editor), with the project named after its template.
            onPickStructural: (template) => unawaited(
              _confirmStructuralTemplate(
                template,
                projectName: _nextTemplateProjectName(template),
              ),
            ),
            onOpenProject: (entry) => unawaited(_openProject(entry)),
            onOpenLibrary: () => _selectTab(2),
            onOpenTemplates: () => _selectTab(1),
            onOpenHelp: _openHelpCenter,
          ),
          _TemplatesTab(
            onPick: (package) => unawaited(_confirmTemplate(package)),
            onPickStructural: (template) =>
                unawaited(_confirmStructuralTemplate(template)),
          ),
          _LibraryTab(
            entries: _entries,
            thumbFiles: _thumbFiles,
            sort: _librarySort,
            onSortChanged: _setLibrarySort,
            onNewProject: () => unawaited(_startNewVideo()),
            onImportPackage: () => unawaited(_importPackage()),
            onOpenProject: (entry) => unawaited(_openProject(entry)),
            onMenuAction: (entry, action) =>
                unawaited(_onMenuAction(entry, action)),
          ),
          _MeTab(
            user: _user,
            versionLabel: _versionLabel,
            onOpenSettings: () => unawaited(_openSettings()),
            onOpenHelpCenter: _openHelpCenter,
            onOpenBrand: _openBrand,
          ),
        ],
      ),
      // The four tabs, always visible at the bottom.
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: _selectTab,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.style_outlined),
            selectedIcon: Icon(Icons.style),
            label: 'Templates',
          ),
          NavigationDestination(
            icon: Icon(Icons.video_library_outlined),
            selectedIcon: Icon(Icons.video_library),
            label: 'Library',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Me',
          ),
        ],
      ),
    );
  }
}

// The Library's rename dialog: the project's current name in a
// text field, Cancel and Save. Stateful only so the field's
// controller is created and disposed with the dialog itself.
class _RenameProjectDialog extends StatefulWidget {
  // The name the field starts with.
  final String currentName;

  const _RenameProjectDialog({required this.currentName});

  @override
  State<_RenameProjectDialog> createState() => _RenameProjectDialogState();
}

class _RenameProjectDialogState extends State<_RenameProjectDialog> {
  // The field's controller, born with the current name in it.
  late final TextEditingController _controller =
      TextEditingController(text: widget.currentName);

  @override
  void dispose() {
    // The dialog is fully gone when this runs — safe to dispose.
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename project'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Project name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // Save hands the typed name back to the caller.
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// A project card's picture: the project's first frame when the
// thumbnail service has made one, a plain movie icon until then
// (and for projects with no clips at all).
class _ProjectThumb extends StatelessWidget {
  // The frame file to show, or null for the placeholder.
  final File? file;

  // How tall the picture area is (the card decides).
  final double height;

  const _ProjectThumb({required this.file, required this.height});

  @override
  Widget build(BuildContext context) {
    // The frame, when there is one.
    final frame = file;
    return Container(
      height: height,
      width: double.infinity,
      // A faint surface behind the picture (and behind the
      // icon): a whisper of black, so it reads on the shell's
      // white cards (wave 28 — this was a white tint from the
      // dark-shell days, invisible on the light cards).
      color: Colors.black.withValues(alpha: 0.05),
      child: frame == null
          ? Icon(
              Icons.movie_outlined,
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: 0.4),
            )
          : Image.file(
              frame,
              fit: BoxFit.cover,
              // A frame file that vanished since it was made falls
              // back to the same plain icon, never an error box.
              errorBuilder: (context, error, stackTrace) => Icon(
                Icons.movie_outlined,
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.4),
              ),
            ),
    );
  }
}

// The HOME tab: the New Video and Edit Photo cards, the second
// row of one-job doors (Make a Collage, Photo to Video), the
// third row's wide Clipper door, the
// "Start from a template" strip, the recent projects, and the
// shortcuts grid — nothing else, nothing fake.
class _HomeTab extends StatelessWidget {
  // The library entries, newest first.
  final List<_ProjectEntry> entries;

  // Card thumbnails by project id.
  final Map<String, File> thumbFiles;

  // The New Video card (and the New Video shortcut) tapped.
  final VoidCallback onNewVideo;

  // The Edit Photo card (and the Edit Photo shortcut) tapped.
  final VoidCallback onEditPhoto;

  // The Make a Collage card (and its shortcut) tapped.
  final VoidCallback onMakeCollage;

  // The Photo to Video card (and its shortcut) tapped.
  final VoidCallback onPhotoToVideo;

  // The Clipper card (and its shortcut) tapped.
  final VoidCallback onClipper;

  // The Teleprompter card tapped.
  final VoidCallback onTeleprompter;

  // The Ask card tapped (wave 77).
  final VoidCallback onAsk;

  // A "Start from a template" strip card tapped (the shell
  // confirms, then starts the planned project in the editor).
  final void Function(StructuralTemplate template) onPickStructural;

  // A recent-project card tapped.
  final void Function(_ProjectEntry entry) onOpenProject;

  // The My Projects shortcut tapped (goes to the Library tab).
  final VoidCallback onOpenLibrary;

  // The Templates shortcut tapped (goes to the Templates tab).
  final VoidCallback onOpenTemplates;

  // The Help shortcut tapped (opens the Help Center).
  final VoidCallback onOpenHelp;

  const _HomeTab({
    required this.entries,
    required this.thumbFiles,
    required this.onNewVideo,
    required this.onEditPhoto,
    required this.onMakeCollage,
    required this.onPhotoToVideo,
    required this.onClipper,
    required this.onTeleprompter,
    required this.onAsk,
    required this.onPickStructural,
    required this.onOpenProject,
    required this.onOpenLibrary,
    required this.onOpenTemplates,
    required this.onOpenHelp,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The greeting block: the wordmark and one quiet line
          // set the professional tone before the actions begin.
          Text(
            'Cutroom',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          const Text(
            'Make polished videos and photos',
            style: TextStyle(fontSize: 14.5, color: ShellColors.muted),
          ),
          const SizedBox(height: 24),
          // The first-video card (wave 46): while the library
          // is EMPTY — a brand-new user's Home — the three
          // steps of a first video stand as one card above the
          // doors, its Start button running the ordinary New
          // Video flow. The moment the user HAS a project the
          // card never shows again: library non-empty is the
          // whole rule, with no dismissal flag to go stale —
          // a library that has held a project belongs to a
          // user who has started.
          if (entries.isEmpty) ...[
            _FirstVideoCard(onStart: onNewVideo),
            const SizedBox(height: 24),
          ],
          // The two start cards, side by side in one family: the
          // big accent New Video card (the one action this screen
          // exists for, impossible to miss) and the Edit Photo
          // card — the same card shape, icon and words, in the
          // plain surface with the accent on its icon and title,
          // so the two read as a pair without shouting alike.
          Row(
                        children: [
              // New Video: the shared primary gradient card.
              Expanded(
                child: PrimaryCard(
                  icon: Icons.add_circle,
                  title: 'New Video',
                  subtitle: 'Start a fresh video project',
                  onTap: onNewVideo,
                  // A key so tests can press the very card a user
                  // presses.
                  actionKey: const ValueKey<String>('home-new-video'),
                ),
              ),
              const SizedBox(width: 12),
              // Edit Photo: one of the three uniform door cards.
              Expanded(
                child: DoorCard(
                  icon: Icons.photo_outlined,
                  title: 'Edit Photo',
                  subtitle: 'Filters, text and stickers for a photo',
                  onTap: onEditPhoto,
                  // A key so tests can press the very card.
                  actionKey: const ValueKey<String>('home-edit-photo'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // The second row of doors, in the Edit Photo card's
          // plain style (the accent New Video card above stays
          // the one loud card): Make a Collage and Photo to
          // Video — the two one-job photo doors.
          Row(
                        children: [
              // Make a Collage: a uniform door card.
              Expanded(
                child: DoorCard(
                  icon: Icons.grid_view,
                  title: 'Make a Collage',
                  subtitle: 'Put 2 to 4 photos in one picture',
                  onTap: onMakeCollage,
                  // A key so tests can press the very card.
                  actionKey: const ValueKey<String>('home-make-collage'),
                ),
              ),
              const SizedBox(width: 12),
              // Photo to Video: a uniform door card.
              Expanded(
                child: DoorCard(
                  icon: Icons.slideshow,
                  title: 'Photo to Video',
                  subtitle: 'Turn one photo into a video project',
                  onTap: onPhotoToVideo,
                  // A key so tests can press the very card.
                  actionKey: const ValueKey<String>('home-photo-to-video'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // The third row: the PlayCut door, wide — one card
          // across the full row, in the same uniform door
          // style (wave 63; named and marked PlayCut in
          // wave 67 — the Clipper section's own brand). It
          // stands alone in its row because the door it
          // opens is a bigger job than the photo doors
          // beside it: a whole stream video fetched from
          // a link.
          Row(
            children: [
              // PlayCut: a uniform door card, full width,
              // wearing its black/yellow mark in the tile.
              Expanded(
                child: DoorCard(
                  icon: Icons.content_cut,
                  title: 'PlayCut',
                  subtitle: 'Clips from a stream link',
                  onTap: onClipper,
                  // A key so tests can press the very card.
                  actionKey: const ValueKey<String>('home-clipper'),
                  // The PlayCut brand mark (wave 67).
                  markAsset: 'assets/images/playcut-mark.png',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // The fourth row: the Teleprompter door, wide like
          // PlayCut's — one card across the full row, in the
          // same uniform door style (wave 72). It stands
          // alone in its row for the same reason: the door
          // opens a whole job of its own — write a script
          // and record yourself reading it.
          Row(
            children: [
              // Teleprompter: a uniform door card, full width.
              Expanded(
                child: DoorCard(
                  icon: Icons.record_voice_over_outlined,
                  title: 'Teleprompter',
                  subtitle: 'Read a script while you record',
                  onTap: onTeleprompter,
                  // A key so tests can press the very card.
                  actionKey: const ValueKey<String>('home-teleprompter'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // The fifth row: the Ask door, wide like
          // PlayCut's and the Teleprompter's (wave 77).
          // It opens the quick-commands sheet: type the
          // job in plain words and Ask routes it into
          // the real tool — its own doors from here,
          // project jobs inside the most recent project.
          Row(
            children: [
              // Ask: a uniform door card, full width.
              Expanded(
                child: DoorCard(
                  icon: Icons.question_answer_outlined,
                  title: 'Ask',
                  subtitle: 'Say the job in plain words',
                  onTap: onAsk,
                  // A key so tests can press the very card.
                  actionKey: const ValueKey<String>('home-ask'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // The template strip heading.
          const SectionLabel('Start from a template', bottomPadding: 12),
          // The strip itself: one card per structural template,
          // in the templates' own order, scrolling sideways like
          // the recents row below. A card is the Templates tab's
          // card in miniature — the template's gradient, its name
          // and its slot count in words (the model's own
          // slotsLabel, counted from its slot list) — and a tap
          // runs the very start the Templates tab runs: the
          // confirm sheet, then the planned project open in the
          // editor, where the places are filled in order.
          SizedBox(
            // Card height, budgeted exactly: the 62px gradient
            // over the name and slot lines with their padding.
            height: 120,
            child: ListView.separated(
              // A key so tests can address the strip's own
              // scrollable (Home keeps several alive at once).
              key: const ValueKey<String>('home-template-strip'),
              scrollDirection: Axis.horizontal,
              itemCount: structuralTemplates.length,
              separatorBuilder: (context, index) =>
                  const SizedBox(width: 12),
              itemBuilder: (context, index) {
                // This card's structural template.
                final template = structuralTemplates[index];
                return SizedBox(
                  // The recents cards' width, so the two rows
                  // read as one family.
                  width: 148,
                  child: Card(
                    // No margin: the strip's height is budgeted
                    // exactly, like the recents row.
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.all(Radius.circular(16)),
                    ),
                    child: InkWell(
                      // A key so tests can press the very card a
                      // user presses.
                      key: ValueKey<String>(
                          'home-template-${template.id}'),
                      onTap: () => onPickStructural(template),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The template's colours, as a gradient
                          // panel (the Templates card's grammar),
                          // clipped to the card's own radius.
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(16),
                            ),
                            child: Container(
                              height: 62,
                              width: double.infinity,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Color(template.swatchStartArgb),
                                    Color(template.swatchEndArgb),
                                  ],
                                ),
                              ),
                              child: const Icon(
                                Icons.movie_outlined,
                                color: Colors.white54,
                              ),
                            ),
                          ),
                          // Name over the slot count in words.
                          Padding(
                            padding:
                                const EdgeInsets.fromLTRB(10, 9, 10, 8),
                            child: Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                Text(
                                  template.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                    color: ShellColors.text,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  template.slotsLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 24),
          // The recent projects heading.
          const SectionLabel('Recent projects', bottomPadding: 12),
          if (entries.isEmpty)
            // The honest empty state: one plain line, no fake cards.
            const Text('No projects yet — your videos will appear here.')
          else
            // The recents row: one card per project, newest first,
            // scrolling sideways when they outgrow the screen.
            SizedBox(
              height: 146,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: entries.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  // This card's project.
                  final entry = entries[index];
                  return SizedBox(
                    width: 148,
                    child: Card(
                      // No margin: the row's height is budgeted
                      // exactly (frame + two text lines).
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      shape: const RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.all(Radius.circular(16)),
                      ),
                      child: InkWell(
                        onTap: () => onOpenProject(entry),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // The real first frame (or the icon),
                            // clipped to the card's own radius.
                            ClipRRect(
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(16),
                              ),
                              child: _ProjectThumb(
                                file: thumbFiles[entry.summary.id],
                                height: 78,
                              ),
                            ),
                            // Name over relative date.
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.summary.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      color: ShellColors.text,
                                    ),
                                  ),
                                  Text(
                                    formatRelativeDate(
                                      entry.summary.updatedAt,
                                      DateTime.now(),
                                    ),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: ShellColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 24),
          // The shortcuts heading.
          const SectionLabel('Shortcuts', bottomPadding: 12),
          // Nine shortcuts, every one a real destination: New
          // Video (the same action as the big card), Edit Photo
          // (the photo editor), Collage (the collage screen),
          // Photo to Video (the photo-to-video door), Clipper
          // (the stream-link door), Teleprompter (the script
          // record door, wave 72), My
          // Projects (the Library tab), Templates (the Templates
          // tab) and Help (the Help Center).
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.7,
            children: [
              _ShortcutCard(
                icon: Icons.add_circle,
                label: 'New Video',
                onTap: onNewVideo,
              ),
              _ShortcutCard(
                icon: Icons.photo_outlined,
                label: 'Edit Photo',
                onTap: onEditPhoto,
              ),
              _ShortcutCard(
                icon: Icons.grid_view,
                label: 'Collage',
                onTap: onMakeCollage,
              ),
              _ShortcutCard(
                icon: Icons.slideshow,
                label: 'Photo to Video',
                onTap: onPhotoToVideo,
              ),
              _ShortcutCard(
                icon: Icons.content_cut,
                // The Clipper section's brand name (wave 67).
                label: 'PlayCut',
                onTap: onClipper,
              ),
              _ShortcutCard(
                icon: Icons.record_voice_over_outlined,
                label: 'Teleprompter',
                onTap: onTeleprompter,
              ),
              _ShortcutCard(
                icon: Icons.video_library,
                label: 'My Projects',
                onTap: onOpenLibrary,
              ),
              _ShortcutCard(
                icon: Icons.style,
                label: 'Templates',
                onTap: onOpenTemplates,
              ),
              _ShortcutCard(
                icon: Icons.help_outline,
                label: 'Help',
                onTap: onOpenHelp,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// The MAKE YOUR FIRST VIDEO card (wave 46): the three steps
// of a first video in plain beginner words — the same three
// steps the Beginner's Guide opens by pointing at (its note
// repeats these very words, so the card and the guide never
// drift apart) — with one Start button that runs Home's
// ordinary New Video flow (create the project, open the
// editor): no parallel machinery, just a guided door into
// the flow that already exists. The card stands on Home
// only while the library is empty (see _HomeTab).
class _FirstVideoCard extends StatelessWidget {
  // The Start button: Home's New Video action itself.
  final VoidCallback onStart;

  const _FirstVideoCard({required this.onStart});

  @override
  Widget build(BuildContext context) {
    return Card(
      // A key so tests can address the card directly.
      key: const ValueKey<String>('home-first-video-card'),
      // No margin: Home's column owns the spacing, like the
      // recents cards.
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The card's promise.
            const Text(
              'Make your first video',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: ShellColors.text,
              ),
            ),
            const SizedBox(height: 4),
            // One quiet line under it: the help is built in.
            const Text(
              'Three small steps — the app guides you through each one.',
              style: TextStyle(fontSize: 13, color: ShellColors.muted),
            ),
            const SizedBox(height: 14),
            // The three steps, in the order they happen.
            const _FirstVideoStep(
              number: 1,
              title: 'Add your clips',
              body: 'Pick videos from your phone — they line up in order.',
            ),
            const _FirstVideoStep(
              number: 2,
              title: 'Make it look good',
              body:
                  'Try a filter, add words or music — only if you want to.',
            ),
            const _FirstVideoStep(
              number: 3,
              title: 'Save your video',
              body:
                  'Export it, and find it in your Gallery, ready to share.',
            ),
            const SizedBox(height: 6),
            // The one way in: a full-width Start button.
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                // A key so tests can press the very button.
                key: const ValueKey<String>('home-first-video-start'),
                onPressed: onStart,
                child: const Text('Start'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// One step of the first-video card: the step's number in an
// accent circle, its short title in bold, and one plain line
// saying what happens (the Beginner's Guide's step grammar,
// smaller — see help_center_screen.dart's _GuideStep).
class _FirstVideoStep extends StatelessWidget {
  // The step's position on the card (1-based).
  final int number;

  // The step's short title — the card's own words, which the
  // Beginner's Guide's opening note repeats.
  final String title;

  // What happens in this step, in one plain line.
  final String body;

  const _FirstVideoStep({
    required this.number,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The step's number in an accent circle.
          CircleAvatar(
            radius: 13,
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            child: Text(
              '$number',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Title over the one line of what happens.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The step's title.
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: ShellColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                // What happens, in one plain line.
                Text(
                  body,
                  style: const TextStyle(
                    fontSize: 13,
                    color: ShellColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// One Home shortcut tile: an icon over a word, in a tappable card.
class _ShortcutCard extends StatelessWidget {
  // The tile's icon.
  final IconData icon;

  // The tile's word.
  final String label;

  // Where the tile goes.
  final VoidCallback onTap;

  const _ShortcutCard({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // The live accent colours the shortcut's icon, over the
    // shell's soft-grey tile.
    final accent = Theme.of(context).colorScheme.primary;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.tileRadius)),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // A shared soft tile makes every shortcut read as
            // a designed control rather than a floating glyph.
            // (36px and a 6px gap since wave 28: with the label
            // held to one line, the tile fits the grid cell at
            // the smallest phone sizes instead of overflowing.)
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: ShellColors.tile,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 20, color: accent),
            ),
            const SizedBox(height: 6),
            // The shortcut's exact label in the compact UI
            // size, held to ONE line: a wrapped second line is
            // what overflowed the cell in the wave-21 style.
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: ShellColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// The TEMPLATES tab: two sections in one scrolling page — the
// structural Video Templates first (ready-made edits with places
// to fill), then the built-in Looks (style packages) below, each
// under its own heading and one honest framing line.
class _TemplatesTab extends StatelessWidget {
  // A look card tapped (the shell confirms, then starts it).
  final void Function(TemplatePackage package) onPick;

  // A structural-template card tapped (the shell confirms, then
  // starts it).
  final void Function(StructuralTemplate template) onPickStructural;

  const _TemplatesTab({
    required this.onPick,
    required this.onPickStructural,
  });

  // One card of the tab's shared grammar: a gradient panel, the
  // name, the ingredients in small text — and, for a structural
  // template, its plan line ("6 clips • about 8 seconds") under
  // the ingredients, in the accent. [planLabel] is null for looks.
  Widget _card(
    BuildContext context, {
    required String name,
    required String ingredientsLabel,
    required String? planLabel,
    required int swatchStartArgb,
    required int swatchEndArgb,
    required VoidCallback onTap,
  }) {
    return Card(
      // No margin: the cell's size is budgeted exactly, like the
      // Home recents cards.
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The template's colours, as a gradient panel.
            Container(
              height: 48,
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(swatchStartArgb),
                    Color(swatchEndArgb),
                  ],
                ),
              ),
              child: const Icon(
                Icons.movie_outlined,
                color: Colors.white54,
              ),
            ),
            // The name, then the ingredients in small text, then
            // (structural templates only) the plan line.
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    // One line, always: a wrapped name would push
                    // the ingredients out of the card on narrow
                    // phones.
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    ingredientsLabel,
                    // Capped so a long ingredient list can never
                    // push the card into overflow.
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.6),
                    ),
                  ),
                  if (planLabel != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      planLabel,
                      // One line, like the name: the plan is a
                      // count and a length, it always fits.
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // A two-column card grid that sizes itself to its cards, for
  // the tab's single scrolling page (the page scrolls, the grids
  // just take their height).
  Widget _grid({
    required int itemCount,
    required double childAspectRatio,
    required Widget Function(BuildContext context, int index) itemBuilder,
  }) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: childAspectRatio,
      ),
      itemCount: itemCount,
      itemBuilder: itemBuilder,
    );
  }

  // A section's heading, the way both sections wear it.
  Widget _heading(String text, {bool first = false}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, first ? 16 : 24, 16, 0),
      child: Text(
        text,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
  }

  // A section's honest framing line, under its heading.
  Widget _framing(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Text(text, style: const TextStyle(fontSize: 16)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      // A key so tests can scroll this page (the shell keeps
      // several scrollables alive at once, one per tab).
      key: const ValueKey<String>('templates-list'),
      children: [
        // The structural templates: ready-made edits whose shape
        // is decided — the user only fills the places.
        _heading('Video Templates', first: true),
        _framing(
          'Ready-made edits — tap one, then add your clips '
          'into its places.',
        ),
        _grid(
          itemCount: structuralTemplates.length,
          // A touch shorter than the looks' cells: the card
          // carries one more line (the plan) under the same
          // gradient + name + ingredients (the small-screen tests
          // hold this to account).
          childAspectRatio: 0.70,
          itemBuilder: (context, index) {
            // This card's structural template.
            final template = structuralTemplates[index];
            return _card(
              context,
              name: template.name,
              ingredientsLabel: template.ingredientsLabel,
              planLabel: template.planLabel,
              swatchStartArgb: template.swatchStartArgb,
              swatchEndArgb: template.swatchEndArgb,
              onTap: () => onPickStructural(template),
            );
          },
        ),
        // The looks: style packages, unchanged — a look pre-sets
        // how a video looks, never its shape.
        _heading('Looks'),
        // The honest framing line: these are built-in looks, not
        // a downloaded catalogue.
        _framing(
          'Built-in looks — tap one to start a video with that style.',
        ),
        _grid(
          itemCount: templatePackages.length,
          // Tall enough for the gradient + name + three lines of
          // ingredients even on a 320-wide phone.
          childAspectRatio: 0.78,
          itemBuilder: (context, index) {
            // This card's look.
            final package = templatePackages[index];
            return _card(
              context,
              name: package.name,
              ingredientsLabel: package.ingredientsLabel,
              planLabel: null,
              swatchStartArgb: package.swatchStartArgb,
              swatchEndArgb: package.swatchEndArgb,
              onTap: () => onPick(package),
            );
          },
        ),
      ],
    );
  }
}

// The LIBRARY tab: every project, with its picture, name, date,
// total length and menu — plus the + New button, an honest
// empty state, and (wave 59) the search field and sort choice
// that find one project fast in a long library. Stateful only
// for the search text: it lives here, in the tab, and nowhere
// else — never written to the store, so a fresh visit starts
// unfiltered (the sort choice, by contrast, is the shell's,
// and IS remembered).
class _LibraryTab extends StatefulWidget {
  // The library entries, newest first.
  final List<_ProjectEntry> entries;

  // Card thumbnails by project id.
  final Map<String, File> thumbFiles;

  // The order the list currently stands in (wave 59).
  final LibrarySort sort;

  // A new order picked from the sort choice.
  final void Function(LibrarySort sort) onSortChanged;

  // The + New button tapped (the same action as Home's New Video).
  final VoidCallback onNewProject;

  // The Import package button tapped (a package file comes back
  // into the library as a new project).
  final VoidCallback onImportPackage;

  // A project row tapped (opens it).
  final void Function(_ProjectEntry entry) onOpenProject;

  // A project menu choice tapped.
  final void Function(_ProjectEntry entry, _ProjectMenuAction action)
      onMenuAction;

  const _LibraryTab({
    required this.entries,
    required this.thumbFiles,
    required this.sort,
    required this.onSortChanged,
    required this.onNewProject,
    required this.onImportPackage,
    required this.onOpenProject,
    required this.onMenuAction,
  });

  @override
  State<_LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<_LibraryTab> {
  // The search field's controller, born and disposed with the
  // tab (the rename dialog's controller habit).
  final TextEditingController _searchController = TextEditingController();

  // The search words as typed. Filtering reads them trimmed
  // and case-folded (see _libraryVisibleEntries).
  String _query = '';

  @override
  void dispose() {
    // The field's controller dies with the tab.
    _searchController.dispose();
    super.dispose();
  }

  // The search's clear button: empty the field and the words
  // together, so the whole list comes back at once.
  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    // The tab's fields, read off the widget (the state holds
    // only the search text).
    final entries = widget.entries;
    final thumbFiles = widget.thumbFiles;
    final onNewProject = widget.onNewProject;
    final onImportPackage = widget.onImportPackage;
    final onOpenProject = widget.onOpenProject;
    final onMenuAction = widget.onMenuAction;
    // The list as the user currently sees it: the search's
    // filter and the picked order over COPIES — the stored
    // library is never touched (wave 59).
    final visible = _libraryVisibleEntries(entries, _query, widget.sort);
    // Muted colour for the rows' second lines.
    final muted = Theme.of(context)
        .colorScheme
        .onSurface
        .withValues(alpha: 0.6);
    return Column(
      children: [
        // The header: the count and + New on the first line, the
        // Import package button on its own line under it (two
        // labelled buttons beside the count never fit the
        // smallest phones — the shell's small-size test walks
        // this tab at 320 wide).
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // How many projects there are (or the invitation).
                  Expanded(
                    child: Text(
                      entries.isEmpty
                          ? 'Your projects live here.'
                          : '${entries.length} '
                              '${entries.length == 1 ? 'project' : 'projects'}',
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                  // + New: the same fresh-project action as Home's card.
                  FilledButton.icon(
                    // A key so tests can press the very button.
                    key: const ValueKey<String>('library-new'),
                    onPressed: onNewProject,
                    icon: const Icon(Icons.add),
                    label: const Text('New'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Import package: a package file becomes a project.
              OutlinedButton.icon(
                // A key so tests can press the very button.
                key: const ValueKey<String>('library-import-package'),
                onPressed: onImportPackage,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Import package'),
              ),
              // Find one fast (wave 59): the search field and
              // the sort choice on one row under the buttons.
              // They stand only when there are projects to
              // search — an empty library keeps its plain
              // header and its empty state, exactly as before.
              if (entries.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    // The search field: the list filters as the
                    // user types (see _libraryVisibleEntries).
                    Expanded(
                      child: TextField(
                        // A key so tests can type into the field.
                        key: const ValueKey<String>('library-search'),
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: 'Search your projects',
                          prefixIcon: const Icon(Icons.search),
                          // Clearing is one tap while words stand.
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  // A key so tests can press it.
                                  key: const ValueKey<String>(
                                      'library-search-clear'),
                                  icon: const Icon(Icons.close),
                                  tooltip: 'Clear search',
                                  onPressed: _clearSearch,
                                ),
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (value) =>
                            setState(() => _query = value),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // The sort choice: the order the list stands
                    // in. The shell remembers the pick across
                    // restarts; the search words are not
                    // remembered (they live in this tab's state).
                    DropdownButton<LibrarySort>(
                      // A key so tests can open the very choice.
                      key: const ValueKey<String>('library-sort'),
                      value: widget.sort,
                      items: [
                        for (final sort in LibrarySort.values)
                          DropdownMenuItem(
                            value: sort,
                            child: Text(sort.label),
                          ),
                      ],
                      onChanged: (sort) {
                        if (sort != null) widget.onSortChanged(sort);
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        // The list itself, or the empty state.
        Expanded(
          child: entries.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // A plain icon, then the friendly line,
                        // then the way in.
                        Icon(
                          Icons.movie_outlined,
                          size: 48,
                          color: muted,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'No projects yet — start your first video.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 16),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: onNewProject,
                          icon: const Icon(Icons.add),
                          label: const Text('New Video'),
                        ),
                      ],
                    ),
                  ),
                )
              : visible.isEmpty
                  // Projects exist, but the search hides every
                  // one: say so plainly, naming the words. This
                  // is NOT the empty-library state above — the
                  // way back is clearing the search, and the
                  // line must not pretend the library is empty.
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          "No projects match '${_query.trim()}'.",
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        // This row's project.
                        final entry = visible[index];
                        // Its second line: relative date, and the
                        // total length when the payload was readable.
                        final project = entry.project;
                        final date = formatRelativeDate(
                          entry.summary.updatedAt,
                          DateTime.now(),
                        );
                        final subtitle = project == null
                            ? date
                            : '$date · '
                                '${formatDuration(project.totalDuration)} total';
                        return Card(
                          margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            // The picture: a small wide thumbnail.
                            leading: SizedBox(
                              width: 64,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: _ProjectThumb(
                                  file: thumbFiles[entry.summary.id],
                                  height: 48,
                                ),
                              ),
                            ),
                            title: Text(
                              entry.summary.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(subtitle),
                            // The per-project menu: everything you can
                            // do to a project, in one place.
                            trailing: PopupMenuButton<_ProjectMenuAction>(
                              tooltip: 'Project options',
                              onSelected: (action) =>
                                  onMenuAction(entry, action),
                              itemBuilder: (context) => const [
                                PopupMenuItem(
                                  value: _ProjectMenuAction.open,
                                  child: Text('Open'),
                                ),
                                PopupMenuItem(
                                  value: _ProjectMenuAction.rename,
                                  child: Text('Rename'),
                                ),
                                PopupMenuItem(
                                  value: _ProjectMenuAction.duplicate,
                                  child: Text('Duplicate'),
                                ),
                                PopupMenuItem(
                                  value: _ProjectMenuAction.saveMoment,
                                  child: Text('Save this moment'),
                                ),
                                PopupMenuItem(
                                  value: _ProjectMenuAction.history,
                                  child: Text('History'),
                                ),
                                PopupMenuItem(
                                  value: _ProjectMenuAction.sharePackage,
                                  child: Text('Share project package'),
                                ),
                                PopupMenuItem(
                                  value: _ProjectMenuAction.delete,
                                  child: Text('Delete'),
                                ),
                              ],
                            ),
                            onTap: () => onOpenProject(entry),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

// The ME tab: who is signed in on this phone (or the way to sign
// in), the Help Center, Settings, and the version line. Nothing
// else — no tier card, no fake rows.
class _MeTab extends StatelessWidget {
  // The signed-in user, or null when signed out.
  final Account? user;

  // The running version's label ('' until it has been read).
  final String versionLabel;

  // The Settings row (and the account header) tapped.
  final VoidCallback onOpenSettings;

  // The Help Center row tapped.
  final VoidCallback onOpenHelpCenter;

  // The My Brand row tapped.
  final VoidCallback onOpenBrand;

  const _MeTab({
    required this.user,
    required this.versionLabel,
    required this.onOpenSettings,
    required this.onOpenHelpCenter,
    required this.onOpenBrand,
  });

  @override
  Widget build(BuildContext context) {
    // The signed-in user, when there is one.
    final signedIn = user;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        // The account header. Signed in: the initial in a circle,
        // the name and the email. Signed out: the way in — the
        // whole header opens Settings, whose Account section holds
        // the sign-in and sign-up forms.
        if (signedIn != null)
          ListTile(
            leading: CircleAvatar(
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              // The name's first letter (the name is never blank:
              // sign-up refuses a blank name).
              child: Text(signedIn.name.characters.first.toUpperCase()),
            ),
            title: Text(signedIn.name),
            subtitle: Text(signedIn.email),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenSettings,
          )
        else
          ListTile(
            leading: CircleAvatar(
              // The shell's soft tile grey: the plain surface is
              // white like the page, which made the avatar ring
              // invisible in the light shell (wave 28).
              backgroundColor:
                  Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const Icon(Icons.person_outline),
            ),
            title: const Text('Sign in'),
            subtitle: const Text('Tap to sign in or create your account.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenSettings,
          ),
        const Divider(),
        // The Help Center row.
        ListTile(
          leading: const Icon(Icons.help_outline),
          title: const Text('Help Center'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenHelpCenter,
        ),
        // The Settings row: the full six-section Settings screen.
        ListTile(
          leading: const Icon(Icons.settings),
          title: const Text('Settings'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenSettings,
        ),
        // The My Brand row: the user's brand kit (colours, logo,
        // title style) — the same screen Settings' About section
        // opens.
        ListTile(
          // A key so tests can address the row directly.
          key: const ValueKey<String>('me-my-brand'),
          leading: const Icon(Icons.branding_watermark_outlined),
          title: const Text('My Brand'),
          subtitle: const Text('Your colours, your logo, your title style'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenBrand,
        ),
        const Divider(),
        // The version line, centred and quiet — worded exactly
        // like Settings' About row ("Version: …" until read).
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            versionLabel.isEmpty ? 'Version: …' : 'Version: $versionLabel',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: 0.6),
            ),
          ),
        ),
      ],
    );
  }
}

// The Photo to Video choices sheet: how long the still clip
// runs (3, 5 or 10 seconds) and its camera move (Still, the
// zooms and the pans), then Make video. Stateful only for the
// two choices; it answers them as one record, or null when the
// user backs out.
class _PhotoToVideoSheet extends StatefulWidget {
  // The photo's display name, shown so the user knows which
  // photo is being turned into a video.
  final String photoName;

  const _PhotoToVideoSheet({required this.photoName});

  @override
  State<_PhotoToVideoSheet> createState() => _PhotoToVideoSheetState();
}

class _PhotoToVideoSheetState extends State<_PhotoToVideoSheet> {
  // The chosen length in seconds (5 is the friendly middle).
  int _seconds = 5;

  // The chosen movement (Still until the user asks for motion).
  PhotoVideoMovement _movement = PhotoVideoMovement.still;

  @override
  Widget build(BuildContext context) {
    // The sheet scrolls inside its padding, so it fits any
    // phone height without ever overflowing.
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The sheet's question.
              const Text(
                'Photo to Video',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              // Which photo this is about.
              Text(widget.photoName),
              const SizedBox(height: 16),
              // The length choice.
              const Text(
                'Length',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final seconds in const [3, 5, 10])
                    ChoiceChip(
                      // A key so tests can press the very chip.
                      key: ValueKey<String>('photo-video-length-$seconds'),
                      label: Text('$seconds seconds'),
                      selected: _seconds == seconds,
                      onSelected: (_) => setState(() => _seconds = seconds),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              // The camera-move choice (wave 45's name for
              // wave 17's Movement choice, widened from the
              // Still / Slow Zoom pair to seven moves).
              const Text(
                'Camera move',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final movement in PhotoVideoMovement.values)
                    ChoiceChip(
                      // A key so tests can press the very chip.
                      key: ValueKey<String>(
                          'photo-video-movement-${movement.name}'),
                      label: Text(movement.label),
                      selected: _movement == movement,
                      onSelected: (_) => setState(() => _movement = movement),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              // The second door (wave 79): the same photo
              // and length, filmed as a 3D Photo Scene —
              // its own setup sheet opens (camera, depth,
              // light, colour look), and the scene becomes
              // a new project's first clip.
              OutlinedButton.icon(
                // A key so tests can press the very button.
                key: const ValueKey<String>('photo-video-scene'),
                onPressed: () => Navigator.of(context).pop((
                  length: Duration(seconds: _seconds),
                  movement: PhotoVideoMovement.still,
                  scene: true,
                )),
                icon: const Icon(Icons.view_in_ar),
                label: const Text('Make a 3D Photo Scene\u2026'),
              ),
              const SizedBox(height: 16),
              // What happens next, in plain words — the small
              // print the door promises.
              const Text(
                'Makes a new project with this photo as a video clip. '
                'Add music and titles in the editor.',
              ),
              const SizedBox(height: 20),
              // Not now / Make video, side by side.
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Not now'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      // A key so tests can press the very button.
                      key: const ValueKey<String>('photo-video-make'),
                      onPressed: () => Navigator.of(context).pop((
                        length: Duration(seconds: _seconds),
                        movement: _movement,
                        scene: false,
                      )),
                      child: const Text('Make video'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The busy dialog shown while a photo-to-video render runs: a
// spinner and one plain line. Not dismissible — the render is
// short, and its outcome (the editor opening, or the real
// error) always follows.
class _MakingVideoDialog extends StatelessWidget {
  const _MakingVideoDialog();

  @override
  Widget build(BuildContext context) {
    return const AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Text('Making your video…'),
        ],
      ),
    );
  }
}
