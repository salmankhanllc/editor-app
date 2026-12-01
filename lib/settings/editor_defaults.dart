// editor_defaults.dart — the user's standing choices, saved on the
// phone and read back at every start:
//
//   * canvas + quality — what NEW projects start with (Wave C).
//   * autoSave — whether the open project is written back to the
//     phone after every edit, so it can resume next launch (the
//     Settings wave: the user may turn the auto-save off).
//   * accentArgb — the SHELL theme's accent colour; the shell's
//     highlights grow from this one colour (the Settings wave:
//     Appearance). Since wave 28 the accent tints the shell
//     only — the editor's theme is fixed to the design cyan
//     (see app_theme.dart's accent-scoping note).
//
// Chosen in the Settings screen, saved in the same key-value store
// as the accounts, and read once at app start (main.dart).
// Changing canvas/quality does NOT touch the project already open —
// the Size and Quality tools do that — it only decides where the
// NEXT project begins. The accent and the auto-save switch, by
// contrast, apply to the whole app the moment they change (the
// Settings screen calls back into the app root for the accent, and
// flips the shared AutoSaveSwitch for the auto-save).
//
// The fallbacks are the app's own long-standing defaults, identical
// to the Project constructor's: 9:16, 1080p, auto-save ON, and the
// design cyan accent (the default since the wave-28 redesign; it
// was the original green before that). A fresh install (or a
// damaged stored value) therefore behaves exactly as the app
// always has.

import '../account/key_value_store.dart';
import '../models/project.dart';

// One accent colour the user can pick in Settings → Appearance:
// a plain-words name (what the screen shows) and the colour
// value (ARGB) the shell theme's highlights are built from.
class AccentOption {
  // The colour's name, the way the Settings screen says it.
  final String name;

  // The accent colour as an ARGB integer (e.g. 0xFF00D9C5).
  final int argb;

  const AccentOption(this.name, this.argb);
}

// The accent colours on offer, in the order the Appearance section
// shows them. The first one is the design cyan — the wave-28
// redesign's own accent, and the app's default; the rest are the
// long-standing alternatives. (The pre-redesign green left the
// list when cyan took its place as the default.)
const List<AccentOption> accentOptions = [
  AccentOption('Cyan', 0xFF00D9C5),
  AccentOption('Blue', 0xFF64B5F6),
  AccentOption('Purple', 0xFFBA68C8),
  AccentOption('Pink', 0xFFF48FB1),
  AccentOption('Orange', 0xFFFFB74D),
  AccentOption('Yellow', 0xFFFFD54F),
];

// The standing choices, as one small value.
class EditorDefaults {
  // The canvas shape new projects start with.
  final CanvasPreset canvas;

  // The export quality new projects start with.
  final ExportQuality quality;

  // Whether the open project auto-saves after every edit (true =
  // the app resumes where the user left off; false = nothing is
  // written, and the next launch starts fresh).
  final bool autoSave;

  // The shell accent colour, as an ARGB integer (see
  // accentOptions). Tints shell highlights only — the editor's
  // theme is fixed cyan (wave 28).
  final int accentArgb;

  const EditorDefaults({
    required this.canvas,
    required this.quality,
    this.autoSave = true,
    this.accentArgb = defaultAccentArgb,
  });

  // The app's default accent: the design cyan of the wave-28
  // redesign, and the first entry of accentOptions. (Before the
  // redesign the default was the original green, 0xFF2EE6A8; a
  // stored pick of any colour is still honoured as-is.)
  static const int defaultAccentArgb = 0xFF00D9C5;

  // The fallback set: the Project constructor's own defaults, the
  // auto-save on, and the original accent.
  static const EditorDefaults fallback = EditorDefaults(
    canvas: CanvasPreset.portrait916,
    quality: ExportQuality.p1080,
    autoSave: true,
    accentArgb: defaultAccentArgb,
  );

  // A copy of these choices with the given fields replaced — the
  // Settings screen changes one choice at a time and must never
  // reset the others by accident.
  EditorDefaults copyWith({
    CanvasPreset? canvas,
    ExportQuality? quality,
    bool? autoSave,
    int? accentArgb,
  }) {
    return EditorDefaults(
      canvas: canvas ?? this.canvas,
      quality: quality ?? this.quality,
      autoSave: autoSave ?? this.autoSave,
      accentArgb: accentArgb ?? this.accentArgb,
    );
  }
}

// The LIVE auto-save switch: one shared, mutable on/off that the
// app's save wiring checks before every write (main.dart), and that
// the Settings toggle flips. The persisted copy of the choice lives
// in EditorDefaults (DefaultsStore); this switch is its runtime
// twin, created at start-up from the saved value, so turning
// auto-save off in Settings stops the very next save — no restart
// needed — while the editor itself keeps working either way.
class AutoSaveSwitch {
  // True = project changes are written to the phone (auto-save on).
  bool enabled;

  AutoSaveSwitch(this.enabled);
}

// Loads and saves EditorDefaults over a KeyValueStore.
class DefaultsStore {
  // The key-value store the choices live in.
  final KeyValueStore _kv;

  DefaultsStore(this._kv);

  // One key per choice. Canvas/quality save as the enum's name
  // (e.g. "portrait916", "p720") — readable in a debugger and stable
  // across versions as long as enum values are never renamed. The
  // auto-save saves as "true"/"false" and the accent as its decimal
  // ARGB number, for the same readability.
  static const String _canvasKey = 'defaults.canvas';
  static const String _qualityKey = 'defaults.quality';
  static const String _autoSaveKey = 'defaults.autoSave';
  static const String _accentKey = 'defaults.accentArgb';

  // Reads the stored choices. A choice that was never saved — or
  // whose saved value no longer parses — falls back to the app's
  // default for that choice alone.
  Future<EditorDefaults> load() async {
    // The four raw stored values (null when never saved).
    final canvasName = await _kv.getString(_canvasKey);
    final qualityName = await _kv.getString(_qualityKey);
    final autoSaveName = await _kv.getString(_autoSaveKey);
    final accentName = await _kv.getString(_accentKey);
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
      // Only the exact word "false" turns the auto-save off; a
      // missing or damaged value keeps it on (the app's habit).
      autoSave: autoSaveName != 'false',
      // A stored number wins; an unparseable one keeps the green.
      accentArgb:
          int.tryParse(accentName ?? '') ?? EditorDefaults.defaultAccentArgb,
    );
  }

  // Saves all four choices (the Settings screen saves on every tap,
  // so there is no separate Save button to forget).
  Future<void> save(EditorDefaults defaults) async {
    await _kv.setString(_canvasKey, defaults.canvas.name);
    await _kv.setString(_qualityKey, defaults.quality.name);
    await _kv.setString(_autoSaveKey, defaults.autoSave ? 'true' : 'false');
    await _kv.setString(_accentKey, defaults.accentArgb.toString());
  }
}
