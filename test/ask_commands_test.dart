// ask_commands_test.dart — WAVE 77: the Ask quick
// commands' intent matcher, tested purely (the model
// has no Flutter in it).
//
// The cases are the feature's honesty contract: the
// jobs sal named must land on the tools he named
// them for; near-miss phrasings must land on the
// NEARER tool, not just any tool ("edit the captions"
// is the Captions panel, not Auto Captions; "download
// this youtube video" is PlayCut, not Export); and
// requests outside the fixed set must match NOTHING,
// so the sheet can give its honest unmatched answer
// instead of guessing.

import 'package:editor/models/ask_commands.dart';
import 'package:flutter_test/flutter_test.dart';

// The intent a sentence matches, or null.
AskIntent? intentOf(String text) => matchAskCommand(text)?.intent;

void main() {
  group('the named jobs land on their tools', () {
    test('remove the pauses is Perfect Cuts', () {
      expect(intentOf('remove the pauses'), AskIntent.perfectCuts);
      expect(intentOf('Remove the pauses!'), AskIntent.perfectCuts);
      expect(intentOf('cut out the repeated lines and bad takes'),
          AskIntent.perfectCuts);
      expect(intentOf('perfect cuts'), AskIntent.perfectCuts);
    });

    test('add captions is Auto Captions', () {
      expect(intentOf('add captions'), AskIntent.autoCaptions);
      expect(intentOf('make captions for this'), AskIntent.autoCaptions);
      expect(intentOf('add subtitles'), AskIntent.autoCaptions);
    });

    test('cut silences is Cut Silences', () {
      expect(intentOf('cut the silences'), AskIntent.cutSilences);
      expect(intentOf('remove the silent parts'), AskIntent.cutSilences);
      expect(intentOf('silences'), AskIntent.cutSilences);
    });

    test('sounds at the good moments is Auto SFX', () {
      expect(intentOf('put sounds at the good moments'),
          AskIntent.autoSfx);
      expect(intentOf('auto sfx'), AskIntent.autoSfx);
    });

    test('sound effects browsing is the library', () {
      expect(intentOf('browse sound effects'), AskIntent.sfxLibrary);
      expect(intentOf('add sound effects'), AskIntent.sfxLibrary);
      expect(intentOf('find a sound'), AskIntent.sfxLibrary);
    });

    test('make a post is the Post Generator', () {
      expect(intentOf('make a post for this video'),
          AskIntent.postGenerator);
      expect(intentOf('give me hashtags'), AskIntent.postGenerator);
      expect(intentOf('write a description and hashtags'),
          AskIntent.postGenerator);
    });

    test('cut out the person is Person Cutout', () {
      expect(intentOf('cut out the person'), AskIntent.personCutout);
      expect(intentOf('remove the background'), AskIntent.personCutout);
      expect(intentOf('change the background'), AskIntent.personCutout);
    });

    test('make it louder is Volume', () {
      expect(intentOf('make it louder'), AskIntent.volume);
      expect(intentOf('turn up the volume'), AskIntent.volume);
    });

    test('add music is Music', () {
      expect(intentOf('add music'), AskIntent.music);
      expect(intentOf('background music'), AskIntent.music);
    });

    test('export it is Export', () {
      expect(intentOf('export it'), AskIntent.export);
      expect(intentOf('save the video'), AskIntent.export);
      expect(intentOf('export'), AskIntent.export);
    });

    test('undo and redo are themselves', () {
      expect(intentOf('undo that'), AskIntent.undo);
      expect(intentOf('undo'), AskIntent.undo);
      expect(intentOf('redo that'), AskIntent.redo);
      expect(intentOf('put it back'), AskIntent.redo);
    });

    test('the Home doors match too', () {
      expect(intentOf('clip a video from a link'), AskIntent.clipper);
      expect(intentOf('open the teleprompter'),
          AskIntent.teleprompter);
      expect(intentOf('read a script while I record'),
          AskIntent.teleprompter);
    });
  });

  group('near misses land on the nearer tool', () {
    test('edit the captions is the Captions panel, not Auto Captions',
        () {
      expect(intentOf('edit the captions'), AskIntent.editCaptions);
      expect(intentOf('fix captions'), AskIntent.editCaptions);
      expect(intentOf('captions'), AskIntent.editCaptions);
    });

    test('download a youtube video is PlayCut, not Export', () {
      expect(intentOf('download this youtube video'),
          AskIntent.clipper);
    });

    test('the music being quiet is Volume, not Music', () {
      expect(intentOf('the music is too quiet'), AskIntent.volume);
    });

    test('remove pauses and silences: the longer phrase wins', () {
      // "remove the pauses" (Perfect Cuts, three words)
      // and "silences" (Cut Silences, one word) both
      // appear; the specific phrase carries it.
      expect(intentOf('remove the pauses and the silences'),
          AskIntent.perfectCuts);
    });
  });

  group('outside the set matches nothing', () {
    test('free-form asks match nothing', () {
      expect(intentOf('make it viral'), isNull);
      expect(intentOf('zoom in on the speaker'), isNull);
      expect(intentOf('add a rainbow transition'), isNull);
      expect(intentOf('make the video better'), isNull);
    });

    test('empty and noise match nothing', () {
      expect(intentOf(''), isNull);
      expect(intentOf('   '), isNull);
      expect(intentOf('asdf qwer'), isNull);
    });

    test('words inside other words do not match', () {
      // Token matching: "post" inside "postpone" and
      // "cut" inside "cute" are not commands.
      expect(intentOf('postpone this'), isNull);
      expect(intentOf('a cute video'), isNull);
    });
  });

  group('the set itself', () {
    test('every intent has exactly one command', () {
      for (final intent in AskIntent.values) {
        expect(askCommandFor(intent), isNotNull, reason: '$intent');
      }
      expect(askCommands.length, AskIntent.values.length);
    });

    test('every command matches its own example', () {
      // The example the chips and list rows put in the
      // input must be understood as that very command —
      // what the user sees is what Ask understood.
      for (final command in askCommands) {
        expect(
          matchAskCommand(command.example)?.intent,
          command.intent,
          reason: '${command.name}: "${command.example}"',
        );
      }
    });

    test('every confirm line starts with I\u2019ll', () {
      // describe() folds a project name into the line
      // by cutting that head off — the head must stand.
      for (final command in askCommands) {
        expect(command.confirmLine.startsWith('I\u2019ll '), isTrue,
            reason: command.name);
      }
    });

    test('describe folds the project name in for project commands',
        () {
      final perfect = askCommandFor(AskIntent.perfectCuts)!;
      expect(
        perfect.describe(projectName: 'Beach Trip'),
        startsWith('I\u2019ll open \u201CBeach Trip\u201D, then open '
            'Perfect Cuts'),
      );
      // No name: the plain line.
      expect(perfect.describe(), perfect.confirmLine);
    });

    test('describe leaves the Home doors unfolded', () {
      // PlayCut and the Teleprompter START projects —
      // naming one would be a lie about what opens.
      final clipper = askCommandFor(AskIntent.clipper)!;
      expect(
        clipper.describe(projectName: 'Beach Trip'),
        clipper.confirmLine,
      );
    });
  });
}
