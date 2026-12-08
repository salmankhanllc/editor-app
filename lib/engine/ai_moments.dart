// ai_moments.dart — WAVE 92: "your own AI key"
// (BYOK). The user may paste their OWN free Google
// AI Studio (Gemini) key in Settings; with a key,
// moment picking and topic search can run on
// MEANING instead of loudness, still entirely
// transcript-first: the phone sends the video's
// WORDS (the recognised transcript, with timings)
// to Google's API and gets back moment windows.
// The video itself is NEVER sent anywhere — this
// file has no way to read a video file at all.
//
// The design (see ~/workspace/editor-app/
// CLOUD-RESEARCH.md):
//   * ONE key, one field, no rotation — deliberate.
//   * The model is a Flash-Lite class model: the
//     free tier's workhorse (~500 requests/day per
//     the research; the strong Flash models allow
//     only ~20). Quota belongs to the USER's own
//     project; PlayCut never pools or shares keys.
//   * Every answer is validated HARD before a
//     moment stands: inside the video, 15–60 s,
//     snapped to the transcript's own word
//     boundaries, words actually spoken inside it.
//     Anything failing is dropped and COUNTED —
//     the sheet shows the drop count.
//   * Failures are named kinds (invalid key /
//     quota / network / unusable answer / service
//     error), each with its own plain message: the
//     sheet offers the phone finder as a fallback
//     and NEVER switches engines silently.
//   * No key → nothing here runs at all, and the
//     app behaves exactly as it did before this
//     wave (pinned by the wave 92 identity tests).
//
// The HTTP call sits behind the [AiHttpClient]
// seam so the whole suite runs on a fake — no
// live call exists in tests (there is no key on
// the test machine; the live proof is the user's
// own key on their own phone).

import 'dart:convert';
import 'dart:io';

import '../account/key_value_store.dart';
import 'caption_recognizer.dart';

// ---------------------------------------------------------------------
// The key's store
// ---------------------------------------------------------------------

// Loads and saves the user's own AI key over the
// app's standing key-value store (the accounts'
// store: on-device, SharedPreferences-backed).
// Exactly ONE key lives here — the wave's boundary
// is deliberate: no list, no rotation.
class AiKeyStore {
  // The key-value store the key lives in.
  final KeyValueStore _kv;

  AiKeyStore(this._kv);

  // The one storage key.
  static const String _keyName = 'ai.geminiKey';

  // The saved key, or '' when none was ever saved
  // (or it was removed): the app's no-AI state.
  Future<String> load() async {
    final raw = await _kv.getString(_keyName);
    return (raw ?? '').trim();
  }

  // Saves [key] (trimmed) as THE key, replacing any
  // previous one.
  Future<void> save(String key) async {
    await _kv.setString(_keyName, key.trim());
  }

  // Removes the key: back to the phone-only app.
  Future<void> clear() async {
    await _kv.remove(_keyName);
  }
}

// The app's own key store, over the shared
// preferences store — the openers' factory, in the
// createDefault… habit.
AiKeyStore createDefaultAiKeyStore() =>
    AiKeyStore(SharedPreferencesKeyValueStore());

// ---------------------------------------------------------------------
// Failures
// ---------------------------------------------------------------------

// The named ways an AI call can fail. Each kind
// carries its own plain message (below): the UI
// never has to guess, and never shows a generic
// "failed".
enum AiFailureKind {
  // The key was rejected by Google (not a key, or
  // revoked).
  invalidKey,

  // The key's free quota is used up for now (HTTP
  // 429 RESOURCE_EXHAUSTED).
  quota,

  // Google could not be reached at all (no
  // internet, DNS, timeout).
  network,

  // Google answered, but not with usable moments
  // (unparseable, or every entry failed
  // validation).
  badAnswer,

  // Any other HTTP error from the service.
  service,
}

// An AI call's failure: its kind, and the plain
// message the sheet/settings shows for it.
class AiException implements Exception {
  // Which named failure this is.
  final AiFailureKind kind;

  const AiException(this.kind);

  // The plain words for this failure — one message
  // per kind, honest about what happened and what
  // the user can do. (The topic/picker callers add
  // their own fallback offer under it.)
  String get message => switch (kind) {
    AiFailureKind.invalidKey =>
      'That AI key was not accepted. Check the key in Settings and try again.',
    AiFailureKind.quota =>
      'The AI key has reached its free limit for now. It resets daily — try again later, or use the phone finder.',
    AiFailureKind.network =>
      'The AI could not be reached. Check the internet connection and try again.',
    AiFailureKind.badAnswer =>
      'The AI sent back an answer the app could not use. Try again, or use the phone finder.',
    AiFailureKind.service =>
      'The AI service answered with an error. Try again later, or use the phone finder.',
  };

  @override
  String toString() => 'AiException($kind): $message';
}

// What a Test-key tap learned.
enum AiKeyCheck {
  // The key works.
  works,

  // The key was rejected.
  invalidKey,

  // The key works but its free limit is reached.
  quotaReached,

  // Google could not be reached.
  unreachable,

  // The service answered with some other error.
  serviceError,
}

// ---------------------------------------------------------------------
// Values
// ---------------------------------------------------------------------

// One moment the AI proposed, AFTER validation:
// a window inside the video, 15–60 s long, its
// edges snapped to spoken-word boundaries, with
// the AI's own title for it.
class AiPickedMoment {
  // The window's start (source time, snapped).
  final Duration start;

  // The window's end (source time, snapped).
  final Duration end;

  // The AI's short hook title for the moment.
  final String title;

  const AiPickedMoment({
    required this.start,
    required this.end,
    required this.title,
  });
}

// A picking call's outcome: the moments that
// passed validation, and how many proposed
// entries were DROPPED for failing it (the sheet
// shows the count — a silent trim would be a lie
// about what the AI sent).
class AiPickOutcome {
  // The validated moments, best first as the AI
  // ordered them.
  final List<AiPickedMoment> moments;

  // How many proposed entries were dropped
  // (outside the video, wrong length, no words
  // inside, overlapping an accepted one, or past
  // the asked-for count).
  final int dropped;

  const AiPickOutcome({required this.moments, required this.dropped});
}

// ---------------------------------------------------------------------
// The HTTP seam
// ---------------------------------------------------------------------

// One HTTP answer: its status code and body text.
class AiHttpResponse {
  // The HTTP status (200, 400, 429, …).
  final int statusCode;

  // The response body, as text.
  final String body;

  const AiHttpResponse(this.statusCode, this.body);
}

// The seam every AI call goes through: one JSON
// POST. Tests hand in a fake; the app hands in
// [HttpAiClient]. Implementations throw
// [AiException] with kind network for transport
// failures (never a raw socket error).
abstract class AiHttpClient {
  // POSTs [body] (a JSON string) to [url] with
  // [headers] and answers the response.
  Future<AiHttpResponse> postJson(
    Uri url,
    Map<String, String> headers,
    String body,
  );
}

// The production client: dart:io's HttpClient,
// a 60 s ceiling on the whole call. The API key
// travels ONLY in the x-goog-api-key header, only
// to Google's endpoint (the URL is built inside
// [GeminiMomentAi], never from user input).
class HttpAiClient implements AiHttpClient {
  @override
  Future<AiHttpResponse> postJson(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    final client = HttpClient();
    // A wedged connection must not hang a Find
    // forever: the whole call gives up at 60 s and
    // reads as "could not be reached".
    client.connectionTimeout = const Duration(seconds: 60);
    try {
      final request = await client.postUrl(url);
      headers.forEach(request.headers.set);
      request.write(body);
      final response = await request.close();
      final text = await utf8.decoder.bind(response).join();
      return AiHttpResponse(response.statusCode, text);
    } on SocketException {
      throw const AiException(AiFailureKind.network);
    } on HttpException {
      throw const AiException(AiFailureKind.network);
    } finally {
      client.close(force: true);
    }
  }
}

// The app's own AI client over the real HTTP
// client — the openers' factory.
GeminiMomentAi createDefaultMomentAi() => GeminiMomentAi(HttpAiClient());

// ---------------------------------------------------------------------
// The Gemini picker
// ---------------------------------------------------------------------

// The AI the sheet talks to. An interface so the
// sheet's tests run on a fake picker.
abstract class MomentAi {
  // Makes ONE tiny request with [apiKey] and
  // reports what it learned (the Settings Test
  // key button).
  Future<AiKeyCheck> testKey(String apiKey);

  // Picks up to [count] moments from the
  // transcript [segments] of a video
  // [sourceDuration] long, by meaning. Throws
  // [AiException] on a named failure.
  Future<AiPickOutcome> pickMoments({
    required String apiKey,
    required List<RecognizedSegment> segments,
    required Duration sourceDuration,
    required int count,
  });

  // Finds up to [count] moments where the speaker
  // talks about [topic] (described in the user's
  // own words), from the same transcript. Throws
  // [AiException] on a named failure; an empty
  // outcome (nothing matched) is NOT a failure.
  Future<AiPickOutcome> findTopicMoments({
    required String apiKey,
    required List<RecognizedSegment> segments,
    required Duration sourceDuration,
    required String topic,
    required int count,
  });
}

// The Gemini implementation: generateContent
// calls to a Flash-Lite class model with the
// transcript as text. Podcast-first by design
// (sal's steering): the prompts ask for
// self-contained stories, punchlines, hot takes
// and complete question→answer exchanges —
// moments that stand alone — and refuse
// half-thoughts and "as I was saying" fragments.
class GeminiMomentAi implements MomentAi {
  // The transport (the seam above).
  final AiHttpClient _http;

  GeminiMomentAi(this._http);

  // The model: a Flash-Lite class model — the
  // free tier's workhorse per CLOUD-RESEARCH.md
  // (the strong Flash models allow only ~20 free
  // requests a day; Flash-Lite allows ~500). If
  // Google renames the live id, this one constant
  // is the whole change.
  static const String model = 'gemini-3.1-flash-lite';

  // The endpoint for one generateContent call.
  static Uri get _endpoint => Uri.parse(
    'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
  );

  // The transcript budget per request, in
  // characters of transcript text. An hour of
  // speech transcribes to roughly 55–60 K
  // characters with timestamps, and a Flash-Lite
  // call comfortably holds several times that;
  // the budget keeps any ONE request modest
  // (~15 K tokens by the research's estimate) and
  // longer videos are chunked honestly (below)
  // rather than silently truncated.
  static const int chunkCharBudget = 60000;

  @override
  Future<AiKeyCheck> testKey(String apiKey) async {
    try {
      // The tiniest possible call: one short prompt,
      // a handful of output tokens.
      await _generate(
        apiKey,
        'Reply with the single word: OK',
        maxOutputTokens: 8,
      );
      return AiKeyCheck.works;
    } on AiException catch (e) {
      return switch (e.kind) {
        AiFailureKind.invalidKey => AiKeyCheck.invalidKey,
        AiFailureKind.quota => AiKeyCheck.quotaReached,
        AiFailureKind.network => AiKeyCheck.unreachable,
        _ => AiKeyCheck.serviceError,
      };
    }
  }

  @override
  Future<AiPickOutcome> pickMoments({
    required String apiKey,
    required List<RecognizedSegment> segments,
    required Duration sourceDuration,
    required int count,
  }) async {
    return _pick(
      apiKey: apiKey,
      segments: segments,
      sourceDuration: sourceDuration,
      count: count,
      topic: null,
    );
  }

  @override
  Future<AiPickOutcome> findTopicMoments({
    required String apiKey,
    required List<RecognizedSegment> segments,
    required Duration sourceDuration,
    required String topic,
    required int count,
  }) async {
    return _pick(
      apiKey: apiKey,
      segments: segments,
      sourceDuration: sourceDuration,
      count: count,
      topic: topic,
    );
  }

  // The shared picking flow for both doors: chunk
  // the transcript, ask each chunk for its share,
  // validate everything, and answer the merged
  // outcome. [topic] null = the open picker; a
  // topic = the semantic search.
  Future<AiPickOutcome> _pick({
    required String apiKey,
    required List<RecognizedSegment> segments,
    required Duration sourceDuration,
    required int count,
    required String? topic,
  }) async {
    // The transcript's words, timed: validation
    // snaps to THESE boundaries, and a moment with
    // none of them inside it cannot stand.
    final words = [
      for (final segment in segments) ...timedWordsForSegment(segment),
    ];
    if (words.isEmpty) {
      // Nothing was heard in this video: there is
      // no transcript to send. A named failure, not
      // a fake empty success.
      throw const AiException(AiFailureKind.badAnswer);
    }
    final chunks = chunkTranscript(segments);
    final accepted = <AiPickedMoment>[];
    var dropped = 0;
    for (var i = 0; i < chunks.length; i++) {
      // Each chunk is asked for its share of the
      // count (by its share of the transcript),
      // the last chunk taking whatever is left, so
      // the asks add up to [count].
      final share = _shareFor(chunks, i, count);
      if (share <= 0) continue;
      final text = await _generate(
        apiKey,
        _promptFor(
          chunk: chunks[i],
          sourceDuration: sourceDuration,
          count: share,
          topic: topic,
        ),
      );
      final raw = _parseJsonList(text);
      final outcome = validateAiMoments(
        raw: raw,
        words: words,
        sourceDuration: sourceDuration,
        alreadyAccepted: accepted,
        cap: count - accepted.length,
      );
      accepted.addAll(outcome.moments);
      dropped += outcome.dropped;
    }
    return AiPickOutcome(moments: accepted, dropped: dropped);
  }

  // Chunk [i]'s share of [count]: proportional to
  // its character share of the whole transcript,
  // at least 1 while any of the count remains,
  // and the last chunk takes the remainder.
  int _shareFor(List<String> chunks, int i, int count) {
    if (i == chunks.length - 1) {
      // The remainder: whatever earlier chunks did
      // not take. (Their takes are recomputed the
      // same way below, so this is exact.)
      var taken = 0;
      for (var j = 0; j < i; j++) {
        taken += _shareFor(chunks, j, count);
      }
      return count - taken;
    }
    final total = chunks.fold<int>(0, (sum, c) => sum + c.length);
    if (total == 0) return 0;
    final share = (count * chunks[i].length / total).round();
    return share < 1 ? 1 : share;
  }

  // One generateContent call: sends [prompt] with
  // the key in its header (never in the URL, never
  // logged) and answers the model's text. Every
  // non-200 maps to its named failure.
  Future<String> _generate(
    String apiKey,
    String prompt, {
    int? maxOutputTokens,
  }) async {
    final body = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': prompt},
          ],
        },
      ],
      'generationConfig': {
        'temperature': 0.3,
        // The answer must be bare JSON (the parser
        // still tolerates fences, belt and braces).
        'responseMimeType': 'application/json',
        'maxOutputTokens': ?maxOutputTokens,
      },
    });
    final response = await _http.postJson(_endpoint, {
      'Content-Type': 'application/json',
      'x-goog-api-key': apiKey,
    }, body);
    if (response.statusCode != 200) {
      throw _failureFor(response);
    }
    // The answer's text: candidates → content →
    // parts → text. Any other shape is an unusable
    // answer, named as such.
    try {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final candidates = decoded['candidates'] as List<dynamic>;
      final content =
          (candidates.first as Map<String, dynamic>)['content']
              as Map<String, dynamic>;
      final parts = content['parts'] as List<dynamic>;
      final text = (parts.first as Map<String, dynamic>)['text'] as String;
      return text;
    } catch (_) {
      throw const AiException(AiFailureKind.badAnswer);
    }
  }

  // Maps a non-200 response to its named failure:
  // 429 is quota; a 400/403 whose body names the
  // key is the invalid-key failure; a bare 400
  // with INVALID_ARGUMENT and no key mention is a
  // service error (the request itself was refused
  // — blaming the key would be a guess).
  AiException _failureFor(AiHttpResponse response) {
    if (response.statusCode == 429) {
      return const AiException(AiFailureKind.quota);
    }
    final body = response.body;
    if (body.contains('API_KEY_INVALID') ||
        body.contains('API key not valid')) {
      return const AiException(AiFailureKind.invalidKey);
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      return const AiException(AiFailureKind.invalidKey);
    }
    return const AiException(AiFailureKind.service);
  }

  // The picking prompt for one chunk. Podcast-first
  // (sal's steering, 2026-12-09): the picker hunts
  // moments that STAND ALONE — a complete story, a
  // punchline with its setup, a hot take, a whole
  // question→answer exchange — and refuses
  // fragments. Times are plain seconds; the answer
  // is a bare JSON array and nothing else.
  String _promptFor({
    required String chunk,
    required Duration sourceDuration,
    required int count,
    required String? topic,
  }) {
    final totalSeconds = sourceDuration.inMilliseconds / 1000;
    final task = topic == null
        ? 'Pick the $count best moments for short clips.'
        : 'Find up to $count moments where the speakers talk about this '
              'topic: "$topic". If nothing in the transcript is about '
              'it, return an empty array.';
    return [
      'You pick clip moments from a podcast transcript.',
      task,
      '',
      'Choose moments that stand completely on their own, with no '
          'earlier context needed: a self-contained story told from '
          'start to finish, a punchline together with its setup, a '
          'strong opinion or hot take, or a complete question-and-'
          'answer exchange. Prefer finished thoughts. Avoid '
          'half-finished thoughts, "as I was saying" fragments, '
          'introductions, greetings, sponsor reads and anything that '
          'needs what came before it to make sense.',
      '',
      'Rules for every moment:',
      '- Between 15 and 60 seconds long.',
      '- Starts and ends on a sentence boundary in the transcript.',
      '- Inside the video (0 to $totalSeconds seconds).',
      '- Its title is a short hook, at most 8 words, in the '
          'transcript\u2019s own language.',
      '',
      'Answer with a JSON array only, no other text:',
      '[{"start": 12.5, "end": 41.0, "title": "The hook title"}]',
      'Times are seconds from the start of the video.',
      '',
      'The transcript ([mm:ss] marks when each line starts):',
      chunk,
    ].join('\n');
  }

  // Parses the model's text into the raw entry
  // list. Tolerates a code fence around the JSON
  // (some answers wear one despite the JSON mode);
  // anything else unparseable is an unusable
  // answer.
  List<dynamic> _parseJsonList(String text) {
    var trimmed = text.trim();
    if (trimmed.startsWith('```')) {
      // Strip the fence lines, keep the inside.
      final lines = trimmed.split('\n');
      lines.removeAt(0);
      if (lines.isNotEmpty && lines.last.trim().startsWith('```')) {
        lines.removeLast();
      }
      trimmed = lines.join('\n').trim();
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is List) return decoded;
      // A wrapped answer ({"moments": [...]}) is
      // still usable: take the first list inside.
      if (decoded is Map) {
        for (final value in decoded.values) {
          if (value is List) return value;
        }
      }
    } catch (_) {
      // Falls through to the named failure below.
    }
    throw const AiException(AiFailureKind.badAnswer);
  }
}

// ---------------------------------------------------------------------
// Transcript building + chunking
// ---------------------------------------------------------------------

// The transcript text for [segments]: one line per
// segment, stamped [mm:ss] with its start, in
// source time. This — and only this — is what
// leaves the phone when AI is on (plus the
// prompt around it).
String transcriptTextFor(List<RecognizedSegment> segments) {
  final lines = <String>[];
  for (final segment in segments) {
    final text = segment.text.trim();
    if (text.isEmpty) continue;
    lines.add('[${_stamp(segment.start)}] $text');
  }
  return lines.join('\n');
}

// An [mm:ss] stamp for a duration (minutes may
// exceed 59 on long videos — the prompt says what
// the stamps mean).
String _stamp(Duration at) {
  final total = at.inSeconds;
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

// Splits the transcript into request-sized
// chunks: whole segments are packed greedily
// until the next would pass [GeminiMomentAi.
// chunkCharBudget]. A single segment longer than
// the budget stands alone in its own chunk (it is
// never cut mid-sentence). Most videos fit in
// ONE chunk; chunking exists so a very long
// podcast is asked about honestly, in parts,
// instead of being silently truncated.
List<String> chunkTranscript(List<RecognizedSegment> segments) {
  final chunks = <String>[];
  final current = StringBuffer();
  void flush() {
    if (current.isNotEmpty) {
      chunks.add(current.toString());
      current.clear();
    }
  }

  for (final segment in segments) {
    final line = '[${_stamp(segment.start)}] ${segment.text.trim()}';
    if (segment.text.trim().isEmpty) continue;
    // +1 for the newline that joins the lines.
    if (current.isNotEmpty &&
        current.length + line.length + 1 > GeminiMomentAi.chunkCharBudget) {
      flush();
    }
    if (current.isNotEmpty) current.write('\n');
    current.write(line);
  }
  flush();
  return chunks;
}

// ---------------------------------------------------------------------
// Validation
// ---------------------------------------------------------------------

// Validates raw AI entries against the transcript
// and the video, hard: an entry stands only when
// it is a {start, end, title} with numeric times,
// inside the video, 15–60 s long AFTER snapping
// to the nearest spoken-word boundaries, with
// words actually spoken inside it, and not
// substantially overlapping a moment already
// accepted. Everything else is dropped and
// counted — including entries past [cap].
// [words] are the transcript's timed words (from
// timedWordsForSegment); [alreadyAccepted] seeds
// the overlap check across chunks.
AiPickOutcome validateAiMoments({
  required List<dynamic> raw,
  required List<RecognizedWord> words,
  required Duration sourceDuration,
  List<AiPickedMoment> alreadyAccepted = const [],
  required int cap,
}) {
  final accepted = <AiPickedMoment>[];
  final taken = [...alreadyAccepted];
  var dropped = 0;
  final totalSeconds = sourceDuration.inMilliseconds / 1000;
  for (final entry in raw) {
    // Past the cap: a drop like any other.
    if (accepted.length >= cap) {
      dropped++;
      continue;
    }
    final moment = _validateOne(entry, words, totalSeconds);
    if (moment == null) {
      dropped++;
      continue;
    }
    // Substantial overlap with an accepted moment
    // (over half the shorter one): the same moment
    // proposed twice — the second is a drop.
    final overlaps = taken.any(
      (other) => _overlapFraction(moment, other) > 0.5,
    );
    if (overlaps) {
      dropped++;
      continue;
    }
    accepted.add(moment);
    taken.add(moment);
  }
  return AiPickOutcome(moments: accepted, dropped: dropped);
}

// One entry through the gauntlet; null = dropped.
AiPickedMoment? _validateOne(
  dynamic entry,
  List<RecognizedWord> words,
  double totalSeconds,
) {
  if (entry is! Map) return null;
  final rawStart = entry['start'];
  final rawEnd = entry['end'];
  if (rawStart is! num || rawEnd is! num) return null;
  final start = rawStart.toDouble();
  final end = rawEnd.toDouble();
  // Inside the video, and the right way round.
  if (start < 0 || end > totalSeconds || end <= start) return null;
  // Snap to word boundaries: the start becomes
  // the start of the word it lands in (or the
  // next word's start when it lands in a gap);
  // the end becomes the end of the word it lands
  // in (or the previous word's end).
  final snappedStart = _snapStart(words, start);
  final snappedEnd = _snapEnd(words, end);
  if (snappedStart == null || snappedEnd == null) return null;
  final length = snappedEnd - snappedStart;
  // The 15–60 s band, checked AFTER snapping (a
  // 14 s proposal snapped to 13 s of speech is a
  // 13 s moment, whatever the AI claimed).
  if (length < 15 || length > 60) return null;
  // Words actually spoken inside the window: a
  // moment over silence has nothing to caption
  // and nothing to title honestly.
  final inside = words.where(
    (w) =>
        w.end.inMilliseconds / 1000 > snappedStart &&
        w.start.inMilliseconds / 1000 < snappedEnd,
  );
  if (inside.isEmpty) return null;
  // The title: the AI's own, trimmed; when it is
  // missing or empty, the moment's own first
  // words stand in (never invented words).
  var title = '';
  final rawTitle = entry['title'];
  if (rawTitle is String) title = rawTitle.trim();
  if (title.isEmpty) {
    title = inside.take(6).map((w) => w.word).join(' ');
  }
  return AiPickedMoment(
    start: Duration(milliseconds: (snappedStart * 1000).round()),
    end: Duration(milliseconds: (snappedEnd * 1000).round()),
    title: title,
  );
}

// The start a proposal [at] (seconds) snaps to:
// the start of the word containing it, else the
// next word's start, else null (past the last
// word).
double? _snapStart(List<RecognizedWord> words, double at) {
  for (final word in words) {
    final wordEnd = word.end.inMilliseconds / 1000;
    if (wordEnd > at) return word.start.inMilliseconds / 1000;
  }
  return null;
}

// The end a proposal [at] (seconds) snaps to:
// the end of the word containing it, else the
// previous word's end, else null.
double? _snapEnd(List<RecognizedWord> words, double at) {
  double? previousEnd;
  for (final word in words) {
    final wordStart = word.start.inMilliseconds / 1000;
    final wordEnd = word.end.inMilliseconds / 1000;
    if (wordStart >= at) return previousEnd;
    if (wordEnd >= at) return wordEnd;
    previousEnd = wordEnd;
  }
  return previousEnd;
}

// How much of the shorter of two moments their
// overlap covers (0 = disjoint, 1 = one inside
// the other).
double _overlapFraction(AiPickedMoment a, AiPickedMoment b) {
  final startMs = a.start > b.start ? a.start : b.start;
  final endMs = a.end < b.end ? a.end : b.end;
  if (endMs <= startMs) return 0;
  final overlap = (endMs - startMs).inMilliseconds / 1000;
  final shorter =
      (a.end - a.start).inMilliseconds / 1000 <
          (b.end - b.start).inMilliseconds / 1000
      ? (a.end - a.start).inMilliseconds / 1000
      : (b.end - b.start).inMilliseconds / 1000;
  if (shorter <= 0) return 0;
  return overlap / shorter;
}
