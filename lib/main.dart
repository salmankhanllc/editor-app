// main.dart — app entry point.
//
// "Editor" (working name — sal will choose the public name later) is a
// simple video editor for beginners: add videos, trim/split/join them on
// a timeline, pick a size, export. Dark CapCut-class theme throughout.
//
// Since the shell wave the app opens on the APP SHELL
// (ui/app_shell.dart): four tabs — Home, Templates, Library, Me —
// and the editor is a screen the shell pushes for one project at a
// time. Start-up therefore does less than it used to (the old
// single-project resume now lives in the shell's project library,
// which migrates the old save on its first read):
//   1. It reads the user's saved Defaults (the accent colour and
//      the auto-save choice) from the phone's storage. A fresh
//      install has nothing saved, so the fallbacks apply.
//   2. It creates the LIVE auto-save switch from the saved choice.
//      The shell hands it to every editor it opens (their saves
//      write through it into the open project's library slot) and
//      to Settings, so the toggle takes effect at once, with no
//      restart.
// The accent colour is wired the same live way: EditorApp holds it
// as state, and a pick in Settings rebuilds the theme immediately.

import 'package:material_ui/material_ui.dart';

import 'account/key_value_store.dart';
import 'clipper/clipper_source.dart';
import 'engine/filter_preview_service.dart';
import 'engine/photo_preview_service.dart';
import 'engine/photo_video_service.dart';
import 'engine/scene_service.dart';
import 'engine/direct_clip_service.dart';
import 'engine/direct_clip_session.dart';
import 'engine/project_package.dart';
import 'engine/prompter_camera.dart';
import 'engine/thumbnail_service.dart';
import 'settings/editor_defaults.dart';
import 'ui/app_shell.dart';
import 'ui/app_theme.dart';

Future<void> main() async {
  // Storage must be readable before runApp, so the binding is
  // initialized by hand (the documented pattern for async main).
  WidgetsFlutterBinding.ensureInitialized();
  // The one string store behind the accounts, the defaults and
  // the project library.
  final kv = SharedPreferencesKeyValueStore();
  // The user's saved choices (fallbacks when none saved).
  final defaults = await DefaultsStore(kv).load();
  // The LIVE auto-save switch, born from the saved choice and
  // shared with the shell (and through it, the editors it opens
  // and Settings), so its toggle takes effect on the very next
  // edit.
  final autoSaveSwitch = AutoSaveSwitch(defaults.autoSave);
  runApp(EditorApp(
    keyValueStore: kv,
    initialAccentArgb: defaults.accentArgb,
    autoSaveSwitch: autoSaveSwitch,
  ));
}

// The root widget: sets the dark theme and shows the app shell.
// Stateful only for the accent colour: the theme grows from that one
// seed, and a pick in Settings must re-theme the whole app at once.
class EditorApp extends StatefulWidget {
  const EditorApp({
    super.key,
    this.keyValueStore,
    this.initialAccentArgb,
    this.autoSaveSwitch,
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
  });

  // The string store behind accounts + defaults + the project
  // library. The app passes the same instance the start-up read
  // the defaults from; tests may pass an in-memory fake. Null =
  // the shell creates the real SharedPreferences-backed store
  // itself.
  final KeyValueStore? keyValueStore;

  // The shell accent colour (ARGB) the theme starts with: the
  // user's saved pick, read at start-up. Null = the design cyan
  // default.
  final int? initialAccentArgb;

  // The LIVE auto-save switch the start-up created, handed down to
  // the shell so every editor save writes through it and Settings
  // flips the same switch. Null = the shell creates one, on
  // (tests).
  final AutoSaveSwitch? autoSaveSwitch;

  // Optional thumbnail service for the shell's project cards and
  // the editor's timeline (tests pass a fake). Null = the real
  // ffmpeg-backed service.
  final ThumbnailService? thumbnailService;

  // Optional filter-preview service, handed on to the editor.
  // Null = the real one.
  final FilterPreviewService? filterPreviewService;

  // Optional photo-preview service, handed on to the shell (and
  // through it to the photo editor). Null = the real one.
  final PhotoPreviewService? photoPreviewService;

  // Optional project-package service, handed on to the shell
  // (tests pass one working over temp folders). Null = the real
  // platform one.
  final ProjectPackageService? packageService;

  // Optional package-file picker, handed on to the shell (tests
  // answer a prepared package path). Null = the real file picker.
  final Future<String?> Function()? packagePicker;

  // Optional photo-to-video renderer, handed on to the shell
  // (tests pass a fake that "renders" into a temp folder). Null =
  // the real platform one.
  final PhotoToVideoService? photoVideoService;

  // Optional photo picker for the shell's Photo to Video door,
  // handed on to the shell (tests answer a prepared photo path).
  // Null = the real file picker.
  final Future<String?> Function()? photoVideoPicker;

  // Optional 3D Photo Scene baker for the shell's Photo to
  // Video door (wave 79), handed on to the shell (tests pass
  // a fake). Null = the real platform one.
  final PhotoSceneService? sceneService;

  // Optional YouTube source for the shell's Clipper door,
  // handed on to the shell (tests pass a fake, so the door's
  // flow runs without the network). Null = the real YouTube
  // source.
  final ClipperSource? clipperSource;

  // Optional Direct Clips service (wave 80), handed on to
  // the shell: the Clipper door's "make clips" path and
  // the editor's Make Clips section run over it. Null =
  // the real platform service.
  final DirectClipService? directClipService;

  // Optional Direct Clips session store (wave 82), handed
  // on with the service: the sheet's on-disk memory of a
  // visit (its analysis, ticks, titles, finished clips
  // and step log). Null = the real app-files store.
  final DirectClipSessionStore? directClipSessionStore;

  // Optional camera for the shell's Teleprompter door,
  // handed on to the shell (tests pass a fake, so the door's
  // record flow runs without a phone). Null = the real
  // plugin camera.
  final PrompterCamera? prompterCamera;

  @override
  State<EditorApp> createState() => _EditorAppState();
}

class _EditorAppState extends State<EditorApp> {
  // The string store the shell is built over: the one passed in,
  // or the real SharedPreferences-backed store.
  late final KeyValueStore _kv =
      widget.keyValueStore ?? SharedPreferencesKeyValueStore();

  // The auto-save switch the shell is built with: the one passed
  // in, or a fresh one, on (the Settings default).
  late final AutoSaveSwitch _autoSaveSwitch =
      widget.autoSaveSwitch ?? AutoSaveSwitch(true);

  // The shell accent colour currently in force, as an ARGB
  // integer. Starts at the saved pick (or the design cyan) and
  // changes when Settings reports a new pick.
  late int _accentArgb =
      widget.initialAccentArgb ?? EditorDefaults.defaultAccentArgb;

  // A new accent pick from Settings: rebuild the shell theme
  // around it, so the shell's buttons and highlights change
  // colour at once. The editor keeps its fixed design cyan
  // either way (wave 28's accent scoping, see app_theme.dart).
  // (The pick is also persisted by Settings itself; this callback
  // is only the live half.)
  void _onAccentChanged(int argb) {
    setState(() => _accentArgb = argb);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cutroom',
      // No debug banner ribbon (Wave 21): it only ever showed
      // in debug builds, and the design screenshots are captured
      // in one — the ribbon is not part of the design.
      debugShowCheckedModeBanner: false,
      // The app's root theme is the LIGHT shell theme (wave 28's
      // two-world design): the shell and every non-editor screen
      // live in it. The video and photo editors are wrapped in
      // the dark editor theme at their route pushes (app_shell),
      // so the accent picked here tints shell highlights only.
      theme: buildShellTheme(_accentArgb),
      home: AppShell(
        keyValueStore: _kv,
        autoSaveSwitch: _autoSaveSwitch,
        thumbnailService: widget.thumbnailService,
        filterPreviewService: widget.filterPreviewService,
        photoPreviewService: widget.photoPreviewService,
        packageService: widget.packageService,
        packagePicker: widget.packagePicker,
        photoVideoService: widget.photoVideoService,
        photoVideoPicker: widget.photoVideoPicker,
        sceneService: widget.sceneService,
        clipperSource: widget.clipperSource,
        directClipService: widget.directClipService,
        directClipSessionStore: widget.directClipSessionStore,
        prompterCamera: widget.prompterCamera,
        onAccentChanged: _onAccentChanged,
      ),
    );
  }
}
