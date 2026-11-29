// photo_edit_test.dart — unit tests for the photo edit model
// (lib/models/photo_edit.dart) and its remembered save
// (lib/storage/photo_store.dart): the JSON round-trip, the lenient
// load (old/damaged saves must still read), and the store's rules
// (a deleted photo reads as no save; the save never lands in the
// video projects' keys).

import 'dart:convert';
import 'dart:io';

import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/sticker_settings.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/photo_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  group('PhotoEdit JSON', () {
    // A fully-loaded edit: every field off its default.
    PhotoEdit fullEdit() => const PhotoEdit(
          sourcePath: '/photos/beach.jpg',
          sourceWidth: 4000,
          sourceHeight: 3000,
          filter: FilterSettings(
            preset: VideoFilterPreset.goldenHour,
            intensity: 0.6,
            brightness: 0.1,
            sharpen: 30,
            warmth: -20,
          ),
          title: TitleSettings(
            text: 'Beach Day',
            position: TitlePosition.bottom,
            size: TitleSize.large,
            color: TitleColor.yellow,
            style: TitleStyle.outline,
          ),
          sticker: StickerSettings(
            badge: StickerBadge.like,
            position: TitlePosition.top,
            size: TitleSize.small,
          ),
          canvas: PhotoCanvas.portrait45,
          quarterTurns: 1,
          flipH: true,
        );

    test('a full edit round-trips through JSON exactly', () {
      // Out as JSON and back: every field must survive.
      final edit = fullEdit();
      final back = PhotoEdit.fromJson(
        (jsonDecode(jsonEncode(edit.toJson())) as Map)
            .cast<String, dynamic>(),
      );
      expect(back.sourcePath, '/photos/beach.jpg');
      expect(back.sourceWidth, 4000);
      expect(back.sourceHeight, 3000);
      expect(back.filter.preset, VideoFilterPreset.goldenHour);
      expect(back.filter.intensity, 0.6);
      expect(back.filter.brightness, 0.1);
      expect(back.filter.sharpen, 30);
      expect(back.filter.warmth, -20);
      expect(back.title.text, 'Beach Day');
      expect(back.title.position, TitlePosition.bottom);
      expect(back.title.size, TitleSize.large);
      expect(back.title.color, TitleColor.yellow);
      expect(back.title.style, TitleStyle.outline);
      expect(back.sticker.badge, StickerBadge.like);
      expect(back.sticker.position, TitlePosition.top);
      expect(back.sticker.size, TitleSize.small);
      expect(back.canvas, PhotoCanvas.portrait45);
      expect(back.quarterTurns, 1);
      expect(back.flipH, isTrue);
    });

    test('a minimal edit round-trips with its defaults', () {
      // Just a path: everything else is a default, and stays one.
      const edit = PhotoEdit(sourcePath: '/photos/plain.jpg');
      final back = PhotoEdit.fromJson(
        (jsonDecode(jsonEncode(edit.toJson())) as Map)
            .cast<String, dynamic>(),
      );
      expect(back.sourcePath, '/photos/plain.jpg');
      expect(back.sourceWidth, 0);
      expect(back.filter.preset, VideoFilterPreset.none);
      expect(back.title.hasTitle, isFalse);
      expect(back.sticker.hasSticker, isFalse);
      expect(back.canvas, PhotoCanvas.original);
      expect(back.quarterTurns, 0);
      expect(back.flipH, isFalse);
      expect(back.isNeutral, isTrue);
    });

    test('missing sub-maps and numbers fall back to defaults', () {
      // A save carrying ONLY the path (the shape an older or
      // hand-damaged save might have) must still load.
      final back = PhotoEdit.fromJson({'sourcePath': '/photos/old.jpg'});
      expect(back.sourcePath, '/photos/old.jpg');
      expect(back.sourceWidth, 0);
      expect(back.sourceHeight, 0);
      expect(back.filter.preset, VideoFilterPreset.none);
      expect(back.title.text, '');
      expect(back.sticker.emoji, '');
      expect(back.canvas, PhotoCanvas.original);
      expect(back.quarterTurns, 0);
      expect(back.flipH, isFalse);
    });

    test('unknown enum names fall back to the defaults', () {
      // A canvas name from some other version reads as Original;
      // out-of-range quarter turns wrap into 0–3.
      final back = PhotoEdit.fromJson({
        'sourcePath': '/photos/x.jpg',
        'canvas': 'panorama3000',
        'quarterTurns': 5,
      });
      expect(back.canvas, PhotoCanvas.original);
      expect(back.quarterTurns, 1);
    });

    test('an emoji sticker round-trips', () {
      // The emoji half of the sticker choice (the badge half is
      // covered by the full round-trip above).
      const edit = PhotoEdit(
        sourcePath: '/photos/x.jpg',
        sticker: StickerSettings(emoji: '🔥'),
      );
      final back = PhotoEdit.fromJson(
        (jsonDecode(jsonEncode(edit.toJson())) as Map)
            .cast<String, dynamic>(),
      );
      expect(back.sticker.emoji, '🔥');
      expect(back.sticker.badge, isNull);
      expect(back.sticker.hasSticker, isTrue);
    });

    test('isNeutral tracks look, shape and turns together', () {
      // A title/sticker alone does NOT make the edit non-neutral
      // (neutrality is about the base picture, overlays aside).
      const withTitle = PhotoEdit(
        sourcePath: '/photos/x.jpg',
        title: TitleSettings(text: 'Hi'),
      );
      expect(withTitle.isNeutral, isTrue);
      // Each base change breaks neutrality on its own.
      expect(
        const PhotoEdit(
          sourcePath: '/photos/x.jpg',
          filter: FilterSettings(preset: VideoFilterPreset.vivid),
        ).isNeutral,
        isFalse,
      );
      expect(
        const PhotoEdit(
          sourcePath: '/photos/x.jpg',
          canvas: PhotoCanvas.square11,
        ).isNeutral,
        isFalse,
      );
      expect(
        const PhotoEdit(sourcePath: '/photos/x.jpg', quarterTurns: 2)
            .isNeutral,
        isFalse,
      );
      expect(
        const PhotoEdit(sourcePath: '/photos/x.jpg', flipH: true)
            .isNeutral,
        isFalse,
      );
    });
  });

  group('PhotoStore', () {
    // A real photo file in a temp folder (the store checks the
    // file still exists), removed when the group ends.
    late Directory dir;
    late File photoFile;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('photo_store_');
      photoFile = File('${dir.path}/beach.jpg');
      await photoFile.writeAsBytes(const [1, 2, 3]);
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('save then load returns the same edit', () async {
      // The remembered save, through the memory store.
      final kv = MemoryKeyValueStore();
      final store = PhotoStore(kv);
      final edit = PhotoEdit(
        sourcePath: photoFile.path,
        sourceWidth: 4000,
        sourceHeight: 3000,
        canvas: PhotoCanvas.square11,
        quarterTurns: 3,
      );
      await store.save(edit);
      final back = await store.load();
      expect(back, isNotNull);
      expect(back!.sourcePath, photoFile.path);
      expect(back.sourceWidth, 4000);
      expect(back.canvas, PhotoCanvas.square11);
      expect(back.quarterTurns, 3);
    });

    test('nothing saved reads as null', () async {
      // A fresh store has no remembered photo.
      expect(await PhotoStore(MemoryKeyValueStore()).load(), isNull);
    });

    test('damaged JSON reads as null, never a crash', () async {
      // Garbage under the key: "no remembered photo".
      final kv = MemoryKeyValueStore();
      kv.data['photo.current'] = 'this is not json {';
      expect(await PhotoStore(kv).load(), isNull);
      // A JSON value of the wrong shape: same answer.
      kv.data['photo.current'] = '[1,2,3]';
      expect(await PhotoStore(kv).load(), isNull);
      // A map without a usable source path: same answer.
      kv.data['photo.current'] = '{"canvas":"square11"}';
      expect(await PhotoStore(kv).load(), isNull);
    });

    test('a deleted photo reads as no save', () async {
      // Save an edit, then delete the photo itself: the resume
      // must not offer a photo that is gone.
      final kv = MemoryKeyValueStore();
      final store = PhotoStore(kv);
      await store.save(PhotoEdit(sourcePath: photoFile.path));
      expect(await store.load(), isNotNull);
      await photoFile.delete();
      expect(await store.load(), isNull);
    });

    test('clear removes the save', () async {
      // After clear, the next load reads as no remembered photo.
      final kv = MemoryKeyValueStore();
      final store = PhotoStore(kv);
      await store.save(PhotoEdit(sourcePath: photoFile.path));
      await store.clear();
      expect(await store.load(), isNull);
    });

    test('the save lives under its own key only', () async {
      // The photo save must never touch the video side's keys
      // (the current project, the project library) — photos are
      // not video projects.
      final kv = MemoryKeyValueStore();
      await PhotoStore(kv).save(PhotoEdit(sourcePath: photoFile.path));
      expect(kv.data.keys, ['photo.current']);
    });
  });
}
