// whats_new_screen.dart — "What's New" (Settings → Help &
// support): what the newest version of the app changed, in the
// release notes' own words.
//
// The notes come from the SAME update manifest the Updates screen
// uses (updates/update_manifest.dart): the loader is handed in, so
// the screen itself never decides where notes live. When the
// manifest cannot be read (no connection, a broken file) or carries
// no notes, the screen falls back to the installed version plus a
// plain line — it never shows an error at the user for what is, at
// heart, a "nice to know" page.

import 'package:material_ui/material_ui.dart';

import '../updates/update_manifest.dart';

// Loads the newest release's manifest, or null when it cannot be
// read. The Settings screen's default loader asks the update
// service; tests hand in a fake.
typedef ManifestLoader = Future<UpdateManifest?> Function();

class WhatsNewScreen extends StatefulWidget {
  // The installed version's label, e.g. "2.0.1 (build 4)" — shown
  // at the top, and the fallback's anchor when notes are missing.
  final String versionLabel;

  // Where the newest release's notes come from.
  final ManifestLoader loadManifest;

  const WhatsNewScreen({
    super.key,
    required this.versionLabel,
    required this.loadManifest,
  });

  @override
  State<WhatsNewScreen> createState() => _WhatsNewScreenState();
}

class _WhatsNewScreenState extends State<WhatsNewScreen> {
  // The loaded manifest (null = still loading, or unreadable —
  // _loading tells the two apart).
  UpdateManifest? _manifest;

  // True until the loader's answer lands.
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // Asks the loader for the manifest; any failure reads as "no
  // notes available", which the build turns into the fallback text.
  Future<void> _load() async {
    // A loader that throws is treated exactly like one that
    // answers null — the fallback covers both.
    UpdateManifest? manifest;
    try {
      manifest = await widget.loadManifest();
    } catch (_) {
      manifest = null;
    }
    if (!mounted) return;
    setState(() {
      _manifest = manifest;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The manifest's notes, when it carried any.
    final notes = _manifest?.notes.trim() ?? '';
    // The version the notes belong to (the manifest's own label).
    final notesVersion = _manifest?.version ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text("What's New")),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // The version the user is running, always shown first.
          Text(
            'You are using version ${widget.versionLabel}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          // Still reading the manifest: one quiet line.
          if (_loading)
            const Text(
              'Loading the latest notes…',
              style: TextStyle(fontSize: 16),
            )
          // Notes exist: their heading names the version they
          // describe, then the notes in the release's own words.
          else if (notes.isNotEmpty) ...[
            Text(
              notesVersion.isEmpty
                  ? 'What changed'
                  : 'What\u2019s new in version $notesVersion',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(notes, style: const TextStyle(fontSize: 16)),
          ]
          // No notes to show: say so plainly, and point at where
          // news will appear — never a blank or broken page.
          else
            const Text(
              'There are no notes to show right now. When a new '
              'version is ready, you will find it — and what it '
              'changed — under Settings, About, Updates.',
              style: TextStyle(fontSize: 16),
            ),
        ],
      ),
    );
  }
}
