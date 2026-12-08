// wave93_templates_test.dart — WAVE 93's Podcast
// Templates:
//   * the bundle definitions, pinned exactly
//     (style / layout / caption place / size
//     override / the four switches, per template);
//   * one tap in the sheet applies the whole
//     bundle (proven at the render seam: the asks
//     the sheet hands the service);
//   * a manual change afterwards retires the
//     template's name but keeps the values (no
//     snap-back); a manual STYLE change also
//     retires the size override;
//   * the brand kit's precedence: while a kit is
//     in force, a template leaves the style on My
//     Brand, the cards carry the note, and the
//     previews are drawn in the kit's accent.

import 'dart:io';

import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/podcast_template.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:editor/ui/direct_clips_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'wave92_sheet_test.dart' as sheet92;

void main() {
  group('the bundles, pinned', () {
    test('Duo: Classic, split-preferred, split caption place', () {
      final duo = PodcastTemplate.duo;
      expect(duo.style, ClipStyle.classic);
      expect(duo.style.titleStyle, TitleStyle.clipper);
      expect(duo.style.captionSize, CaptionSize.large);
      expect(duo.layout, DirectClipLayoutChoice.auto);
      expect(duo.captionCentre, isFalse);
      expect(duo.captionSizeOverride, isNull);
      expect(duo.factCard, isFalse);
      expect(duo.hookTeaser, isFalse);
      expect(duo.tightenPauses, isFalse);
      expect(duo.endCard, isFalse);
    });

    test('Solo: Punch, Follow face, centre captions', () {
      final solo = PodcastTemplate.solo;
      expect(solo.style, ClipStyle.punch);
      expect(solo.style.accentArgb, 0xFFFF2E7E);
      expect(solo.layout, DirectClipLayoutChoice.followFace);
      expect(solo.captionCentre, isTrue);
      expect(solo.captionSizeOverride, isNull);
      expect(solo.factCard, isFalse);
      expect(solo.hookTeaser, isFalse);
      expect(solo.tightenPauses, isFalse);
      expect(solo.endCard, isFalse);
    });

    test('Studio: Showcase card, full frame, large captions, fact card',
        () {
      final studio = PodcastTemplate.studio;
      expect(studio.style, ClipStyle.showcase);
      // The bundle's style facts: the title card
      // and the bright-clean grade ride along.
      expect(studio.style.titleCard, isTrue);
      expect(studio.style.grade, VideoFilterPreset.brightClean);
      expect(studio.style.layout, ClipLayoutPreference.fullFrame);
      expect(studio.layout, DirectClipLayoutChoice.fullFrame);
      expect(studio.captionCentre, isFalse);
      // Large over Showcase's own medium: the one
      // override in the set.
      expect(studio.style.captionSize, CaptionSize.medium);
      expect(studio.captionSizeOverride, CaptionSize.large);
      expect(studio.factCard, isTrue);
      expect(studio.hookTeaser, isFalse);
      expect(studio.tightenPauses, isFalse);
      expect(studio.endCard, isFalse);
    });

    test('exactly three, in card order', () {
      expect(
        PodcastTemplate.all.map((t) => t.id),
        ['duo', 'solo', 'studio'],
      );
    });
  });

  group('in the sheet', () {
    // Opens the sheet with the template doors (and
    // optionally a brand kit) over the wave 92
    // harness's fixtures.
    Future<({FakeDirectClipService service, FakeTemplatePreviewRenderer previews})>
    open(
      WidgetTester tester, {
      BrandKit? brandKit,
    }) async {
      sheet92.tallView(tester);
      final dir = Directory.systemTemp.createTempSync('wave93_sheet_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = FakeDirectClipService(
        dir,
        analysis: sheet92.sheetAnalysis(),
      );
      final previews = FakeTemplatePreviewRenderer();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DirectClipsSheet(
              videoName: 'Harbour Stories',
              sourcePath: '/video.mp4',
              sourceDuration: const Duration(seconds: 3600),
              sourceWidth: 1920,
              sourceHeight: 1080,
              introText: 'Make clips from this video.',
              service: service,
              sessionStore: FakeDirectClipSessionStore(),
              brandKit: brandKit,
              templatePreviewRenderer: previews,
              sourceAuthor: 'Harbour Channel',
              useLabel: 'Use',
              onUseClip: (_) async {},
              closeOnUse: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The cards' previews draw in the
      // background (real temp-dir IO): let all
      // three asks land before the sheet is used.
      await sheet92.settleWhen(
        tester,
        () => previews.asks.length >= 3,
        'the three template previews',
      );
      return (service: service, previews: previews);
    }

    // Finds moments and makes the ticked one,
    // landing one render ask on the service.
    Future<void> findAndMake(WidgetTester tester) async {
      await sheet92.runFind(tester);
      await tester.tap(find.byKey(const ValueKey('direct-clips-make')));
      await sheet92.settleWhen(
        tester,
        () => find
            .byKey(const ValueKey('direct-clips-result-0'))
            .evaluate()
            .isNotEmpty,
        'the made clip',
      );
    }

    testWidgets('the three cards stand, previews drawn for each',
        (tester) async {
      final rig = await open(tester);
      for (final id in ['duo', 'solo', 'studio']) {
        expect(
          find.byKey(ValueKey('direct-clips-template-$id')),
          findsOneWidget,
        );
      }
      expect(
        rig.previews.asks.map((a) => a.templateId),
        ['duo', 'solo', 'studio'],
      );
      // No kit: the previews wear the templates'
      // own accents (null handed in = the style's).
      expect(
        rig.previews.asks.every((a) => a.kitAccentArgb == null),
        isTrue,
      );
      // No kit in force: no kit note.
      expect(
        find.byKey(const ValueKey('direct-clips-template-kit-note')),
        findsNothing,
      );
    });

    testWidgets('one tap on Studio applies the whole bundle',
        (tester) async {
      final rig = await open(tester);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-template-studio')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Studio settings are on.'), findsOneWidget);
      await findAndMake(tester);
      final service = rig.service;
      expect(service.renderStyles.single?.id, 'showcase');
      expect(
        service.renderLayoutChoices.single,
        DirectClipLayoutChoice.fullFrame,
      );
      expect(
        service.renderCaptionPlacements.single,
        DirectClipCaptionPlacement.standard,
      );
      expect(service.renderCaptionSizes.single, CaptionSize.large);
      expect(service.renderFactCards.single, isTrue);
      expect(service.renderHookTeasers.single, isFalse);
      expect(service.renderTightens.single, isFalse);
      expect(service.renderEndCards.single, isFalse);
    });

    testWidgets('one tap on Solo: Punch + Follow + centre', (tester) async {
      final rig = await open(tester);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-template-solo')),
      );
      await tester.pumpAndSettle();
      await findAndMake(tester);
      final service = rig.service;
      expect(service.renderStyles.single?.id, 'punch');
      expect(
        service.renderLayoutChoices.single,
        DirectClipLayoutChoice.followFace,
      );
      expect(
        service.renderCaptionPlacements.single,
        DirectClipCaptionPlacement.centre,
      );
      expect(service.renderCaptionSizes.single, isNull);
      expect(service.renderFactCards.single, isFalse);
    });

    testWidgets('one tap on Duo: Classic + Auto + standard', (tester) async {
      final rig = await open(tester);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-template-duo')),
      );
      await tester.pumpAndSettle();
      await findAndMake(tester);
      final service = rig.service;
      expect(service.renderStyles.single?.id, 'classic');
      expect(
        service.renderLayoutChoices.single,
        DirectClipLayoutChoice.auto,
      );
      expect(
        service.renderCaptionPlacements.single,
        DirectClipCaptionPlacement.standard,
      );
    });

    testWidgets(
        'a manual change retires the name, keeps the values (no '
        'snap-back)', (tester) async {
      final rig = await open(tester);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-template-studio')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('direct-clips-template-on')),
        findsOneWidget,
      );
      // Flip the Fact card switch off by hand.
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-fact-card')),
      );
      await tester.pumpAndSettle();
      // The name retires…
      expect(
        find.byKey(const ValueKey('direct-clips-template-on')),
        findsNothing,
      );
      // …but nothing snapped back: the render
      // still wears Studio's style, layout and
      // size — only the flipped switch changed.
      await findAndMake(tester);
      final service = rig.service;
      expect(service.renderStyles.single?.id, 'showcase');
      expect(service.renderCaptionSizes.single, CaptionSize.large);
      expect(service.renderFactCards.single, isFalse);
    });

    testWidgets('a manual STYLE change also retires the size override',
        (tester) async {
      final rig = await open(tester);
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-template-studio')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-style-classic')),
      );
      await tester.pumpAndSettle();
      await findAndMake(tester);
      final service = rig.service;
      expect(service.renderStyles.single?.id, 'classic');
      expect(service.renderCaptionSizes.single, isNull);
    });

    testWidgets(
        'a kit in force: the note stands, the previews wear its '
        'accent, and a template leaves the style on My Brand',
        (tester) async {
      const kit = BrandKit(
        accent: BrandColour(name: 'Teal', argb: 0xFF00BFA5),
      );
      final rig = await open(tester, brandKit: kit);
      // The note stands on the cards, and the
      // previews were drawn with the kit's accent.
      expect(
        find.byKey(const ValueKey('direct-clips-template-kit-note')),
        findsWidgets,
      );
      expect(
        rig.previews.asks.every((a) => a.kitAccentArgb == 0xFF00BFA5),
        isTrue,
      );
      // Tap Duo: its layout lands, but the style
      // stays the kit (the render carries the kit
      // and no built-in style).
      await tester.tap(
        find.byKey(const ValueKey('direct-clips-template-duo')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Duo settings are on.'), findsOneWidget);
      await findAndMake(tester);
      final service = rig.service;
      expect(service.renderBrands.single, isNotNull);
      expect(service.renderStyles.single, isNull);
      expect(
        service.renderLayoutChoices.single,
        DirectClipLayoutChoice.auto,
      );
    });
  });
}
