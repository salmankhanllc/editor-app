// tool_line.dart — the user's own arrangement of the video
// editor's bottom TOOL LINE (wave 41): which tools stand in the
// line, and in what order.
//
// The editor's tool line is one fixed horizontal row of big
// icon+label buttons (home_screen.dart's _buildToolLine). Until
// this wave the row was the same for everyone: all seventeen
// tools, in the app's order, with Export pinned after them.
// Now the user can take tools out, put them back, and drag the
// ones in the line into their own order, from Settings →
// Editing defaults → Tool line (ui/tool_line_screen.dart).
//
// What is NOT customisable, deliberately:
//   * Export. It is not a tool-line item in this model at all —
//     it also lives in the editor's header, always visible, and
//     the tool line keeps it pinned after the user's tools. It
//     can never be removed or moved, so nobody can lose the way
//     out of the editor by tidying their line.
//   * The PHOTO editor's line. It is small (five tools) and
//     fixed; this file is about the video editor only.
//
// The rules that keep the line usable:
//   * At least [minToolLineTools] tools must stay in the line.
//     Removing one more is REFUSED (the model answers null and
//     the Settings page prints the reason) — a line with almost
//     nothing in it would strand a beginner.
//   * A saved layout is read leniently, the app's habit for
//     damaged values: ids this version does not know are
//     dropped, duplicates collapse to their first standing, and
//     if what survives is shorter than the minimum (or nothing
//     was ever saved) the line is the DEFAULT — every tool, in
//     the app's order, exactly as the row has always stood.
//
// The layout persists as one JSON list of tool ids under one
// key in the same key-value store as the accounts and the
// defaults (editor_defaults.dart's shape, followed).

import 'dart:convert';

import '../account/key_value_store.dart';

// One tool that can stand in the video editor's tool line: a
// stable id (what the saved layout stores) and the label the
// button wears (the same words in the line and in Settings, so
// the user recognises the tool in both places).
class EditorTool {
  // The tool's stable id. Ids are saved on the phone, so they
  // must never be renamed — only ever added to.
  final String id;

  // The tool's name, exactly as its tool-line button says it.
  final String label;

  const EditorTool(this.id, this.label);
}

// Every tool the video editor's tool line can hold, in the
// app's own order — which is also the DEFAULT layout's order,
// and the order the row has stood in since before this wave.
// Enumerated from _buildToolLine's buttons, in their order:
// Add Video, Trim, Split, Delete, Move Left, Move Right, Size,
// Filters, Effects, Speed, Transition, Text, Captions, Sticker,
// Overlay, Audio, Quality. (Export stands after these, pinned,
// and is not one of them — see the file header.)
const List<EditorTool> editorTools = [
  EditorTool('addVideo', 'Add Video'),
  EditorTool('trim', 'Trim'),
  EditorTool('split', 'Split'),
  EditorTool('delete', 'Delete'),
  EditorTool('moveLeft', 'Move Left'),
  EditorTool('moveRight', 'Move Right'),
  EditorTool('size', 'Size'),
  EditorTool('filters', 'Filters'),
  EditorTool('effects', 'Effects'),
  EditorTool('speed', 'Speed'),
  EditorTool('transition', 'Transition'),
  EditorTool('text', 'Text'),
  EditorTool('captions', 'Captions'),
  EditorTool('sticker', 'Sticker'),
  EditorTool('overlay', 'Overlay'),
  EditorTool('audio', 'Audio'),
  EditorTool('quality', 'Quality'),
];

// The fewest tools allowed in the line. Below this the line
// stops being a tool line, so removals that would cross it are
// refused (see ToolLineLayout.without).
const int minToolLineTools = 4;

// The reason a removal is refused, printed by the Settings page
// exactly as worded here (one wording, one home).
const String toolLineMinimumMessage = 'Keep at least 4 tools in the line.';

// Looks a tool up by id; null when the id names no tool this
// version knows (a newer version's tool, or damage).
EditorTool? editorToolById(String id) {
  for (final tool in editorTools) {
    if (tool.id == id) return tool;
  }
  return null;
}

// One arrangement of the tool line: an ordered list of tool
// ids, already cleaned (known ids only, no duplicates, at
// least the minimum long). Immutable — every change builds a
// new layout, so the editor and the Settings page can hold one
// without it shifting under them.
class ToolLineLayout {
  // The tool ids standing in the line, left to right.
  final List<String> toolIds;

  // Builds a layout from ids that are ALREADY clean (the
  // factories below are the public way in).
  const ToolLineLayout._(this.toolIds);

  // The default layout: every tool, in the app's order — the
  // row exactly as it stood before this wave.
  static const ToolLineLayout defaults = ToolLineLayout._([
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
  ]);

  // Cleans raw ids (from a saved layout, or any other source)
  // into a layout: unknown ids drop out, duplicates collapse
  // to their first standing, order is otherwise kept. If fewer
  // than the minimum survive, the answer is the DEFAULT layout
  // — a damaged save must never leave the user with a broken
  // line (the editor_defaults fallback habit).
  factory ToolLineLayout.sanitized(Iterable<String> rawIds) {
    // The surviving ids, in first-standing order.
    final clean = <String>[];
    for (final id in rawIds) {
      // Unknown ids and repeats do not stand.
      if (editorToolById(id) == null || clean.contains(id)) continue;
      clean.add(id);
    }
    // Too few survivors: the whole layout falls back.
    if (clean.length < minToolLineTools) return defaults;
    return ToolLineLayout._(List.unmodifiable(clean));
  }

  // The tools standing in the line, resolved and in order —
  // what the editor's row and the Settings page render.
  List<EditorTool> get tools => [
        for (final id in toolIds) editorToolById(id)!,
      ];

  // The tools NOT in the line, in the app's order — the
  // Settings page's second group, waiting to be added back.
  List<EditorTool> get missingTools => [
        for (final tool in editorTools)
          if (!toolIds.contains(tool.id)) tool,
      ];

  // True when [id] stands in the line.
  bool contains(String id) => toolIds.contains(id);

  // True when this layout is the default one (every tool, in
  // the app's order) — the Settings page's Reset has nothing
  // to do then.
  bool get isDefault =>
      toolIds.length == defaults.toolIds.length &&
      List.generate(toolIds.length, (i) => toolIds[i] == defaults.toolIds[i])
          .every((same) => same);

  // This layout with [id] REMOVED — or null when the removal
  // is refused: either the tool is not in the line, or the
  // line is already at the minimum and one more removal would
  // break the at-least-four rule. The null IS the refusal; the
  // caller prints toolLineMinimumMessage for the minimum case.
  ToolLineLayout? without(String id) {
    // Not standing here: nothing to remove.
    if (!toolIds.contains(id)) return null;
    // At the floor: one more removal is refused.
    if (toolIds.length <= minToolLineTools) return null;
    return ToolLineLayout._(
      List.unmodifiable(toolIds.where((standing) => standing != id)),
    );
  }

  // This layout with [id] ADDED at the end of the line. A tool
  // already standing stays where it is (the same layout back).
  ToolLineLayout withAdded(String id) {
    // Unknown tools and tools already in the line change nothing.
    if (editorToolById(id) == null || toolIds.contains(id)) return this;
    return ToolLineLayout._(List.unmodifiable([...toolIds, id]));
  }

  // This layout with the tool at [oldIndex] moved so it
  // lands at [newIndex] — the indices ReorderableListView's
  // onReorderItem reports, where newIndex counts places in
  // the list with the moving tool already lifted out (which
  // is simply the tool's final place). Out-of-range asks
  // change nothing.
  ToolLineLayout reordered(int oldIndex, int newIndex) {
    // Both ends must name real places in the line.
    if (oldIndex < 0 || oldIndex >= toolIds.length) return this;
    if (newIndex < 0 || newIndex >= toolIds.length) return this;
    // The working copy the move happens on.
    final ids = [...toolIds];
    // Lift the moving tool out, then set it down at its
    // final place.
    final moved = ids.removeAt(oldIndex);
    ids.insert(newIndex, moved);
    return ToolLineLayout._(List.unmodifiable(ids));
  }
}

// Loads and saves the tool-line layout over a KeyValueStore
// (DefaultsStore's shape: one key, lenient read, save on every
// change so there is no Save button to forget).
class ToolLineStore {
  // The key-value store the layout lives in.
  final KeyValueStore _kv;

  ToolLineStore(this._kv);

  // The one key the layout is saved under: a JSON list of tool
  // ids, e.g. ["trim","text","audio","size"] — readable in a
  // debugger and stable as long as ids are never renamed.
  static const String layoutKey = 'editor.toolLine';

  // Reads the saved layout. Never saved, unreadable, or too
  // damaged to stand: the DEFAULT layout (sanitized does the
  // cleaning, including the too-short fallback).
  Future<ToolLineLayout> load() async {
    // The raw saved string (null = never arranged).
    final raw = await _kv.getString(layoutKey);
    if (raw == null) return ToolLineLayout.defaults;
    try {
      // The saved value must be a JSON list; anything else
      // reads as "no layout" and the default stands.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return ToolLineLayout.defaults;
      // Keep only the string entries, then let the layout
      // clean them (unknowns out, duplicates collapsed,
      // too-short back to default).
      return ToolLineLayout.sanitized([
        for (final entry in decoded)
          if (entry is String) entry,
      ]);
    } catch (_) {
      // Unreadable JSON reads as the default, never a crash.
      return ToolLineLayout.defaults;
    }
  }

  // Saves the layout (the Settings page saves on every change,
  // so the editor's next read — including the read when the
  // user comes back from Settings — sees it at once).
  Future<void> save(ToolLineLayout layout) async {
    await _kv.setString(layoutKey, jsonEncode(layout.toolIds));
  }

  // Forgets the saved layout, so the default stands again (the
  // Settings page's Reset writes the default explicitly through
  // save() instead — this is here for completeness and tests).
  Future<void> clear() async {
    await _kv.remove(layoutKey);
  }
}
