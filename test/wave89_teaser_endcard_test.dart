// wave89_teaser_endcard_test.dart — WAVE 89's added
// work, the pure half: the Hook teaser's span and
// remap arithmetic (engine/clip_teaser.dart), the
// End card's segment/concat argument shapes and the
// session standings (engine/direct_clip_service
// .dart), the Royal and Sport definitions (models/
// clip_style.dart), and the title shift the teaser
// rides (engine/ffmpeg_command_builder.dart) —
// including the pin that with no shift the Wave 88
// spellings stand byte-identical. The real renders
// are proven in wave89_smoke_test.dart.

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/clip_teaser.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/direct_clip_session.dart';
import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

// A one-clip project on the tall canvas (the wave 86
// builder tests' own shape).
Project oneClipProject() {
  return Project(
    canvas: CanvasPreset.portrait916,
    quality: ExportQuality.p1080,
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

// A moment to remap: 60 s–90 s of its source, peak
// at 75 s, one speech segment inside.
ClipMoment momentFixture() {
  return const ClipMoment(
    start: Duration(seconds: 60),
    end: Duration(seconds: 90),
    peakAt: Duration(seconds: 75),
    peakDb: -6,
    louderDb: 9,
    score: 80,
    segments: [
      RecognizedSegment(
        text: 'the words',
        start: Duration(seconds: 62),
        end: Duration(seconds: 70),
      ),
    ],
    title: 'the words',
  );
}

void main() {
  group('the teaser span', () {
    test('a middle peak gives the two seconds around it', () {
      // Peak 15 s into a 30 s moment: 14 s–16 s.
      final span = teaserSpanFor(
        momentLength: const Duration(seconds: 30),
        peakLocal: const Duration(seconds: 15),
      );
      expect(span, isNotNull);
      expect(span!.start, const Duration(seconds: 14));
      expect(span.end, const Duration(seconds: 16));
    });

    test('an early peak slides the span to the start', () {
      // Peak 0.4 s in: the full two seconds still
      // stand, starting at the moment's own start.
      final span = teaserSpanFor(
        momentLength: const Duration(seconds: 30),
        peakLocal: const Duration(milliseconds: 400),
      );
      expect(span!.start, Duration.zero);
      expect(span.end, const Duration(seconds: 2));
    });

    test('a late peak slides the span to the end', () {
      // Peak 0.4 s before the end: the span ends
      // with the moment.
      final span = teaserSpanFor(
        momentLength: const Duration(seconds: 30),
        peakLocal: const Duration(milliseconds: 29600),
      );
      expect(span!.start, const Duration(seconds: 28));
      expect(span.end, const Duration(seconds: 30));
    });

    test('a moment too short for a teaser and itself gets none', () {
      // 2.5 s: a 2 s teaser would leave under the
      // 1 s minimum of the moment itself.
      expect(
        teaserSpanFor(
          momentLength: const Duration(milliseconds: 2500),
          peakLocal: const Duration(seconds: 1),
        ),
        isNull,
      );
      // Exactly teaser + minimum: still none (the
      // rule is strictly longer).
      expect(
        teaserSpanFor(
          momentLength: const Duration(seconds: 3),
          peakLocal: const Duration(seconds: 1),
        ),
        isNull,
      );
    });
  });

  group('the teaser remap', () {
    test('the moment moves whole past the teaser', () {
      // The 30 s moment with a 2 s teaser: the clip
      // is the teaser, then the moment from 2 s to
      // 32 s; the peak and the words move by the
      // teaser less the moment's own start.
      final remapped = teaserRemapMoment(
        momentFixture(),
        teaserLength: const Duration(seconds: 2),
      );
      expect(remapped.start, Duration.zero);
      expect(remapped.end, const Duration(seconds: 32));
      expect(remapped.peakAt, const Duration(seconds: 17));
      expect(remapped.segments.single.start, const Duration(seconds: 4));
      expect(remapped.segments.single.end, const Duration(seconds: 12));
      expect(remapped.title, 'the words');
    });

    test('the cut arguments join teaser then moment', () {
      // The pre-pass shape: two trims of the one
      // source (the teaser span, then the whole
      // window), joined in order.
      final args = teaserCutArgs(
        sourcePath: '/v.mp4',
        windowStart: const Duration(seconds: 60),
        teaser: const SilenceSpan(
          start: Duration(seconds: 14),
          end: Duration(seconds: 16),
        ),
        windowLength: const Duration(seconds: 30),
        hasAudio: true,
        outputPath: '/work/teaser.mp4',
      );
      final joined = args.join(' ');
      // The trims speak the input seek's local clock:
      // the teaser span as handed in, then the whole
      // window from its own zero.
      expect(joined, contains('-ss 60.000'));
      expect(joined, contains('trim=start=14.000:end=16.000'));
      expect(joined, contains('trim=start=0:end=30.000'));
      expect(joined, contains('concat=n=2:v=1:a=1'));
      // Silent source: video only.
      final silent = teaserCutArgs(
        sourcePath: '/v.mp4',
        windowStart: const Duration(seconds: 60),
        teaser: const SilenceSpan(
          start: Duration(seconds: 14),
          end: Duration(seconds: 16),
        ),
        windowLength: const Duration(seconds: 30),
        hasAudio: false,
        outputPath: '/work/teaser.mp4',
      ).join(' ');
      expect(silent, contains('concat=n=2:v=1:a=0'));
      expect(silent, isNot(contains('atrim')));
    });
  });

  group('the end card arguments', () {
    test('the card segment is the still, looped, with silence', () {
      // With sound: the card carries a silent stereo
      // track so the join is uniform.
      final args = endCardSegmentArgs(
        pngPath: '/work/end_card.png',
        hasAudio: true,
        outputPath: '/work/end_card.mp4',
      );
      final joined = args.join(' ');
      expect(args, contains('-loop'));
      expect(joined, contains('-t 2.000'));
      expect(joined, contains('anullsrc=r=44100:cl=stereo'));
      expect(joined, contains('yuv420p'));
      // Without sound: no silence input, no audio
      // map.
      final silent = endCardSegmentArgs(
        pngPath: '/work/end_card.png',
        hasAudio: false,
        outputPath: '/work/end_card.mp4',
      ).join(' ');
      expect(silent, isNot(contains('anullsrc')));
      expect(silent, isNot(contains('0:a')));
    });

    test('the join normalises both halves and concatenates', () {
      final withAudio = endCardConcatArgs(
        mainPath: '/work/main.mp4',
        cardPath: '/work/end_card.mp4',
        hasAudio: true,
        outputPath: '/out.mp4',
      ).join(' ');
      expect(withAudio, contains('concat=n=2:v=1:a=1'));
      expect(withAudio, contains('setsar=1'));
      expect(withAudio, contains('fps=30'));
      expect(withAudio, contains('aresample=44100'));
      expect(withAudio, contains('+faststart'));
      final silent = endCardConcatArgs(
        mainPath: '/work/main.mp4',
        cardPath: '/work/end_card.mp4',
        hasAudio: false,
        outputPath: '/out.mp4',
      ).join(' ');
      expect(silent, contains('concat=n=2:v=1:a=0'));
      expect(silent, isNot(contains('aresample')));
    });

    test('the card lasts two seconds, like the title card', () {
      expect(endCardSeconds, titleCardSeconds);
    });
  });

  group('the Royal and Sport styles', () {
    test('Royal is deep purple, warm, boxed', () {
      const style = ClipStyle.royal;
      expect(style.accentArgb, 0xFF7C4DFF);
      expect(style.grade, VideoFilterPreset.warm);
      expect(style.titleStyle, TitleStyle.clipper);
      expect(style.titleSize, TitleSize.large);
      expect(style.titleTiming, TitleTiming.wholeVideo);
      expect(style.captionSize, CaptionSize.medium);
      expect(style.layout, ClipLayoutPreference.autoFace);
      expect(style.zoom, ClipZoomKind.none);
      expect(style.blurb, contains('purple'));
    });

    test('Sport is strong red, large captions, the peak punch', () {
      const style = ClipStyle.sport;
      expect(style.accentArgb, 0xFFFF3B30);
      expect(style.captionSize, CaptionSize.large);
      // The punch zoom rides (the Impact knob)…
      expect(style.zoom, ClipZoomKind.punch);
      // …but NO hook-title rule: the title stands the
      // whole clip, unlike Impact's first 5 s.
      expect(style.titleTiming, TitleTiming.wholeVideo);
      expect(style.layout, ClipLayoutPreference.fullFrame);
      expect(style.grade, isNull);
      expect(style.blurb, contains('red'));
    });

    test('the shelf holds nine styles and answers both new ids', () {
      expect(ClipStyle.builtIns, hasLength(9));
      expect(ClipStyle.byId('royal'), ClipStyle.royal);
      expect(ClipStyle.byId('sport'), ClipStyle.sport);
    });
  });

  group('the title shift (the teaser\u2019s +2 s)', () {
    final builder = FfmpegCommandBuilder();

    test('a shifted whole-video title opens at the shift', () {
      // The teaser's shape: no delay of its own, a
      // 2 s shift — the title appears as the moment
      // itself starts.
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        title: const TitleOverlay(
          pngPath: '/work/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          shiftSeconds: 2,
        ),
      );
      expect(args.join(' '), contains("enable='gte(t,2)'"));
    });

    test('a shifted hook title opens and closes past the shift', () {
      // First-5 s with a 2 s shift: 2 to 7.
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        title: const TitleOverlay(
          pngPath: '/work/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.first5s,
          shiftSeconds: 2,
        ),
      );
      expect(args.join(' '), contains("enable='between(t,2,7)'"));
    });

    test('a delay and a shift add: the later door wins', () {
      // The title card's 2 s delay AND the teaser's
      // 2 s shift: the title opens at 4 s (the
      // moment's own 2 s point, past both).
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        title: const TitleOverlay(
          pngPath: '/work/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          startSeconds: 2,
          shiftSeconds: 2,
        ),
      );
      expect(args.join(' '), contains("enable='gte(t,4)'"));
    });

    test('a shifted title card stands past the teaser', () {
      // The card's window slides whole: 2 s long,
      // starting at the shift.
      final args = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        titleCard: const TitleCardOverlay(
          pngPath: '/work/title_card.png',
          seconds: 2,
          shiftSeconds: 2,
        ),
      );
      expect(
        args.join(' '),
        contains("overlay=x=0:y=0:enable='between(t,2,4)':shortest=1"),
      );
      // And unshifted, the shipped spelling stands.
      final plain = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        titleCard: const TitleCardOverlay(
          pngPath: '/work/title_card.png',
          seconds: 2,
        ),
      );
      expect(
        plain.join(' '),
        contains("overlay=x=0:y=0:enable='between(t,0,2)':shortest=1"),
      );
    });

    test('no shift keeps the wave 88 spellings', () {
      // The pin: at the default the enable windows
      // are exactly the shipped ones.
      final whole = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        title: const TitleOverlay(
          pngPath: '/work/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.wholeVideo,
          startSeconds: 2,
        ),
      );
      expect(whole.join(' '), contains("enable='gte(t,2)'"));
      final hook = builder.build(
        project: oneClipProject(),
        outputPath: '/out/final.mp4',
        title: const TitleOverlay(
          pngPath: '/work/title.png',
          position: TitlePosition.top,
          timing: TitleTiming.first5s,
          startSeconds: 2,
        ),
      );
      expect(hook.join(' '), contains("enable='between(t,2,5)'"));
    });
  });

  group('the session standings', () {
    // A session carrying the wave's choices.
    DirectClipSession sessionWith({bool? teaser, bool? card}) {
      return DirectClipSession(
        sourcePath: '/video.mp4',
        sourceDurationMs: 200000,
        sourceWidth: 640,
        sourceHeight: 360,
        languageTag: 'en',
        hookTeaser: teaser ?? false,
        endCard: card ?? false,
        analysis: const DirectClipAnalysis(
          moments: [],
          speechFound: false,
          speechNote: null,
        ),
        count: 3,
        tickedStartsMs: const {},
        titles: const {},
        made: const [],
      );
    }

    test('both standings survive a session round trip', () {
      final back = DirectClipSession.fromJson(
        sessionWith(teaser: true, card: true).toJson(),
      );
      expect(back.hookTeaser, isTrue);
      expect(back.endCard, isTrue);
      final off = DirectClipSession.fromJson(sessionWith().toJson());
      expect(off.hookTeaser, isFalse);
      expect(off.endCard, isFalse);
    });

    test('a session saved before the toggles existed reads as OFF', () {
      // The wave-88 shape: no hookTeaser / endCard
      // keys at all.
      final json = <String, Object?>{
        'sourcePath': '/video.mp4',
        'sourceDurationMs': 200000,
        'sourceWidth': 640,
        'sourceHeight': 360,
        'languageTag': 'en',
        'factCard': true,
        'count': 3,
        'tickedStartsMs': <int>[],
        'titles': <String, String>{},
        'made': <Object?>[],
        'analysis': <String, Object?>{
          'moments': <Object?>[],
          'speechFound': false,
          'speechNote': null,
        },
      };
      final back = DirectClipSession.fromJson(json);
      expect(back.hookTeaser, isFalse);
      expect(back.endCard, isFalse);
      // And the older toggle still reads its own.
      expect(back.factCard, isTrue);
    });
  });
}
