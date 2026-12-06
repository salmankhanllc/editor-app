// sounds_screen.dart — the SOUNDS tab (wave 85):
// the app's sound shelves without the editor around
// them. Two shelves, both older than this screen:
//
//   * My Sounds — the user's own audio files, copied
//     into the app's storage (storage/my_sounds_
//     store.dart). This shelf is where the My Brand
//     kit's default music is picked from, so it had
//     to survive the editor's removal: add a file,
//     hear it, remove it.
//   * Built-in effects — the SFX catalogue (engine/
//     sfx_catalogue.dart), hearable here. In the
//     editor these were placed on a timeline; in the
//     clipper app they stand as a listening library
//     (the styles' sound flavours will draw on this
//     shelf in later waves — no placement is promised
//     here, and none is faked).
//
// Everything arrives through seams, the app's
// standing pattern: the app passes the real stores
// and services; tests pass fakes, so no test makes a
// sound or touches the disk beyond its temp folder.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/ffmpeg_runner.dart';
import '../engine/media_probe.dart';
import '../engine/sfx_catalogue.dart';
import '../engine/sfx_preview.dart';
import '../engine/sfx_service.dart';
import '../storage/my_sounds_store.dart';

// One file picked for My Sounds: where it is and the
// name it was picked under (the SFX sheet's record,
// restated for this screen's seam).
typedef SoundFilePick = ({String path, String name});

class SoundsScreen extends StatefulWidget {
  const SoundsScreen({
    super.key,
    required this.mySoundsStore,
    this.sfxService,
    this.previewPlayerFactory,
    this.pickSoundFile,
    this.probe,
  });

  // The user's own sounds shelf.
  final MySoundsStore mySoundsStore;

  // Renders built-in effects for preview. Null = the
  // real service over the platform runner.
  final SfxService? sfxService;

  // Makes the preview player this screen owns. Null =
  // the real video_player-backed player.
  final SfxPreviewPlayer Function()? previewPlayerFactory;

  // Picks one audio file for My Sounds (null =
  // cancelled). Null = the real file picker.
  final Future<SoundFilePick?> Function()? pickSoundFile;

  // Reads a picked file's facts before it joins the
  // shelf. Null = the real platform probe.
  final MediaProbe? probe;

  @override
  State<SoundsScreen> createState() => _SoundsScreenState();
}

class _SoundsScreenState extends State<SoundsScreen> {
  // The preview player this screen owns: made once,
  // stopped and released when the screen goes.
  late final SfxPreviewPlayer _player =
      (widget.previewPlayerFactory ?? () => VideoSfxPreviewPlayer())();

  // The effect renderer: the one handed in, or the
  // real one over the platform runner.
  late final SfxService _sfxService = widget.sfxService ??
      createDefaultSfxService(runner: createDefaultRunner());

  // The probe for picked files: the one handed in, or
  // the real one.
  late final MediaProbe _probe = widget.probe ?? createDefaultProbe();

  // The My Sounds shelf as loaded (null = still
  // loading).
  List<MySoundEntry>? _mySounds;

  // The outcome line: the last add/remove/save fact,
  // in plain words ('' = nothing to say).
  String _note = '';

  // True while an add is copying its file in.
  bool _adding = false;

  // The row whose sound is playing (its key), or
  // null when quiet: the player knows the playing
  // PATH, but an effect's rendered path is only
  // learned when its row is tapped — so the screen
  // remembers which row started the current sound,
  // and clears the mark when the player goes quiet.
  String? _playingKey;

  @override
  void initState() {
    super.initState();
    // The shelf loads at the open.
    unawaited(_load());
    // A sound that ends on its own clears its row's
    // playing mark.
    _player.playingPath.addListener(_onPlayingChanged);
  }

  @override
  void dispose() {
    // Stop watching the player, then let it go.
    _player.playingPath.removeListener(_onPlayingChanged);
    // The preview stops with the screen.
    _player.dispose();
    super.dispose();
  }

  // The player's standing changed: when it has gone
  // quiet, no row wears the playing mark.
  void _onPlayingChanged() {
    if (_player.playingPath.value == null && _playingKey != null) {
      setState(() => _playingKey = null);
    }
  }

  // Loads (or reloads) the My Sounds shelf.
  Future<void> _load() async {
    final entries = await widget.mySoundsStore.load();
    if (!mounted) return;
    setState(() => _mySounds = entries);
  }

  // The Add button: pick a file, probe it (a file
  // with no sound in it is refused in plain words),
  // copy it onto the shelf.
  Future<void> _addSound() async {
    // The pick: the seam, or the real picker.
    final pick = await (widget.pickSoundFile ?? _pickSoundFile)();
    if (pick == null || !mounted) return;
    setState(() => _adding = true);
    try {
      // The file's facts: it must HAVE sound and a
      // length, or it is not a sound for the shelf.
      final info = await _probe.probe(pick.path);
      if (!info.hasAudio) {
        if (!mounted) return;
        setState(() {
          _adding = false;
          _note = 'That file has no sound in it, so it '
              'was not added.';
        });
        return;
      }
      final entries = await widget.mySoundsStore
          .add(pick.path, pick.name, info.duration);
      if (!mounted) return;
      setState(() {
        _adding = false;
        _mySounds = entries;
        _note = 'Added ${pick.name}.';
      });
    } catch (e) {
      // The real reason, named — never a silent failure.
      if (!mounted) return;
      setState(() {
        _adding = false;
        _note = 'That sound was not added: $e';
      });
    }
  }

  // The real audio picker: the platform file picker,
  // audio files, answering the pick record (or null
  // when cancelled / pathless).
  static Future<SoundFilePick?> _pickSoundFile() async {
    final files = await FilePicker.pickFiles(type: FileType.audio);
    if (files.isEmpty) return null;
    final file = files.first;
    final path = file.path;
    if (path == null) return null;
    return (path: path, name: file.name);
  }

  // A My Sounds row's remove: the entry leaves the
  // shelf and its copy is deleted (the store's own
  // contract).
  Future<void> _removeSound(MySoundEntry entry) async {
    // A preview of the leaving sound stops first.
    if (_player.playingPath.value == entry.path) {
      await _player.stop();
    }
    final entries = await widget.mySoundsStore.remove(entry.path);
    if (!mounted) return;
    setState(() {
      _mySounds = entries;
      _note = 'Removed ${entry.name}.';
    });
  }

  // A preview button's tap, from the row named
  // [key]: the playing sound stops; any other starts
  // and its row takes the playing mark.
  Future<void> _togglePreview(String key, String path) async {
    if (_playingKey == key && _player.playingPath.value == path) {
      await _player.stop();
      if (!mounted) return;
      setState(() => _playingKey = null);
    } else {
      setState(() => _playingKey = key);
      await _player.play(path);
    }
  }

  // A built-in effect's preview: render, then toggle
  // (the service caches the render, so a second
  // hearing costs nothing).
  Future<void> _previewEffect(String key, SfxEffect effect) async {
    try {
      final path = await _sfxService.ensureRendered(effect);
      await _togglePreview(key, path);
    } catch (e) {
      if (!mounted) return;
      setState(() => _note = 'That sound could not be played: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    // The shelf as loaded (an empty list stands in
    // while it loads).
    final mine = _mySounds ?? const <MySoundEntry>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Sounds')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ---- My Sounds -----------------------------
          const Text(
            'My Sounds',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          ),
          const SizedBox(height: 4),
          // What the shelf is for, in plain words.
          const Text(
            'Your own audio files, kept in the app. '
            'Your My Brand default music is picked '
            'from this shelf.',
          ),
          const SizedBox(height: 8),
          if (_mySounds == null)
            const Text('Loading…')
          else if (mine.isEmpty)
            const Text('No sounds yet — add one below.')
          else
            for (final entry in mine)
              _soundRow(
                rowKey: 'sounds-mine-${entry.path}',
                name: entry.name,
                length: entry.duration,
                onPlay: () =>
                    _togglePreview('sounds-mine-${entry.path}', entry.path),
                onRemove: () => _removeSound(entry),
              ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: const ValueKey<String>('sounds-add'),
              onPressed: _adding ? null : _addSound,
              child: Text(_adding ? 'Adding…' : 'Add a sound'),
            ),
          ),
          // The outcome line, when there is one.
          if (_note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _note,
              key: const ValueKey<String>('sounds-note'),
            ),
          ],
          const SizedBox(height: 24),
          // ---- Built-in effects ----------------------
          const Text(
            'Built-in effects',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          ),
          const SizedBox(height: 4),
          const Text(
            'Short sounds the app carries. Tap one to '
            'hear it.',
          ),
          const SizedBox(height: 8),
          for (final category in SfxCategory.values) ...[
            Text(
              category.label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            for (final effect in sfxInCategory(category))
              _soundRow(
                rowKey: 'sounds-effect-${effect.id}',
                name: effect.name,
                length: effect.duration,
                onPlay: () =>
                    _previewEffect('sounds-effect-${effect.id}', effect),
              ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  // One sound row: its name and length, a play/stop
  // button (the stop face while this row's sound is
  // the one playing), and (for the user's shelf) a
  // remove button.
  Widget _soundRow({
    required String rowKey,
    required String name,
    required Duration length,
    required VoidCallback onPlay,
    VoidCallback? onRemove,
  }) {
    // This row's sound is the one playing.
    final isPlaying = _playingKey == rowKey;
    return ListTile(
      key: ValueKey<String>(rowKey),
      contentPadding: EdgeInsets.zero,
      leading: IconButton(
        icon: Icon(isPlaying
            ? Icons.stop_circle_outlined
            : Icons.play_circle_outline),
        onPressed: onPlay,
      ),
      title: Text(name),
      subtitle: Text(_lengthText(length)),
      trailing: onRemove == null
          ? null
          : IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Remove',
              onPressed: onRemove,
            ),
    );
  }
}

// A sound's length as the rows speak it: seconds with
// one decimal ("0.7s", "1.5s") — the SFX sheet's own
// short form.
String _lengthText(Duration d) =>
    '${(d.inMilliseconds / 1000).toStringAsFixed(1)}s';
