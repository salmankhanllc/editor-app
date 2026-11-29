// home_screen.dart — the EDITOR screen: a fixed CapCut-style editor
// (rebuilt in Wave A after sal's verdict on v1.1.0: "the scrolling page
// is bohat bekar — everything must be in one line in front of the user";
// shell redesigned in Wave R1 after his verdict on v2.0.x: the look was
// plain and dead — "murdaar").
//
// A naming note for whoever maintains this next: the class is called
// HomeScreen because for the app's first versions this WAS the home
// screen — the app opened straight into the editor. Since the shell
// wave the app opens on the shell's Home TAB (ui/app_shell.dart) and
// this screen is the editor the shell pushes for one project: it
// edits the project its EditorState was built with, auto-saving into
// that project's library slot, and its header carries a back button
// (when the shell hands it an onClose) plus the always-visible
// accent Export button the CapCut checklist asks for (item 70).
//
// The page NEVER scrolls up and down. Top to bottom, always on screen:
//   1. Preview area  — flexible height; plays the SELECTED clip inside a
//                      box letterboxed to the project's canvas shape,
//                      with a big play/pause button, elapsed/total
//                      times and a seek slider. Playback starts at the
//                      clip's trim start and loops inside the trim
//                      window, so what you see is what will export.
//                      With no clips it is an inviting empty state
//                      instead of a dead black box: a soft gradient
//                      panel with a big accent "+" button that starts
//                      the same import flow as the Add Video tool.
//   2. Timeline      — fixed-height horizontal strip of clip cards;
//                      tap a card to select that clip. Once a clip's
//                      still frames are extracted (thumbnail_service)
//                      its card is a filmstrip — real frames side by
//                      side with the used length on a small chip —
//                      until then (or if extraction fails) it is the
//                      plain name + length card.
//   3. Status line   — total length, or the empty-project hint, with
//                      the Undo button at its right end (always
//                      visible, greyed out when there is no history).
//   4. Panel area    — appears only while a tool is open: Trim sliders,
//                      Size choices, the Filters visual preset library
//                      + intensity + adjustment sliders, the Effects
//                      cards, the Speed choices, the Transition cards,
//                      the Text title editor, the Sticker emoji/badge
//                      grids, the Audio music controls, Quality
//                      choices, or the Export progress/result
//                      (progress bar, the plain-words "Saved to your
//                      Gallery" box, Share button).
//   5. Tool line     — ONE fixed horizontal row of big icon+label
//                      buttons, CapCut style: Add Video, Trim, Split,
//                      Delete, Move Left, Move Right, Size, Filters,
//                      Effects, Speed, Transition, Text, Sticker,
//                      Audio, Quality, Export.
//                      Trim, Size, Filters, Effects, Speed, Transition,
//                      Text, Sticker, Audio and Quality open their
//                      panel above the tool line; Split/Delete/Move
//                      act at once. The open tool's icon sits on an
//                      accent pill.
//
// The header (Wave R1, extended by the shell wave): the "Editor"
// wordmark, a back button at the left when the shell pushed this
// editor (it returns to the shell; the project stays saved), and
// two actions on the right — the always-visible accent Export
// button (checklist item 70) and the Settings gear. The version,
// Updates and account all live inside Settings; the v2.0.x header
// squeezed wordmark + version + Updates + Settings + Undo into
// one row and clipped Undo off the edge of narrow phones — Undo
// (and now Redo) live in the status line instead, and Updates
// stayed inside Settings.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../account/account_store.dart';
import '../account/key_value_store.dart';
import '../engine/ffmpeg_command_builder.dart';
import '../engine/ffmpeg_runner.dart';
import '../engine/filter_preview_service.dart';
import '../engine/media_probe.dart';
import '../engine/thumbnail_service.dart';
import '../engine/title_png.dart';
import '../models/clip.dart';
import '../models/clip_effect.dart';
import '../models/project.dart';
import '../models/sticker_settings.dart';
import '../models/title_settings.dart';
import '../models/transition.dart';
import '../models/video_filter.dart';
import '../settings/editor_defaults.dart';
import '../state/editor_state.dart';
import '../storage/media_saver.dart';
import '../storage/project_library.dart';
import 'settings_screen.dart';

// Formats a Duration for labels, e.g. 65.2 seconds -> "1:05.2".
String formatDuration(Duration d) {
  // Total length in fractional seconds.
  final totalSeconds = d.inMilliseconds / 1000;
  // Whole minutes contained in the duration.
  final minutes = totalSeconds ~/ 60;
  // Seconds left after removing the whole minutes.
  final seconds = totalSeconds - minutes * 60;
  // Long values read as m:ss.s; short ones as plain seconds.
  if (minutes > 0) {
    return '$minutes:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
  }
  return '${seconds.toStringAsFixed(1)}s';
}

// Which tool panel is open above the tool line (none when null is used).
enum _ToolPanel {
  trim,
  size,
  filters,
  effects,
  speed,
  transition,
  text,
  sticker,
  audio,
  quality,
  export
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.state,
    this.keyValueStore,
    this.thumbnailService,
    this.filterPreviewService,
    this.autoSaveSwitch,
    this.onAccentChanged,
    this.onClose,
  });

  // Optional ready-made editor state. The app's start-up passes one
  // (built from the user's saved defaults); widget tests pass one
  // with clips already on the timeline so they can exercise the
  // panels without file picking. Null = a fresh state is created.
  final EditorState? state;

  // Optional string store behind the Settings screen's accounts and
  // defaults. The app passes the real SharedPreferences-backed one;
  // tests pass an in-memory fake. Null = a real one is created.
  final KeyValueStore? keyValueStore;

  // Optional thumbnail extractor for the timeline filmstrips. The
  // app uses the platform default; widget tests pass a fake that
  // hands back canned frames (or none), so no test ever spawns a
  // real extraction. Null = the platform default is created.
  final ThumbnailService? thumbnailService;

  // Optional filter-preview renderer for the Filters panel's visual
  // preset grid. The app uses the platform default (built over the
  // thumbnail service above); widget tests pass a fake that hands
  // back a canned picture (or none), so no test ever spawns a real
  // render. Null = the platform default is created.
  final FilterPreviewService? filterPreviewService;

  // Optional LIVE auto-save switch (see settings/editor_defaults):
  // the app's start-up creates it from the saved choice and wires
  // the project save through it; Settings flips it. Null = no live
  // wiring (tests) — the persisted choice still applies next start.
  final AutoSaveSwitch? autoSaveSwitch;

  // Optional accent-change callback: Settings calls it with the
  // new seed colour (ARGB) so the app root can rebuild its theme
  // at once. Null = picks are only persisted (tests).
  final void Function(int argb)? onAccentChanged;

  // Optional close action: the shell hands one in, and the header
  // then shows a back button at its left that calls it (returning
  // to the shell — the project stays saved in its library slot).
  // Null = no back button: the editor is the root screen, as it
  // was before the shell existed (and as standalone tests pump it).
  final VoidCallback? onClose;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // The single source of editing truth for this screen. Uses the state
  // handed in by the app (or a test) when there is one, otherwise a
  // fresh one.
  late final EditorState _state = widget.state ?? EditorState();

  // The string store behind the Settings screen's accounts and
  // defaults: the one handed in by the app (or a test's fake) when
  // there is one, otherwise the real SharedPreferences-backed store.
  late final KeyValueStore _kv =
      widget.keyValueStore ?? SharedPreferencesKeyValueStore();

  // Local accounts (sign up / sign in) over that store, for Settings.
  late final AccountStore _accountStore = AccountStore(_kv);

  // The user's standing new-project choices over that store, also
  // for Settings (the start-up read of the same store lives in main).
  late final DefaultsStore _defaultsStore = DefaultsStore(_kv);

  // The project library over that same store, for the Settings
  // Storage section (the saved projects' count + total size) and
  // for Download my data (the projects summary).
  late final ProjectLibrary _projectLibrary = ProjectLibrary(_kv);

  // True when this screen created (and therefore must dispose) _state.
  late final bool _ownsState = widget.state == null;

  // Engine pieces (interfaces — platform picks the implementation).
  final MediaProbe _probe = createDefaultProbe();
  final FfmpegRunner _runner = createDefaultRunner();
  final FfmpegCommandBuilder _builder = FfmpegCommandBuilder();

  // Timeline filmstrip extractor: the one handed in (tests) when
  // there is one, otherwise the platform default (Wave R1).
  late final ThumbnailService _thumbnails =
      widget.thumbnailService ?? createDefaultThumbnailService();

  // Filter-preview renderer for the Filters panel's visual grid:
  // the one handed in (tests) when there is one, otherwise the
  // platform default built over the thumbnail service above (the
  // previews grade that service's frames).
  late final FilterPreviewService _filterPreviews =
      widget.filterPreviewService ??
          createDefaultFilterPreviewService(_thumbnails);

  // Gallery saver / share bridge: after an export, this puts the video
  // where the user can actually find it (the Gallery) and shares it.
  final MediaSaver _mediaSaver = MediaSaver();

  // Title drawer: at export time this renders the project's title
  // text into the PNG the command builder overlays on the video.
  final TitlePngRenderer _titleRenderer = TitlePngRenderer();

  // Preview player for the selected clip (null until a clip is selected).
  VideoPlayerController? _player;

  // The clip the current player was built for, and the trim window it
  // must stay inside (start at trimStart, loop back at trimEnd). The
  // window is in SOURCE time (that is what a player's position means);
  // _playerSpeed is the speed the player runs at inside that window, so
  // the time it takes to cross the window is the clip's used duration.
  String? _playerClipId;
  Duration _playerTrimStart = Duration.zero;
  Duration _playerTrimEnd = Duration.zero;
  double _playerSpeed = 1.0;

  // (The player's listener is the _onPlayerTick method below; its
  // tear-off is passed to add/removeListener so the exact same
  // callback can be detached when the player is replaced.)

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

  // Which tool panel is open above the tool line (null = none open).
  _ToolPanel? _openPanel;

  // Local trim slider positions (seconds). Sliders move these freely;
  // the state is only updated when the user lifts their finger
  // (onChangeEnd), so one drag = one undo step, not fifty.
  double _trimStartSec = 0;
  double _trimEndSec = 0;
  String? _trimClipId;

  // Local filter slider positions, with the same drag habit as trim:
  // they move freely while dragging and land in the state on
  // onChangeEnd (one undo step per drag). _filterDragging tells
  // _syncWithState not to overwrite them from the state mid-drag.
  // _fltIntensity is the preset strength as a percentage (0–100,
  // the way the panel shows it; the state stores 0.0–1.0).
  double _fltBrightness = 0;
  double _fltContrast = 1;
  double _fltSaturation = 1;
  double _fltSharpen = 0;
  double _fltWarmth = 0;
  double _fltIntensity = 100;
  bool _filterDragging = false;

  // The Text panel's text field controller. The field is the source
  // while the panel is open (typing writes through to the state on
  // every change); the controller is (re)loaded from the state's
  // title each time the panel opens, so Undo changes made elsewhere
  // are picked up then — never mid-typing.
  final TextEditingController _titleController = TextEditingController();

  // Local music volume slider position (0.0–1.0), with the same drag
  // habit as the trim and filter sliders: it moves freely while
  // dragging and lands in the state on onChangeEnd (one undo step per
  // drag). _audioDragging tells _syncWithState not to overwrite it
  // from the state mid-drag.
  double _audioVolume = 0.5;
  bool _audioDragging = false;

  @override
  void initState() {
    super.initState();
    // Keep the player, trim sliders and panels in step with the state.
    _state.addListener(_syncWithState);
    // A state handed in by a test may already hold clips: point the
    // trim sliders and the preview at the selection right away.
    _syncWithState();
  }

  @override
  void dispose() {
    // Release the Text panel's text field controller.
    _titleController.dispose();
    // Stop listening to the editor state.
    _state.removeListener(_syncWithState);
    // Release the preview player and its listener.
    _detachPlayer();
    // Only dispose a state this screen created itself.
    if (_ownsState) _state.dispose();
    super.dispose();
  }

  // The player's listener: runs on every playback tick — refreshes
  // the time/seek UI as playback moves and loops playback inside the
  // trim window. Passed to the player as a method tear-off, which is
  // what lets _detachPlayer remove this exact callback later.
  void _onPlayerTick() {
    // The player this tick belongs to.
    final player = _player;
    // Nothing to do without a live, initialized player.
    if (player == null || !player.value.isInitialized) return;
    // Reached (or passed) the trim end: jump back to the trim start so
    // the preview loops over exactly the part that will be exported.
    if (player.value.position >= _playerTrimEnd &&
        _playerTrimEnd > _playerTrimStart) {
      player.seekTo(_playerTrimStart);
    }
    // Refresh the elapsed-time label and the seek slider.
    if (mounted) setState(() {});
  }

  // Detaches the listener and disposes the current player, if any.
  void _detachPlayer() {
    // Remove our listener first so no callback fires mid-dispose.
    _player?.removeListener(_onPlayerTick);
    // Free the player's native resources.
    _player?.dispose();
    // Forget the player and the clip it belonged to.
    _player = null;
    _playerClipId = null;
    // The next player starts at normal speed until it is told otherwise.
    _playerSpeed = 1.0;
  }

  // Runs whenever the editor state changes: keeps the preview player and
  // the trim sliders pointed at the currently selected clip.
  void _syncWithState() {
    // The clip currently selected in the editor state.
    final clip = _state.selectedClip;
    // While the Filters panel is open and no slider is being dragged,
    // the local slider positions mirror the state's look (so Undo and
    // preset taps are reflected in the panel immediately).
    if (_openPanel == _ToolPanel.filters && !_filterDragging) {
      final look = _state.project.filter;
      _fltBrightness = look.brightness;
      _fltContrast = look.contrast;
      _fltSaturation = look.saturation;
      _fltSharpen = look.sharpen;
      _fltWarmth = look.warmth;
      _fltIntensity = look.intensity * 100;
    }
    // The same mirroring for the Audio panel's music volume slider
    // (Undo and Remove are reflected at once; a drag is protected by
    // its flag, exactly like the filter sliders).
    if (_openPanel == _ToolPanel.audio && !_audioDragging) {
      _audioVolume = _state.project.audio.musicVolume;
    }
    // Selection moved to another clip: reset the trim sliders to it.
    if (clip?.id != _trimClipId) {
      _trimClipId = clip?.id;
      _trimStartSec = (clip?.trimStart.inMilliseconds ?? 0) / 1000;
      _trimEndSec = (clip?.trimEnd.inMilliseconds ?? 0) / 1000;
    }
    // Selection moved to another clip: rebuild the preview player.
    if (clip?.id != _playerClipId) {
      // Tear down the old player (listener + native resources).
      _detachPlayer();
      // Remember which clip the new player belongs to.
      _playerClipId = clip?.id;
      if (clip != null) {
        // Remember the trim window the preview must stay inside.
        _playerTrimStart = clip.trimStart;
        _playerTrimEnd = clip.trimEnd;
        // Remember the speed the preview must play at.
        _playerSpeed = clip.speed;
        // Create the player for the newly selected clip's file.
        final controller = VideoPlayerController.file(File(clip.sourcePath));
        _player = controller;
        // Follow playback for the time/seek UI and trim looping.
        controller.addListener(_onPlayerTick);
        // Load the video, then start it at the trim start so the user
        // sees exactly the part that will be exported.
        controller.initialize().then((_) {
          // The user may have moved on while this was loading.
          if (!mounted || _player != controller) return;
          controller.seekTo(clip.trimStart);
          // Play at the clip's chosen speed, like the export will.
          controller.setPlaybackSpeed(clip.speed);
          setState(() {});
        }).catchError((Object _) {
          // A clip that cannot play (missing/corrupt file) must not
          // crash the screen — the preview just stays on its
          // "loading" state and every other tool keeps working.
        });
      }
    } else if (clip != null && _player != null) {
      // Same clip, but its trim window or speed changed (a trim drag
      // just landed, or the Speed tool was used): follow the change.
      final trimChanged = clip.trimStart != _playerTrimStart ||
          clip.trimEnd != _playerTrimEnd;
      final speedChanged = clip.speed != _playerSpeed;
      if (trimChanged || speedChanged) {
        // Remember the new window and speed.
        _playerTrimStart = clip.trimStart;
        _playerTrimEnd = clip.trimEnd;
        _playerSpeed = clip.speed;
        // A new speed applies to the running player at once.
        if (speedChanged) _player!.setPlaybackSpeed(clip.speed);
        // A new trim window restarts playback from its start.
        if (trimChanged) _player!.seekTo(clip.trimStart);
      }
    }
    // Repaint with the new state.
    if (mounted) setState(() {});
  }

  // The "Add Video" flow: pick one or more videos, probe each for its
  // duration/size/audio, and put them on the timeline.
  Future<void> _addVideos() async {
    // file_picker 13.x: pickFiles returns the chosen files directly
    // (an empty list when the user cancels) and allows multiple picks.
    final files = await FilePicker.pickFiles(type: FileType.video);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return;

    // Show the busy state on the Add Video tool while probing.
    setState(() => _importing = true);
    // Clips that probed successfully, in pick order.
    final newClips = <Clip>[];
    // First import problem, if any — reported plainly at the end.
    String? importError;
    for (final file in files) {
      // Path of the picked file (null on platforms that stream bytes).
      final path = file.path;
      if (path == null) continue;
      try {
        // Read the file's duration/size/audio facts.
        final info = await _probe.probe(path);
        // Build the timeline clip from those facts.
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
    // The screen may be gone by now (it cannot be, but stay safe).
    if (!mounted) return;
    // Busy state off.
    setState(() => _importing = false);
    // Put the good clips on the timeline (this also selects the first).
    if (newClips.isNotEmpty) {
      _state.addClips(newClips);
    }
    // Tell the user about any file that failed, with the real reason.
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
    // The project being exported (clips + canvas + quality).
    final project = _state.project;
    // The render target: a private temp file only the app can see.
    // It is an intermediate — the Gallery copy is the real delivery.
    final outputPath = '${Directory.systemTemp.path}'
        '/editor_export_${DateTime.now().millisecondsSinceEpoch}.mp4';

    // Reset the export UI: busy, no stale message, and the Export
    // panel open so the user watches progress where it happens.
    setState(() {
      _exporting = true;
      _exportProgress = 0;
      _exportMessage = '';
      _exportFailed = false;
      _openPanel = _ToolPanel.export;
      // A new export replaces the old one — no stale Share button
      // pointing at the previous video while this one renders.
      _lastExportPath = null;
    });

    try {
      // When the project has a title, draw it into a PNG first — the
      // builder overlays that picture on the joined video. The PNG is
      // drawn at the export's own width so the title scales with the
      // frame exactly as the Text panel promised.
      TitleOverlay? titleOverlay;
      if (project.title.hasTitle) {
        final pngPath = await _titleRenderer.render(
          settings: project.title,
          exportWidth: project.canvasSize().width,
        );
        titleOverlay = TitleOverlay(
          pngPath: pngPath,
          position: project.title.position,
          timing: project.title.timing,
        );
      }
      // When the project has a sticker, draw it into a PNG too —
      // the emoji glyph, or the badge pill when a badge is the
      // chosen sticker — at the export's own width, exactly like
      // the title, so it scales with the frame.
      StickerOverlay? stickerOverlay;
      if (project.sticker.hasSticker) {
        final sticker = project.sticker;
        final pngPath = sticker.badge != null
            ? await _titleRenderer.renderBadge(
                badge: sticker.badge!,
                size: sticker.size,
                exportWidth: project.canvasSize().width,
              )
            : await _titleRenderer.renderSticker(
                emoji: sticker.emoji,
                size: sticker.size,
                exportWidth: project.canvasSize().width,
              );
        stickerOverlay = StickerOverlay(
          pngPath: pngPath,
          position: sticker.position,
          timing: sticker.timing,
        );
      }
      // Build the ffmpeg argument list for this project.
      final args = _builder.build(
        project: project,
        outputPath: outputPath,
        title: titleOverlay,
        sticker: stickerOverlay,
      );
      // Run the render, reporting progress into the panel's bar.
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
        // Plain-words success: where the video went, nothing more.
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
      // Building or starting the render failed: real error, plainly.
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
    // The exported file to share (null when there is none).
    final path = _lastExportPath;
    if (path == null) return;
    try {
      // Open the platform share sheet with the video attached.
      await _mediaSaver.shareVideo(path);
    } catch (e) {
      // Sharing failed: say why, briefly, without touching the result.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share the video: $e')),
      );
    }
  }

  // The Audio panel's "Add music" flow: pick one audio file and
  // store it as the project's background music. The file is only
  // remembered (path + display name) — the export reads it later.
  Future<void> _pickMusic() async {
    // file_picker with the audio type: songs and voice files alike.
    final files = await FilePicker.pickFiles(type: FileType.audio);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return;
    // The one chosen file (single pick — one music track per video).
    final file = files.first;
    // Path of the picked file (null on platforms that stream bytes).
    final path = file.path;
    if (path == null) {
      // No usable file came back: say so plainly instead of storing
      // a music choice the export could never read.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not use ${file.name} as music')),
      );
      return;
    }
    // Store the music on the project (an ordinary undoable edit).
    _state.setMusic(path, file.name);
  }

  // Opens a tool's panel, or closes it when the same tool is tapped
  // again — the CapCut habit of one tap on, one tap off.
  void _togglePanel(_ToolPanel panel) {
    setState(() {
      _openPanel = _openPanel == panel ? null : panel;
      // Opening Filters: start its sliders from the state's look (they
      // mirror it from then on — see _syncWithState).
      if (_openPanel == _ToolPanel.filters) {
        final look = _state.project.filter;
        _fltBrightness = look.brightness;
        _fltContrast = look.contrast;
        _fltSaturation = look.saturation;
        _fltSharpen = look.sharpen;
        _fltWarmth = look.warmth;
        _fltIntensity = look.intensity * 100;
      }
      // Opening Text: load the field from the state's title (typing
      // writes back on every change from then on).
      if (_openPanel == _ToolPanel.text) {
        _titleController.text = _state.project.title.text;
      }
      // Opening Audio: start its volume slider from the state's
      // stored music volume (it mirrors it from then on — see
      // _syncWithState).
      if (_openPanel == _ToolPanel.audio) {
        _audioVolume = _state.project.audio.musicVolume;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // The theme accent, read fresh on every build.
    final accent = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        // Back, when the shell pushed this editor: returns to the
        // shell. The project is already saved (every edit writes
        // through), so leaving needs no confirmation — the CapCut
        // drafts habit (teardown C3/C5).
        leading: widget.onClose == null
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
                onPressed: _exporting || _importing ? null : widget.onClose,
              ),
        // The wordmark: nothing competes with it for the bar's
        // width (Wave R1).
        title: const Text('Editor'),
        actions: [
          // Export, always visible at the top-right in the accent
          // (checklist item 70 — CapCut keeps it there too): the
          // same action as the tool line's Export tool, opening
          // the Export panel and starting the render. Disabled
          // while busy or when there is nothing to export, exactly
          // like the tool.
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FilledButton(
              // A key so tests can address the header button
              // directly (the tool line has its own Export tool).
              key: const ValueKey<String>('header-export'),
              onPressed: _exporting || _importing || _state.project.isEmpty
                  ? null
                  : _export,
              child: const Text('Export'),
            ),
          ),
          // The Settings gear. Account, new-project defaults, the
          // version line and Updates all live on the Settings
          // screen it opens — they used to be squeezed into this
          // bar next to Undo, which clipped off the edge of narrow
          // phones (sal's v2.0.x screenshots).
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: _exporting || _importing
                ? null
                : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SettingsScreen(
                          accountStore: _accountStore,
                          defaultsStore: _defaultsStore,
                          projectLibrary: _projectLibrary,
                          autoSaveSwitch: widget.autoSaveSwitch,
                          onAccentChanged: widget.onAccentChanged,
                        ),
                      ),
                    ),
          ),
        ],
      ),
      // The fixed editor column: no page scrolling, ever. Preview
      // flexes, everything else keeps its own fixed height.
      body: Column(
        children: [
          // 1. Preview (flexible — takes whatever height is left).
          Expanded(child: _buildPreview(accent)),
          // 2. Timeline strip (fixed height, scrolls sideways only).
          _buildTimeline(accent),
          // 3. Status line: total length or the empty-project hint.
          _buildStatusLine(),
          // 4. The open tool's panel (or the export panel while an
          // export is running / has a result to show).
          if (_panelToShow() != null) _buildPanel(_panelToShow()!),
          // 5. The tool line, fixed at the bottom.
          _buildToolLine(),
        ],
      ),
    );
  }

  // Which panel should be visible right now: the user's open tool, or
  // the Export panel whenever an export is running or has spoken.
  _ToolPanel? _panelToShow() {
    // An export in flight (or with a message) always wins the panel
    // area — its progress and result must stay in front of the user.
    if (_exporting || _exportMessage.isNotEmpty) return _ToolPanel.export;
    // Otherwise whatever tool the user opened (possibly none).
    return _openPanel;
  }

  // The preview area: a box letterboxed to the project's canvas
  // shape, holding the selected clip's player plus its transport
  // controls (big play/pause, elapsed/total, seek slider) — or, when
  // there is no clip to play, the empty state (see _buildEmptyState).
  Widget _buildPreview(Color accent) {
    // The selected clip, if any.
    final clip = _state.selectedClip;
    // The player built for that clip, if any.
    final player = _player;
    // True when the player is loaded and can show frames.
    final ready = player != null &&
        player.value.isInitialized &&
        _playerClipId == clip?.id;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Center(
        child: AspectRatio(
          // The box follows the chosen canvas shape.
          aspectRatio: _canvasAspect(),
          child: Container(
            decoration: BoxDecoration(
              // With a clip the box stays pure black, so the video
              // letterboxes honestly. With no clip it is the empty
              // state's soft dark gradient panel (Wave R1) — a
              // surface that invites a tap instead of a dead hole.
              color: clip == null ? null : Colors.black,
              gradient: clip == null
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF262B36), Color(0xFF101216)],
                    )
                  : null,
              borderRadius: BorderRadius.circular(12),
            ),
            child: clip == null
                // No clip yet: the empty state (big "+" + labels).
                ? _buildEmptyState(accent)
                : !ready
                    // A clip is selected but its video is still loading.
                    ? const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      )
                    // The video itself, with transport controls overlaid.
                    : _buildPlayerStack(player),
          ),
        ),
      ),
    );
  }

  // The empty state (Wave R1): what the preview box shows before the
  // first video is added — a big accent-coloured circular "+" button
  // that runs the SAME import flow as the Add Video tool, its label
  // under it, and one small line saying what to do. It replaces the
  // old plain-text placeholder inside a giant black box, which read
  // as dead space on a first open.
  Widget _buildEmptyState(Color accent) {
    // Busy states disable the button, exactly like the tool line's
    // Add Video tool (an import or export is already running).
    final busy = _importing || _exporting;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The big round "+": a filled accent circle with a dark
          // plus, rippling on tap. A key addresses it in tests.
          Material(
            color: accent,
            shape: const CircleBorder(),
            child: InkWell(
              key: const ValueKey<String>('empty-add-video'),
              customBorder: const CircleBorder(),
              onTap: busy ? null : _addVideos,
              child: const SizedBox(
                width: 76,
                height: 76,
                child: Icon(Icons.add, size: 40, color: Colors.black87),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // The button's name, in words under it.
          const Text(
            'Add Video',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          // One small line: what this screen is waiting for.
          const Text(
            'Tap to add your first video',
            style: TextStyle(color: Colors.white54, fontSize: 13),
          ),
        ],
      ),
    );
  }

  // The playing preview: the video frame (letterboxed inside the canvas
  // box), a big centre play/pause button, and a bottom transport bar
  // with elapsed time, a seek slider and total time. The bar speaks
  // EXPORT time: its total is the clip's used duration (trim length /
  // speed, the one helper on Clip) and its elapsed is the player's
  // source position converted by the same speed, so the numbers match
  // the timeline card and the exported video.
  Widget _buildPlayerStack(VideoPlayerController player) {
    // The selected clip (the stack only exists when there is one).
    final clip = _state.selectedClip;
    // The clip's speed (1.0 when somehow unknown): positions convert
    // between source time and export time through it.
    final speed = clip?.speed ?? 1.0;
    // The used length of the clip in export time — the preview's
    // "total". Falls back to the raw window if there is no clip.
    final total =
        clip?.effectiveDuration ?? (_playerTrimEnd - _playerTrimStart);
    // Where playback sits, converted from source time to export time
    // (at 2x, four source seconds are two export seconds). Duration has
    // no clamp(), so the value is pinned by hand: never negative, never
    // past the end shown by the total label.
    var elapsed = Duration(
      microseconds:
          ((player.value.position - _playerTrimStart).inMicroseconds /
                  speed)
              .round(),
    );
    if (elapsed < Duration.zero) elapsed = Duration.zero;
    if (elapsed > total) elapsed = total;
    // Total in fractional seconds, the slider's maximum.
    final totalSec = total.inMilliseconds / 1000;

    return Stack(
      alignment: Alignment.center,
      children: [
        // The video frame, kept at its own shape inside the box.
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
              // Toggle between playing and paused.
              if (player.value.isPlaying) {
                player.pause();
              } else {
                player.play();
              }
            });
          },
        ),
        // Transport bar along the bottom of the preview box.
        Positioned(
          left: 8,
          right: 8,
          bottom: 4,
          child: Row(
            children: [
              // Elapsed time inside the trim window.
              Text(
                formatDuration(elapsed),
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
              // The seek slider fills the space between the two times.
              Expanded(
                child: Slider(
                  value: (elapsed.inMilliseconds / 1000).clamp(0, totalSec),
                  min: 0,
                  max: totalSec > 0 ? totalSec : 1,
                  onChanged: (v) {
                    // The slider speaks export time; the player needs
                    // source time: trim start + offset × speed.
                    player.seekTo(
                      _playerTrimStart +
                          Duration(
                            microseconds: (v * speed *
                                    Duration.microsecondsPerSecond)
                                .round(),
                          ),
                    );
                  },
                ),
              ),
              // Total used length of the clip.
              Text(
                formatDuration(total),
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // The aspect ratio of the preview box for the project's canvas: the
  // fixed presets use their own shape; "original" follows the first
  // clip's own shape when it is known, else the 16:9 fallback.
  double _canvasAspect() {
    // The chosen canvas preset.
    final canvas = _state.project.canvas;
    switch (canvas) {
      case CanvasPreset.portrait916:
        // 9:16 — tall reels shape.
        return 9 / 16;
      case CanvasPreset.landscape169:
        // 16:9 — classic video shape.
        return 16 / 9;
      case CanvasPreset.square11:
        // 1:1 — square shape.
        return 1.0;
      case CanvasPreset.original:
        // The first clip decides the shape when its size is known.
        final clips = _state.project.clips;
        if (clips.isNotEmpty &&
            clips.first.sourceWidth > 0 &&
            clips.first.sourceHeight > 0) {
          return clips.first.sourceWidth / clips.first.sourceHeight;
        }
        // Nothing known yet: fall back to the classic shape.
        return 16 / 9;
    }
  }

  // The horizontal timeline strip: one card per clip, in order. Tapping
  // a card selects that clip for the preview and the tools. Fixed
  // height; the strip itself scrolls sideways only. Each card is a
  // _TimelineCard: a filmstrip once its frames are extracted, the
  // plain name + length card until then.
  Widget _buildTimeline(Color accent) {
    // The clips in timeline order.
    final clips = _state.project.clips;
    // No clips: the strip takes no space at all.
    if (clips.isEmpty) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: clips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          // The clip this card stands for.
          final clip = clips[index];
          return _TimelineCard(
            clip: clip,
            index: index,
            isSelected: clip.id == _state.selectedClipId,
            accent: accent,
            thumbnails: _thumbnails,
            onTap: () => _state.selectClip(clip.id),
          );
        },
      ),
    );
  }

  // The one-line status under the timeline: the project's total
  // length, or the empty-project hint in the same place — and, at the
  // row's right end, the Undo and Redo buttons (Wave R1 moved Undo
  // here from the crowded header; the shell wave added Redo beside
  // it: always visible, each greyed out when its stack is empty).
  Widget _buildStatusLine() {
    // The project being edited.
    final project = _state.project;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          // The status words take the row's left side. They must
          // stay on ONE line: this row is fixed chrome in a column
          // whose heights are budgeted to the pixel (the panels'
          // screen-minus-312 cap), and a wrapped second or third
          // line grows the row and pushes the capped panel off the
          // bottom of a small phone — which is exactly what
          // happened when Redo joined Undo and narrowed the words'
          // share of a 320-wide screen. So the words scale down a
          // touch when space is tight instead of wrapping
          // (FittedBox with scaleDown: at normal widths nothing
          // changes at all).
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                project.isEmpty
                    ? 'No clips yet — add a video to start.'
                    : 'Total length: ${formatDuration(project.totalDuration)}',
                softWrap: false,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          // Undo: restores the project from before the last edit.
          // Compact density keeps this row slim.
          IconButton(
            icon: const Icon(Icons.undo),
            tooltip: 'Undo',
            visualDensity: VisualDensity.compact,
            onPressed: _state.canUndo ? _state.undo : null,
          ),
          // Redo: re-applies the edit Undo just took back. Greyed
          // until an undo leaves something on the redo stack, and
          // cleared again by any fresh edit (EditorState's rule).
          IconButton(
            icon: const Icon(Icons.redo),
            tooltip: 'Redo',
            visualDensity: VisualDensity.compact,
            onPressed: _state.canRedo ? _state.redo : null,
          ),
        ],
      ),
    );
  }

  // The panel area above the tool line: shows the open tool's controls
  // (Trim / Size / Filters / Speed / Transition / Text / Audio /
  // Quality) or the Export progress and result. A close button hides
  // tool panels; the Export panel hides itself once a new tool opens.
  Widget _buildPanel(_ToolPanel panel) {
    return Container(
      // A surface band that clearly belongs to the tool line below.
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: switch (panel) {
        _ToolPanel.trim => _buildTrimPanel(),
        _ToolPanel.size => _buildSizePanel(),
        _ToolPanel.filters => _buildFiltersPanel(),
        _ToolPanel.effects => _buildEffectsPanel(),
        _ToolPanel.speed => _buildSpeedPanel(),
        _ToolPanel.transition => _buildTransitionPanel(),
        _ToolPanel.text => _buildTextPanel(),
        _ToolPanel.sticker => _buildStickerPanel(),
        _ToolPanel.audio => _buildAudioPanel(),
        _ToolPanel.quality => _buildQualityPanel(),
        _ToolPanel.export => _buildExportPanel(),
      },
    );
  }

  // A panel header row: the tool's name on the left and a close button
  // on the right (tapping the tool again closes it too).
  Widget _panelHeader(String title) {
    return Row(
      children: [
        // The panel's title.
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        // Close: hide this panel, keep everything else as it is.
        IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Close',
          onPressed: () => setState(() => _openPanel = null),
        ),
      ],
    );
  }

  // The Trim panel: which clip is being trimmed, plus the start/end
  // sliders. Dragging moves the local value; lifting the finger applies
  // it to the state (one undo step per drag — see the fields above).
  Widget _buildTrimPanel() {
    // The clip being trimmed.
    final selected = _state.selectedClip;
    // No selection (possible when the last clip was just deleted):
    // say so instead of showing dead sliders.
    if (selected == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panelHeader('Trim'),
          const Text('Select a clip on the timeline first.'),
        ],
      );
    }
    // The clip's full source length in seconds (the sliders' maximum).
    final sourceSec = selected.sourceDuration.inMilliseconds / 1000;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panelHeader('Trim'),
        // Which clip these sliders belong to.
        Text(
          'Selected: ${selected.fileName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        // Trim start: label with the live value, then its slider.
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
        // Trim end: label with the live value, then its slider.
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
    );
  }

  // The Size panel: the canvas shape choices as big tappable buttons.
  Widget _buildSizePanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panelHeader('Video size'),
        // The four canvas shapes, labelled the way beginners say them.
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
      ],
    );
  }

  // The Filters panel: the project's colour look as a VISUAL
  // library (the library wave — the owner rejected the old text
  // chips as dead-looking, and his CapCut screenshots set the
  // presentation). A 3-column grid of preset tiles: each tile is
  // the SELECTED clip's own frame with that preset applied (rendered
  // by the filter preview service), the preset's name on a bar at
  // the tile's bottom, rounded corners, and an accent outline on
  // the applied one. The FIRST tile is "None" — a plain dark tile
  // with a no-entry mark — and tapping it clears the grade (preset
  // + intensity) in one step. Under the grid: the Intensity slider
  // (while a preset is chosen) and the five adjustment sliders,
  // which follow the trim sliders' habit — they move locally while
  // dragging and land in the state when the finger lifts, so one
  // drag is one undo step. Reset returns the sliders to neutral and
  // keeps the preset.
  //
  // This is the tallest panel of all, so — like Text and Audio —
  // its content sits in a height-capped scroll view: on a short
  // screen the panel's own lower rows scroll a little instead of
  // overflowing the fixed editor column (the small-screen tests
  // guard exactly that).
  Widget _buildFiltersPanel() {
    // The look currently stored on the project (the tiles read it
    // directly; the sliders read the local drag values).
    final look = _state.project.filter;
    // The theme accent, used to outline the applied preset tile.
    final accent = Theme.of(context).colorScheme.primary;
    // The clip whose frame the previews grade (the selected one;
    // null on an empty timeline — the tiles then show names only).
    final clip = _state.selectedClip;
    // The most height the panel content may take: the screen minus
    // the fixed chrome around it (header, timeline, status line,
    // tool line and margins), with a floor so it never vanishes
    // (the same maths as the Text and Audio panels).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('filters-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Filters'),
            // The preset library: one tile per grade in a 3-column
            // grid. The grid itself never scrolls (shrink-wrapped,
            // physics off) — the panel's capped scroll view above
            // does all the moving, so the page still never scrolls.
            SizedBox(
              // A key so tests can address the library directly.
              key: const ValueKey<String>('filter-presets'),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  // Square tiles, CapCut style.
                  childAspectRatio: 1,
                ),
                itemCount: VideoFilterPreset.values.length,
                itemBuilder: (context, index) {
                  // The preset this tile stands for.
                  final preset = VideoFilterPreset.values[index];
                  return _FilterPresetTile(
                    preset: preset,
                    clip: clip,
                    previews: _filterPreviews,
                    isSelected: preset == look.preset,
                    accent: accent,
                    onTap: () =>
                        preset == VideoFilterPreset.none
                            // The None tile clears the whole grade:
                            // preset AND intensity, one undo step.
                            ? _state.clearFilterPreset()
                            : _state.setFilterPreset(preset),
                  );
                },
              ),
            ),
            // Intensity: how strongly the chosen preset applies.
            // Only shown while a preset is chosen — with no preset
            // there is nothing for it to strengthen, and a slider
            // that does nothing reads as a bug (the Audio panel's
            // lesson).
            if (look.preset != VideoFilterPreset.none) ...[
              const SizedBox(height: 4),
              _filterSlider(
                label: 'Intensity',
                value: _fltIntensity,
                min: 0,
                max: 100,
                divisions: 100,
                format: (v) => '${v.round()}%',
                onChanged: (v) => setState(() => _fltIntensity = v),
                onChangeEnd: (v) => _state.setFilterIntensity(v / 100),
              ),
            ],
            const SizedBox(height: 4),
            // Brightness slider row (-0.3..0.3, neutral 0).
            _filterSlider(
              label: 'Brightness',
              value: _fltBrightness,
              min: FilterSettings.brightnessMin,
              max: FilterSettings.brightnessMax,
              divisions: 60,
              onChanged: (v) => setState(() => _fltBrightness = v),
              onChangeEnd: (v) =>
                  _state.setFilterAdjustments(brightness: v),
            ),
            // Contrast slider row (0.7..1.5, neutral 1).
            _filterSlider(
              label: 'Contrast',
              value: _fltContrast,
              min: FilterSettings.contrastMin,
              max: FilterSettings.contrastMax,
              divisions: 80,
              onChanged: (v) => setState(() => _fltContrast = v),
              onChangeEnd: (v) => _state.setFilterAdjustments(contrast: v),
            ),
            // Saturation slider row (0..2, neutral 1).
            _filterSlider(
              label: 'Saturation',
              value: _fltSaturation,
              min: FilterSettings.saturationMin,
              max: FilterSettings.saturationMax,
              divisions: 200,
              onChanged: (v) => setState(() => _fltSaturation = v),
              onChangeEnd: (v) =>
                  _state.setFilterAdjustments(saturation: v),
            ),
            // Sharpen slider row (0..100, off at 0).
            _filterSlider(
              label: 'Sharpen',
              value: _fltSharpen,
              min: FilterSettings.sharpenMin,
              max: FilterSettings.sharpenMax,
              divisions: 100,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltSharpen = v),
              onChangeEnd: (v) =>
                  _state.setFilterAdjustments(sharpen: v),
            ),
            // Warmth slider row (-50 cool .. +50 warm, neutral 0).
            _filterSlider(
              label: 'Warmth',
              value: _fltWarmth,
              min: FilterSettings.warmthMin,
              max: FilterSettings.warmthMax,
              divisions: 100,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltWarmth = v),
              onChangeEnd: (v) => _state.setFilterAdjustments(warmth: v),
            ),
            // Reset: sliders back to neutral; greyed out when they
            // already are (judged on the stored look, not the drag
            // values).
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: look.adjustIsNeutral
                    ? null
                    : () => _state.resetFilterAdjustments(),
                child: const Text('Reset sliders'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // One filter adjustment row: the name, the slider, and the live
  // value. Shared by all six slider rows (Intensity, Brightness,
  // Contrast, Saturation, Sharpen, Warmth) so they can never drift
  // apart in shape. [format] renders the live value (two decimals
  // when not given). Drag start/end maintain the _filterDragging
  // flag that protects the values from _syncWithState.
  Widget _filterSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
    String Function(double)? format,
  }) {
    return Row(
      children: [
        // The adjustment's name, fixed width so the sliders line up.
        SizedBox(width: 92, child: Text(label)),
        // The slider itself, taking the middle of the row.
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChangeStart: (_) => _filterDragging = true,
            onChanged: onChanged,
            onChangeEnd: (v) {
              // The drag is over BEFORE the value lands in the state,
              // so the sync that follows may mirror it back safely.
              _filterDragging = false;
              onChangeEnd(v);
            },
          ),
        ),
        // The live value, formatted, fixed width.
        SizedBox(
          width: 44,
          child: Text(
            format?.call(value) ?? value.toStringAsFixed(2),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }

  // One library card for the Effects and Transition grids: a big
  // icon over the choice's name, in a rounded box whose border and
  // fill take the accent while the choice is the applied one — the
  // same selection language as the Filters tiles and the tool line,
  // so the whole library reads as one family.
  Widget _libraryCard({
    required IconData icon,
    required String label,
    required bool isSelected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: isSelected
              ? accent.withValues(alpha: 0.25)
              : Colors.white10,
          border: Border.all(
            color: isSelected ? accent : Colors.white24,
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The choice's pictogram.
            Icon(icon, size: 26, color: Colors.white),
            const SizedBox(height: 4),
            // The choice's name, one line, centred.
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.white),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  // The Effects panel: the SELECTED clip's one visual effect, as a
  // grid of name cards (icon + name) in the Filters library's
  // 3-column shape — no live previews here (the filters are the
  // preview showcase), just big clear cards. The applied effect's
  // card carries the accent outline, like every library choice.
  // Capped scroll like the other tall panels.
  Widget _buildEffectsPanel() {
    // The clip the effect applies to.
    final selected = _state.selectedClip;
    // No selection: say so instead of showing dead cards.
    if (selected == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panelHeader('Effects'),
          const Text('Select a clip on the timeline first.'),
        ],
      );
    }
    // The theme accent, used to mark the applied effect's card.
    final accent = Theme.of(context).colorScheme.primary;
    // The most height the panel content may take (the same maths
    // as the Filters panel).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    // One pictogram per effect, in enum order.
    const icons = {
      ClipEffect.none: Icons.block,
      ClipEffect.vignette: Icons.vignette,
      ClipEffect.mirror: Icons.flip,
      ClipEffect.negative: Icons.invert_colors,
      ClipEffect.softBlur: Icons.blur_on,
      ClipEffect.extraSharp: Icons.details,
      ClipEffect.slowZoom: Icons.zoom_in,
    };

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('effects-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Effects'),
            // Which clip this effect belongs to.
            Text(
              'Selected: ${selected.fileName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            // The effect cards: one per effect, 3 to a row.
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 1.3,
              ),
              itemCount: ClipEffect.values.length,
              itemBuilder: (context, index) {
                // The effect this card stands for.
                final effect = ClipEffect.values[index];
                return _libraryCard(
                  icon: icons[effect]!,
                  label: effect.label,
                  isSelected: effect == selected.effect,
                  accent: accent,
                  onTap: () => _state.setEffect(selected.id, effect),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // The Speed panel: the four speed choices for the SELECTED clip, in
  // the same segmented style as the Size and Quality panels. One tap
  // applies; the clip's used duration everywhere follows at once
  // because it is derived from the speed (Clip.effectiveDuration).
  Widget _buildSpeedPanel() {
    // The clip the speed applies to.
    final selected = _state.selectedClip;
    // No selection: say so instead of showing dead choices.
    if (selected == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panelHeader('Speed'),
          const Text('Select a clip on the timeline first.'),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panelHeader('Speed'),
        // Which clip this speed belongs to, and what it does to the
        // clip's length — beginners should see the effect in words.
        Text(
          'Selected: ${selected.fileName} — '
          'plays in ${formatDuration(selected.effectiveDuration)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 8),
        // The four speeds, labelled the way every editor labels them.
        SegmentedButton<double>(
          segments: const [
            ButtonSegment(value: 0.5, label: Text('0.5x')),
            ButtonSegment(value: 1.0, label: Text('1x')),
            ButtonSegment(value: 1.5, label: Text('1.5x')),
            ButtonSegment(value: 2.0, label: Text('2x')),
          ],
          selected: {selected.speed},
          onSelectionChanged: (s) => _state.setSpeed(selected.id, s.first),
        ),
      ],
    );
  }

  // The Transition panel: the project's one transition kind, applied
  // at EVERY join between clips, as a grid of visual cards (a
  // pictogram + the kind's name) in the library's shared card shape
  // — the old text chip row was part of the "dead panels" verdict.
  // Plus one plain line saying where the choice applies, so nobody
  // wonders whether it is per-clip. Fourteen cards make this a tall
  // panel, so it gets the capped scroll like the others.
  Widget _buildTransitionPanel() {
    // The kind currently stored on the project.
    final current = _state.project.transition;
    // The theme accent, used to mark the chosen card.
    final accent = Theme.of(context).colorScheme.primary;
    // The most height the panel content may take (the same maths
    // as the Filters panel).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    // One pictogram per kind, in enum order: arrows for the wipes
    // and slides (direction = the way the new clip travels), a ring
    // and a disc for the circles, a grid for the pixel break-up.
    const icons = {
      TransitionKind.none: Icons.block,
      TransitionKind.dissolve: Icons.gradient,
      TransitionKind.fadeBlack: Icons.dark_mode,
      TransitionKind.slideLeft: Icons.arrow_back,
      TransitionKind.wipeLeft: Icons.keyboard_arrow_left,
      TransitionKind.wipeRight: Icons.keyboard_arrow_right,
      TransitionKind.slideRight: Icons.arrow_forward,
      TransitionKind.circleOpen: Icons.radio_button_unchecked,
      TransitionKind.fadeWhite: Icons.light_mode,
      TransitionKind.pixelize: Icons.grid_view,
      TransitionKind.circleClose: Icons.circle,
      TransitionKind.wipeUp: Icons.keyboard_arrow_up,
      TransitionKind.slideDown: Icons.arrow_downward,
      TransitionKind.zoomIn: Icons.zoom_in,
    };

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('transition-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Transition'),
            // The kind cards: one per transition, 3 to a row. A
            // key on the wrapper so tests can address the library.
            SizedBox(
              key: const ValueKey<String>('transition-choices'),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: 1.3,
                ),
                itemCount: TransitionKind.values.length,
                itemBuilder: (context, index) {
                  // The kind this card stands for.
                  final kind = TransitionKind.values[index];
                  return _libraryCard(
                    icon: icons[kind]!,
                    label: kind.label,
                    isSelected: kind == current,
                    accent: accent,
                    onTap: () => _state.setTransition(kind),
                  );
                },
              ),
            ),
            const SizedBox(height: 4),
            // Where the choice applies, in plain words.
            const Text('Applies between all clips'),
          ],
        ),
      ),
    );
  }

  // The Text panel: the project's one title. A text field for the
  // words (typing writes straight into the state, so what is typed is
  // what exports), then the position / size / colour / style / timing
  // choices as segmented buttons in the Size panel's style, and a
  // Clear button that empties the title (empty text = no title).
  //
  // This is the tallest panel, so its content sits in a height-capped
  // scroll view: on ordinary phones everything is visible at once,
  // and on a short screen the panel's own lower rows scroll a little
  // instead of overflowing the fixed editor column (the page itself,
  // the timeline and the tool line never move — sal's rule).
  Widget _buildTextPanel() {
    // The title currently stored on the project (the choices read it
    // directly; the field reads its controller — see the field note).
    final title = _state.project.title;
    // The most height the panel content may take: the screen minus
    // the fixed chrome around it — app bar 56, timeline 84, the
    // status line (up to 56; it grows with the system font size),
    // tool line 84, and the panel's own margin and padding 32,
    // totalling 312, as measured by the small-screen tests — with a
    // floor so it never vanishes. Every capped panel uses this same
    // maths (Text, Audio, Filters, Export).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('text-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Text'),
            // The words themselves. Every change lands in the state
            // at once, so the panel and the project can never
            // disagree. Dense, to keep this tall panel compact.
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                hintText: 'Title text',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) => _state.setTitle(
                _state.project.title.copyWith(text: value),
              ),
            ),
            const SizedBox(height: 6),
            // Position: where the title sits on the frame.
            SegmentedButton<TitlePosition>(
              segments: const [
                ButtonSegment(value: TitlePosition.top, label: Text('Top')),
                ButtonSegment(
                    value: TitlePosition.center, label: Text('Center')),
                ButtonSegment(
                    value: TitlePosition.bottom, label: Text('Bottom')),
              ],
              selected: {title.position},
              onSelectionChanged: (s) => _state.setTitle(
                _state.project.title.copyWith(position: s.first),
              ),
            ),
            const SizedBox(height: 6),
            // Size: how big the title text is drawn.
            SegmentedButton<TitleSize>(
              segments: const [
                ButtonSegment(value: TitleSize.small, label: Text('Small')),
                ButtonSegment(
                    value: TitleSize.medium, label: Text('Medium')),
                ButtonSegment(value: TitleSize.large, label: Text('Large')),
              ],
              selected: {title.size},
              onSelectionChanged: (s) => _state.setTitle(
                _state.project.title.copyWith(size: s.first),
              ),
            ),
            const SizedBox(height: 6),
            // Colour: the title's colour, labelled by name.
            SegmentedButton<TitleColor>(
              segments: const [
                ButtonSegment(value: TitleColor.white, label: Text('White')),
                ButtonSegment(
                    value: TitleColor.yellow, label: Text('Yellow')),
                ButtonSegment(value: TitleColor.red, label: Text('Red')),
                ButtonSegment(
                    value: TitleColor.cyan, label: Text('Light Blue')),
              ],
              selected: {title.color},
              onSelectionChanged: (s) => _state.setTitle(
                _state.project.title.copyWith(color: s.first),
              ),
            ),
            const SizedBox(height: 6),
            // Style: how the letters are drawn — LIVE preview
            // chips, one per style, each showing a small sample of
            // the title (the word "Title" while the field is
            // empty) rendered by the title PNG renderer in that
            // style and the currently chosen colour, so the user
            // picks by seeing. Tapping a chip stores the style.
            _TitleStylePreviews(
              renderer: _titleRenderer,
              sampleText:
                  title.text.trim().isEmpty ? 'Title' : title.text,
              color: title.color,
              selected: title.style,
              onSelected: (style) => _state.setTitle(
                _state.project.title.copyWith(style: style),
              ),
            ),
            const SizedBox(height: 6),
            // Timing: how long the title stays on screen.
            SegmentedButton<TitleTiming>(
              segments: const [
                ButtonSegment(
                    value: TitleTiming.wholeVideo,
                    label: Text('Whole video')),
                ButtonSegment(
                    value: TitleTiming.first3s, label: Text('First 3s')),
                ButtonSegment(
                    value: TitleTiming.first5s, label: Text('First 5s')),
              ],
              selected: {title.timing},
              onSelectionChanged: (s) => _state.setTitle(
                _state.project.title.copyWith(timing: s.first),
              ),
            ),
            // Clear: empty words and default choices — no title at
            // all. Greyed out when the title is already the default.
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: title.text.isEmpty &&
                        title.position == TitlePosition.top &&
                        title.size == TitleSize.medium &&
                        title.color == TitleColor.white &&
                        title.style == TitleStyle.plain &&
                        title.timing == TitleTiming.wholeVideo
                    ? null
                    : () {
                        // Empty the field as well as the state.
                        _titleController.clear();
                        _state.setTitle(const TitleSettings());
                      },
                child: const Text('Clear'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // The Sticker panel: the project's ONE sticker, in two groups —
  // the emoji grid and the graphic "Badges" (LIKE / SUBSCRIBE /
  // SHARE pills, drawn by the same PNG renderer as the title).
  // Choosing in either group replaces the other group's choice:
  // one sticker per project. Under the grids, the same position /
  // size / timing choices the title has, in the same segmented
  // style, and a Remove button that clears the sticker. A tall
  // panel, so it gets the capped scroll like the others.
  Widget _buildStickerPanel() {
    // The sticker currently stored on the project.
    final sticker = _state.project.sticker;
    // The theme accent, used to mark the chosen cell.
    final accent = Theme.of(context).colorScheme.primary;
    // The most height the panel content may take (the same maths
    // as the Text panel).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('sticker-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Sticker'),
            // The emoji group label.
            const Text(
              'Emoji',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            // The emoji grid: one tappable glyph per cell, 6 to a
            // row. The chosen one carries the accent outline (and
            // only while no badge is chosen — one sticker total).
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                childAspectRatio: 1,
              ),
              itemCount: stickerEmojiChoices.length,
              itemBuilder: (context, index) {
                // The emoji this cell stands for.
                final emoji = stickerEmojiChoices[index];
                // True when this emoji is the project's sticker.
                final isSelected =
                    sticker.badge == null && sticker.emoji == emoji;
                return InkWell(
                  onTap: () => _state.setSticker(
                    sticker.copyWith(emoji: emoji, clearBadge: true),
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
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
                    child: Center(
                      child: Text(
                        emoji,
                        style: const TextStyle(fontSize: 24),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            // The badges group label.
            const Text(
              'Badges',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            // The badge grid: one pill per badge, drawn here in the
            // badge's own colour with its words in bold white — a
            // faithful preview of the PNG the export will draw.
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 1.9,
              ),
              itemCount: StickerBadge.values.length,
              itemBuilder: (context, index) {
                // The badge this pill stands for.
                final badge = StickerBadge.values[index];
                // True when this badge is the project's sticker.
                final isSelected = sticker.badge == badge;
                return InkWell(
                  onTap: () => _state.setSticker(
                    sticker.copyWith(emoji: '', badge: badge),
                  ),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Color(badge.argb),
                      border: Border.all(
                        color: isSelected ? accent : Colors.transparent,
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Center(
                      child: Text(
                        badge.text,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
            // Position: where the sticker sits on the frame.
            SegmentedButton<TitlePosition>(
              segments: const [
                ButtonSegment(value: TitlePosition.top, label: Text('Top')),
                ButtonSegment(
                    value: TitlePosition.center, label: Text('Center')),
                ButtonSegment(
                    value: TitlePosition.bottom, label: Text('Bottom')),
              ],
              selected: {sticker.position},
              onSelectionChanged: (s) => _state.setSticker(
                _state.project.sticker.copyWith(position: s.first),
              ),
            ),
            const SizedBox(height: 6),
            // Size: how big the sticker is drawn.
            SegmentedButton<TitleSize>(
              segments: const [
                ButtonSegment(value: TitleSize.small, label: Text('Small')),
                ButtonSegment(
                    value: TitleSize.medium, label: Text('Medium')),
                ButtonSegment(value: TitleSize.large, label: Text('Large')),
              ],
              selected: {sticker.size},
              onSelectionChanged: (s) => _state.setSticker(
                _state.project.sticker.copyWith(size: s.first),
              ),
            ),
            const SizedBox(height: 6),
            // Timing: how long the sticker stays on screen.
            SegmentedButton<TitleTiming>(
              segments: const [
                ButtonSegment(
                    value: TitleTiming.wholeVideo,
                    label: Text('Whole video')),
                ButtonSegment(
                    value: TitleTiming.first3s, label: Text('First 3s')),
                ButtonSegment(
                    value: TitleTiming.first5s, label: Text('First 5s')),
              ],
              selected: {sticker.timing},
              onSelectionChanged: (s) => _state.setSticker(
                _state.project.sticker.copyWith(timing: s.first),
              ),
            ),
            // Remove: back to no sticker at all (default choices
            // too). Greyed out when there is no sticker.
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: sticker.hasSticker
                    ? () => _state.setSticker(const StickerSettings())
                    : null,
                child: const Text('Remove sticker'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // The Audio panel: the project's background music. An "Add music"
  // button picks the file (its name shows once chosen, with a Remove
  // button beside it); the Music volume slider sets how loud it
  // plays (live only while a file is chosen); and the Video sound
  // switch keeps or mutes the clips' own sound, with one plain line
  // saying what Off means. Like the Text panel, the content sits in
  // a height-capped scroll view, so the page itself never scrolls
  // (sal's rule) even on a short screen.
  Widget _buildAudioPanel() {
    // The audio choices currently stored on the project.
    final audio = _state.project.audio;
    // The most height the panel content may take: the screen minus
    // the fixed chrome around it, with a floor so it never vanishes
    // (the same maths as the Text panel).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('audio-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Audio'),
            // The music file row: the picker button when nothing is
            // chosen, otherwise the file's name with a Remove button.
            if (!audio.hasMusic)
              OutlinedButton.icon(
                onPressed: _pickMusic,
                icon: const Icon(Icons.music_note),
                label: const Text('Add music'),
              )
            else
              Row(
                children: [
                  // A note icon marks the row as the music file.
                  const Icon(Icons.music_note, size: 20),
                  const SizedBox(width: 8),
                  // The chosen file's name, cut with an ellipsis when
                  // it is longer than the row.
                  Expanded(
                    child: Text(
                      audio.musicName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // Remove: back to no music (volume/mute choices stay).
                  TextButton(
                    onPressed: () => _state.clearMusic(),
                    child: const Text('Remove'),
                  ),
                ],
              ),
            const SizedBox(height: 4),
            // Music volume: name, slider, live percentage — the
            // filter sliders' row shape. The slider only moves while
            // a music file is chosen; the drag lands in the state
            // when the finger lifts (one undo step per drag).
            Row(
              children: [
                // The control's name, fixed width so rows line up.
                const SizedBox(width: 92, child: Text('Music volume')),
                // The slider itself, taking the middle of the row.
                Expanded(
                  child: Slider(
                    value: _audioVolume.clamp(0.0, 1.0),
                    min: 0,
                    max: 1,
                    divisions: 100,
                    onChangeStart: (_) => _audioDragging = true,
                    onChanged: audio.hasMusic
                        ? (v) => setState(() => _audioVolume = v)
                        : null,
                    onChangeEnd: (v) {
                      // The drag is over BEFORE the value lands in
                      // the state, so the sync that follows may
                      // mirror it back safely.
                      _audioDragging = false;
                      _state.setMusicVolume(v);
                    },
                  ),
                ),
                // The live volume as a percentage, fixed width.
                SizedBox(
                  width: 44,
                  child: Text(
                    '${(_audioVolume * 100).round()}%',
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
            // While no song is chosen, say why the slider above is
            // greyed out — a dead control with no reason reads as a
            // bug to a first-time user.
            if (!audio.hasMusic) ...[
              const SizedBox(height: 4),
              const Text(
                'First add a song — then this slider sets how loud '
                'it plays.',
              ),
            ],
            // Video sound: the switch is ON while the clips' own
            // sound is kept, OFF while it is muted.
            Row(
              children: [
                // The control's name, taking the row's left side.
                const Expanded(child: Text('Video sound')),
                // Flipping it stores the mute choice at once.
                Switch(
                  value: !audio.originalMuted,
                  onChanged: (on) => _state.setOriginalMuted(!on),
                ),
              ],
            ),
            // What Off means, in plain words — nobody should have to
            // guess what muting the video's sound does to the export.
            const Text(
              'Off = the finished video keeps only the music '
              '(or silence if no music).',
            ),
            // Music fades: the music eases in over its first second
            // and/or out over its last second instead of starting
            // and stopping dead. The boxes only work while a music
            // file is chosen — a fade with no music would be a dead
            // control (the volume slider's lesson above). Each tile
            // sits in its own transparent Material: the panel shell
            // paints a DecoratedBox background, and a ListTile over
            // a coloured DecoratedBox loses its ink (Flutter asserts
            // on exactly that) — the Material gives the tile its own
            // surface to paint on.
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                value: audio.musicFadeIn,
                onChanged: audio.hasMusic
                    ? (v) => _state.setMusicFadeIn(v ?? false)
                    : null,
                title: const Text('Fade music in (1 second)'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                value: audio.musicFadeOut,
                onChanged: audio.hasMusic
                    ? (v) => _state.setMusicFadeOut(v ?? false)
                    : null,
                title: const Text('Fade music out (1 second)'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // The Quality panel: the export resolution choice.
  Widget _buildQualityPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panelHeader('Quality'),
        // 720p (smaller file) or 1080p (sharper) — one tap applies.
        SegmentedButton<ExportQuality>(
          segments: const [
            ButtonSegment(value: ExportQuality.p720, label: Text('720p')),
            ButtonSegment(value: ExportQuality.p1080, label: Text('1080p')),
          ],
          selected: {_state.project.quality},
          onSelectionChanged: (s) => _state.setQuality(s.first),
        ),
        const SizedBox(height: 8),
        // What the two numbers mean, in plain words — nobody should
        // need to know what the "p" stands for to choose.
        const Text('720p makes a smaller file. 1080p is sharper.'),
      ],
    );
  }

  // The Export panel: while exporting, a progress bar and percentage;
  // afterwards, the plain-words result box (green success / red real
  // error) and — once a video file exists — the big Share button.
  // Wording and behaviour are exactly v1.1.0's; only the home changed.
  //
  // The content sits in a height-capped scroll view like the other
  // tall panels: the result text is the one unbounded-height content
  // in the editor (a full ffmpeg error runs to many lines), and on a
  // short screen it could push the fixed editor column past the
  // bottom — the small-screen tests' inspection caught that.
  Widget _buildExportPanel() {
    // The most height the panel content may take (the same maths as
    // the Text panel — see its comment for the breakdown).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('export-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Export'),
            // While the render runs: bar + percentage.
            if (_exporting) ...[
              LinearProgressIndicator(value: _exportProgress),
              const SizedBox(height: 4),
              Text('Exporting… ${(_exportProgress * 100).round()}%'),
            ],
            // The result message, when there is one.
            if (_exportMessage.isNotEmpty) ...[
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
            // After an export produced a file (whether the Gallery save
            // worked or not — see _export): send it straight out.
            if (_lastExportPath != null && !_exporting) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _shareLastExport,
                  icon: const Icon(Icons.share, size: 28),
                  label: const Text(
                    'Share video',
                    style: TextStyle(fontSize: 20),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // The tool line: ONE horizontal row of big icon+label buttons, fixed
  // at the bottom of the screen, CapCut style. The row scrolls sideways
  // when the phone is too narrow for all sixteen tools at once.
  Widget _buildToolLine() {
    // The project and selection, for enabling/disabling tools.
    final project = _state.project;
    final selected = _state.selectedClip;
    // Where the selected clip sits in the timeline (for Move tools).
    final clips = project.clips;
    final index =
        selected == null ? -1 : clips.indexWhere((c) => c.id == selected.id);
    // Busy states disable the tools that would conflict with them.
    final busy = _importing || _exporting;

    return SafeArea(
      top: false,
      child: Container(
        // A top divider sets the tool line apart from the panels.
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Colors.white12)),
        ),
        height: 84,
        child: ListView(
          // A key so tests (and future tooling) can address this row
          // directly — it is the one fixed line everything hangs off.
          key: const ValueKey<String>('tool-line'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          children: [
            // Add Video: the starting tool — imports one or more clips.
            _toolButton(
              icon: _importing
                  ? const SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_circle_outline, size: 26),
              label: 'Add Video',
              onPressed: busy ? null : _addVideos,
            ),
            // Trim: opens the trim sliders panel for the selected clip.
            _toolButton(
              icon: const Icon(Icons.content_cut_outlined, size: 26),
              label: 'Trim',
              selected: _openPanel == _ToolPanel.trim,
              onPressed:
                  busy ? null : () => _togglePanel(_ToolPanel.trim),
            ),
            // Split: cuts the selected clip in the middle of its used
            // part — one tap, exactly as v1.0 behaved.
            _toolButton(
              icon: const Icon(Icons.call_split, size: 26),
              label: 'Split',
              onPressed: busy || selected == null
                  ? null
                  : () => _state.splitClip(
                        selected.id,
                        selected.effectiveDuration ~/ 2,
                      ),
            ),
            // Delete: removes the selected clip from the timeline.
            _toolButton(
              icon: const Icon(Icons.delete_outline, size: 26),
              label: 'Delete',
              onPressed: busy || selected == null
                  ? null
                  : () => _state.deleteClip(selected.id),
            ),
            // Move Left: swaps the selected clip with the one before it.
            _toolButton(
              icon: const Icon(Icons.arrow_back, size: 26),
              label: 'Move Left',
              onPressed: busy || index <= 0
                  ? null
                  : () => _state.moveClip(index, index - 1),
            ),
            // Move Right: swaps the selected clip with the one after it.
            _toolButton(
              icon: const Icon(Icons.arrow_forward, size: 26),
              label: 'Move Right',
              onPressed: busy || index < 0 || index >= clips.length - 1
                  ? null
                  : () => _state.moveClip(index, index + 1),
            ),
            // Size: opens the canvas shape panel.
            _toolButton(
              icon: const Icon(Icons.aspect_ratio, size: 26),
              label: 'Size',
              selected: _openPanel == _ToolPanel.size,
              onPressed:
                  busy ? null : () => _togglePanel(_ToolPanel.size),
            ),
            // Filters: opens the colour look panel (presets + sliders).
            _toolButton(
              icon: const Icon(Icons.tune, size: 26),
              label: 'Filters',
              selected: _openPanel == _ToolPanel.filters,
              onPressed:
                  busy ? null : () => _togglePanel(_ToolPanel.filters),
            ),
            // Effects: opens the per-clip effect cards (vignette,
            // mirror, slow zoom, ...) for the selected clip.
            _toolButton(
              icon: const Icon(Icons.auto_fix_high, size: 26),
              label: 'Effects',
              selected: _openPanel == _ToolPanel.effects,
              onPressed:
                  busy ? null : () => _togglePanel(_ToolPanel.effects),
            ),
            // Speed: opens the speed choices for the selected clip.
            _toolButton(
              icon: const Icon(Icons.speed, size: 26),
              label: 'Speed',
              selected: _openPanel == _ToolPanel.speed,
              onPressed:
                  busy ? null : () => _togglePanel(_ToolPanel.speed),
            ),
            // Transition: opens the join transition choices.
            _toolButton(
              icon: const Icon(Icons.swap_horiz, size: 26),
              label: 'Transition',
              selected: _openPanel == _ToolPanel.transition,
              onPressed:
                  busy ? null : () => _togglePanel(_ToolPanel.transition),
            ),
            // Text: opens the title editor (words + look + timing).
            _toolButton(
              icon: const Icon(Icons.text_fields, size: 26),
              label: 'Text',
              selected: _openPanel == _ToolPanel.text,
              onPressed:
                  busy ? null : () => _togglePanel(_ToolPanel.text),
            ),
            // Sticker: opens the sticker grids (emoji + badges) with
            // the sticker's position / size / timing choices.
            _toolButton(
              icon: const Icon(Icons.emoji_emotions_outlined, size: 26),
              label: 'Sticker',
              selected: _openPanel == _ToolPanel.sticker,
              onPressed:
                  busy ? null : () => _togglePanel(_ToolPanel.sticker),
            ),
            // Audio: opens the background music panel (file + volume
            // + the video-sound mute switch).
            _toolButton(
              icon: const Icon(Icons.music_note, size: 26),
              label: 'Audio',
              selected: _openPanel == _ToolPanel.audio,
              onPressed:
                  busy ? null : () => _togglePanel(_ToolPanel.audio),
            ),
            // Quality: opens the 720p/1080p panel.
            _toolButton(
              icon: const Icon(Icons.high_quality, size: 26),
              label: 'Quality',
              selected: _openPanel == _ToolPanel.quality,
              onPressed:
                  busy ? null : () => _togglePanel(_ToolPanel.quality),
            ),
            // Export: starts the render (its panel opens by itself).
            _toolButton(
              icon: const Icon(Icons.movie_creation_outlined, size: 26),
              label: 'Export',
              selected: _panelToShow() == _ToolPanel.export,
              onPressed: busy || project.isEmpty ? null : _export,
            ),
          ],
        ),
      ),
    );
  }

  // One tool-line button: a big icon over a short label, in a fixed
  // width so the row reads evenly. The open tool is marked CapCut /
  // Edits style (Wave R1): its icon sits on an accent-tinted pill and
  // its label takes the accent colour, so the user sees which panel
  // is theirs at a glance. Disabled tools keep their greyed look.
  Widget _toolButton({
    required Widget icon,
    required String label,
    required VoidCallback? onPressed,
    bool selected = false,
  }) {
    // The theme accent, used to mark the open tool.
    final accent = Theme.of(context).colorScheme.primary;
    // Foreground for this button: accent when its panel is open, dimmed
    // when disabled, plain otherwise.
    final Color fg = selected
        ? accent
        : (onPressed == null ? Colors.white38 : Colors.white);
    return SizedBox(
      width: 76,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: fg,
          padding: const EdgeInsets.symmetric(vertical: 4),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The tool's icon (or a spinner for the importing state),
            // on the accent pill while its panel is open, on nothing
            // otherwise — the pill is wide and short, like the
            // selection pills in CapCut and Edits.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: selected
                    ? accent.withValues(alpha: 0.25)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: IconTheme(data: IconThemeData(color: fg), child: icon),
            ),
            const SizedBox(height: 4),
            // The tool's name — always visible, never icon-only.
            Text(
              label,
              style: TextStyle(fontSize: 11, color: fg),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

// One timeline card (Wave R1): a filmstrip when the clip's still
// frames have been extracted, the plain name + length card until
// then — and permanently when extraction yields nothing.
//
// The card owns its frame loading: it asks the ThumbnailService for
// its clip's frames when it appears (and again when the clip's trim
// window changes, since a re-trim shows different frames), and
// swaps the icon content for the filmstrip when they arrive. The
// service caches on disk and never throws, so a failed extraction
// simply leaves the icon card in place.
class _TimelineCard extends StatefulWidget {
  const _TimelineCard({
    required this.clip,
    required this.index,
    required this.isSelected,
    required this.accent,
    required this.thumbnails,
    required this.onTap,
  });

  // The clip this card stands for.
  final Clip clip;

  // The clip's position on the timeline (shown as "1.", "2.", … on
  // the icon card).
  final int index;

  // True when this card is the selected clip (accent outline).
  final bool isSelected;

  // The theme accent, for the selection outline.
  final Color accent;

  // The frame extractor (the screen's shared service).
  final ThumbnailService thumbnails;

  // Tapping the card selects its clip.
  final VoidCallback onTap;

  @override
  State<_TimelineCard> createState() => _TimelineCardState();
}

class _TimelineCardState extends State<_TimelineCard> {
  // The extracted frames, oldest first. Null = not loaded yet (the
  // icon card shows); an empty list = extraction yielded nothing
  // (the icon card stays for good); a non-empty list = filmstrip.
  List<File>? _frames;

  // The clip + trim window the current load belongs to, so a late
  // answer for an old window never overwrites a newer card state.
  String _loadKey = '';

  // The identity of one load: the clip id plus both trim ends. A
  // re-trim replaces the Clip object but keeps the id, so the trim
  // ends are what actually change the frames.
  String _keyFor(Clip clip) =>
      '${clip.id}|${clip.trimStart.inMicroseconds}|'
      '${clip.trimEnd.inMicroseconds}';

  @override
  void initState() {
    super.initState();
    // Start pulling this clip's frames right away.
    _load();
  }

  @override
  void didUpdateWidget(_TimelineCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different clip (or the same clip re-trimmed): the frames on
    // show belong to the old window — load the new one's.
    if (_keyFor(widget.clip) != _loadKey) _load();
  }

  // Asks the service for the current clip's frames and, when they
  // arrive, swaps the card to the filmstrip (or settles it on the
  // icon card when the answer is empty).
  void _load() {
    // Remember which window this load answers for.
    final key = _keyFor(widget.clip);
    _loadKey = key;
    // Back to "not loaded yet" while the new window's frames come.
    _frames = null;
    widget.thumbnails.thumbnailsFor(widget.clip).then((files) {
      // A newer load (or a disposed card) makes this answer stale.
      if (!mounted || _loadKey != key) return;
      setState(() => _frames = files);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The frames, when the load has finished with some.
    final frames = _frames;
    // True when the filmstrip should show.
    final hasFrames = frames != null && frames.isNotEmpty;
    return InkWell(
      onTap: widget.onTap,
      child: Container(
        // Fixed card size: the strip's height, the width every card
        // has always had (frames crop to fill, however long the
        // clip is).
        width: 120,
        height: 84,
        decoration: BoxDecoration(
          color: widget.isSelected
              ? widget.accent.withValues(alpha: 0.25)
              : Colors.white10,
          border: Border.all(
            color: widget.isSelected ? widget.accent : Colors.white24,
            width: widget.isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: hasFrames
            ? _buildFilmstrip(frames)
            : _buildIconContent(),
      ),
    );
  }

  // The filmstrip: the frames laid side by side filling the whole
  // card (hairline gaps between them, like frames of film), with
  // the clip's used length on a small dark chip at the bottom-right.
  Widget _buildFilmstrip(List<File> frames) {
    return ClipRRect(
      // Just inside the card's own rounding, so the frames' corners
      // follow the card's shape.
      borderRadius: BorderRadius.circular(6),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The frames themselves, each cropped to fill its share.
          Row(
            children: [
              for (var i = 0; i < frames.length; i++) ...[
                // A hairline between neighbouring frames.
                if (i > 0) const SizedBox(width: 1),
                Expanded(
                  child: Image.file(
                    frames[i],
                    fit: BoxFit.cover,
                    // A frame file that vanished or cannot decode
                    // shows as plain dark card, never an error box.
                    errorBuilder: (_, _, _) =>
                        const ColoredBox(color: Colors.black26),
                  ),
                ),
              ],
            ],
          ),
          // The used length, bottom-right, on its dark chip so it
          // stays readable over bright frames.
          Positioned(
            right: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                formatDuration(widget.clip.effectiveDuration),
                style: const TextStyle(
                  fontSize: 11,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // The plain card (loading, or extraction yielded nothing): order
  // number + file name at the top, the used length at the bottom —
  // exactly the card the timeline has always shown.
  Widget _buildIconContent() {
    // The clip this card stands for.
    final clip = widget.clip;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Order number + file name (two lines at most).
          Text(
            '${widget.index + 1}. ${clip.fileName}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
          const Spacer(),
          // The clip's used length.
          Text(
            formatDuration(clip.effectiveDuration),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

// One tile of the Filters panel's visual preset library (the
// library wave): the selected clip's own frame with this tile's
// preset applied, the preset's name on a dark bar at the tile's
// bottom, rounded corners, and an accent outline while the preset
// is the project's applied one — the presentation from the owner's
// CapCut screenshots. The FIRST tile ("None") is special: a plain
// dark tile with a no-entry mark, and tapping it clears the grade.
//
// The tile owns its preview loading, like the timeline card owns
// its frames: it asks the FilterPreviewService when it appears
// (and again when the clip or its trim window changes), showing a
// name-only tile until the graded picture lands — and forever when
// no preview can be made (no clip, a failed render). Applying a
// preset never waits for its preview.
class _FilterPresetTile extends StatefulWidget {
  const _FilterPresetTile({
    required this.preset,
    required this.clip,
    required this.previews,
    required this.isSelected,
    required this.accent,
    required this.onTap,
  });

  // The preset this tile stands for.
  final VideoFilterPreset preset;

  // The clip whose frame the preview grades (null = no clip, so no
  // preview is possible and the tile is name-only).
  final Clip? clip;

  // The preview renderer (the screen's shared service).
  final FilterPreviewService previews;

  // True when this preset is the project's applied grade.
  final bool isSelected;

  // The theme accent, for the selection outline.
  final Color accent;

  // Tapping the tile applies (or, for None, clears) the preset.
  final VoidCallback onTap;

  @override
  State<_FilterPresetTile> createState() => _FilterPresetTileState();
}

class _FilterPresetTileState extends State<_FilterPresetTile> {
  // The rendered preview picture. Null = not loaded yet, or no
  // preview could be made — the tile shows its name-only look.
  File? _preview;

  // The clip + trim + preset the current load belongs to, so a
  // late answer for an old state never overwrites a newer tile.
  String _loadKey = '';

  // The identity of one load: the clip and both trim ends (a
  // re-trim shows a different frame) plus the preset itself.
  String _keyFor(Clip? clip) => clip == null
      ? 'noclip|${widget.preset.name}'
      : '${clip.id}|${clip.trimStart.inMicroseconds}|'
          '${clip.trimEnd.inMicroseconds}|${widget.preset.name}';

  @override
  void initState() {
    super.initState();
    // Start pulling this tile's preview right away.
    _load();
  }

  @override
  void didUpdateWidget(_FilterPresetTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different clip (or the same clip re-trimmed): the picture
    // on show belongs to the old frame — load the new one.
    if (_keyFor(widget.clip) != _loadKey) _load();
  }

  // Asks the service for the current preview and swaps it in when
  // it lands. The None tile never asks (its look is the dark tile
  // itself), and neither does a tile with no clip to grade.
  void _load() {
    // Remember which state this load answers for.
    final key = _keyFor(widget.clip);
    _loadKey = key;
    // Back to "not loaded yet" while the new preview comes.
    _preview = null;
    // The two no-preview cases settle immediately.
    final clip = widget.clip;
    if (clip == null || widget.preset == VideoFilterPreset.none) return;
    widget.previews.previewFor(clip, widget.preset).then((file) {
      // A newer load (or a disposed tile) makes this answer stale.
      if (!mounted || _loadKey != key) return;
      setState(() => _preview = file);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The preset this tile stands for.
    final preset = widget.preset;
    // The rendered preview, when one has landed.
    final preview = _preview;
    return InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          // The None tile is plain dark; the others sit on the
          // panel's neutral fill until (and unless) their picture
          // covers them.
          color: preset == VideoFilterPreset.none
              ? Colors.black38
              : Colors.white10,
          border: Border.all(
            color: widget.isSelected ? widget.accent : Colors.white24,
            width: widget.isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: ClipRRect(
          // The picture and the name bar follow the tile's rounding.
          borderRadius: BorderRadius.circular(9),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The graded frame itself, cropped to fill the tile.
              if (preview != null)
                Image.file(
                  preview,
                  fit: BoxFit.cover,
                  // A preview file that vanished or cannot decode
                  // shows as the plain tile, never an error box.
                  errorBuilder: (_, _, _) =>
                      const ColoredBox(color: Colors.white10),
                ),
              // The None tile's no-entry mark, centred.
              if (preset == VideoFilterPreset.none)
                const Center(
                  child: Icon(Icons.block, size: 30, color: Colors.white54),
                ),
              // The name bar: the preset's name on a dark strip at
              // the tile's bottom (CapCut's card presentation).
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  color: Colors.black.withValues(alpha: 0.65),
                  child: Text(
                    preset.label,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The Text panel's style choices as LIVE preview chips: one chip
// per title style, each showing a small sample of the title — the
// words being edited, or "Title" while the field is empty —
// rendered by the title PNG renderer in that style and the
// currently chosen colour. The samples re-render whenever the
// words or the colour change, so what the chip shows is what the
// export will draw. Until a sample lands (and if one fails), the
// chip shows the words as plain text — it is never blank, and
// tapping it works from the first moment.
class _TitleStylePreviews extends StatefulWidget {
  const _TitleStylePreviews({
    required this.renderer,
    required this.sampleText,
    required this.color,
    required this.selected,
    required this.onSelected,
  });

  // The PNG renderer the export itself uses.
  final TitlePngRenderer renderer;

  // The words to sample (the title's words, or "Title").
  final String sampleText;

  // The title colour the samples are drawn in.
  final TitleColor color;

  // The style currently stored on the project (outlined chip).
  final TitleStyle selected;

  // Tapping a chip chooses its style.
  final ValueChanged<TitleStyle> onSelected;

  @override
  State<_TitleStylePreviews> createState() => _TitleStylePreviewsState();
}

class _TitleStylePreviewsState extends State<_TitleStylePreviews> {
  // The rendered sample PNG path per style (absent = still
  // rendering, or the render failed and the text stand-in stays).
  final Map<TitleStyle, String> _paths = {};

  // The render inputs the current samples belong to: the words +
  // the colour. A change in either re-renders every chip.
  String _renderKey = '';

  // The identity of one round of renders.
  String get _key => '${widget.sampleText}|${widget.color.name}';

  @override
  void initState() {
    super.initState();
    // Render the first round of samples right away.
    _render();
  }

  @override
  void didUpdateWidget(_TitleStylePreviews oldWidget) {
    super.didUpdateWidget(oldWidget);
    // New words or a new colour: the samples on show are stale.
    if (_key != _renderKey) _render();
  }

  // Renders one sample per style at a small width, each into its
  // own temp file, swapping them in as they land.
  void _render() {
    // Remember which inputs this round answers for.
    final key = _key;
    _renderKey = key;
    // The old round's samples no longer apply.
    _paths.clear();
    for (final style in TitleStyle.values) {
      widget.renderer
          .render(
        settings: TitleSettings(
          text: widget.sampleText,
          color: widget.color,
          style: style,
          size: TitleSize.medium,
        ),
        exportWidth: 360,
        // One file per style + inputs, so the four renders of a
        // round never overwrite each other. (The inputs' hash only
        // needs to separate rounds within a session.)
        outputPath: '${Directory.systemTemp.path}'
            '/editor_stylechip_${style.name}_${key.hashCode}.png',
      )
          .then((path) {
        // A newer round (or a disposed panel) makes this stale.
        if (!mounted || _renderKey != key) return;
        setState(() => _paths[style] = path);
      }).catchError((Object _) {
        // A failed sample just leaves the text stand-in in place.
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // The theme accent, used to outline the chosen style's chip.
    final accent = Theme.of(context).colorScheme.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final style in TitleStyle.values) ...[
          // A gap between neighbouring chips.
          if (style != TitleStyle.values.first)
            const SizedBox(width: 8),
          // One chip per style, sharing the row evenly.
          Expanded(child: _chip(style, accent)),
        ],
      ],
    );
  }

  // One style's chip: its rendered sample (or the text stand-in)
  // over the style's name, outlined in the accent while chosen.
  Widget _chip(TitleStyle style, Color accent) {
    // True when this style is the project's chosen one.
    final isSelected = style == widget.selected;
    // This style's rendered sample, when it has landed.
    final path = _paths[style];
    return InkWell(
      onTap: () => widget.onSelected(style),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color:
              isSelected ? accent.withValues(alpha: 0.25) : Colors.white10,
          border: Border.all(
            color: isSelected ? accent : Colors.white24,
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            // The sample picture, in a fixed-height slot so the
            // chips line up whatever the style's canvas height.
            SizedBox(
              height: 34,
              child: path != null
                  ? Image.file(
                      File(path),
                      fit: BoxFit.contain,
                      // A sample that cannot decode shows the
                      // stand-in instead of an error box.
                      errorBuilder: (_, _, _) => _standIn(),
                    )
                  : _standIn(),
            ),
            const SizedBox(height: 2),
            // The style's name under its sample.
            Text(style.label, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }

  // The stand-in shown while a sample renders (and if it fails):
  // the sample words as plain bold text — the chip is never blank.
  Widget _standIn() {
    return Center(
      child: Text(
        widget.sampleText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );
  }
}
