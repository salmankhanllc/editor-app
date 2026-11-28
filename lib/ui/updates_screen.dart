// updates_screen.dart — the Updates screen (v1.1).
//
// One job, explained in plain words so a first-time user cannot get
// lost (LESSONS.md rule 7):
//   1. The screen shows the version currently installed.
//   2. One big "Check for updates" button asks the server.
//   3. The answer appears in plain words: up to date / a new version
//      (with its "what's new" notes and one big "Update now" button) /
//      the REAL error when something went wrong (rule 3 — never a
//      generic "failed").
//   4. "Update now" downloads the new app with a visible progress bar,
//      then opens Android's own installer.

import 'package:material_ui/material_ui.dart';

import '../updates/app_installer.dart';
import '../updates/update_manifest.dart';
import '../updates/update_service.dart';

class UpdatesScreen extends StatefulWidget {
  const UpdatesScreen({super.key});

  @override
  State<UpdatesScreen> createState() => _UpdatesScreenState();
}

class _UpdatesScreenState extends State<UpdatesScreen> {
  // Fetches manifests, downloads APKs, reads the installed version.
  final UpdateService _service = UpdateService();

  // The version of the app running right now (null until read).
  CurrentVersion? _current;

  // True while the manifest is being fetched.
  bool _checking = false;

  // The last manifest fetched, and whether it offers an update.
  UpdateManifest? _manifest;
  bool _updateFound = false;

  // True while the new APK is downloading; progress is 0..1, or null
  // when the server did not announce the file size (spinner bar).
  bool _downloading = false;
  double? _downloadProgress;
  String _downloadLabel = '';

  // Path of the already-downloaded update file. Kept so that when
  // Android asks the user to allow installs first, the retry tap goes
  // straight to the installer instead of downloading again.
  String? _downloadedPath;

  // The plain-words status line shown under the buttons: the result of
  // the last check / download / install attempt. _statusIsError paints
  // it red, otherwise green (same style as the home screen's messages).
  String _statusMessage = '';
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _loadCurrentVersion();
  }

  // Reads the installed version from the build config and shows it.
  Future<void> _loadCurrentVersion() async {
    try {
      final current = await _service.currentVersion();
      if (mounted) setState(() => _current = current);
    } catch (e) {
      // Even this is reported honestly rather than hidden.
      if (mounted) {
        setState(() {
          _statusMessage = 'Could not read the installed version: $e';
          _statusIsError = true;
        });
      }
    }
  }

  // The "Check for updates" flow: fetch the manifest, compare build
  // numbers, and state the answer in plain words.
  Future<void> _checkForUpdates() async {
    setState(() {
      _checking = true;
      _statusMessage = '';
      _statusIsError = false;
      _updateFound = false;
    });
    try {
      // Make sure the installed version is known before comparing.
      final current = _current ?? await _service.currentVersion();
      final manifest = await _service.fetchManifest();
      if (!mounted) return;
      setState(() {
        _checking = false;
        _current = current;
        _manifest = manifest;
        _updateFound = isUpdateAvailable(
          manifest: manifest,
          currentBuild: current.build,
        );
        if (_updateFound && manifest.apkUrl.isEmpty) {
          // A newer build exists but there is nothing to download —
          // say so plainly instead of offering a dead button.
          _updateFound = false;
          _statusMessage = 'A new version was found, but its download '
              'address is missing. Please try again later.';
          _statusIsError = true;
        } else if (!_updateFound) {
          _statusMessage = 'Your app is up to date';
          _statusIsError = false;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        // The real error (no connection, server answer, bad file…)
        // shown exactly as it came — never a generic "failed".
        _statusMessage = 'Could not check for updates: $e';
        _statusIsError = true;
      });
    }
  }

  // The "Update now" flow: download the APK (unless it is already
  // downloaded from a previous tap), then open the system installer.
  Future<void> _updateNow() async {
    final manifest = _manifest;
    if (manifest == null) return;
    try {
      // Step 1: get the file (skipped when a previous tap already
      // downloaded it — e.g. the user is returning from the settings
      // page after allowing installs).
      var apkPath = _downloadedPath;
      if (apkPath == null) {
        setState(() {
          _downloading = true;
          _downloadProgress = null;
          _downloadLabel = 'Downloading…';
          _statusMessage = '';
        });
        final file = await _service.downloadApk(
          manifest.apkUrl,
          onProgress: (received, total) {
            if (!mounted) return;
            setState(() {
              _downloadProgress = total > 0 ? received / total : null;
              _downloadLabel = total > 0
                  ? 'Downloading… ${(received / total * 100).round()}% '
                      '(${_mb(received)} of ${_mb(total)} MB)'
                  : 'Downloading… ${_mb(received)} MB';
            });
          },
        );
        apkPath = file.path;
        if (!mounted) return;
        setState(() {
          _downloading = false;
          _downloadedPath = apkPath;
        });
      }

      // Step 2: hand the file to Android's installer and report what
      // it answered, in plain words.
      final result = await _service.installer.installApk(apkPath);
      if (!mounted) return;
      setState(() {
        _statusMessage = result.message;
        _statusIsError = result.outcome == InstallOutcome.failed;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _statusMessage = 'Update failed: $e';
        _statusIsError = true;
      });
    }
  }

  // Formats a byte count as megabytes with one decimal, e.g. "12.4".
  String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final manifest = _manifest;
    final busy = _checking || _downloading;

    return Scaffold(
      appBar: AppBar(title: const Text('Updates')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // What this screen is for, in one plain sentence.
          const Text(
            'Updates bring new features and fixes. '
            'Tap the button below to check whether a newer version '
            'of Editor is ready for you.',
            style: TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 16),
          // The version installed on this phone right now — read from
          // the build config, never typed by hand (rule 4).
          Text(
            _current == null
                ? 'Current version: …'
                : 'Current version: ${_current!.label}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          // The one big obvious action on this screen.
          SizedBox(
            height: 56,
            child: ElevatedButton.icon(
              onPressed: busy ? null : _checkForUpdates,
              icon: _checking
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 28),
              label: Text(
                _checking ? 'Checking…' : 'Check for updates',
                style: const TextStyle(fontSize: 20),
              ),
            ),
          ),
          // The update offer: new version name, its "what's new" notes,
          // and the one big button that starts it.
          if (_updateFound && manifest != null) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'New version available: ${manifest.version}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (manifest.notes.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        manifest.notes,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton.icon(
                        onPressed: busy ? null : _updateNow,
                        icon: const Icon(Icons.system_update, size: 28),
                        label: const Text(
                          'Update now',
                          style: TextStyle(fontSize: 20),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          // Download progress: bar + a words-and-numbers label.
          if (_downloading) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(value: _downloadProgress),
            const SizedBox(height: 8),
            Text(_downloadLabel, style: const TextStyle(fontSize: 16)),
          ],
          // The plain-words outcome of the last action.
          if (_statusMessage.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _statusIsError
                    ? Colors.red.withValues(alpha: 0.15)
                    : Colors.green.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                _statusMessage,
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
