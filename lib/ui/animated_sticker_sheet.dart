// animated_sticker_sheet.dart — the Animated Stickers
// sheet (wave 78): the app's own sticker studio, opened
// from the Sticker panel. It is a GUEST in the home
// screen (the sheets' rule here): handed the sticker
// service, the playhead moment, the project's shape and
// placements, and three callbacks — onAdd (place a new
// sticker: one undo step in the editor state), onUpdate
// (replace one placement: one undo step) and onRemove —
// it keeps NO editor state of its own. Its one piece of
// local state beyond the draft controls is a MIRROR of
// the placements list, so adds and edits show at once
// (a modal sheet does not rebuild when the screen behind
// it changes state; the mirror is updated by the same
// calls that update the real state, from the values the
// callbacks hand back).
//
// What the sheet offers, and the bar it was built to
// (sal's standing order — better than the big apps'
// sticker packs, not a copy of them):
//   * YOUR WORDS: type anything and watch it animate —
//     five motion styles (Pop, Slide up, Wiggle,
//     Typewriter, Stamp) in five colourways, drawn in the
//     app's own title type. The big apps sell fixed packs;
//     these are made from the user's own words, in
//     seconds, on the phone.
//   * PICTURES: a shelf of drawn graphics (arrow, circling
//     highlight, star burst, heart, NEW / WOW / LOOK
//     badges, a ringing bell) — every one drawn by the
//     app's own painter, no downloaded art, no licence to
//     worry about, no watermark, nothing paywalled.
//   * PLACEMENT: a live stage in the project's own shape
//     plays the animation; drag the sticker to its spot
//     (or tap a preset), size it with a slider, and place
//     it at the playhead. Placed stickers are listed and
//     managed at the sheet's foot — select one to move,
//     resize, re-time or redraw it, or remove it.
// The preview on the stage is drawn by the SAME painter
// that renders the export's sticker file
// (engine/sticker_painter.dart), so what plays here is
// what the export bakes in — the sheet says so, plainly,
// under the stage.

import 'package:material_ui/material_ui.dart';

import '../engine/animated_sticker_service.dart';
import '../engine/sticker_painter.dart';
import '../models/placed_sticker.dart';

// The Animated Stickers sheet itself (see the header).
class AnimatedStickerSheet extends StatefulWidget {
  // The service that renders a sticker and copies it for
  // the project (the app's own, or a test's fake).
  final AnimatedStickerService service;

  // The playhead moment on the project's timeline: where
  // a new sticker lands, and where "Move to playhead"
  // moves a selected one.
  final Duration playhead;

  // The project's whole length (the playhead's pinning
  // and the placements' "at" labels read against it).
  final Duration projectDuration;

  // The project frame's shape (width / height): the stage
  // is drawn in it, so a spot picked here is the spot the
  // export uses.
  final double frameAspect;

  // The placements as the sheet opens (the mirror's seed).
  final List<PlacedSticker> stickers;

  // Places a new sticker: the state pins it, sorts it in
  // and commits it as ONE undo step, and answers the
  // placement as stored (the sheet mirrors exactly that).
  final PlacedSticker Function({
    required AnimatedStickerSpec spec,
    required String placedPath,
    required StickerPositionPreset position,
    required double? freeX,
    required double? freeY,
    required int sizePercent,
  }) onAdd;

  // Replaces one placement (same id) with an edited one:
  // ONE undo step in the state.
  final void Function(PlacedSticker updated) onUpdate;

  // Removes one placement by id: ONE undo step.
  final void Function(String stickerId) onRemove;

  const AnimatedStickerSheet({
    super.key,
    required this.service,
    required this.playhead,
    required this.projectDuration,
    required this.frameAspect,
    required this.stickers,
    required this.onAdd,
    required this.onUpdate,
    required this.onRemove,
  });

  @override
  State<AnimatedStickerSheet> createState() =>
      _AnimatedStickerSheetState();
}

class _AnimatedStickerSheetState extends State<AnimatedStickerSheet>
    with SingleTickerProviderStateMixin {
  // The placements mirror (see the header): seeded from
  // the widget, then kept in step by this sheet's own
  // add/update/remove calls.
  late List<PlacedSticker> _stickers;

  // The words field's controller (the draft's words).
  final TextEditingController _wordsController =
      TextEditingController();

  // Which shelf the draft is composing from: 0 = your
  // words, 1 = pictures.
  int _shelf = 0;

  // The draft's text style (Your words shelf).
  TextStickerStyle _textStyle = TextStickerStyle.pop;

  // The draft's graphic (Pictures shelf).
  GraphicStickerKind _graphic = GraphicStickerKind.arrow;

  // The draft's colourway (both shelves).
  StickerColourway _colourway = StickerColourway.yellow;

  // The draft's position preset (used when no free centre
  // is set).
  StickerPositionPreset _position = StickerPositionPreset.center;

  // The draft's dragged free centre (fractions of the
  // frame), or null while a preset rules.
  double? _freeX;
  double? _freeY;

  // The draft's size, as a percentage of the frame width.
  double _sizePercent = PlacedSticker.defaultSizePercent.toDouble();

  // The selected placement's length as the timing slider
  // shows it (seconds): the slider needs a value it can
  // move before the lift applies the edit (the size
  // slider's local-value habit).
  double _durationSeconds =
      PlacedSticker.defaultDuration.inMilliseconds / 1000;

  // The placement being edited, by id — null while
  // composing a new sticker.
  String? _selectedId;

  // True while a render/copy is in flight (the Add/Update
  // button shows its spinner and refuses a second tap).
  bool _busy = false;

  // The outcome line under the button: what just happened,
  // or the real reason it could not (never a bare
  // "failed" — the lessons' rule).
  String? _outcome;
  bool _outcomeIsError = false;

  // The stage preview's clock: loops the current spec's
  // loop for as long as the sheet is open.
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    // The mirror's seed.
    _stickers = [...widget.stickers];
    // The preview clock, started on the default spec's
    // loop (build keeps its length matched to the draft).
    _anim = AnimationController(
      vsync: this,
      duration: StickerPainter.loopDuration(_currentSpec()),
    )..repeat();
  }

  @override
  void dispose() {
    // The sheet's own resources go with it.
    _anim.dispose();
    _wordsController.dispose();
    super.dispose();
  }

  // The spec the draft controls currently describe.
  AnimatedStickerSpec _currentSpec() {
    return _shelf == 0
        ? AnimatedStickerSpec.textOf(
            _wordsController.text,
            _textStyle,
            _colourway,
          )
        : AnimatedStickerSpec.graphicOf(_graphic, _colourway);
  }

  // The selected placement, or null in compose mode.
  PlacedSticker? get _selected {
    for (final sticker in _stickers) {
      if (sticker.id == _selectedId) return sticker;
    }
    return null;
  }

  // Sets the outcome line (the _say habit from the sound
  // sheet).
  void _say(String words, {bool error = false}) {
    setState(() {
      _outcome = words;
      _outcomeIsError = error;
    });
  }

  // A moment as clock text (0:03), for the labels.
  String _clockText(Duration moment) {
    // Whole seconds, split into minutes and seconds.
    final total = moment.inSeconds;
    final minutes = total ~/ 60;
    final seconds = total % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  // Loads a placement into the draft controls for editing
  // (its words/style or graphic, colourway, spot and
  // size), so the stage shows exactly that sticker.
  void _select(PlacedSticker sticker) {
    setState(() {
      _selectedId = sticker.id;
      // The shelf the sticker came from.
      _shelf = sticker.spec.kind == AnimatedStickerKind.text ? 0 : 1;
      _wordsController.text = sticker.spec.text;
      _textStyle = sticker.spec.style;
      _graphic = sticker.spec.graphic;
      _colourway = sticker.spec.colourway;
      _position = sticker.position;
      _freeX = sticker.freeX;
      _freeY = sticker.freeY;
      _sizePercent = sticker.sizePercent.toDouble();
      // The timing slider starts at the placement's own
      // length (pinned to the slider's range for display;
      // the placement keeps a longer length until the
      // slider is actually moved).
      _durationSeconds =
          (sticker.duration.inMilliseconds / 1000).clamp(1, 10).toDouble();
      _outcome = null;
    });
  }

  // Leaves edit mode: back to composing a new sticker.
  void _composeNew() {
    setState(() {
      _selectedId = null;
      _outcome = null;
    });
  }

  // Folds an edited placement into the mirror (the real
  // state was already updated by the onUpdate call this
  // follows).
  void _mirrorUpdate(PlacedSticker updated) {
    setState(() {
      _stickers = [
        for (final sticker in _stickers)
          if (sticker.id == updated.id) updated else sticker,
      ]..sort((a, b) => a.at.compareTo(b.at));
    });
  }

  // Applies a placement edit to the selected sticker at
  // once (spot, size, length and start edits need no
  // re-render): through onUpdate (one undo step) and into
  // the mirror.
  void _applyEdit(PlacedSticker updated) {
    widget.onUpdate(updated);
    _mirrorUpdate(updated);
  }

  // A position preset tap: rules the draft's spot; with a
  // placement selected it applies at once.
  void _pickPreset(StickerPositionPreset preset) {
    setState(() {
      _position = preset;
      _freeX = null;
      _freeY = null;
    });
    // The selected placement follows at once.
    final selected = _selected;
    if (selected != null) {
      _applyEdit(
        selected.copyWith(position: preset, clearFreePlace: true),
      );
    }
  }

  // The stage drag's landing: the dragged centre becomes
  // the draft's free centre; with a placement selected it
  // applies at once (a drag is ONE edit — it commits on
  // the lift, not on every move).
  void _dragLanded() {
    // The selected placement follows at once.
    final selected = _selected;
    if (selected != null && _freeX != null && _freeY != null) {
      _applyEdit(
        selected.copyWith(freeX: _freeX, freeY: _freeY),
      );
    }
  }

  // The Add / Update button: render the draft's sticker,
  // copy it for the project, then place it (compose mode)
  // or redraw the selected placement with it (edit mode).
  // A failure names its real reason and places nothing.
  Future<void> _addOrUpdate() async {
    // A second tap while one is in flight does nothing.
    if (_busy) return;
    // The spec being placed.
    final spec = _currentSpec();
    // Words mode with no words: say so before any work.
    if (spec.kind == AnimatedStickerKind.text &&
        StickerPainter.displayText(spec).isEmpty) {
      _say('Type your words first.', error: true);
      return;
    }
    setState(() {
      _busy = true;
      _outcome = null;
    });
    try {
      // The render (cached by the service), then the
      // placement's own copy of it.
      final rendered = await widget.service.ensureRendered(spec);
      final placedPath = await widget.service.copyForProject(rendered);
      if (!mounted) return;
      // Edit mode: the selected placement is redrawn with
      // the new file and the draft's spot and size.
      final selected = _selected;
      if (selected != null) {
        final updated = selected.copyWith(
          spec: spec,
          renderPath: placedPath,
          position: _position,
          sizePercent: _sizePercent.round(),
          freeX: _freeX,
          freeY: _freeY,
          clearFreePlace: _freeX == null,
        );
        widget.onUpdate(updated);
        _mirrorUpdate(updated);
        _say('${spec.displayName} redrawn.');
      } else {
        // Compose mode: a new placement at the playhead,
        // with the draft's spot and size.
        final placed = widget.onAdd(
          spec: spec,
          placedPath: placedPath,
          position: _position,
          freeX: _freeX,
          freeY: _freeY,
          sizePercent: _sizePercent.round(),
        );
        setState(() {
          _stickers = [..._stickers, placed]
            ..sort((a, b) => a.at.compareTo(b.at));
        });
        _say(
          '${placed.spec.displayName} added at '
          '${_clockText(placed.at)}.',
        );
      }
    } catch (e) {
      // The real reason, never a bare "failed".
      if (mounted) _say('Could not make the sticker: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Removes a placement (one undo step through onRemove)
  // and its mirror row; removing the selected one returns
  // the sheet to compose mode.
  void _remove(PlacedSticker sticker) {
    widget.onRemove(sticker.id);
    setState(() {
      _stickers = [
        for (final s in _stickers)
          if (s.id != sticker.id) s,
      ];
      if (_selectedId == sticker.id) _selectedId = null;
    });
    _say('${sticker.spec.displayName} removed.');
  }

  @override
  Widget build(BuildContext context) {
    // The sheet's height: nearly the whole screen — a
    // studio is worked in, not peeked at (the sound
    // sheet's sizing).
    final height = MediaQuery.sizeOf(context).height * 0.88;
    // The draft's spec and its loop, read once per build:
    // the preview clock's length follows the draft (a
    // Typewriter loop is longer than a Pop).
    final spec = _currentSpec();
    final loop = StickerPainter.loopDuration(spec);
    if (_anim.duration != loop) {
      _anim.duration = loop;
      if (!_anim.isAnimating) _anim.repeat();
    }
    // Whether a placement is being edited.
    final selected = _selected;
    return SizedBox(
      // A key so tests can address the sheet directly.
      key: const ValueKey<String>('animated-sticker-sheet'),
      height: height,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The header: the studio's name and its close.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
              child: Row(
                children: [
                  // The studio's name.
                  const Expanded(
                    child: Text(
                      'Animated stickers',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  // Close: back to the Sticker panel.
                  IconButton(
                    key: const ValueKey<String>(
                      'animated-sticker-close',
                    ),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            // What these stickers are, in one honest line:
            // drawn by the app itself from the user's own
            // words and a shelf of its own graphics —
            // nothing downloaded, nothing watermarked,
            // nothing behind a paywall.
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Stickers the app draws itself — your own '
                'words, animated, or a picture from the '
                'shelf. Nothing is downloaded, nothing is '
                'watermarked, and every sticker is free.',
              ),
            ),
            // The stage: the live preview in the project's
            // own shape, in a FIXED band under the header —
            // deliberately NOT inside the scroll area below,
            // so a drag on the stage moves the sticker
            // instead of scrolling the sheet (the two would
            // fight over the same finger, and the scroll
            // would win).
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: SizedBox(
                // The band's height: a third of the sheet —
                // room for a portrait frame's stage without
                // eating the controls.
                height: height * 0.32,
                child: Center(child: _buildStage(context, spec)),
              ),
            ),
            const SizedBox(height: 6),
            // What the stage is, plainly: the same drawing
            // the export bakes in.
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Live preview — this is the animation the '
                'export will bake in. Drag the sticker to '
                'its spot.',
                style: TextStyle(fontSize: 12),
              ),
            ),
            // The controls scroll (the shelves are tall);
            // the placed list rides at the foot, always
            // visible.
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The two shelves.
                    _buildShelfSwitch(context),
                    const SizedBox(height: 10),
                    // The open shelf's controls.
                    if (_shelf == 0)
                      _buildWordsShelf(context)
                    else
                      _buildPicturesShelf(context),
                    const SizedBox(height: 12),
                    // The colourways (both shelves share
                    // them).
                    _buildColourways(context),
                    const SizedBox(height: 12),
                    // The spot: presets, and the size.
                    _buildPlacementControls(context),
                    // The selected placement's timing
                    // controls (edit mode only).
                    if (selected != null) ...[
                      const SizedBox(height: 12),
                      _buildTimingControls(context, selected),
                    ],
                    const SizedBox(height: 14),
                    // The Add / Update button.
                    _buildAddButton(context, selected),
                    // The outcome line, when there is one.
                    if (_outcome != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _outcome!,
                        style: TextStyle(
                          color: _outcomeIsError
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
            // The placed stickers, managed at the foot.
            _buildPlacedList(context),
          ],
        ),
      ),
    );
  }

  // The stage: a dark stand-in for the video, in the
  // project's own shape, with the draft sticker playing
  // its loop at the draft's spot and size. A tap or drag
  // moves the sticker's centre there.
  Widget _buildStage(BuildContext context, AnimatedStickerSpec spec) {
    // The draft's centre (the free centre when dragged,
    // the preset's otherwise) and the sticker's drawn
    // shape at the canonical render width.
    final cx = _freeX ?? _position.centerX;
    final cy = _freeY ?? _position.centerY;
    final measured = StickerPainter.measure(
      spec,
      // The canonical render width (the sticker service's
      // own): only the SHAPE is read here, so any width
      // would do — the render's keeps one source of truth.
      480,
    );
    return AspectRatio(
      // The project's own shape, so a spot picked here is
      // the spot the export uses. A square-ish fallback
      // guards a degenerate aspect.
      aspectRatio: widget.frameAspect > 0 ? widget.frameAspect : 1,
      child: Container(
        // The stage's frame: a dark ground (the video's
        // stand-in) with a hairline edge.
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // The stage's size and the sticker's drawn
              // size on it.
              final stageW = constraints.maxWidth;
              final stageH = constraints.maxHeight;
              final w = stageW * _sizePercent / 100;
              final h = w * measured.height / measured.width;
              // Moves the draft's centre to a stage point
              // (tap or drag), pinned inside the frame's
              // safe margin.
              void placeAt(Offset local) {
                setState(() {
                  _freeX = (local.dx / stageW).clamp(0.05, 0.95);
                  _freeY = (local.dy / stageH).clamp(0.05, 0.95);
                });
              }

              return GestureDetector(
                key: const ValueKey<String>('sticker-stage'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) => placeAt(details.localPosition),
                onPanUpdate: (details) =>
                    placeAt(details.localPosition),
                onPanEnd: (_) => _dragLanded(),
                child: Stack(
                  children: [
                    // Empty words draw nothing: the stage
                    // says what to do instead of showing a
                    // blank box.
                    if (spec.kind == AnimatedStickerKind.text &&
                        StickerPainter.displayText(spec).isEmpty)
                      const Center(
                        child: Text(
                          'Type your words below',
                          style: TextStyle(color: Colors.white54),
                        ),
                      ),
                    // The sticker itself, playing: the SAME
                    // painter the export's render uses, at
                    // the clock's moment.
                    Positioned(
                      left: cx * stageW - w / 2,
                      top: cy * stageH - h / 2,
                      width: w,
                      height: h,
                      child: AnimatedBuilder(
                        animation: _anim,
                        builder: (context, _) => CustomPaint(
                          key: const ValueKey<String>(
                            'sticker-stage-preview',
                          ),
                          painter: _StickerPreviewPainter(
                            spec: spec,
                            t: _anim.value,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // The shelf switch: Your words / Pictures.
  Widget _buildShelfSwitch(BuildContext context) {
    return Row(
      children: [
        // Your words: the text stickers.
        ChoiceChip(
          key: const ValueKey<String>('sticker-shelf-words'),
          label: const Text('Your words'),
          selected: _shelf == 0,
          onSelected: (_) => setState(() => _shelf = 0),
        ),
        const SizedBox(width: 8),
        // Pictures: the drawn graphics shelf.
        ChoiceChip(
          key: const ValueKey<String>('sticker-shelf-pictures'),
          label: const Text('Pictures'),
          selected: _shelf == 1,
          onSelected: (_) => setState(() => _shelf = 1),
        ),
        // Edit mode's way back to composing.
        if (_selectedId != null) ...[
          const Spacer(),
          TextButton(
            key: const ValueKey<String>('sticker-compose-new'),
            onPressed: _composeNew,
            child: const Text('New sticker'),
          ),
        ],
      ],
    );
  }

  // The Your words shelf: the words field and the five
  // motion styles, each with its one-line character.
  Widget _buildWordsShelf(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The words themselves (the painter uppercases
        // them for the ringed title look; the field keeps
        // what the user typed).
        TextField(
          key: const ValueKey<String>('sticker-words-field'),
          controller: _wordsController,
          maxLength: 24,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Your words',
            hintText: 'e.g. WAIT FOR IT',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 4),
        // The styles, as chips.
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final style in TextStickerStyle.values)
              ChoiceChip(
                key: ValueKey<String>('sticker-style-${style.name}'),
                label: Text(style.label),
                selected: _textStyle == style,
                onSelected: (_) => setState(() => _textStyle = style),
              ),
          ],
        ),
        const SizedBox(height: 4),
        // The chosen style's character, in one line.
        Text(
          _textStyle.blurb,
          style: const TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  // The Pictures shelf: the drawn graphics as a grid of
  // live-drawn tiles (the painter again — the tile IS the
  // sticker, at a held moment).
  Widget _buildPicturesShelf(BuildContext context) {
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 0.82,
      children: [
        for (final graphic in GraphicStickerKind.values)
          _graphicTile(context, graphic),
      ],
    );
  }

  // One graphic's tile: its drawing on a dark ground (the
  // colours are made for video) and its name.
  Widget _graphicTile(
    BuildContext context,
    GraphicStickerKind graphic,
  ) {
    // The tile's spec, in the draft's colourway, so the
    // shelf shows the colours currently chosen.
    final tileSpec = AnimatedStickerSpec.graphicOf(graphic, _colourway);
    // Whether this tile is the draft's graphic.
    final chosen = _graphic == graphic;
    return InkWell(
      key: ValueKey<String>('sticker-graphic-${graphic.name}'),
      onTap: () => setState(() => _graphic = graphic),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: chosen
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.outlineVariant,
            width: chosen ? 2 : 1,
          ),
        ),
        padding: const EdgeInsets.all(4),
        child: Column(
          children: [
            // The drawing itself, held mid-motion.
            Expanded(
              child: CustomPaint(
                painter: _StickerPreviewPainter(
                  spec: tileSpec,
                  t: 0.45,
                ),
                size: Size.infinite,
              ),
            ),
            // Its name.
            Text(
              graphic.label,
              style: const TextStyle(
                fontSize: 11,
                color: Colors.white,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  // The colourways: five swatches, shared by both
  // shelves. A swatch shows the colourway's main colour;
  // the chosen one carries a check in its accent colour.
  Widget _buildColourways(BuildContext context) {
    return Row(
      children: [
        // The row's label.
        const Text('Colours:'),
        const SizedBox(width: 10),
        for (final colourway in StickerColourway.values) ...[
          // One swatch.
          InkWell(
            key: ValueKey<String>(
              'sticker-colourway-${colourway.name}',
            ),
            onTap: () => setState(() => _colourway = colourway),
            customBorder: const CircleBorder(),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Color(colourway.mainArgb),
                border: Border.all(
                  color: _colourway == colourway
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.outlineVariant,
                  width: _colourway == colourway ? 2.5 : 1,
                ),
              ),
              child: _colourway == colourway
                  ? Icon(
                      Icons.check,
                      size: 18,
                      color: Color(colourway.accentArgb),
                    )
                  : null,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ],
    );
  }

  // The placement controls: the nine preset spots and the
  // size slider. With a placement selected, a preset tap
  // applies at once (see _pickPreset); the size applies on
  // the slider's lift.
  Widget _buildPlacementControls(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The spots, as chips (a dragged free centre
        // deselects them all — the draft's spot is then
        // "Placed by drag", named under the chips).
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final preset in StickerPositionPreset.values)
              ChoiceChip(
                key: ValueKey<String>('sticker-pos-${preset.name}'),
                label: Text(preset.label),
                selected: _freeX == null && _position == preset,
                onSelected: (_) => _pickPreset(preset),
              ),
          ],
        ),
        // The free-centre note, while a drag rules.
        if (_freeX != null)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Spot: placed by drag — tap a named spot to '
              'snap back.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        const SizedBox(height: 8),
        // The size: a share of the frame's width.
        Row(
          children: [
            // The slider's label, with the live value.
            SizedBox(
              width: 92,
              child: Text('Size ${_sizePercent.round()}%'),
            ),
            // The slider itself.
            Expanded(
              child: Slider(
                key: const ValueKey<String>('sticker-size-slider'),
                value: _sizePercent,
                min: PlacedSticker.minSizePercent.toDouble(),
                max: PlacedSticker.maxSizePercent.toDouble(),
                divisions: PlacedSticker.maxSizePercent -
                    PlacedSticker.minSizePercent,
                onChanged: (value) =>
                    setState(() => _sizePercent = value),
                onChangeEnd: (value) {
                  // A selected placement resizes at once.
                  final selected = _selected;
                  if (selected != null) {
                    _applyEdit(
                      selected.copyWith(sizePercent: value.round()),
                    );
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  // The selected placement's timing controls: its length
  // and its start (the playhead move). Both apply at once.
  Widget _buildTimingControls(
    BuildContext context,
    PlacedSticker selected,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The row's heading: which sticker this times.
        Text(
          'Editing "${selected.spec.displayName}" — at '
          '${_clockText(selected.at)}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        // Place, size and length apply at once; the words,
        // style and colours redraw through the button.
        const Text(
          'Spot, size and length apply at once. Change the '
          'words, style or colours, then tap Update sticker '
          'to redraw it.',
          style: TextStyle(fontSize: 12),
        ),
        // The length slider.
        Row(
          children: [
            // The slider's label, with the live value.
            SizedBox(
              width: 92,
              child: Text(
                'Shows ${_durationSeconds.toStringAsFixed(1)}s',
              ),
            ),
            // The slider itself: its value is local while
            // it moves, and the lift applies the edit (one
            // undo step, like every placement edit).
            Expanded(
              child: Slider(
                key: const ValueKey<String>(
                  'sticker-duration-slider',
                ),
                value: _durationSeconds,
                min: 1,
                max: 10,
                divisions: 18,
                onChanged: (value) =>
                    setState(() => _durationSeconds = value),
                onChangeEnd: (value) {
                  _applyEdit(
                    selected.copyWith(
                      duration: Duration(
                        milliseconds: (value * 1000).round(),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        // The start move: to the playhead's moment.
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey<String>('sticker-move-playhead'),
            onPressed: () =>
                _applyEdit(selected.copyWith(at: widget.playhead)),
            icon: const Icon(Icons.my_location, size: 18),
            label: Text(
              'Move to playhead (${_clockText(widget.playhead)})',
            ),
          ),
        ),
      ],
    );
  }

  // The Add / Update button: in compose mode it places a
  // new sticker at the playhead; in edit mode it redraws
  // the selected one with the draft's words/style/colours.
  Widget _buildAddButton(
    BuildContext context,
    PlacedSticker? selected,
  ) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        key: const ValueKey<String>('sticker-add'),
        onPressed: _busy ? null : _addOrUpdate,
        icon: _busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(selected != null ? Icons.refresh : Icons.add),
        label: Text(
          selected != null
              ? 'Update sticker'
              : 'Add sticker at ${_clockText(widget.playhead)}',
        ),
      ),
    );
  }

  // The placed stickers' list at the sheet's foot: every
  // placement on this video, in timeline order — tap one
  // to edit it above, or remove it here. The list is the
  // sheet's mirror (see the header).
  Widget _buildPlacedList(BuildContext context) {
    return Container(
      // The foot's own ground, divided from the studio.
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // The heading, with the count.
          Text(
            'On this video (${_stickers.length})',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          // The empty word, or the rows (capped in height
          // so a long list scrolls inside the foot).
          if (_stickers.isEmpty)
            const Text(
              'No animated stickers yet — make one above '
              'and tap Add.',
              style: TextStyle(fontSize: 12),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 132),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final sticker in _stickers)
                    _placedRow(context, sticker),
                ],
              ),
            ),
          const SizedBox(height: 4),
          // What renders at export, stated plainly.
          const Text(
            'At export, each sticker is baked into the '
            'video at the place and size you set, showing '
            'for the seconds you chose.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  // One placement's row: a held frame of its drawing, its
  // name and facts, and its remove button.
  Widget _placedRow(BuildContext context, PlacedSticker sticker) {
    // Whether this row is the one being edited.
    final chosen = sticker.id == _selectedId;
    return InkWell(
      key: ValueKey<String>('sticker-placed-${sticker.id}'),
      onTap: () => _select(sticker),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: chosen
              ? Theme.of(context).colorScheme.primaryContainer
              : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            // A held frame of the sticker's drawing, on the
            // dark ground its colours are made for.
            Container(
              width: 52,
              height: 36,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(6),
              ),
              child: CustomPaint(
                painter: _StickerPreviewPainter(
                  spec: sticker.spec,
                  t: 0.4,
                ),
                size: Size.infinite,
              ),
            ),
            const SizedBox(width: 10),
            // The name and the facts.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The sticker's name.
                  Text(
                    sticker.spec.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  // When it shows, for how long, where, and
                  // how big.
                  Text(
                    'at ${_clockText(sticker.at)} · '
                    '${(sticker.duration.inMilliseconds / 1000).toStringAsFixed(1)}s · '
                    '${sticker.freeX != null ? 'Placed by drag' : sticker.position.label} · '
                    '${sticker.sizePercent}%',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            // Remove: one undo step, through onRemove.
            IconButton(
              key: ValueKey<String>(
                'sticker-remove-${sticker.id}',
              ),
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Remove sticker',
              onPressed: () => _remove(sticker),
            ),
          ],
        ),
      ),
    );
  }
}

// Draws one sticker spec at one moment — the sheet's
// preview painter, a thin CustomPainter over the shared
// engine painter (so the preview and the export's render
// are the same drawing by construction).
class _StickerPreviewPainter extends CustomPainter {
  // The sticker being drawn.
  final AnimatedStickerSpec spec;

  // The moment in its loop (0..1).
  final double t;

  const _StickerPreviewPainter({required this.spec, required this.t});

  @override
  void paint(Canvas canvas, Size size) {
    StickerPainter.paint(canvas, spec, size, t);
  }

  @override
  bool shouldRepaint(_StickerPreviewPainter old) =>
      // A new moment, or a different sticker (the cache
      // key names everything that changes the drawing).
      t != old.t || spec.cacheKey != old.spec.cacheKey;
}
