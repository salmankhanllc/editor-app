// direct_clips_sheet.dart — the Make Clips sheet
// (wave 80): PlayCut's direct clips, from one downloaded
// video to a list of proposed moments to finished 9:16
// clips.
//
// The sheet is a guest in two homes (the Scene sheet's
// pattern): the PlayCut door, where it stands over a
// just-downloaded video, and the video editor's Trim
// panel, where it stands over the selected clip's
// source file. Everything it needs is handed in — the
// video's facts, the caller's own intro words for its
// home, the service behind its seam, and the Use hand
// (what a finished clip's button does in that home:
// open it in the editor, or add it to the project).
//
// The flow follows the app's standing law for automatic
// features (Perfect Cuts' shape): the finder PROPOSES,
// the user disposes. The analysis lists the moments
// first — thumbnail, span, length, the moment's own
// words as its proposed title (editable), and its score
// printed plainly — and nothing renders until the user
// ticks the moments they want and taps Make. A render
// that fails says why, on its own row, and never stops
// the rest of the batch.
//
// The honesty lines live here, where the user reads
// them: moments are picked ON THIS PHONE from loudness
// and speech — no AI picks them; a title is the
// moment's own spoken words, never invented; and when
// no words could be heard (none in the video, or the
// phone could not listen — the language-pack wording
// rides in the service's note), the moments are
// labelled loudness-only, with the reason standing in
// the open. Wave 81 adds the tier line: when the list
// came from the loudest-parts fallback (no second
// cleared the standing loudness line), the sheet says
// the video is evenly loud and these are simply its
// loudest parts.

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../engine/caption_recognizer.dart';
import '../engine/direct_clip_moments.dart';
import '../engine/direct_clip_service.dart';
import '../models/direct_clip.dart';

/// The Make Clips sheet. See the header for what is
/// handed in and how the two homes differ.
class DirectClipsSheet extends StatefulWidget {
  const DirectClipsSheet({
    super.key,
    required this.videoName,
    required this.sourcePath,
    required this.sourceDuration,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.introText,
    required this.service,
    required this.useLabel,
    required this.onUseClip,
    required this.closeOnUse,
  });

  /// The video's name, shown so the user knows whose
  /// moments these are.
  final String videoName;

  /// The video's file: the analysis reads exactly this
  /// file, whole.
  final String sourcePath;

  /// The video's length (the analysis's whole world).
  final Duration sourceDuration;

  /// The video's frame size in pixels (0 when unknown —
  /// the render then skips the face reading and frames
  /// the full picture).
  final int sourceWidth;
  final int sourceHeight;

  /// What happens, in the caller's words for its home
  /// (a download: its project still starts whole; an
  /// editor clip: the whole video it came from is what
  /// is looked through).
  final String introText;

  /// The working half, behind its seam (a fake in
  /// tests, the platform service in the app).
  final DirectClipService service;

  /// The words on a finished clip's button, in this
  /// home ('Open in editor' / 'Add to project').
  final String useLabel;

  /// Runs when a finished clip's button is tapped: the
  /// caller's hand for the made clip (the shell starts
  /// its project; the editor adds it after the selected
  /// clip).
  final Future<void> Function(MadeClip clip) onUseClip;

  /// True when using a clip ends the whole flow (the
  /// PlayCut door: the sheet and the screen both close
  /// onto the made clip's project). False when the
  /// sheet stays open and the used row simply marks
  /// itself (the editor: more clips can be added).
  final bool closeOnUse;

  @override
  State<DirectClipsSheet> createState() => _DirectClipsSheetState();
}

// The sheet's state: the language standing, the
// analysis in flight and its outcome, the picked list
// and the user's ticks and title edits over it, the
// thumbnails as they land, and the batch's progress
// and results.
class _DirectClipsSheetState extends State<DirectClipsSheet> {
  // The language the recogniser is asked for: the
  // sheet's picker, starting at English (the caption
  // seam's own default).
  CaptionLanguage _language = CaptionLanguage.english;

  // True while an analysis is listening.
  bool _analysing = false;

  // The running job's progress and stage words (the
  // analysis's and the batch's alike — only one runs
  // at a time).
  double _progress = 0;
  String _stage = '';

  // The analysis in flight's brake (null between jobs).
  DirectClipToken? _analyseToken;

  // The last analysis (null until one lands).
  DirectClipAnalysis? _analysis;

  // The last analysis failure, in plain words
  // ('' = none).
  String _error = '';

  // A line for the user's last misstep or a stopped
  // job ('' = none).
  String _message = '';

  // How many moments the list shows: the count choice,
  // re-picked purely from the analysis when it changes
  // (no second listen — the analysis already holds
  // every candidate).
  int _count = defaultClipCount;

  // The moments the list currently shows (the picked
  // top [_count] of the analysis, strongest first).
  List<ClipMoment> _picked = const [];

  // The moments ticked for making (starts as all of
  // the picked — the list is a proposal the user trims,
  // like Perfect Cuts' ticks).
  final Set<ClipMoment> _ticked = {};

  // The title fields, one per picked moment (created
  // when the list lands; a moment still picked across a
  // count change keeps its field and its edits).
  final Map<ClipMoment, TextEditingController> _titles = {};

  // Every title field ever created, for disposal (a
  // field leaves _titles when its moment leaves the
  // list, but its controller is still ours to close).
  final List<TextEditingController> _allControllers = [];

  // The moment rows' thumbnails, by moment (a missing
  // entry = still grabbing, or the grab failed — the
  // row then shows its placeholder tile).
  final Map<ClipMoment, String> _thumbs = {};

  // True while the Make batch is rendering.
  bool _making = false;

  // The batch's brake (null between batches).
  DirectClipToken? _makeToken;

  // The batch's failures, by moment: a failed render
  // writes its real reason here and the batch moves on.
  final Map<ClipMoment, String> _failures = {};

  // The finished clips, in the order they were made.
  final List<MadeClip> _results = [];

  // The finished clips already used (the editor home's
  // "Added" mark; the PlayCut home closes on use, so
  // its set stays empty).
  final Set<String> _used = {};

  // The results' thumbnails, by file path.
  final Map<String, String> _resultThumbs = {};

  @override
  void dispose() {
    // Close every title field ever created.
    for (final controller in _allControllers) {
      controller.dispose();
    }
    // The grabbed thumbnails are scratch: they go with
    // the sheet (the made clips themselves stay — they
    // are the user's files now).
    for (final path in [..._thumbs.values, ..._resultThumbs.values]) {
      try {
        File(path).deleteSync();
      } catch (_) {
        // Already gone: nothing to clean.
      }
    }
    super.dispose();
  }

  // ---- the analysis -----------------------------------

  // The Find flow: listen to the whole video (loudness,
  // then words), then stand the list up. Nothing is
  // made here — the list waits for ticks and the Make
  // tap (the feature's design law).
  Future<void> _find() async {
    // One analysis at a time: a second Find while one
    // is running starts NOTHING. The button sleeps
    // while analysing too, but the flow itself refuses
    // — wave 81's phone lesson: repeated taps must never
    // pile analyses up on top of each other.
    if (_analysing) return;
    // A fresh attempt retires the old list and lines AT
    // ONCE (wave 81): the previous analysis, its picked
    // list, its ticks, titles, thumbnails and failures
    // all go before the new listening starts, so nothing
    // stale — an old list, an old "no moments" verdict —
    // stands on screen under the running progress. (The
    // clips already MADE stay: they are finished files,
    // not an old answer.)
    for (final path in _thumbs.values) {
      try {
        File(path).deleteSync();
      } catch (_) {
        // Already gone: nothing to clean.
      }
    }
    final token = DirectClipToken();
    setState(() {
      _analyseToken = token;
      _analysing = true;
      _progress = 0;
      _stage = '';
      _error = '';
      _message = '';
      _analysis = null;
      _picked = const [];
      _ticked.clear();
      _titles.clear();
      _thumbs.clear();
      _failures.clear();
    });
    try {
      // The analysis itself, through the seam.
      final analysis = await widget.service.analyse(
        sourcePath: widget.sourcePath,
        duration: widget.sourceDuration,
        language: _language,
        token: token,
        onProgress: (fraction, stage) {
          if (mounted) {
            setState(() {
              _progress = fraction;
              _stage = stage;
            });
          }
        },
      );
      // The sheet may be gone by now.
      if (!mounted) return;
      setState(() {
        _analysing = false;
        _analysis = analysis;
        _standList();
      });
      // The rows' pictures, grabbed one by one.
      _grabThumbs();
    } on DirectClipCancelled {
      // The user's own stop: said plainly, no error.
      if (!mounted) return;
      setState(() {
        _analysing = false;
        _message = 'Stopped — nothing was changed.';
      });
    } on DirectClipException catch (e) {
      // A named failure: its own words (LESSONS.md
      // rule 3) — never a generic "failed".
      if (!mounted) return;
      setState(() {
        _analysing = false;
        _error = e.message;
      });
    } catch (e) {
      // Anything else: still named, never silent.
      if (!mounted) return;
      setState(() {
        _analysing = false;
        _error = '$e';
      });
    }
  }

  // The analysis Cancel: the token stops the work
  // between stages, and the listening is stopped NOW
  // through the service's own brake.
  void _cancelAnalyse() {
    _analyseToken?.cancel();
    widget.service.cancelListening();
  }

  // Stands the picked list up from the standing
  // analysis at the standing count: the pick is pure,
  // the ticks start full, and each picked moment gets
  // its title field (a still-picked moment keeps the
  // field — and the edits — it already had).
  void _standList() {
    // The analysis this list reads (none yet: no list).
    final analysis = _analysis;
    if (analysis == null) {
      _picked = const [];
      return;
    }
    _picked = pickTopMoments(analysis.moments, _count);
    _ticked
      ..clear()
      ..addAll(_picked);
    // The fields: drop the ones whose moment left,
    // create the ones newly arrived.
    _titles.removeWhere((moment, _) => !_picked.contains(moment));
    for (final moment in _picked) {
      if (!_titles.containsKey(moment)) {
        // The field starts on the proposed title — the
        // moment's own words, ready to edit.
        final controller = TextEditingController(text: moment.title);
        _titles[moment] = controller;
        _allControllers.add(controller);
      }
    }
  }

  // Grabs the picked moments' thumbnails (one frame at
  // each moment's peak), one by one: a landed grab
  // paints its row; a failed one leaves the row's
  // placeholder — a missing picture never blocks the
  // list.
  Future<void> _grabThumbs() async {
    for (final moment in _picked) {
      // Already held (a count change re-picks): skip.
      if (_thumbs.containsKey(moment)) continue;
      try {
        final path = await widget.service.grabFrame(
          videoPath: widget.sourcePath,
          at: moment.peakAt,
        );
        if (!mounted) {
          // The sheet went away mid-grab: the frame is
          // scratch with no owner — delete it here.
          try {
            await File(path).delete();
          } catch (_) {
            // Already gone: nothing to clean.
          }
          return;
        }
        setState(() => _thumbs[moment] = path);
      } catch (_) {
        // The placeholder stands (see above).
      }
    }
  }

  // ---- the batch --------------------------------------

  // The ticked moments, in the list's order.
  List<ClipMoment> get _tickedMoments => [
        for (final moment in _picked)
          if (_ticked.contains(moment)) moment,
      ];

  // The Make flow: render the ticked moments one by
  // one. Each success lands in the results; each
  // failure writes its reason on its row and the batch
  // moves on; a cancel stops the batch after the
  // running render's stage answers, keeping whatever
  // was already made.
  Future<void> _make() async {
    // The ticked set, in list order.
    final ticked = _tickedMoments;
    if (ticked.isEmpty) {
      // Nothing ticked: say so instead of silently
      // doing nothing (the Perfect Cuts habit).
      setState(() {
        _message = 'Tick at least one moment to make its clip.';
      });
      return;
    }
    // The batch begins.
    final token = DirectClipToken();
    setState(() {
      _makeToken = token;
      _making = true;
      _message = '';
      _progress = 0;
      _stage = '';
    });
    // One render at a time, in list order.
    for (var i = 0; i < ticked.length; i++) {
      // A cancel asked between renders ends the batch.
      if (token.isCancelled) break;
      final moment = ticked[i];
      // The title this render wears: the field's words,
      // trimmed (an emptied field = no title at all).
      final title = _titles[moment]?.text.trim() ?? moment.title;
      setState(() {
        _stage = 'Clip ${i + 1} of ${ticked.length}';
        _progress = 0;
      });
      try {
        final made = await widget.service.render(
          sourcePath: widget.sourcePath,
          sourceWidth: widget.sourceWidth,
          sourceHeight: widget.sourceHeight,
          sourceDuration: widget.sourceDuration,
          moment: moment,
          title: title,
          token: token,
          onProgress: (fraction, stage) {
            if (mounted) {
              setState(() {
                _progress = fraction;
                _stage = 'Clip ${i + 1} of ${ticked.length} — $stage';
              });
            }
          },
        );
        // The sheet may be gone by now.
        if (!mounted) return;
        setState(() {
          _results.add(made);
          _failures.remove(moment);
        });
        // The result's own picture, for its row.
        _grabResultThumb(made);
      } on DirectClipCancelled {
        // The user's own stop: the batch ends here.
        break;
      } on DirectClipException catch (e) {
        // This render failed: its real reason stands
        // on its row, and the batch moves on.
        if (!mounted) return;
        setState(() => _failures[moment] = e.message);
      } catch (e) {
        // Anything else: still named, on the row.
        if (!mounted) return;
        setState(() => _failures[moment] = '$e');
      }
    }
    // The batch is over, however it ended.
    if (!mounted) return;
    setState(() {
      _making = false;
      if (token.isCancelled) {
        _message = 'Stopped — the clips already made '
            'are yours to keep.';
      }
    });
  }

  // The batch Cancel: the token stops the batch
  // between renders, and the running ffmpeg stage is
  // stopped NOW through the service's own brake.
  void _cancelMake() {
    _makeToken?.cancel();
    widget.service.cancelCurrentRun();
  }

  // Grabs one finished clip's thumbnail (a frame a
  // breath into it) for its result row.
  Future<void> _grabResultThumb(MadeClip made) async {
    try {
      final path = await widget.service.grabFrame(
        videoPath: made.filePath,
        at: const Duration(milliseconds: 500),
      );
      if (!mounted) {
        try {
          await File(path).delete();
        } catch (_) {
          // Already gone: nothing to clean.
        }
        return;
      }
      setState(() => _resultThumbs[made.filePath] = path);
    } catch (_) {
      // The placeholder stands on the result row.
    }
  }

  // A finished clip's button: the caller's hand runs;
  // then this home either closes onto the clip (the
  // PlayCut door) or marks the row used (the editor).
  Future<void> _use(MadeClip made) async {
    await widget.onUseClip(made);
    if (!mounted) return;
    if (widget.closeOnUse) {
      Navigator.of(context).pop();
    } else {
      setState(() => _used.add(made.filePath));
    }
  }

  // ---- building ---------------------------------------

  @override
  Widget build(BuildContext context) {
    // The analysis standing (null until one lands).
    final analysis = _analysis;
    return SafeArea(
      // A key so tests can find the very sheet.
      child: Padding(
        key: const ValueKey<String>('direct-clips-sheet'),
        padding: const EdgeInsets.all(16),
        // The content scrolls: a list of moments runs
        // taller than a short screen, and overflowing
        // is not an option (the Cutout sheet's lesson).
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The sheet's name.
              Text(
                'Make Clips',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              // What this does, in the caller's words for
              // its home.
              Text(widget.introText),
              const SizedBox(height: 8),
              // The standing honesty line: how the
              // moments are picked, and where a title
              // comes from — printed before anything
              // runs, not after.
              const Text(
                'Moments are picked on this phone from '
                'loudness and speech — no AI picks them, '
                'and nothing is uploaded. Each moment\u2019s '
                'title is its own spoken words; edit any '
                'title before making.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              // The language the listener is asked for:
              // exactly this language (the caption seam's
              // honest-language rule), so a video in
              // another tongue is listened to as what it
              // is.
              const Text(
                'Listen in',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final language in CaptionLanguage.values)
                    ChoiceChip(
                      key: ValueKey<String>(
                        'direct-clips-lang-${language.name}',
                      ),
                      label: Text(language.label),
                      selected: _language == language,
                      onSelected: _analysing
                          ? null
                          : (_) => setState(() => _language = language),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // Find: run the analysis (disabled while one
              // runs). Before the first analysis this is
              // the sheet's one action; after one, it
              // listens again — a fresh list is the honest
              // answer if the language changed.
              FilledButton.icon(
                key: const ValueKey<String>('direct-clips-find'),
                onPressed: _analysing ? null : _find,
                icon: const Icon(Icons.content_cut),
                label: Text(
                  analysis == null ? 'Find moments' : 'Find again',
                ),
              ),
              // While the analysis runs: its real progress
              // and stage, with a working Cancel.
              if (_analysing) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  key: const ValueKey<String>('direct-clips-progress'),
                  value: _progress,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    // The stage's words.
                    Expanded(child: Text(_stage)),
                    // The stop.
                    TextButton(
                      key: const ValueKey<String>('direct-clips-cancel'),
                      onPressed: _cancelAnalyse,
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ],
              // The analysis failure, when it failed.
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  _error,
                  key: const ValueKey<String>('direct-clips-error'),
                ),
              ],
              // A stopped job's or a misstep's line.
              if (_message.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_message),
              ],
              // The list, once an analysis has landed.
              if (analysis != null) ...[
                const SizedBox(height: 12),
                // The speech story, in the open: the
                // service's note when no words stand
                // (loudness-only, with its reason), or
                // the plain fact when they do.
                Text(
                  analysis.speechFound
                      ? 'Words were heard — each title below '
                          'is the moment\u2019s own words.'
                      : (analysis.speechNote ??
                          'No words could be heard, so these '
                              'moments are picked from loudness '
                              'alone.'),
                  key: const ValueKey<String>('direct-clips-speech-note'),
                  style: const TextStyle(fontSize: 12),
                ),
                // The tier story, also in the open (wave
                // 81): when no second of the video stood
                // the standing loudness line and the list
                // is the loudest-parts fallback, the sheet
                // says so plainly — the user must know
                // these moments were picked the gentler
                // way.
                if (analysis.evenlyLoud) ...[
                  const SizedBox(height: 6),
                  const Text(
                    'This video is evenly loud, so these '
                    'are simply its loudest parts.',
                    key: ValueKey<String>('direct-clips-tier-note'),
                    style: TextStyle(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                if (analysis.moments.isEmpty)
                  // An empty analysis is an outcome too,
                  // said in plain words.
                  const Text(
                    'No loud moments stand out in this '
                    'video — it may be quiet all through, '
                    'or its loud parts never rise far '
                    'above the rest.',
                  )
                else ...[
                  // How many clips the list proposes.
                  const Text(
                    'How many clips',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final choice in _countChoices(analysis))
                        ChoiceChip(
                          key: ValueKey<String>(
                            'direct-clips-count-$choice',
                          ),
                          label: Text('$choice'),
                          selected: _count == choice,
                          onSelected: _making
                              ? null
                              : (_) => setState(() {
                                    _count = choice;
                                    _standList();
                                  }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // One row per picked moment.
                  for (var i = 0; i < _picked.length; i++)
                    _buildMomentRow(context, i),
                  const SizedBox(height: 8),
                  // Make: renders exactly the ticked set.
                  // While the batch runs, its progress and
                  // Cancel stand in the button's place.
                  if (_making) ...[
                    LinearProgressIndicator(
                      key: const ValueKey<String>(
                        'direct-clips-make-progress',
                      ),
                      value: _progress,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(child: Text(_stage)),
                        TextButton(
                          key: const ValueKey<String>(
                            'direct-clips-cancel-make',
                          ),
                          onPressed: _cancelMake,
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ] else
                    FilledButton.icon(
                      key: const ValueKey<String>('direct-clips-make'),
                      onPressed: _make,
                      icon: const Icon(Icons.movie_creation_outlined),
                      label: Text(
                        'Make ${_tickedMoments.length} '
                        'clip${_tickedMoments.length == 1 ? '' : 's'}',
                      ),
                    ),
                ],
              ],
              // The finished clips, once any stand.
              if (_results.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Your clips',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < _results.length; i++)
                  _buildResultRow(context, i),
              ],
              const SizedBox(height: 12),
              // The quiet way out: close and change
              // nothing more (made clips stay made).
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The count choices the chips offer: 3, 5 and 10
  // that the analysis can actually fill — or, when it
  // holds fewer than 3, its own count as the one
  // choice.
  List<int> _countChoices(DirectClipAnalysis analysis) {
    // The fillable standards.
    final choices = [
      for (final standard in const [3, 5, 10])
        if (standard <= analysis.moments.length) standard,
    ];
    // Fewer candidates than the smallest standard: the
    // one honest choice is all of them.
    if (choices.isEmpty) return [analysis.moments.length];
    return choices;
  }

  // One moment's row: its tick, its thumbnail, its
  // editable title, and its facts — span, length,
  // score, and the loudness-only label when the moment
  // holds no words. A failed render's reason stands
  // under the row.
  Widget _buildMomentRow(BuildContext context, int index) {
    // The moment this row speaks for.
    final moment = _picked[index];
    // Its thumbnail (null while grabbing, or when the
    // grab failed — the placeholder then stands).
    final thumb = _thumbs[moment];
    // This render's failure, when one stands.
    final failure = _failures[moment];
    return Padding(
      key: ValueKey<String>('direct-clips-row-$index'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The tick: in a transparent Material, for
              // the Perfect Cuts rows' reason (a bare
              // checkbox over the sheet loses its ink).
              Material(
                type: MaterialType.transparency,
                child: Checkbox(
                  key: ValueKey<String>('direct-clips-tick-$index'),
                  value: _ticked.contains(moment),
                  onChanged: _making
                      ? null
                      : (ticked) => setState(() {
                            if (ticked ?? false) {
                              _ticked.add(moment);
                            } else {
                              _ticked.remove(moment);
                            }
                            // A fresh choice retires the
                            // nothing-ticked line.
                            _message = '';
                          }),
                ),
              ),
              // The moment's picture: the grabbed frame,
              // or a plain tile while it lands / when it
              // could not be grabbed.
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 84,
                  height: 48,
                  child: thumb == null
                      ? Container(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: const Icon(Icons.movie_outlined),
                        )
                      : Image.file(
                          File(thumb),
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              Container(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            child: const Icon(Icons.movie_outlined),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 10),
              // The title field and the facts.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The title: the moment's own words,
                    // editable — an emptied field makes a
                    // clip with no title.
                    TextField(
                      key: ValueKey<String>('direct-clips-title-$index'),
                      controller: _titles[moment],
                      enabled: !_making,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: moment.hasSpeech
                            ? 'Title'
                            : 'No words heard — type a title',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 4),
                    // The facts: the span, the length, the
                    // score in the open, and the peak's
                    // height over the usual loudness.
                    Text(
                      '${_clockText(moment.start)} – '
                      '${_clockText(moment.end)} · '
                      '${_lengthText(moment.length)} · '
                      'Score ${moment.score} · '
                      '+${moment.louderDb.toStringAsFixed(0)} dB',
                      style: const TextStyle(fontSize: 12),
                    ),
                    // The loudness-only label, when the
                    // moment holds no words.
                    if (!moment.hasSpeech)
                      const Text(
                        'No words heard here — picked from '
                        'loudness alone.',
                        style: TextStyle(fontSize: 12),
                      ),
                  ],
                ),
              ),
            ],
          ),
          // The failed render's reason, under its row.
          if (failure != null) ...[
            const SizedBox(height: 4),
            Text(
              'This clip could not be made: $failure',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // One finished clip's row: its picture, its title and
  // length, and its Use button (this home's words; a
  // used row in the editor home marks itself and
  // sleeps).
  Widget _buildResultRow(BuildContext context, int index) {
    // The clip this row speaks for.
    final made = _results[index];
    // Its thumbnail (null while grabbing / on failure).
    final thumb = _resultThumbs[made.filePath];
    // Whether this home has already used it.
    final used = _used.contains(made.filePath);
    return Padding(
      key: ValueKey<String>('direct-clips-result-$index'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          // The clip's picture.
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 48,
              height: 84,
              child: thumb == null
                  ? Container(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      child: const Icon(Icons.movie_outlined),
                    )
                  : Image.file(
                      File(thumb),
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          Container(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        child: const Icon(Icons.movie_outlined),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 10),
          // The clip's title and length.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  made.title.isEmpty ? 'Untitled clip' : made.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  _lengthText(made.duration),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          // The Use button: this home's words, or its
          // used mark.
          FilledButton.tonal(
            key: ValueKey<String>('direct-clips-use-$index'),
            onPressed: used ? null : () => _use(made),
            child: Text(used ? 'Added' : widget.useLabel),
          ),
        ],
      ),
    );
  }
}

// A position inside the video as a clock: "0:03.2" —
// minutes always shown, tenths kept (the Perfect Cuts
// list's row shape, mirrored so this sheet stands on
// its own).
String _clockText(Duration d) {
  // Total length in fractional seconds.
  final totalSeconds = d.inMilliseconds / 1000;
  // Whole minutes contained in the duration.
  final minutes = totalSeconds ~/ 60;
  // Seconds left after removing the whole minutes.
  final seconds = totalSeconds - minutes * 60;
  return '$minutes:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
}

// A length as "0:30": whole seconds, minutes unpadded
// — the facts line's shape, where tenths would be
// noise.
String _lengthText(Duration d) {
  // The length in whole seconds, rounded.
  final totalSeconds = (d.inMilliseconds / 1000).round();
  // Whole minutes, and the seconds left over.
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
