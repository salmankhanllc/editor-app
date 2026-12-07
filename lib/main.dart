// main.dart — app entry point.
//
// "PlayCut" is a clipper (wave 85's pivot; renamed
// from Cutroom in wave 86 — the label and icon only;
// the package, the update line and every on-disk
// format kept their names): paste a
// YouTube link or pick a video from the phone, and
// the app finds its strongest moments and makes
// short 9:16 clips from them — on the phone, nothing
// uploaded. The app opens on the APP SHELL
// (ui/app_shell.dart): four tabs — PlayCut (the
// home), Sounds, My Brand, Settings.
//
// Start-up does two things:
//   1. It reads the user's saved Defaults (the accent
//      colour) from the phone's storage. A fresh
//      install has nothing saved, so the fallbacks
//      apply.
//   2. It creates the app over the same string store,
//      so every tab's stores read what start-up read.
// The accent colour is live: EditorApp holds it as
// state, and a pick in Settings rebuilds the theme
// immediately.

import 'package:material_ui/material_ui.dart';

import 'account/key_value_store.dart';
import 'clipper/clipper_source.dart';
import 'engine/direct_clip_service.dart';
import 'engine/direct_clip_session.dart';
import 'engine/media_probe.dart';
import 'engine/sfx_preview.dart';
import 'engine/sfx_service.dart';
import 'settings/editor_defaults.dart';
import 'storage/media_saver.dart';
import 'ui/app_shell.dart';
import 'ui/app_theme.dart';
import 'ui/sounds_screen.dart';

Future<void> main() async {
  // Storage must be readable before runApp, so the binding is
  // initialized by hand (the documented pattern for async main).
  WidgetsFlutterBinding.ensureInitialized();
  // The one string store behind the accounts, the defaults,
  // the brand kit and the sounds shelf.
  final kv = SharedPreferencesKeyValueStore();
  // The user's saved choices (fallbacks when none saved).
  final defaults = await DefaultsStore(kv).load();
  runApp(EditorApp(
    keyValueStore: kv,
    initialAccentArgb: defaults.accentArgb,
  ));
}

// The root widget: sets the theme and shows the app shell.
// Stateful only for the accent colour: the theme grows from
// that one seed, and a pick in Settings must re-theme the
// whole app at once.
class EditorApp extends StatefulWidget {
  const EditorApp({
    super.key,
    this.keyValueStore,
    this.initialAccentArgb,
    this.clipperSource,
    this.directClipService,
    this.directClipSessionStore,
    this.probe,
    this.mediaSaver,
    this.videoPicker,
    this.sfxService,
    this.previewPlayerFactory,
    this.pickSoundFile,
  });

  // The string store behind accounts + defaults + the
  // brand kit. The app passes the same instance the
  // start-up read the defaults from; tests may pass an
  // in-memory fake. Null = the shell creates the real
  // SharedPreferences-backed store itself.
  final KeyValueStore? keyValueStore;

  // The shell accent colour (ARGB) the theme starts with:
  // the user's saved pick, read at start-up. Null = the
  // design cyan default.
  final int? initialAccentArgb;

  // Optional YouTube source for the shell's PlayCut tab,
  // handed on to the shell (tests pass a fake, so the
  // flow runs without the network). Null = the real
  // YouTube source.
  final ClipperSource? clipperSource;

  // Optional Direct Clips service (wave 80), handed on to
  // the shell: the PlayCut tab's "make clips" path runs
  // over it. Null = the real platform service.
  final DirectClipService? directClipService;

  // Optional Direct Clips session store (wave 82), handed
  // on with the service: the sheet's on-disk memory of a
  // visit (its analysis, ticks, titles, finished clips
  // and step log). Null = the real app-files store.
  final DirectClipSessionStore? directClipSessionStore;

  // Optional media probe for the PlayCut tab's
  // pick-a-video entry and the Sounds tab's add-a-sound.
  // Null = the real platform probe.
  final MediaProbe? probe;

  // Optional Gallery saver for the PlayCut tab's save
  // actions. Null = the real platform saver.
  final MediaSaver? mediaSaver;

  // Optional video picker seam for the PlayCut tab.
  // Null = the real file picker.
  final Future<String?> Function()? videoPicker;

  // Optional SFX service for the Sounds tab. Null = the
  // real service.
  final SfxService? sfxService;

  // Optional preview-player factory for the Sounds tab.
  // Null = the real player.
  final SfxPreviewPlayer Function()? previewPlayerFactory;

  // Optional sound picker seam for the Sounds tab. Null =
  // the real file picker.
  final Future<SoundFilePick?> Function()? pickSoundFile;

  @override
  State<EditorApp> createState() => _EditorAppState();
}

class _EditorAppState extends State<EditorApp> {
  // The string store the shell is built over: the one passed in,
  // or the real SharedPreferences-backed store.
  late final KeyValueStore _kv =
      widget.keyValueStore ?? SharedPreferencesKeyValueStore();

  // The shell accent colour currently in force, as an ARGB
  // integer. Starts at the saved pick (or the design cyan) and
  // changes when Settings reports a new pick.
  late int _accentArgb =
      widget.initialAccentArgb ?? EditorDefaults.defaultAccentArgb;

  // A new accent pick from Settings: rebuild the shell theme
  // around it, so the shell's buttons and highlights change
  // colour at once. (The pick is also persisted by Settings
  // itself; this callback is only the live half.)
  void _onAccentChanged(int argb) {
    setState(() => _accentArgb = argb);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PlayCut',
      // No debug banner ribbon (Wave 21): it only ever showed
      // in debug builds, and the design screenshots are captured
      // in one — the ribbon is not part of the design.
      debugShowCheckedModeBanner: false,
      // The app's theme is the LIGHT shell theme (wave 28's
      // design): every screen lives in it now that the dark
      // editor is gone (wave 85).
      theme: buildShellTheme(_accentArgb),
      home: AppShell(
        keyValueStore: _kv,
        clipperSource: widget.clipperSource,
        directClipService: widget.directClipService,
        directClipSessionStore: widget.directClipSessionStore,
        onAccentChanged: _onAccentChanged,
        probe: widget.probe,
        mediaSaver: widget.mediaSaver,
        videoPicker: widget.videoPicker,
        sfxService: widget.sfxService,
        previewPlayerFactory: widget.previewPlayerFactory,
        pickSoundFile: widget.pickSoundFile,
      ),
    );
  }
}
