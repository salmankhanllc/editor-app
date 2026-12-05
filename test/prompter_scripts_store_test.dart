// prompter_scripts_store_test.dart — the Teleprompter
// script shelf (wave 72) over the in-memory key-value
// store: newest-touched order, the never-evict cap,
// edits and touches moving a script to the front, the
// settings' round trip, and lenient reads of damaged
// saves.

import 'dart:convert';

import 'package:editor/models/prompter_script.dart';
import 'package:editor/storage/prompter_scripts_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A script with the parts a case cares about named.
PrompterScript script(String id, {String text = 'Some words'}) {
  return PrompterScript(id: id, name: 'Script $id', text: text, updatedAtMs: 1);
}

void main() {
  // A fresh store over a fresh memory shelf, per test.
  late MemoryKeyValueStore kv;
  late PrompterScriptsStore store;

  setUp(() {
    kv = MemoryKeyValueStore();
    store = PrompterScriptsStore(kv);
  });

  group('the shelf', () {
    test('an untouched shelf loads empty', () async {
      expect(await store.load(), isEmpty);
    });

    test('added scripts stand newest first and persist', () async {
      await store.addScript(script('a'));
      final shelf = await store.addScript(script('b'));
      expect(shelf.map((s) => s.id), ['b', 'a']);
      // A second store over the same shelf reads the
      // same order (the save, not the instance, holds it).
      expect(
        (await PrompterScriptsStore(kv).load()).map((s) => s.id),
        ['b', 'a'],
      );
    });

    test('the cap refuses a new script without evicting', () async {
      // Fill the shelf to its cap.
      for (var i = 0; i < PrompterScriptsStore.maxScripts; i++) {
        await store.addScript(script('s$i'));
      }
      // One more: the shelf comes back exactly as it
      // stood — nothing added, nothing evicted.
      final shelf = await store.addScript(script('overflow'));
      expect(shelf.length, PrompterScriptsStore.maxScripts);
      expect(shelf.any((s) => s.id == 'overflow'), isFalse);
      expect(shelf.any((s) => s.id == 's0'), isTrue);
    });

    test('an update replaces the words and moves to the front', () async {
      await store.addScript(script('a'));
      await store.addScript(script('b'));
      final edited = script('a', text: 'Edited words');
      final shelf = await store.updateScript(edited);
      expect(shelf.map((s) => s.id), ['a', 'b']);
      expect(shelf.first.text, 'Edited words');
    });

    test('updating a script that is not there changes nothing', () async {
      await store.addScript(script('a'));
      final shelf = await store.updateScript(script('ghost'));
      expect(shelf.map((s) => s.id), ['a']);
    });

    test('a touch stands the script first with its fresh stamp', () async {
      await store.addScript(script('a'));
      await store.addScript(script('b'));
      final shelf = await store.touchScript('a', 999);
      expect(shelf.map((s) => s.id), ['a', 'b']);
      expect(shelf.first.updatedAtMs, 999);
      expect(shelf.first.text, 'Some words');
    });

    test('removing drops the script; a missing id changes nothing',
        () async {
      await store.addScript(script('a'));
      await store.addScript(script('b'));
      expect(
        (await store.removeScript('a')).map((s) => s.id),
        ['b'],
      );
      expect(
        (await store.removeScript('ghost')).map((s) => s.id),
        ['b'],
      );
    });

    test('damaged entries drop out; a damaged save reads empty', () async {
      // One sound entry among damage.
      await kv.setString(
        PrompterScriptsStore.scriptsKey,
        jsonEncode([
          script('good').toJson(),
          {'id': 'broken'},
          'not a map',
        ]),
      );
      expect((await store.load()).map((s) => s.id), ['good']);
      // A save that is not JSON at all.
      await kv.setString(PrompterScriptsStore.scriptsKey, '{oops');
      expect(await store.load(), isEmpty);
    });

    test('mintId is unique against the standing shelf', () {
      final existing = [script('script-100'), script('script-100-2')];
      expect(PrompterScriptsStore.mintId(100, existing), 'script-100-3');
      expect(PrompterScriptsStore.mintId(200, existing), 'script-200');
    });
  });

  group('the reading settings', () {
    test('unset settings read as the defaults', () async {
      expect(await store.loadSettings(), const PrompterSettings());
    });

    test('saved settings read back exactly, across instances', () async {
      const settings = PrompterSettings(
        speedFactor: 1.75,
        fontSize: 34,
        lastScriptId: 'script-3',
      );
      await store.saveSettings(settings);
      expect(await PrompterScriptsStore(kv).loadSettings(), settings);
    });

    test('a damaged settings save reads as the defaults', () async {
      await kv.setString(PrompterScriptsStore.settingsKey, '###');
      expect(await store.loadSettings(), const PrompterSettings());
    });
  });
}
