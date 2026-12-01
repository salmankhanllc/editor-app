// project_takes_screen.dart — one project's Takes: its named
// snapshots, newest first, each one a version the user can go
// back to (wave 48).
//
// A take is a snapshot of the WHOLE project, saved by hand from
// the editor under an automatic name ("Take 1", "Take 2", ...)
// and kept in the project's own takes list in the library
// (storage/project_library.dart — the history machinery's entry
// shape, its own list and cap, so a take is only ever removed
// by the takes rule). Going back to a take first keeps the
// project as it stands as a take of its own ("Before going
// back — <time>"), so the jump itself is never a loss.
//
// This screen is pushed from the EDITOR (its header's Takes
// button) — the one place the live project stands — so it is
// handed the live project twice over: a reader for "the project
// as it stands now" (what Save a take keeps, and what a restore
// keeps first) and a callback that lands a restored project in
// the editor's state. The library side of a restore
// (ProjectLibrary.restoreTake) writes the stored payload; the
// callback (EditorState.replaceProject) swaps the live one.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/project.dart';
import '../storage/project_library.dart';
import 'home_screen.dart' show formatDuration;
import 'project_history_screen.dart' show formatHistoryDateTime;

// The Takes screen for one project being edited.
class ProjectTakesScreen extends StatefulWidget {
  const ProjectTakesScreen({
    super.key,
    required this.library,
    required this.projectId,
    required this.projectName,
    required this.currentProject,
    required this.onRestoreProject,
  });

  // The library the takes live in.
  final ProjectLibrary library;

  // The project whose takes these are (its library id).
  final String projectId;

  // The project's name, for the heading line.
  final String projectName;

  // The project as it stands in the editor RIGHT NOW, read at
  // the moment a take is saved or a restore is confirmed — the
  // editor's live value, whose last edits may still be on their
  // way through the auto-save, so the store alone cannot speak
  // for it.
  final Project Function() currentProject;

  // Lands a restored project in the editor: called with the
  // take's decoded project once the library has put the take
  // back, just before this screen pops.
  final void Function(Project restored) onRestoreProject;

  @override
  State<ProjectTakesScreen> createState() => _ProjectTakesScreenState();
}

class _ProjectTakesScreenState extends State<ProjectTakesScreen> {
  // The loaded takes, newest first (empty until the first load
  // lands — and honestly empty for a project with none kept).
  List<ProjectHistoryEntry> _entries = const [];

  // True until the first load lands: the screen shows a spinner
  // rather than flashing the empty state at a project that does
  // have takes.
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // Load this project's takes.
    unawaited(_load());
  }

  // Reads the takes from the library. Any failure leaves the
  // empty state — the library's readers are lenient by contract,
  // and a store hiccup must never crash this screen either.
  Future<void> _load() async {
    try {
      // This project's takes, newest first.
      final entries = await widget.library.takes(widget.projectId);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  // The Save a take tap: keep the project exactly as it stands
  // in the editor under the next automatic name, then reload so
  // the new take stands at the top of the list, and say its
  // name back in a short line.
  Future<void> _saveTake() async {
    // The library names it ("Take 1", "Take 2", ...).
    final name = await widget.library.saveTake(
      widget.projectId,
      projectJson: widget.currentProject().toJson(),
    );
    if (!mounted) return;
    // The confirmation line: which take was just kept.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$name saved.')),
    );
    // The list reloads with the new take at its head.
    await _load();
  }

  // One take's Go back tap: confirm first — going back replaces
  // the project as it stands — then put the take back (the
  // library keeps the present as a take first, from the live
  // project this screen was handed), land it in the editor, and
  // return to the editor.
  Future<void> _restore(ProjectHistoryEntry entry) async {
    // The dialog's answer (null/false = not now).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Go back to this take?'),
        content: Text(
          'Your project will become ${entry.note}, as it was '
          'when you saved it. The way your project is now will '
          'be saved as a take too, so you can come back to it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Go back'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Put the take back: the library keeps the live present as
    // a "Before going back" take, then writes the take's
    // payload as the project's own.
    final restored = await widget.library.restoreTake(
      widget.projectId,
      entry,
      currentJson: widget.currentProject().toJson(),
    );
    if (!mounted) return;
    // A restore that refused (the project left the library
    // meanwhile) simply stays on this screen; a landed one
    // swaps the editor's live project and returns to it.
    if (restored) {
      widget.onRestoreProject(entry.project);
      Navigator.of(context).pop();
    }
  }

  // One take's Delete tap: confirm first — a deleted take is
  // gone for good — then remove it and reload the list. The
  // project itself never changes here.
  Future<void> _delete(ProjectHistoryEntry entry) async {
    // The dialog's answer (null/false = not now).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this take?'),
        content: const Text(
          'This take will be gone for good. '
          'Your project stays exactly as it is.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Remove the take, then show the list without it.
    await widget.library.deleteTake(widget.projectId, entry);
    if (!mounted) return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    // Muted colour for the screen's quieter lines.
    final muted = Theme.of(context)
        .colorScheme
        .onSurface
        .withValues(alpha: 0.6);
    return Scaffold(
      appBar: AppBar(title: const Text('Takes')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The heading: whose takes these are, what a take is,
          // and the kept limit, printed — the cap is a rule the
          // user can read, not a silent surprise.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.projectName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'A take keeps your whole project exactly as it '
                  'is, so you can go back to it later. Up to '
                  '${ProjectLibrary.takesLimit} takes are kept — '
                  'when a new one arrives past that, the oldest '
                  'take is removed.',
                  style: TextStyle(color: muted),
                ),
                const SizedBox(height: 12),
                // The one way in: keep this version, by hand.
                FilledButton.icon(
                  // A key so tests can tap the very button.
                  key: const ValueKey<String>('takes-save'),
                  onPressed: () => unawaited(_saveTake()),
                  icon: const Icon(Icons.bookmark_add),
                  label: const Text('Save a take'),
                ),
              ],
            ),
          ),
          // The takes themselves — or the spinner while they
          // load, or the honest empty state.
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _entries.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'No takes yet. Tap Save a take to keep '
                            'this version of your project — you '
                            'can come back to it any time.',
                            textAlign: TextAlign.center,
                            style:
                                TextStyle(fontSize: 16, color: muted),
                          ),
                        ),
                      )
                    : ListView.builder(
                        itemCount: _entries.length,
                        itemBuilder: (context, index) {
                          // This row's take.
                          final entry = _entries[index];
                          // Its facts, from the decoded payload:
                          // how many clips, and their total length.
                          final clipCount = entry.project.clips.length;
                          final stats = '$clipCount '
                              '${clipCount == 1 ? 'clip' : 'clips'} · '
                              '${formatDuration(entry.project.totalDuration)} '
                              'total';
                          return Card(
                            margin:
                                const EdgeInsets.fromLTRB(16, 6, 16, 6),
                            child: ListTile(
                              // The take's name is its headline:
                              // the version it keeps.
                              title: Text(entry.note),
                              // When it was kept, then its facts.
                              subtitle: Text(
                                '${formatHistoryDateTime(entry.savedAt)}'
                                '\n$stats',
                              ),
                              // The take's two actions: go back
                              // to it, or delete it.
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FilledButton.tonal(
                                    onPressed: () =>
                                        unawaited(_restore(entry)),
                                    child: const Text('Go back'),
                                  ),
                                  IconButton(
                                    icon:
                                        const Icon(Icons.delete_outline),
                                    tooltip: 'Delete this take',
                                    onPressed: () =>
                                        unawaited(_delete(entry)),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
