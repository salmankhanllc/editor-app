// wave86_channel_payload_test.dart — WAVE 86's
// channel payload mapping: the plain map the
// "editor/clipper" channel answers for a channel
// (see ClipperExtractor.kt) becomes the channel
// screen's facts (clipperChannelFromExtractPayload),
// and the real source's fetchChannel runs it through
// the injected extraction answer — no phone, no
// network.

import 'package:editor/clipper/youtube_clipper_source.dart';
import 'package:flutter_test/flutter_test.dart';

// One fabricated channel payload, in the channel's
// own shape: a finished video, a live item (no length,
// no stated views), a playlist entry (not a video at
// all), and one entry that is not even a map.
Map<String, dynamic> fixturePayload() {
  return {
    'name': 'Aircraft Weekly',
    'avatarUrl': 'https://yt3.example/avatar.jpg',
    'subscriberCount': 45200,
    'videos': [
      {
        'url': 'https://www.youtube.com/watch?v=chanvideo01',
        'title': 'Big Jets of the World',
        'durationSeconds': 605,
        'viewCount': 1200000,
        'thumbnailUrl': 'https://i.ytimg.example/1.jpg',
        'live': false,
        'short': false,
      },
      {
        'url': 'https://www.youtube.com/watch?v=chanlive001',
        'title': 'Friday Live Show',
        'durationSeconds': -1,
        'viewCount': -1,
        'thumbnailUrl': '',
        'live': true,
        'short': false,
      },
      {
        'url': 'https://www.youtube.com/playlist?list=PLxyz',
        'title': 'A playlist, not a video',
        'durationSeconds': 30,
        'viewCount': 5,
        'thumbnailUrl': '',
        'live': false,
        'short': false,
      },
      'garbage',
    ],
  };
}

void main() {
  test('the payload maps to the channel facts', () {
    final info = clipperChannelFromExtractPayload(fixturePayload());
    expect(info.name, 'Aircraft Weekly');
    expect(info.avatarUrl, 'https://yt3.example/avatar.jpg');
    expect(info.subscriberCount, 45200);
  });

  test('video items map, and non-videos are skipped', () {
    final info = clipperChannelFromExtractPayload(fixturePayload());
    // The playlist entry and the garbage entry never
    // become rows: only the two real videos stand.
    expect(info.videos.length, 2);
    final first = info.videos.first;
    expect(first.videoId, 'chanvideo01');
    expect(first.title, 'Big Jets of the World');
    expect(first.duration, const Duration(seconds: 605));
    expect(first.viewCount, 1200000);
    expect(first.thumbnailUrl, 'https://i.ytimg.example/1.jpg');
    expect(first.isLive, isFalse);
  });

  test('a live item carries its unknowns honestly', () {
    final info = clipperChannelFromExtractPayload(fixturePayload());
    final live = info.videos[1];
    expect(live.videoId, 'chanlive001');
    expect(live.isLive, isTrue);
    // No length exists yet, and no view count was
    // stated: zero and null, never a guess.
    expect(live.duration, Duration.zero);
    expect(live.viewCount, isNull);
  });

  test('a hidden subscriber count maps to null', () {
    final payload = fixturePayload();
    payload['subscriberCount'] = -1;
    final info = clipperChannelFromExtractPayload(payload);
    expect(info.subscriberCount, isNull);
  });

  test('an empty payload maps to an empty channel', () {
    final info = clipperChannelFromExtractPayload({});
    expect(info.name, '');
    expect(info.avatarUrl, '');
    expect(info.subscriberCount, isNull);
    expect(info.videos, isEmpty);
  });

  test('fetchChannel runs the mapping through the injected answer',
      () async {
    // The URLs the source was asked for, in order.
    final asked = <String>[];
    final source = YoutubeClipperSource(
      channelExtract: (url) async {
        asked.add(url);
        return fixturePayload();
      },
    );
    final info =
        await source.fetchChannel('https://www.youtube.com/@AircraftWeekly');
    expect(asked, ['https://www.youtube.com/@AircraftWeekly']);
    expect(info.name, 'Aircraft Weekly');
    expect(info.videos.length, 2);
  });
}
