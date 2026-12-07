// wave89_look_test.dart — WAVE 89: Match a Look's
// pure heart (engine/look_matcher.dart) and its
// shelf (storage/look_store.dart). The measurement
// is pinned with SYNTHETIC frames whose truth is
// known — a red set must answer a red accent, a grey
// set must answer monochrome, a warm set the warm
// grade, and a dark set spread across every hue must
// answer NO invented colour. The store is pinned
// over the memory key-value store: a saved look
// survives a round trip (a fresh store over the same
// values — the restart shape), deletes cleanly, and
// the cap holds.

import 'dart:typed_data';

import 'package:editor/engine/look_matcher.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/look_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// A solid-colour frame of [w]x[h] pixels.
FramePixels solidFrame(int r, int g, int b, {int w = 16, int h = 16}) {
  // The pixel bytes, filled with the one colour.
  final rgba = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    rgba[i * 4] = r;
    rgba[i * 4 + 1] = g;
    rgba[i * 4 + 2] = b;
    rgba[i * 4 + 3] = 255;
  }
  return FramePixels(width: w, height: h, rgba: rgba);
}

// [count] solid frames of one colour — a video that
// wears one colour throughout.
List<FramePixels> solidSet(int r, int g, int b, {int count = 6}) {
  return [for (var i = 0; i < count; i++) solidFrame(r, g, b)];
}

// A colour's hue in degrees, for the tolerance
// checks (the matcher's own conversion, read back).
double hueOf(int argb) {
  return rgbToHsv(
    (argb >> 16) & 0xFF,
    (argb >> 8) & 0xFF,
    argb & 0xFF,
  ).h;
}

// The circular distance between two hues.
double hueDistance(double a, double b) {
  var d = (a - b).abs() % 360;
  if (d > 180) d = 360 - d;
  return d;
}

void main() {
  group('the measurement', () {
    test('a red-dominant set answers a red accent', () {
      // Six frames of a strong red: saturation 0.88,
      // hue 0 — the accent must come back red.
      final m = measureLook(solidSet(255, 30, 30));
      expect(m.accentArgb, isNotNull);
      expect(hueDistance(hueOf(m.accentArgb!), 0), lessThan(12));
      expect(m.colourName, 'strong red');
      expect(m.monochrome, isFalse);
      // The summary speaks the measured words.
      expect(m.summaryLine, startsWith('Main colour: strong red'));
    });

    test('a teal set answers a teal accent', () {
      // The synthetic reference colour of the real
      // proof too: 0x008080, hue 180.
      final m = measureLook(solidSet(0, 128, 128));
      expect(m.accentArgb, isNotNull);
      expect(hueDistance(hueOf(m.accentArgb!), 180), lessThan(12));
      expect(m.colourName, contains('teal'));
    });

    test('a grey set answers monochrome', () {
      // No colour anywhere: white accent, the
      // black-and-white grade, the monochrome words.
      final m = measureLook(solidSet(128, 128, 128));
      expect(m.monochrome, isTrue);
      expect(m.accentArgb, 0xFFFFFFFF);
      expect(m.grade, VideoFilterPreset.blackAndWhite);
      expect(m.colourName, 'monochrome');
      expect(m.toneName, 'monochrome');
    });

    test('a warm set answers the warm grade', () {
      // Four warm-leaning colours (reds well above
      // blues in every frame): the tone is warm
      // whatever the hues are.
      final m = measureLook([
        solidFrame(240, 180, 90),
        solidFrame(230, 120, 80),
        solidFrame(200, 90, 60),
        solidFrame(250, 200, 140),
        solidFrame(215, 140, 70),
        solidFrame(235, 160, 100),
      ]);
      expect(m.warmth, greaterThan(lookWarmthMin));
      expect(m.grade, VideoFilterPreset.warm);
      expect(m.toneName, 'warm');
    });

    test('a bright neutral set answers the clean grade', () {
      // Bright frames with real but balanced colour
      // (light blue, pale yellow, lilac, mint, pink,
      // sky): red-minus-blue averages near zero and
      // the brightness is high, so the tone is bright
      // and clean — not warm, not monochrome.
      final m = measureLook([
        solidFrame(200, 230, 240),
        solidFrame(240, 230, 200),
        solidFrame(230, 200, 240),
        solidFrame(200, 240, 220),
        solidFrame(240, 200, 220),
        solidFrame(210, 225, 245),
      ]);
      expect(m.monochrome, isFalse);
      expect(m.grade, VideoFilterPreset.brightClean);
      expect(m.toneName, 'bright and clean');
    });

    test('a dark set spread over every hue invents no colour', () {
      // Six dark frames, one hue each, evenly: no
      // hue leads the crowd, so the honest answer is
      // no accent, no grade, the neutral words.
      final m = measureLook([
        solidFrame(90, 30, 30),
        solidFrame(30, 90, 30),
        solidFrame(30, 30, 90),
        solidFrame(90, 90, 30),
        solidFrame(30, 90, 90),
        solidFrame(90, 30, 90),
      ]);
      expect(m.monochrome, isFalse);
      expect(m.accentArgb, isNull);
      expect(m.colourName, 'no single colour');
      expect(m.grade, isNull);
      expect(m.toneName, 'neutral');
    });

    test('no frames at all answers the neutral look', () {
      // An empty reading: nothing measured, nothing
      // invented.
      final m = measureLook(const []);
      expect(m.accentArgb, isNull);
      expect(m.grade, isNull);
      expect(m.colourName, 'no single colour');
    });

    test('grey pixels never vote for a hue', () {
      // A frame half strong red, half mid grey: the
      // grey half carries no hue, so the accent is
      // still the red (and the mean saturation stays
      // high enough to not read monochrome).
      final rgba = Uint8List(16 * 16 * 4);
      for (var i = 0; i < 16 * 16; i++) {
        final red = i.isEven;
        rgba[i * 4] = red ? 255 : 128;
        rgba[i * 4 + 1] = red ? 20 : 128;
        rgba[i * 4 + 2] = red ? 20 : 128;
        rgba[i * 4 + 3] = 255;
      }
      final m = measureLook([
        for (var i = 0; i < 6; i++)
          FramePixels(width: 16, height: 16, rgba: rgba),
      ]);
      expect(m.accentArgb, isNotNull);
      expect(hueDistance(hueOf(m.accentArgb!), 0), lessThan(12));
    });
  });

  group('the frame spread and the names', () {
    test('six frames spread across the video', () {
      // The middle of each sixth of a minute.
      expect(
        lookFramePositions(const Duration(seconds: 60)),
        [
          const Duration(seconds: 5),
          const Duration(seconds: 15),
          const Duration(seconds: 25),
          const Duration(seconds: 35),
          const Duration(seconds: 45),
          const Duration(seconds: 55),
        ],
      );
      // No length: the start alone.
      expect(lookFramePositions(Duration.zero), [Duration.zero]);
    });

    test('a look is named for its reference', () {
      expect(lookNameFor('Big Jets'), 'Look — Big Jets');
      // A long title is cut with an ellipsis.
      final long = lookNameFor('A' * 60);
      expect(long, startsWith('Look — '));
      expect(long, endsWith('…'));
      expect(long.length, lessThan(45));
      // Nothing to name it for: the plain fallback.
      expect(lookNameFor('  '), 'Look — a video');
    });

    test('the colour names walk the wheel', () {
      expect(lookColourName(0), 'red');
      expect(lookColourName(30), 'orange');
      expect(lookColourName(60), 'yellow');
      expect(lookColourName(120), 'green');
      expect(lookColourName(180), 'teal');
      expect(lookColourName(220), 'blue');
      expect(lookColourName(270), 'purple');
      expect(lookColourName(320), 'pink');
      expect(lookColourName(355), 'red');
    });
  });

  group('the built style', () {
    test('a measurement becomes the standing clip shape', () {
      // A red warm measurement builds a style: the
      // measured accent and grade on the boxed title,
      // medium captions, the face framing.
      const m = LookMeasurement(
        accentArgb: 0xFFE53935,
        grade: VideoFilterPreset.warm,
        monochrome: false,
        meanSaturation: 0.8,
        warmth: 0.2,
        brightness: 0.5,
        colourName: 'strong red',
        toneName: 'warm',
      );
      final style = buildLookStyle(id: 'look-1', name: 'Look — X', measurement: m);
      expect(style.id, 'look-1');
      expect(style.accentArgb, 0xFFE53935);
      expect(style.grade, VideoFilterPreset.warm);
      expect(style.titleStyle, TitleStyle.clipper);
      expect(style.titleSize, TitleSize.large);
      expect(style.titleTiming, TitleTiming.wholeVideo);
      expect(style.captionSize, CaptionSize.medium);
      expect(style.layout, ClipLayoutPreference.autoFace);
      expect(style.blurb, m.summaryLine);
      // A look is never a built-in: byId does not
      // answer it (the sheet resolves it from the
      // shelf instead).
      expect(ClipStyle.byId('look-1'), isNull);
    });
  });

  group('the shelf', () {
    // One look to save, built the way the screen
    // builds it.
    SavedLook look(String id) => SavedLook(
          id: id,
          name: 'Look — $id',
          accentArgb: 0xFFE53935,
          grade: VideoFilterPreset.warm,
          summary: 'Main colour: strong red · Tone: warm',
        );

    test('a saved look survives a store round trip', () async {
      // Save through one store, read through a FRESH
      // store over the same values — the restart
      // shape: the look must stand whole.
      final kv = MemoryKeyValueStore();
      await LookStore(kv).add(look('look-1'));
      final back = await LookStore(kv).load();
      expect(back, hasLength(1));
      expect(back.single.id, 'look-1');
      expect(back.single.accentArgb, 0xFFE53935);
      expect(back.single.grade, VideoFilterPreset.warm);
      expect(back.single.summary, contains('strong red'));
    });

    test('a look with no colour and no grade round-trips too', () async {
      // The neutral measurement's answers: null
      // accent, null grade — both must survive.
      final kv = MemoryKeyValueStore();
      await LookStore(kv).add(const SavedLook(
        id: 'look-n',
        name: 'Look — Grey Skies',
        accentArgb: null,
        grade: null,
        summary: 'Main colour: no single colour · Tone: neutral',
      ));
      final back = await LookStore(kv).load();
      expect(back.single.accentArgb, isNull);
      expect(back.single.grade, isNull);
    });

    test('the saved look builds the same style as the measurement', () async {
      // toStyle and buildLookStyle are two doors to
      // one recipe: the style from the stored answers
      // must equal the style from the measurement.
      const m = LookMeasurement(
        accentArgb: 0xFF008080,
        grade: null,
        monochrome: false,
        meanSaturation: 0.9,
        warmth: 0.0,
        brightness: 0.4,
        colourName: 'teal',
        toneName: 'neutral',
      );
      final fromMeasurement =
          buildLookStyle(id: 'look-9', name: 'Look — Sea', measurement: m);
      final fromStore = SavedLook(
        id: 'look-9',
        name: 'Look — Sea',
        accentArgb: m.accentArgb,
        grade: m.grade,
        summary: m.summaryLine,
      ).toStyle();
      // Field by field (ClipStyle carries no value
      // equality of its own).
      expect(fromStore.id, fromMeasurement.id);
      expect(fromStore.name, fromMeasurement.name);
      expect(fromStore.blurb, fromMeasurement.blurb);
      expect(fromStore.accentArgb, fromMeasurement.accentArgb);
      expect(fromStore.grade, fromMeasurement.grade);
      expect(fromStore.titleStyle, fromMeasurement.titleStyle);
      expect(fromStore.titleSize, fromMeasurement.titleSize);
      expect(fromStore.titleTiming, fromMeasurement.titleTiming);
      expect(fromStore.captionSize, fromMeasurement.captionSize);
      expect(fromStore.layout, fromMeasurement.layout);
      expect(fromStore.zoom, fromMeasurement.zoom);
      expect(fromStore.titleCard, fromMeasurement.titleCard);
    });

    test('looks keep their saving order and delete cleanly', () async {
      final store = LookStore(MemoryKeyValueStore());
      await store.add(look('look-1'));
      await store.add(look('look-2'));
      await store.add(look('look-3'));
      expect(
        (await store.load()).map((l) => l.id),
        ['look-1', 'look-2', 'look-3'],
      );
      // Delete the middle one: the rest stand, in
      // order.
      final after = await store.remove('look-2');
      expect(after.map((l) => l.id), ['look-1', 'look-3']);
      // Deleting a look that is not there changes
      // nothing.
      final same = await store.remove('look-zzz');
      expect(same.map((l) => l.id), ['look-1', 'look-3']);
    });

    test('the cap holds at five', () async {
      final store = LookStore(MemoryKeyValueStore());
      for (var i = 1; i <= 5; i++) {
        await store.add(look('look-$i'));
      }
      // A sixth add at the cap: the shelf is returned
      // unchanged, the new look not on it.
      final shelf = await store.add(look('look-6'));
      expect(shelf, hasLength(LookStore.maxLooks));
      expect(shelf.any((l) => l.id == 'look-6'), isFalse);
      // And save() itself trims an over-long list to
      // the cap, keeping the front.
      final trimmed = await store.save([
        for (var i = 1; i <= 7; i++) look('look-x$i'),
      ]);
      expect(trimmed, hasLength(LookStore.maxLooks));
      expect(trimmed.first.id, 'look-x1');
    });

    test('damaged saves read as fewer looks, never a crash', () async {
      final kv = MemoryKeyValueStore();
      // A shelf with one sound look, one non-map, one
      // blank-id entry and one with a broken accent:
      // only the sound one stands.
      await kv.setString(LookStore.looksKey, '''
[
  {"id": "look-ok", "name": "Look — Ok", "accentArgb": 16711680, "grade": "warm", "summary": "s"},
  42,
  {"id": " ", "name": "Look — Blank"},
  {"id": "look-bad", "name": "Look — Bad", "accentArgb": "red"}
]
''');
      final back = await LookStore(kv).load();
      expect(back.map((l) => l.id), ['look-ok']);
      // An unknown grade name drops the grade alone.
      await kv.setString(LookStore.looksKey, '''
[
  {"id": "look-g", "name": "Look — G", "accentArgb": null, "grade": "sparkly", "summary": "s"}
]
''');
      final graded = await LookStore(kv).load();
      expect(graded.single.id, 'look-g');
      expect(graded.single.grade, isNull);
      // Not JSON at all: no looks.
      await kv.setString(LookStore.looksKey, 'not json');
      expect(await LookStore(kv).load(), isEmpty);
    });
  });
}
