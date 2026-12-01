// tool_line_test.dart — the tool-line arrangement model and
// its store (wave 41): the default layout is the row as it has
// always stood, a saved layout is cleaned on load (unknown ids
// out, duplicates collapsed, too-short back to default), the
// at-least-four rule refuses removals at the model level, and
// the store round-trips through the one key.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:editor/settings/tool_line.dart';

import 'fakes.dart';

void main() {
  group('the tool catalogue', () {
    test('lists the seventeen tools in the app\'s order', () {
      // The order the tool line has always stood in, enumerated
      // from the editor's own buttons. Export is NOT one of
      // them: it is pinned after the user's tools and also
      // lives in the header.
      expect(
        [for (final tool in editorTools) tool.id],
        [
          'addVideo',
          'trim',
          'split',
          'delete',
          'moveLeft',
          'moveRight',
          'size',
          'filters',
          'effects',
          'speed',
          'transition',
          'text',
          'captions',
          'sticker',
          'overlay',
          'audio',
          'quality',
        ],
      );
      // Labels are the buttons' own words.
      expect(editorToolById('addVideo')?.label, 'Add Video');
      expect(editorToolById('moveLeft')?.label, 'Move Left');
      // Export has no tool id at all.
      expect(editorToolById('export'), isNull);
      expect(editorToolById('nonsense'), isNull);
    });
  });

  group('ToolLineLayout', () {
    test('the default layout is every tool, in the app\'s order', () {
      expect(
        ToolLineLayout.defaults.toolIds,
        [for (final tool in editorTools) tool.id],
      );
      expect(ToolLineLayout.defaults.isDefault, isTrue);
      expect(ToolLineLayout.defaults.missingTools, isEmpty);
      // Resolved tools carry the buttons' labels, in order.
      expect(
        [for (final tool in ToolLineLayout.defaults.tools) tool.label],
        [for (final tool in editorTools) tool.label],
      );
    });

    test('sanitized drops unknown ids and collapses duplicates', () {
      // A hand-damaged (or newer-version) save: an unknown id,
      // a repeat, and four sound tools.
      final layout = ToolLineLayout.sanitized(
        ['trim', 'fromTheFuture', 'size', 'trim', 'text', 'audio'],
      );
      // The unknown is gone, the repeat stands once (at its
      // first standing), the order is otherwise kept.
      expect(layout.toolIds, ['trim', 'size', 'text', 'audio']);
      expect(layout.isDefault, isFalse);
    });

    test('sanitized falls back to default when too few survive', () {
      // Only two known ids: not a usable line, so the default
      // stands instead (the damaged-value habit).
      expect(
        ToolLineLayout.sanitized(['trim', 'bogus', 'size']).toolIds,
        ToolLineLayout.defaults.toolIds,
      );
      // Nothing at all: the default.
      expect(
        ToolLineLayout.sanitized(const []).toolIds,
        ToolLineLayout.defaults.toolIds,
      );
    });

    test('without removes a tool while the line is above the minimum', () {
      final layout = ToolLineLayout.defaults.without('effects');
      expect(layout, isNotNull);
      expect(layout!.contains('effects'), isFalse);
      expect(layout.toolIds.length, editorTools.length - 1);
      // The removed tool waits in the missing group.
      expect(
        [for (final tool in layout.missingTools) tool.id],
        ['effects'],
      );
    });

    test('without refuses at the minimum — the at-least-four rule', () {
      // A four-tool line: every removal is refused (null), and
      // the layout itself is untouched.
      final four = ToolLineLayout.sanitized(['trim', 'size', 'text', 'audio']);
      expect(four.toolIds.length, minToolLineTools);
      expect(four.without('trim'), isNull);
      expect(four.without('audio'), isNull);
      expect(four.toolIds, ['trim', 'size', 'text', 'audio']);
      // Removing a tool that is not standing is also a refusal.
      expect(four.without('filters'), isNull);
      // The printed reason names the same minimum.
      expect(toolLineMinimumMessage, 'Keep at least 4 tools in the line.');
      expect(minToolLineTools, 4);
    });

    test('withAdded appends at the end and ignores repeats and unknowns', () {
      final layout = ToolLineLayout.sanitized(['trim', 'size', 'text', 'audio']);
      // A waiting tool joins at the end of the line.
      final added = layout.withAdded('filters');
      expect(added.toolIds, ['trim', 'size', 'text', 'audio', 'filters']);
      // Already standing: the same layout back, no duplicate.
      expect(added.withAdded('filters').toolIds, added.toolIds);
      // Unknown: unchanged.
      expect(layout.withAdded('fromTheFuture').toolIds, layout.toolIds);
    });

    test('reordered moves a tool, onReorderItem style', () {
      final layout =
          ToolLineLayout.sanitized(['trim', 'size', 'text', 'audio', 'filters']);
      // Dragging the first tool down two places: the framework
      // reports its final place (2), and it lands there.
      expect(
        layout.reordered(0, 2).toolIds,
        ['size', 'text', 'trim', 'audio', 'filters'],
      );
      // Dragging the last tool to the very front.
      expect(
        layout.reordered(4, 0).toolIds,
        ['filters', 'trim', 'size', 'text', 'audio'],
      );
      // Dragging the first tool to the very end.
      expect(
        layout.reordered(0, 4).toolIds,
        ['size', 'text', 'audio', 'filters', 'trim'],
      );
      // Out-of-range asks change nothing.
      expect(layout.reordered(-1, 2).toolIds, layout.toolIds);
      expect(layout.reordered(0, 99).toolIds, layout.toolIds);
    });
  });

  group('ToolLineStore', () {
    test('nothing saved reads as the default layout', () async {
      final store = ToolLineStore(MemoryKeyValueStore());
      final layout = await store.load();
      expect(layout.toolIds, ToolLineLayout.defaults.toolIds);
    });

    test('a saved layout round-trips under the one key', () async {
      final kv = MemoryKeyValueStore();
      final store = ToolLineStore(kv);
      final layout =
          ToolLineLayout.sanitized(['audio', 'trim', 'text', 'size', 'filters']);
      await store.save(layout);
      // One key, a JSON list of ids — nothing else is written.
      expect(kv.data.keys, [ToolLineStore.layoutKey]);
      expect(
        jsonDecode(kv.data[ToolLineStore.layoutKey]!),
        ['audio', 'trim', 'text', 'size', 'filters'],
      );
      // And it reads back exactly.
      expect((await store.load()).toolIds, layout.toolIds);
    });

    test('a damaged save reads as the default layout', () async {
      final kv = MemoryKeyValueStore();
      final store = ToolLineStore(kv);
      // Not JSON at all.
      kv.data[ToolLineStore.layoutKey] = 'not json';
      expect((await store.load()).toolIds, ToolLineLayout.defaults.toolIds);
      // JSON, but not a list.
      kv.data[ToolLineStore.layoutKey] = '{"trim":true}';
      expect((await store.load()).toolIds, ToolLineLayout.defaults.toolIds);
      // A list with unknowns, repeats and too few survivors.
      kv.data[ToolLineStore.layoutKey] = '["trim","trim","future"]';
      expect((await store.load()).toolIds, ToolLineLayout.defaults.toolIds);
      // A sound list with an unknown mixed in: the unknown
      // drops, the rest stands in its saved order.
      kv.data[ToolLineStore.layoutKey] =
          '["audio","future","trim","text","size"]';
      expect(
        (await store.load()).toolIds,
        ['audio', 'trim', 'text', 'size'],
      );
    });

    test('clear forgets the layout, so the default stands again', () async {
      final kv = MemoryKeyValueStore();
      final store = ToolLineStore(kv);
      await store.save(
        ToolLineLayout.sanitized(['audio', 'trim', 'text', 'size']),
      );
      await store.clear();
      expect(kv.data.containsKey(ToolLineStore.layoutKey), isFalse);
      expect((await store.load()).toolIds, ToolLineLayout.defaults.toolIds);
    });
  });
}
