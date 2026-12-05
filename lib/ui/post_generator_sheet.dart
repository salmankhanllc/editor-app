// post_generator_sheet.dart — the Post Generator sheet
// (wave 74): a ready-to-post pack for a finished video,
// built from the video's OWN material — a picture card in
// one of three templates at the chosen platform's size,
// the post's words filled from the title and the video's
// captions, and hashtags counted out of those same words
// (models/post_pack.dart owns the templates and the
// counting; engine/post_image_renderer.dart draws the
// card).
//
// The sheet is a guest, like the Cutout sheet: everything
// it needs is handed in — the source material, the frame
// picture (or null when none could be read), the renderer
// behind its seam, and the save/share hands, which the
// caller wires to the app's existing media routes
// (MediaSaver's image save and share). Every word on the
// sheet is editable before anything leaves the app: the
// title field re-fills the texts the user has NOT hand-
// edited (a hand-edited platform keeps its words — the
// sheet never overwrites typing), and the card re-draws
// to match.
//
// The honesty lines live here, where the user reads them:
// with captions, the sheet says the words come from the
// title and the captions; without, it says plainly that
// the words come from the title alone — and with no frame
// to draw, it says the card stands on a plain background.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/post_image_renderer.dart';
import '../models/post_pack.dart';

/// The Post Generator sheet. See the header for what is
/// handed in.
class PostGeneratorSheet extends StatefulWidget {
  const PostGeneratorSheet({
    super.key,
    required this.source,
    required this.frameFile,
    required this.renderer,
    required this.onSaveImage,
    required this.onShareImage,
  });

  /// The material the pack is generated from: the video's
  /// title, its caption lines (empty = none), its length.
  final PostSource source;

  /// The frame picture the card draws (the first clip's
  /// first filmstrip frame); null = the card stands on
  /// the renderer's plain background.
  final File? frameFile;

  /// The card renderer, behind its seam.
  final PostImageRenderer renderer;

  /// Saves the card image through the app's media route
  /// and answers the Gallery location it landed at.
  /// Throws with the real reason when the save fails.
  final Future<String> Function(File image) onSaveImage;

  /// Opens the share sheet for the card image through
  /// the app's media route. Throws with the real reason
  /// when the sheet cannot be opened.
  final Future<void> Function(File image) onShareImage;

  @override
  State<PostGeneratorSheet> createState() => _PostGeneratorSheetState();
}

// The sheet's state: the choices as they stand, the
// per-platform texts (generated, then the user's edits on
// top), the current card render, and the outcome lines.
class _PostGeneratorSheetState extends State<PostGeneratorSheet> {
  // The platform the pack is shaped for: YouTube first —
  // its card is the thumbnail, the pack's most-used piece.
  PostPlatform _platform = PostPlatform.youtube;

  // The card's template: the Clipper box first — the
  // app's own signature heading, grown to a card.
  PostTemplate _template = PostTemplate.clipperBox;

  // The title field: starts at the video's own title.
  late final TextEditingController _titleController =
      TextEditingController(text: widget.source.title);

  // The post-text fields, one per platform, created when
  // the platform is first chosen (see _ensureController).
  final Map<PostPlatform, TextEditingController> _controllers = {};

  // The platforms whose text the user has typed in: a
  // title edit re-fills every platform EXCEPT these.
  final Set<PostPlatform> _editedPlatforms = {};

  // The card render as it stands: the file, its busy
  // flag, and its failure's words ('' while none).
  File? _previewFile;
  bool _rendering = false;
  String _renderError = '';

  // A running render's place in line: only the newest
  // render may land (a slow earlier draw must not replace
  // a newer choice's card).
  int _renderSeq = 0;

  // The title edit's debounce: the card and the texts
  // re-fill a breath after typing stops, not per letter.
  Timer? _titleDebounce;

  // A save/share in flight: the buttons rest meanwhile.
  bool _busy = false;

  // The last outcome's words ('' while none): a save's
  // location, a copy's confirmation.
  String _status = '';

  // The last save/share failure's words ('' while none).
  String _error = '';

  @override
  void initState() {
    super.initState();
    // The starting platform's text, generated up front.
    _ensureController(_platform);
    // The first card draw.
    _render();
  }

  @override
  void dispose() {
    // The debounce and every field are the sheet's own.
    _titleDebounce?.cancel();
    _titleController.dispose();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  // The material as it now stands: the title field's
  // words over the video's own transcript and length
  // (the transcript never changes — it is the video's).
  PostSource get _sourceNow => PostSource(
        title: _titleController.text,
        transcriptLines: widget.source.transcriptLines,
        durationSeconds: widget.source.durationSeconds,
      );

  // True when the title field holds words: a card and a
  // post both need a title, and the sheet never invents
  // one — an empty title rests the pack instead.
  bool get _titleOk => _titleController.text.trim().isNotEmpty;

  // Creates [platform]'s text field when it has none,
  // filled from the material as it now stands.
  void _ensureController(PostPlatform platform) {
    _controllers.putIfAbsent(
      platform,
      () => TextEditingController(
        text: buildPlatformText(platform, _sourceNow),
      ),
    );
  }

  // Draws the card for the choices as they stand. Only
  // the newest draw lands (see _renderSeq).
  Future<void> _render() async {
    // No title, no card (see _titleOk).
    if (!_titleOk) {
      setState(() {
        _previewFile = null;
        _rendering = false;
        _renderError = '';
      });
      return;
    }
    // This draw's place in line.
    final seq = ++_renderSeq;
    setState(() {
      _rendering = true;
      _renderError = '';
    });
    try {
      // The draw, through the seam.
      final file = await widget.renderer.renderCard(
        frameFile: widget.frameFile,
        template: _template,
        platform: _platform,
        title: _titleController.text.trim(),
      );
      // A newer choice superseded this draw, or the sheet
      // is gone: the file is not the preview.
      if (!mounted || seq != _renderSeq) return;
      setState(() {
        _previewFile = file;
        _rendering = false;
      });
    } catch (e) {
      // The renderer's real reason, standing to be read.
      if (!mounted || seq != _renderSeq) return;
      setState(() {
        _rendering = false;
        _renderError = e.toString();
      });
    }
  }

  // A platform choice: keep its text ready, re-draw the
  // card at the platform's size.
  void _selectPlatform(PostPlatform platform) {
    // The platform's field, generated on first sight.
    _ensureController(platform);
    setState(() {
      _platform = platform;
      _status = '';
      _error = '';
    });
    _render();
  }

  // A template choice: re-draw the card in the new look.
  void _selectTemplate(PostTemplate template) {
    setState(() => _template = template);
    _render();
  }

  // The title field changed: a breath after typing stops,
  // re-fill the texts the user has not hand-edited and
  // re-draw the card.
  void _onTitleChanged() {
    // The title's own validity is read at build time.
    setState(() {});
    _titleDebounce?.cancel();
    _titleDebounce = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      // Re-fill every generated text the user has not
      // typed over (platforms never opened generate fresh
      // when first chosen — nothing to do for them here).
      for (final entry in _controllers.entries) {
        if (_editedPlatforms.contains(entry.key)) continue;
        entry.value.text = buildPlatformText(entry.key, _sourceNow);
      }
      setState(() {});
      _render();
    });
  }

  // Save image: the current card, through the caller's
  // media hand; the location stands as the outcome.
  Future<void> _save() async {
    // The card as drawn (no card, no save).
    final file = _previewFile;
    if (file == null || _busy) return;
    setState(() {
      _busy = true;
      _status = '';
      _error = '';
    });
    try {
      // The save, and where the card landed.
      final location = await widget.onSaveImage(file);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Saved to $location';
      });
    } catch (e) {
      // The media route's real reason.
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  // Share image: the current card, through the caller's
  // media hand (the share sheet opens over this one).
  Future<void> _share() async {
    // The card as drawn (no card, no share).
    final file = _previewFile;
    if (file == null || _busy) return;
    setState(() {
      _busy = true;
      _status = '';
      _error = '';
    });
    try {
      // The share sheet opens.
      await widget.onShareImage(file);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Share sheet opened — pick where to send the picture.';
      });
    } catch (e) {
      // The media route's real reason.
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  // Copy text: the current platform's words (as edited)
  // onto the clipboard, with the confirmation naming the
  // platform they were shaped for.
  Future<void> _copy() async {
    // The current platform's text, exactly as it stands.
    final text = _controllers[_platform]!.text;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() {
      _status = 'Text copied — paste it into ${_platform.label}.';
      _error = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    // The ambient scheme: the error tone for failures.
    final scheme = Theme.of(context).colorScheme;
    // The current platform's text field (created in
    // initState / on selection — never here).
    final textController = _controllers[_platform]!;
    // The current platform's hashtags, from the material
    // as it now stands (title edits re-pick them).
    final hashtags = _titleOk
        ? platformHashtags(_platform, _sourceNow)
        : const <String>[];
    return SafeArea(
      // A key so tests can find the very sheet.
      child: Padding(
        key: const ValueKey<String>('post-generator-sheet'),
        padding: const EdgeInsets.all(16),
        // The content scrolls: choices, card, words and
        // buttons run taller than a short screen.
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The sheet's name.
              Text(
                'Post Generator',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              // What the pack is, in plain words.
              const Text(
                'A ready-to-post pack from your own video: a '
                'picture card, the post\u2019s words, and '
                'hashtags picked from your title and captions. '
                'Edit anything before you save it.',
              ),
              const SizedBox(height: 6),
              // The honesty line: where the words came from
              // (see the file header).
              Text(
                widget.source.hasTranscript
                    ? 'Words and hashtags come from your title '
                        'and this video\u2019s captions \u2014 '
                        'nothing is made up.'
                    : 'This video has no captions yet, so the '
                        'words come from your title only. Add '
                        'captions and the post can quote your '
                        'video\u2019s own lines.',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              // The title field: the pack's seed. Editing it
              // re-fills the un-edited texts and the card.
              const Text(
                'Title',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey<String>('post-gen-title'),
                controller: _titleController,
                onChanged: (_) => _onTitleChanged(),
                decoration: const InputDecoration(
                  hintText: 'Name this video',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              // An empty title rests the pack (see _titleOk):
              // the line that says what is needed.
              if (!_titleOk) ...[
                const SizedBox(height: 6),
                Text(
                  'Give your post a title first \u2014 the '
                  'card and the words are built from it.',
                  style: TextStyle(color: scheme.error),
                ),
              ],
              const SizedBox(height: 12),
              // The platform choice: the pack re-shapes —
              // card size, text template, hashtag count.
              const Text(
                'Platform',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final platform in PostPlatform.values)
                    ChoiceChip(
                      key: ValueKey<String>(
                        'post-gen-platform-${platform.name}',
                      ),
                      label: Text(platform.label),
                      selected: _platform == platform,
                      onSelected: (_) => _selectPlatform(platform),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // The card's template choice.
              const Text(
                'Card style',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final template in PostTemplate.values)
                    ChoiceChip(
                      key: ValueKey<String>(
                        'post-gen-template-${template.name}',
                      ),
                      label: Text(template.label),
                      selected: _template == template,
                      onSelected: (_) => _selectTemplate(template),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // The card preview: the render at the
              // platform's own shape, height-capped so the
              // sheet stays a sheet (a portrait cover would
              // otherwise eat the screen).
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 230),
                  child: AspectRatio(
                    key: const ValueKey<String>('post-gen-preview'),
                    aspectRatio:
                        _platform.imageWidth / _platform.imageHeight,
                    child: Container(
                      color: Colors.black26,
                      child: _previewFile != null
                          ? Image.file(_previewFile!, fit: BoxFit.cover)
                          : Center(
                              child: _rendering
                                  ? const CircularProgressIndicator()
                                  : const Icon(
                                      Icons.image_outlined,
                                      size: 40,
                                    ),
                            ),
                    ),
                  ),
                ),
              ),
              // A render failure's real words.
              if (_renderError.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  _renderError,
                  style: TextStyle(color: scheme.error),
                ),
              ],
              // No frame could be read: the card stands on
              // a plain background, said plainly.
              if (widget.frameFile == null) ...[
                const SizedBox(height: 6),
                const Text(
                  'No frame could be read from this video, so '
                  'the card stands on a plain background.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
              const SizedBox(height: 12),
              // The post's words for the chosen platform,
              // editable: typing here marks the platform
              // hand-edited (a title edit then leaves it
              // alone — see _onTitleChanged).
              const Text(
                'Post text',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey<String>('post-gen-text'),
                controller: textController,
                minLines: 4,
                maxLines: 9,
                onChanged: (_) =>
                    setState(() => _editedPlatforms.add(_platform)),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 4),
              // The words' length, counted live — the
              // number a platform's limit is judged by.
              Text(
                '${textController.text.length} characters',
                style: const TextStyle(fontSize: 12),
              ),
              // The hashtags the pack picked, standing as
              // chips (they are also in the text above;
              // here they can be read at a glance).
              if (hashtags.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Hashtags from your words',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final tag in hashtags)
                      Chip(
                        label: Text(tag),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
              // The last outcome's words (a save's
              // location, a copy's confirmation).
              if (_status.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(_status),
              ],
              // The last failure's words, standing to be read.
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(_error, style: TextStyle(color: scheme.error)),
              ],
              const SizedBox(height: 14),
              // The sheet's buttons: copy the words, share
              // the card, save the card — and rest (close).
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('post-gen-copy'),
                    onPressed: _busy || !_titleOk ? null : _copy,
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Copy text'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('post-gen-share'),
                    onPressed: _busy || _previewFile == null
                        ? null
                        : _share,
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Share image'),
                  ),
                  FilledButton.icon(
                    key: const ValueKey<String>('post-gen-save'),
                    onPressed: _busy || _previewFile == null
                        ? null
                        : _save,
                    icon: const Icon(Icons.save_alt_outlined),
                    label: const Text('Save image'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
