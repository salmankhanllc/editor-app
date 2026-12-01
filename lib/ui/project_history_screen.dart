// project_history_screen.dart — one project's History: its saved
// moments, newest first, each restorable in one tap.
//
// A moment is kept three ways (storage/project_library.dart):
// when a visit to the editor changed the project (the moment is
// the project as that visit found it), when the user taps "Save
// this moment" in the Library menu, and just before a restore
// (so a restore can itself be undone from this same list). This
// screen is where those moments are read and put back.
//
// It is reached ONLY from the Library tab's project menu — which
// is why a restore here can never collide with the editor: the
// editor is a screen the shell pushes ABOVE the tabs, and this
// screen is pushed from the tab itself, so the project a moment
// belongs to is never open in an editor while its history is on
// screen.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../storage/project_library.dart';
import 'home_screen.dart' show formatDuration;

// A saved moment's date and time, the way a person says it:
// "29 Nov, 8:41 pm" — day, short month, 12-hour clock, no year
// (moments are recent by construction: the list keeps ten).
String formatHistoryDateTime(DateTime when) {
  // The short month names, by month number.
  const monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  // The hour on a 12-hour clock (0 and 12 both read as 12).
  final hour12 = when.hour % 12 == 0 ? 12 : when.hour % 12;
  // Before or after noon.
  final ampm = when.hour < 12 ? 'am' : 'pm';
  // The minutes, always two digits ("8:05 pm", never "8:5 pm").
  final minute = when.minute.toString().padLeft(2, '0');
  return '${when.day} ${monthNames[when.month - 1]}, $hour12:$minute $ampm';
}

// The History screen for one project.
class ProjectHistoryScreen extends StatefulWidget {
  const ProjectHistoryScreen({
    super.key,
    required this.library,
    required this.projectId,
    required this.projectName,
  });

  // The library the moments live in.
  final ProjectLibrary library;

  // The project whose moments these are.
  final String projectId;

  // The project's name, for the heading line.
  final String projectName;

  @override
  State<ProjectHistoryScreen> createState() => _ProjectHistoryScreenState();
}

class _ProjectHistoryScreenState extends State<ProjectHistoryScreen> {
  // The loaded moments, newest first (empty until the first load
  // lands — and honestly empty for a project with none kept).
  List<ProjectHistoryEntry> _entries = const [];

  // True until the first load lands: the screen shows a spinner
  // rather than flashing the empty state at a project that does
  // have moments.
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // Load this project's moments.
    unawaited(_load());
  }

  // Reads the moments from the library. Any failure leaves the
  // empty state — the library's readers are lenient by contract,
  // and a store hiccup must never crash this screen either.
  Future<void> _load() async {
    try {
      // This project's moments, newest first.
      final entries = await widget.library.history(widget.projectId);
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

  // One moment's Restore tap: confirm first — restoring replaces
  // the project as it stands — then put the moment back and
  // return to the Library list, handing the restored moment back
  // so the shell can say what happened in a plain line.
  Future<void> _restore(ProjectHistoryEntry entry) async {
    // The dialog's answer (null/false = not now).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore this version?'),
        content: const Text(
          'This will replace the project as it is now. '
          'The way it is now will be kept in History too.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Put the moment back (the library keeps the present first,
    // so this very restore can be undone from this same list).
    final restored =
        await widget.library.restoreHistoryEntry(widget.projectId, entry);
    if (!mounted) return;
    // A restore that refused (the project left the library
    // meanwhile) simply stays on this screen; a landed one
    // returns to the Library list with the moment in hand.
    if (restored) Navigator.of(context).pop(entry);
  }

  @override
  Widget build(BuildContext context) {
    // Muted colour for the screen's quieter lines.
    final muted = Theme.of(context)
        .colorScheme
        .onSurface
        .withValues(alpha: 0.6);
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The heading: whose moments these are, and the kept
          // limit, printed — the cap is a rule the user can read,
          // not a silent surprise.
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
                  'Your last ${ProjectLibrary.historyLimit} saved '
                  'moments are kept here. When a new one arrives, '
                  'the oldest is removed.',
                  style: TextStyle(color: muted),
                ),
              ],
            ),
          ),
          // The moments themselves — or the spinner while they
          // load, or the honest empty state.
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _entries.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'No saved moments yet. They appear here '
                            'when you leave the editor after changing '
                            'a project, or when you tap Save this '
                            'moment.',
                            textAlign: TextAlign.center,
                            style:
                                TextStyle(fontSize: 16, color: muted),
                          ),
                        ),
                      )
                    : ListView.builder(
                        itemCount: _entries.length,
                        itemBuilder: (context, index) {
                          // This row's moment.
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
                              // When this moment was kept.
                              title:
                                  Text(formatHistoryDateTime(entry.savedAt)),
                              // Why it was kept, then its facts.
                              subtitle: Text('${entry.note}\n$stats'),
                              // The one action a moment offers.
                              trailing: FilledButton.tonal(
                                onPressed: () => unawaited(_restore(entry)),
                                child: const Text('Restore'),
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
