// clipper_test.dart — the Clipper door's pure decisions
// (wave 63): which video id a pasted link names, and how
// the real source's failures are named; and (wave 66) how
// the offered streams become quality options — the
// pairing of picture-only and sound-only streams into
// MP4 and WebM pairs, one option per height — plus the
// merge's argument list. All pure — no network, no
// widgets: the YouTube access itself sits behind the
// ClipperSource seam and is faked everywhere in tests.

import 'dart:io';

import 'package:editor/clipper/clipper_source.dart';
import 'package:editor/clipper/youtube_clipper_source.dart';
import 'package:editor/ui/clipper_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() {
  group('extractYouTubeVideoId accepts the link shapes', () {
    // One real-shaped id used throughout (11 characters).
    const id = 'dQw4w9WgXcQ';

    test('a plain watch link', () {
      expect(
        extractYouTubeVideoId('https://www.youtube.com/watch?v=$id'),
        id,
      );
    });

    test('a watch link with other query parts around v', () {
      expect(
        extractYouTubeVideoId(
          'https://www.youtube.com/watch?t=42&v=$id&list=PL1',
        ),
        id,
      );
    });

    test('the bare youtube.com host and the m. and music. hosts', () {
      expect(extractYouTubeVideoId('https://youtube.com/watch?v=$id'), id);
      expect(
        extractYouTubeVideoId('https://m.youtube.com/watch?v=$id'),
        id,
      );
      expect(
        extractYouTubeVideoId('https://music.youtube.com/watch?v=$id'),
        id,
      );
    });

    test('a youtu.be short link, with and without a query', () {
      expect(extractYouTubeVideoId('https://youtu.be/$id'), id);
      expect(extractYouTubeVideoId('https://youtu.be/$id?t=9'), id);
    });

    test('shorts, live, embed and v links', () {
      expect(
        extractYouTubeVideoId('https://www.youtube.com/shorts/$id'),
        id,
      );
      expect(
        extractYouTubeVideoId('https://www.youtube.com/live/$id'),
        id,
      );
      expect(
        extractYouTubeVideoId('https://www.youtube.com/embed/$id'),
        id,
      );
      expect(extractYouTubeVideoId('https://www.youtube.com/v/$id'), id);
    });

    test('a schemeless paste and a paste with spaces', () {
      expect(extractYouTubeVideoId('youtu.be/$id'), id);
      expect(extractYouTubeVideoId('  https://youtu.be/$id  '), id);
    });
  });

  group('extractYouTubeVideoId refuses everything else', () {
    test('another site entirely', () {
      expect(extractYouTubeVideoId('https://vimeo.com/123456789'), isNull);
      expect(
        extractYouTubeVideoId('https://www.google.com/watch?v=dQw4w9WgXcQ'),
        isNull,
      );
    });

    test('YouTube pages that name no single video', () {
      expect(
        extractYouTubeVideoId('https://www.youtube.com/@SomeChannel'),
        isNull,
      );
      expect(
        extractYouTubeVideoId(
          'https://www.youtube.com/playlist?list=PL1234567890',
        ),
        isNull,
      );
      expect(extractYouTubeVideoId('https://www.youtube.com/'), isNull);
      // A watch link with no v names nothing either.
      expect(
        extractYouTubeVideoId('https://www.youtube.com/watch?t=42'),
        isNull,
      );
    });

    test('ids of the wrong shape', () {
      // Too short, too long, and an illegal character.
      expect(
        extractYouTubeVideoId('https://youtu.be/dQw4w9WgXc'),
        isNull,
      );
      expect(
        extractYouTubeVideoId('https://youtu.be/dQw4w9WgXcQQ'),
        isNull,
      );
      expect(
        extractYouTubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXc!'),
        isNull,
      );
      // A youtu.be link with a second segment is not the
      // short-link shape.
      expect(
        extractYouTubeVideoId('https://youtu.be/dQw4w9WgXcQ/extra'),
        isNull,
      );
    });

    test('a bare id and plain text are not links', () {
      expect(extractYouTubeVideoId('dQw4w9WgXcQ'), isNull);
      expect(extractYouTubeVideoId('clip this stream please'), isNull);
      expect(extractYouTubeVideoId(''), isNull);
      expect(extractYouTubeVideoId('   '), isNull);
    });
  });

  group('buildClipperQualityOptions', () {
    // Builds one muxed (single-file) candidate from its
    // facts (height is the short side for the landscape
    // shapes used here).
    ClipperStreamCandidate muxed(
      int width,
      int height, {
      int sizeBytes = 1000,
      String container = 'mp4',
      int bitrateBps = 1000000,
    }) =>
        ClipperStreamCandidate(
          kind: ClipperStreamKind.muxed,
          width: width,
          height: height,
          sizeBytes: sizeBytes,
          container: container,
          videoCodec: container == 'mp4' ? 'avc1.64001f' : 'vp09.00.31.08',
          audioCodec: container == 'mp4' ? 'mp4a.40.2' : 'opus',
          bitrateBps: bitrateBps,
        );

    // Builds one picture-only candidate (AVC in MP4 by
    // default; pass a WebM container for a VP9 one).
    ClipperStreamCandidate videoOnly(
      int width,
      int height, {
      int sizeBytes = 5000,
      String container = 'mp4',
      int bitrateBps = 2500000,
    }) =>
        ClipperStreamCandidate(
          kind: ClipperStreamKind.videoOnly,
          width: width,
          height: height,
          sizeBytes: sizeBytes,
          container: container,
          videoCodec:
              container == 'mp4' ? 'avc1.640028' : 'vp09.00.51.08',
          bitrateBps: bitrateBps,
        );

    // Builds one sound-only candidate (AAC in MP4 by
    // default; pass the Opus codec for a WebM one).
    ClipperStreamCandidate audioOnly({
      String codec = 'mp4a.40.2',
      String container = 'mp4',
      int sizeBytes = 500,
      int bitrateBps = 128000,
      bool isDefault = true,
    }) =>
        ClipperStreamCandidate(
          kind: ClipperStreamKind.audioOnly,
          width: 0,
          height: 0,
          sizeBytes: sizeBytes,
          container: container,
          audioCodec: codec,
          bitrateBps: bitrateBps,
          isDefaultAudio: isDefault,
        );

    test('a muxed-only manifest becomes single-file options, '
        'one per height, tallest first', () {
      final options = buildClipperQualityOptions([
        muxed(640, 360),
        muxed(1280, 720),
        muxed(854, 480),
        // A second 720 in WebM: the MP4 single stands.
        muxed(1280, 720, container: 'webm', sizeBytes: 9000),
      ]);
      expect(options.map((o) => o.heightLabel), ['720p', '480p', '360p']);
      // Every one is a single file in its own container.
      expect(options.every((o) => !o.isPair), isTrue);
      expect(options.first.container, 'mp4');
      expect(options.first.sizeBytes, 1000);
    });

    test('an AVC picture pairs with AAC sound into an MP4 pair, '
        'sizes summed', () {
      final options = buildClipperQualityOptions([
        videoOnly(1920, 1080, sizeBytes: 190000),
        audioOnly(sizeBytes: 10000),
      ]);
      expect(options, hasLength(1));
      final option = options.single;
      expect(option.heightLabel, '1080p');
      expect(option.isPair, isTrue);
      expect(option.container, 'mp4');
      expect(option.fileExtension, 'mp4');
      // The total is the parts summed.
      expect(option.sizeBytes, 200000);
      expect(option.audioPart!.isAac, isTrue);
    });

    test('a VP9 picture pairs with Opus sound and the option '
        'honestly says WebM', () {
      final options = buildClipperQualityOptions([
        videoOnly(3840, 2160, container: 'webm'),
        audioOnly(codec: 'opus', container: 'webm'),
        audioOnly(),
      ]);
      expect(options, hasLength(1));
      final option = options.single;
      expect(option.heightLabel, '2160p');
      expect(option.isPair, isTrue);
      expect(option.container, 'webm');
      expect(option.fileExtension, 'webm');
      expect(option.audioPart!.isOpus, isTrue);
    });

    test('a WebM picture with only AAC sound makes no option — '
        'a silent file is never offered', () {
      final options = buildClipperQualityOptions([
        videoOnly(2560, 1440, container: 'webm'),
        audioOnly(),
      ]);
      expect(options, isEmpty);
    });

    test('at one height the MP4 pair beats the WebM pair and '
        'the muxed file', () {
      final options = buildClipperQualityOptions([
        videoOnly(1920, 1080, container: 'webm'),
        muxed(1920, 1080),
        videoOnly(1920, 1080),
        audioOnly(codec: 'opus', container: 'webm'),
        audioOnly(),
      ]);
      // One option for 1080p, and it is the MP4 pair.
      expect(options, hasLength(1));
      expect(options.single.isPair, isTrue);
      expect(options.single.container, 'mp4');
    });

    test('at one height a pair beats the muxed file, and the '
        'fuller picture encode wins among pairs', () {
      final options = buildClipperQualityOptions([
        muxed(1280, 720, bitrateBps: 1500000),
        videoOnly(1280, 720, bitrateBps: 2000000),
        videoOnly(1280, 720, bitrateBps: 4500000),
        audioOnly(),
      ]);
      expect(options, hasLength(1));
      expect(options.single.isPair, isTrue);
      expect(options.single.videoPart.bitrateBps, 4500000);
    });

    test('the best sound is the default track first, then the '
        'fuller encode', () {
      final options = buildClipperQualityOptions([
        videoOnly(1920, 1080),
        // A louder dubbed track and the quieter default:
        // the default stands.
        audioOnly(bitrateBps: 256000, isDefault: false),
        audioOnly(bitrateBps: 128000, isDefault: true),
      ]);
      expect(options.single.audioPart!.bitrateBps, 128000);
      // Two defaults: the fuller encode stands.
      final fuller = buildClipperQualityOptions([
        videoOnly(1920, 1080),
        audioOnly(bitrateBps: 96000),
        audioOnly(bitrateBps: 160000),
      ]);
      expect(fuller.single.audioPart!.bitrateBps, 160000);
    });

    test('an unstated part size makes the pair total unknown, '
        'never a half-known guess', () {
      final options = buildClipperQualityOptions([
        videoOnly(1920, 1080, sizeBytes: 0),
        audioOnly(sizeBytes: 10000),
      ]);
      expect(options.single.sizeBytes, 0);
    });

    test('a portrait pair is labelled by its short side', () {
      final options = buildClipperQualityOptions([
        videoOnly(1080, 1920),
        audioOnly(),
      ]);
      expect(options.single.heightLabel, '1080p');
      expect(options.single.resolutionLabel, '1080 × 1920');
    });

    test('heights sort tallest first across singles and pairs',
        () {
      final options = buildClipperQualityOptions([
        muxed(640, 360),
        videoOnly(1920, 1080),
        videoOnly(3840, 2160, container: 'webm'),
        audioOnly(),
        audioOnly(codec: 'opus', container: 'webm'),
      ]);
      expect(
        options.map((o) => o.heightLabel),
        ['2160p', '1080p', '360p'],
      );
    });

    test('no streams — or sound alone — builds no options', () {
      expect(buildClipperQualityOptions(const []), isEmpty);
      expect(
        buildClipperQualityOptions([audioOnly()]),
        isEmpty,
      );
    });
  });

  group('clipperMergeArgs', () {
    test('an MP4 join copies both streams and asks for '
        'faststart', () {
      final args = clipperMergeArgs(
        videoPath: '/v.mp4',
        audioPath: '/a.m4a',
        outputPath: '/out.mp4',
        mp4: true,
      );
      // Stream copy, the picture/sound mapping, faststart,
      // and the output last.
      expect(args, containsAllInOrder(['-c', 'copy']));
      expect(args, containsAllInOrder(['-map', '0:v:0']));
      expect(args, containsAllInOrder(['-map', '1:a:0']));
      expect(args, containsAllInOrder(['-movflags', '+faststart']));
      expect(args.first, '-y');
      expect(args.last, '/out.mp4');
      // No re-encode sneaks in: no codec is ever named for
      // encoding, and no filter graph exists.
      expect(args.join(' '), isNot(contains('libx264')));
      expect(args.join(' '), isNot(contains('-vf')));
    });

    test('a WebM join carries no MP4-only option', () {
      final args = clipperMergeArgs(
        videoPath: '/v.webm',
        audioPath: '/a.webm',
        outputPath: '/out.webm',
        mp4: false,
      );
      expect(args, containsAllInOrder(['-c', 'copy']));
      expect(args, isNot(contains('-movflags')));
      expect(args.last, '/out.webm');
    });
  });

  group('clipperExceptionFor names the failures', () {
    // A real-shaped id for the package's exceptions.
    final videoId = VideoId('dQw4w9WgXcQ');

    test('an unavailable video is unavailable', () {
      final error = clipperExceptionFor(
        VideoUnavailableException.unavailable(videoId),
      );
      expect(error.kind, ClipperErrorKind.unavailable);
      expect(error.message, contains('private or deleted'));
    });

    test('an age-restricted video says the app cannot sign in', () {
      final error = clipperExceptionFor(
        VideoUnplayableException.unplayable(
          videoId,
          reason: 'Sign in to confirm your age',
        ),
      );
      expect(error.kind, ClipperErrorKind.ageRestricted);
      expect(error.message, contains('age-restricted'));
      expect(error.message, contains('cannot sign in to YouTube'));
    });

    test('an ongoing live stream is a live-stream failure', () {
      final error = clipperExceptionFor(
        VideoUnplayableException.liveStream(videoId),
      );
      expect(error.kind, ClipperErrorKind.liveStream);
      expect(error.message, contains('live stream'));
    });

    test('network failures are network failures', () {
      expect(
        clipperExceptionFor(const SocketException('no route'))
            .kind,
        ClipperErrorKind.network,
      );
      expect(
        clipperExceptionFor(http.ClientException('boom')).kind,
        ClipperErrorKind.network,
      );
    });

    test('one of ours passes through untouched', () {
      const own = ClipperException(ClipperErrorKind.cancelled, 'x');
      expect(clipperExceptionFor(own), same(own));
    });
  });

  group('formatClipperLength', () {
    test('under a minute, under an hour, over an hour', () {
      expect(formatClipperLength(Duration.zero), '0:00');
      expect(formatClipperLength(const Duration(seconds: 9)), '0:09');
      expect(
        formatClipperLength(const Duration(minutes: 12, seconds: 34)),
        '12:34',
      );
      expect(
        formatClipperLength(
          const Duration(hours: 1, minutes: 2, seconds: 5),
        ),
        '1:02:05',
      );
    });
  });
}
