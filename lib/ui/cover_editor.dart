// cover_editor.dart — WAVE 87: the Cover Maker's
// screen. It opens over one video — a finished clip
// from the Make Clips results, or a downloaded video
// from its home — and makes that video's cover: the
// user picks a frame (a few frames grabbed across the
// video, plus a slider that scrubs to any second),
// the cover title starts as the video's (or the
// moment's) own title and can be edited, and the
// composed 1080x1920 PNG — the frame wearing the
// title in the standing style's or the brand kit's
// look — can be saved to the Gallery or shared.
//
// The preview IS the composed PNG (the editor
// recomposes it whenever the frame or the title
// changes), so what the user sees is exactly what
// Save delivers — never a mock-up of it. The screen
// says plainly what a cover is here: the video's own
// picture with its title on it. No person cutout, no
// AI persona — those are not things this app does.

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../engine/cover_service.dart';
import '../storage/brand_store.dart';

/// The Cover Maker screen. See the file header for
/// what is handed in.
class CoverEditor extends StatefulWidget {
  const CoverEditor({
    super.key,
    required this.videoPath,
    required this.videoDuration,
    required this.defaultTitle,
    required this.accentArgb,
    this.brandKit,
    required this.coverService,
  });

  /// The video the cover is made from: a finished
  /// clip's file, or a downloaded video's.
  final String videoPath;

  /// The video's length: the frame choices and the
  /// scrub slider span exactly it.
  final Duration videoDuration;

  /// The title the field starts with (the caller's
  /// defaulting: the moment's own title, then the
  /// video's — see coverDefaultTitle).
  final String defaultTitle;

  /// The accent the cover's bar wears: the look in
  /// force where the editor was opened from (the
  /// kit's colour over the style's — see
  /// coverAccentArgb).
  final int accentArgb;

  /// The user's My Brand kit, when the opening home
  /// stands on it: its logo rides the cover in its own
  /// placing. Null = no kit pieces on this cover.
  final BrandKit? brandKit;

  /// The working half, behind its seam (a fake in
  /// tests, the platform service in the app).
  final CoverService coverService;

  @override
  State<CoverEditor> createState() => _CoverEditorState();
}

class _CoverEditorState extends State<CoverEditor> {
  // The title field: starts with the handed-in default
  // (the video's own words — the field is an edit, not
  // an invention).
  late final TextEditingController _titleController;

  // The frame choices offered across the video (the
  // service's spread), computed once from its length.
  late final List<Duration> _choices;

  // The choice frames as they land, by choice index
  // (a missing entry = still grabbing, or the grab
  // failed — the tile then shows its placeholder).
  final Map<int, String> _choiceFrames = {};

  // The second the cover's frame is taken from, as the
  // slider speaks it. Starts on the first choice.
  late double _atSeconds;

  // Which choice stands picked (null once the slider
  // has moved away from every choice).
  int? _pickedChoice = 0;

  // The composed cover's path (null until the first
  // compose lands, and while a recompose runs the OLD
  // cover stays standing under the spinner).
  String? _coverPath;

  // True while a compose runs.
  bool _composing = false;

  // True while a save runs.
  bool _saving = false;

  // The outcome line under the buttons ('' = nothing
  // to say yet): a save's Gallery location, or a
  // failure's own words.
  String _note = '';

  // The title field's debounce: an edit recomposes the
  // cover a breath after the typing pauses, so the
  // preview keeps up without a compose per keystroke.
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.defaultTitle);
    // The choices and the opening position (the first
    // choice — a tenth into the video, past any black
    // opening frame).
    _choices = coverFrameChoices(widget.videoDuration);
    _atSeconds = _choices.first.inMilliseconds / 1000;
    // The choice strip's pictures, and the first cover.
    unawaited(_grabChoices());
    unawaited(_compose());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _titleController.dispose();
    super.dispose();
  }

  // Grabs the choice frames, small (the strip is a
  // picker, not the cover): each lands on its tile as
  // it arrives; a grab that fails leaves the tile's
  // placeholder — the choice itself still works (the
  // compose grabs its own frame, full size).
  Future<void> _grabChoices() async {
    for (var i = 0; i < _choices.length; i++) {
      try {
        final path = await widget.coverService.grabFrame(
          videoPath: widget.videoPath,
          at: _choices[i],
          maxLongSide: 360,
        );
        if (!mounted) return;
        setState(() => _choiceFrames[i] = path);
      } catch (_) {
        // The placeholder stands on this tile.
      }
    }
  }

  // Composes the cover as it now stands: the frame at
  // the standing second, the field's title, the
  // standing look. The old cover stays on screen while
  // the new one draws; a failure names itself on the
  // note line and the old cover (if any) stays.
  Future<void> _compose() async {
    if (_composing) return;
    setState(() => _composing = true);
    try {
      final path = await widget.coverService.composeCover(
        videoPath: widget.videoPath,
        at: Duration(milliseconds: (_atSeconds * 1000).round()),
        title: _titleController.text,
        accentArgb: widget.accentArgb,
        brandKit: widget.brandKit,
      );
      if (!mounted) return;
      setState(() {
        _coverPath = path;
        _composing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _composing = false;
        _note = 'That cover could not be made: $e';
      });
    }
  }

  // A choice tile tapped: the cover's second becomes
  // the choice's, and the cover recomposes.
  void _pickChoice(int index) {
    setState(() {
      _pickedChoice = index;
      _atSeconds = _choices[index].inMilliseconds / 1000;
    });
    unawaited(_compose());
  }

  // The title field changed: recompose after a breath
  // (see _debounce).
  void _titleChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 700),
      () => unawaited(_compose()),
    );
  }

  // The Save button: the composed PNG into the
  // Gallery; the saver's own location line answers.
  Future<void> _save() async {
    final path = _coverPath;
    if (path == null || _saving) return;
    setState(() => _saving = true);
    try {
      final location = await widget.coverService.saveCover(path);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _note = 'Saved to your Gallery ($location).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _note = 'That save did not happen: $e';
      });
    }
  }

  // The Share button: the composed PNG out through
  // the share sheet.
  Future<void> _share() async {
    final path = _coverPath;
    if (path == null) return;
    try {
      await widget.coverService.shareCover(path);
    } catch (e) {
      if (!mounted) return;
      setState(() => _note = 'That share did not happen: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    // The ambient scheme, for the tiles and marks.
    final scheme = Theme.of(context).colorScheme;
    // The video's length in seconds (the slider's far
    // end; a video under a second still gets a range).
    final totalSeconds =
        (widget.videoDuration.inMilliseconds / 1000).clamp(0.1, 1e9);
    return Scaffold(
      appBar: AppBar(title: const Text('Make a cover')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // What a cover is here, in plain words —
            // the honest version, printed before
            // anything is made.
            Text(
              'A cover is this video\u2019s own picture '
              'with its title on it, in your style\u2019s '
              'colours. It is made on this phone — '
              'nothing is uploaded.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 16),
            // The preview: the composed cover itself,
            // tall, centred — with the composing spinner
            // standing over it while a recompose runs.
            Center(
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: Container(
                  key: const ValueKey<String>('cover-preview'),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // The composed PNG, once one stands.
                      if (_coverPath != null)
                        Image.file(
                          File(_coverPath!),
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              const Center(
                            child: Icon(Icons.image_outlined, size: 40),
                          ),
                        )
                      else
                        const Center(
                          child: Icon(Icons.image_outlined, size: 40),
                        ),
                      // The composing mark.
                      if (_composing)
                        const Center(child: CircularProgressIndicator()),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            // The frame picking: the grabbed choices,
            // then the scrub slider for every other
            // second.
            const Text(
              'Pick the picture',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i < _choices.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _buildChoiceTile(context, i),
                ],
              ],
            ),
            const SizedBox(height: 8),
            // The scrub slider: any second of the video
            // can be the cover's frame; releasing it
            // recomposes.
            Slider(
              key: const ValueKey<String>('cover-slider'),
              value: _atSeconds.clamp(0, totalSeconds),
              min: 0,
              max: totalSeconds,
              onChanged: (value) {
                setState(() {
                  _atSeconds = value;
                  // The slider's second is its own —
                  // no choice stands picked now.
                  _pickedChoice = null;
                });
              },
              onChangeEnd: (_) => unawaited(_compose()),
            ),
            // Where the slider stands, in plain clock
            // words.
            Text(
              'Frame at ${_clockText(Duration(milliseconds: (_atSeconds * 1000).round()))}'
              ' of ${_clockText(widget.videoDuration)}',
              key: const ValueKey<String>('cover-position'),
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 16),
            // The title field: the video's own title,
            // editable — what is typed is what the
            // cover wears.
            TextField(
              key: const ValueKey<String>('cover-title-field'),
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Cover title',
                hintText: 'The words the cover wears',
              ),
              onChanged: _titleChanged,
              onSubmitted: (_) => unawaited(_compose()),
            ),
            const SizedBox(height: 20),
            // Save: the cover into the Gallery.
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey<String>('cover-save'),
                onPressed:
                    _coverPath == null || _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : const Text('Save cover to Gallery'),
              ),
            ),
            const SizedBox(height: 8),
            // Share: the cover out to another app.
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                key: const ValueKey<String>('cover-share'),
                onPressed: _coverPath == null ? null : _share,
                child: const Text('Share'),
              ),
            ),
            // The outcome line, when a save or a failure
            // has spoken.
            if (_note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                _note,
                key: const ValueKey<String>('cover-note'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // One frame-choice tile: the grabbed frame (or its
  // placeholder), wearing the accent ring while it
  // stands picked.
  Widget _buildChoiceTile(BuildContext context, int index) {
    // The grabbed frame's path (null while grabbing /
    // on failure).
    final frame = _choiceFrames[index];
    // Whether this choice stands picked.
    final picked = _pickedChoice == index;
    return GestureDetector(
      key: ValueKey<String>('cover-choice-$index'),
      onTap: () => _pickChoice(index),
      child: Container(
        width: 54,
        height: 96,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: picked
                ? Color(widget.accentArgb)
                : Theme.of(context).colorScheme.outlineVariant,
            width: picked ? 3 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: frame == null
            ? Container(
                color:
                    Theme.of(context).colorScheme.surfaceContainerHighest,
                child: const Icon(Icons.movie_outlined, size: 20),
              )
            : Image.file(
                File(frame),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  color:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.movie_outlined, size: 20),
                ),
              ),
      ),
    );
  }
}

// A position inside the video as a clock: "0:07" —
// whole seconds, minutes unpadded (the sheet's own
// length shape, restated for this screen).
String _clockText(Duration d) {
  // The length in whole seconds, rounded.
  final totalSeconds = (d.inMilliseconds / 1000).round();
  // Whole minutes, and the seconds left over.
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
