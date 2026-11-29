// editor_defaults_test.dart — unit tests for the new-project
// defaults store (Wave C) and for the editor state starting from
// stored defaults, all against the in-memory fake.

import 'package:editor/models/project.dart';
import 'package:editor/settings/editor_defaults.dart';
import 'package:editor/state/editor_state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // A fresh fake per test: no state leaks between tests.
  late MemoryKeyValueStore kv;

  setUp(() {
    kv = MemoryKeyValueStore();
  });

  test('saved defaults load back identically from a fresh store',
      () async {
    // Save a non-default pair through one store instance.
    await DefaultsStore(kv).save(const EditorDefaults(
      canvas: CanvasPreset.landscape169,
      quality: ExportQuality.p720,
    ));

    // A brand-new store over the same storage (the next app start)
    // reads exactly the same pair back.
    final loaded = await DefaultsStore(kv).load();
    expect(loaded.canvas, CanvasPreset.landscape169);
    expect(loaded.quality, ExportQuality.p720);
  });

  test('nothing saved loads the fallbacks: 9:16 and 1080p', () async {
    // A fresh install has no stored choices at all.
    final loaded = await DefaultsStore(kv).load();
    expect(loaded.canvas, EditorDefaults.fallback.canvas);
    expect(loaded.quality, EditorDefaults.fallback.quality);
    // The fallbacks are the app's long-standing starting pair.
    expect(loaded.canvas, CanvasPreset.portrait916);
    expect(loaded.quality, ExportQuality.p1080);
  });

  test(
      'auto-save and accent choices round-trip; defaults are on '
      'and green', () async {
    // Nothing saved: the auto-save is ON and the accent is the
    // app's original green.
    final fresh = await DefaultsStore(kv).load();
    expect(fresh.autoSave, isTrue);
    expect(fresh.accentArgb, EditorDefaults.defaultAccentArgb);

    // Save a set with both flipped, through one store instance.
    await DefaultsStore(kv).save(const EditorDefaults(
      canvas: CanvasPreset.portrait916,
      quality: ExportQuality.p1080,
      autoSave: false,
      accentArgb: 0xFF64B5F6,
    ));

    // A fresh store over the same storage reads them back exactly,
    // and the canvas/quality in the same save are untouched.
    final loaded = await DefaultsStore(kv).load();
    expect(loaded.autoSave, isFalse);
    expect(loaded.accentArgb, 0xFF64B5F6);
    expect(loaded.canvas, CanvasPreset.portrait916);
    expect(loaded.quality, ExportQuality.p1080);

    // copyWith changes one choice and provably keeps the others.
    final flipped = loaded.copyWith(autoSave: true);
    expect(flipped.autoSave, isTrue);
    expect(flipped.accentArgb, 0xFF64B5F6);
    expect(flipped.canvas, CanvasPreset.portrait916);
  });

  test('a damaged stored value falls back for that choice alone',
      () async {
    // Storage holding a name no enum value has (e.g. written by a
    // newer version), plus one good value.
    kv.data['defaults.canvas'] = 'no-such-canvas';
    kv.data['defaults.quality'] = 'p720';

    // The damaged choice falls back; the good one survives.
    final loaded = await DefaultsStore(kv).load();
    expect(loaded.canvas, CanvasPreset.portrait916);
    expect(loaded.quality, ExportQuality.p720);
  });

  test('the editor state starts its project from the given defaults',
      () async {
    // Save + reload the pair, the way main.dart does at start-up.
    await DefaultsStore(kv).save(const EditorDefaults(
      canvas: CanvasPreset.square11,
      quality: ExportQuality.p720,
    ));
    final loaded = await DefaultsStore(kv).load();

    // The state built from them opens with exactly those choices.
    final state = EditorState(
      initialCanvas: loaded.canvas,
      initialQuality: loaded.quality,
    );
    expect(state.project.canvas, CanvasPreset.square11);
    expect(state.project.quality, ExportQuality.p720);
    // And starting from defaults is not an undoable edit.
    expect(state.canUndo, isFalse);
  });

  test('a bare editor state keeps the built-in starting pair', () {
    // No arguments: the Project constructor's own defaults, as
    // every version before defaults existed behaved.
    final state = EditorState();
    expect(state.project.canvas, CanvasPreset.portrait916);
    expect(state.project.quality, ExportQuality.p1080);
  });
}
