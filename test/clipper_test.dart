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
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'fakes.dart';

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
    // Since fix #2 the extraction's failures arrive as
    // PlatformExceptions carrying the Kotlin side's named
    // codes (see ClipperExtractor.kt); each code must land
    // as the door's own named failure, in plain words.
    test('a private or deleted video is unavailable', () {
      final error = clipperExceptionFor(
        PlatformException(code: 'unavailable', message: 'gone'),
      );
      expect(error.kind, ClipperErrorKind.unavailable);
      expect(error.message, contains('private or deleted'));
    });

    test('an age-restricted video says the app cannot sign in', () {
      final error = clipperExceptionFor(
        PlatformException(code: 'ageRestricted', message: 'age'),
      );
      expect(error.kind, ClipperErrorKind.ageRestricted);
      expect(error.message, contains('age-restricted'));
      expect(error.message, contains('cannot sign in to YouTube'));
    });

    test('an ongoing live stream is a live-stream failure', () {
      final error = clipperExceptionFor(
        PlatformException(code: 'liveStream', message: 'live'),
      );
      expect(error.kind, ClipperErrorKind.liveStream);
      expect(error.message, contains('live stream'));
    });

    test('paid content and a country block are named', () {
      final paid = clipperExceptionFor(
        PlatformException(code: 'paid', message: 'paid'),
      );
      expect(paid.kind, ClipperErrorKind.unavailable);
      expect(paid.message, contains('members-only'));
      final geo = clipperExceptionFor(
        PlatformException(code: 'geoBlocked', message: 'geo'),
      );
      expect(geo.kind, ClipperErrorKind.unavailable);
      expect(geo.message, contains('your country'));
    });

    test('a captcha demand is named as a human check', () {
      final error = clipperExceptionFor(
        PlatformException(code: 'captcha', message: 'captcha'),
      );
      expect(error.kind, ClipperErrorKind.unavailable);
      expect(error.message, contains('human check'));
    });

    test('the channel’s own network failure is a network '
        'failure with the connectivity words', () {
      final error = clipperExceptionFor(
        PlatformException(code: 'network', message: 'down'),
      );
      expect(error.kind, ClipperErrorKind.network);
      expect(error.message, contains('Check your internet connection'));
    });

    test('an unknown channel code keeps the channel’s real '
        'words', () {
      final error = clipperExceptionFor(
        PlatformException(code: 'extractFailed', message: 'parser died'),
      );
      expect(error.kind, ClipperErrorKind.unavailable);
      expect(error.message, contains('parser died'));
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

  group('clipperInfoFromExtractPayload', () {
    // One stream map, in the channel payload's shape (see
    // ClipperExtractor.kt): plain facts only — an itag, a
    // URL, a kind word, the container and codec words, the
    // frame, the bitrate, the size.
    Map<String, dynamic> streamMap({
      required int itag,
      required String kind,
      String container = 'mp4',
      String videoCodec = '',
      String audioCodec = '',
      int width = 0,
      int height = 0,
      int bitrateBps = 0,
      int sizeBytes = 0,
      bool isDefaultAudio = false,
      String? url,
    }) =>
        {
          'itag': itag,
          'url': url ?? 'https://streams.test/$itag',
          'kind': kind,
          'container': container,
          'videoCodec': videoCodec,
          'audioCodec': audioCodec,
          'width': width,
          'height': height,
          'bitrateBps': bitrateBps,
          'sizeBytes': sizeBytes,
          'isDefaultAudio': isDefaultAudio,
        };

    // A whole payload around a stream list, in the
    // channel's shape.
    Map<String, dynamic> payload(List<Map<String, dynamic>> streams) => {
          'title': 'Payload Video',
          'author': 'Payload Channel',
          'durationSeconds': 754,
          'thumbnailUrl': 'https://i.ytimg.com/vi/x/hq.jpg',
          'streams': streams,
        };

    test('the facts ride through and the streams pair into '
        'options, tallest first', () {
      final info = clipperInfoFromExtractPayload(
        'dQw4w9WgXcQ',
        payload([
          streamMap(
            itag: 18,
            kind: 'muxed',
            videoCodec: 'avc1.64001F',
            audioCodec: 'mp4a.40.2',
            width: 640,
            height: 360,
            bitrateBps: 1000000,
            sizeBytes: 5000000,
          ),
          streamMap(
            itag: 137,
            kind: 'videoOnly',
            videoCodec: 'avc1.640028',
            width: 1920,
            height: 1080,
            bitrateBps: 2500000,
            sizeBytes: 190000,
          ),
          // The same height in WebM: the MP4 pair stands.
          streamMap(
            itag: 248,
            kind: 'videoOnly',
            container: 'webm',
            videoCodec: 'vp09.00.51.08',
            width: 1920,
            height: 1080,
            bitrateBps: 2600000,
            sizeBytes: 180000,
          ),
          streamMap(
            itag: 140,
            kind: 'audioOnly',
            audioCodec: 'mp4a.40.2',
            bitrateBps: 128000,
            sizeBytes: 10000,
            isDefaultAudio: true,
          ),
          streamMap(
            itag: 251,
            kind: 'audioOnly',
            container: 'webm',
            audioCodec: 'opus',
            bitrateBps: 160000,
            sizeBytes: 12000,
            isDefaultAudio: true,
          ),
        ]),
      );
      // The video's facts, exactly as the payload stated.
      expect(info.title, 'Payload Video');
      expect(info.author, 'Payload Channel');
      expect(info.duration, const Duration(seconds: 754));
      expect(info.thumbnailUrl, 'https://i.ytimg.com/vi/x/hq.jpg');
      // The options: the 1080p MP4 pair, then the 360p
      // single file.
      expect(info.options.map((o) => o.heightLabel), ['1080p', '360p']);
      final top = info.defaultOption;
      expect(top.isPair, isTrue);
      expect(top.container, 'mp4');
      expect(top.sizeBytes, 200000);
      // The parts carry their itag + URL handles, so the
      // download and its refetch can find them again.
      final videoHandle = top.videoPart.handle as ClipperStreamHandle;
      expect(videoHandle.itag, 137);
      expect(videoHandle.url.toString(), 'https://streams.test/137');
      final audioHandle = top.audioPart!.handle as ClipperStreamHandle;
      expect(audioHandle.itag, 140);
    });

    test('a payload with nothing pairable refuses as no '
        'playable stream', () {
      expect(
        () => clipperInfoFromExtractPayload(
          'dQw4w9WgXcQ',
          payload([
            streamMap(
              itag: 140,
              kind: 'audioOnly',
              audioCodec: 'mp4a.40.2',
            ),
          ]),
        ),
        throwsA(
          isA<ClipperException>().having(
            (e) => e.kind,
            'kind',
            ClipperErrorKind.noPlayableStream,
          ),
        ),
      );
      expect(
        () => clipperInfoFromExtractPayload(
          'dQw4w9WgXcQ',
          payload(const []),
        ),
        throwsA(isA<ClipperException>()),
      );
    });

    test('streams with no URL or an unknown kind are '
        'skipped, never offered', () {
      final info = clipperInfoFromExtractPayload(
        'dQw4w9WgXcQ',
        payload([
          // A tall picture with no URL: undownloadable.
          streamMap(
            itag: 999,
            kind: 'videoOnly',
            videoCodec: 'avc1.640028',
            width: 1920,
            height: 1080,
            url: '',
          ),
          // A kind this door does not know.
          streamMap(
            itag: 998,
            kind: 'storyboard',
            width: 1920,
            height: 1080,
          ),
          streamMap(
            itag: 18,
            kind: 'muxed',
            videoCodec: 'avc1.64001F',
            audioCodec: 'mp4a.40.2',
            width: 640,
            height: 360,
            sizeBytes: 5000000,
          ),
        ]),
      );
      // Only the honest single file stands.
      expect(info.options, hasLength(1));
      expect(info.options.single.heightLabel, '360p');
    });
  });

  group('fetchInfo through the injected extraction', () {
    test('answers the payload’s facts', () async {
      final source = YoutubeClipperSource(
        runner: FakeFfmpegRunner(),
        extract: (videoId) async {
          expect(videoId, 'dQw4w9WgXcQ');
          return {
            'title': 'Payload Video',
            'author': 'Payload Channel',
            'durationSeconds': 754,
            'thumbnailUrl': '',
            'streams': [
              {
                'itag': 18,
                'url': 'https://streams.test/18',
                'kind': 'muxed',
                'container': 'mp4',
                'videoCodec': 'avc1.64001F',
                'audioCodec': 'mp4a.40.2',
                'width': 640,
                'height': 360,
                'bitrateBps': 1000000,
                'sizeBytes': 5000000,
                'isDefaultAudio': true,
              },
            ],
          };
        },
      );
      final info = await source.fetchInfo('dQw4w9WgXcQ');
      expect(info.title, 'Payload Video');
      expect(info.options.single.heightLabel, '360p');
    });

    test('a channel refusal is named by its code', () async {
      final source = YoutubeClipperSource(
        runner: FakeFfmpegRunner(),
        extract: (videoId) async => throw PlatformException(
          code: 'ageRestricted',
          message: 'age',
        ),
      );
      await expectLater(
        source.fetchInfo('dQw4w9WgXcQ'),
        throwsA(
          isA<ClipperException>().having(
            (e) => e.kind,
            'kind',
            ClipperErrorKind.ageRestricted,
          ),
        ),
      );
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
