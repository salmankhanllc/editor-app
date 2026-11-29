// photo_editor_screen.dart — the PHOTO editor: one still photo plus
// the same look tools the video editor has, in the same professional
// style (the photo wave — the app is a photo editor too now).
//
// The layout grammar mirrors the video editor (home_screen.dart)
// exactly, because the two screens are one family:
//   1. Header       — back button, the "Photo" title, and the
//                     always-visible accent Save button at the
//                     top-right (the header Export's twin).
//   2. Preview      — flexible height; the photo with its CURRENT
//                     look: the graded picture rendered by the
//                     photo preview service (the export's own base
//                     chain, downscaled — so it is the truth, only
//                     smaller), with the title and sticker drawn
//                     over it from the very PNGs the export will
//                     overlay, at the very placements the export
//                     uses. Until the first graded render lands,
//                     the plain photo shows.
//   3. Info row     — the photo's file name and a "Change photo"
//                     button (a new photo starts a fresh edit).
//   4. Panel area   — appears while a tool is open (or while a
//                     save runs / has a result to show).
//   5. Tool line    — ONE fixed horizontal row: Filters, Text,
//                     Sticker, Size, Turn. The page never scrolls;
//                     tall panels cap their height and scroll
//                     inside, exactly like the video editor's.
//
// The edit itself is a PhotoEdit value (models/photo_edit.dart).
// Every change replaces it and auto-saves it as THE remembered
// photo edit (storage/photo_store.dart) — through the Settings
// auto-save switch, like the video projects — so leaving and
// coming back resumes where the user left off. Saving runs ONE
// ffmpeg command (engine/photo_command_builder.dart) and delivers
// the JPEG into the Gallery's Pictures/Editor album.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../account/key_value_store.dart';
import '../engine/ffmpeg_command_builder.dart';
import '../engine/ffmpeg_runner.dart';
import '../engine/photo_command_builder.dart';
import '../engine/photo_preview_service.dart';
import '../engine/title_png.dart';
import '../models/photo_edit.dart';
import '../models/sticker_settings.dart';
import '../models/title_settings.dart';
import '../models/video_filter.dart';
import '../settings/editor_defaults.dart';
import '../storage/media_saver.dart';
import '../storage/photo_store.dart';

// Reads a photo file's displayed size (pixels, camera rotation
// applied — the size every app shows it at) by decoding it with
// the platform image codec. Answers null when the file cannot be
// decoded as a picture. Shared by this screen (Change photo) and
// the app shell (the first pick), so a photo's size is measured
// the same way everywhere.
Future<Size?> decodePhotoSize(String path) async {
  try {
    // Decode one frame: its size IS the displayed size.
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final frame = await codec.getNextFrame();
      // The frame's size, as a UI Size for the callers.
      final size = Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      // The decoded pixels are not needed — only the size was.
      frame.image.dispose();
      return size;
    } finally {
      codec.dispose();
    }
  } catch (_) {
    // Not a readable picture (or it vanished): no size.
    return null;
  }
}

// Which tool panel is open above the tool line (none when null).
enum _PhotoTool { filters, text, sticker, size, turn }

class PhotoEditorScreen extends StatefulWidget {
  const PhotoEditorScreen({
    super.key,
    required this.initialEdit,
    this.keyValueStore,
    this.previewService,
    this.mediaSaver,
    this.runner,
    this.autoSaveSwitch,
    this.onClose,
  });

  // The photo edit this screen opens with (a resumed save, or a
  // fresh edit for a just-picked photo).
  final PhotoEdit initialEdit;

  // Optional string store behind the remembered photo save. The
  // app passes the real SharedPreferences-backed one; tests pass
  // an in-memory fake. Null = a real one is created.
  final KeyValueStore? keyValueStore;

  // Optional preview renderer. The app uses the platform default;
  // widget tests pass a fake that hands back a canned picture (or
  // none). Null = the platform default is created.
  final PhotoPreviewService? previewService;

  // Optional Gallery saver / share bridge. Tests pass one over a
  // mocked channel. Null = the real one is created.
  final MediaSaver? mediaSaver;

  // Optional ffmpeg executor for the Save render. Tests pass a
  // fake that "renders" instantly. Null = the platform default.
  final FfmpegRunner? runner;

  // Optional LIVE auto-save switch (see settings/editor_defaults):
  // the remembered photo save writes through it, exactly like the
  // video projects' saves. Null = always save (tests).
  final AutoSaveSwitch? autoSaveSwitch;

  // Optional close action for the header's back button: the shell
  // hands one in (it pops back to the shell). Null = the back
  // button pops the navigator itself.
  final VoidCallback? onClose;

  @override
  State<PhotoEditorScreen> createState() => _PhotoEditorScreenState();
}

class _PhotoEditorScreenState extends State<PhotoEditorScreen> {
  // The string store behind the remembered photo save: the one
  // handed in by the app (or a test's fake), otherwise the real
  // SharedPreferences-backed store.
  late final KeyValueStore _kv =
      widget.keyValueStore ?? SharedPreferencesKeyValueStore();

  // The remembered-photo store over that store.
  late final PhotoStore _photoStore = PhotoStore(_kv);

  // Engine pieces: the preview renderer (the platform default
  // unless a test handed one in), the Save render's executor, the
  // command builder, the overlay PNG drawer, and the Gallery
  // saver / share bridge.
  late final PhotoPreviewService _previews =
      widget.previewService ?? createDefaultPhotoPreviewService();
  late final FfmpegRunner _runner =
      widget.runner ?? createDefaultRunner();
  late final MediaSaver _mediaSaver = widget.mediaSaver ?? MediaSaver();
  final PhotoCommandBuilder _builder = const PhotoCommandBuilder();
  final TitlePngRenderer _pngRenderer = TitlePngRenderer();

  // The edit being worked on — replaced whole on every change.
  late PhotoEdit _edit = widget.initialEdit;

  // The title field's controller (typing writes into the edit on
  // every change, like the video Text panel).
  late final TextEditingController _titleController =
      TextEditingController(text: widget.initialEdit.title.text);

  // Which tool panel is open (null = none).
  _PhotoTool? _openTool;

  // The picture on show in the preview: the graded preview file
  // once one has landed, the plain source photo until then (and
  // whenever a render fails — the preview service answers null
  // and what is on show simply stays).
  File? _baseFile;
  // The on-show picture's pixel size (drives the preview's shape
  // and the overlay PNGs' render width).
  Size? _baseSize;

  // The overlay PNGs currently drawn over the preview, with their
  // pixel sizes (the export draws the same PNGs at full size).
  File? _titlePng;
  Size? _titlePngSize;
  File? _stickerPng;
  Size? _stickerPngSize;

  // Counters that keep a slow older refresh from overwriting a
  // newer one's results.
  int _previewGeneration = 0;
  int _overlayGeneration = 0;

  // Save state: busy flag, the result message (plain words only),
  // whether it is a failure, and the internal temp path of the
  // last saved photo — kept ONLY for the Share button, never shown.
  bool _saving = false;
  String _saveMessage = '';
  bool _saveFailed = false;
  String? _lastSavedPath;

  // Local filter slider positions (the Filters panel's drag
  // values). They start from the edit's stored look, move freely
  // while dragging, and land in the edit when the finger lifts —
  // the video Filters panel's habit, so one drag is one change.
  late double _fltBrightness = widget.initialEdit.filter.brightness;
  late double _fltContrast = widget.initialEdit.filter.contrast;
  late double _fltSaturation = widget.initialEdit.filter.saturation;
  late double _fltSharpen = widget.initialEdit.filter.sharpen;
  late double _fltWarmth = widget.initialEdit.filter.warmth;
  late double _fltIntensity = widget.initialEdit.filter.intensity * 100;

  @override
  void initState() {
    super.initState();
    // The preview starts as the plain photo itself...
    _baseFile = File(_edit.sourcePath);
    // ...with its known size when the edit carries one.
    if (_edit.sourceWidth > 0 && _edit.sourceHeight > 0) {
      _baseSize = Size(
        _edit.sourceWidth.toDouble(),
        _edit.sourceHeight.toDouble(),
      );
    } else {
      // Unknown size (an old save): measure the file itself.
      unawaited(_measureSource());
    }
    // Then the graded preview and the overlay PNGs are asked for.
    unawaited(_refreshPreview());
    unawaited(_refreshOverlays());
  }

  @override
  void dispose() {
    // The title field's controller dies with the screen.
    _titleController.dispose();
    super.dispose();
  }

  // Measures the source photo's displayed size and adopts it as
  // the preview's shape (only while nothing better has landed).
  Future<void> _measureSource() async {
    // The decoded size, or null when unreadable.
    final size = await decodePhotoSize(_edit.sourcePath);
    if (!mounted || size == null) return;
    // A graded preview may have landed meanwhile — it wins.
    if (_baseFile?.path != _edit.sourcePath) return;
    setState(() => _baseSize = size);
  }

  // ---- committing changes ---------------------------------------

  // Replaces the edit with [next], remembers it (through the
  // auto-save switch), and refreshes what the change affects: the
  // graded preview when the base picture changed, the overlay
  // PNGs when the title/sticker (or the base's width) changed.
  void _commit(
    PhotoEdit next, {
    bool baseChanged = true,
    bool overlaysChanged = true,
  }) {
    setState(() => _edit = next);
    // The remembered save, gated by the Settings switch exactly
    // like the video projects' saves. Fire-and-forget: a failed
    // write must never disturb the editing itself.
    if (widget.autoSaveSwitch?.enabled ?? true) {
      unawaited(_photoStore.save(next));
    }
    // A new base refreshes the overlays too when it lands (the
    // overlay PNGs are drawn at the base's width) — so when the
    // base is changing, the overlay refresh rides on it instead
    // of running twice.
    if (baseChanged) {
      unawaited(_refreshPreview());
    } else if (overlaysChanged) {
      unawaited(_refreshOverlays());
    }
  }

  // Commits a new filter look (preset, intensity or adjustments):
  // the base picture changes; the overlays ride on its refresh.
  void _commitFilter(FilterSettings filter) {
    _commit(_edit.copyWith(filter: filter), overlaysChanged: false);
  }

  // ---- preview + overlays ----------------------------------------

  // Asks the preview service for the current look's graded
  // picture and swaps it in when it lands; then refreshes the
  // overlay PNGs (they are drawn at the new base's width).
  Future<void> _refreshPreview() async {
    // This refresh's ticket; a newer refresh invalidates it.
    final generation = ++_previewGeneration;
    // The graded picture, or null when none could be made.
    final file = await _previews.previewFor(_edit);
    if (!mounted || generation != _previewGeneration) return;
    // No preview: what is on show stays (the plain photo, or the
    // previous graded picture).
    if (file == null) return;
    // The graded picture's own size (its shape is the truth).
    final size = await decodePhotoSize(file.path);
    if (!mounted || generation != _previewGeneration) return;
    setState(() {
      _baseFile = file;
      if (size != null) _baseSize = size;
    });
    // The overlays are drawn at the base's width — redraw them.
    unawaited(_refreshOverlays());
  }

  // (Re)draws the title and sticker PNGs at the current base
  // picture's width, so the preview's overlays sit at exactly the
  // sizes the export will draw at full width.
  Future<void> _refreshOverlays() async {
    // This refresh's ticket; a newer refresh invalidates it.
    final generation = ++_overlayGeneration;
    // The width the PNGs are drawn for (the base's pixel width;
    // without a known size there is nothing honest to draw at).
    final width = (_baseSize?.width ?? 0).round();
    if (width <= 0) return;

    // The title PNG, when the edit has a title.
    if (_edit.title.hasTitle) {
      try {
        // Drawn by the export's own renderer, at this width.
        final path = await _pngRenderer.render(
          settings: _edit.title,
          exportWidth: width,
          outputPath:
              '${Directory.systemTemp.path}/editor_photo_title.png',
        );
        // The PNG's size, for exact placement in the preview.
        final size = await decodePhotoSize(path);
        if (!mounted || generation != _overlayGeneration) return;
        setState(() {
          _titlePng = File(path);
          _titlePngSize = size;
        });
      } catch (_) {
        // A failed draw leaves no title on the preview (the
        // export would fail loudly instead — see _save).
        if (mounted && generation == _overlayGeneration) {
          setState(() => _titlePng = null);
        }
      }
    } else if (_titlePng != null) {
      setState(() => _titlePng = null);
    }

    // The sticker PNG, when the edit has a sticker: the badge
    // pill when a badge is chosen, the emoji glyph otherwise.
    final sticker = _edit.sticker;
    if (sticker.hasSticker) {
      try {
        // Drawn by the export's own renderer, at this width.
        final path = sticker.badge != null
            ? await _pngRenderer.renderBadge(
                badge: sticker.badge!,
                size: sticker.size,
                exportWidth: width,
                outputPath:
                    '${Directory.systemTemp.path}/editor_photo_sticker.png',
              )
            : await _pngRenderer.renderSticker(
                emoji: sticker.emoji,
                size: sticker.size,
                exportWidth: width,
                outputPath:
                    '${Directory.systemTemp.path}/editor_photo_sticker.png',
              );
        // The PNG's size, for exact placement in the preview.
        final size = await decodePhotoSize(path);
        if (!mounted || generation != _overlayGeneration) return;
        setState(() {
          _stickerPng = File(path);
          _stickerPngSize = size;
        });
      } catch (_) {
        // A failed draw leaves no sticker on the preview.
        if (mounted && generation == _overlayGeneration) {
          setState(() => _stickerPng = null);
        }
      }
    } else if (_stickerPng != null) {
      setState(() => _stickerPng = null);
    }
  }

  // ---- picking a different photo ----------------------------------

  // The "Change photo" flow: pick another picture, measure it,
  // and start a FRESH edit for it (a new photo never inherits the
  // old photo's look by accident).
  Future<void> _changePhoto() async {
    // file_picker with the image type (the Add Video flow's twin).
    final files = await FilePicker.pickFiles(type: FileType.image);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty || !mounted) return;
    // The one chosen file (single pick — one photo per edit).
    final path = files.first.path;
    if (path == null) return;
    // The new photo's displayed size, for the canvas maths.
    final size = await decodePhotoSize(path);
    if (!mounted) return;
    // The fresh edit: the new photo, every choice at its default.
    final fresh = PhotoEdit(
      sourcePath: path,
      sourceWidth: size?.width.round() ?? 0,
      sourceHeight: size?.height.round() ?? 0,
    );
    // The title field empties with the fresh edit, the old save
    // result goes away, the sliders re-start from the defaults,
    // and the preview restarts from the plain new photo.
    _titleController.text = '';
    _syncFilterLocals(fresh.filter);
    setState(() {
      _baseFile = File(path);
      _baseSize = size;
      _saveMessage = '';
      _saveFailed = false;
      _lastSavedPath = null;
    });
    _commit(fresh);
  }

  // Starts the local filter slider values from a stored look
  // (the panel opening, and a fresh photo's defaults).
  void _syncFilterLocals(FilterSettings look) {
    _fltBrightness = look.brightness;
    _fltContrast = look.contrast;
    _fltSaturation = look.saturation;
    _fltSharpen = look.sharpen;
    _fltWarmth = look.warmth;
    _fltIntensity = look.intensity * 100;
  }

  // ---- saving ------------------------------------------------------

  // The Save flow: draw the overlay PNGs at the export's own
  // width, build the ONE ffmpeg command, run it, then deliver the
  // JPEG into the Gallery's Pictures/Editor album. The result
  // speaks plain words only; a failure shows the REAL error text
  // (LESSONS.md rule 3), never a raw internal path.
  Future<void> _save() async {
    // Reset the save UI: busy, no stale message, and the Save
    // panel open so the user watches the result where it happens.
    setState(() {
      _saving = true;
      _saveMessage = '';
      _saveFailed = false;
      _openTool = null;
      // A new save replaces the old one — no stale Share button.
      _lastSavedPath = null;
    });

    try {
      // The export's own width: the finished photo's exact width
      // (the PNGs are drawn at it, so the title and sticker scale
      // with the frame exactly as the panels promised). Falls back
      // to the oriented source width when the size is unknown.
      final outSize = photoOutputSize(_edit);
      final exportWidth = outSize.width > 0
          ? outSize.width
          : photoOrientedSize(_edit).width > 0
              ? photoOrientedSize(_edit).width
              : 1080;

      // When the edit has a title, draw it into a PNG first — the
      // builder overlays that picture on the finished photo.
      TitleOverlay? titleOverlay;
      if (_edit.title.hasTitle) {
        final pngPath = await _pngRenderer.render(
          settings: _edit.title,
          exportWidth: exportWidth,
          outputPath:
              '${Directory.systemTemp.path}/editor_photo_title_full.png',
        );
        titleOverlay = TitleOverlay(
          pngPath: pngPath,
          position: _edit.title.position,
          timing: _edit.title.timing,
        );
      }
      // When the edit has a sticker, draw it into a PNG too — the
      // emoji glyph, or the badge pill when a badge is chosen.
      StickerOverlay? stickerOverlay;
      if (_edit.sticker.hasSticker) {
        final sticker = _edit.sticker;
        final pngPath = sticker.badge != null
            ? await _pngRenderer.renderBadge(
                badge: sticker.badge!,
                size: sticker.size,
                exportWidth: exportWidth,
                outputPath:
                    '${Directory.systemTemp.path}/editor_photo_sticker_full.png',
              )
            : await _pngRenderer.renderSticker(
                emoji: sticker.emoji,
                size: sticker.size,
                exportWidth: exportWidth,
                outputPath:
                    '${Directory.systemTemp.path}/editor_photo_sticker_full.png',
              );
        stickerOverlay = StickerOverlay(
          pngPath: pngPath,
          position: sticker.position,
          timing: sticker.timing,
        );
      }

      // The render target: a private temp file only the app can
      // see. It is an intermediate — the Gallery copy is the real
      // delivery.
      final outputPath = '${Directory.systemTemp.path}'
          '/editor_photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
      // Build the ONE ffmpeg command for this edit.
      final args = _builder.build(
        edit: _edit,
        outputPath: outputPath,
        title: titleOverlay,
        sticker: stickerOverlay,
      );
      // Run the render.
      final result = await _runner.run(args, outputPath: outputPath);
      if (!mounted) return;
      // The render itself failed: show ffmpeg's real error.
      if (!result.success) {
        setState(() {
          _saving = false;
          _saveFailed = true;
          _saveMessage = 'Saving failed:\n${result.errorMessage}';
        });
        return;
      }
      // The photo exists. Remember it for the Share button (the
      // path itself stays invisible).
      _lastSavedPath = result.outputPath;
      // Deliver it to the Gallery under a friendly dated name.
      try {
        await _mediaSaver.saveImageToGallery(
          result.outputPath,
          imageDisplayName(DateTime.now()),
        );
        if (!mounted) return;
        // Plain-words success: where the photo went, nothing more.
        setState(() {
          _saving = false;
          _saveFailed = false;
          _saveMessage =
              'Saved to your Gallery — look in the album Pictures/Editor';
        });
      } catch (e) {
        // The photo WAS made but could not reach the Gallery: say
        // so with the real reason — and the Share button below
        // still lets the user send the photo out of the app.
        if (!mounted) return;
        setState(() {
          _saving = false;
          _saveFailed = true;
          _saveMessage =
              'Your photo was made, but it could not be saved to the '
              'Gallery:\n$e';
        });
      }
    } catch (e) {
      // Building or starting the render failed: real error, plainly.
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
        _saveMessage = 'Saving failed:\n$e';
      });
    }
  }

  // The "Share photo" flow: hand the last saved photo to the
  // platform share chooser (via MediaSaver). A failure is shown as
  // a snackbar with the real reason — the result box stays untouched.
  Future<void> _shareSaved() async {
    // The saved file to share (null when there is none).
    final path = _lastSavedPath;
    if (path == null) return;
    try {
      // Open the platform share sheet with the photo attached.
      await _mediaSaver.shareImage(path);
    } catch (e) {
      // Sharing failed: say why, briefly.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share the photo: $e')),
      );
    }
  }

  // ---- panels ------------------------------------------------------

  // Opens a tool's panel, or closes it when the same tool is
  // tapped again — the video editor's one-tap-on, one-tap-off.
  void _toggleTool(_PhotoTool tool) {
    setState(() {
      _openTool = _openTool == tool ? null : tool;
      // Opening Filters: start its sliders from the stored look.
      if (_openTool == _PhotoTool.filters) {
        _syncFilterLocals(_edit.filter);
      }
      // Opening Text: load the field from the stored title.
      if (_openTool == _PhotoTool.text) {
        _titleController.text = _edit.title.text;
      }
    });
  }

  // Which panel should be visible right now: the Save panel
  // whenever a save is running or has spoken, otherwise the
  // user's open tool (possibly none).
  _PhotoTool? _panelToShow() {
    if (_saving || _saveMessage.isNotEmpty) return null;
    return _openTool;
  }

  // True when the Save panel (progress / result) should show.
  bool get _showSavePanel => _saving || _saveMessage.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // Back: returns to wherever this screen was pushed from
        // (the shell). The edit is already saved (every change
        // writes through), so leaving needs no confirmation.
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: _saving
              ? null
              : (widget.onClose ??
                  () => Navigator.of(context).pop()),
        ),
        // The screen's name: this is the photo half of the app.
        title: const Text('Photo'),
        actions: [
          // Save, always visible at the top-right in the accent —
          // the video header's Export button's twin.
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              // A key so tests can press the very button.
              key: const ValueKey<String>('photo-save'),
              onPressed: _saving ? null : _save,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      // The fixed photo-editor column: no page scrolling, ever.
      body: Column(
        children: [
          // 1. Preview (flexible — takes whatever height is left).
          Expanded(child: _buildPreviewArea()),
          // 2. The info row: the photo's name + Change photo.
          _buildInfoRow(),
          // 3. The open tool's panel, or the Save panel while a
          // save is running / has a result to show.
          if (_showSavePanel)
            _buildPanelFrame(_buildSavePanel())
          else if (_panelToShow() != null)
            _buildPanelFrame(_buildPanel(_panelToShow()!)),
          // 4. The tool line, fixed at the bottom.
          _buildToolLine(),
        ],
      ),
    );
  }

  // The preview area: the on-show picture (graded when a render
  // has landed, the plain photo until then) letterboxed into the
  // area, with the title and sticker PNGs laid over it at the
  // export's own placements.
  Widget _buildPreviewArea() {
    // The picture on show and its pixel size.
    final base = _baseFile;
    final size = _baseSize;
    return Container(
      // The preview sits on black, like the video preview.
      color: Colors.black,
      child: Center(
        child: base == null
            // No picture at all (cannot happen — the screen opens
            // with a photo): a plain icon rather than a crash.
            ? const Icon(Icons.photo_outlined,
                size: 64, color: Colors.white24)
            : (size == null || size.width <= 0 || size.height <= 0)
                // Size not measured yet: show the picture plainly;
                // the shape and overlays arrive with the measure.
                ? Image.file(
                    base,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.photo_outlined,
                      size: 64,
                      color: Colors.white24,
                    ),
                  )
                // The shaped preview: the picture fills its own
                // aspect box, and the overlays are placed over
                // exactly that box.
                : AspectRatio(
                    aspectRatio: size.width / size.height,
                    child: LayoutBuilder(
                      builder: (context, constraints) => Stack(
                        fit: StackFit.expand,
                        children: [
                          // The picture itself.
                          Image.file(
                            base,
                            fit: BoxFit.fill,
                            errorBuilder: (_, _, _) => const ColoredBox(
                              color: Colors.black,
                            ),
                          ),
                          // The title, when one is drawn.
                          if (_titlePng != null && _titlePngSize != null)
                            _overlayPositioned(
                              png: _titlePng!,
                              pngSize: _titlePngSize!,
                              position: _edit.title.position,
                              stackW: constraints.maxWidth,
                              stackH: constraints.maxHeight,
                              fullWidth: true,
                            ),
                          // The sticker, when one is drawn.
                          if (_stickerPng != null &&
                              _stickerPngSize != null)
                            _overlayPositioned(
                              png: _stickerPng!,
                              pngSize: _stickerPngSize!,
                              position: _edit.sticker.position,
                              stackW: constraints.maxWidth,
                              stackH: constraints.maxHeight,
                              fullWidth: false,
                            ),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }

  // One overlay PNG placed over the preview stack, mirroring the
  // export's placement maths: centred horizontally; its top edge
  // 6% of the frame height down for Top, centred for Center, its
  // bottom edge 6% up from the frame's bottom for Bottom. The
  // title PNG spans the whole frame width ([fullWidth]); the
  // sticker keeps its drawn share of the frame's width.
  Widget _overlayPositioned({
    required File png,
    required Size pngSize,
    required TitlePosition position,
    required double stackW,
    required double stackH,
    required bool fullWidth,
  }) {
    // The width the PNG is shown at: the whole frame for the
    // title; for the sticker, its pixel share of the base
    // picture's width, scaled to the stack.
    final baseWidth = _baseSize?.width ?? pngSize.width;
    final displayW =
        fullWidth ? stackW : stackW * (pngSize.width / baseWidth);
    // Its height follows from its own shape.
    final displayH = displayW * pngSize.height / pngSize.width;
    // Centred horizontally, like the export's overlay.
    final left = (stackW - displayW) / 2;
    // The top edge for the chosen position (the export's 6% rule).
    final top = switch (position) {
      TitlePosition.top => stackH * 0.06,
      TitlePosition.center => (stackH - displayH) / 2,
      TitlePosition.bottom => stackH - displayH - stackH * 0.06,
    };
    return Positioned(
      left: left,
      top: top,
      width: displayW,
      height: displayH,
      child: Image.file(
        png,
        fit: BoxFit.fill,
        // A PNG that cannot decode simply does not show.
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }

  // The info row under the preview: the photo's file name (never
  // the full path) and the Change photo button.
  Widget _buildInfoRow() {
    // The photo's plain file name: the last path segment, on
    // either separator (Android '/', Windows '\').
    final name =
        _edit.sourcePath.replaceAll('\\', '/').split('/').last;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          // The name, taking the row's slack.
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.7),
              ),
            ),
          ),
          // Change photo: pick a different picture (fresh edit).
          TextButton(
            onPressed: _saving ? null : _changePhoto,
            child: const Text('Change photo'),
          ),
        ],
      ),
    );
  }

  // The panel frame: the surface band every panel sits in (the
  // video editor's panel container, unchanged).
  Widget _buildPanelFrame(Widget child) {
    return Container(
      // A surface band that clearly belongs to the tool line below.
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  // A panel header row: the tool's name and a close button (the
  // Save panel's header passes no close — it closes itself when
  // the next tool opens or a new save starts).
  Widget _panelHeader(String title, {bool closable = true}) {
    return Row(
      children: [
        // The panel's title.
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        // Close: hide this panel, keep everything else as it is.
        if (closable)
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: () => setState(() => _openTool = null),
          ),
      ],
    );
  }

  // The open tool's panel content.
  Widget _buildPanel(_PhotoTool tool) {
    return switch (tool) {
      _PhotoTool.filters => _buildFiltersPanel(),
      _PhotoTool.text => _buildTextPanel(),
      _PhotoTool.sticker => _buildStickerPanel(),
      _PhotoTool.size => _buildSizePanel(),
      _PhotoTool.turn => _buildTurnPanel(),
    };
  }

  // The Filters panel: the SAME visual library as the video
  // editor's — a 3-column grid of preset tiles (each tile is this
  // photo with that preset applied, rendered by the photo preview
  // service; the first tile is None), then the Intensity slider
  // (while a preset is chosen) and the five adjustment sliders,
  // in a height-capped scroll view like the video panel's.
  Widget _buildFiltersPanel() {
    // The look currently stored on the edit (the tiles read it
    // directly; the sliders read the local drag values).
    final look = _edit.filter;
    // The theme accent, used to outline the applied preset tile.
    final accent = Theme.of(context).colorScheme.primary;
    // The most height the panel content may take: the screen
    // minus the fixed chrome, with a floor — the video panels'
    // maths, unchanged.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('photo-filters-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Filters'),
            // The preset library: one tile per grade, 3 to a row.
            // The grid itself never scrolls — the panel's capped
            // scroll view above does all the moving.
            SizedBox(
              // A key so tests can address the library directly.
              key: const ValueKey<String>('photo-filter-presets'),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  // Square tiles, like the video library's.
                  childAspectRatio: 1,
                ),
                itemCount: VideoFilterPreset.values.length,
                itemBuilder: (context, index) {
                  // The preset this tile stands for.
                  final preset = VideoFilterPreset.values[index];
                  return _PhotoFilterTile(
                    preset: preset,
                    edit: _edit,
                    previews: _previews,
                    isSelected: preset == look.preset,
                    accent: accent,
                    onTap: () {
                      if (preset == VideoFilterPreset.none) {
                        // The None tile clears the whole grade:
                        // preset AND intensity, one change.
                        _commitFilter(
                          look.copyWith(
                            preset: VideoFilterPreset.none,
                            intensity: 1,
                          ),
                        );
                        _fltIntensity = 100;
                      } else {
                        // Apply the preset (the intensity slider
                        // follows the stored value).
                        _commitFilter(look.copyWith(preset: preset));
                        _fltIntensity = _edit.filter.intensity * 100;
                      }
                    },
                  );
                },
              ),
            ),
            // Intensity: how strongly the chosen preset applies.
            // Only shown while a preset is chosen — with no preset
            // there is nothing for it to strengthen.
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
                onChangeEnd: (v) =>
                    _commitFilter(_edit.filter.copyWith(intensity: v / 100)),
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
              onChangeEnd: (v) => _commitFilter(
                  _edit.filter.copyWith(brightness: v)),
            ),
            // Contrast slider row (0.7..1.5, neutral 1).
            _filterSlider(
              label: 'Contrast',
              value: _fltContrast,
              min: FilterSettings.contrastMin,
              max: FilterSettings.contrastMax,
              divisions: 80,
              onChanged: (v) => setState(() => _fltContrast = v),
              onChangeEnd: (v) =>
                  _commitFilter(_edit.filter.copyWith(contrast: v)),
            ),
            // Saturation slider row (0..2, neutral 1).
            _filterSlider(
              label: 'Saturation',
              value: _fltSaturation,
              min: FilterSettings.saturationMin,
              max: FilterSettings.saturationMax,
              divisions: 200,
              onChanged: (v) => setState(() => _fltSaturation = v),
              onChangeEnd: (v) => _commitFilter(
                  _edit.filter.copyWith(saturation: v)),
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
                  _commitFilter(_edit.filter.copyWith(sharpen: v)),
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
              onChangeEnd: (v) =>
                  _commitFilter(_edit.filter.copyWith(warmth: v)),
            ),
            // Reset: sliders back to neutral; greyed out when they
            // already are. The preset stays.
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: look.adjustIsNeutral
                    ? null
                    : () {
                        // The stored look resets, and the local
                        // drag values follow it.
                        _commitFilter(FilterSettings(
                          preset: look.preset,
                          intensity: look.intensity,
                        ));
                        _syncFilterLocals(_edit.filter);
                      },
                child: const Text('Reset sliders'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // One filter adjustment row: the name, the slider, and the live
  // value — the video Filters panel's shared row, unchanged.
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
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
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

  // The Text panel: the photo's one title — the words, position,
  // size, colour and style, in the video Text panel's shape. (No
  // timing row: a still photo has no duration for a title to last.)
  Widget _buildTextPanel() {
    // The title currently stored on the edit.
    final title = _edit.title;
    // The capped height, the same maths as the Filters panel.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('photo-text-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Text'),
            // The words themselves. Every change lands in the edit
            // at once, so the panel and the photo never disagree.
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                hintText: 'Title text',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) => _commit(
                _edit.copyWith(
                  title: _edit.title.copyWith(text: value),
                ),
                baseChanged: false,
              ),
            ),
            const SizedBox(height: 6),
            // Position: where the title sits on the photo.
            SegmentedButton<TitlePosition>(
              segments: const [
                ButtonSegment(value: TitlePosition.top, label: Text('Top')),
                ButtonSegment(
                    value: TitlePosition.center, label: Text('Center')),
                ButtonSegment(
                    value: TitlePosition.bottom, label: Text('Bottom')),
              ],
              selected: {title.position},
              onSelectionChanged: (s) => _commit(
                _edit.copyWith(
                  title: _edit.title.copyWith(position: s.first),
                ),
                baseChanged: false,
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
              onSelectionChanged: (s) => _commit(
                _edit.copyWith(title: _edit.title.copyWith(size: s.first)),
                baseChanged: false,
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
              onSelectionChanged: (s) => _commit(
                _edit.copyWith(title: _edit.title.copyWith(color: s.first)),
                baseChanged: false,
              ),
            ),
            const SizedBox(height: 6),
            // Style: how the letters are drawn — LIVE preview
            // chips rendered by the title PNG renderer, exactly
            // like the video Text panel's.
            _PhotoTitleStylePreviews(
              renderer: _pngRenderer,
              sampleText:
                  title.text.trim().isEmpty ? 'Title' : title.text,
              color: title.color,
              selected: title.style,
              onSelected: (style) => _commit(
                _edit.copyWith(
                  title: _edit.title.copyWith(style: style),
                ),
                baseChanged: false,
              ),
            ),
            // Clear: empty words and default choices — no title.
            // Greyed out when the title is already the default.
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: title.text.isEmpty &&
                        title.position == TitlePosition.top &&
                        title.size == TitleSize.medium &&
                        title.color == TitleColor.white &&
                        title.style == TitleStyle.plain
                    ? null
                    : () {
                        // Empty the field as well as the edit.
                        _titleController.clear();
                        _commit(
                          _edit.copyWith(title: const TitleSettings()),
                          baseChanged: false,
                        );
                      },
                child: const Text('Clear'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // The Sticker panel: the photo's ONE sticker — the emoji grid
  // and the graphic Badges, then position and size, in the video
  // Sticker panel's shape. (No timing row: a still has no duration.)
  Widget _buildStickerPanel() {
    // The sticker currently stored on the edit.
    final sticker = _edit.sticker;
    // The theme accent, used to mark the chosen cell.
    final accent = Theme.of(context).colorScheme.primary;
    // The capped height, the same maths as the other panels.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('photo-sticker-panel-scroll'),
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
            // row. Choosing one replaces any badge (one sticker).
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
                // True when this emoji is the photo's sticker.
                final isSelected =
                    sticker.badge == null && sticker.emoji == emoji;
                return InkWell(
                  onTap: () => _commit(
                    _edit.copyWith(
                      sticker: sticker.copyWith(
                        emoji: emoji,
                        clearBadge: true,
                      ),
                    ),
                    baseChanged: false,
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
            // The badge grid: one pill per badge, drawn in the
            // badge's own colour — a faithful preview of the PNG
            // the save will draw.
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
                // True when this badge is the photo's sticker.
                final isSelected = sticker.badge == badge;
                return InkWell(
                  onTap: () => _commit(
                    _edit.copyWith(
                      sticker: sticker.copyWith(emoji: '', badge: badge),
                    ),
                    baseChanged: false,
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
            // Position: where the sticker sits on the photo.
            SegmentedButton<TitlePosition>(
              segments: const [
                ButtonSegment(value: TitlePosition.top, label: Text('Top')),
                ButtonSegment(
                    value: TitlePosition.center, label: Text('Center')),
                ButtonSegment(
                    value: TitlePosition.bottom, label: Text('Bottom')),
              ],
              selected: {sticker.position},
              onSelectionChanged: (s) => _commit(
                _edit.copyWith(
                  sticker: _edit.sticker.copyWith(position: s.first),
                ),
                baseChanged: false,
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
              onSelectionChanged: (s) => _commit(
                _edit.copyWith(
                  sticker: _edit.sticker.copyWith(size: s.first),
                ),
                baseChanged: false,
              ),
            ),
            // Remove: back to no sticker at all. Greyed out when
            // there is no sticker.
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: sticker.hasSticker
                    ? () => _commit(
                          _edit.copyWith(
                            sticker: const StickerSettings(),
                          ),
                          baseChanged: false,
                        )
                    : null,
                child: const Text('Remove sticker'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // The Size panel: the canvas shape choices, labelled plainly —
  // and one honest line about what a shape does (the photo is
  // cropped in the middle to fill it), plus the size the saved
  // photo will be.
  Widget _buildSizePanel() {
    // The finished photo's size, when it can be known.
    final out = photoOutputSize(_edit);
    // The capped height, the same maths as the other panels: on
    // a short screen this panel scrolls inside its cap instead of
    // pushing the screen's fixed column over its height.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Size'),
            // The five shapes, labelled the way beginners say
            // them. The compact style (smaller labels, tighter
            // padding) is what lets FIVE segments share a narrow
            // phone's width — the video panel's four fit plainly,
            // five do not (a 320-wide screen overflowed by a
            // pixel at the default size).
            SegmentedButton<PhotoCanvas>(
              style: const ButtonStyle(
                textStyle: WidgetStatePropertyAll(
                  TextStyle(fontSize: 12),
                ),
                visualDensity: VisualDensity.compact,
              ),
              // No tick on the chosen segment: with five segments
              // the tick's reserved space is what pushed the row a
              // pixel past a narrow screen's width — the filled
              // background already shows which shape is chosen.
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: PhotoCanvas.original, label: Text('Original')),
                ButtonSegment(
                    value: PhotoCanvas.square11, label: Text('1:1')),
                ButtonSegment(
                    value: PhotoCanvas.portrait45, label: Text('4:5')),
                ButtonSegment(
                    value: PhotoCanvas.portrait916, label: Text('9:16')),
                ButtonSegment(
                    value: PhotoCanvas.landscape169, label: Text('16:9')),
              ],
              selected: {_edit.canvas},
              onSelectionChanged: (s) =>
                  _commit(_edit.copyWith(canvas: s.first)),
            ),
        const SizedBox(height: 8),
        // What a shape does, in plain words: crop-to-fill,
        // centred — "Original" keeps the photo's own shape.
        const Text(
          'The photo is cropped in the middle to fit the shape. '
          '“Original” keeps the photo’s own shape.',
        ),
            // The saved size, when the photo's size is known.
            if (out.width > 0 && out.height > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Saved photo: ${out.width} × ${out.height}',
                style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.7),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // The Turn panel: quarter turns left and right, and the
  // sideways flip — small, real controls, with one plain line
  // saying how the photo currently stands.
  Widget _buildTurnPanel() {
    // How the photo stands, in plain words.
    final turned = switch (_edit.quarterTurns % 4) {
      0 => 'the way it was taken',
      1 => 'turned 90° right',
      2 => 'upside down',
      _ => 'turned 90° left',
    };
    // The capped height, the same maths as the other panels: on
    // a short screen this panel scrolls inside its cap instead of
    // pushing the screen's fixed column over its height.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Turn'),
        // The three controls, side by side, big enough to tap.
        Row(
          children: [
            // Turn left: one quarter turn counter-clockwise.
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => _commit(_edit.copyWith(
                  quarterTurns: (_edit.quarterTurns + 3) % 4,
                )),
                icon: const Icon(Icons.rotate_left),
                label: const Text('Left'),
              ),
            ),
            const SizedBox(width: 8),
            // Turn right: one quarter turn clockwise.
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => _commit(_edit.copyWith(
                  quarterTurns: (_edit.quarterTurns + 1) % 4,
                )),
                icon: const Icon(Icons.rotate_right),
                label: const Text('Right'),
              ),
            ),
            const SizedBox(width: 8),
            // Flip: mirror the photo sideways (again = back).
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () =>
                    _commit(_edit.copyWith(flipH: !_edit.flipH)),
                icon: const Icon(Icons.flip),
                label: const Text('Flip'),
              ),
            ),
              ],
            ),
            const SizedBox(height: 8),
            // The current state, in plain words.
            Text(
              'The photo is $turned${_edit.flipH ? ', flipped sideways' : ''}.',
            ),
          ],
        ),
      ),
    );
  }

  // The Save panel: while the render runs, a spinner line; after
  // it, the plain-words result box and the Share photo button —
  // the video Export panel's shape, for photos.
  Widget _buildSavePanel() {
    // The capped height, the same maths as the other panels.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Save', closable: false),
            // While the render runs: a bar + the word.
            if (_saving) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 4),
              const Text('Saving…'),
            ],
            // The result message, when there is one.
            if (_saveMessage.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _saveFailed
                      ? Colors.red.withValues(alpha: 0.15)
                      : Colors.green.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(_saveMessage),
              ),
            ],
            // After a save produced a photo (whether the Gallery
            // save worked or not): send it straight out.
            if (_lastSavedPath != null && !_saving) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _shareSaved,
                  icon: const Icon(Icons.share, size: 28),
                  label: const Text(
                    'Share photo',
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

  // The tool line: ONE horizontal row of big icon+label buttons,
  // fixed at the bottom — the video editor's tool line, with the
  // photo tools.
  Widget _buildToolLine() {
    // Busy (saving) disables the tools.
    final busy = _saving;
    return SafeArea(
      top: false,
      child: Container(
        // A top divider sets the tool line apart from the panels.
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Colors.white12)),
        ),
        height: 84,
        child: ListView(
          // A key so tests can address this row directly.
          key: const ValueKey<String>('photo-tool-line'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          children: [
            // Filters: the colour look (presets + sliders).
            _toolButton(
              icon: const Icon(Icons.tune, size: 26),
              label: 'Filters',
              selected: _openTool == _PhotoTool.filters,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.filters),
            ),
            // Text: the title editor (words + look).
            _toolButton(
              icon: const Icon(Icons.text_fields, size: 26),
              label: 'Text',
              selected: _openTool == _PhotoTool.text,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.text),
            ),
            // Sticker: the emoji + badge grids.
            _toolButton(
              icon: const Icon(Icons.emoji_emotions_outlined, size: 26),
              label: 'Sticker',
              selected: _openTool == _PhotoTool.sticker,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.sticker),
            ),
            // Size: the canvas shape choices.
            _toolButton(
              icon: const Icon(Icons.aspect_ratio, size: 26),
              label: 'Size',
              selected: _openTool == _PhotoTool.size,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.size),
            ),
            // Turn: quarter turns + the sideways flip.
            _toolButton(
              icon: const Icon(Icons.rotate_right, size: 26),
              label: 'Turn',
              selected: _openTool == _PhotoTool.turn,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.turn),
            ),
          ],
        ),
      ),
    );
  }

  // One tool-line button: a big icon over a short label, in a
  // fixed width so the row reads evenly — the video editor's tool
  // button, unchanged (the open tool's icon sits on an accent pill
  // and its label takes the accent).
  Widget _toolButton({
    required Widget icon,
    required String label,
    required VoidCallback? onPressed,
    bool selected = false,
  }) {
    // The theme accent, used to mark the open tool.
    final accent = Theme.of(context).colorScheme.primary;
    // Foreground for this button: accent when its panel is open,
    // dimmed when disabled, plain otherwise.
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
            // The tool's icon, on the accent pill while its panel
            // is open, on nothing otherwise.
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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

// One Filters-panel preset tile for the photo editor: this photo
// with the tile's preset applied (rendered by the photo preview
// service), the preset's name on a bar at the tile's bottom, and
// an accent outline on the applied one — the video Filters tile's
// presentation, unchanged. The None tile is the plain dark tile
// with the no-entry mark and never asks for a render.
class _PhotoFilterTile extends StatefulWidget {
  const _PhotoFilterTile({
    required this.preset,
    required this.edit,
    required this.previews,
    required this.isSelected,
    required this.accent,
    required this.onTap,
  });

  // The preset this tile stands for.
  final VideoFilterPreset preset;

  // The photo edit whose picture the preview grades (the tile
  // renders it with THIS tile's preset laid over its look).
  final PhotoEdit edit;

  // The preview renderer (the screen's shared service).
  final PhotoPreviewService previews;

  // True when this preset is the edit's applied grade.
  final bool isSelected;

  // The theme accent, for the selection outline.
  final Color accent;

  // Tapping the tile applies (or, for None, clears) the preset.
  final VoidCallback onTap;

  @override
  State<_PhotoFilterTile> createState() => _PhotoFilterTileState();
}

class _PhotoFilterTileState extends State<_PhotoFilterTile> {
  // The rendered preview picture. Null = not loaded yet, or no
  // preview could be made — the tile shows its name-only look.
  File? _preview;

  // The edit identity the current load belongs to, so a late
  // answer for an old state never overwrites a newer tile.
  String _loadKey = '';

  // The identity of one load: everything about the edit that
  // changes the tile's picture (the photo, its shape and turns,
  // and this tile's preset).
  String _keyFor(PhotoEdit edit) =>
      '${edit.sourcePath}|${edit.canvas.name}|${edit.quarterTurns}|'
      '${edit.flipH}|${widget.preset.name}';

  @override
  void initState() {
    super.initState();
    // Start pulling this tile's preview right away.
    _load();
  }

  @override
  void didUpdateWidget(_PhotoFilterTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different photo (or the same photo re-shaped/re-turned):
    // the picture on show belongs to the old state — load the new.
    if (_keyFor(widget.edit) != _loadKey) _load();
  }

  // Asks the service for this tile's preview: the photo graded
  // with THIS preset (at full strength, without the hand
  // adjustments — the tile sells the preset, like the video
  // tiles). The None tile never asks.
  void _load() {
    // Remember which state this load answers for.
    final key = _keyFor(widget.edit);
    _loadKey = key;
    // Back to "not loaded yet" while the new preview comes.
    _preview = null;
    // The None tile settles immediately (its look is the tile).
    if (widget.preset == VideoFilterPreset.none) return;
    // The tile's own preview edit: the photo as it stands, with
    // this preset as its whole look.
    final tileEdit = widget.edit.copyWith(
      filter: FilterSettings(preset: widget.preset),
    );
    widget.previews.previewFor(tileEdit).then((file) {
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
          // panel's neutral fill until their picture covers them.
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
              // The graded photo itself, cropped to fill the tile.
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
              // the tile's bottom.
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

// The Text panel's style choices as LIVE preview chips — the
// video Text panel's widget, unchanged in behaviour: one chip per
// title style, each showing a small sample of the title (the words
// being edited, or "Title" while the field is empty) rendered by
// the title PNG renderer in that style and the currently chosen
// colour. Until a sample lands (and if one fails), the chip shows
// the words as plain text — it is never blank.
class _PhotoTitleStylePreviews extends StatefulWidget {
  const _PhotoTitleStylePreviews({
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

  // The style currently stored on the edit (outlined chip).
  final TitleStyle selected;

  // Tapping a chip chooses its style.
  final ValueChanged<TitleStyle> onSelected;

  @override
  State<_PhotoTitleStylePreviews> createState() =>
      _PhotoTitleStylePreviewsState();
}

class _PhotoTitleStylePreviewsState extends State<_PhotoTitleStylePreviews> {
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
  void didUpdateWidget(_PhotoTitleStylePreviews oldWidget) {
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
            '/editor_photo_stylechip_${style.name}_${key.hashCode}.png',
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
    // True when this style is the edit's chosen one.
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
