// home_screen.dart — the app's one screen (v1.0).
//
// Layout, top to bottom, designed so a first-time user cannot get lost
// (the StoryCut lesson — see LESSONS.md rule 7):
//   1. Preview area        — plays the selected clip.
//   2. "Add Video" button  — the one obvious starting point.
//   3. Timeline strip      — every clip, in order, tap to select.
//   4. Clip controls       — Split / Delete / Move / Trim for the
//                            selected clip.
//   5. Size + Quality      — output frame shape and 720p / 1080p.
//   6. "Export Video"      — one big button; progress appears under
//                            it, then the finished video is saved into
//                            the phone's Gallery (Movies/Editor album)
//                            and a big "Share video" button appears.
//                            The raw internal file path is NEVER shown
//                            (the v1.0.0 lesson: sal exported fine and
//                            then could not find the video anywhere).
//   7. "Updates" button    — opens the Updates screen, where new app
//                            versions are checked for and installed.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:video_player/video_player.dart';

import '../engine/ffmpeg_command_builder.dart';
import '../engine/ffmpeg_runner.dart';
import '../engine/media_probe.dart';
import '../models/clip.dart';
import '../models/project.dart';
import '../state/editor_state.dart';
import '../storage/media_saver.dart';
import 'updates_screen.dart';

// Formats a Duration for labels, e.g. 65.2 seconds -> "1:05.2".
String formatDuration(Duration d) {
  final totalSeconds = d.inMilliseconds / 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds - minutes * 60;
  if (minutes > 0) {
    return '$minutes:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
  }
  return '${seconds.toStringAsFixed(1)}s';
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // The single source of editing truth for this screen.
  final EditorState _state = EditorState();

  // Engine pieces (interfaces — platform picks the implementation).
  final MediaProbe _probe = createDefaultProbe();
  final FfmpegRunner _runner = createDefaultRunner();
  final FfmpegCommandBuilder _builder = FfmpegCommandBuilder();

  // Gallery saver / share bridge: after an export, this puts the video
  // where the user can actually find it (the Gallery) and shares it.
  final MediaSaver _mediaSaver = MediaSaver();

  // Preview player for the selected clip (null until a clip is selected).
  VideoPlayerController? _player;
  String? _playerClipId;

  // App version, read from the build config via package_info_plus —
  // NEVER typed by hand (LESSONS.md rule 4: one source of truth).
  String _versionLabel = '';

  // Import / export progress state.
  bool _importing = false;
  bool _exporting = false;
  double _exportProgress = 0;
  String _exportMessage = '';
  bool _exportFailed = false;

  // Internal temp path of the last successful export — kept ONLY so
  // the "Share video" button can hand the file to the share sheet.
  // It is never displayed: users get plain words, not raw paths.
  String? _lastExportPath;

  // Local trim slider positions (seconds). Sliders move these freely;
  // the state is only updated when the user lifts their finger
  // (onChangeEnd), so one drag = one undo step, not fifty.
  double _trimStartSec = 0;
  double _trimEndSec = 0;
  String? _trimClipId;

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _state.addListener(_syncWithState);
  }

  @override
  void dispose() {
    _state.removeListener(_syncWithState);
    _player?.dispose();
    _state.dispose();
    super.dispose();
  }

  // Reads the real app version from the platform build config.
  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() => _versionLabel = 'v${info.version}');
      }
    } catch (_) {
      // Version label is decoration; if the platform cannot answer,
      // the app must still work — just show nothing.
    }
  }

  // Runs whenever the editor state changes: keeps the preview player and
  // the trim sliders pointed at the currently selected clip.
  void _syncWithState() {
    final clip = _state.selectedClip;
    if (clip?.id != _trimClipId) {
      _trimClipId = clip?.id;
      _trimStartSec = (clip?.trimStart.inMilliseconds ?? 0) / 1000;
      _trimEndSec = (clip?.trimEnd.inMilliseconds ?? 0) / 1000;
    }
    if (clip?.id != _playerClipId) {
      _playerClipId = clip?.id;
      _player?.dispose();
      _player = null;
      if (clip != null) {
        final controller = VideoPlayerController.file(File(clip.sourcePath));
        _player = controller;
        controller.initialize().then((_) {
          if (mounted) setState(() {});
        });
      }
    }
    if (mounted) setState(() {});
  }

  // The "Add Video" flow: pick one or more videos, probe each for its
  // duration/size/audio, and put them on the timeline.
  Future<void> _addVideos() async {
    // file_picker 13.x: pickFiles returns the chosen files directly
    // (an empty list when the user cancels) and allows multiple picks.
    final files = await FilePicker.pickFiles(type: FileType.video);
    if (files.isEmpty) return;

    setState(() => _importing = true);
    final newClips = <Clip>[];
    String? importError;
    for (final file in files) {
      final path = file.path;
      if (path == null) continue;
      try {
        final info = await _probe.probe(path);
        newClips.add(_state.makeClip(
          sourcePath: path,
          fileName: file.name,
          sourceDuration: info.duration,
          sourceWidth: info.width,
          sourceHeight: info.height,
          hasAudio: info.hasAudio,
        ));
      } catch (e) {
        // One bad file must not block the others; report it plainly.
        importError = 'Could not add ${file.name}: $e';
      }
    }
    if (!mounted) return;
    setState(() => _importing = false);
    if (newClips.isNotEmpty) {
      _state.addClips(newClips);
    }
    if (importError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(importError)),
      );
    }
  }

  // The "Export Video" flow: build the ffmpeg command, run it, then —
  // the step v1.0.0 was missing — save the finished video into the
  // phone's Gallery so the user can actually find it. The result box
  // speaks plain words only; a failure shows the REAL error text
  // (LESSONS.md rule 3), never a raw internal path.
  Future<void> _export() async {
    final project = _state.project;
    // The render target: a private temp file only the app can see.
    // It is an intermediate — the Gallery copy is the real delivery.
    final outputPath = '${Directory.systemTemp.path}'
        '/editor_export_${DateTime.now().millisecondsSinceEpoch}.mp4';

    setState(() {
      _exporting = true;
      _exportProgress = 0;
      _exportMessage = '';
      _exportFailed = false;
      // A new export replaces the old one — no stale Share button
      // pointing at the previous video while this one renders.
      _lastExportPath = null;
    });

    try {
      final args = _builder.build(project: project, outputPath: outputPath);
      final result = await _runner.run(
        args,
        outputPath: outputPath,
        totalDuration: project.totalDuration,
        onProgress: (p) {
          if (mounted) setState(() => _exportProgress = p);
        },
      );
      if (!mounted) return;
      // The render itself failed: show ffmpeg's real error, and there
      // is no video to save or share.
      if (!result.success) {
        setState(() {
          _exporting = false;
          _exportFailed = true;
          _exportMessage = 'Export failed:\n${result.errorMessage}';
        });
        return;
      }
      // The video exists. Remember it for the Share button (the path
      // itself stays invisible — see the field's comment).
      _lastExportPath = result.outputPath;
      // Deliver it to the Gallery under a friendly dated name.
      try {
        await _mediaSaver.saveToGallery(
          result.outputPath,
          exportDisplayName(DateTime.now()),
        );
        if (!mounted) return;
        setState(() {
          _exporting = false;
          _exportFailed = false;
          _exportMessage =
              'Saved to your Gallery — look in the album Movies/Editor';
        });
      } catch (e) {
        // The video WAS made but could not reach the Gallery: say so
        // with the real reason, in red — and the Share button below
        // still lets the user send the video out of the app.
        if (!mounted) return;
        setState(() {
          _exporting = false;
          _exportFailed = true;
          _exportMessage =
              'Your video was made, but it could not be saved to the '
              'Gallery:\n$e';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportFailed = true;
        _exportMessage = 'Export failed:\n$e';
      });
    }
  }

  // The "Share video" flow: hand the last exported file to Android's
  // share chooser (via MediaSaver). A failure is shown as a snackbar
  // with the real reason — the export result box stays untouched.
  Future<void> _shareLastExport() async {
    final path = _lastExportPath;
    if (path == null) return;
    try {
      await _mediaSaver.shareVideo(path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share the video: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = _state.project;
    final selected = _state.selectedClip;
    final accent = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Editor'),
        actions: [
          // Version comes from the build config, never typed by hand.
          Center(child: Text(_versionLabel)),
          // Undo is always visible; greyed out when there is no history.
          IconButton(
            icon: const Icon(Icons.undo),
            tooltip: 'Undo',
            onPressed: _state.canUndo ? _state.undo : null,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildPreview(),
          const SizedBox(height: 16),
          // The one big obvious starting action.
          SizedBox(
            height: 56,
            child: ElevatedButton.icon(
              onPressed: _importing || _exporting ? null : _addVideos,
              icon: _importing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add, size: 28),
              label: const Text('Add Video', style: TextStyle(fontSize: 20)),
            ),
          ),
          const SizedBox(height: 16),
          _buildTimeline(accent),
          if (selected != null) ...[
            const SizedBox(height: 16),
            _buildClipControls(),
          ],
          const SizedBox(height: 16),
          _buildOutputSettings(),
          const SizedBox(height: 16),
          // Total length + the big export action.
          Text(
            project.isEmpty
                ? 'No clips yet — add a video to start.'
                : 'Total length: ${formatDuration(project.totalDuration)}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 56,
            child: ElevatedButton.icon(
              onPressed:
                  project.isEmpty || _exporting || _importing ? null : _export,
              icon: const Icon(Icons.movie_creation_outlined, size: 28),
              label: const Text('Export Video',
                  style: TextStyle(fontSize: 20)),
            ),
          ),
          if (_exporting) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(value: _exportProgress),
            const SizedBox(height: 4),
            Text('Exporting… ${(_exportProgress * 100).round()}%'),
          ],
          if (_exportMessage.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _exportFailed
                    ? Colors.red.withValues(alpha: 0.15)
                    : Colors.green.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(_exportMessage),
            ),
          ],
          // After a successful export (whether the Gallery save worked
          // or not — see _export), one more big action: send the video
          // straight to WhatsApp/Facebook/etc. via the share sheet.
          if (_lastExportPath != null && !_exporting) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 56,
              child: ElevatedButton.icon(
                onPressed: _shareLastExport,
                icon: const Icon(Icons.share, size: 28),
                label: const Text('Share video',
                    style: TextStyle(fontSize: 20)),
              ),
            ),
          ],
          const SizedBox(height: 24),
          // Updates: one big clear button to the in-app update checker
          // (new versions arrive through it — no hunting for files).
          SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              onPressed: _exporting || _importing
                  ? null
                  : () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const UpdatesScreen(),
                        ),
                      ),
              icon: const Icon(Icons.system_update, size: 28),
              label: const Text('Updates', style: TextStyle(fontSize: 20)),
            ),
          ),
        ],
      ),
    );
  }

  // The preview box: plays the selected clip, or explains itself when
  // there is nothing to play yet.
  Widget _buildPreview() {
    final canvas = _state.project.canvas;
    final aspect = switch (canvas) {
      CanvasPreset.portrait916 => 9 / 16,
      CanvasPreset.landscape169 => 16 / 9,
      CanvasPreset.square11 => 1.0,
      CanvasPreset.original => 16 / 9,
    };
    final player = _player;
    final ready =
        player != null && player.value.isInitialized && _playerClipId != null;

    return AspectRatio(
      aspectRatio: aspect,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(12),
        ),
        child: ready
            ? Stack(
                alignment: Alignment.center,
                children: [
                  AspectRatio(
                    aspectRatio: player.value.aspectRatio,
                    child: VideoPlayer(player),
                  ),
                  // One big play/pause button in the middle.
                  IconButton(
                    iconSize: 64,
                    color: Colors.white,
                    icon: Icon(
                      player.value.isPlaying
                          ? Icons.pause_circle_filled
                          : Icons.play_circle_fill,
                    ),
                    onPressed: () {
                      setState(() {
                        if (player.value.isPlaying) {
                          player.pause();
                        } else {
                          player.play();
                        }
                      });
                    },
                  ),
                ],
              )
            : const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Your video preview will appear here.\n'
                    'Tap "Add Video" below to begin.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                ),
              ),
      ),
    );
  }

  // The horizontal timeline strip: one card per clip, in order. Tapping a
  // card selects that clip for the controls below.
  Widget _buildTimeline(Color accent) {
    final clips = _state.project.clips;
    if (clips.isEmpty) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: clips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final clip = clips[index];
          final isSelected = clip.id == _state.selectedClipId;
          return InkWell(
            onTap: () => _state.selectClip(clip.id),
            child: Container(
              width: 120,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected
                    ? accent.withValues(alpha: 0.25)
                    : Colors.white10,
                border: Border.all(
                  color: isSelected ? accent : Colors.white24,
                  width: isSelected ? 2 : 1,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${index + 1}. ${clip.fileName}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                  const Spacer(),
                  Text(
                    formatDuration(clip.effectiveDuration),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // Controls for the selected clip: Split, Delete, Move, and the two
  // trim sliders.
  Widget _buildClipControls() {
    final selected = _state.selectedClip!;
    final clips = _state.project.clips;
    final index = clips.indexWhere((c) => c.id == selected.id);
    final sourceSec = selected.sourceDuration.inMilliseconds / 1000;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Selected: ${selected.fileName}',
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            // Action row: split / delete / move. Split cuts the clip in
            // the middle of its used part — one tap, no numbers to type.
            Wrap(
              spacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _state.splitClip(
                    selected.id,
                    selected.effectiveDuration ~/ 2,
                  ),
                  icon: const Icon(Icons.content_cut),
                  label: const Text('Split'),
                ),
                ElevatedButton.icon(
                  onPressed: () => _state.deleteClip(selected.id),
                  icon: const Icon(Icons.delete),
                  label: const Text('Delete'),
                ),
                IconButton(
                  tooltip: 'Move earlier',
                  onPressed: index > 0
                      ? () => _state.moveClip(index, index - 1)
                      : null,
                  icon: const Icon(Icons.arrow_back),
                ),
                IconButton(
                  tooltip: 'Move later',
                  onPressed: index >= 0 && index < clips.length - 1
                      ? () => _state.moveClip(index, index + 1)
                      : null,
                  icon: const Icon(Icons.arrow_forward),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Trim sliders: drag to change, release to apply (one undo
            // step per drag — see the note on the fields above).
            Text('Start: ${formatDuration(
              Duration(milliseconds: (_trimStartSec * 1000).round()),
            )}'),
            Slider(
              value: _trimStartSec.clamp(0, sourceSec),
              min: 0,
              max: sourceSec,
              onChanged: (v) => setState(() => _trimStartSec = v),
              onChangeEnd: (v) => _state.setTrim(
                selected.id,
                trimStart: Duration(milliseconds: (v * 1000).round()),
              ),
            ),
            Text('End: ${formatDuration(
              Duration(milliseconds: (_trimEndSec * 1000).round()),
            )}'),
            Slider(
              value: _trimEndSec.clamp(0, sourceSec),
              min: 0,
              max: sourceSec,
              onChanged: (v) => setState(() => _trimEndSec = v),
              onChangeEnd: (v) => _state.setTrim(
                selected.id,
                trimEnd: Duration(milliseconds: (v * 1000).round()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Output settings: canvas shape + export quality, as big tappable
  // segmented buttons.
  Widget _buildOutputSettings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Video size', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<CanvasPreset>(
          segments: const [
            ButtonSegment(value: CanvasPreset.portrait916, label: Text('9:16')),
            ButtonSegment(
                value: CanvasPreset.landscape169, label: Text('16:9')),
            ButtonSegment(value: CanvasPreset.square11, label: Text('1:1')),
            ButtonSegment(
                value: CanvasPreset.original, label: Text('Original')),
          ],
          selected: {_state.project.canvas},
          onSelectionChanged: (s) => _state.setCanvas(s.first),
        ),
        const SizedBox(height: 12),
        Text('Quality', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<ExportQuality>(
          segments: const [
            ButtonSegment(value: ExportQuality.p720, label: Text('720p')),
            ButtonSegment(value: ExportQuality.p1080, label: Text('1080p')),
          ],
          selected: {_state.project.quality},
          onSelectionChanged: (s) => _state.setQuality(s.first),
        ),
      ],
    );
  }
}
