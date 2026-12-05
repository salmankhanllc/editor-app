// post_pack.dart — the Post Generator's words (wave 74):
// given a finished video's own material — its title, its
// caption lines when it has them, and its length — build the
// text of a ready-to-post pack for each social platform, and
// pick the pack's hashtags from the words that are actually
// in that material.
//
// TEMPLATE-BASED ON PURPOSE. There is no AI service and no
// API key behind this file (the Monito analysis's Post
// Generator, built the template way first): every sentence
// below is a template with slots, and every slot is filled
// from the user's own title or their own caption lines. A
// word that is not in the title or the captions can never
// appear in a generated post — above all in the hashtags,
// which are counted out of the material itself (see
// extractHashtags). When the video has no captions, the
// templates work from the title alone and the result says
// so (PostTexts.usedTranscript is false), so the sheet can
// print that honesty instead of pretending the post quotes
// a video it never heard.
//
// This file is pure: no I/O, no Flutter. The card IMAGE is
// drawn by engine/post_image_renderer.dart; the sheet that
// shows and edits these texts is ui/post_generator_sheet.dart.

/// One platform a post pack can be shaped for. Each platform
/// owns the facts its variant is built from: the post
/// image's pixel size, how many hashtags its template
/// carries, and — where the platform's caption habit is
/// short — the length its text is kept under.
enum PostPlatform {
  // Facebook: a post over the video; the card is the wide
  // 1200x630 share picture.
  facebook(
    label: 'Facebook',
    imageWidth: 1200,
    imageHeight: 630,
    hashtagLimit: 8,
    maxTextLength: null,
  ),

  // YouTube: the card is the video's thumbnail (1280x720)
  // and the text is a full description — hook, body, and
  // the hashtag block standing at the end.
  youtube(
    label: 'YouTube',
    imageWidth: 1280,
    imageHeight: 720,
    hashtagLimit: 12,
    maxTextLength: null,
  ),

  // TikTok: the card is a portrait cover (1080x1920) and
  // the caption is one short line — hook and hashtags
  // together, kept under the template's cap.
  tiktok(
    label: 'TikTok',
    imageWidth: 1080,
    imageHeight: 1920,
    hashtagLimit: 5,
    maxTextLength: 300,
  ),

  // Instagram: the card is a portrait post (1080x1350) and
  // the caption carries the hook, a short body, and the
  // hashtag block.
  instagram(
    label: 'Instagram',
    imageWidth: 1080,
    imageHeight: 1350,
    hashtagLimit: 15,
    maxTextLength: null,
  );

  // Enums with fields need a const constructor.
  const PostPlatform({
    required this.label,
    required this.imageWidth,
    required this.imageHeight,
    required this.hashtagLimit,
    required this.maxTextLength,
  });

  // The name shown on the platform choices.
  final String label;

  // The post image's pixel size for this platform.
  final int imageWidth;
  final int imageHeight;

  // How many hashtags this platform's template carries at
  // most (the extraction may well find fewer — it never
  // invents more).
  final int hashtagLimit;

  // The length this platform's generated text is kept
  // under, or null when its template has no cap (YouTube
  // descriptions and Facebook posts run long by design).
  final int? maxTextLength;
}

/// The card IMAGE's look — three templates, all drawn by
/// the renderer from the project's own frame and title.
enum PostTemplate {
  // The app's Clipper title style as a card: the frame
  // full-bleed, the title in the black box with the thin
  // yellow border along the bottom, ALL-CAPS-typed words
  // in yellow (the wave-67 heading, grown to a card).
  clipperBox('Clipper box'),

  // A clean dark band across the bottom of the frame, the
  // title in plain bold white inside it — the title
  // renderer's Bar habit, grown to a card.
  cleanBar('Clean bar'),

  // The frame darkened, the title big and centred over it
  // — the title renderer's Shadow habit, grown to a card.
  bigTitle('Big title');

  // Enums with fields need a const constructor.
  const PostTemplate(this.label);

  // The name shown on the template choices.
  final String label;
}

/// The material a post pack is generated FROM: the video's
/// title, its caption lines (empty when the video has no
/// captions), and its length in seconds. Immutable, like
/// every other model value.
class PostSource {
  // The video's title — the project's title text when it
  // has one, else the name the video goes by (the caller
  // owns that chain; the sheet lets the user edit it).
  final String title;

  // The video's caption lines, in order, blanks already
  // removed by the caller (the project's caption lines
  // with words, pinned to the video's length). Empty =
  // the video has no captions: the templates then work
  // from the title alone (see the file header).
  final List<String> transcriptLines;

  // The video's length, in seconds.
  final double durationSeconds;

  const PostSource({
    required this.title,
    this.transcriptLines = const [],
    required this.durationSeconds,
  });

  // True when the video has caption words to quote.
  bool get hasTranscript => transcriptLines.isNotEmpty;
}

/// The generated texts for one source: one per platform,
/// the hashtags each platform's text carries, and whether
/// the words came from a transcript or the title alone.
class PostTexts {
  // The text per platform, as generated (the sheet keeps
  // the user's edits on top of these).
  final Map<PostPlatform, String> byPlatform;

  // The hashtags picked for each platform (its own limit
  // applied) — the same tags its text carries, listed so
  // the sheet can show them as chips.
  final Map<PostPlatform, List<String>> hashtagsByPlatform;

  // True when the video's captions fed the texts; false =
  // title alone (the sheet prints that, plainly).
  final bool usedTranscript;

  const PostTexts({
    required this.byPlatform,
    required this.hashtagsByPlatform,
    required this.usedTranscript,
  });
}

/// The video's length as posts speak it: "0:09", "1:25",
/// "1:02:03" — minutes and seconds under an hour, hours
/// added past it. Rounded to the nearest second.
String formatPostDuration(double seconds) {
  // The whole-second length (a negative or NaN length —
  // never stored, but a hand-passed one — reads as zero).
  var total = seconds.isNaN || seconds < 0 ? 0 : seconds.round();
  // The clock fields, largest first.
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final secs = total % 60;
  // Two-digit padding for the smaller fields.
  String two(int value) => value.toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${two(minutes)}:${two(secs)}'
      : '$minutes:${two(secs)}';
}

// Words that carry no topic: they are never hashtags, no
// matter how often the captions say them. (Grammar words,
// pronouns, and the filler of spoken English.)
const Set<String> _stopwords = {
  'the', 'and', 'for', 'with', 'this', 'that', 'from', 'your',
  'you', 'are', 'was', 'were', 'will', 'would', 'can', 'could',
  'have', 'has', 'had', 'not', 'but', 'all', 'any', 'its', 'it',
  'in', 'on', 'of', 'to', 'a', 'an', 'is', 'am', 'be', 'do',
  'does', 'did', 'so', 'if', 'or', 'as', 'at', 'by', 'we', 'i',
  'he', 'she', 'they', 'them', 'his', 'her', 'their', 'our',
  'my', 'me', 'him', 'us', 'what', 'when', 'where', 'who',
  'how', 'why', 'just', 'like', 'one', 'two', 'get', 'got',
  'go', 'going', 'now', 'then', 'than', 'too', 'very', 'about',
  'into', 'over', 'after', 'before', 'here', 'there', 'out',
  'up', 'down', 'off', 'again', 'more', 'most', 'some', 'no',
  'yes', 'yeah', 'okay', 'well', 'really', 'much', 'many',
  'make', 'made', 'take', 'want', 'know', 'see', 'look',
  'let', 'lets', 'im', 'ive', 'dont', 'cant', 'thats',
  'way',
};

/// Picks up to [limit] hashtags from the words that are
/// ACTUALLY in [title] and [transcriptLines] — never from
/// anywhere else. A word earns its tag by being said: title
/// words count three times (the title is the topic stated
/// plainly), caption words once each; grammar words (the
/// stopword list above) and words under three letters never
/// earn one. Order: most-said first, ties by first
/// appearance. Each tag keeps the casing of the word's
/// first appearance ("YouTube" stays "#YouTube").
List<String> extractHashtags({
  required String title,
  required List<String> transcriptLines,
  required int limit,
}) {
  // The scores and first-appearance order, keyed by the
  // word's lowercase form; the display casing rides along.
  final scores = <String, int>{};
  final firstSeenAt = <String, int>{};
  final display = <String, String>{};
  // The running appearance counter (title first, then the
  // transcript in order — the material's own order).
  var appearance = 0;

  // Counts one stretch of text's words at [weight] each.
  void countWords(String text, int weight) {
    // Words are letter/digit runs; everything else splits.
    for (final match in RegExp(r'[A-Za-z0-9]+').allMatches(text)) {
      // This appearance's place in the material's order.
      final at = appearance++;
      // The word as written, and its counting key.
      final word = match.group(0)!;
      final key = word.toLowerCase();
      // Too short, or grammar: never a topic.
      if (word.length < 3 || _stopwords.contains(key)) continue;
      // A word of digits alone is a tag only when it reads
      // as a year (four digits, in the years' range) —
      // "1080" is a resolution, not a topic; "1945" is a
      // year people search by.
      if (RegExp(r'^\d+$').hasMatch(word)) {
        // The word as a number, for the year-range check.
        final value = int.tryParse(word) ?? 0;
        if (word.length != 4 || value < 1900 || value > 2099) {
          continue;
        }
      }
      scores[key] = (scores[key] ?? 0) + weight;
      firstSeenAt.putIfAbsent(key, () => at);
      display.putIfAbsent(key, () => word);
    }
  }

  // The title's words weigh three (see above).
  countWords(title, 3);
  // The transcript's words weigh one each.
  for (final line in transcriptLines) {
    countWords(line, 1);
  }

  // The ranking: score first, first appearance breaks ties.
  final keys = scores.keys.toList()
    ..sort((a, b) {
      final byScore = scores[b]!.compareTo(scores[a]!);
      return byScore != 0
          ? byScore
          : firstSeenAt[a]!.compareTo(firstSeenAt[b]!);
    });
  // The tags themselves, capped at the platform's limit.
  return [
    for (final key in keys.take(limit)) '#${display[key]}',
  ];
}

/// The hook line a post opens with: the first caption line
/// when the video has captions (the video's own first
/// words), else the title itself.
String postHookLine(PostSource source) {
  if (source.hasTranscript) {
    // The first caption line, trimmed for display.
    final first = source.transcriptLines.first.trim();
    if (first.isNotEmpty) return first;
  }
  return source.title.trim();
}

/// The body a post carries under its hook: the caption
/// lines AFTER the first, joined into one flowing stretch
/// and capped at about [maxChars] characters — cut at a
/// whole line's end, never mid-word, with no ellipsis
/// theatre (the post simply carries the video's opening
/// stretch; the rest is in the video). Empty when there is
/// no transcript, or nothing after the hook line.
String postBodyText(PostSource source, {int maxChars = 480}) {
  // No transcript (or only the hook line): no body.
  if (source.transcriptLines.length < 2) return '';
  // The lines after the hook, one by one, while they fit.
  final out = StringBuffer();
  for (final raw in source.transcriptLines.skip(1)) {
    // The line, trimmed for display.
    final line = raw.trim();
    if (line.isEmpty) continue;
    // The stretch with this line added.
    final candidate = out.isEmpty ? line : '${out.toString()} $line';
    // Past the cap: stop before this line (whole lines
    // only — see the header above).
    if (candidate.length > maxChars) break;
    out
      ..clear()
      ..write(candidate);
  }
  return out.toString();
}

/// Builds the whole pack's texts from [source]: one
/// template per platform, each filled from the same
/// material (see the file header for the honesty rules).
PostTexts buildPostTexts(PostSource source) {
  // The pieces every template shares.
  final title = source.title.trim();
  final hook = postHookLine(source);
  final body = postBodyText(source);
  // The per-platform texts and tags, built one by one.
  final texts = <PostPlatform, String>{};
  final tags = <PostPlatform, List<String>>{};
  for (final platform in PostPlatform.values) {
    // This platform's hashtags, from the material alone.
    final hashtags = extractHashtags(
      title: source.title,
      transcriptLines: source.transcriptLines,
      limit: platform.hashtagLimit,
    );
    tags[platform] = hashtags;
    // The tag block: the tags in a row, space-joined.
    final tagLine = hashtags.join(' ');
    // The template for this platform.
    texts[platform] = switch (platform) {
      // YouTube: a description — the title as its first
      // line, the hook and body as its paragraph, the
      // video's length stated as a fact, and the hashtag
      // block standing at the end. Title-only material
      // gets the title and the tags, nothing padded out.
      PostPlatform.youtube => [
          title,
          if (source.hasTranscript) ...[
            '',
            if (body.isEmpty) hook else '$hook $body',
            '',
            'Length: ${formatPostDuration(source.durationSeconds)}',
          ],
          if (tagLine.isNotEmpty) ...['', tagLine],
        ].join('\n'),
      // Facebook: the hook as the post's opening line, the
      // body under it, the tags at the end. Title-only:
      // the title itself opens the post.
      PostPlatform.facebook => [
          hook,
          if (body.isNotEmpty) ...['', body],
          if (tagLine.isNotEmpty) ...['', tagLine],
        ].join('\n'),
      // Instagram: the hook, a shorter body, then the tag
      // block set apart by a dotted break (the platform's
      // own caption habit).
      PostPlatform.instagram => [
          hook,
          if (body.isNotEmpty) ...[
            '',
            postBodyText(source, maxChars: 280),
          ],
          if (tagLine.isNotEmpty) ...['', '.', tagLine],
        ].join('\n'),
      // TikTok: one short line — hook and tags together,
      // kept under the platform's cap by buildTikTokText.
      PostPlatform.tiktok => _buildTikTokText(
          hook: hook,
          hashtags: hashtags,
          maxLength: platform.maxTextLength!,
        ),
    };
  }
  return PostTexts(
    byPlatform: texts,
    hashtagsByPlatform: tags,
    usedTranscript: source.hasTranscript,
  );
}

// TikTok's one-line template: the hook, then as many of
// the hashtags as fit under [maxLength] — tags are dropped
// from the END (the most-said stand first, so the kept
// ones are the strongest), and a hook that alone runs past
// the cap is cut at a word boundary. The result never
// exceeds [maxLength].
String _buildTikTokText({
  required String hook,
  required List<String> hashtags,
  required int maxLength,
}) {
  // The hook, cut to the cap at a word boundary when it
  // alone is too long.
  var text = hook.trim();
  if (text.length > maxLength) {
    // The cut point: the cap, walked back to a space.
    var cut = maxLength;
    while (cut > 0 && text[cut] != ' ') {
      cut--;
    }
    // No space at all in the stretch: a hard cut.
    if (cut == 0) cut = maxLength;
    text = text.substring(0, cut).trim();
  }
  // Add tags while the line still fits.
  for (final tag in hashtags) {
    // The line with this tag added.
    final candidate = text.isEmpty ? tag : '$text $tag';
    if (candidate.length > maxLength) break;
    text = candidate;
  }
  return text;
}

/// The generated text for ONE platform when the sheet's
/// title has been edited: the templates re-fill from the
/// edited title (the transcript is the video's own and
/// does not change). [platform] picks the template; the
/// answer is that platform's fresh text.
String buildPlatformText(PostPlatform platform, PostSource source) {
  return buildPostTexts(source).byPlatform[platform]!;
}

/// The hashtags for ONE platform under an edited title
/// (the sheet's chips re-pick on a title edit, like the
/// texts re-fill).
List<String> platformHashtags(PostPlatform platform, PostSource source) {
  return extractHashtags(
    title: source.title,
    transcriptLines: source.transcriptLines,
    limit: platform.hashtagLimit,
  );
}
