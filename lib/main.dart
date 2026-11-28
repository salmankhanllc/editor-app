// main.dart — app entry point.
//
// "Editor" (working name — sal will choose the public name later) is a
// simple video editor for beginners: add videos, trim/split/join them on
// a timeline, pick a size, export. Dark CapCut-class theme throughout.
//
// Start-up does two pieces of real work before the first frame:
//   1. It reads the user's saved Defaults (video size + quality for
//      new projects) from the phone's storage. A fresh install has
//      nothing saved, so the fallbacks apply.
//   2. It reads the auto-saved project (see storage/project_store.dart)
//      and, when one exists, resumes it — a saved project WINS over
//      the defaults; the defaults only seed a project when there is
//      nothing to resume.
// The editor's auto-save is wired here too: every project change is
// written back to storage, fire-and-forget — a failed save must
// never break editing, so its errors are swallowed on purpose.

import 'package:material_ui/material_ui.dart';

import 'account/key_value_store.dart';
import 'settings/editor_defaults.dart';
import 'state/editor_state.dart';
import 'storage/project_store.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  // Storage must be readable before runApp, so the binding is
  // initialized by hand (the documented pattern for async main).
  WidgetsFlutterBinding.ensureInitialized();
  // The one string store behind the accounts and the defaults.
  final kv = SharedPreferencesKeyValueStore();
  // The user's saved new-project choices (fallbacks when none saved).
  final defaults = await DefaultsStore(kv).load();
  // The auto-save store for the open project.
  final projectStore = ProjectStore(kv);
  // The project to resume, when a usable one was saved (null = the
  // app starts fresh from the defaults, as it always has).
  final savedProject = await projectStore.load();
  // The editor state: resumed from the save when there is one, and
  // wired to write every change back to the auto-save. The save is
  // fire-and-forget with errors swallowed — editing never waits on
  // storage and never fails because of it.
  final state = EditorState(
    initialCanvas: defaults.canvas,
    initialQuality: defaults.quality,
    initialProject: savedProject,
    onProjectChanged: (project) {
      projectStore.save(project).catchError((_) {});
    },
  );
  runApp(EditorApp(state: state, keyValueStore: kv));
}

// The root widget: sets the dark theme and shows the one main screen.
class EditorApp extends StatelessWidget {
  const EditorApp({super.key, this.state, this.keyValueStore});

  // A ready-made editor state. The app's start-up passes one (with
  // the saved defaults applied); widget tests may pass one too. Null
  // = the home screen creates a fresh state with the built-in
  // defaults, as it always has.
  final EditorState? state;

  // The string store behind accounts + defaults. The app passes the
  // same instance the start-up read the defaults from; tests may
  // pass an in-memory fake. Null = the home screen creates the real
  // SharedPreferences-backed store itself.
  final KeyValueStore? keyValueStore;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Editor',
      // Dark professional editor theme: near-black surfaces, one bright
      // green accent for the important actions.
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2EE6A8),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0F1115),
      ),
      home: HomeScreen(state: state, keyValueStore: keyValueStore),
    );
  }
}
