// cutout_sheet.dart — the Person Cutout setup sheet (wave
// 73): the frame being cut out, the three backgrounds to
// choose from (the scene blurred, one flat colour, another
// photo), the feature's limits in plain words, and — while
// the bake runs — its real progress with a working Cancel.
//
// The sheet is a guest in both editors (the video editor's
// Trim panel and the photo editor): everything it needs is
// handed in — the frame picture, the words that differ
// between a clip and a photo (the callers compose them, so
// this file never pretends a photo is a clip), the photo
// picker for the image background, and the onApply hand-off
// that runs the bake through the caller's own service seam
// and answers null when the bake landed or the failure's
// plain words when it did not. A CANCELLED bake is not an
// error here: the sheet watches its own cancel token and
// simply closes (the caller's panel carries the
// "cancelled" line).
//
// The honesty lines live here, where the user reads them:
// the reading happens on the phone with nothing uploaded;
// the result is a NEW clip / a replaced photo (the caller
// says which); the outline's rate and read size — the
// trade that keeps the bake bounded — are printed BEFORE
// the bake starts, with their visible price (shimmer on
// fast movement), never discovered afterwards.

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../engine/cutout_service.dart';
import '../models/background_settings.dart';
import '../models/cutout_settings.dart';

/// The Person Cutout setup sheet. See the header for what
/// is handed in.
class CutoutSheet extends StatefulWidget {
  const CutoutSheet({
    super.key,
    required this.frameFile,
    required this.aspect,
    required this.introText,
    required this.limitsText,
    required this.blockedReason,
    required this.pickBackgroundImage,
    required this.onApply,
    required this.onCancelRun,
  });

  /// The frame picture the stage shows (the clip's first
  /// filmstrip frame, or the photo itself); null = a plain
  /// placeholder at the frame's shape.
  final File? frameFile;

  /// The frame's shape (width / height) for the stage.
  final double aspect;

  /// What happens, in the caller's words for its subject
  /// (a clip: a new clip is added; a photo: the photo is
  /// replaced by the cutout).
  final String introText;

  /// The limits line for THIS subject, composed by the
  /// caller from cutout_settings.dart's real numbers (its
  /// used window's length, its reading rate).
  final String limitsText;

  /// Why the bake cannot start for this subject right now
  /// (a used window past the spoken limit), or null when it
  /// can. Shown in place of an enabled Make button — the
  /// bake refuses in the same words if it is ever asked.
  final String? blockedReason;

  /// Picks the background photo (its path), or null when
  /// the user cancelled the picker.
  final Future<String?> Function() pickBackgroundImage;

  /// Runs the bake with the chosen settings, reporting
  /// progress and honouring the token. Answers null when
  /// the bake landed, or the failure's plain words.
  final Future<String?> Function(
    CutoutSettings settings,
    CutoutProgress onProgress,
    CutoutCancelToken token,
  ) onApply;

  /// Stops a running ffmpeg stage NOW (the token alone
  /// only stops the bake between stages): the caller's
  /// service cancel, wired to its Cancel button here.
  final void Function() onCancelRun;

  @override
  State<CutoutSheet> createState() => _CutoutSheetState();
}

// The sheet's state: the choice as it stands, the bake's
// progress while it runs, and the last failure's words.
class _CutoutSheetState extends State<CutoutSheet> {
  // The background choice: starts at the blurred scene,
  // the choice most cutouts want.
  CutoutSettings _settings = const CutoutSettings();

  // True while a bake runs: the choices rest, the progress
  // stands, and Cancel is the bake's brake.
  bool _busy = false;

  // The running bake's progress: its fraction and stage.
  double _progress = 0;
  String _stage = '';

  // The running bake's cancel token (created per bake).
  CutoutCancelToken? _token;

  // The last bake's refusal/failure words, '' while none.
  String _error = '';

  // Whether Make may be pressed: not while busy, not
  // while the caller blocks the start, and not with an
  // image background whose photo is not picked yet.
  bool get _canMake =>
      !_busy && widget.blockedReason == null && _settings.isComplete;

  // Picks the background photo through the caller's seam
  // and remembers it as the image background's photo.
  Future<void> _pickImage() async {
    // The pick (null when the picker was cancelled).
    final path = await widget.pickBackgroundImage();
    // Cancelled, or the sheet went away: nothing changes.
    if (path == null || !mounted) return;
    setState(() => _settings = _settings.copyWith(imagePath: path));
  }

  // The bake's Cancel: pull the token (the bake stops at
  // its next checkpoint) and stop a running ffmpeg stage
  // at once through the caller's wired cancel.
  void _cancelBake() {
    _token?.cancel();
    widget.onCancelRun();
  }

  // Make: hand the choice to the caller's flow; close when
  // the bake landed (or when it was cancelled — the panel
  // outside carries that line), stand the reason when it
  // did not.
  Future<void> _apply() async {
    // This bake's token, held for the Cancel button.
    final token = CutoutCancelToken();
    setState(() {
      _busy = true;
      _error = '';
      _progress = 0;
      _stage = 'Starting';
      _token = token;
    });
    // The bake (the caller's flow runs its service).
    final error = await widget.onApply(
      _settings,
      (fraction, stage) {
        // Progress lands only while the sheet stands.
        if (!mounted) return;
        setState(() {
          _progress = fraction;
          _stage = stage;
        });
      },
      token,
    );
    // The sheet may be gone by now.
    if (!mounted) return;
    // Landed, or cancelled by the user's own hand: the
    // sheet's work is done either way.
    if (error == null || token.isCancelled) {
      Navigator.of(context).pop();
      return;
    }
    // Refused or failed: stay open, reason standing.
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The ambient scheme: the error tone for the reason
    // line, the accent for the chosen swatch.
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      // A key so tests can find the very sheet.
      child: Padding(
        key: const ValueKey<String>('cutout-sheet'),
        padding: const EdgeInsets.all(16),
        // The content scrolls: with a blocked reason or a
        // refusal standing, the sheet's words run taller
        // than a short screen, and overflowing is not an
        // option (found by the wave-73 flow tests).
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            // The sheet's name.
            Text(
              'Person Cutout',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            // What happens, in the caller's words.
            Text(widget.introText),
            const SizedBox(height: 12),
            // The stage: the frame at its own shape, capped
            // in height so the sheet stays a sheet.
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: AspectRatio(
                  aspectRatio: widget.aspect,
                  child: Container(
                    color: Colors.black26,
                    child: widget.frameFile != null
                        ? Image.file(widget.frameFile!, fit: BoxFit.cover)
                        : const Icon(Icons.person_outline, size: 48),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // The background choice's label.
            const Text(
              'Behind the person',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            // The three backgrounds, labelled the way the
            // feature speaks of them.
            SegmentedButton<CutoutBackgroundKind>(
              segments: const [
                ButtonSegment(
                  value: CutoutBackgroundKind.blur,
                  label: Text('Blur'),
                ),
                ButtonSegment(
                  value: CutoutBackgroundKind.colour,
                  label: Text('Colour'),
                ),
                ButtonSegment(
                  value: CutoutBackgroundKind.image,
                  label: Text('Photo'),
                ),
              ],
              selected: {_settings.kind},
              onSelectionChanged: _busy
                  ? null
                  : (s) => setState(
                        () => _settings = _settings.copyWith(kind: s.first),
                      ),
            ),
            // The swatches, only while Colour is chosen (the
            // Background row's own set and drawing).
            if (_settings.kind == CutoutBackgroundKind.colour) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final colour in BackgroundColour.values)
                    _swatch(colour, scheme.primary),
                ],
              ),
            ],
            // The photo pick, only while Photo is chosen:
            // the button, and the picked photo's name (or
            // the not-yet line that keeps Make disabled).
            if (_settings.kind == CutoutBackgroundKind.image) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('cutout-pick-image'),
                onPressed: _busy ? null : _pickImage,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Choose a photo\u2026'),
              ),
              const SizedBox(height: 4),
              Text(
                _settings.imagePath != null
                    ? _settings.imagePath!.split('/').last
                    : 'No photo chosen yet \u2014 the cutout '
                        'needs one to stand behind the person.',
                style: const TextStyle(fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            // The limits, printed before the bake (see the
            // header): the caller's numbers for this subject.
            Text(
              widget.limitsText,
              style: const TextStyle(fontSize: 12),
            ),
            // The caller's block on starting (a window past
            // the limit), in the error tone.
            if (widget.blockedReason != null) ...[
              const SizedBox(height: 8),
              Text(
                widget.blockedReason!,
                style: TextStyle(color: scheme.error),
              ),
            ],
            // While the bake runs: its true progress — the
            // stage's name, the bar, the percentage — and
            // the Cancel that stops it.
            if (_busy) ...[
              const SizedBox(height: 12),
              Text('$_stage\u2026'),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text('${(_progress * 100).round()}%'),
                  const Spacer(),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('cutout-cancel'),
                    onPressed: _cancelBake,
                    icon: const Icon(Icons.close),
                    label: const Text('Cancel'),
                  ),
                ],
              ),
            ],
            // The last failure's words, standing to be read.
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_error, style: TextStyle(color: scheme.error)),
            ],
            const SizedBox(height: 12),
            // The sheet's own buttons: rest (close) and Make.
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const ValueKey<String>('cutout-make'),
                  onPressed: _canMake ? _apply : null,
                  icon: const Icon(Icons.content_cut),
                  label: const Text('Make cutout'),
                ),
              ],
            ),
            ],
          ),
        ),
      ),
    );
  }

  // One colour swatch: the Background row's drawing — a
  // filled circle, outlined in the accent while chosen,
  // with a contrast-picked check mark.
  Widget _swatch(BackgroundColour colour, Color accent) {
    // True when this swatch is the chosen colour.
    final isSelected = _settings.colour == colour;
    // The swatch's colour as a Flutter Color.
    final fill = Color(colour.argb);
    return InkWell(
      onTap: _busy
          ? null
          : () => setState(
                () => _settings = _settings.copyWith(colour: colour),
              ),
      customBorder: const CircleBorder(),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected ? accent : Colors.white38,
            width: isSelected ? 3 : 1,
          ),
        ),
        child: isSelected
            ? Icon(
                Icons.check,
                size: 18,
                color: fill.computeLuminance() > 0.6
                    ? Colors.black
                    : Colors.white,
              )
            : null,
      ),
    );
  }
}
