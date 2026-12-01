// brand_store_test.dart — the My Brand kit (wave 20): the store
// round-trips a kit (colours, logo path, title style id) over the
// shared string store, reads damaged saves leniently, and keeps
// its promises — at most 12 colours, no colour twice. Plus the
// models the kit touches: the logo placement's JSON and clamps,
// the title's custom brand colour (stored beside the built-in
// choice, winning only while set), and the background's.

import 'dart:convert';

import 'package:editor/models/background_settings.dart';
import 'package:editor/models/logo_settings.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/title_style_preset.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  group('BrandStore', () {
    test('round-trips a full kit', () async {
      // A fresh in-memory store and the kit store over it.
      final kv = MemoryKeyValueStore();
      final store = BrandStore(kv);
      // A kit with two colours, a logo and a title style.
      const kit = BrandKit(
        colours: [
          BrandColour(name: 'Sunset', argb: 0xFFEF6C00),
          BrandColour(name: 'Sky', argb: 0xFF42A5F5),
        ],
        logoPath: '/brand/logo_1_logo.png',
        titleStyleId: 'golden',
      );
      await store.save(kit);
      // What loads back is the kit that was saved.
      final loaded = await store.load();
      expect(loaded.colours, kit.colours);
      expect(loaded.logoPath, kit.logoPath);
      expect(loaded.titleStyleId, kit.titleStyleId);
      expect(loaded.hasLogo, isTrue);
    });

    test('an unsaved kit loads empty', () async {
      // Nothing stored: the empty kit, not an error.
      final store = BrandStore(MemoryKeyValueStore());
      final kit = await store.load();
      expect(kit.colours, isEmpty);
      expect(kit.logoPath, isNull);
      expect(kit.titleStyleId, isNull);
    });

    test('damaged saves read leniently', () async {
      // A store whose kit string is not JSON at all.
      final kv = MemoryKeyValueStore();
      await kv.setString('brand.kit', 'this is not json');
      expect((await BrandStore(kv).load()).colours, isEmpty);

      // A kit whose colour list mixes good entries with damage:
      // the good ones survive, in order; the rest fall away.
      await kv.setString(
        'brand.kit',
        jsonEncode({
          'colours': [
            {'name': 'Good', 'argb': 0xFF112233},
            {'name': 'No colour'},
            'junk',
            {'argb': 0xFF445566},
            {'name': 'Also good', 'argb': 0xFF778899},
          ],
          'logoPath': 42,
          'titleStyleId': '',
        }),
      );
      final kit = await BrandStore(kv).load();
      expect(kit.colours, const [
        BrandColour(name: 'Good', argb: 0xFF112233),
        BrandColour(name: 'Also good', argb: 0xFF778899),
      ]);
      // A non-string logo path and a blank style id read as unset.
      expect(kit.logoPath, isNull);
      expect(kit.titleStyleId, isNull);
    });

    test('the 12-colour cap holds at save and at add', () async {
      final kv = MemoryKeyValueStore();
      final store = BrandStore(kv);
      // Saving 15 colours keeps the FIRST 12.
      await store.save(BrandKit(colours: [
        for (var i = 0; i < 15; i++)
          BrandColour(name: 'C$i', argb: 0xFF000000 + i),
      ]));
      expect((await store.load()).colours.length, BrandStore.maxColours);
      // Adding to a full kit changes nothing: the kit handed
      // back is the full one, without the extra colour.
      final after = await store.addColour(
        const BrandColour(name: 'Extra', argb: 0xFFFFFFFF),
      );
      expect(after.colours.length, BrandStore.maxColours);
      expect(
        after.colours.any((colour) => colour.name == 'Extra'),
        isFalse,
      );
      expect((await store.load()).colours.length, BrandStore.maxColours);
    });

    test('addColour appends, dedupes by colour, removeColour removes',
        () async {
      final store = BrandStore(MemoryKeyValueStore());
      // The first add lands.
      final added = await store.addColour(
        const BrandColour(name: 'Sunset', argb: 0xFFEF6C00),
      );
      expect(added.colours, const [
        BrandColour(name: 'Sunset', argb: 0xFFEF6C00),
      ]);
      // The same COLOUR under another name is a duplicate: the
      // kit grows by colours, not by names.
      final dup = await store.addColour(
        const BrandColour(name: 'Orange', argb: 0xFFEF6C00),
      );
      expect(dup.colours.length, 1);
      expect((await store.load()).colours.length, 1);
      // Removing the colour takes it out.
      await store.removeColour(
        const BrandColour(name: 'Sunset', argb: 0xFFEF6C00),
      );
      expect((await store.load()).colours, isEmpty);
    });

    test('setLogoPath and setTitleStyleId keep the rest of the kit',
        () async {
      final store = BrandStore(MemoryKeyValueStore());
      await store.addColour(
        const BrandColour(name: 'Sunset', argb: 0xFFEF6C00),
      );
      // Setting the logo keeps the colours.
      await store.setLogoPath('/brand/logo_1_logo.png');
      var kit = await store.load();
      expect(kit.logoPath, '/brand/logo_1_logo.png');
      expect(kit.colours.length, 1);
      // Setting the style keeps both; clearing works by null.
      await store.setTitleStyleId('bigNews');
      kit = await store.load();
      expect(kit.titleStyleId, 'bigNews');
      expect(kit.logoPath, '/brand/logo_1_logo.png');
      await store.setLogoPath(null);
      await store.setTitleStyleId(null);
      kit = await store.load();
      expect(kit.logoPath, isNull);
      expect(kit.titleStyleId, isNull);
      expect(kit.colours.length, 1);
    });
  });

  group('LogoSettings', () {
    test('defaults: off, bottom right, 15 percent, fully solid', () {
      const logo = LogoSettings();
      expect(logo.enabled, isFalse);
      expect(logo.isUsed, isFalse);
      expect(logo.position, LogoPosition.bottomRight);
      expect(logo.sizePercent, 15);
      expect(logo.opacity, 100);
    });

    test('JSON round-trips', () {
      const logo = LogoSettings(
        enabled: true,
        position: LogoPosition.topLeft,
        sizePercent: 30,
        opacity: 55,
      );
      final back = LogoSettings.fromJson(logo.toJson());
      expect(back, logo);
      expect(back.isUsed, isTrue);
    });

    test('damaged JSON clamps into range and defaults the rest', () {
      final logo = LogoSettings.fromJson(const {
        'enabled': true,
        'position': 'somewhereElse',
        'sizePercent': 99,
        'opacity': -5,
      });
      expect(logo.enabled, isTrue);
      expect(logo.position, LogoPosition.bottomRight);
      expect(logo.sizePercent, LogoSettings.sizeMax);
      expect(logo.opacity, 0);
      // A wholly empty map is the default placement.
      expect(
        LogoSettings.fromJson(const <String, dynamic>{}),
        const LogoSettings(),
      );
    });

    test('a project carries its logo through JSON, and old saves '
        'load with no logo', () {
      // A project with the logo on survives its round-trip.
      final project = Project.empty().copyWith(
        logo: const LogoSettings(enabled: true, sizePercent: 22),
      );
      final back = Project.fromJson(project.toJson());
      expect(back.logo.enabled, isTrue);
      expect(back.logo.sizePercent, 22);
      // A save from before the logo existed has no logo key: it
      // loads as the default (off) placement.
      final oldJson = Project.empty().toJson()..remove('logo');
      expect(Project.fromJson(oldJson).logo, const LogoSettings());
    });
  });

  group('the title custom colour', () {
    test('unset by default: the built-in colour rules, byte for byte',
        () {
      const title = TitleSettings(text: 'Hi', color: TitleColor.red);
      expect(title.customArgb, isNull);
      expect(title.effectiveArgb, TitleColor.red.argb);
      // The stored JSON carries the key as null — old readers
      // ignore it, new readers see "no custom colour".
      expect(title.toJson()['customArgb'], isNull);
    });

    test('set: the custom colour wins and round-trips', () {
      const title = TitleSettings(
        text: 'Hi',
        color: TitleColor.red,
        customArgb: 0xFF33691E,
      );
      expect(title.effectiveArgb, 0xFF33691E);
      final back = TitleSettings.fromJson(title.toJson());
      expect(back.customArgb, 0xFF33691E);
      expect(back.color, TitleColor.red);
      // Clearing returns the title to its built-in colour.
      expect(title.copyWith(clearCustomArgb: true).customArgb, isNull);
      expect(
        title.copyWith(clearCustomArgb: true).effectiveArgb,
        TitleColor.red.argb,
      );
    });

    test('a save from before brand colours loads with none', () {
      // The wave-19 shape: every key except customArgb.
      final oldJson = const TitleSettings(text: 'Hi').toJson()
        ..remove('customArgb');
      expect(TitleSettings.fromJson(oldJson).customArgb, isNull);
    });

    test('applying a style recipe clears any custom colour', () {
      // A recipe names a built-in colour; a leftover brand colour
      // must not paint over it.
      const title = TitleSettings(
        text: 'Hi',
        customArgb: 0xFF33691E,
      );
      final applied = titleStylePresetById('golden')!.applyTo(title);
      expect(applied.customArgb, isNull);
      expect(applied.color, TitleColor.yellow);
      expect(applied.effectiveArgb, TitleColor.yellow.argb);
    });
  });

  group('the background custom colour', () {
    test('unset: the built-in colour formats as before', () {
      const background = BackgroundSettings(
        fill: BackgroundFill.colour,
        colour: BackgroundColour.blue,
      );
      expect(background.customArgb, isNull);
      expect(background.ffmpegColour, BackgroundColour.blue.ffmpegColour);
    });

    test('set: the custom colour formats and round-trips', () {
      const background = BackgroundSettings(
        fill: BackgroundFill.colour,
        colour: BackgroundColour.blue,
        customArgb: 0xFF33691E,
      );
      // ffmpeg's spelling of the same colour, alpha dropped.
      expect(background.ffmpegColour, '0x33691E');
      final back = BackgroundSettings.fromJson(background.toJson());
      expect(back.customArgb, 0xFF33691E);
      // Clearing returns to the built-in colour.
      expect(
        background.copyWith(clearCustomArgb: true).ffmpegColour,
        BackgroundColour.blue.ffmpegColour,
      );
    });

    test('a save from before brand colours loads with none', () {
      final oldJson = const BackgroundSettings().toJson()
        ..remove('customArgb');
      expect(BackgroundSettings.fromJson(oldJson).customArgb, isNull);
    });
  });
}
