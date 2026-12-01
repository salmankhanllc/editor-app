// export_name_test.dart — unit tests for the pure Gallery
// naming rules (lib/storage/export_name.dart, wave 69):
// cleanExportName (a typed name made legal for Android and
// Windows file names, with a fallback it can never fall
// below) and uniqueExportName (a taken name gaining " 2",
// " 3", … instead of overwriting the file already there).

import 'package:editor/storage/export_name.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('cleanExportName', () {
    // The fallback every test shares: the dated default the
    // app would have used.
    const fallback = 'Editor_20261201_223344.mp4';

    test('a plain name passes through untouched', () {
      expect(
        cleanExportName('My Video.mp4', fallback),
        'My Video.mp4',
      );
    });

    test('path separators are stripped, never kept', () {
      // A name must never smuggle a folder into the album.
      expect(
        cleanExportName('a/b\\c.mp4', fallback),
        'abc.mp4',
      );
    });

    test('the Windows reserved characters are stripped', () {
      expect(
        cleanExportName('My: Video? *Best* "Ever" <2026> |x|.mp4', fallback),
        'My Video Best Ever 2026 x.mp4',
      );
    });

    test('control characters are stripped', () {
      // NUL, unit separator and DEL ride in the raw string.
      expect(
        cleanExportName('A\u0000B\u001FC\u007F.mp4', fallback),
        'ABC.mp4',
      );
    });

    test('runs of whitespace collapse into single spaces', () {
      expect(
        cleanExportName('My    Big \t Video\n.mp4', fallback),
        'My Big Video.mp4',
      );
    });

    test('leading and trailing spaces and dots are trimmed', () {
      expect(
        cleanExportName('  ..My Video..  .mp4', fallback),
        'My Video.mp4',
      );
    });

    test('an empty name falls back', () {
      expect(cleanExportName('', fallback), fallback);
      expect(cleanExportName('   ', fallback), fallback);
    });

    test('a name of only illegal characters falls back', () {
      expect(cleanExportName('///:::???.mp4', fallback), fallback);
      expect(cleanExportName('....mp4', fallback), fallback);
    });

    test('punctuation with no letter or digit falls back', () {
      // Legal characters, but nothing a person can read as a
      // name (the panel's standing readability rule).
      expect(cleanExportName('--- ___.mp4', fallback), fallback);
    });

    test('a name with no extension is cleaned as a base', () {
      expect(cleanExportName('My: Video', fallback), 'My Video');
    });

    test('dots inside the base survive; only the last tail is '
        'the extension', () {
      expect(
        cleanExportName('my.video.final.mp4', fallback),
        'my.video.final.mp4',
      );
    });

    test('a long tail after the dot is not an extension', () {
      // "holiday" is seven letters: the whole text is the
      // base, and its inner dot survives cleaning.
      expect(
        cleanExportName('Trip.holiday', fallback),
        'Trip.holiday',
      );
    });

    test('Urdu letters survive cleaning', () {
      // Letters beyond ASCII are legal in file names and
      // count as a readable name — they must not fall back.
      expect(
        cleanExportName('میری ویڈیو.mp4', fallback),
        'میری ویڈیو.mp4',
      );
    });

    test('a base longer than the cap is cut at a word boundary', () {
      // 20 words of 5 letters + spaces = 119 characters; the
      // cap is 60, landing mid-word, so the name ends at the
      // last whole word inside the cap (word 10 ends at 59).
      final raw = '${List.filled(20, 'abcde').join(' ')}.mp4';
      final cleaned = cleanExportName(raw, fallback);
      expect(cleaned, '${List.filled(10, 'abcde').join(' ')}.mp4');
      expect(cleaned.length, lessThanOrEqualTo(60 + 4));
    });

    test('a single very long word is cut at the cap exactly', () {
      // No word boundary exists to prefer: the cap itself.
      final raw = '${'a' * 100}.mp4';
      expect(
        cleanExportName(raw, fallback),
        '${'a' * exportNameMaxBaseLength}.mp4',
      );
    });

    test('a base exactly at the cap is kept whole', () {
      final raw = '${'a' * exportNameMaxBaseLength}.mp4';
      expect(cleanExportName(raw, fallback), raw);
    });
  });

  group('uniqueExportName', () {
    test('a free name stands as it is', () {
      expect(
        uniqueExportName('My Video.mp4', (_) => false),
        'My Video.mp4',
      );
    });

    test('a taken name gains " 2" before the extension', () {
      final taken = {'My Video.mp4'};
      expect(
        uniqueExportName('My Video.mp4', taken.contains),
        'My Video 2.mp4',
      );
    });

    test('taken suffixes are walked until a free one stands', () {
      final taken = {'My Video.mp4', 'My Video 2.mp4', 'My Video 3.mp4'};
      expect(
        uniqueExportName('My Video.mp4', taken.contains),
        'My Video 4.mp4',
      );
    });

    test('an extension-less name takes the suffix on the end', () {
      final taken = {'Notes'};
      expect(uniqueExportName('Notes', taken.contains), 'Notes 2');
    });

    test('a name already wearing a suffix suffixes again', () {
      // "My Video 2.mp4" is a base like any other when IT is
      // the name that is taken.
      final taken = {'My Video 2.mp4'};
      expect(
        uniqueExportName('My Video 2.mp4', taken.contains),
        'My Video 2 2.mp4',
      );
    });
  });
}
