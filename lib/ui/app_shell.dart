// app_shell.dart — the app shell (wave 85 rewrite).
//
// Until wave 84 this file carried the four-tab editor
// shell (Home / Templates / Library / Me) and every
// door into the timeline editor. Wave 85 is sal's
// pivot: the app (PlayCut since wave 86's rename) is
// a CLIPPER now — the heavy editor
// is gone, and the shell is four tabs around the one
// job:
//
//   * PlayCut — the home. The clipper screen standing
//     embedded: paste a link (the download engine) or
//     pick a video from the phone, then Make Clips
//     over it. The whole clip path lives behind this
//     tab.
//   * Sounds — the sound shelves (My Sounds + the
//     built-in effects), the My Brand kit's music
//     source.
//   * My Brand — the brand kit: colours, logo, title
//     style, default music, set once and worn by
//     every clip.
//   * Settings — the account, appearance, storage,
//     help and about sections, with the Updates entry
//     and the Our promise page behind it.
//
// What the old shell owned that is NOT here any more:
// projects and their library, templates, the photo
// doors, the teleprompter, the editor itself. The
// files those projects were made of stay on the
// phone untouched (nothing here deletes user work);
// the app simply no longer opens them — the accepted
// cost of the pivot, recorded in SLIM-INVENTORY.md.

import 'package:material_ui/material_ui.dart';

import '../account/account_store.dart';
import '../account/key_value_store.dart';
import '../clipper/clipper_source.dart';
import '../engine/ai_moments.dart';
import '../engine/direct_clip_service.dart';
import '../engine/direct_clip_session.dart';
import '../engine/media_probe.dart';
import '../engine/sfx_preview.dart';
import '../engine/sfx_service.dart';
import '../settings/editor_defaults.dart';
import '../storage/brand_store.dart';
import '../storage/look_store.dart';
import '../storage/media_saver.dart';
import '../storage/my_sounds_store.dart';
import '../storage/project_library.dart';
import 'brand_screen.dart';
import 'clipper_screen.dart';
import 'settings_screen.dart';
import 'sounds_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.keyValueStore,
    this.clipperSource,
    this.directClipService,
    this.directClipSessionStore,
    this.onAccentChanged,
    this.probe,
    this.mediaSaver,
    this.videoPicker,
    this.sfxService,
    this.previewPlayerFactory,
    this.pickSoundFile,
  });

  // The string store behind the accounts, the
  // defaults, the brand kit and the sounds shelf.
  final KeyValueStore keyValueStore;

  // Optional YouTube source for the PlayCut tab
  // (tests pass a fake). Null = the real source.
  final ClipperSource? clipperSource;

  // Optional Direct Clips service for the PlayCut
  // tab's Make Clips path (tests pass a fake). Null =
  // the real platform service.
  final DirectClipService? directClipService;

  // Optional Direct Clips session store (the sheet's
  // on-disk memory). Null = the real app-files store.
  final DirectClipSessionStore? directClipSessionStore;

  // Called with the new accent colour (ARGB) when
  // Settings reports a pick, so the app root can
  // rebuild its theme at once. Null = the pick is
  // only persisted.
  final void Function(int argb)? onAccentChanged;

  // Optional media probe, shared by the PlayCut
  // tab's pick-a-video entry and the Sounds tab's
  // add-a-sound. Null = the real platform probe.
  final MediaProbe? probe;

  // Optional Gallery saver for the PlayCut tab's
  // save actions. Null = the real platform saver.
  final MediaSaver? mediaSaver;

  // Optional video picker seam for the PlayCut tab.
  // Null = the real file picker.
  final Future<String?> Function()? videoPicker;

  // Optional SFX service for the Sounds tab. Null =
  // the real service.
  final SfxService? sfxService;

  // Optional preview-player factory for the Sounds
  // tab. Null = the real player.
  final SfxPreviewPlayer Function()? previewPlayerFactory;

  // Optional sound picker seam for the Sounds tab.
  // Null = the real file picker.
  final Future<SoundFilePick?> Function()? pickSoundFile;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  // The tab standing: 0 PlayCut, 1 Sounds, 2 My
  // Brand, 3 Settings. The app opens on PlayCut —
  // the clipper IS the home (wave 85).
  int _tab = 0;

  // The stores the tabs share, all over the one
  // string store the app was handed.
  late final BrandStore _brandStore = BrandStore(widget.keyValueStore);
  // The saved matched looks' shelf (wave 89), over
  // the same string store.
  late final LookStore _lookStore = LookStore(widget.keyValueStore);
  late final MySoundsStore _mySoundsStore =
      AppMySoundsStore(widget.keyValueStore);
  late final DefaultsStore _defaultsStore =
      DefaultsStore(widget.keyValueStore);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // The tabs stand in a stack: each keeps its own
      // state (the clipper's landed download, the
      // sounds shelf) while another tab is on show.
      body: IndexedStack(
        index: _tab,
        children: [
          // PlayCut, the home: the clipper screen in
          // its embedded standing (no result pops —
          // there is no editor behind it any more).
          ClipperScreen(
            embedded: true,
            source: widget.clipperSource,
            directClipService: widget.directClipService ??
                createDefaultDirectClipService(),
            directClipSessionStore: widget.directClipSessionStore,
            brandStore: _brandStore,
            aiKeyStore: AiKeyStore(widget.keyValueStore),
            lookStore: _lookStore,
            probe: widget.probe,
            mediaSaver: widget.mediaSaver,
            videoPicker: widget.videoPicker,
          ),
          // The sound shelves.
          SoundsScreen(
            mySoundsStore: _mySoundsStore,
            sfxService: widget.sfxService,
            previewPlayerFactory: widget.previewPlayerFactory,
            pickSoundFile: widget.pickSoundFile,
            probe: widget.probe,
          ),
          // The brand kit.
          BrandScreen(
            brandStore: _brandStore,
            mySoundsStore: _mySoundsStore,
          ),
          // Settings: account, appearance, storage,
          // help, about — with Updates and Our promise
          // behind it, as before.
          SettingsScreen(
            accountStore: AccountStore(widget.keyValueStore),
            defaultsStore: _defaultsStore,
            // The project library still measures the
            // old projects' storage honestly (their
            // files stay on the phone); nothing here
            // opens them any more.
            projectLibrary: ProjectLibrary(widget.keyValueStore),
            onAccentChanged: widget.onAccentChanged,
            brandStore: _brandStore,
            mySoundsStore: _mySoundsStore,
            // The AI key section (wave 92): its store
            // over the shared strings, and the picker
            // its Test button calls.
            aiKeyStore: AiKeyStore(widget.keyValueStore),
            ai: createDefaultMomentAi(),
          ),
        ],
      ),
      // The tab bar: four big, named stops — the
      // beginner rule (few, clear, labelled).
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) =>
            setState(() => _tab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.content_cut),
            label: 'PlayCut',
          ),
          NavigationDestination(
            icon: Icon(Icons.library_music_outlined),
            label: 'Sounds',
          ),
          NavigationDestination(
            icon: Icon(Icons.badge_outlined),
            label: 'My Brand',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
