// teleprompter_screen_test.dart — the Teleprompter door
// (wave 72) as a user walks it: the empty shelf, writing
// and saving a script, the record flow end to end
// (countdown → recording → scroll → pause → stop → the
// result that starts a project), the camera that cannot
// be had, and the line wrap the band is drawn from —
// all over the fake camera and probe, so no test touches
// a phone.

import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/prompter_camera.dart';
import 'package:editor/models/prompter_script.dart';
import 'package:editor/models/prompter_scroll.dart';
import 'package:editor/storage/prompter_scripts_store.dart';
import 'package:editor/main.dart';
import 'package:editor/ui/teleprompter_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// A long script: thirty short lines, so the wrapped
// lines run well past the band and the scroll has
// somewhere to travel.
String longScriptText() {
  return [for (var i = 1; i <= 30; i++) 'Line $i of the reading'].join('\n');
}

// Seeds a store (over a fresh memory shelf) with one
// script and answers the store and the script.
Future<(PrompterScriptsStore, PrompterScript)> seededStore({
  String text = 'Hello camera, this is my script.',
  String name = 'Greeting',
}) async {
  final store = PrompterScriptsStore(MemoryKeyValueStore());
  final script = PrompterScript(
    id: 'script-seed',
    name: name,
    text: text,
    updatedAtMs: 10,
  );
  await store.addScript(script);
  return (store, script);
}

// Pumps [seconds] of fake time one second at a time, so
// the record view's ticker sees the same heartbeat a
// phone would give it.
Future<void> pumpSeconds(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

// Pushes the Teleprompter screen from a host, the way
// the shell does, keeping the result it pops with.
class TeleprompterPushHost {
  // The result the push answered with (null until pop).
  TeleprompterResult? popped;

  // True once the push's future completed.
  bool poppedSet = false;
}

Future<TeleprompterPushHost> pushScreen(
  WidgetTester tester, {
  required PrompterScriptsStore store,
  required PrompterCamera camera,
  MediaProbe? probe,
}) async {
  final host = TeleprompterPushHost();
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          host.popped = await Navigator.of(context).push<TeleprompterResult>(
            MaterialPageRoute<TeleprompterResult>(
              builder: (_) => TeleprompterScreen(
                store: store,
                camera: camera,
                probe: probe ?? FakeMediaProbe(),
              ),
            ),
          );
          host.poppedSet = true;
        },
        child: const Text('Open Teleprompter'),
      ),
    ),
  ));
  await tester.tap(find.text('Open Teleprompter'));
  await tester.pumpAndSettle();
  return host;
}

void main() {
  group('the shelf and the editor', () {
    testWidgets('the empty shelf offers the first script', (tester) async {
      final store = PrompterScriptsStore(MemoryKeyValueStore());
      await pushScreen(tester, store: store, camera: FakePrompterCamera());
      // The empty state stands with its offer.
      expect(find.text('No scripts yet'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('prompter-new-script')),
        findsOneWidget,
      );
    });

    testWidgets('writing and saving a script shelves it', (tester) async {
      final store = PrompterScriptsStore(MemoryKeyValueStore());
      await pushScreen(tester, store: store, camera: FakePrompterCamera());
      // New script → the editor.
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-new-script')),
      );
      await tester.pumpAndSettle();
      // Blank words cannot be saved: the save is refused
      // and the editor stands.
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-editor-save')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('prompter-editor-text')),
        findsOneWidget,
      );
      // The refusal's snackbar stands over the buttons;
      // put it away before writing (a real user reads it
      // and it goes — the test does the same by hand).
      ScaffoldMessenger.of(
        tester.element(find.byType(TeleprompterScreen)),
      ).hideCurrentSnackBar();
      await tester.pumpAndSettle();
      // Write the words (no name: the first line names it).
      await tester.enterText(
        find.byKey(const ValueKey<String>('prompter-editor-text')),
        'Welcome to my channel\nToday we build a table',
      );
      await tester.pumpAndSettle();
      // The live estimate counts the words.
      expect(find.textContaining('9 words'), findsOneWidget);
      // Save → back at the shelf, the script standing on
      // it under its first line's name (the name line and
      // the opening-line preview both read it).
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-editor-save')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Welcome to my channel'), findsWidgets);
      // And the store itself holds it (the save, not the
      // screen, is the truth).
      final shelf = await store.load();
      expect(shelf.length, 1);
      expect(shelf.single.name, 'Welcome to my channel');
      expect(shelf.single.wordCount, 9);
    });

    testWidgets('a saved script reopens in the editor with its words',
        (tester) async {
      final (store, script) = await seededStore();
      await pushScreen(tester, store: store, camera: FakePrompterCamera());
      // The card stands with the script's facts.
      expect(find.text('Greeting'), findsOneWidget);
      expect(find.textContaining('6 words'), findsOneWidget);
      // Tap the card → the editor, holding the words.
      await tester.tap(
        find.byKey(ValueKey<String>('prompter-script-${script.id}')),
      );
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('prompter-editor-text')),
      );
      expect(field.controller!.text, script.text);
    });
  });

  group('the record flow', () {
    testWidgets(
        'countdown, recording, pause and stop hand back the result',
        (tester) async {
      final (store, script) = await seededStore(text: longScriptText());
      final camera = FakePrompterCamera();
      final host = await pushScreen(
        tester,
        store: store,
        camera: camera,
      );
      // The card's Record button → the record view.
      await tester.tap(
        find.byKey(ValueKey<String>('prompter-record-${script.id}')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('prompter-record-view')),
        findsOneWidget,
      );
      expect(camera.opened, isTrue);
      // The band stands with the script's first line.
      expect(
        find.byKey(const ValueKey<String>('prompter-band')),
        findsOneWidget,
      );
      expect(find.text('Line 1 of the reading'), findsOneWidget);
      // Record → the countdown stands at 3, the camera
      // not yet rolling.
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-record-button')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('prompter-countdown')),
        findsOneWidget,
      );
      expect(find.text('3'), findsOneWidget);
      expect(camera.startCalls, 0);
      // Three seconds land the recording: the camera is
      // rolling and the clock stands.
      await pumpSeconds(tester, 3);
      expect(camera.startCalls, 1);
      expect(camera.recording, isTrue);
      expect(
        find.byKey(const ValueKey<String>('prompter-elapsed')),
        findsOneWidget,
      );
      // Two more seconds: the clock has moved.
      await pumpSeconds(tester, 2);
      expect(find.text('0:02'), findsOneWidget);
      // A tap on the words pauses the scroll (the chip
      // says so); another resumes it (the chip goes).
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-band')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('prompter-paused-chip')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-band')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('prompter-paused-chip')),
        findsNothing,
      );
      // Stop → the screen pops with the recording's facts
      // (the fake probe's canned ones) and the script's
      // name.
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-record-button')),
      );
      await tester.pumpAndSettle();
      expect(host.poppedSet, isTrue);
      expect(host.popped, isNotNull);
      expect(host.popped!.filePath, camera.recordedPath);
      expect(host.popped!.duration, const Duration(seconds: 6));
      expect(host.popped!.width, 1280);
      expect(host.popped!.height, 720);
      expect(host.popped!.scriptName, 'Greeting');
      expect(camera.recording, isFalse);
    });

    testWidgets('the countdown can be cancelled before it lands',
        (tester) async {
      final (store, script) = await seededStore();
      final camera = FakePrompterCamera();
      await pushScreen(tester, store: store, camera: camera);
      await tester.tap(
        find.byKey(ValueKey<String>('prompter-record-${script.id}')),
      );
      await tester.pumpAndSettle();
      // Start the countdown, then cancel it with the
      // same button.
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-record-button')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('prompter-countdown')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-record-button')),
      );
      await tester.pump();
      // Back at ready: no countdown, and the camera never
      // rolled.
      expect(
        find.byKey(const ValueKey<String>('prompter-countdown')),
        findsNothing,
      );
      expect(camera.startCalls, 0);
      await pumpSeconds(tester, 4);
      expect(camera.startCalls, 0);
    });

    testWidgets('the speed stepper moves the pace and saves it',
        (tester) async {
      final (store, script) = await seededStore();
      await pushScreen(tester, store: store, camera: FakePrompterCamera());
      await tester.tap(
        find.byKey(ValueKey<String>('prompter-record-${script.id}')),
      );
      await tester.pumpAndSettle();
      // The standing pace is the base one.
      expect(find.text('1.0×'), findsOneWidget);
      // One step faster: the label moves, and the saved
      // settings (read back from the store) move with it.
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-speed-plus')),
      );
      await tester.pumpAndSettle();
      expect(find.text('1.25×'), findsOneWidget);
      expect((await store.loadSettings()).speedFactor, 1.25);
      // The script stands remembered as the last used.
      expect((await store.loadSettings()).lastScriptId, script.id);
    });

    testWidgets('a camera that cannot be had says why, and leaves',
        (tester) async {
      final (store, script) = await seededStore();
      final camera = FakePrompterCamera(
        openError: const PrompterCameraException(
          'Camera permission was not given.',
        ),
      );
      await pushScreen(tester, store: store, camera: camera);
      await tester.tap(
        find.byKey(ValueKey<String>('prompter-record-${script.id}')),
      );
      await tester.pumpAndSettle();
      // The named reason stands where the preview would.
      expect(
        find.byKey(const ValueKey<String>('prompter-unavailable')),
        findsOneWidget,
      );
      expect(find.text('Camera permission was not given.'), findsOneWidget);
      // Back returns to the shelf, scripts intact.
      await tester.tap(
        find.byKey(const ValueKey<String>('prompter-unavailable-back')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Greeting'), findsOneWidget);
    });
  });

  group('the line wrap', () {
    testWidgets('wraps words at the band width and keeps blank lines',
        (tester) async {
      // A 20px style in the test font: each glyph stands
      // an em wide, so a 30px band fits one short word
      // and no pair — the wrap must split every word
      // onto its own line.
      const style = TextStyle(fontSize: 20);
      expect(
        wrapPrompterLines('aa bb cc', style, 30),
        ['aa', 'bb', 'cc'],
      );
      // A blank source line stands as a blank scroll
      // line between its neighbours.
      expect(
        wrapPrompterLines('aa\n\nbb', style, 300),
        ['aa', '', 'bb'],
      );
      // An empty script wraps to one empty line.
      expect(wrapPrompterLines('', style, 300), ['']);
      // A wide band keeps a short line whole.
      expect(
        wrapPrompterLines('aa bb', style, 300),
        ['aa bb'],
      );
    });
  });

  group('the Home door', () {
    testWidgets('the Teleprompter card opens the door', (tester) async {
      await tester.pumpWidget(EditorApp(
        keyValueStore: MemoryKeyValueStore(),
        thumbnailService: FakeThumbnailService(),
        filterPreviewService: FakeFilterPreviewService(),
        prompterCamera: FakePrompterCamera(),
      ));
      await tester.pumpAndSettle();
      // The door card stands on Home; bring it into view
      // and press it.
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('home-teleprompter')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('home-teleprompter')),
      );
      await tester.pumpAndSettle();
      // The Teleprompter shelf stands (empty, first run).
      expect(find.text('No scripts yet'), findsOneWidget);
    });
  });
}
