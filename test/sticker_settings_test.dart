// sticker_settings_test.dart — the sticker model's three kinds
// (wave 39 added the third): an emoji, a graphic badge, or one
// of the user's OWN photos (My Stickers). One slot, one sticker:
// the panels choose a kind by clearing the other two in the
// same copyWith, and these tests pin the model's half of that
// rule — the fields, the clearing flags, the JSON round-trip,
// and the legacy saves that predate photo stickers.

import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the photo kind (imagePath)', () {
    test('the default sticker has no photo and no sticker at all', () {
      const sticker = StickerSettings();
      expect(sticker.imagePath, '');
      expect(sticker.hasSticker, isFalse);
    });

    test('a photo alone is a sticker', () {
      const sticker = StickerSettings(imagePath: '/stickers/a.png');
      expect(sticker.hasSticker, isTrue);
      expect(sticker.emoji, '');
      expect(sticker.badge, isNull);
    });

    test('copyWith sets the photo; clearImage removes it', () {
      const empty = StickerSettings();
      final withPhoto = empty.copyWith(imagePath: '/stickers/a.png');
      expect(withPhoto.imagePath, '/stickers/a.png');
      // A plain copyWith keeps the photo (only the flag clears).
      expect(withPhoto.copyWith(size: TitleSize.large).imagePath,
          '/stickers/a.png');
      final cleared = withPhoto.copyWith(clearImage: true);
      expect(cleared.imagePath, '');
      expect(cleared.hasSticker, isFalse);
    });
  });

  group('one slot: choosing a kind clears the others', () {
    // The three transitions the panels perform, in the panels'
    // own copyWith shapes — pinned here at the model level so
    // the rule can never quietly drift in one panel only.
    test('photo -> emoji: the emoji tap clears badge and photo', () {
      const photo = StickerSettings(
        imagePath: '/stickers/a.png',
        badge: StickerBadge.like,
      );
      final next = photo.copyWith(
        emoji: '🔥',
        clearBadge: true,
        clearImage: true,
      );
      expect(next.emoji, '🔥');
      expect(next.badge, isNull);
      expect(next.imagePath, '');
    });

    test('emoji -> badge: the badge tap clears emoji and photo', () {
      const emoji = StickerSettings(
        emoji: '🔥',
        imagePath: '/stickers/a.png',
      );
      final next = emoji.copyWith(
        emoji: '',
        badge: StickerBadge.subscribe,
        clearImage: true,
      );
      expect(next.emoji, '');
      expect(next.badge, StickerBadge.subscribe);
      expect(next.imagePath, '');
    });

    test('badge -> photo: the thumbnail tap clears emoji and badge', () {
      const badge = StickerSettings(badge: StickerBadge.share);
      final next = badge.copyWith(
        emoji: '',
        clearBadge: true,
        imagePath: '/stickers/a.png',
      );
      expect(next.emoji, '');
      expect(next.badge, isNull);
      expect(next.imagePath, '/stickers/a.png');
      expect(next.hasSticker, isTrue);
    });
  });

  group('JSON', () {
    test('a photo sticker round-trips whole', () {
      const sticker = StickerSettings(
        imagePath: '/stickers/sticker_1_cat.png',
        position: TitlePosition.top,
        size: TitleSize.large,
        timing: TitleTiming.first5s,
      );
      final back = StickerSettings.fromJson(sticker.toJson());
      expect(back.imagePath, '/stickers/sticker_1_cat.png');
      expect(back.position, TitlePosition.top);
      expect(back.size, TitleSize.large);
      expect(back.timing, TitleTiming.first5s);
      expect(back.hasSticker, isTrue);
    });

    test('an emoji sticker saves an empty photo path (shape kept)', () {
      const sticker = StickerSettings(emoji: '🔥');
      expect(sticker.toJson()['imagePath'], '');
      final back = StickerSettings.fromJson(sticker.toJson());
      expect(back.emoji, '🔥');
      expect(back.imagePath, '');
    });

    test('a legacy save with no imagePath key loads with no photo',
        () {
      // A save written before photo stickers existed: every key
      // but imagePath (and motion, the other lenient read).
      final back = StickerSettings.fromJson({
        'emoji': '⭐',
        'badge': null,
        'position': 'center',
        'size': 'small',
        'timing': 'wholeVideo',
        'motion': null,
      });
      expect(back.emoji, '⭐');
      expect(back.imagePath, '');
      expect(back.hasSticker, isTrue);
    });
  });
}
