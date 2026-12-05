// ask_sheet_test.dart — WAVE 77: the Ask sheet over a
// host button, with recording hands.
//
// The sheet's contract under test: a typed job is
// matched and shown back in words BEFORE anything
// runs; "Do it" pops with the intent (the host routes
// it); an unmatched ask gets the honest block (fixed
// set, the AI Studio note) with the command list
// standing; a command that cannot run here shows its
// reason instead of a button; Undo runs in place and
// the outcome stands as a status line with the sheet
// still open.

import 'package:editor/models/ask_commands.dart';
import 'package:editor/ui/ask_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Pumps a fixed stretch of frames instead of
// pumpAndSettle (the panel tests' bounded pump).
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// The host: a button that opens the sheet the way the
// app's hosts do and hands its answer to [onAnswer].
Widget askHost({
  required void Function(AskIntent?) onAnswer,
  List<AskCommand> commands = askCommands,
  List<AskIntent> chipIntents = const [
    AskIntent.perfectCuts,
    AskIntent.autoCaptions,
    AskIntent.export,
  ],
  Map<AskIntent, String> unavailableReasons = const {},
  String? projectName,
  Future<String> Function(AskIntent)? onRunInPlace,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: FilledButton(
            key: const ValueKey<String>('open-ask'),
            onPressed: () async {
              // The sheet's answer, handed back.
              final answer = await showModalBottomSheet<AskIntent>(
                context: context,
                isScrollControlled: true,
                builder: (_) => AskSheet(
                  commands: commands,
                  chipIntents: chipIntents,
                  onRunInPlace: onRunInPlace,
                  unavailableReasons: unavailableReasons,
                  projectName: projectName,
                ),
              );
              onAnswer(answer);
            },
            child: const Text('Open Ask'),
          ),
        ),
      ),
    ),
  );
}

// Scrolls the sheet until the Do it button shows,
// then taps it (the confirm card can stand below the
// fold after a list-row choice scrolled the sheet).
Future<void> tapDoIt(WidgetTester tester) async {
  final button = find.byKey(const ValueKey<String>('ask-do-it'));
  await tester.scrollUntilVisible(
    button,
    80,
    scrollable: find
        .descendant(
          of: find.byKey(const ValueKey<String>('ask-sheet')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await pumpFrames(tester);
}

// Opens the sheet from the host button.
Future<void> openAsk(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('open-ask')));
  await pumpFrames(tester);
  expect(find.byKey(const ValueKey<String>('ask-sheet')), findsOneWidget);
}

// Scrolls the sheet until [finder] shows, then taps
// it (list rows can stand below the fold).
Future<void> tapInSheet(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    80,
    scrollable: find
        .descendant(
          of: find.byKey(const ValueKey<String>('ask-sheet')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await pumpFrames(tester);
}

void main() {
  testWidgets('a typed job is shown back in words, then Do it '
      'answers with its intent', (tester) async {
    // The sheet's answer, recorded.
    AskIntent? answer;
    var answered = false;
    await tester.pumpWidget(askHost(
      onAnswer: (intent) {
        answer = intent;
        answered = true;
      },
    ));
    await openAsk(tester);
    // Type the job and ask.
    await tester.enterText(
      find.byKey(const ValueKey<String>('ask-input')),
      'remove the pauses',
    );
    await tester.tap(find.byKey(const ValueKey<String>('ask-submit')));
    await pumpFrames(tester);
    // The confirm card stands, naming the tool and
    // its promise — and nothing has run yet.
    expect(find.byKey(const ValueKey<String>('ask-match')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('ask-match-line')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('ask-match-line')))
          .data,
      contains('Perfect Cuts'),
    );
    expect(answered, isFalse);
    // Do it: the sheet pops with the intent.
    await tester.tap(find.byKey(const ValueKey<String>('ask-do-it')));
    await pumpFrames(tester);
    expect(answered, isTrue);
    expect(answer, AskIntent.perfectCuts);
    expect(find.byKey(const ValueKey<String>('ask-sheet')), findsNothing);
  });

  testWidgets('Not this clears the card and keeps the words',
      (tester) async {
    await tester.pumpWidget(askHost(onAnswer: (_) {}));
    await openAsk(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('ask-input')),
      'export it',
    );
    await tester.tap(find.byKey(const ValueKey<String>('ask-submit')));
    await pumpFrames(tester);
    expect(find.byKey(const ValueKey<String>('ask-match')), findsOneWidget);
    // Not this: the card goes, the words stay.
    await tester.tap(find.byKey(const ValueKey<String>('ask-not-this')));
    await pumpFrames(tester);
    expect(find.byKey(const ValueKey<String>('ask-match')), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey<String>('ask-input')))
          .controller
          ?.text,
      'export it',
    );
  });

  testWidgets('a chip fills its example and stands its card',
      (tester) async {
    await tester.pumpWidget(askHost(onAnswer: (_) {}));
    await openAsk(tester);
    // The Auto Captions chip.
    await tester.tap(
      find.byKey(const ValueKey<String>('ask-chip-autoCaptions')),
    );
    await pumpFrames(tester);
    // The input wears the chip's example wording, and
    // the card names Auto Captions.
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey<String>('ask-input')))
          .controller
          ?.text,
      'Add captions',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('ask-match-line')))
          .data,
      contains('Auto Captions'),
    );
  });

  testWidgets('an unmatched ask gets the honest block, with the '
      'whole set standing', (tester) async {
    await tester.pumpWidget(askHost(onAnswer: (_) {}));
    await openAsk(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('ask-input')),
      'make it viral',
    );
    await tester.tap(find.byKey(const ValueKey<String>('ask-submit')));
    await pumpFrames(tester);
    // The honest block: fixed set + the AI Studio
    // note, and no confirm card.
    expect(
      find.byKey(const ValueKey<String>('ask-unmatched')),
      findsOneWidget,
    );
    expect(find.textContaining('AI Studio key'), findsOneWidget);
    expect(find.textContaining('no AI service'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('ask-match')), findsNothing);
    // The whole set stands as tappable rows.
    expect(
      find.byKey(const ValueKey<String>('ask-command-perfectCuts')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('ask-command-teleprompter')),
      findsOneWidget,
    );
  });

  testWidgets('a command that cannot run here shows its reason, '
      'never a Do it', (tester) async {
    await tester.pumpWidget(askHost(
      onAnswer: (_) {},
      unavailableReasons: const {
        AskIntent.clipper: 'PlayCut is a Home door \u2014 it starts '
            'a new project from a link.',
      },
    ));
    await openAsk(tester);
    // Choose PlayCut from the list.
    await tapInSheet(
      tester,
      find.byKey(const ValueKey<String>('ask-command-clipper')),
    );
    // The card stands with the reason where the
    // button would be.
    expect(
      find.byKey(const ValueKey<String>('ask-unavailable')),
      findsOneWidget,
    );
    expect(
      find.textContaining('PlayCut is a Home door'),
      findsWidgets,
    );
    expect(find.byKey(const ValueKey<String>('ask-do-it')), findsNothing);
  });

  testWidgets('Undo runs in place: the outcome stands and the '
      'sheet stays open', (tester) async {
    // The in-place runs, recorded.
    final ran = <AskIntent>[];
    // Whether the sheet has answered (it must not —
    // it is still open).
    var answered = false;
    await tester.pumpWidget(askHost(
      onAnswer: (_) => answered = true,
      onRunInPlace: (intent) async {
        ran.add(intent);
        return 'Undone \u2014 the last change is reversed.';
      },
    ));
    await openAsk(tester);
    // Choose Undo from the list and do it.
    await tapInSheet(
      tester,
      find.byKey(const ValueKey<String>('ask-command-undo')),
    );
    await tapDoIt(tester);
    // The run happened, its words stand, and the
    // sheet is still open (no answer popped).
    expect(ran, [AskIntent.undo]);
    expect(find.byKey(const ValueKey<String>('ask-status')), findsOneWidget);
    expect(
      find.textContaining('Undone \u2014 the last change'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('ask-sheet')), findsOneWidget);
    expect(answered, isFalse);
  });

  testWidgets('on Home the project name folds into the line',
      (tester) async {
    await tester.pumpWidget(askHost(
      onAnswer: (_) {},
      projectName: 'Beach Trip',
    ));
    await openAsk(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('ask-input')),
      'remove the pauses',
    );
    await tester.tap(find.byKey(const ValueKey<String>('ask-submit')));
    await pumpFrames(tester);
    // The line names the project that would open.
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('ask-match-line')))
          .data,
      startsWith('I\u2019ll open \u201CBeach Trip\u201D, then open '
          'Perfect Cuts'),
    );
  });
}
