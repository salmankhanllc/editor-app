// wave87_styles_test.dart — WAVE 87's two new styles
// as DATA (models/clip_style.dart): Cinema (warm film
// grade, gold accent, boxed title) and Mono (black and
// white, white accent, clean bar). These pin the
// definitions and the exact filter chains they put in
// an export's graph, like wave86_styles_test.dart pins
// its pair — so a future style edit cannot quietly
// change what a shipped style means.

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

// A one-clip project on the tall canvas wearing
// [grade] through the standing filter slot — the
// Direct Clips render's own shape for a graded style.
Project gradedProject(VideoFilterPreset grade) {
  return Project(
    canvas: CanvasPreset.portrait916,
    quality: ExportQuality.p1080,
    filter: FilterSettings(preset: grade),
    clips: const [
      Clip(
        id: 'a',
        sourcePath: '/videos/a.mp4',
        fileName: 'a.mp4',
        sourceDuration: Duration(seconds: 30),
        trimStart: Duration.zero,
        trimEnd: Duration(seconds: 30),
        sourceWidth: 1920,
        sourceHeight: 1080,
      ),
    ],
  );
}

void main() {
  group('the style definitions', () {
    test('the picker now offers nine built-ins, in order', () {
      // Wave 89 added Royal and Sport at the shelf's
      // end; the seven before them keep their order.
      expect(
        ClipStyle.builtIns.map((s) => s.id),
        [
          'classic',
          'punch',
          'clean',
          'showcase',
          'impact',
          'cinema',
          'mono',
          'royal',
          'sport',
        ],
      );
      expect(ClipStyle.byId('cinema'), ClipStyle.cinema);
      expect(ClipStyle.byId('mono'), ClipStyle.mono);
      // The brand id still names no built-in.
      expect(ClipStyle.byId(ClipStyle.brandId), isNull);
    });

    test('Cinema is the warm film style', () {
      const style = ClipStyle.cinema;
      // The gold accent on the boxed Clipper heading.
      expect(style.accentArgb, 0xFFFFC24B);
      expect(style.titleStyle, TitleStyle.clipper);
      expect(style.titleSize, TitleSize.medium);
      expect(style.titleTiming, TitleTiming.wholeVideo);
      // Medium captions, the standing framing, no
      // movement, no card — the grade is its finish.
      expect(style.captionSize, CaptionSize.medium);
      expect(style.layout, ClipLayoutPreference.autoFace);
      expect(style.zoom, ClipZoomKind.none);
      expect(style.titleCard, isFalse);
      expect(style.grade, VideoFilterPreset.cinema);
      expect(style.blurb, contains('film'));
      expect(style.blurb, contains('gold'));
    });

    test('Mono is the black-and-white style', () {
      const style = ClipStyle.mono;
      // White accent, clean solid bar, medium type.
      expect(style.accentArgb, 0xFFFFFFFF);
      expect(style.titleStyle, TitleStyle.solidBar);
      expect(style.titleSize, TitleSize.medium);
      expect(style.titleTiming, TitleTiming.wholeVideo);
      expect(style.captionSize, CaptionSize.medium);
      // The full frame every time, said in the picker.
      expect(style.layout, ClipLayoutPreference.fullFrame);
      expect(style.zoom, ClipZoomKind.none);
      expect(style.titleCard, isFalse);
      expect(style.grade, VideoFilterPreset.blackAndWhite);
      expect(style.blurb, contains('Black and white'));
      expect(style.blurb, contains('full frame'));
    });

    test('the older styles gained no wave 87 changes', () {
      // The five from before keep their grades: only
      // Showcase graded at all, with Bright Clean.
      expect(ClipStyle.classic.grade, isNull);
      expect(ClipStyle.punch.grade, isNull);
      expect(ClipStyle.clean.grade, isNull);
      expect(ClipStyle.showcase.grade, VideoFilterPreset.brightClean);
      expect(ClipStyle.impact.grade, isNull);
    });
  });

  group('the grades in an export graph', () {
    final builder = FfmpegCommandBuilder();

    test('Cinema grade spells its warm balance and gentle contrast', () {
      // The preset's own chain, pinned exactly (the
      // video_filter table pins it too — two locks on
      // the one spelling).
      expect(
        VideoFilterPreset.cinema.chain,
        'colorbalance=rs=0.12:gs=0.04:bs=-0.10'
        ',eq=contrast=1.08:saturation=1.12',
      );
      final args = builder.build(
        project: gradedProject(VideoFilterPreset.cinema),
        outputPath: '/out/final.mp4',
      );
      expect(
        args.join(' '),
        contains('colorbalance=rs=0.12:gs=0.04:bs=-0.10'),
      );
      expect(args.join(' '), contains('contrast=1.08'));
    });

    test('Mono grade spells the black-and-white chain', () {
      final args = builder.build(
        project: gradedProject(VideoFilterPreset.blackAndWhite),
        outputPath: '/out/final.mp4',
      );
      expect(args.join(' '), contains('hue=s=0'));
    });
  });
}
