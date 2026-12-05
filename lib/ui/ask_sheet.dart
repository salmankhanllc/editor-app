// ask_sheet.dart — the Ask panel (wave 77): type a
// job in plain words, Ask shows the real tool it
// picked, and only the "Do it" tap runs it.
//
// Ask is a QUICK-COMMAND panel, and the sheet says so
// in plain words: the matching is a fixed, visible
// command set (models/ask_commands.dart) that runs on
// this phone — no AI service, no key, nothing sent
// anywhere. What Ask adds over the buttons is only
// the routing: every command opens the SAME sheet or
// panel its own button opens, with that tool's own
// confirmations untouched (Perfect Cuts still lists
// before it cuts; Auto SFX still lists before it
// places). Ask itself changes nothing in the project.
//
// How the sheet answers (the Perfect Cuts sheet's
// idiom — a sheet pops with its answer and the caller
// routes):
//   * a navigation command's "Do it" pops the sheet
//     with that AskIntent; the host (the editor, or
//     the Home shell) then opens the real flow;
//   * Undo and Redo are the exceptions: they have no
//     screen to open, so they run IN PLACE through
//     the host's onInPlaceRun hand, the sheet stays
//     open, and the outcome stands as a status line;
//   * closing any other way answers null.
//
// A command the matcher understands but that cannot
// run HERE (PlayCut inside a project; a project job
// on Home with no project yet) is never hidden and
// never faked: it stands in the list with its reason,
// and choosing it shows the reason instead of a
// "Do it" button.

import 'package:material_ui/material_ui.dart';

import '../models/ask_commands.dart';

/// The Ask sheet. See the file header for how it
/// answers and what is handed in.
class AskSheet extends StatefulWidget {
  const AskSheet({
    super.key,
    required this.commands,
    required this.chipIntents,
    required this.onRunInPlace,
    this.unavailableReasons = const {},
    this.projectName,
  });

  /// The commands offered here, in list order (the
  /// host filters the full set to its context — the
  /// editor offers the project jobs, Home adds its
  /// doors).
  final List<AskCommand> commands;

  /// The intents standing as quick chips under the
  /// input — the common jobs, one tap to the confirm
  /// card.
  final List<AskIntent> chipIntents;

  /// Runs an in-place command (Undo / Redo) against
  /// the host's real state and answers the outcome in
  /// plain words for the sheet's status line. Null
  /// when this host has no in-place commands — it
  /// then owes those intents an entry in
  /// [unavailableReasons] instead.
  final Future<String> Function(AskIntent intent)? onRunInPlace;

  /// Why a recognised command cannot run here, by
  /// intent (absent = it can). The reason is shown
  /// verbatim — it is the honest answer, written by
  /// the host that knows the obstacle.
  final Map<AskIntent, String> unavailableReasons;

  /// The project a project command would open (the
  /// Home shell's most recent project), folded into
  /// its confirm line. Null in the editor, where the
  /// project already stands open.
  final String? projectName;

  @override
  State<AskSheet> createState() => _AskSheetState();
}

// The sheet's state: the typed words, the command
// they matched (standing in the confirm card), the
// unmatched flag for the last submit, the last
// in-place outcome, and whether an in-place run is
// in flight.
class _AskSheetState extends State<AskSheet> {
  // The input's controller (the chips write the
  // chosen command's example into it).
  final TextEditingController _controller = TextEditingController();

  // The command standing in the confirm card, or
  // null when no answer stands.
  AskCommand? _matched;

  // True when the last submit matched nothing: the
  // honest unmatched block stands.
  bool _unmatched = false;

  // The last in-place run's outcome, in words
  // ('' = none standing).
  String _status = '';

  // True while an in-place run (Undo / Redo) works.
  bool _running = false;

  @override
  void dispose() {
    // The field's controller dies with the sheet.
    _controller.dispose();
    super.dispose();
  }

  // The reason a command cannot run here, or null
  // when it can.
  String? _reasonFor(AskCommand command) =>
      widget.unavailableReasons[command.intent];

  // Submits the typed words: match them against the
  // offered set and stand the answer (the confirm
  // card, or the unmatched block).
  void _submit() {
    // Empty words ask nothing.
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    // The match over THIS sheet's offered set.
    final match = matchAskCommand(text, catalogue: widget.commands);
    setState(() {
      _matched = match;
      _unmatched = match == null;
      _status = '';
    });
  }

  // Chooses a command directly (a chip or a list
  // row): its example wording fills the input — what
  // the user sees is exactly what Ask understood —
  // and its confirm card stands.
  void _choose(AskCommand command) {
    _controller.text = command.example;
    setState(() {
      _matched = command;
      _unmatched = false;
      _status = '';
    });
  }

  // Clears the standing answer (the confirm card's
  // "Not this"): the words stay in the input, ready
  // to be edited and asked again.
  void _clearAnswer() {
    setState(() {
      _matched = null;
      _unmatched = false;
      _status = '';
    });
  }

  // The confirm card's "Do it": an in-place command
  // runs here and reports as the status line; any
  // other command pops the sheet with its intent and
  // the host opens the real flow.
  Future<void> _doIt() async {
    // The command standing in the card.
    final command = _matched;
    if (command == null) return;
    // In place (Undo / Redo): run through the host's
    // hand and stand its words.
    if (command.staysOpen) {
      // The host owes an in-place hand for these (see
      // the widget's contract); without one there is
      // nothing honest to do.
      final run = widget.onRunInPlace;
      if (run == null) return;
      setState(() => _running = true);
      // The outcome, in the host's plain words.
      final outcome = await run(command.intent);
      // The sheet may be gone by now.
      if (!mounted) return;
      setState(() {
        _running = false;
        _matched = null;
        _status = outcome;
      });
      return;
    }
    // Navigation: pop with the intent; the host
    // routes it into the real flow.
    Navigator.of(context).pop(command.intent);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      // A key so tests can find the very sheet.
      child: Padding(
        key: const ValueKey<String>('ask-sheet'),
        padding: const EdgeInsets.all(16),
        // The content scrolls: the command list runs
        // taller than a short screen (the Cutout
        // sheet's lesson).
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The sheet's name, with its honest
              // subtitle built in: quick commands, in
              // plain words.
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ask \u2014 quick commands',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  // The plain way out.
                  IconButton(
                    key: const ValueKey<String>('ask-close'),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              // What Ask is, said plainly: it opens the
              // real tool for the job, on this phone,
              // and the tool's own OK still comes first
              // wherever the tool asks for one.
              const Text(
                'Type a job in plain words and Ask opens '
                'the real tool for it \u2014 tools that '
                'change your video still show their list '
                'for your OK first. Ask runs quick '
                'commands on this phone: no AI service, '
                'nothing is sent anywhere.',
              ),
              const SizedBox(height: 12),
              // The ask row: the words and the Ask
              // button (Enter on the keyboard asks too).
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('ask-input'),
                      controller: _controller,
                      decoration: const InputDecoration(
                        labelText: 'What do you want to do?',
                        hintText: 'remove the pauses',
                        border: OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.go,
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey<String>('ask-submit'),
                    onPressed: _submit,
                    child: const Text('Ask'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // The quick chips: the common jobs, one
              // tap to their confirm cards. A chip
              // stands only when its command is offered
              // in this sheet (the host's context).
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final command in widget.commands)
                    if (widget.chipIntents.contains(command.intent))
                      ActionChip(
                        key: ValueKey<String>(
                          'ask-chip-${command.intent.name}',
                        ),
                        label: Text(command.chipLabel ?? command.name),
                        onPressed: () => _choose(command),
                      ),
                ],
              ),
              // The standing answer, whichever it is.
              if (_status.isNotEmpty) ...[
                const SizedBox(height: 12),
                _statusLine(),
              ],
              if (_matched != null) ...[
                const SizedBox(height: 12),
                _answerCard(_matched!),
              ],
              if (_unmatched) ...[
                const SizedBox(height: 12),
                _unmatchedBlock(),
              ],
              const SizedBox(height: 16),
              // The whole offered set, standing visible
              // — Ask's contract is a FIXED set, so the
              // set is printed, not hidden behind the
              // matcher.
              const Text(
                'Everything Ask can do',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              for (final command in widget.commands)
                ListTile(
                  key: ValueKey<String>('ask-command-${command.intent.name}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(command.name),
                  subtitle: Text(
                    _reasonFor(command) ?? command.blurb,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _choose(command),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // The in-place outcome line (an Undo or Redo just
  // ran): what happened, in the host's words.
  Widget _statusLine() {
    return Container(
      key: const ValueKey<String>('ask-status'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(_status),
    );
  }

  // The answer card for a matched command: the
  // sentence saying what Ask will open (with the
  // project folded in on Home), then "Do it" — or,
  // when the command cannot run here, the reason
  // instead of a button.
  Widget _answerCard(AskCommand command) {
    // Why it cannot run here, if it cannot.
    final reason = _reasonFor(command);
    return Container(
      key: const ValueKey<String>(
        // One key for the card; the unavailable twin
        // gets its own below.
        'ask-match',
      ),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The promise, in words, before anything
          // runs.
          Text(
            command.describe(projectName: widget.projectName),
            key: const ValueKey<String>('ask-match-line'),
          ),
          const SizedBox(height: 8),
          if (reason != null)
            // Cannot run here: the reason stands where
            // the button would — recognised, explained,
            // never faked.
            Text(
              reason,
              key: const ValueKey<String>('ask-unavailable'),
            )
          else
            Row(
              children: [
                // The run itself.
                FilledButton(
                  key: const ValueKey<String>('ask-do-it'),
                  onPressed: _running ? null : _doIt,
                  child: const Text('Do it'),
                ),
                const SizedBox(width: 8),
                // The way back to the words.
                TextButton(
                  key: const ValueKey<String>('ask-not-this'),
                  onPressed: _clearAnswer,
                  child: const Text('Not this'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  // The unmatched answer: honest about the fixed set,
  // pointing at the list below, and naming where
  // free-form asking will come from — a later add-on,
  // not something this panel pretends to be.
  Widget _unmatchedBlock() {
    return Container(
      key: const ValueKey<String>('ask-unmatched'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Text(
        'Ask doesn\u2019t have a quick command for that '
        'yet. It understands the fixed set of jobs '
        'listed below \u2014 tap one and Ask will show '
        'you what it does before it runs. Free-form AI '
        'editing, where you can ask for anything at '
        'all, comes with the AI Studio key \u2014 that '
        'add-on isn\u2019t in the app yet.',
      ),
    );
  }
}
