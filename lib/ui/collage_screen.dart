// collage_screen.dart — the COLLAGE door: 2–4 photos laid into
// equal cells on one canvas, a gap between them in one flat
// colour, saved to the Gallery's Pictures/Editor album.
//
// A one-job door (Kapwing's one-job doors, KAPWING-TEARDOWN.md):
// the screen does exactly this job and nothing else. Its layout
// grammar mirrors the photo editor (the two are one family):
//   1. Header  — back button, the "Collage" title, and the
//                always-visible accent Save button top-right.
//   2. Preview — the collage itself, rendered by the collage
//                preview service (the export's own graph,
//                downscaled — so it is the truth, only smaller).
//                Until 2 photos are chosen it shows the plain
//                instruction instead.
//   3. Photos  — the chosen photos as thumbnails, each with a
//                remove ✕, and an Add tile while there is room
//                (4 at most).
//   4. Choices — the layout tiles (Side by side / Stacked /
//                Grid — Grid needs all 4 photos and says so
//                while it is out of reach), the Gap slider, and
//                the Background swatches for the gap colour.
//   5. Result  — after a save, where the collage went, and a
//                Share button.
//
// Picking: the app's image route (FilePicker, images). Where
// the platform's picker offers several photos at once they all
// land together; where it offers one, the same Add tile is
// tapped again — the flow is identical either way, and the
// screen never holds more than 4.

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/collage_command_builder.dart';
import '../engine/collage_preview_service.dart';
import '../engine/ffmpeg_runner.dart';
import '../models/collage.dart';
import '../storage/media_saver.dart';

class CollageScreen extends StatefulWidget {
  const CollageScreen({
    super.key,
    this.previewService,
    this.mediaSaver,
    this.runner,
    this.photoPicker,
    this.onClose,
  });

  // Optional preview renderer. The app uses the platform
  // default; widget tests pass a fake that hands back a canned
  // picture (or none). Null = the platform default is created.
  final CollagePreviewService? previewService;

  // Optional Gallery saver / share bridge. Tests pass one over
  // a mocked channel. Null = the real one is created.
  final MediaSaver? mediaSaver;

  // Optional ffmpeg executor for the Save render. Tests pass a
  // fake that "renders" instantly. Null = the platform default.
  final FfmpegRunner? runner;

  // Optional photo picker: answers the paths of the photos the
  // user just picked (possibly several, possibly none). Null =
  // the real FilePicker image route.
  final Future<List<String>> Function()? photoPicker;

  // Optional close action for the header's back button: the
  // shell hands one in (it pops back to the shell). Null = the
  // back button pops the navigator itself.
  final VoidCallback? onClose;

  @override
  State<CollageScreen> createState() => _CollageScreenState();
}

class _CollageScreenState extends State<CollageScreen> {
  // Engine pieces: the preview renderer (the platform default
  // unless a test handed one in), the Save render's executor,
  // the command builder, and the Gallery saver / share bridge.
  late final CollagePreviewService _previews =
      widget.previewService ?? createDefaultCollagePreviewService();
  late final FfmpegRunner _runner =
      widget.runner ?? createDefaultRunner();
  late final MediaSaver _mediaSaver = widget.mediaSaver ?? MediaSaver();
  final CollageCommandBuilder _builder = const CollageCommandBuilder();

  // The collage being made — replaced whole on every change.
  CollageSettings _settings = const CollageSettings();

  // The preview picture on show (null until the first render
  // lands, and whenever a render fails — the placeholder then
  // stays, the preview service's contract).
  File? _previewFile;

  // A counter that keeps a slow older preview from overwriting
  // a newer one's result.
  int _previewGeneration = 0;

  // Save state: busy flag, the result message (plain words
  // only), whether it is a failure, and the internal temp path
  // of the last saved collage — kept ONLY for the Share button,
  // never shown.
  bool _saving = false;
  String _saveMessage = '';
  bool _saveFailed = false;
  String? _lastSavedPath;

  // ---- picking --------------------------------------------------------

  // The real picker route: the platform's image picker, taking
  // however many photos it offers at once. Paths only — a
  // picked file without a path (a web-style pick) cannot be
  // rendered and is skipped.
  Future<List<String>> _pickWithPlatform() async {
    // The picked files (an empty list when the user cancels).
    final files = await FilePicker.pickFiles(type: FileType.image);
    return [
      for (final file in files)
        if (file.path != null) file.path!,
    ];
  }

  // The Add tile tapped: pick more photos and append them, up
  // to the 4 the collage can hold. Extra picks beyond the room
  // are simply not taken — the strip shows what the collage
  // actually holds.
  Future<void> _addPhotos() async {
    // The room left on the strip.
    final room = collageMaxPhotos - _settings.photoPaths.length;
    if (room <= 0) return;
    // The freshly picked paths.
    final picked =
        await (widget.photoPicker ?? _pickWithPlatform)();
    if (!mounted || picked.isEmpty) return;
    // Append what fits, in pick order.
    _commit(_settings.copyWith(
      photoPaths: [..._settings.photoPaths, ...picked.take(room)],
    ));
  }

  // The ✕ on a chosen photo: take it out of the collage. When
  // the Grid loses its fourth photo it stops being possible —
  // the layout falls back to Side by side in the same change,
  // so the screen never sits in a state it cannot render.
  void _removePhoto(int index) {
    // The photos without the removed one.
    final paths = [..._settings.photoPaths]..removeAt(index);
    // The layout, corrected when the grid lost its fourth.
    final layout = _settings.layout == CollageLayout.grid &&
            paths.length != collageMaxPhotos
        ? CollageLayout.sideBySide
        : _settings.layout;
    _commit(_settings.copyWith(photoPaths: paths, layout: layout));
  }

  // ---- state ----------------------------------------------------------

  // Replaces the settings and refreshes what the change
  // affects: the preview (any change can move it) — and a
  // changed collage retires the last save's result, whose
  // picture no longer matches what is on screen.
  void _commit(CollageSettings next) {
    setState(() {
      _settings = next;
      // The old save's message and Share target belong to a
      // collage that no longer exists on screen.
      _saveMessage = '';
      _saveFailed = false;
      _lastSavedPath = null;
    });
    unawaited(_refreshPreview());
  }

  // Asks the preview service for the current collage's picture
  // and shows it when it lands (only while it is still the
  // newest ask). With too few photos there is nothing to
  // render: the placeholder stays.
  Future<void> _refreshPreview() async {
    // Nothing renderable yet: no preview to ask for.
    if (!_settings.canRender) {
      setState(() => _previewFile = null);
      return;
    }
    // This ask's ticket; a newer ask invalidates it.
    final generation = ++_previewGeneration;
    // The render (the service answers null on any failure).
    final file = await _previews.previewFor(_settings);
    // A newer change (or a closed screen) makes this stale.
    if (!mounted || generation != _previewGeneration) return;
    setState(() => _previewFile = file);
  }

  // ---- saving ---------------------------------------------------------

  // The Save flow: render the collage ONCE at full size, then
  // deliver it into the Gallery's Pictures/Editor album — the
  // photo editor's own flow and wording.
  Future<void> _save() async {
    // Reset the save UI: busy, no stale message or Share target.
    setState(() {
      _saving = true;
      _saveMessage = '';
      _saveFailed = false;
      _lastSavedPath = null;
    });
    try {
      // The render target: a private temp file only the app can
      // see. It is an intermediate — the Gallery copy is the
      // real delivery.
      final outputPath = '${Directory.systemTemp.path}'
          '/editor_collage_${DateTime.now().millisecondsSinceEpoch}.jpg';
      // Build the ONE ffmpeg command for this collage.
      final args = _builder.build(settings: _settings, outputPath: outputPath);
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
      // The collage exists. Remember it for the Share button
      // (the path itself stays invisible).
      _lastSavedPath = result.outputPath;
      // Deliver it to the Gallery under a friendly dated name.
      try {
        await _mediaSaver.saveImageToGallery(
          result.outputPath,
          imageDisplayName(DateTime.now()),
        );
        if (!mounted) return;
        // Plain-words success: where the collage went — the
        // photo save's exact wording, because the album is the
        // same one.
        setState(() {
          _saving = false;
          _saveFailed = false;
          _saveMessage =
              'Saved to your Gallery — look in the album Pictures/Editor';
        });
      } catch (e) {
        // The collage WAS made but could not reach the Gallery:
        // say so with the real reason — and the Share button
        // below still lets the user send it out of the app.
        if (!mounted) return;
        setState(() {
          _saving = false;
          _saveFailed = true;
          _saveMessage =
              'Your collage was made, but it could not be saved to '
              'the Gallery:\n$e';
        });
      }
    } catch (e) {
      // Building or starting the render failed: real error,
      // plainly.
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
        _saveMessage = 'Saving failed:\n$e';
      });
    }
  }

  // The "Share collage" flow: hand the last saved collage to
  // the platform share chooser (via MediaSaver). A failure is
  // shown as a snackbar with the real reason — the result box
  // stays untouched.
  Future<void> _shareSaved() async {
    // The saved file to share (null when there is none).
    final path = _lastSavedPath;
    if (path == null) return;
    try {
      // Open the platform share sheet with the collage attached.
      await _mediaSaver.shareImage(path);
    } catch (e) {
      // Sharing failed: say why, briefly.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share the collage: $e')),
      );
    }
  }

  // ---- build ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // Back: returns to wherever this screen was pushed from
        // (the shell). Nothing here is saved until Save, so
        // leaving needs no confirmation.
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: _saving
              ? null
              : (widget.onClose ?? () => Navigator.of(context).pop()),
        ),
        // The screen's name: the job it does.
        title: const Text('Collage'),
        actions: [
          // Save, always visible at the top-right in the accent —
          // the photo header's Save button's twin. It needs a
          // renderable collage (enough photos, a layout that
          // fits them).
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              // A key so tests can press the very button.
              key: const ValueKey<String>('collage-save'),
              onPressed:
                  _saving || !_settings.canRender ? null : _save,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      // The collage column: the preview keeps the canvas's
      // shape; everything under it scrolls, so the choices are
      // reachable at any phone size.
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. The preview.
            _buildPreviewArea(),
            const SizedBox(height: 16),
            // 2. The chosen photos and the Add tile.
            _buildPhotosStrip(),
            const SizedBox(height: 20),
            // 3. The layout tiles.
            _buildLayoutTiles(),
            const SizedBox(height: 20),
            // 4. The gap slider.
            _buildGapSlider(),
            const SizedBox(height: 16),
            // 5. The background swatches.
            _buildBackgroundSwatches(),
            // 6. The save result, while a save runs or once
            // there is one.
            if (_saving || _saveMessage.isNotEmpty) ...[
              const SizedBox(height: 20),
              _buildSaveResult(),
            ],
          ],
        ),
      ),
    );
  }

  // The preview: the rendered collage in the canvas's own
  // shape. Before 2 photos (or before the first render lands)
  // it is a plain instruction in the same shape, so the screen
  // never jumps as the collage takes form.
  Widget _buildPreviewArea() {
    // The canvas shape the preview box follows.
    final canvas = collageCanvasSize(_settings.layout);
    // The empty stage's fill: the theme's faintest container
    // tone (the collage screen lives in the light shell since
    // wave 28 — the old white tint was invisible there).
    final stageFill = Theme.of(context).colorScheme.surfaceContainerLow;
    return AspectRatio(
      aspectRatio: canvas.width / canvas.height,
      child: Container(
        decoration: BoxDecoration(
          color: stageFill,
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: _previewFile != null
            ? Image.file(
                _previewFile!,
                fit: BoxFit.cover,
                // A preview file that vanished or cannot decode
                // shows as the plain box, never an error box.
                errorBuilder: (_, _, _) => ColoredBox(color: stageFill),
              )
            : Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _settings.photoPaths.length < collageMinPhotos
                        ? 'Add at least 2 photos to make a collage.'
                        : 'Making your preview…',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
      ),
    );
  }

  // The photos strip: one thumbnail per chosen photo with its
  // remove ✕, then the Add tile while there is room.
  Widget _buildPhotosStrip() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The section's label, with the count the collage holds.
        Text(
          'Photos (${_settings.photoPaths.length} of $collageMaxPhotos)',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            // The chosen photos, in cell order.
            for (var i = 0; i < _settings.photoPaths.length; i++) ...[
              _buildPhotoThumb(i),
              const SizedBox(width: 8),
            ],
            // The Add tile, while the collage has room.
            if (_settings.photoPaths.length < collageMaxPhotos)
              _buildAddTile(),
          ],
        ),
      ],
    );
  }

  // One chosen photo's thumbnail with its remove ✕.
  Widget _buildPhotoThumb(int index) {
    return Stack(
      children: [
        // The photo itself, square-cropped.
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.file(
            File(_settings.photoPaths[index]),
            width: 64,
            height: 64,
            fit: BoxFit.cover,
            // A photo that vanished shows as a plain box, never
            // an error box.
            errorBuilder: (_, _, _) => SizedBox(
              width: 64,
              height: 64,
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
              ),
            ),
          ),
        ),
        // The remove button: a small dark circle at the corner.
        Positioned(
          top: 0,
          right: 0,
          child: IconButton(
            // A key so tests can press this photo's ✕.
            key: ValueKey<String>('collage-remove-$index'),
            icon: const Icon(Icons.close, size: 14),
            tooltip: 'Remove photo',
            onPressed: () => _removePhoto(index),
            style: IconButton.styleFrom(
              backgroundColor: Colors.black54,
              foregroundColor: Colors.white,
              padding: EdgeInsets.zero,
              minimumSize: const Size(22, 22),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
      ],
    );
  }

  // The Add tile: a labelled square the photos strip ends with
  // while the collage has room for more.
  Widget _buildAddTile() {
    return InkWell(
      // A key so tests can press the very tile.
      key: const ValueKey<String>('collage-add-photo'),
      onTap: () => unawaited(_addPhotos()),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          // A dashed-look outline in the theme's ink at low
          // strength — reads on the light shell (wave 28).
          border: Border.all(
            color: Theme.of(context)
                .colorScheme
                .onSurface
                .withValues(alpha: 0.3),
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_photo_alternate_outlined),
            Text('Add', style: TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }

  // The layout tiles: one per layout. A tile is dimmed and
  // untappable while the photos cannot fill it (only the Grid
  // can be out of reach — it needs all 4); under the tiles, the
  // plain line that says why, shown while 2–3 photos are in and
  // the Grid is still out of reach.
  Widget _buildLayoutTiles() {
    // The accent the chosen tile is outlined in.
    final accent = Theme.of(context).colorScheme.primary;
    // How many photos the collage holds.
    final count = _settings.photoPaths.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The section's label.
        const Text(
          'Layout',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final layout in CollageLayout.values) ...[
              Expanded(child: _buildLayoutTile(layout, accent, count)),
              // No spacer after the last tile.
              if (layout != CollageLayout.values.last)
                const SizedBox(width: 8),
            ],
          ],
        ),
        // The Grid's honest line, while it is out of reach with
        // a collage already under way (2–3 photos).
        if (count >= collageMinPhotos && count < collageMaxPhotos) ...[
          const SizedBox(height: 8),
          const Text('Grid needs 4 photos.'),
        ],
      ],
    );
  }

  // One layout tile: its icon and name, outlined in the accent
  // while chosen, dimmed while the photos cannot fill it.
  Widget _buildLayoutTile(
    CollageLayout layout,
    Color accent,
    int count,
  ) {
    // The Grid is reachable only with all 4 photos.
    final enabled =
        layout != CollageLayout.grid || count == collageMaxPhotos;
    // True while this tile is the stored layout.
    final isSelected = _settings.layout == layout;
    // The tile's icon.
    final icon = switch (layout) {
      CollageLayout.sideBySide => Icons.view_column,
      CollageLayout.stacked => Icons.view_agenda,
      CollageLayout.grid => Icons.grid_view,
    };
    return Opacity(
      // Out of reach reads as out of reach.
      opacity: enabled ? 1 : 0.4,
      child: InkWell(
        // A key so tests can press the very tile.
        key: ValueKey<String>('collage-layout-${layout.name}'),
        onTap: enabled
            ? () => _commit(_settings.copyWith(layout: layout))
            : null,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(
              color: isSelected
                  ? accent
                  : Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.18),
              width: isSelected ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              Icon(icon, color: isSelected ? accent : null),
              const SizedBox(height: 4),
              Text(
                layout.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight:
                      isSelected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The gap slider: 0–40 pixels between the cells, with the
  // current width in words beside the label.
  Widget _buildGapSlider() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The label and the current width.
        Row(
          children: [
            const Text(
              'Gap',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            Text('${_settings.gap} px'),
          ],
        ),
        Slider(
          // A key so tests can drive the very slider.
          key: const ValueKey<String>('collage-gap-slider'),
          value: _settings.gap.toDouble(),
          min: 0,
          max: 40,
          divisions: 40,
          label: '${_settings.gap} px',
          onChanged: (value) =>
              _commit(_settings.copyWith(gap: value.round())),
        ),
      ],
    );
  }

  // The background swatches: the gap colour — the video
  // Background set plus Black, as filled circles; the chosen
  // one is outlined in the accent and checked.
  Widget _buildBackgroundSwatches() {
    // The accent the chosen swatch is outlined in.
    final accent = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The section's label.
        const Text(
          'Background',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final background in CollageBackground.values)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  // A key so tests can press the very swatch.
                  key: ValueKey<String>('collage-bg-${background.name}'),
                  onTap: () => _commit(
                      _settings.copyWith(background: background)),
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Color(background.argb),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _settings.background == background
                            ? accent
                            : Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.3),
                        width: _settings.background == background ? 3 : 1,
                      ),
                    ),
                    child: _settings.background == background
                        ? Icon(
                            Icons.check,
                            size: 18,
                            color: Color(background.argb)
                                        .computeLuminance() >
                                    0.6
                                ? Colors.black
                                : Colors.white,
                          )
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  // The save result: the busy line while saving, then where the
  // collage went (or why not), with the Share button while a
  // saved collage exists.
  Widget _buildSaveResult() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The result words (the busy state has its own line).
        if (_saving)
          const Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 8),
              Text('Saving…'),
            ],
          )
        else
          Text(
            _saveMessage,
            style: TextStyle(
              color: _saveFailed
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
          ),
        // Share, while a saved collage exists to share.
        if (_lastSavedPath != null && !_saving) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            // A key so tests can press the very button.
            key: const ValueKey<String>('collage-share'),
            onPressed: _shareSaved,
            icon: const Icon(Icons.share),
            label: const Text('Share collage'),
          ),
        ],
      ],
    );
  }
}
