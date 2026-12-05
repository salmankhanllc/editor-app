// perfect_cuts_sheet.dart — the Perfect Cuts sheet
// (wave 75): the review of the selected clip's used
// window, as a list the user confirms before anything
// is cut.
//
// The sheet is a guest, like the Cutout and Post
// Generator sheets: everything it needs is handed in —
// the clip's identity and window, the silence listener
// behind its seam, the clip's caption transcript (or
// null when the clip has none), and the Apply hand,
// which the caller wires to EditorState.applyPerfectCuts.
//
// The flow follows the app's standing law for auto
// features (the Cut Silences design): the review only
// PROPOSES. The sheet lists each suggested cut with its
// kind, its span, and the words it rests on; the user
// unticks what they want to keep; the before/after line
// shows exactly what the ticked set does; and only the
// Apply tap removes anything — as one undo step,
// through the caller's hand. The sheet answers what
// happened by how it closes:
//   * the Apply counts record ({int cut, int tooSmall})
//     after a landed apply;
//   * perfectCutsMakeCaptions when the user chooses to
//     make captions first (the caller then opens the
//     Auto Captions sheet — repetitions and unfinished
//     tries cannot be checked without a transcript, and
//     the sheet says so plainly instead of skipping
//     them silently);
//   * null every other way out.

import 'package:material_ui/material_ui.dart';

import '../engine/caption_recognizer.dart';
import '../engine/perfect_cuts.dart';
import '../engine/silence_finder.dart';
import '../models/perfect_cut.dart';
import '../models/silence_range.dart';

// The sheet's closing answer when the user chooses to
// make captions first (see the file header): a plain
// string, so it can never be mistaken for the Apply
// counts record the sheet also answers with.
const String perfectCutsMakeCaptions = 'makeCaptions';

/// The Perfect Cuts sheet. See the header for what is
/// handed in and how it answers.
class PerfectCutsSheet extends StatefulWidget {
  const PerfectCutsSheet({
    super.key,
    required this.clipName,
    required this.sourcePath,
    required this.windowStart,
    required this.windowLength,
    required this.silenceFinder,
    required this.transcriptSegments,
    required this.onApply,
  });

  /// The clip's file name, shown so the user knows
  /// whose window is being reviewed.
  final String clipName;

  /// The clip's source file: the silence scan listens
  /// to exactly its used window.
  final String sourcePath;

  /// Where the used window starts inside the source
  /// file (the clip's trim start).
  final Duration windowStart;

  /// The used window's length (the clip's trim length):
  /// the review's whole world, and the "before" of the
  /// before/after line.
  final Duration windowLength;

  /// The silence listener, behind its seam (a fake in
  /// tests, the ffmpeg listener in the app).
  final SilenceFinder silenceFinder;

  /// The clip's caption transcript as timed segments
  /// (engine/perfect_cuts.dart's
  /// transcriptSegmentsInWindow), or null when the clip
  /// has no captions: repetitions and unfinished tries
  /// then cannot be checked, and the sheet says so and
  /// offers the Auto Captions route.
  final List<RecognizedSegment>? transcriptSegments;

  /// Applies the ticked proposals' merged removals
  /// through the editor's state (one undo step) and
  /// answers how many ranges were cut and how many
  /// were skipped as too small.
  final ({int cut, int tooSmall}) Function(List<SilenceRange> removals)
      onApply;

  @override
  State<PerfectCutsSheet> createState() => _PerfectCutsSheetState();
}

// The sheet's state: the chosen pause threshold, the
// scan in flight and its outcome, the proposals as they
// stand, and the proposals the user has UNTICKED (the
// ticked set is "everything else" — see _isTicked).
class _PerfectCutsSheetState extends State<PerfectCutsSheet> {
  // The pause threshold in force: gaps longer than
  // this are proposed. Starts at the review's default;
  // the chips below offer the other choices, and a new
  // choice re-reads the stored scan purely (no second
  // listen — the scan reports every gap of 0.5s+).
  Duration _minPause = perfectCutDefaultMinPause;

  // True while the silence scan is listening.
  bool _scanning = false;

  // The last scan's failure, in plain words ('' = none).
  String _scanError = '';

  // The last scan's silences (null until a scan lands):
  // the pause proposals are read from these at whatever
  // threshold stands.
  List<SilenceRange>? _silences;

  // The proposals as they stand, in window order.
  List<PerfectCutProposal> _proposals = const [];

  // The proposals the user has unticked — the ones to
  // KEEP. Proposals compare by value, so a proposal
  // re-built by a threshold change is still recognised
  // as the one the user unticked.
  final Set<PerfectCutProposal> _unticked = {};

  // A line for the user's last misstep ('' = none):
  // today, an Apply tap with nothing ticked.
  String _message = '';

  // Whether [proposal] is ticked for cutting.
  bool _isTicked(PerfectCutProposal proposal) =>
      !_unticked.contains(proposal);

  // The ticked proposals, in window order.
  List<PerfectCutProposal> get _tickedProposals => [
        for (final proposal in _proposals)
          if (_isTicked(proposal)) proposal,
      ];

  // Rebuilds the proposal list from the stored scan at
  // the standing threshold. Unticks survive by value
  // (see _unticked): a proposal that still stands keeps
  // the user's choice about it, and a newly-appearing
  // one starts ticked, like every fresh proposal.
  void _rebuildProposals() {
    // The scan this rebuild reads (none yet: no list).
    final silences = _silences;
    if (silences == null) {
      _proposals = const [];
      return;
    }
    _proposals = perfectCutProposals(
      silences: silences,
      segments: widget.transcriptSegments,
      minPause: _minPause,
    );
  }

  // The Review flow: listen to the clip's used window,
  // then build the list. Nothing is cut here — the list
  // waits for the user's ticks and the Apply tap (the
  // feature's design law).
  Future<void> _review() async {
    // Working on; earlier outcomes are stale now.
    setState(() {
      _scanning = true;
      _scanError = '';
      _message = '';
    });
    try {
      // Listen to exactly the used window of the clip's
      // file (the Cut Silences scan's own ask).
      final ranges = await widget.silenceFinder.find(
        widget.sourcePath,
        start: widget.windowStart,
        duration: widget.windowLength,
      );
      // The sheet may be gone by now.
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _silences = ranges;
        _rebuildProposals();
      });
    } catch (e) {
      // Listening failed: the real reason, in the sheet
      // (LESSONS.md rule 3) — never a generic "failed".
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _scanError = 'Could not listen to this clip: $e';
      });
    }
  }

  // The Apply flow: hand the ticked proposals' merged
  // removals to the caller's hand (one undo step in the
  // state) and close with its counts, which the caller
  // turns into the panel's outcome line.
  void _apply() {
    // The ticked set, as merged removal ranges.
    final ticked = _tickedProposals;
    if (ticked.isEmpty) {
      // Nothing ticked: say so instead of silently
      // doing nothing (the Cut Silences habit).
      setState(() {
        _message = 'Tick at least one cut to apply it.';
      });
      return;
    }
    // The apply itself — the caller's one undo step.
    final result = widget.onApply(mergedRemovalRanges(ticked));
    // Close with the counts (see the file header).
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    // The ticked set's effect, for the before/after
    // line: what the ticked cuts take out, and the
    // window that would remain.
    final removed = removedDuration(
      mergedRemovalRanges(_tickedProposals),
    );
    final after = widget.windowLength - removed;
    return SafeArea(
      // A key so tests can find the very sheet.
      child: Padding(
        key: const ValueKey<String>('perfect-cuts-sheet'),
        padding: const EdgeInsets.all(16),
        // The content scrolls: a long proposal list runs
        // taller than a short screen, and overflowing is
        // not an option (the Cutout sheet's lesson).
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The sheet's name.
              Text(
                'Perfect Cuts',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              // What the review does, and the promise it
              // keeps: whose clip, what it looks for, and
              // that nothing is cut before Apply.
              Text(
                'Reviews ${widget.clipName} and suggests '
                'cuts: long pauses, lines said twice, and '
                'tries given up halfway. Nothing is cut '
                'until you tap Apply — and Undo brings '
                'every cut back.',
              ),
              // No transcript: the honest limit, said
              // plainly, with the route to fix it — the
              // word-based kinds are not silently skipped.
              if (widget.transcriptSegments == null) ...[
                const SizedBox(height: 12),
                const Text(
                  'Repeated lines and unfinished tries are '
                  'found from captions. This clip has no '
                  'captions yet, so this review can only '
                  'check pauses.',
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey<String>(
                    'perfect-cuts-make-captions',
                  ),
                  onPressed: () => Navigator.of(context)
                      .pop(perfectCutsMakeCaptions),
                  icon: const Icon(Icons.closed_caption),
                  label: const Text('Make auto captions'),
                ),
              ],
              const SizedBox(height: 12),
              // The pause threshold: how long a gap must
              // be before the review proposes trimming
              // it. Changing it re-reads the stored scan
              // — no second listen.
              const Text(
                'Cut pauses longer than',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final choice in pauseThresholdChoices)
                    ChoiceChip(
                      key: ValueKey<String>(
                        'perfect-cuts-pause-${choice.inMilliseconds}',
                      ),
                      label: Text(
                        '${(choice.inMilliseconds / 1000).toStringAsFixed(1)}s',
                      ),
                      selected: _minPause == choice,
                      onSelected: (_) => setState(() {
                        _minPause = choice;
                        _rebuildProposals();
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // Review: run the scan (disabled while one
              // is running). Before the first scan this is
              // the sheet's one action; after one, it
              // listens again (the clip may have changed
              // behind the sheet — a fresh list is the
              // honest answer).
              FilledButton.icon(
                key: const ValueKey<String>('perfect-cuts-review'),
                onPressed: _scanning ? null : _review,
                icon: const Icon(Icons.content_cut),
                label: Text(
                  _silences == null
                      ? 'Review this clip'
                      : 'Review again',
                ),
              ),
              // While the scan runs: a small spinner and
              // its word (the Cut Silences busy row).
              if (_scanning) ...[
                const SizedBox(height: 8),
                const Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                      ),
                    ),
                    SizedBox(width: 8),
                    Text('Listening to the clip…'),
                  ],
                ),
              ],
              // The scan's failure, when it failed.
              if (_scanError.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_scanError),
              ],
              // The list, once a scan has landed.
              if (_silences != null) ...[
                const SizedBox(height: 12),
                if (_proposals.isEmpty)
                  // An empty review is an outcome too,
                  // said in plain words.
                  const Text(
                    'No cuts to suggest — this clip is '
                    'already tight.',
                  )
                else ...[
                  // The count line.
                  Text(
                    'Found ${_proposals.length} suggested '
                    'cut${_proposals.length == 1 ? '' : 's'}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  // One tick-box row per proposal: its
                  // kind, its span inside the clip, and
                  // the words it rests on. The rows sit
                  // in transparent Material for the Cut
                  // Silences rows' reason: a
                  // CheckboxListTile over the sheet loses
                  // its ink without one.
                  for (var i = 0; i < _proposals.length; i++)
                    Material(
                      type: MaterialType.transparency,
                      child: CheckboxListTile(
                        key: ValueKey<String>(
                          'perfect-cut-row-$i',
                        ),
                        value: _isTicked(_proposals[i]),
                        onChanged: (ticked) => setState(() {
                          // Tick or untick this row (a
                          // null answer counts as unticked
                          // — the tile is two-state here).
                          if (ticked ?? false) {
                            _unticked.remove(_proposals[i]);
                          } else {
                            _unticked.add(_proposals[i]);
                          }
                          // A fresh choice retires the
                          // nothing-ticked line.
                          _message = '';
                        }),
                        title: Text(
                          '${_proposals[i].kind.label} · '
                          '${_clockText(_proposals[i].start)} – '
                          '${_clockText(_proposals[i].end)} · '
                          '${(_proposals[i].length.inMilliseconds / 1000).toStringAsFixed(1)}s',
                        ),
                        subtitle: _subtitleFor(_proposals[i]),
                        controlAffinity:
                            ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                      ),
                    ),
                  const SizedBox(height: 8),
                  // The before/after line: what the
                  // TICKED set does, in the task's own
                  // shape — recomputed on every tick.
                  Text(
                    '${_lengthText(widget.windowLength)} → '
                    '${_lengthText(after)} · removes '
                    '${_lengthText(removed)}',
                    key: const ValueKey<String>(
                      'perfect-cuts-summary',
                    ),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  // The nothing-ticked line, when an
                  // Apply tap earned it.
                  if (_message.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(_message),
                  ],
                  const SizedBox(height: 12),
                  // The two ways out: apply what is
                  // ticked (the consequential button —
                  // filled), or close and change nothing.
                  Row(
                    children: [
                      FilledButton(
                        key: const ValueKey<String>(
                          'perfect-cuts-apply',
                        ),
                        onPressed: _apply,
                        child: const Text('Apply cuts'),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () =>
                            Navigator.of(context).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  // One proposal's words, under its row: a pause prints
  // what it keeps (its note — the breath), a repetition
  // or an unfinished try prints the words it removes
  // and, under them, the line that stays. Null when
  // there is nothing to say (never the case today —
  // every kind carries one of the two).
  Widget? _subtitleFor(PerfectCutProposal proposal) {
    // A pause: no words of its own — the kept breath is
    // its story.
    if (proposal.kind == PerfectCutKind.pause) {
      return Text(proposal.note);
    }
    // A word-based kind: the removed words, then the
    // keeper they were matched against.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Cut: \u201C${proposal.text}\u201D'),
        Text('Kept: \u201C${proposal.keptText}\u201D'),
      ],
    );
  }
}

// A position inside the clip as a clock: "0:03.2" —
// minutes always shown, tenths kept, the Cut Silences
// list's row shape (formatClock in home_screen.dart,
// mirrored here so this sheet stands on its own).
String _clockText(Duration d) {
  // Total length in fractional seconds.
  final totalSeconds = d.inMilliseconds / 1000;
  // Whole minutes contained in the duration.
  final minutes = totalSeconds ~/ 60;
  // Seconds left after removing the whole minutes.
  final seconds = totalSeconds - minutes * 60;
  return '$minutes:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
}

// A length as "12:40": whole seconds, minutes unpadded
// — the before/after line's shape, where tenths would
// be noise.
String _lengthText(Duration d) {
  // The length in whole seconds, rounded (a kept breath
  // of 0.3s reads in the total, not as a fraction).
  final totalSeconds = (d.inMilliseconds / 1000).round();
  // Whole minutes, and the seconds left over.
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
