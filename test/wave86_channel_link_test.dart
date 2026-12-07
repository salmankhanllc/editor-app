// wave86_channel_link_test.dart — WAVE 86's link
// routing: a pasted link names a video, a channel, or
// neither (clipper/clipper_source.dart's
// classifyYouTubeLink and extractYouTubeChannelUrl).
// The channel forms are the ones a copied channel
// link actually takes — the handle (with or without a
// tab page behind it), /channel/, /c/ and /user/ —
// and the answer is always the channel's canonical
// root URL, so the extractor is asked for the channel
// itself.

import 'package:editor/clipper/clipper_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('channel links', () {
    test('a handle link names its channel', () {
      expect(
        extractYouTubeChannelUrl('https://www.youtube.com/@AircraftWeekly'),
        'https://www.youtube.com/@AircraftWeekly',
      );
      expect(
        classifyYouTubeLink('https://www.youtube.com/@AircraftWeekly'),
        ClipperLinkKind.channel,
      );
    });

    test('a handle link with a tab page names the same channel', () {
      // A copied link often carries the tab the user
      // was standing on: the channel is the same.
      expect(
        extractYouTubeChannelUrl(
            'https://www.youtube.com/@AircraftWeekly/videos'),
        'https://www.youtube.com/@AircraftWeekly',
      );
      expect(
        extractYouTubeChannelUrl(
            'https://www.youtube.com/@AircraftWeekly/shorts'),
        'https://www.youtube.com/@AircraftWeekly',
      );
    });

    test('a schemeless handle link names its channel', () {
      expect(
        extractYouTubeChannelUrl('youtube.com/@some.channel_1'),
        'https://www.youtube.com/@some.channel_1',
      );
    });

    test('a /channel/ link names its channel', () {
      // A real-shaped channel id: UC + 22 characters.
      const id = 'UC1234567890abcdefghijkl';
      expect(id.length, 24);
      expect(
        extractYouTubeChannelUrl('https://www.youtube.com/channel/$id'),
        'https://www.youtube.com/channel/$id',
      );
      expect(
        extractYouTubeChannelUrl(
            'https://www.youtube.com/channel/$id/videos'),
        'https://www.youtube.com/channel/$id',
      );
    });

    test('the legacy /c/ and /user/ forms name their channels', () {
      expect(
        extractYouTubeChannelUrl('https://www.youtube.com/c/SkyFilms'),
        'https://www.youtube.com/c/SkyFilms',
      );
      expect(
        extractYouTubeChannelUrl('https://www.youtube.com/user/skyfilms'),
        'https://www.youtube.com/user/skyfilms',
      );
    });

    test('a mobile host handle link names its channel', () {
      expect(
        extractYouTubeChannelUrl('https://m.youtube.com/@AircraftWeekly'),
        'https://www.youtube.com/@AircraftWeekly',
      );
    });
  });

  group('not channel links', () {
    test('video links still name videos, never channels', () {
      const watch = 'https://www.youtube.com/watch?v=cpsvhi8tFpE';
      expect(classifyYouTubeLink(watch), ClipperLinkKind.video);
      expect(extractYouTubeChannelUrl(watch), isNull);
      expect(
        classifyYouTubeLink('https://youtu.be/cpsvhi8tFpE'),
        ClipperLinkKind.video,
      );
      expect(
        classifyYouTubeLink('https://www.youtube.com/shorts/cpsvhi8tFpE'),
        ClipperLinkKind.video,
      );
    });

    test('a playlist names neither', () {
      const playlist = 'https://www.youtube.com/playlist?list=PLabc123';
      expect(classifyYouTubeLink(playlist), ClipperLinkKind.neither);
      expect(extractYouTubeChannelUrl(playlist), isNull);
    });

    test('a youtu.be link never names a channel', () {
      expect(
        extractYouTubeChannelUrl('https://youtu.be/@AircraftWeekly'),
        isNull,
      );
    });

    test('a malformed channel id names neither', () {
      // Too short to be a channel id.
      expect(
        classifyYouTubeLink('https://www.youtube.com/channel/UC123'),
        ClipperLinkKind.neither,
      );
    });

    test('a handle with foreign characters names neither', () {
      expect(
        extractYouTubeChannelUrl('https://www.youtube.com/@bad!name'),
        isNull,
      );
    });

    test('another site\u2019s channel page names neither', () {
      expect(
        classifyYouTubeLink('https://example.com/@AircraftWeekly'),
        ClipperLinkKind.neither,
      );
    });

    test('plain text and empty text name neither', () {
      expect(classifyYouTubeLink('hello there'), ClipperLinkKind.neither);
      expect(classifyYouTubeLink(''), ClipperLinkKind.neither);
      expect(classifyYouTubeLink('   '), ClipperLinkKind.neither);
    });

    test('the YouTube home page names neither', () {
      expect(
        classifyYouTubeLink('https://www.youtube.com/'),
        ClipperLinkKind.neither,
      );
    });
  });
}
