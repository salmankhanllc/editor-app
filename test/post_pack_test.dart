// post_pack_test.dart — WAVE 74: the Post Generator's
// words, proven pure: the templates fill from the video's
// own material (title + caption transcript), the hashtags
// are counted out of that material and nothing else, the
// platform variants differ the way the platforms do, and
// the no-transcript path works from the title alone and
// says so.

import 'package:editor/models/post_pack.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A source WITH a transcript: a WWII history video whose
  // captions say what the video says.
  const withTranscript = PostSource(
    title: 'Every US Aircraft Used In WWII',
    transcriptLines: [
      'The P51 Mustang changed the air war over Europe',
      'Its Merlin engine gave it the range to escort bombers',
      'The Mustang flew from England to Berlin and back',
    ],
    durationSeconds: 95,
  );

  // The same video with NO captions at all.
  const titleOnly = PostSource(
    title: 'Every US Aircraft Used In WWII',
    durationSeconds: 95,
  );

  group('formatPostDuration', () {
    test('speaks minutes and seconds under an hour', () {
      expect(formatPostDuration(9), '0:09');
      expect(formatPostDuration(85), '1:25');
      expect(formatPostDuration(599), '9:59');
    });

    test('adds hours past an hour and rounds to seconds', () {
      expect(formatPostDuration(3723), '1:02:03');
      expect(formatPostDuration(89.6), '1:30');
    });
  });

  group('the hook and the body', () {
    test('the hook is the first caption line when there is one', () {
      expect(
        postHookLine(withTranscript),
        'The P51 Mustang changed the air war over Europe',
      );
    });

    test('the hook falls back to the title without a transcript', () {
      expect(postHookLine(titleOnly), 'Every US Aircraft Used In WWII');
    });

    test('the body is the lines after the hook, joined', () {
      expect(
        postBodyText(withTranscript),
        'Its Merlin engine gave it the range to escort bombers '
        'The Mustang flew from England to Berlin and back',
      );
    });

    test('the body is empty without a transcript', () {
      expect(postBodyText(titleOnly), '');
    });

    test('the body stops at a whole line past its cap', () {
      // A source whose second line alone passes a small cap:
      // the body keeps NOTHING rather than half a line.
      const source = PostSource(
        title: 'T',
        transcriptLines: [
          'Hook line',
          'A much longer second line that will not fit',
          'Third line',
        ],
        durationSeconds: 10,
      );
      expect(postBodyText(source, maxChars: 20), '');
      // And with room for the second line only, the third
      // is left out whole.
      expect(
        postBodyText(source, maxChars: 45),
        'A much longer second line that will not fit',
      );
    });
  });

  group('extractHashtags', () {
    test('picks only words that are in the material', () {
      // Every tag must be a word of the title or captions —
      // the generator can never invent a topic.
      final tags = extractHashtags(
        title: withTranscript.title,
        transcriptLines: withTranscript.transcriptLines,
        limit: 12,
      );
      final material =
          '${withTranscript.title} ${withTranscript.transcriptLines.join(' ')}'
              .toLowerCase();
      for (final tag in tags) {
        expect(
          material.contains(tag.substring(1).toLowerCase()),
          isTrue,
          reason: '$tag is not in the material',
        );
      }
      // The topic words are there: the aircraft, the war.
      expect(tags, contains('#Mustang'));
      expect(tags, contains('#WWII'));
    });

    test('never tags grammar words or short words', () {
      final tags = extractHashtags(
        title: 'The War In The Air',
        transcriptLines: ['It is on the way to the front'],
        limit: 10,
      );
      expect(tags, isNot(contains('#The')));
      expect(tags, isNot(contains('#Way')));
      // "War", "Air" and "front" are the material's topics
      // (the last keeps the transcript's own lowercase —
      // the first-seen casing rule).
      expect(tags, containsAll(['#War', '#Air', '#front']));
    });

    test('the title outweighs the transcript, frequency rules', () {
      // "Mustang" is in the title (x3) and said twice more;
      // "Berlin" is said once. Mustang must stand first.
      final tags = extractHashtags(
        title: 'Mustang Story',
        transcriptLines: ['The Mustang met Berlin weather', 'Mustang again'],
        limit: 10,
      );
      expect(tags.first, '#Mustang');
      expect(tags.indexOf('#Mustang'), lessThan(tags.indexOf('#Berlin')));
    });

    test('keeps the first-seen casing and dedupes by word', () {
      final tags = extractHashtags(
        title: 'YouTube Tips youtube',
        transcriptLines: ['YOUTUBE growth'],
        limit: 10,
      );
      // One YouTube tag, in the title's own casing.
      expect(tags.where((t) => t.toLowerCase() == '#youtube'), ['#YouTube']);
    });

    test('respects the limit and counts a year as a topic', () {
      final tags = extractHashtags(
        title: 'Berlin 1945 Diaries',
        transcriptLines: ['Filmed in 1080 wide shots'],
        limit: 2,
      );
      expect(tags.length, 2);
      expect(tags, contains('#1945'));
      // A resolution is not a topic.
      expect(tags, isNot(contains('#1080')));
    });

    test('no material words means no hashtags', () {
      expect(
        extractHashtags(title: 'The In Of', transcriptLines: const [], limit: 5),
        isEmpty,
      );
    });
  });

  group('buildPostTexts — with a transcript', () {
    // The pack for the captioned source.
    final pack = buildPostTexts(withTranscript);

    test('says the transcript was used', () {
      expect(pack.usedTranscript, isTrue);
    });

    test('YouTube is a description: title, paragraph, length, tag block',
        () {
      final text = pack.byPlatform[PostPlatform.youtube]!;
      // Opens with the title as its own line.
      expect(text, startsWith('Every US Aircraft Used In WWII\n'));
      // Carries the hook and the body as its paragraph.
      expect(text, contains('The P51 Mustang changed the air war'));
      expect(text, contains('Berlin and back'));
      // States the length as a fact.
      expect(text, contains('Length: 1:35'));
      // Ends with the hashtag block (a tag is the last word).
      expect(RegExp(r'#\w+$').hasMatch(text.trimRight()), isTrue);
      expect(text, contains('#Mustang'));
      expect(text, contains('#WWII'));
    });

    test('Facebook opens with the hook, then body, then tags', () {
      final text = pack.byPlatform[PostPlatform.facebook]!;
      expect(
        text,
        startsWith('The P51 Mustang changed the air war over Europe\n'),
      );
      expect(text, contains('Merlin engine'));
      expect(text, contains('#Mustang'));
      // No "Length:" line — that is the description's habit.
      expect(text, isNot(contains('Length:')));
    });

    test('Instagram sets its tag block apart with the dotted break', () {
      final text = pack.byPlatform[PostPlatform.instagram]!;
      expect(text, contains('\n.\n#'));
      expect(text, startsWith('The P51 Mustang'));
    });

    test('TikTok is one short line: hook and tags together', () {
      final text = pack.byPlatform[PostPlatform.tiktok]!;
      // One line only.
      expect(text.contains('\n'), isFalse);
      // Under the platform cap.
      expect(text.length, lessThanOrEqualTo(300));
      // Hook first, tags after.
      expect(text, startsWith('The P51 Mustang changed'));
      expect(text, contains('#Mustang'));
      // At most the platform's five tags ride along.
      expect('#'.allMatches(text).length, lessThanOrEqualTo(5));
    });

    test('each platform carries its own hashtag limit', () {
      expect(
        pack.hashtagsByPlatform[PostPlatform.tiktok]!.length,
        lessThanOrEqualTo(PostPlatform.tiktok.hashtagLimit),
      );
      expect(
        pack.hashtagsByPlatform[PostPlatform.instagram]!.length,
        lessThanOrEqualTo(PostPlatform.instagram.hashtagLimit),
      );
      // The same material feeds every platform's tags.
      expect(
        pack.hashtagsByPlatform[PostPlatform.youtube],
        contains('#Mustang'),
      );
    });
  });

  group('buildPostTexts — no transcript (the title alone)', () {
    // The pack for the uncaptioned source.
    final pack = buildPostTexts(titleOnly);

    test('says the title alone was used', () {
      expect(pack.usedTranscript, isFalse);
    });

    test('YouTube is the title and the tags, nothing padded out', () {
      final text = pack.byPlatform[PostPlatform.youtube]!;
      expect(text, startsWith('Every US Aircraft Used In WWII'));
      // No paragraph was invented to fill the description.
      expect(text, isNot(contains('Length:')));
      expect(text, contains('#WWII'));
      // The title appears once — no hook repeats it.
      expect('US Aircraft'.allMatches(text).length, 1);
    });

    test('Facebook opens with the title itself', () {
      final text = pack.byPlatform[PostPlatform.facebook]!;
      expect(text, startsWith('Every US Aircraft Used In WWII'));
      expect(text, contains('#Aircraft'));
    });

    test('TikTok still fits its cap from the title alone', () {
      final text = pack.byPlatform[PostPlatform.tiktok]!;
      expect(text.length, lessThanOrEqualTo(300));
      expect(text, startsWith('Every US Aircraft'));
    });

    test('a very long hook is cut at a word boundary for TikTok', () {
      // A title far past the TikTok cap.
      const longTitle = PostSource(
        title: 'The Complete And Unabridged History Of Every Single '
            'Aircraft That Ever Flew In The Second World War Told '
            'Through The Stories Of The Pilots Who Flew Them From '
            'England To Berlin And Back Again Every Single Day And '
            'The Battles They Fought Over France And Germany And '
            'The Channel Every Morning And Every Night Without Rest',
        durationSeconds: 60,
      );
      final text = buildPostTexts(longTitle).byPlatform[PostPlatform.tiktok]!;
      expect(text.length, lessThanOrEqualTo(300));
      // Cut at a word boundary: no trailing partial word —
      // the text ends on a whole word or a whole tag.
      expect(text.endsWith(' '), isFalse);
      expect(text, startsWith('The Complete And Unabridged'));
    });
  });

  group('an edited title re-fills the templates', () {
    test('buildPlatformText uses the new title and the same transcript', () {
      // The sheet's title edit: a new title over the old
      // transcript.
      const edited = PostSource(
        title: 'Mustang: The Fighter That Won The War',
        transcriptLines: [
          'The P51 Mustang changed the air war over Europe',
        ],
        durationSeconds: 95,
      );
      final text = buildPlatformText(PostPlatform.youtube, edited);
      expect(text, startsWith('Mustang: The Fighter That Won The War'));
      // The hook is still the video's own first line.
      expect(text, contains('The P51 Mustang changed the air war'));
      // The tags re-pick under the new title.
      expect(
        platformHashtags(PostPlatform.youtube, edited),
        contains('#Fighter'),
      );
    });
  });
}
