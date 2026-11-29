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
//   * Home — a big accent "New Video" card beside an "Edit Photo"
//     card (the photo editor's door: a remembered photo edit
//     resumes, a first tap picks a photo), the recent projects
//     (real thumbnails: the first frame of each project's first
//     clip, from the same ThumbnailService the timeline uses),
//     and a shortcuts grid whose tiles all go somewhere real.
//   * Templates — the built-in look packages
//     (models/template_package.dart): honest built-in styles, not
//     a fake cloud catalogue. Picking one confirms, then creates
//     a project pre-set with the look and opens the editor.
//   * Library — every project in the ProjectLibrary: thumbnail,
//     name, relative date, total length, and a menu (Open,
//     Rename, Duplicate, Delete). Deleting a project never
//     deletes the videos it used, and the dialog says so.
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
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../account/account_store.dart';
import '../account/key_value_store.dart';
import '../engine/filter_preview_service.dart';
import '../engine/photo_preview_service.dart';
import '../engine/thumbnail_service.dart';
import '../models/photo_edit.dart';
import '../models/project.dart';
import '../models/template_package.dart';
import '../settings/editor_defaults.dart';
import '../state/editor_state.dart';
import '../storage/photo_store.dart';
import '../storage/project_library.dart';
import '../updates/update_service.dart';
import 'help_center_screen.dart';
import 'home_screen.dart';
import 'photo_editor_screen.dart';
import 'settings_screen.dart';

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
enum _ProjectMenuAction { open, rename, duplicate, delete }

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

  // The thumbnail service the project cards use.
  late final ThumbnailService _thumbnails =
      widget.thumbnailService ?? createDefaultThumbnailService();

  // The photo-preview service the photo editor uses.
  late final PhotoPreviewService _photoPreviews =
      widget.photoPreviewService ?? createDefaultPhotoPreviewService();

  // Which tab is showing: 0 Home, 1 Templates, 2 Library, 3 Me.
  int _tabIndex = 0;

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
    return Project.empty()
        .copyWith(canvas: defaults.canvas, quality: defaults.quality);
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
    await _openEditor(summary.id, project);
  }

  // A Templates pick, confirmed: create a project pre-set with
  // the look and open it in the editor.
  Future<void> _startFromTemplate(TemplatePackage package) async {
    // The defaults-seeded project, with the look laid over it.
    final seeded = package.seedProject(await _projectFromDefaults());
    final summary =
        await _library.create(name: _nextProjectName(), project: seeded);
    if (!mounted) return;
    await _openEditor(summary.id, seeded);
  }

  // Opens one listed project in the editor.
  Future<void> _openProject(_ProjectEntry entry) async {
    // The payload as loaded by the lists; an unreadable one opens
    // as an empty project (its slot heals on the first edit's
    // auto-save).
    await _openEditor(entry.summary.id, entry.project ?? Project.empty());
  }

  // Pushes the editor for one project id. The EditorState is
  // built here, over the project's library slot: every committed
  // edit auto-saves into that slot while the Settings auto-save
  // switch is on. The shell owns the state and disposes it when
  // the editor pops; the lists then reload, so the project's new
  // date and thumbnail meet the user on the way back.
  Future<void> _openEditor(String projectId, Project project) async {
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
        builder: (_) => HomeScreen(
          state: state,
          keyValueStore: widget.keyValueStore,
          thumbnailService: widget.thumbnailService,
          filterPreviewService: widget.filterPreviewService,
          autoSaveSwitch: widget.autoSaveSwitch,
          onAccentChanged: widget.onAccentChanged,
          // The header's back button returns here.
          onClose: () => Navigator.of(context).pop(),
        ),
      ),
    );
    // The editor is gone: its state goes with it (the screen only
    // disposes states it created itself, and this one is ours).
    state.dispose();
    // The project's date (and maybe thumbnail) changed in there.
    if (mounted) unawaited(_reload());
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
        builder: (_) => PhotoEditorScreen(
          initialEdit: edit,
          keyValueStore: widget.keyValueStore,
          previewService: _photoPreviews,
          autoSaveSwitch: widget.autoSaveSwitch,
          // The header's back button returns here.
          onClose: () => Navigator.of(context).pop(),
        ),
      ),
    );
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
      case _ProjectMenuAction.delete:
        await _deleteProject(entry);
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
        ),
      ),
    );
    if (mounted) unawaited(_loadAccount());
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
    const titles = ['Editor', 'Templates', 'My Projects', 'Me'];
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
            onOpenProject: (entry) => unawaited(_openProject(entry)),
            onOpenLibrary: () => _selectTab(2),
            onOpenTemplates: () => _selectTab(1),
            onOpenHelp: _openHelpCenter,
          ),
          _TemplatesTab(
            onPick: (package) => unawaited(_confirmTemplate(package)),
          ),
          _LibraryTab(
            entries: _entries,
            thumbFiles: _thumbFiles,
            onNewProject: () => unawaited(_startNewVideo()),
            onOpenProject: (entry) => unawaited(_openProject(entry)),
            onMenuAction: (entry, action) =>
                unawaited(_onMenuAction(entry, action)),
          ),
          _MeTab(
            user: _user,
            versionLabel: _versionLabel,
            onOpenSettings: () => unawaited(_openSettings()),
            onOpenHelpCenter: _openHelpCenter,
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
      // A faint surface behind the picture (and behind the icon).
      color: Colors.white.withValues(alpha: 0.06),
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

// The HOME tab: the New Video and Edit Photo cards, the recent
// projects, and the shortcuts grid — nothing else, nothing fake.
class _HomeTab extends StatelessWidget {
  // The library entries, newest first.
  final List<_ProjectEntry> entries;

  // Card thumbnails by project id.
  final Map<String, File> thumbFiles;

  // The New Video card (and the New Video shortcut) tapped.
  final VoidCallback onNewVideo;

  // The Edit Photo card (and the Edit Photo shortcut) tapped.
  final VoidCallback onEditPhoto;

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
    required this.onOpenProject,
    required this.onOpenLibrary,
    required this.onOpenTemplates,
    required this.onOpenHelp,
  });

  @override
  Widget build(BuildContext context) {
    // The accent pair the New Video card is painted with.
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The two start cards, side by side in one family: the
          // big accent New Video card (the one action this screen
          // exists for, impossible to miss) and the Edit Photo
          // card — the same card shape, icon and words, in the
          // plain surface with the accent on its icon and title,
          // so the two read as a pair without shouting alike.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // New Video: the accent card.
              Expanded(
                child: Card(
                  color: scheme.primary,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    // A key so tests can press the very card a user
                    // presses.
                    key: const ValueKey<String>('home-new-video'),
                    onTap: onNewVideo,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.add_circle,
                            size: 40,
                            color: scheme.onPrimary,
                          ),
                          const SizedBox(height: 10),
                          // The words: what it does, in beginner
                          // English.
                          Text(
                            'New Video',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: scheme.onPrimary,
                            ),
                          ),
                          Text(
                            'Start a fresh video project',
                            style: TextStyle(color: scheme.onPrimary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Edit Photo: the photo editor's card.
              Expanded(
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    // A key so tests can press the very card.
                    key: const ValueKey<String>('home-edit-photo'),
                    onTap: onEditPhoto,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.photo_outlined,
                            size: 40,
                            color: scheme.primary,
                          ),
                          const SizedBox(height: 10),
                          // The words: what it does, plainly.
                          Text(
                            'Edit Photo',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: scheme.primary,
                            ),
                          ),
                          const Text(
                            'Filters, text and stickers for a photo',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // The recent projects heading.
          const Text(
            'Recent projects',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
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
                      // exactly (frame + two text lines), and the
                      // Card's default margin would eat it and
                      // overflow the column by a hair.
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onOpenProject(entry),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // The real first frame (or the icon).
                            _ProjectThumb(
                              file: thumbFiles[entry.summary.id],
                              height: 78,
                            ),
                            // Name over relative date.
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.summary.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    formatRelativeDate(
                                      entry.summary.updatedAt,
                                      DateTime.now(),
                                    ),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.6),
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
          const Text(
            'Shortcuts',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          // Five shortcuts, every one a real destination: New
          // Video (the same action as the big card), Edit Photo
          // (the photo editor), My Projects (the Library tab),
          // Templates (the Templates tab) and Help (the Help
          // Center).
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
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The icon wears the accent.
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 6),
            Text(label),
          ],
        ),
      ),
    );
  }
}

// The TEMPLATES tab: the built-in look packages as a grid of
// colour cards, under one honest line about what they are.
class _TemplatesTab extends StatelessWidget {
  // A look card tapped (the shell confirms, then starts it).
  final void Function(TemplatePackage package) onPick;

  const _TemplatesTab({required this.onPick});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The honest framing line: these are built-in looks, not
        // a downloaded catalogue.
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text(
            'Built-in looks — tap one to start a video with that style.',
            style: TextStyle(fontSize: 16),
          ),
        ),
        // The looks grid.
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate:
                const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              // Tall enough for the gradient + name + three lines
              // of ingredients even on a 320-wide phone (the
              // small-screen tests hold this to account).
              childAspectRatio: 0.78,
            ),
            itemCount: templatePackages.length,
            itemBuilder: (context, index) {
              // This card's look.
              final package = templatePackages[index];
              return Card(
                // No margin: the cell's size is budgeted exactly,
                // like the Home recents cards.
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onPick(package),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // The look's colours, as a gradient panel.
                      Container(
                        height: 48,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(package.swatchStartArgb),
                              Color(package.swatchEndArgb),
                            ],
                          ),
                        ),
                        child: const Icon(
                          Icons.movie_outlined,
                          color: Colors.white54,
                        ),
                      ),
                      // The name, then the ingredients in small text.
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              package.name,
                              // One line, always: a wrapped name
                              // would push the ingredients out of
                              // the card on narrow phones.
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              package.ingredientsLabel,
                              // Capped so a long ingredient list can
                              // never push the card into overflow.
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
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// The LIBRARY tab: every project, with its picture, name, date,
// total length and menu — plus the + New button and an honest
// empty state.
class _LibraryTab extends StatelessWidget {
  // The library entries, newest first.
  final List<_ProjectEntry> entries;

  // Card thumbnails by project id.
  final Map<String, File> thumbFiles;

  // The + New button tapped (the same action as Home's New Video).
  final VoidCallback onNewProject;

  // A project row tapped (opens it).
  final void Function(_ProjectEntry entry) onOpenProject;

  // A project menu choice tapped.
  final void Function(_ProjectEntry entry, _ProjectMenuAction action)
      onMenuAction;

  const _LibraryTab({
    required this.entries,
    required this.thumbFiles,
    required this.onNewProject,
    required this.onOpenProject,
    required this.onMenuAction,
  });

  @override
  Widget build(BuildContext context) {
    // Muted colour for the rows' second lines.
    final muted = Theme.of(context)
        .colorScheme
        .onSurface
        .withValues(alpha: 0.6);
    return Column(
      children: [
        // The header row: the count on the left, + New on the right.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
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
              : ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    // This row's project.
                    final entry = entries[index];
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

  const _MeTab({
    required this.user,
    required this.versionLabel,
    required this.onOpenSettings,
    required this.onOpenHelpCenter,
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
              backgroundColor: Theme.of(context).colorScheme.surface,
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
