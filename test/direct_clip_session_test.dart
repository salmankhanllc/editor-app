// direct_clip_session_test.dart — WAVE 82: Make Clips'
// memory on disk — the session values' JSON round
// trips, the app-files store, and the recovery line
// the sheet reads out of an interrupted visit's step
// log.
//
// The law these prove: a finished clip is written down
// the moment it lands (its values survive a JSON round
// trip whole), the store keeps one session and one log
// in the direct_clips folder, and the recovery line
// says EXACTLY where the last batch stopped — the
// right clip, the right step, and a second sentence
// that is true about what stands.

import 'dart:io';

import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/direct_clip_session.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:flutter_test/flutter_test.dart';

// One spoken moment, with timed words.
ClipMoment momentAt(int startSec, {bool failedFace = false}) {
  return ClipMoment(
    start: Duration(seconds: startSec),
    end: Duration(seconds: startSec + 30),
    peakAt: Duration(seconds: startSec + 10),
    peakDb: -10,
    louderDb: 20,
    score: 80,
    segments: [
      RecognizedSegment(
        text: 'the big moment',
        start: Duration(seconds: startSec + 2),
        end: Duration(seconds: startSec + 12),
        words: [
          RecognizedWord(
            word: 'the',
            start: Duration(seconds: startSec + 2),
            end: Duration(seconds: startSec + 4),
          ),
          RecognizedWord(
            word: 'big',
            start: Duration(seconds: startSec + 5),
            end: Duration(seconds: startSec + 7),
          ),
        ],
      ),
    ],
    title: 'the big moment',
  );
}

// One finished clip over a made-up path.
MadeClip clipAt(String path, {bool faceCheckFailed = false}) {
  return MadeClip(
    filePath: path,
    title: 'the big moment',
    duration: const Duration(seconds: 30),
    width: 1080,
    height: 1920,
    hasAudio: true,
    faceLayout: false,
    faceCheckFailed: faceCheckFailed,
  );
}

// A whole session over two moments, one clip made.
DirectClipSession sampleSession() {
  return DirectClipSession(
    sourcePath: '/video.mp4',
    sourceDurationMs: 3600000,
    sourceWidth: 1920,
    sourceHeight: 1080,
    languageTag: 'en',
    analysis: DirectClipAnalysis(
      moments: [momentAt(100), momentAt(1000)],
      speechFound: true,
      speechNote: null,
    ),
    count: 3,
    tickedStartsMs: {100000, 1000000},
    titles: const {100000: 'my edited title'},
    made: [
      DirectClipMadeEntry(
        momentStartMs: 100000,
        clip: clipAt('/files/direct_clips/clip_1.mp4',
            faceCheckFailed: true),
        used: true,
      ),
    ],
  );
}

void main() {
  group('JSON round trips', () {
    test('a moment keeps its words, timings and title', () {
      final moment = momentAt(100);
      final back = ClipMoment.fromJson(moment.toJson());
      expect(back, moment);
      expect(back.words.map((w) => w.word), ['the', 'big']);
    });

    test('a made clip keeps the face-reader flag', () {
      final clip = clipAt('/x.mp4', faceCheckFailed: true);
      final back = MadeClip.fromJson(clip.toJson());
      expect(back.filePath, '/x.mp4');
      expect(back.faceCheckFailed, isTrue);
      expect(back.duration, const Duration(seconds: 30));
    });

    test('a whole session round-trips', () {
      final session = sampleSession();
      final back = DirectClipSession.fromJson(session.toJson());
      expect(back.sourcePath, '/video.mp4');
      expect(back.languageTag, 'en');
      expect(back.count, 3);
      expect(back.tickedStartsMs, {100000, 1000000});
      expect(back.titles, {100000: 'my edited title'});
      expect(back.analysis.moments, session.analysis.moments);
      expect(back.made, hasLength(1));
      expect(back.made.single.momentStartMs, 100000);
      expect(back.made.single.used, isTrue);
      expect(back.made.single.clip.faceCheckFailed, isTrue);
    });
  });

  group('the app-files store', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('dc_session_test');
    });
    tearDown(() async {
      await dir.delete(recursive: true);
    });

    test('save → load, and the log beside it', () async {
      final store = AppDirectClipSessionStore(
        filesDirPath: () async => dir.path,
      );
      // Nothing stands yet.
      expect(await store.load(), isNull);
      expect(await store.readLog(), isEmpty);
      await store.save(sampleSession());
      final back = await store.load();
      expect(back, isNotNull);
      expect(back!.sourcePath, '/video.mp4');
      expect(back.made.single.clip.filePath,
          '/files/direct_clips/clip_1.mp4');
      // The files stand where the header promises.
      expect(
        File('${dir.path}/direct_clips/session.json').existsSync(),
        isTrue,
      );
      await store.startLog();
      await store.appendLog('batch started: 3');
      await store.appendLog('clip 1 of 3: saved');
      expect(
        await store.readLog(),
        ['batch started: 3', 'clip 1 of 3: saved'],
      );
      // A fresh log retires the old one.
      await store.startLog();
      expect(await store.readLog(), isEmpty);
    });

    test('a corrupt session file reads as no session', () async {
      final folder = Directory('${dir.path}/direct_clips');
      await folder.create(recursive: true);
      await File('${folder.path}/session.json')
          .writeAsString('this is not json');
      final store = AppDirectClipSessionStore(
        filesDirPath: () async => dir.path,
      );
      expect(await store.load(), isNull);
    });
  });

  group('directClipRecoveryLine', () {
    test('no batch, a finished batch and a stopped batch say nothing',
        () {
      expect(
        directClipRecoveryLine(const [],
            finishedCount: 0, remainingCount: 0),
        isNull,
      );
      expect(
        directClipRecoveryLine(
          const ['batch started: 2', 'clip 1 of 2: saved', 'batch finished'],
          finishedCount: 2,
          remainingCount: 0,
        ),
        isNull,
      );
      expect(
        directClipRecoveryLine(
          const ['batch started: 2', 'batch stopped'],
          finishedCount: 1,
          remainingCount: 1,
        ),
        isNull,
      );
    });

    test('a death on the first face check, nothing finished', () {
      expect(
        directClipRecoveryLine(
          const [
            'analysis started',
            'analysis done',
            'batch started: 3',
            'clip 1 of 3: working',
            'clip 1 of 3: face',
          ],
          finishedCount: 0,
          remainingCount: 3,
        ),
        'Last time, making clips stopped while looking '
        'for a face in clip 1 of 3. No clips had been '
        'finished — the moments are still ticked below, '
        'so tap Make to try again.',
      );
    });

    test('a death mid-draw on clip 2, one clip saved', () {
      expect(
        directClipRecoveryLine(
          const [
            'batch started: 3',
            'clip 1 of 3: working',
            'clip 1 of 3: face',
            'clip 1 of 3: saved',
            'clip 2 of 3: working',
            'clip 2 of 3: draw',
          ],
          finishedCount: 1,
          remainingCount: 2,
        ),
        'Last time, making clips stopped while drawing '
        'the title and captions for clip 2 of 3. The '
        'finished clip is saved below — the rest are '
        'still ticked, so tap Make to carry on.',
      );
    });

    test('every clip saved but the end line never written', () {
      expect(
        directClipRecoveryLine(
          const [
            'batch started: 2',
            'clip 1 of 2: saved',
            'clip 2 of 2: saved',
          ],
          finishedCount: 2,
          remainingCount: 0,
        ),
        'Last time, making clips stopped while finishing '
        'clip 2 of 2. The 2 finished clips are saved '
        'below — every clip was made.',
      );
    });

    test('only the LAST batch in the log can dangle', () {
      expect(
        directClipRecoveryLine(
          const [
            'batch started: 2',
            'clip 1 of 2: saved',
            'clip 2 of 2: saved',
            'batch finished',
            'batch started: 3',
            'clip 1 of 3: layout',
          ],
          finishedCount: 0,
          remainingCount: 3,
        ),
        'Last time, making clips stopped while stacking '
        'the face layout for clip 1 of 3. No clips had '
        'been finished — the moments are still ticked '
        'below, so tap Make to try again.',
      );
    });
  });
}
