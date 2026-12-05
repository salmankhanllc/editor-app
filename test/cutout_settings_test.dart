// cutout_settings_test.dart — WAVE 73: Person Cutout's
// pure decisions, pinned exactly: the used-window limit,
// the outline's reading rate and read size, what counts
// as "a person is in this frame", the per-frame action,
// the settings' completeness, and the outcome line's
// words. These are the numbers the sheet prints before a
// bake starts, so a silent change here would be a lie
// told to the user — the tests make any change loud.

import 'package:editor/models/background_settings.dart';
import 'package:editor/models/cutout_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the used-window limit', () {
    test('a window of nothing is not allowed', () {
      expect(cutoutWindowAllowed(Duration.zero), isFalse);
    });

    test('a short window is allowed', () {
      expect(cutoutWindowAllowed(const Duration(seconds: 30)), isTrue);
    });

    test('exactly three minutes is allowed', () {
      expect(cutoutWindowAllowed(cutoutMaxWindow), isTrue);
      expect(cutoutMaxWindow, const Duration(seconds: 180));
    });

    test('one second past three minutes is refused', () {
      expect(
        cutoutWindowAllowed(const Duration(seconds: 181)),
        isFalse,
      );
    });
  });

  group('the reading rate', () {
    test('a short window reads 10 times a second', () {
      expect(cutoutFrameRateFor(const Duration(seconds: 10)), 10);
    });

    test('exactly one minute still reads 10 times a second', () {
      expect(cutoutFrameRateFor(const Duration(seconds: 60)), 10);
    });

    test('past a minute the rate halves to 5', () {
      expect(cutoutFrameRateFor(const Duration(seconds: 61)), 5);
      expect(cutoutFrameRateFor(const Duration(seconds: 180)), 5);
    });
  });

  group('the read size', () {
    test('a full HD frame reads at 720 wide, height following', () {
      // 1920x1080 scaled by 720/1920 = 0.375: 405 tall,
      // pinned down to the even 404.
      final size = cutoutReadSize(1920, 1080);
      expect(size.width, 720);
      expect(size.height, 404);
    });

    test('a 720p frame reads at the cap, height pinned even', () {
      // 1280x720 scaled by 0.5625: 405 tall, pinned to 404.
      final size = cutoutReadSize(1280, 720);
      expect(size.width, 720);
      expect(size.height, 404);
    });

    test('a frame already under the cap reads at its own size', () {
      final size = cutoutReadSize(640, 360);
      expect(size.width, 640);
      expect(size.height, 360);
    });

    test('an odd small size is pinned even', () {
      final size = cutoutReadSize(641, 361);
      expect(size.width, 640);
      expect(size.height, 360);
    });

    test('a portrait frame scales by its width too', () {
      // 1080x1920 scaled by 720/1080: 1280 tall, even already.
      final size = cutoutReadSize(1080, 1920);
      expect(size.width, 720);
      expect(size.height, 1280);
    });

    test('an unknown size reads as itself (the bake refuses it)', () {
      final size = cutoutReadSize(0, 0);
      expect(size.width, 0);
      expect(size.height, 0);
    });
  });

  group('what counts as a person in a frame', () {
    test('an empty frame holds nobody', () {
      expect(maskCountsAsPerson(0), isFalse);
      expect(
        cutoutFrameAction(0),
        CutoutFrameAction.keepOriginal,
      );
    });

    test('specks under the threshold hold nobody', () {
      expect(maskCountsAsPerson(0.0049), isFalse);
      expect(
        cutoutFrameAction(0.001),
        CutoutFrameAction.keepOriginal,
      );
    });

    test('the threshold itself counts as a person', () {
      expect(maskCountsAsPerson(cutoutPersonThreshold), isTrue);
      expect(cutoutPersonThreshold, 0.005);
    });

    test('a real person counts, and uses their mask', () {
      expect(maskCountsAsPerson(0.35), isTrue);
      expect(
        cutoutFrameAction(0.35),
        CutoutFrameAction.useMask,
      );
    });
  });

  group('the settings', () {
    test('the default choice is the blurred background', () {
      const settings = CutoutSettings();
      expect(settings.kind, CutoutBackgroundKind.blur);
      expect(settings.isComplete, isTrue);
    });

    test('an image background is incomplete until a photo is picked',
        () {
      const settings = CutoutSettings(kind: CutoutBackgroundKind.image);
      expect(settings.isComplete, isFalse);
      final picked = settings.copyWith(imagePath: '/photos/bg.jpg');
      expect(picked.isComplete, isTrue);
      expect(picked.imagePath, '/photos/bg.jpg');
    });

    test('clearImagePath takes the picked photo back off', () {
      const settings = CutoutSettings(
        kind: CutoutBackgroundKind.image,
        imagePath: '/photos/bg.jpg',
      );
      final cleared = settings.copyWith(clearImagePath: true);
      expect(cleared.imagePath, isNull);
      expect(cleared.isComplete, isFalse);
    });

    test('a colour choice carries its swatch through copyWith', () {
      const settings = CutoutSettings(kind: CutoutBackgroundKind.colour);
      final blue = settings.copyWith(colour: BackgroundColour.blue);
      expect(blue.kind, CutoutBackgroundKind.colour);
      expect(blue.colour, BackgroundColour.blue);
      expect(blue.isComplete, isTrue);
    });
  });

  group('the outcome line', () {
    test('every frame with a person: the plain made line', () {
      expect(
        cutoutOutcomeNote(
          framesTotal: 100,
          framesWithPerson: 100,
          framesKeptOriginal: 0,
        ),
        'Person cutout made \u2014 a new clip was added '
        'after this one.',
      );
    });

    test('some frames kept original: the counts are spoken', () {
      expect(
        cutoutOutcomeNote(
          framesTotal: 100,
          framesWithPerson: 80,
          framesKeptOriginal: 20,
        ),
        'Person cutout made \u2014 a new clip was added '
        'after this one. In 20 of 100 moments no person was '
        'seen, so the original picture was kept there.',
      );
    });
  });
}
