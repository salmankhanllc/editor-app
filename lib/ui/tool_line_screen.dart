// tool_line_screen.dart — the Tool line page (wave 41):
// Settings → Editing defaults → Tool line. The user chooses
// which tools stand in the VIDEO editor's bottom tool line and
// drags the standing ones into their own order.
//
// The page has two groups:
//   * IN YOUR LINE — the standing tools, in line order, each
//     with a tick and a drag handle. Unticking takes a tool
//     out; dragging reorders. At least four tools must stay:
//     unticking one of the last four is REFUSED and the reason
//     is printed on the page (settings/tool_line.dart's
//     toolLineMinimumMessage) — the checkbox simply stays on.
//   * NOT IN YOUR LINE — the remaining tools, in the app's
//     order. Ticking one adds it at the end of the line.
//
// Every change saves at once (the app's Settings habit — there
// is no Save button to forget), and the editor reads the layout
// when it opens and again when the user comes back from
// Settings, so a change made from the editor's own gear is in
// the line the moment the user returns to the editor.
//
// Export is not listed: it is not the user's to remove — it
// also lives in the editor's header, and the tool line keeps
// it pinned after the user's tools. The photo editor's line is
// not covered either; the page says so at its foot.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../settings/tool_line.dart';
import 'app_theme.dart';
import 'design_widgets.dart';

class ToolLineScreen extends StatefulWidget {
  // The store this page reads and saves the layout through.
  // Both of the app's Settings doors hand one in over the
  // shared string store.
  final ToolLineStore toolLineStore;

  const ToolLineScreen({super.key, required this.toolLineStore});

  @override
  State<ToolLineScreen> createState() => _ToolLineScreenState();
}

class _ToolLineScreenState extends State<ToolLineScreen> {
  // The layout as loaded from (and saved to) the store. Starts
  // at the default so the page can paint before the read lands
  // (the Settings screen's own habit for its defaults).
  ToolLineLayout _layout = ToolLineLayout.defaults;

  // The refusal line: why the last change was refused, shown
  // in red under the groups ('' = nothing to show). Only the
  // at-least-four rule refuses on this page.
  String _refusal = '';

  @override
  void initState() {
    super.initState();
    // Read the saved layout; the groups repaint when it lands.
    unawaited(_load());
  }

  // Loads the saved layout into the page. A failed read
  // leaves the default standing (the editor's own load habit:
  // the arrangement is a convenience, never a blocker).
  Future<void> _load() async {
    try {
      // The stored layout (the default when none was saved).
      final layout = await widget.toolLineStore.load();
      // The page may be gone by the time the answer lands.
      if (!mounted) return;
      setState(() => _layout = layout);
    } catch (_) {
      // The default layout is already on the page; a store
      // that will not read changes nothing.
    }
  }

  // Applies a new layout: paints it, clears any refusal, and
  // saves it at once (no Save button — the Settings habit).
  void _apply(ToolLineLayout layout) {
    setState(() {
      _layout = layout;
      _refusal = '';
    });
    unawaited(widget.toolLineStore.save(layout));
  }

  // Unticking a standing tool: takes it out of the line —
  // unless the line is already at the minimum, where the
  // removal is refused and the reason is printed instead (the
  // tick stays on; nothing is saved).
  void _removeTool(EditorTool tool) {
    // The layout without the tool, or null when refused.
    final next = _layout.without(tool.id);
    if (next == null) {
      // The refusal, printed exactly as the model words it.
      setState(() => _refusal = toolLineMinimumMessage);
      return;
    }
    _apply(next);
  }

  // Ticking a waiting tool: adds it at the end of the line.
  void _addTool(EditorTool tool) {
    _apply(_layout.withAdded(tool.id));
  }

  // A drag in the standing group: the new order, saved at once.
  void _reorder(int oldIndex, int newIndex) {
    _apply(_layout.reordered(oldIndex, newIndex));
  }

  // Reset: the usual line — every tool, in the app's order.
  void _reset() {
    _apply(ToolLineLayout.defaults);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tool line')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.page),
        children: [
          // What this page does, in one plain line.
          const Text(
            'Choose which tools stand in the video editor\'s '
            'bottom line, and drag them into your order. '
            'Changes apply when you go back to the editor.',
            style: TextStyle(fontSize: 14),
          ),
          const SizedBox(height: 24),
          // ---- In your line ----
          const SectionLabel('In your line', bottomPadding: 10),
          PanelCard(
            padding: EdgeInsets.zero,
            child: ReorderableListView.builder(
              // The page scrolls; this list only lays its rows
              // out (the timeline's reorder habit).
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              // No built-in drag handles: each row carries its
              // own (below), so the tick stays the row's left
              // edge and the handle its right.
              buildDefaultDragHandles: false,
              itemCount: _layout.tools.length,
              onReorderItem: _reorder,
              itemBuilder: (context, index) {
                // The tool standing at this place in the line.
                final tool = _layout.tools[index];
                return _standingRow(tool, index);
              },
            ),
          ),
          // ---- Not in your line ----
          if (_layout.missingTools.isNotEmpty) ...[
            const SizedBox(height: 24),
            const SectionLabel('Not in your line', bottomPadding: 10),
            PanelCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final tool in _layout.missingTools) _waitingRow(tool),
                ],
              ),
            ),
          ],
          // The refusal line, when the last change was refused
          // (the Settings habit: the real reason, in red).
          if (_refusal.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              _refusal,
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 24),
          // Reset: back to the usual line. Sleeps when the line
          // already IS the usual one.
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton(
              // A key so tests can address the button directly.
              key: const ValueKey<String>('tool-line-reset'),
              onPressed: _layout.isDefault ? null : _reset,
              child: const Text(
                'Reset to the usual line',
                style: TextStyle(fontSize: 14),
              ),
            ),
          ),
          const SizedBox(height: 16),
          // The honest scope note: Export never leaves the
          // line, and the photo editor is not covered here.
          Text(
            'Export always stays in the line — it is also in '
            'the editor\'s top bar. The photo editor\'s tools '
            'stay as they are.',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  // One standing tool's row: a tick (on — tapping takes the
  // tool out), the tool's name, and a drag handle at the right
  // edge. The row's key carries the tool's id so tests (and
  // the reorder machinery) address it stably.
  Widget _standingRow(EditorTool tool, int index) {
    return CheckboxListTile(
      // Stable per-tool key ('tool-line-row-<id>').
      key: ValueKey<String>('tool-line-row-${tool.id}'),
      // The tick is the row's left edge (CheckboxListTile's
      // leading control placement).
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(tool.label, style: const TextStyle(fontSize: 16)),
      value: true,
      // Unticking asks for the removal (which the minimum rule
      // may refuse — see _removeTool).
      onChanged: (_) => _removeTool(tool),
      // The drag handle: dragging from here starts the row's
      // reorder at once (the explicit-handle habit — no
      // long-press needed).
      secondary: ReorderableDragStartListener(
        index: index,
        child: Icon(
          Icons.drag_handle,
          // A key so tests can grab this row's handle.
          key: ValueKey<String>('tool-line-drag-${tool.id}'),
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  // One waiting tool's row: an empty tick (tapping adds the
  // tool at the end of the line) and the tool's name.
  Widget _waitingRow(EditorTool tool) {
    return CheckboxListTile(
      // Stable per-tool key, the standing rows' twin.
      key: ValueKey<String>('tool-line-waiting-${tool.id}'),
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(tool.label, style: const TextStyle(fontSize: 16)),
      value: false,
      // Ticking asks for the addition.
      onChanged: (_) => _addTool(tool),
    );
  }
}
