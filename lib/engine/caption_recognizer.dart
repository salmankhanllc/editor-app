// caption_recognizer.dart — AUTO captions (wave 68): the
// phone's own speech listener hears the selected clip's used
// window and the words come back as timed segments, which the
// pure functions below turn into the project's ordinary
// caption lines (models/captions.dart).
//
// The route, and its honesty rules:
//   * The listening is ANDROID'S OWN on-device speech
//     recogniser (android.speech.SpeechRecognizer), reached
//     through the "editor/captions" platform channel in
//     MainActivity.kt. No API key, no paid service, nothing
//     is uploaded, and no language model is ever downloaded
//     by this app — when the phone has no on-device listener,
//     or the chosen language is not on the phone, the flow
//     fails with a NAMED, plain-English error (see
//     CaptionRecognitionException), never a silent empty
//     result.
//   * The recogniser is fed the clip's AUDIO, not the
//     microphone: the used window is extracted to WAV files
//     in the app's files folder through the ordinary engine
//     seams (FfmpegRunner + the argument builder below), in
//     bounded chunks (see CaptionRecognizer.chunkLength),
//     and each chunk's file is handed to the recogniser
//     through Android's audio-source extra
//     (RecognizerIntent.EXTRA_AUDIO_SOURCE — a file
//     descriptor plus the PCM format extras).
//   * Word timings come from the recogniser's own parts
//     (android.speech.RecognitionPart) when it returns them;
//     when it does not, each segment's duration is split
//     across its words in proportion to their length (see
//     timedWordsForSegment) — an estimate, and the cues stay
//     editable in the panel for exactly that reason.
//
// Listening sits behind an interface, like every service in
// this app (MomentFinder, SilenceFinder): the platform
// implementation below, and a fake in the tests
// (test/fakes.dart), so the panel flow is exercised without
// a phone.

import 'dart:io';

import 'package:flutter/services.dart';

import '../models/captions.dart';
import '../models/clip.dart';
import '../models/project.dart';
import 'ffmpeg_command_builder.dart';
import 'ffmpeg_runner.dart';

// The languages the Auto captions sheet offers. A short,
// deliberate list — the languages this app's users speak —
// each with the BCP-47 tag the recogniser is asked for. The
// honest-language rule stands: the recogniser is asked for
// EXACTLY the language the user picked, never quietly
// English instead.
enum CaptionLanguage {
  // English — the sheet's default.
  english('English', 'en'),

  // Urdu.
  urdu('Urdu', 'ur'),

  // Hindi.
  hindi('Hindi', 'hi'),

  // Punjabi.
  punjabi('Punjabi', 'pa'),

  // Arabic.
  arabic('Arabic', 'ar'),

  // Spanish.
  spanish('Spanish', 'es');

  // Enums with fields need a const constructor.
  const CaptionLanguage(this.label, this.tag);

  // The name shown in the sheet's language picker.
  final String label;

  // The BCP-47 language tag handed to the recogniser.
  final String tag;
}

// One recognised WORD with its window (wave 68): the word as
// heard, and when it is spoken, measured from the start of
// the window that was listened to. Immutable.
class RecognizedWord {
  // The word as heard.
  final String word;

  // When the word starts, from the window's start.
  final Duration start;

  // When the word ends, from the window's start.
  final Duration end;

  const RecognizedWord({
    required this.word,
    required this.start,
    required this.end,
  });

  // This word moved [by] later (a chunk's offset within the
  // window — see PlatformCaptionRecognizer).
  RecognizedWord shifted(Duration by) {
    return RecognizedWord(word: word, start: start + by, end: end + by);
  }

  // This word as plain JSON-able values (wave 82: the
  // Direct Clips session store writes heard words to
  // disk so an interrupted Make Clips visit can be
  // restored whole — see engine/direct_clip_session.dart).
  Map<String, Object?> toJson() => {
        'word': word,
        'startMs': start.inMilliseconds,
        'endMs': end.inMilliseconds,
      };

  // A word read back from [toJson]'s values.
  factory RecognizedWord.fromJson(Map<String, Object?> json) {
    return RecognizedWord(
      word: json['word'] as String? ?? '',
      start: Duration(milliseconds: (json['startMs'] as num?)?.toInt() ?? 0),
      end: Duration(milliseconds: (json['endMs'] as num?)?.toInt() ?? 0),
    );
  }

  // Two words are equal when their text and window match.
  @override
  bool operator ==(Object other) =>
      other is RecognizedWord &&
      other.word == word &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(word, start, end);
}

// One recognised SEGMENT: a run of speech the recogniser
// answered for (one chunk's worth, here), with its window
// measured from the start of the window that was listened
// to. [words] carries the recogniser's own word timings
// when it returned them, and is null when it did not — the
// proportional split (timedWordsForSegment) then applies.
class RecognizedSegment {
  // The words as heard, in order.
  final String text;

  // When the segment starts, from the window's start.
  final Duration start;

  // When the segment ends, from the window's start.
  final Duration end;

  // The recogniser's word timings, or null (see above).
  final List<RecognizedWord>? words;

  const RecognizedSegment({
    required this.text,
    required this.start,
    required this.end,
    this.words,
  });

  // This segment moved [by] later (a chunk's offset within
  // the window), its word timings riding along.
  RecognizedSegment shifted(Duration by) {
    return RecognizedSegment(
      text: text,
      start: start + by,
      end: end + by,
      words: words == null
          ? null
          : [for (final word in words!) word.shifted(by)],
    );
  }

  // This segment as plain JSON-able values (wave 82:
  // the Direct Clips session store — see RecognizedWord
  // .toJson). A null [words] stays null: "the recogniser
  // gave no timings" is a fact the restore must keep.
  Map<String, Object?> toJson() => {
        'text': text,
        'startMs': start.inMilliseconds,
        'endMs': end.inMilliseconds,
        'words': words == null
            ? null
            : [for (final word in words!) word.toJson()],
      };

  // A segment read back from [toJson]'s values.
  factory RecognizedSegment.fromJson(Map<String, Object?> json) {
    // The stored word timings, when any were stored.
    final storedWords = json['words'];
    return RecognizedSegment(
      text: json['text'] as String? ?? '',
      start: Duration(milliseconds: (json['startMs'] as num?)?.toInt() ?? 0),
      end: Duration(milliseconds: (json['endMs'] as num?)?.toInt() ?? 0),
      words: storedWords == null
          ? null
          : [
              for (final word in storedWords as List)
                RecognizedWord.fromJson(
                  (word as Map).cast<String, Object?>(),
                ),
            ],
    );
  }

  // Two segments are equal when their text, window and word
  // timings match (the timings walked element by element).
  @override
  bool operator ==(Object other) {
    if (other is! RecognizedSegment) return false;
    if (other.text != text || other.start != start || other.end != end) {
      return false;
    }
    final mine = words;
    final theirs = other.words;
    if (mine == null || theirs == null) return mine == theirs;
    if (mine.length != theirs.length) return false;
    for (var i = 0; i < mine.length; i++) {
      if (mine[i] != theirs[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        text,
        start,
        end,
        words == null ? null : Object.hashAll(words!),
      );
}

// A NAMED auto-captions failure: a stable [code] the flow
// can branch on ('cancelled' above all) and a plain-English
// [message] the sheet shows word for word. Listening that
// cannot happen must say why — never a generic "failed"
// (LESSONS.md rule 3) and never a silent empty result.
class CaptionRecognitionException implements Exception {
  // The failure's stable name (see the throw sites: the
  // platform channel's error codes pass through unchanged,
  // so a Kotlin-side 'languageNotDownloaded' and a Dart-side
  // one are the same word to the flow).
  final String code;

  // The failure in plain English, fit to show the user.
  final String message;

  const CaptionRecognitionException(this.code, this.message);

  // The exception reads as its message (the house habit —
  // a snackbar printing the exception prints the reason).
  @override
  String toString() => message;
}

// What every caption listener must be able to do.
abstract class CaptionRecognizer {
  // The longest stretch of audio handed to the recogniser
  // in one ask. The on-device recogniser listens in
  // sessions, not files: bounded chunks keep each ask
  // inside what a session can hold, and give the sheet a
  // progress fraction with real steps in it.
  static const Duration chunkLength = Duration(seconds: 60);

  // The sample rate the extracted chunks are written at —
  // the rate speech recognisers are built for, and the one
  // the platform side declares in its format extras.
  static const int sampleRate = 16000;

  // The most words one caption cue carries (the grouping
  // rule in groupCaptionCues): a cue is a glance, not a
  // paragraph.
  static const int maxWordsPerCue = 7;

  // The longest span one caption cue covers, in the same
  // grouping rule.
  static const Duration maxCueSpan = Duration(milliseconds: 3500);

  // Listens to the window of [sourcePath] that starts at
  // [windowStart] (a position inside the file, in SOURCE
  // time — the clip's trim start) and runs for
  // [windowLength], in [language], and answers the segments
  // heard, their times measured from the WINDOW's start.
  // [onProgress] reports the fraction of the window heard
  // so far (per finished chunk). Throws a
  // CaptionRecognitionException — named, in plain English —
  // when the listening cannot happen or hears no words at
  // all. After cancel() is called, the pending ask throws
  // the 'cancelled' exception and nothing is stored by the
  // caller.
  Future<List<RecognizedSegment>> recognize({
    required String sourcePath,
    required Duration windowStart,
    required Duration windowLength,
    required CaptionLanguage language,
    void Function(double progress)? onProgress,
  });

  // Stops the listening in flight (the sheet's Cancel). The
  // pending recognize() throws 'cancelled'; calling this
  // with nothing in flight is harmless.
  void cancel();
}

// Picks the right listener for the platform. There is only
// the platform-channel listener: it answers with the named
// 'noService' failure on any platform whose channel has no
// handler (a desktop build, a phone with no recogniser),
// which the sheet shows like any other named failure.
CaptionRecognizer createDefaultCaptionRecognizer({FfmpegRunner? runner}) {
  return PlatformCaptionRecognizer(runner: runner);
}

// The plan for listening to a window: consecutive chunks of
// at most CaptionRecognizer.chunkLength, as (offset, length)
// pairs covering the window exactly. An empty (or negative)
// window plans no chunks — the caller refuses it before
// listening.
List<(Duration, Duration)> captionChunkPlan(Duration windowLength) {
  // The chunks, in order.
  final chunks = <(Duration, Duration)>[];
  // The offset the next chunk starts at.
  var offset = Duration.zero;
  while (offset < windowLength) {
    // This chunk's length: a full chunk, or the window's
    // remaining tail when that is shorter.
    final remaining = windowLength - offset;
    final length = remaining < CaptionRecognizer.chunkLength
        ? remaining
        : CaptionRecognizer.chunkLength;
    chunks.add((offset, length));
    offset += length;
  }
  return chunks;
}

// The argument list for extracting one chunk of a clip's
// window as a WAV: read only the window (input seeking, the
// builder's own habit), drop the picture, keep ONE channel
// at the recogniser's sample rate, and write real WAV —
// the file the platform side hands to the recogniser (it
// passes the WAV's PCM payload on; see MainActivity.kt).
List<String> captionAudioArgs(
  String sourcePath, {
  required Duration start,
  required Duration duration,
  required String outputPath,
}) {
  return [
    // Read only the asked stretch of the file.
    '-ss', FfmpegCommandBuilder.seconds(start),
    '-t', FfmpegCommandBuilder.seconds(duration),
    '-i', sourcePath,
    // No picture is needed to hear speech.
    '-vn',
    // One channel at the recogniser's rate, as WAV.
    '-ac', '1',
    '-ar', '${CaptionRecognizer.sampleRate}',
    '-f', 'wav',
    outputPath,
  ];
}

// Reads ONE chunk's answer from the platform channel into a
// segment (see MainActivity.kt for the Kotlin side of the
// contract). The channel answers a map —
//   {text, startMs, endMs, words: [{word, startMs, endMs}]}
// — or null when the chunk held no recognised speech. The
// reading is lenient about shape (a hand-mangled answer must
// not crash the flow) but strict about meaning: a blank
// text reads as no segment, word entries missing their word
// or either time are skipped, and every time is pinned
// inside the chunk. A present-but-empty word list reads as
// NO word timings (null), so the proportional split applies
// — the same answer as the recogniser returning no parts.
RecognizedSegment? parseCaptionChunkResult(
  Object? raw, {
  required Duration chunkLength,
}) {
  // Not a map: no segment.
  if (raw is! Map) return null;
  // The heard words (blank — no segment: this chunk held
  // music, silence, or speech the recogniser could not use).
  final text = (raw['text'] as String?)?.trim() ?? '';
  if (text.isEmpty) return null;
  // One channel time (milliseconds) as a Duration, pinned
  // inside the chunk: a recogniser reporting a hair past
  // the end must not stretch the window.
  Duration at(Object? millis) {
    // The raw value, 0 when absent or wrongly shaped.
    final value = (millis as num?)?.toDouble() ?? 0;
    // Pinned into the chunk's own span.
    final pinned = value.clamp(0, chunkLength.inMilliseconds);
    return Duration(milliseconds: pinned.round());
  }

  // The segment's window from the answer.
  final start = at(raw['startMs']);
  var end = at(raw['endMs']);
  // An end at or before the start is no window at all: the
  // segment then runs to the chunk's end (the recogniser
  // heard speech through it — the honest reading).
  if (end <= start) end = chunkLength;
  // The word timings, when the answer carries a list.
  List<RecognizedWord>? words;
  final rawWords = raw['words'];
  if (rawWords is List) {
    // The well-formed entries, in order.
    final parsed = <RecognizedWord>[];
    for (final entry in rawWords) {
      // An entry must be a map holding a word and both
      // times; anything else is skipped, not guessed at.
      if (entry is! Map) continue;
      final word = (entry['word'] as String?)?.trim() ?? '';
      if (word.isEmpty) continue;
      if (entry['startMs'] is! num || entry['endMs'] is! num) continue;
      // The word's window, pinned like the segment's, and
      // never backwards.
      final wordStart = at(entry['startMs']);
      var wordEnd = at(entry['endMs']);
      if (wordEnd < wordStart) wordEnd = wordStart;
      parsed.add(
        RecognizedWord(word: word, start: wordStart, end: wordEnd),
      );
    }
    // An empty haul reads as no timings at all (see above).
    if (parsed.isNotEmpty) words = parsed;
  }
  return RecognizedSegment(
    text: text,
    start: start,
    end: end,
    words: words,
  );
}

// A segment's words WITH timings: the recogniser's own when
// it returned them, otherwise the segment's duration split
// across its words in proportion to their length in letters
// — longer words take longer to say, so a word's share of
// the segment is its share of the segment's letters. The
// split is exact: the shares are cumulative from the
// segment's start, and the last word ends exactly at the
// segment's end, so the words tile the segment with no gaps
// and no overlaps.
List<RecognizedWord> timedWordsForSegment(RecognizedSegment segment) {
  // The recogniser's own timings win when they exist.
  final heard = segment.words;
  if (heard != null && heard.isNotEmpty) return heard;
  // The segment's words, split on whitespace.
  final texts = segment.text
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();
  // No words (a blank segment): no timings.
  if (texts.isEmpty) return const [];
  // The segment's length in microseconds — the whole pie.
  final totalMicros = (segment.end - segment.start).inMicroseconds;
  // The total letter count — each word's share is measured
  // against it. (A text made only of zero-length words
  // cannot occur: blank words were filtered above.)
  final totalLetters =
      texts.fold<int>(0, (sum, word) => sum + word.length);
  // The words, laid end to end from the segment's start.
  final words = <RecognizedWord>[];
  // Where the next word starts, in microseconds from the
  // segment's start (a running total of the shares handed
  // out — kept in microseconds so the rounding happens
  // once per word, at its end).
  var usedMicros = 0.0;
  for (var i = 0; i < texts.length; i++) {
    // This word's end: the running share after adding its
    // own — except the last word, which ends exactly at
    // the segment's end whatever the rounding left over.
    final endMicros = i == texts.length - 1
        ? totalMicros.toDouble()
        : usedMicros + totalMicros * texts[i].length / totalLetters;
    words.add(
      RecognizedWord(
        word: texts[i],
        start: segment.start +
            Duration(microseconds: usedMicros.round()),
        end: segment.start + Duration(microseconds: endMicros.round()),
      ),
    );
    // The next word starts where this one ended.
    usedMicros = endMicros;
  }
  return words;
}

// THE GROUPING — pure Dart: from the heard segments to the
// caption cues the project stores. Each segment's timed
// words (timedWordsForSegment) are grouped into cues of at
// most CaptionRecognizer.maxWordsPerCue words spanning at
// most CaptionRecognizer.maxCueSpan: a word that would break
// either rule opens a new cue, and a segment's end always
// closes its cue — a cue never spans the pause between two
// segments. Cue times are PROJECT-TIMELINE seconds: the
// segments speak window time, so [timelineStart] — where
// the clip's window sits on the timeline — is added to
// every word as the cues are built, and each stored word
// timing (CaptionWord) carries its timeline window too.
List<CaptionLine> groupCaptionCues(
  List<RecognizedSegment> segments, {
  required Duration timelineStart,
}) {
  // The cues, in the order the words were heard.
  final cues = <CaptionLine>[];
  // Builds one cue from a run of timed words (never empty —
  // the caller only closes a cue that holds a word).
  void closeCue(List<RecognizedWord> run) {
    // The cue's window: its first word's start to its last
    // word's end, in timeline seconds.
    final startSeconds =
        (timelineStart + run.first.start).inMicroseconds / 1e6;
    final endSeconds =
        (timelineStart + run.last.end).inMicroseconds / 1e6;
    cues.add(
      CaptionLine(
        startSeconds: startSeconds,
        endSeconds: endSeconds,
        // The cue's text: its words in order, single-spaced.
        text: [for (final word in run) word.word].join(' '),
        // The words with their timeline timings, so the
        // Clipper look can light each one as it is spoken.
        words: [
          for (final word in run)
            CaptionWord(
              text: word.word,
              startSeconds:
                  (timelineStart + word.start).inMicroseconds / 1e6,
              endSeconds:
                  (timelineStart + word.end).inMicroseconds / 1e6,
            ),
        ],
      ).clamped(),
    );
  }

  // Segment by segment: a segment's words group among
  // themselves, and its end closes the open cue.
  for (final segment in segments) {
    // This segment's words with their timings.
    final words = timedWordsForSegment(segment);
    // The open cue's words (empty between cues).
    var run = <RecognizedWord>[];
    for (final word in words) {
      // Whether this word must open a new cue: the open cue
      // is full, or adding the word would stretch it past
      // the span cap. (A single word longer than the cap
      // still forms its own cue — a word cannot be split.)
      final breaksCap = run.isNotEmpty &&
          (run.length >= CaptionRecognizer.maxWordsPerCue ||
              word.end - run.first.start >
                  CaptionRecognizer.maxCueSpan);
      if (breaksCap) {
        closeCue(run);
        run = <RecognizedWord>[];
      }
      run.add(word);
    }
    // The segment's end closes its cue.
    if (run.isNotEmpty) closeCue(run);
  }
  return cues;
}

// Where [clip]'s used window starts on the project's
// timeline: the played lengths (Clip.effectiveDuration —
// the model's own word, freeze holds included) of every
// clip before it that takes part in the export, summed.
// Null when the clip is not on the timeline or is itself
// ignored — an ignored clip has no timeline position, and
// the sheet refuses it before asking.
Duration? clipTimelineStart(Project project, Clip clip) {
  // The running total of the timeline before the clip.
  var start = Duration.zero;
  for (final other in project.clips) {
    if (other.id == clip.id) {
      // Found: an ignored clip has no position at all.
      return other.ignored ? null : start;
    }
    // Ignored clips contribute no time (totalDuration's
    // own rule), so they add nothing to the start either.
    if (!other.ignored) start += other.effectiveDuration;
  }
  // Not on this timeline at all.
  return null;
}

// The plain-English words for one of the channel's named
// failures (see PlatformCaptionRecognizer._askChannel). The
// channel's CODES are the contract — the Kotlin side raises
// them, and a couple carry the phone's own detail — while
// the words the user reads are owned here, where the chosen
// language's NAME is known (the channel only ever sees its
// tag). A code this function does not know passes the
// platform's own message through: an unexpected failure
// still shows its real reason (LESSONS.md rule 3).
String captionChannelErrorMessage(
  String code,
  CaptionLanguage language,
  String? platformMessage,
) {
  return switch (code) {
    // No recognition service answers on this device at all.
    'noService' =>
      'This phone has no speech recognition service for captions.',
    // A service exists, but nothing that listens ON the
    // device — and this feature never uploads audio, so
    // there is no honest way to listen here.
    'noOnDevice' =>
      'This phone cannot listen on the device itself. Auto '
          'captions only ever listen on the phone — nothing '
          'is uploaded — so they cannot run here.',
    // The language is supported but its on-device pack is
    // not on the phone, and this app never downloads one.
    'languageNotDownloaded' =>
      '${language.label} is not downloaded on this phone. '
          'PlayCut never downloads language packs — you can '
          'add ${language.label} in Android\u2019s speech '
          'settings, then try again.',
    // The phone's listener does not know the language.
    'languageNotSupported' =>
      'This phone\u2019s speech listener does not support '
          '${language.label}.',
    // The recogniser's permission was refused (the channel
    // asks for it before answering this — see MainActivity).
    'noPermission' =>
      'Microphone permission is needed for on-device '
          'captions. Allow it, then tap Start again.',
    // A listening is already running on the channel.
    'busy' => 'The speech listener is busy — wait a moment '
        'and try again.',
    // The user stopped the listening (the sheet's Cancel).
    'cancelled' =>
      'Listening was cancelled — your captions were not changed.',
    // Anything else: the platform's own words, or the
    // generic line when it sent none.
    _ => platformMessage ??
        'The phone\u2019s speech listener could not listen.',
  };
}

// The production listener: extracts the window's audio in
// chunks through the engine seams and hands each chunk to
// Android's on-device recogniser through the
// "editor/captions" platform channel (MainActivity.kt).
class PlatformCaptionRecognizer implements CaptionRecognizer {
  // The engine the chunk extractions run through (the
  // screen's own runner in the app; a fake in tests).
  final FfmpegRunner runner;

  // The platform channel to the recogniser. The name must
  // match MainActivity.kt exactly.
  final MethodChannel channel;

  // Where the extracted chunks live: the app's private
  // files directory, asked from the platform (the
  // "editor/storage" channel, LutStore's route). Injectable
  // so tests can point the extraction at a real temp folder
  // without mocking a second channel.
  final Future<String?> Function() filesDirPath;

  // Set by cancel() while a recognize() is in flight; the
  // flight checks it between chunks and after every channel
  // answer, and throws 'cancelled' the moment it stands.
  bool _cancelled = false;

  PlatformCaptionRecognizer({
    FfmpegRunner? runner,
    this.channel = const MethodChannel('editor/captions'),
    Future<String?> Function()? filesDirPath,
  })  : runner = runner ?? createDefaultRunner(),
        filesDirPath = filesDirPath ?? _platformFilesDirPath;

  // The app's private files directory, asked from the
  // platform side — LutStore's route, including its answer
  // for a platform that cannot reply: null, and the caller
  // falls back to the system temp directory.
  static Future<String?> _platformFilesDirPath() async {
    try {
      return await const MethodChannel('editor/storage')
          .invokeMethod<String>('filesDirPath');
    } catch (_) {
      // No answer is not fatal: the extraction falls back.
      return null;
    }
  }

  @override
  void cancel() {
    // Raise the flag the flight watches…
    _cancelled = true;
    // …and tell the platform side to stop its recogniser.
    // Fire and forget: a channel that cannot answer (no
    // handler, a desktop build) must not turn a cancel into
    // a crash — the flag alone still ends the flight.
    try {
      channel.invokeMethod<void>('cancel').catchError((_) => null);
    } catch (_) {
      // A synchronous channel failure: the flag still stands.
    }
  }

  // The 'cancelled' failure, built in one place.
  CaptionRecognitionException get _cancelledError =>
      const CaptionRecognitionException(
        'cancelled',
        'Listening was cancelled — your captions were not changed.',
      );

  @override
  Future<List<RecognizedSegment>> recognize({
    required String sourcePath,
    required Duration windowStart,
    required Duration windowLength,
    required CaptionLanguage language,
    void Function(double progress)? onProgress,
  }) async {
    // A fresh flight: any earlier cancel is spent.
    _cancelled = false;
    // An empty window has nothing to hear — refuse it in
    // plain words rather than planning no chunks and
    // reporting "no words" for a clip never listened to.
    if (windowLength <= Duration.zero) {
      throw const CaptionRecognitionException(
        'emptyWindow',
        'The selected clip has no used part to listen to.',
      );
    }
    // The chunk plan for this window.
    final chunks = captionChunkPlan(windowLength);
    // Where the chunks live: the files directory when the
    // platform names it, the system temp directory
    // otherwise (LutStore's fallback habit), in a captions
    // folder of its own.
    final base = await filesDirPath() ?? Directory.systemTemp.path;
    final dir = Directory('$base/captions');
    await dir.create(recursive: true);
    // The segments heard, in window time, chunk by chunk.
    final segments = <RecognizedSegment>[];
    for (var i = 0; i < chunks.length; i++) {
      // A cancel asked between chunks ends the flight here.
      if (_cancelled) throw _cancelledError;
      // This chunk's plan: its offset within the window and
      // its length.
      final (offset, length) = chunks[i];
      // The chunk's WAV file.
      final wav = File('${dir.path}/auto_caption_chunk_$i.wav');
      try {
        // Extract this chunk's audio through the engine.
        final result = await runner.run(
          captionAudioArgs(
            sourcePath,
            start: windowStart + offset,
            duration: length,
            outputPath: wav.path,
          ),
          outputPath: wav.path,
          totalDuration: length,
        );
        // A failed extraction is named with ffmpeg's own
        // words (LESSONS.md rule 3).
        if (!result.success) {
          throw CaptionRecognitionException(
            'audioFailed',
            'Could not listen to the clip: ${result.errorMessage}',
          );
        }
        // Ask the recogniser about this chunk. The channel's
        // named errors pass through as this exception's own
        // (see _askChannel); a channel with no handler at all
        // (a desktop build) is the 'noService' failure.
        final raw = await _askChannel(wav.path, language, length);
        // A cancel that landed during the ask ends the
        // flight before its answer is used.
        if (_cancelled) throw _cancelledError;
        // The chunk's segment, when it heard speech: kept in
        // window time (shifted by the chunk's offset).
        final segment = parseCaptionChunkResult(raw, chunkLength: length);
        if (segment != null) segments.add(segment.shifted(offset));
      } finally {
        // The chunk's audio is spent either way — never
        // leave extracted audio behind in the files folder.
        if (await wav.exists()) await wav.delete();
      }
      // Progress: the share of the window now heard.
      onProgress?.call((i + 1) / chunks.length);
    }
    // Nothing heard anywhere: a named failure, never a
    // silent empty result — the sheet must be able to say
    // the listening happened and found no words.
    if (segments.isEmpty) {
      throw const CaptionRecognitionException(
        'noWords',
        'No words could be heard in this clip. Auto captions '
        'work best on clear speech.',
      );
    }
    return segments;
  }

  // One chunk's ask to the platform channel, with the
  // channel's failures translated into
  // CaptionRecognitionException: a PlatformException's CODE
  // passes through (the Kotlin side raises the named
  // failures — noService, noOnDevice, languageNotDownloaded,
  // languageNotSupported, noPermission, busy, cancelled —
  // and captionChannelErrorMessage owns their words), and a
  // channel with no handler at all becomes 'noService'.
  Future<Object?> _askChannel(
    String wavPath,
    CaptionLanguage language,
    Duration chunkLength,
  ) async {
    try {
      return await channel.invokeMethod<Object?>('recognize', {
        // The chunk's WAV file.
        'path': wavPath,
        // The language to listen for, by its BCP-47 tag.
        'language': language.tag,
        // The chunk's length: the platform side ends the
        // last word's window with it when the recogniser
        // reports word starts only.
        'durationMs': chunkLength.inMilliseconds,
      });
    } on PlatformException catch (e) {
      // A cancel the platform side answered first wins over
      // whatever code it carried.
      if (_cancelled) throw _cancelledError;
      // The code is the contract; the words are owned here
      // (see captionChannelErrorMessage).
      throw CaptionRecognitionException(
        e.code,
        captionChannelErrorMessage(e.code, language, e.message),
      );
    } on MissingPluginException {
      // No handler on this platform (a desktop build, or a
      // phone build without the channel): there is no
      // speech service to listen with.
      throw const CaptionRecognitionException(
        'noService',
        'This device has no speech recognition service for '
        'captions.',
      );
    }
  }
}
