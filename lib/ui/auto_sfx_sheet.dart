// auto_sfx_sheet.dart — the Auto SFX sheet (wave 76):
// the review of the whole project's timeline, as a
// list of suggested sound placements the user confirms
// before anything is placed.
//
// The sheet is a guest, like the Perfect Cuts sheet:
// everything it needs is handed in — the project's
// length, its clip boundaries, its caption transcript
// (or null when it has none), the clips to listen to
// for loud moments (through the loudness seam), the
// starts of the sounds already placed, the sound
// service (the Apply step renders and copies through
// it), and the Place hand, which the caller wires to
// EditorState.addSounds.
//
// The flow follows the app's standing law for auto
// features: the review only PROPOSES. The sheet lists
// each suggested sound with its kind, its moment, and
// the evidence it rests on; the user unticks what they
// do not want; and only the Apply tap places anything
// — the whole ticked set as ONE undo step, through the
// caller's hand. The sheet answers what happened by
// how it closes:
//   * the Apply counts record ({int placed, int
//     failed}) after a landed apply — failed counts the
//     ticked sounds whose file could not be made (the
//     placed ones stand; the panel's line reports both);
//   * autoSfxMakeCaptions when the user chooses to
//     make captions first (the caller then opens the
//     Auto Captions sheet — word moments cannot be
//     found without a transcript, and the sheet says
//     so plainly instead of skipping them silently);
//   * null every other way out.

import 'package:material_ui/material_ui.dart';

import '../engine/auto_sfx.dart';
import '../engine/caption_recognizer.dart';
import '../engine/moment_finder.dart';
import '../engine/sfx_catalogue.dart';
import '../engine/sfx_service.dart';
import '../models/auto_sfx.dart';
import '../models/placed_sound.dart';

// The sheet's closing answer when the user chooses to
// make captions first (see the file header): a plain
// string, so it can never be mistaken for the Apply
// counts record the sheet also answers with.
const String autoSfxMakeCaptions = 'makeCaptions';

// One clip the review listens to for its loud moment:
// the file and used window to measure (the loudness
// seam's own ask), the name the evidence prints, and
// where the window stands on the project's timeline
// (a measured second becomes a timeline moment
// through it). Only clips the listening gates pass are
// ever handed in (the caller counts the rest — see
// AutoSfxSheet.skippedLoudClips).
class AutoSfxLoudnessAsk {
  // The clip's file name, as the user knows it.
  final String clipName;

  // The clip's source file: the scan listens to
  // exactly its used window.
  final String sourcePath;

  // Where the used window starts inside the source
  // file (the clip's trim start).
  final Duration windowStart;

  // The used window's length (the clip's trim length).
  final Duration windowLength;

  // Where the used window starts on the project's
  // timeline, in export time.
  final Duration timelineStart;

  const AutoSfxLoudnessAsk({
    required this.clipName,
    required this.sourcePath,
    required this.windowStart,
    required this.windowLength,
    required this.timelineStart,
  });
}

/// The Auto SFX sheet. See the header for what is
/// handed in and how it answers.
class AutoSfxSheet extends StatefulWidget {
  const AutoSfxSheet({
    super.key,
    required this.totalDuration,
    required this.boundaries,
    required this.transcriptSegments,
    required this.loudnessAsks,
    required this.skippedLoudClips,
    required this.existingSoundStarts,
    required this.momentFinder,
    required this.sfxService,
    required this.onPlace,
  });

  /// The project's total length: the review's whole
  /// world (the edge guard and the cap read it).
  final Duration totalDuration;

  /// The project's clip boundaries (every non-ignored
  /// clip after the first, by its timeline start): the
  /// transition suggestions are read from these.
  final List<AutoSfxBoundary> boundaries;

  /// The project's caption transcript as timed
  /// segments over the whole timeline (engine/
  /// perfect_cuts.dart's transcriptSegmentsInWindow,
  /// the window opened to the whole project), or null
  /// when the project has no captions: word moments
  /// then cannot be checked, and the sheet says so and
  /// offers the Auto Captions route.
  final List<RecognizedSegment>? transcriptSegments;

  /// The clips to listen to for loud moments, in
  /// timeline order (see AutoSfxLoudnessAsk).
  final List<AutoSfxLoudnessAsk> loudnessAsks;

  /// How many clips WITH sound the listening gates
  /// skipped (not plain 1x speed, a speed curve, or
  /// playing backwards): their loud moments cannot be
  /// placed honestly, and the sheet says how many were
  /// not listened to rather than passing over them.
  final int skippedLoudClips;

  /// The starts of the sounds already placed on the
  /// project: the review keeps its distance from them
  /// (they were chosen; it works around them).
  final List<Duration> existingSoundStarts;

  /// The loudness listener, behind its seam (a fake in
  /// tests, the ffmpeg listener in the app).
  final MomentFinder momentFinder;

  /// The sound service the Apply step renders and
  /// copies through (a fake in tests).
  final SfxService sfxService;

  /// Places the made sounds on the project through the
  /// editor's state (ONE undo step for the whole set)
  /// and answers the placements as stored.
  final List<PlacedSound> Function(
    List<({String path, String name, Duration at, Duration duration})>
        entries,
  ) onPlace;

  @override
  State<AutoSfxSheet> createState() => _AutoSfxSheetState();
}

// The sheet's state: the review in flight and its
// outcome, the proposals as they stand, the proposals
// the user has UNTICKED (the ticked set is "everything
// else" — the Perfect Cuts sheet's habit), and the
// Apply in flight with its failure line.
class _AutoSfxSheetState extends State<AutoSfxSheet> {
  // True while the review is listening to the clips.
  bool _reviewing = false;

  // The review's failure, in plain words ('' = none):
  // a review that cannot run at all (never a per-clip
  // listen failure — those are counted, see below).
  String _reviewError = '';

  // True once a review has landed (the list — or the
  // honest empty line — stands from then on).
  bool _reviewed = false;

  // The proposals as they stand, in timeline order.
  List<AutoSfxProposal> _proposals = const [];

  // How many selected proposals the cap left out of
  // the standing list (the sheet prints it).
  int _cappedCount = 0;

  // How many clips could not be listened to in the
  // last review, and the first failure's own words —
  // counted and shown, never silently skipped (the
  // Person Cutout bake's habit).
  int _listenFailures = 0;
  String _listenFailureText = '';

  // The proposals the user has unticked — the ones to
  // LEAVE OUT. Proposals compare by value, so a
  // re-review's rebuilt proposal is still recognised
  // as the one the user unticked.
  final Set<AutoSfxProposal> _unticked = {};

  // True while the Apply step is making the sounds.
  bool _applying = false;

  // The Apply failure that placed NOTHING, in plain
  // words ('' = none): when some sounds land, the
  // sheet closes with the counts instead.
  String _applyError = '';

  // A line for the user's last misstep ('' = none):
  // today, an Apply tap with nothing ticked.
  String _message = '';

  // Whether [proposal] is ticked for placing.
  bool _isTicked(AutoSfxProposal proposal) =>
      !_unticked.contains(proposal);

  // The ticked proposals, in timeline order.
  List<AutoSfxProposal> get _tickedProposals => [
        for (final proposal in _proposals)
          if (_isTicked(proposal)) proposal,
      ];

  // The Review flow: listen to each handed-in clip's
  // used window, then build the list from every kind's
  // evidence. Nothing is placed here — the list waits
  // for the user's ticks and the Apply tap (the
  // feature's design law).
  Future<void> _review() async {
    // Working on; earlier outcomes are stale now.
    setState(() {
      _reviewing = true;
      _reviewError = '';
      _message = '';
      _applyError = '';
    });
    // The loudness evidence, gathered clip by clip: a
    // clip that cannot be listened to is counted (with
    // the first failure's words kept), never silently
    // dropped and never allowed to sink the review.
    final loudness = <AutoSfxClipLoudness>[];
    var failures = 0;
    var failureText = '';
    for (final ask in widget.loudnessAsks) {
      try {
        // Listen to exactly the used window of the
        // clip's file (the Loud Moments ask).
        final series = await widget.momentFinder.measure(
          ask.sourcePath,
          start: ask.windowStart,
          duration: ask.windowLength,
        );
        loudness.add(
          AutoSfxClipLoudness(
            clipName: ask.clipName,
            timelineStart: ask.timelineStart,
            windowLength: ask.windowLength,
            seriesDb: series,
          ),
        );
      } catch (e) {
        // Counted, with the first one's real words.
        failures++;
        if (failureText.isEmpty) failureText = '$e';
      }
    }
    // The sheet may be gone by now.
    if (!mounted) return;
    // The review itself: the pure builder over all the
    // evidence (see engine/auto_sfx.dart).
    final review = buildAutoSfxReview(
      totalDuration: widget.totalDuration,
      boundaries: widget.boundaries,
      segments: widget.transcriptSegments,
      loudness: loudness,
      existingSoundStarts: widget.existingSoundStarts,
    );
    setState(() {
      _reviewing = false;
      _reviewed = true;
      _proposals = review.proposals;
      _cappedCount = review.cappedCount;
      _listenFailures = failures;
      _listenFailureText = failureText;
    });
  }

  // The Apply flow: make each ticked proposal's sound
  // (render it once per effect, copy it per placement —
  // a placement owns its copy, the library's rule),
  // then place the made ones through the caller's hand
  // as ONE undo step and close with the counts. A sound
  // that cannot be made is counted and named in the
  // outcome; when NONE can be made, the sheet stays
  // open with the real reason instead.
  Future<void> _apply() async {
    // The ticked set, in timeline order.
    final ticked = _tickedProposals;
    if (ticked.isEmpty) {
      // Nothing ticked: say so instead of silently
      // doing nothing (the Cut Silences habit).
      setState(() {
        _message = 'Tick at least one sound to place it.';
      });
      return;
    }
    // Making on; earlier outcome lines are stale now.
    setState(() {
      _applying = true;
      _applyError = '';
      _message = '';
    });
    // The renders, by effect id: an effect renders once
    // however many moments use it, and a failed render
    // is asked for once, not per proposal.
    final rendered = <String, String>{};
    final renderFailed = <String>{};
    // The made placements, ready for the state's hand.
    final entries =
        <({String path, String name, Duration at, Duration duration})>[];
    // The sounds that could not be made: their names,
    // and the first failure's own words.
    final failedNames = <String>[];
    var failureText = '';
    for (final proposal in ticked) {
      // The effect this proposal places (the selection
      // only ever names real effects).
      final effect = sfxEffectById(proposal.effectId)!;
      try {
        // The render: this effect's, made once.
        var path = rendered[effect.id];
        if (path == null) {
          // A render that already failed is not retried
          // within one Apply (it would fail the same).
          if (renderFailed.contains(effect.id)) {
            throw const SfxException('the sound could not be made');
          }
          try {
            path = await widget.sfxService.ensureRendered(effect);
          } catch (e) {
            renderFailed.add(effect.id);
            rethrow;
          }
          rendered[effect.id] = path;
        }
        // The placement's own copy of the render.
        final copy = await widget.sfxService.copyForProject(path);
        entries.add(
          (
            path: copy,
            name: effect.name,
            at: proposal.at,
            duration: effect.duration,
          ),
        );
      } catch (e) {
        // Counted and named; the rest still place.
        failedNames.add(effect.name);
        if (failureText.isEmpty) failureText = '$e';
      }
    }
    // The sheet may be gone by now (a long render on a
    // dismissed sheet): the placements were not made
    // into the state, so there is nothing to answer.
    if (!mounted) return;
    if (entries.isEmpty) {
      // Nothing could be made: stay open with the real
      // reason — the user can untick the broken sound
      // and try the rest, or close.
      setState(() {
        _applying = false;
        _applyError = 'None of the sounds could be made: '
            '$failureText';
      });
      return;
    }
    // The placement itself — the caller's ONE undo step.
    final placed = widget.onPlace(entries);
    // Close with the counts (see the file header).
    Navigator.of(context).pop(
      (placed: placed.length, failed: failedNames.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      // A key so tests can find the very sheet.
      child: Padding(
        key: const ValueKey<String>('auto-sfx-sheet'),
        padding: const EdgeInsets.all(16),
        // The content scrolls: a long suggestion list
        // runs taller than a short screen, and
        // overflowing is not an option (the Cutout
        // sheet's lesson).
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The sheet's name.
              Text(
                'Auto-place sounds',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              // What the review does, and the promise it
              // keeps: what it reads, what it suggests,
              // and that nothing is placed before Apply.
              const Text(
                'Reads your project and suggests library '
                'sounds at the moments that earn them: a '
                'Whoosh on every cut, word sounds from '
                'your captions, and an Impact Boom on '
                'each clip\u2019s loudest moment. Nothing '
                'is placed until you tap Place sounds — '
                'and one Undo takes them all back.',
              ),
              const SizedBox(height: 8),
              // The taste rules, printed before the list
              // exists: the gap, the cap, the edge guard.
              Text(
                'Sounds keep at least '
                '${autoSfxMinGap.inSeconds} seconds '
                'between them, at most '
                '$autoSfxMaxPlacements are placed at '
                'once, and none starts in the first or '
                'last half-second of the video.',
              ),
              const SizedBox(height: 8),
              // The keyword map, printed in full: the
              // review works by exactly these rules and
              // no others (built from the map itself, so
              // the words can never drift from the code).
              Text(_keywordMapText()),
              // Sounds already placed: they stay, and the
              // review keeps its distance from them.
              if (widget.existingSoundStarts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'You already have '
                  '${widget.existingSoundStarts.length} '
                  'sound${widget.existingSoundStarts.length == 1 ? '' : 's'} '
                  'placed — they stay untouched, and new '
                  'sounds keep their distance from them.',
                ),
              ],
              // Clips the listening gates skipped: said
              // plainly, with the count (their loud
              // moments are not guessed at).
              if (widget.skippedLoudClips > 0) ...[
                const SizedBox(height: 8),
                Text(
                  'Loud hits are only checked on clips '
                  'with sound at plain 1x speed — '
                  '${widget.skippedLoudClips} '
                  'clip${widget.skippedLoudClips == 1 ? ' was' : 's were'} '
                  'not listened to.',
                ),
              ],
              // No transcript: the honest limit, said
              // plainly, with the route to fix it — the
              // word moments are not silently skipped.
              if (widget.transcriptSegments == null) ...[
                const SizedBox(height: 12),
                const Text(
                  'Word moments are found from captions. '
                  'This project has no captions yet, so '
                  'this review can only check cuts and '
                  'loud moments.',
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey<String>('auto-sfx-make-captions'),
                  onPressed: () =>
                      Navigator.of(context).pop(autoSfxMakeCaptions),
                  icon: const Icon(Icons.closed_caption),
                  label: const Text('Make auto captions'),
                ),
              ],
              const SizedBox(height: 12),
              // Review: run the listening (disabled while
              // one is running). Before the first review
              // this is the sheet's one action; after one,
              // it listens again (the project may have
              // changed behind the sheet).
              FilledButton.icon(
                key: const ValueKey<String>('auto-sfx-review'),
                onPressed: _reviewing ? null : _review,
                icon: const Icon(Icons.auto_awesome),
                label: Text(
                  _reviewed ? 'Review again' : 'Review my project',
                ),
              ),
              // While the review runs: a small spinner
              // and its word.
              if (_reviewing) ...[
                const SizedBox(height: 8),
                const Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text('Listening to your clips…'),
                  ],
                ),
              ],
              // The review's failure, when it failed.
              if (_reviewError.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_reviewError),
              ],
              // The list, once a review has landed.
              if (_reviewed) ...[
                const SizedBox(height: 12),
                // Clips that could not be listened to in
                // this review: counted, with the first
                // failure's real words.
                if (_listenFailures > 0) ...[
                  Text(
                    '$_listenFailures '
                    'clip${_listenFailures == 1 ? '' : 's'} '
                    'could not be listened to: '
                    '$_listenFailureText',
                  ),
                  const SizedBox(height: 8),
                ],
                if (_proposals.isEmpty)
                  // An empty review is an outcome too,
                  // said in plain words.
                  const Text(
                    'No sounds to suggest — no cuts, '
                    'matching words or loud moments were '
                    'found.',
                  )
                else ...[
                  // The count line.
                  Text(
                    'Found ${_proposals.length} suggested '
                    'sound${_proposals.length == 1 ? '' : 's'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  // The cap, when it bit: the number left
                  // out is printed, not hidden.
                  if (_cappedCount > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                      'One review places at most '
                      '$autoSfxMaxPlacements — '
                      '$_cappedCount more '
                      '${_cappedCount == 1 ? 'was' : 'were'} '
                      'left out.',
                    ),
                  ],
                  // One tick-box row per proposal: its
                  // sound, its moment, its kind, and the
                  // evidence it rests on. The rows sit in
                  // transparent Material for the Cut
                  // Silences rows' reason: a
                  // CheckboxListTile over the sheet loses
                  // its ink without one.
                  for (var i = 0; i < _proposals.length; i++)
                    Material(
                      type: MaterialType.transparency,
                      child: CheckboxListTile(
                        key: ValueKey<String>('auto-sfx-row-$i'),
                        value: _isTicked(_proposals[i]),
                        onChanged: _applying
                            ? null
                            : (ticked) => setState(() {
                                  // Tick or untick this row
                                  // (a null answer counts as
                                  // unticked — the tile is
                                  // two-state here).
                                  if (ticked ?? false) {
                                    _unticked.remove(_proposals[i]);
                                  } else {
                                    _unticked.add(_proposals[i]);
                                  }
                                  // A fresh choice retires
                                  // the nothing-ticked line.
                                  _message = '';
                                }),
                        title: Text(
                          '${sfxEffectById(_proposals[i].effectId)?.name ?? _proposals[i].effectId} · '
                          '${_clockText(_proposals[i].at)} · '
                          '${_proposals[i].kind.label}',
                        ),
                        subtitle: _subtitleFor(_proposals[i]),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                      ),
                    ),
                  const SizedBox(height: 8),
                  // The summary line: what the TICKED set
                  // does — recomputed on every tick.
                  Text(
                    '${_tickedProposals.length} of '
                    '${_proposals.length} sounds will be placed',
                    key: const ValueKey<String>('auto-sfx-summary'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  // The nothing-ticked line, when an
                  // Apply tap earned it.
                  if (_message.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(_message),
                  ],
                  // The Apply failure that placed
                  // nothing, when one happened.
                  if (_applyError.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(_applyError),
                  ],
                  const SizedBox(height: 12),
                  // The two ways out: place what is
                  // ticked (the consequential button —
                  // filled), or close and change nothing.
                  Row(
                    children: [
                      FilledButton(
                        key: const ValueKey<String>('auto-sfx-apply'),
                        onPressed: _applying ? null : _apply,
                        child: Text(
                          _applying ? 'Making the sounds…' : 'Place sounds',
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: _applying
                            ? null
                            : () => Navigator.of(context).pop(),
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

  // One proposal's evidence, under its row: a
  // transition prints the cut it answers, a keyword the
  // word (or the question) it rests on, an impact its
  // measured height — and a winner of a same-instant
  // contest names the kind it beat, so the one-winner
  // rule is read, not just enforced.
  Widget _subtitleFor(AutoSfxProposal proposal) {
    // The evidence line, shaped by the kind.
    final evidence = switch (proposal.kind) {
      // A cut speaks for itself ("Cut to clip2.mp4").
      AutoSfxKind.transition => proposal.evidence,
      // A word moment names its word — or its question,
      // when the Ding is the one proposed.
      AutoSfxKind.keyword => proposal.effectId == autoSfxQuestionEffectId
          ? 'Question: \u201C${proposal.evidence}\u201D'
          : 'Word: \u201C${proposal.evidence}\u201D',
      // A loud moment prints its measured height.
      AutoSfxKind.impact => proposal.evidence,
    };
    // The beaten kind's line, when this proposal won
    // its instant against another kind.
    final beaten = proposal.beatKind;
    if (beaten == null) return Text(evidence);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(evidence),
        Text(
          'Chosen over the ${beaten.label} suggestion '
          'at the same moment',
        ),
      ],
    );
  }
}

// The keyword map as the sheet prints it: one clause
// per rule — its name, a few of its words, and the
// sound it earns — plus the question rule. Built from
// autoSfxKeywordRules itself, so the printed map IS
// the map the review works by.
String _keywordMapText() {
  // One clause per word rule.
  final clauses = <String>[
    for (final rule in autoSfxKeywordRules)
      '${rule.label} words '
          '(${rule.words.take(3).join(', ')}\u2026) '
          '\u2192 ${sfxEffectById(rule.effectId)?.name ?? rule.effectId}',
  ];
  // The question rule closes the list.
  clauses.add(
    'a question line (ends with ?) \u2192 '
    '${sfxEffectById(autoSfxQuestionEffectId)?.name ?? autoSfxQuestionEffectId}',
  );
  return 'Word sounds: ${clauses.join(' · ')}';
}

// A position on the timeline as a clock: "0:03.2" —
// minutes always shown, tenths kept, the Perfect Cuts
// sheet's row shape (mirrored here so this sheet
// stands on its own).
String _clockText(Duration d) {
  // Total length in fractional seconds.
  final totalSeconds = d.inMilliseconds / 1000;
  // Whole minutes contained in the duration.
  final minutes = totalSeconds ~/ 60;
  // Seconds left after removing the whole minutes.
  final seconds = totalSeconds - minutes * 60;
  return '$minutes:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
}
