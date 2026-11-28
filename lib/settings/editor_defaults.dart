// editor_defaults.dart — the user's standing choices for NEW
// projects: which video size and which quality a fresh project
// starts with.
//
// Chosen in the Settings screen's Defaults section, saved in the
// same key-value store as the accounts, and read once at app start
// (main.dart) to build the editor's first project. Changing them
// does NOT touch the project already open — the Size and Quality
// tools do that — it only decides where the NEXT project begins.
//
// The fallbacks are the app's own long-standing defaults, identical
// to the Project constructor's: 9:16 and 1080p. A fresh install (or
// a damaged stored value) therefore behaves exactly as the app
// always has.

import '../account/key_value_store.dart';
import '../models/project.dart';

// The pair of choices, as one small value.
class EditorDefaults {
  // The canvas shape new projects start with.
  final CanvasPreset canvas;

  // The export quality new projects start with.
  final ExportQuality quality;

  const EditorDefaults({required this.canvas, required this.quality});

  // The fallback pair: the Project constructor's own defaults.
  static const EditorDefaults fallback = EditorDefaults(
    canvas: CanvasPreset.portrait916,
    quality: ExportQuality.p1080,
  );
}

// Loads and saves EditorDefaults over a KeyValueStore.
class DefaultsStore {
  // The key-value store the choices live in.
  final KeyValueStore _kv;

  DefaultsStore(this._kv);

  // One key per choice; each value is the enum's name (e.g.
  // "portrait916", "p720") — readable in a debugger and stable
  // across versions as long as enum values are never renamed.
  static const String _canvasKey = 'defaults.canvas';
  static const String _qualityKey = 'defaults.quality';

  // Reads the stored choices. A choice that was never saved — or
  // whose saved name no longer matches any enum value — falls back
  // to the app's default for that choice alone.
  Future<EditorDefaults> load() async {
    // The two raw stored names (null when never saved).
    final canvasName = await _kv.getString(_canvasKey);
    final qualityName = await _kv.getString(_qualityKey);
    return EditorDefaults(
      // Match by enum name; no match keeps the fallback.
      canvas: CanvasPreset.values.firstWhere(
        (c) => c.name == canvasName,
        orElse: () => EditorDefaults.fallback.canvas,
      ),
      quality: ExportQuality.values.firstWhere(
        (q) => q.name == qualityName,
        orElse: () => EditorDefaults.fallback.quality,
      ),
    );
  }

  // Saves both choices (the Settings screen saves on every tap, so
  // there is no separate Save button to forget).
  Future<void> save(EditorDefaults defaults) async {
    await _kv.setString(_canvasKey, defaults.canvas.name);
    await _kv.setString(_qualityKey, defaults.quality.name);
  }
}
