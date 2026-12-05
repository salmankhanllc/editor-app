// prompter_script_test.dart — the Teleprompter script
// model and its reading settings (wave 72): word counts,
// first lines, the lenient save reader, and the settings'
// bounds — the pure facts the shelf, the editor and the
// record screen all quote.

import 'package:editor/models/prompter_script.dart';
import 'package:flutter_test/flutter_test.dart';

// A script built the way the tests need it, with the
// parts a case does not care about standing at plain
// defaults.
PrompterScript script({
  String id = 'script-1',
  String name = 'My Script',
  String text = 'Hello world',
  int updatedAtMs = 100,
}) {
  return PrompterScript(
    id: id,
    name: name,
    text: text,
    updatedAtMs: updatedAtMs,
  );
}

void main() {
  group('PrompterScript word count', () {
    test('counts runs of words split by any whitespace', () {
      expect(script(text: 'One two  three\nfour\tfive').wordCount, 5);
    });

    test('an empty or all-whitespace script holds no words', () {
      expect(script(text: '').wordCount, 0);
      expect(script(text: '  \n  ').wordCount, 0);
    });
  });

  group('PrompterScript first line', () {
    test('answers the first line that holds words, trimmed', () {
      expect(
        script(text: '\n\n  Hello there  \nSecond line').firstLine,
        'Hello there',
      );
    });

    test('an empty script answers an empty line', () {
      expect(script(text: ' \n ').firstLine, '');
    });
  });

  group('PrompterScript save round trip', () {
    test('toJson then tryParse rebuilds the same script', () {
      final original = script(
        id: 'script-9',
        name: 'Launch words',
        text: 'Line one\nLine two',
        updatedAtMs: 4242,
      );
      expect(PrompterScript.tryParse(original.toJson()), original);
    });

    test('tryParse refuses the wrong shapes, entry by entry', () {
      // Not a map at all.
      expect(PrompterScript.tryParse('nope'), isNull);
      expect(PrompterScript.tryParse(null), isNull);
      // A missing or blank id.
      expect(
        PrompterScript.tryParse({'name': 'N', 'text': 'T'}),
        isNull,
      );
      expect(
        PrompterScript.tryParse({'id': ' ', 'name': 'N', 'text': 'T'}),
        isNull,
      );
      // A blank name.
      expect(
        PrompterScript.tryParse({'id': 'x', 'name': ' ', 'text': 'T'}),
        isNull,
      );
      // No text, or blank text.
      expect(PrompterScript.tryParse({'id': 'x', 'name': 'N'}), isNull);
      expect(
        PrompterScript.tryParse({'id': 'x', 'name': 'N', 'text': ' '}),
        isNull,
      );
    });

    test('a missing stamp reads as the epoch, not a refusal', () {
      final parsed = PrompterScript.tryParse(
        {'id': 'x', 'name': 'N', 'text': 'Words'},
      );
      expect(parsed, isNotNull);
      expect(parsed!.updatedAtMs, 0);
    });
  });

  group('PrompterSettings', () {
    test('the defaults are the base pace and the standing size', () {
      const settings = PrompterSettings();
      expect(settings.speedFactor, PrompterSettings.defaultSpeedFactor);
      expect(settings.fontSize, PrompterSettings.defaultFontSize);
      expect(settings.lastScriptId, isNull);
    });

    test('copyWith clamps speed and size into their bounds', () {
      const settings = PrompterSettings();
      expect(
        settings.copyWith(speedFactor: 99).speedFactor,
        PrompterSettings.maxSpeedFactor,
      );
      expect(
        settings.copyWith(speedFactor: 0.01).speedFactor,
        PrompterSettings.minSpeedFactor,
      );
      expect(
        settings.copyWith(fontSize: 500).fontSize,
        PrompterSettings.maxFontSize,
      );
      expect(
        settings.copyWith(fontSize: 1).fontSize,
        PrompterSettings.minFontSize,
      );
    });

    test('copyWith can clear the last script id', () {
      const settings = PrompterSettings(lastScriptId: 'script-1');
      expect(settings.copyWith().lastScriptId, 'script-1');
      expect(settings.copyWith(clearLastScriptId: true).lastScriptId, isNull);
    });

    test('fromJson round-trips and defaults the damaged fields', () {
      const settings = PrompterSettings(
        speedFactor: 1.5,
        fontSize: 32,
        lastScriptId: 'script-7',
      );
      expect(PrompterSettings.fromJson(settings.toJson()), settings);
      // Not a map: the plain defaults.
      expect(PrompterSettings.fromJson('junk'), const PrompterSettings());
      expect(PrompterSettings.fromJson(null), const PrompterSettings());
      // Wrong-shaped fields default apart, and a wild
      // stored number is clamped, never trusted.
      final repaired = PrompterSettings.fromJson({
        'speedFactor': 42,
        'fontSize': 'big',
        'lastScriptId': 7,
      });
      expect(repaired.speedFactor, PrompterSettings.maxSpeedFactor);
      expect(repaired.fontSize, PrompterSettings.defaultFontSize);
      expect(repaired.lastScriptId, isNull);
    });
  });
}
