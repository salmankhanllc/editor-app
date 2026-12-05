// clipper_download_test.dart — the REAL Clipper download's
// ranged byte path (the Dec 2026 hotfix), exercised end to
// end against a FAKE HTTP seam: the production
// YoutubeClipperSource is built with a MockClient-backed
// factory, a fake extraction refetch and a shrunken stall
// watchdog, so no test touches the network and every
// behaviour the phone froze on is reproduced exactly —
// a pair assembling byte-exact parts and merging, a 403
// on the second chunk healed by a fresh manifest URL, a
// stream that stops emitting and must fail BY NAME (never
// hang), and Cancel landing promptly mid-pour, mid-stall
// and mid-merge.

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:editor/clipper/clipper_source.dart';
import 'package:editor/clipper/youtube_clipper_source.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// The chunk span the downloader asks for (its own ~10 MB
// size): the 403 test's file is built larger than this, so
// the download really has a second chunk to be refused on.
const int _chunkBytes = 10379935;

// Deterministic content for a fake stream: byte i is a
// fixed function of i and the seed, so a test can prove a
// landed file is the served file, byte for byte.
List<int> _pattern(int length, int seed) =>
    List<int>.generate(length, (i) => (i * 31 + seed * 101) % 256);

// A simple whole-list checksum: a byte-exactness proof for
// the big file that stays cheap to compare.
int _checksum(List<int> bytes) {
  var sum = 0;
  for (var i = 0; i < bytes.length; i++) {
    sum = (sum + bytes[i] * (i % 977 + 1)) & 0x7fffffffffffffff;
  }
  return sum;
}

// One request the fake host saw: where it went, the range
// it asked for, and the user-agent it carried.
class _SeenRequest {
  final String url;
  final String? range;
  final String? userAgent;
  const _SeenRequest(this.url, this.range, this.userAgent);
}

// A fake stream host behind the http seam: serves byte
// ranges of planted files as 206 answers in small pieces,
// refuses the asks a planted rule refuses, and — in stall
// mode — answers with one piece (at the file's head only)
// and then never emits again: the phone's freeze, on tap.
class _FakeHost {
  // URL → the bytes that URL serves.
  final Map<String, List<int>> files = {};

  // When set, an ask is refused with HTTP 403 exactly when
  // this rule says so (URL, first byte asked for).
  bool Function(String url, int from)? refuseWhen;

  // When set, an ask FAILS at the network level (the send
  // itself throws, as a dead connection does) exactly when
  // this rule says so — no answer, no bytes, ever.
  bool Function(String url)? throwWhen;

  // Stall mode: an answer emits its first piece when the
  // ask starts at the file's head, nothing when it starts
  // later, and never ends either way.
  bool stallMode = false;

  // The pause between served pieces (keeps a pour in
  // flight long enough to cancel it mid-pour).
  Duration pieceDelay = Duration.zero;

  // Served pieces are this big.
  int pieceBytes = 64 * 1024;

  // Every request seen, in order.
  final List<_SeenRequest> requests = [];

  // The client factory the source is built with.
  http.Client createClient() => MockClient.streaming(_handle);

  // Reads one header off a request, case-insensitively
  // (the seam's map keeps the sender's casing).
  static String? _header(http.BaseRequest request, String name) {
    for (final entry in request.headers.entries) {
      if (entry.key.toLowerCase() == name) return entry.value;
    }
    return null;
  }

  Future<http.StreamedResponse> _handle(
    http.BaseRequest request,
    http.ByteStream body,
  ) async {
    final url = request.url.toString();
    // The asked range ('bytes=from-to' or 'bytes=from-').
    final range = _header(request, 'range');
    var from = 0;
    int? to;
    if (range != null && range.startsWith('bytes=')) {
      final parts = range.substring('bytes='.length).split('-');
      from = int.tryParse(parts[0]) ?? 0;
      if (parts.length > 1 && parts[1].isNotEmpty) {
        to = int.tryParse(parts[1]);
      }
    }
    requests.add(_SeenRequest(url, range, _header(request, 'user-agent')));
    // A planted network failure throws out of the send
    // itself, the way a dead connection does.
    if (throwWhen != null && throwWhen!(url)) {
      throw http.ClientException('no route to host', request.url);
    }
    // A planted refusal answers at once, with no body.
    if (refuseWhen != null && refuseWhen!(url, from)) {
      return http.StreamedResponse(
        const Stream<List<int>>.empty(),
        403,
        contentLength: 0,
      );
    }
    final data = files[url];
    if (data == null) {
      return http.StreamedResponse(
        const Stream<List<int>>.empty(),
        404,
        contentLength: 0,
      );
    }
    // The served slice: the asked span, clamped to the
    // bytes that exist (a real host's manners).
    final end = (to == null || to >= data.length) ? data.length - 1 : to;
    final slice = data.sublist(from, end + 1);
    if (stallMode) {
      // One piece at the file's head, nothing later, and
      // the stream never ends: the freeze.
      final controller = StreamController<List<int>>();
      if (from == 0 && slice.isNotEmpty) {
        final firstEnd = min(slice.length, pieceBytes);
        controller.add(slice.sublist(0, firstEnd));
      }
      return http.StreamedResponse(
        controller.stream,
        206,
        contentLength: slice.length,
      );
    }
    return http.StreamedResponse(
      _pieces(slice),
      206,
      contentLength: slice.length,
    );
  }

  // A served slice as a stream of pieces, with the planted
  // pause between them.
  Stream<List<int>> _pieces(List<int> slice) async* {
    var offset = 0;
    while (offset < slice.length) {
      final end = min(slice.length, offset + pieceBytes);
      yield slice.sublist(offset, end);
      offset = end;
      if (pieceDelay > Duration.zero && offset < slice.length) {
        await Future<void>.delayed(pieceDelay);
      }
    }
  }
}

// An ffmpeg runner that plays the merge honestly: it reads
// the two part files the args name, writes their join to
// the output the args name, and remembers what it was
// asked — so a test can prove the parts were whole when
// the merge ran and the merge really was invoked.
class _JoiningRunner implements FfmpegRunner {
  // The argument lists this runner was asked to run.
  final List<List<String>> calls = [];

  // The part files' bytes at merge time, by input order.
  final List<List<int>> partBytesAtMerge = [];

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    calls.add(arguments);
    // The inputs ride after their -i flags, in order.
    final inputs = [
      for (var i = 0; i + 1 < arguments.length; i++)
        if (arguments[i] == '-i') arguments[i + 1],
    ];
    final joined = <int>[];
    for (final input in inputs) {
      final bytes = await File(input).readAsBytes();
      partBytesAtMerge.add(bytes);
      joined.addAll(bytes);
    }
    await File(outputPath).writeAsBytes(joined);
    return ExportResult(success: true, outputPath: outputPath);
  }
}

// An ffmpeg runner whose merge waits at a gate the test
// holds: the merge is IN FLIGHT until the test opens the
// gate, then it writes its output and reports success —
// so a cancel can land mid-merge, the phone's other hang.
class _GateRunner implements FfmpegRunner {
  // Opened by the test to let the merge finish.
  final Completer<void> gate = Completer<void>();

  // Merges started so far.
  int calls = 0;

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    calls++;
    await gate.future;
    // ffmpeg lands its output before the cancel is read.
    await File(outputPath).writeAsBytes(const [9, 9, 9]);
    return ExportResult(success: true, outputPath: outputPath);
  }
}

// A fabricated muxed (single-file) stream handle pointing
// at [url] — the shape fetchInfo builds from an extraction
// payload since fix #2: the itag + URL pair (see
// ClipperStreamHandle). The stream's size rides on the
// candidate, never on the handle.
ClipperStreamHandle _muxedHandle(String url, {int tag = 18}) {
  return ClipperStreamHandle(itag: tag, url: Uri.parse(url));
}

// A fabricated picture-only stream handle (a pair's head).
ClipperStreamHandle _videoHandle(String url, {int tag = 137}) {
  return ClipperStreamHandle(itag: tag, url: Uri.parse(url));
}

// A fabricated sound-only stream handle (a pair's tail).
ClipperStreamHandle _audioHandle(String url, {int tag = 140}) {
  return ClipperStreamHandle(itag: tag, url: Uri.parse(url));
}

// The single-file video facts: one muxed option whose
// handle points at [url].
ClipperVideoInfo _singleInfo(String url, int size) {
  return ClipperVideoInfo(
    videoId: 'dQw4w9WgXcQ',
    title: 'Download test video',
    author: 'Download Test Channel',
    duration: const Duration(minutes: 3),
    thumbnailUrl: '',
    options: [
      ClipperQualityOption(
        width: 640,
        height: 360,
        container: 'mp4',
        sizeBytes: size,
        videoPart: ClipperStreamCandidate(
          kind: ClipperStreamKind.muxed,
          width: 640,
          height: 360,
          sizeBytes: size,
          container: 'mp4',
          videoCodec: 'avc1.64001F',
          audioCodec: 'mp4a.40.2',
          handle: _muxedHandle(url),
        ),
      ),
    ],
  );
}

// The pair video facts: a picture part at [videoUrl] and a
// sound part at [audioUrl], joined into an MP4.
ClipperVideoInfo _pairInfo(
  String videoUrl,
  int videoSize,
  String audioUrl,
  int audioSize,
) {
  return ClipperVideoInfo(
    videoId: 'dQw4w9WgXcQ',
    title: 'Download test video',
    author: 'Download Test Channel',
    duration: const Duration(minutes: 3),
    thumbnailUrl: '',
    options: [
      ClipperQualityOption(
        width: 1920,
        height: 1080,
        container: 'mp4',
        sizeBytes: videoSize + audioSize,
        videoPart: ClipperStreamCandidate(
          kind: ClipperStreamKind.videoOnly,
          width: 1920,
          height: 1080,
          sizeBytes: videoSize,
          container: 'mp4',
          videoCodec: 'avc1.640028',
          handle: _videoHandle(videoUrl),
        ),
        audioPart: ClipperStreamCandidate(
          kind: ClipperStreamKind.audioOnly,
          width: 0,
          height: 0,
          sizeBytes: audioSize,
          container: 'mp4',
          audioCodec: 'mp4a.40.2',
          isDefaultAudio: true,
          handle: _audioHandle(audioUrl),
        ),
      ),
    ],
  );
}

void main() {
  group('the ranged download path', () {
    late Directory filesDir;
    late _FakeHost host;

    setUp(() async {
      filesDir = await Directory.systemTemp.createTemp('clipper_dl_');
      host = _FakeHost();
    });

    tearDown(() async {
      if (await filesDir.exists()) {
        await filesDir.delete(recursive: true);
      }
    });

    // Builds the production source over the fake seam.
    // The watchdog stands at 5 s unless a test shrinks it:
    // the fake answers promptly, so it must never fire in
    // a healthy download.
    YoutubeClipperSource sourceFor({
      FfmpegRunner? runner,
      ClipperUrlRefetch? urlRefetch,
      Duration stallTimeout = const Duration(seconds: 5),
    }) {
      return YoutubeClipperSource(
        filesDirPath: () async => filesDir.path,
        runner: runner ?? _JoiningRunner(),
        httpClientFactory: host.createClient,
        urlRefetch: urlRefetch ?? (videoId, tag) async => null,
        stallTimeout: stallTimeout,
        retryBackoff: Duration.zero,
      );
    }

    // The files a download left in its folder.
    Future<List<FileSystemEntity>> leftovers() async {
      final folder = Directory('${filesDir.path}/clipper');
      return await folder.exists()
          ? await folder.list().toList()
          : const <FileSystemEntity>[];
    }

    test(
      'a pair assembles byte-exact parts, invokes the merge, '
      'and its progress climbs monotonically to the full '
      'fraction before the merging stage',
      () async {
        const videoUrl = 'https://streams.test/video137';
        const audioUrl = 'https://streams.test/audio140';
        final videoBytes = _pattern(300000, 1);
        final audioBytes = _pattern(120000, 2);
        host.files[videoUrl] = videoBytes;
        host.files[audioUrl] = audioBytes;
        final runner = _JoiningRunner();
        final source = sourceFor(runner: runner);
        final info = _pairInfo(videoUrl, videoBytes.length, audioUrl,
            audioBytes.length);

        final download = source.startDownload(info, info.options.single);
        // One event log for both watches, so the fraction
        // and the stage can be ordered against each other.
        final events = <String>[];
        final fractions = <double?>[];
        final progressSub = download.progress.listen((fraction) {
          fractions.add(fraction);
          events.add('f:$fraction');
        });
        final stageSub = download.stage.listen((stage) {
          events.add('s:${stage.name}');
        });

        final file = await download.result
            .timeout(const Duration(seconds: 20));
        await progressSub.cancel();
        await stageSub.cancel();

        // The merge ran exactly once, and the parts it read
        // were the served files, byte for byte.
        expect(runner.calls, hasLength(1));
        expect(runner.partBytesAtMerge[0], videoBytes);
        expect(runner.partBytesAtMerge[1], audioBytes);
        // The finished file is the parts joined, and it is
        // the ONLY file the download left behind.
        expect(await file.readAsBytes(), [...videoBytes, ...audioBytes]);
        expect(await leftovers(), hasLength(1));
        // The parts were asked for with the downloader's
        // own ranged asks, carrying the package client's
        // headers.
        expect(host.requests.first.url, videoUrl);
        expect(host.requests.first.range, 'bytes=0-299999');
        expect(
          host.requests.first.userAgent,
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
          'AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/96.0.4664.18 Safari/537.36',
        );
        // Progress: known throughout, monotonic, and the
        // full fraction stands BEFORE the merging stage.
        expect(fractions.every((f) => f != null), isTrue);
        for (var i = 1; i < fractions.length; i++) {
          expect(fractions[i]!, greaterThanOrEqualTo(fractions[i - 1]!),
              reason: 'the fraction went backwards at $i');
        }
        expect(fractions.last, 1.0);
        final fullAt = events.indexOf('f:1.0');
        final mergingAt = events.indexOf('s:merging');
        expect(fullAt, greaterThanOrEqualTo(0));
        expect(mergingAt, greaterThan(fullAt),
            reason: 'the bar must be full before the merge begins');
        expect(events.first, 's:downloading');
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test(
      'a 403 on the second chunk refetches the manifest, '
      'swaps the URL, and completes byte-exact',
      () async {
        const oldUrl = 'https://streams.test/spent137';
        const newUrl = 'https://streams.test/fresh137';
        // Bigger than one chunk, so a second chunk exists.
        final content = _pattern(_chunkBytes + 1620065, 3);
        host.files[oldUrl] = content;
        host.files[newUrl] = content;
        // The spent URL serves its first chunk and refuses
        // every later ask — the android manifest's disease.
        host.refuseWhen = (url, from) => url == oldUrl && from > 0;
        var refetches = 0;
        final source = sourceFor(
          urlRefetch: (videoId, tag) async {
            refetches++;
            expect(videoId, 'dQw4w9WgXcQ');
            expect(tag, 18);
            return Uri.parse(newUrl);
          },
        );
        final info = _singleInfo(oldUrl, content.length);

        final download = source.startDownload(info, info.options.single);
        final file = await download.result
            .timeout(const Duration(seconds: 30));

        // Byte-exact: length and whole-content checksum.
        final landed = await file.readAsBytes();
        expect(landed.length, content.length);
        expect(_checksum(landed), _checksum(content));
        // The story the requests tell: chunk 1 off the old
        // URL, chunk 2 refused there (its attempts), ONE
        // refetch, then chunk 2 resumed at the same byte
        // off the fresh URL.
        expect(host.requests.first.range, 'bytes=0-${_chunkBytes - 1}');
        final secondChunkAsks = host.requests
            .where((r) =>
                r.url == oldUrl &&
                r.range ==
                    'bytes=$_chunkBytes-${content.length - 1}')
            .length;
        expect(secondChunkAsks, 3,
            reason: 'the refused chunk position gets its '
                'three attempts before the refetch');
        expect(refetches, 1);
        expect(
          host.requests.last.url,
          newUrl,
        );
        expect(
          host.requests.last.range,
          'bytes=$_chunkBytes-${content.length - 1}',
          reason: 'the fresh URL resumes at the refused byte, '
              'never at zero',
        );
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      'a stream that stops emitting fails BY NAME through '
      'the watchdog — never a hang',
      () async {
        const url = 'https://streams.test/stalling18';
        host.files[url] = _pattern(300000, 4);
        host.stallMode = true;
        var refetches = 0;
        final source = sourceFor(
          stallTimeout: const Duration(milliseconds: 150),
          urlRefetch: (videoId, tag) async {
            // The fresh manifest offers the same stalling
            // stream: the watchdog must burn through every
            // retry and refetch and still land the named
            // failure, in bounded time.
            refetches++;
            return Uri.parse(url);
          },
        );
        final info = _singleInfo(url, 300000);

        final download = source.startDownload(info, info.options.single);
        Object? outcome;
        try {
          await download.result.timeout(const Duration(seconds: 30));
          outcome = 'completed with a file';
        } on ClipperException catch (error) {
          outcome = error;
        }
        expect(outcome, isA<ClipperException>());
        final failure = outcome as ClipperException;
        expect(failure.kind, ClipperErrorKind.network);
        expect(failure.message, contains('stalled'));
        // The refetches really were spent (the path was
        // walked to its end, not shortcut).
        expect(refetches, 6);
        // Nothing is left behind.
        expect(await leftovers(), isEmpty);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      'cancel mid-pour completes as cancelled promptly and '
      'deletes the partial',
      () async {
        const url = 'https://streams.test/slow18';
        host.files[url] = _pattern(300000, 5);
        // Small pieces with a pause: the pour stays in
        // flight for a while, so the cancel lands mid-pour.
        host.pieceBytes = 16 * 1024;
        host.pieceDelay = const Duration(milliseconds: 30);
        final source = sourceFor();
        final info = _singleInfo(url, 300000);

        final download = source.startDownload(info, info.options.single);
        final fractions = <double?>[];
        final progressSub = download.progress.listen(fractions.add);
        // Wait until bytes are really flowing.
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (fractions.isEmpty && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(fractions, isNotEmpty,
            reason: 'the pour never started flowing');
        // Cancel: the ask returns at once, and the outcome
        // lands promptly as the cancelled failure.
        await download.cancel().timeout(const Duration(seconds: 2));
        Object? outcome;
        try {
          await download.result.timeout(const Duration(seconds: 2));
          outcome = 'completed with a file';
        } on ClipperException catch (error) {
          outcome = error;
        }
        expect(outcome, isA<ClipperException>());
        expect((outcome as ClipperException).kind,
            ClipperErrorKind.cancelled);
        await progressSub.cancel();
        // A second cancel is a no-op, never an error.
        await download.cancel();
        // The partial is gone.
        expect(await leftovers(), isEmpty);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test(
      'cancel during a STALLED pour unwinds within the '
      'bound — sal’s exact reported case',
      () async {
        const url = 'https://streams.test/frozen18';
        host.files[url] = _pattern(300000, 6);
        host.stallMode = true;
        // The watchdog stands far off (the app's own 20 s
        // would also do): only the cancel can end this
        // pour, and it must end it NOW, not when the
        // network wakes.
        final source = sourceFor(
          stallTimeout: const Duration(seconds: 30),
        );
        final info = _singleInfo(url, 300000);

        final download = source.startDownload(info, info.options.single);
        final fractions = <double?>[];
        final progressSub = download.progress.listen(fractions.add);
        // The first piece lands, then the freeze: the pour
        // is parked on a stream that will never emit again.
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (fractions.isEmpty && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(fractions, isNotEmpty,
            reason: 'the pour never landed its first piece');
        expect(fractions.last, greaterThan(0));
        // A beat, so the pour is certainly parked in the
        // stall (not merely between pieces).
        await Future<void>.delayed(const Duration(milliseconds: 200));

        final watch = Stopwatch()..start();
        await download.cancel().timeout(const Duration(seconds: 2));
        Object? outcome;
        try {
          await download.result.timeout(const Duration(seconds: 2));
          outcome = 'completed with a file';
        } on ClipperException catch (error) {
          outcome = error;
        }
        watch.stop();
        expect(outcome, isA<ClipperException>());
        expect((outcome as ClipperException).kind,
            ClipperErrorKind.cancelled);
        expect(watch.elapsed, lessThan(const Duration(seconds: 2)),
            reason: 'the cancelled outcome must land well '
                'inside two seconds, stall or no stall');
        await progressSub.cancel();
        // The partial is gone.
        expect(await leftovers(), isEmpty);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test(
      'a download YouTube refuses to the very end fails as '
      'a REFUSAL — it never blames the user’s connection '
      '(the v2.3.1 wording bug)',
      () async {
        const url = 'https://streams.test/always-refused18';
        host.files[url] = _pattern(300000, 9);
        // Every ask to every URL is refused, and every
        // fresh extraction answers the same spent URL:
        // YouTube simply will not give this download its
        // bytes, however often it is asked.
        host.refuseWhen = (anyUrl, from) => true;
        var refetches = 0;
        final source = sourceFor(
          urlRefetch: (videoId, tag) async {
            refetches++;
            return Uri.parse(url);
          },
        );
        final info = _singleInfo(url, 300000);

        final download = source.startDownload(info, info.options.single);
        Object? outcome;
        try {
          await download.result.timeout(const Duration(seconds: 30));
          outcome = 'completed with a file';
        } on ClipperException catch (error) {
          outcome = error;
        }
        expect(outcome, isA<ClipperException>());
        final failure = outcome as ClipperException;
        expect(failure.kind, ClipperErrorKind.network);
        // The refusal is named as YouTube's…
        expect(failure.message, contains('YouTube kept refusing'));
        expect(failure.message, contains('not from your connection'));
        // …and the connection is never blamed: the words
        // that sent sal checking a healthy Wi-Fi are gone.
        expect(failure.message, isNot(contains('internet connection')));
        // The whole road really was walked: every refetch
        // spent before the download admitted defeat.
        expect(refetches, 6);
        // Nothing is left behind.
        expect(await leftovers(), isEmpty);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      'a connection that never answers at all keeps the '
      'connectivity wording — the one place it belongs',
      () async {
        const url = 'https://streams.test/dead18';
        host.files[url] = _pattern(300000, 10);
        // The send itself throws for every ask: YouTube is
        // never reached and not one byte ever flows.
        host.throwWhen = (anyUrl) => true;
        final source = sourceFor();
        final info = _singleInfo(url, 300000);

        final download = source.startDownload(info, info.options.single);
        Object? outcome;
        try {
          await download.result.timeout(const Duration(seconds: 30));
          outcome = 'completed with a file';
        } on ClipperException catch (error) {
          outcome = error;
        }
        expect(outcome, isA<ClipperException>());
        final failure = outcome as ClipperException;
        expect(failure.kind, ClipperErrorKind.network);
        expect(failure.message, contains('Could not reach YouTube'));
        expect(
          failure.message,
          contains('Check your internet connection'),
        );
        // Nothing is left behind.
        expect(await leftovers(), isEmpty);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      'cancel during the merge refuses the merged file: '
      'the outcome is cancelled and every file is deleted',
      () async {
        const videoUrl = 'https://streams.test/mvideo137';
        const audioUrl = 'https://streams.test/maudio140';
        host.files[videoUrl] = _pattern(300000, 7);
        host.files[audioUrl] = _pattern(120000, 8);
        final runner = _GateRunner();
        final source = sourceFor(runner: runner);
        final info = _pairInfo(videoUrl, 300000, audioUrl, 120000);

        final download = source.startDownload(info, info.options.single);
        // Wait until the merge is really in flight.
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (runner.calls == 0 && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(runner.calls, 1,
            reason: 'the merge never started');
        // Cancel mid-merge, then let the merge finish: its
        // output must be refused and deleted, the cancel
        // the outcome.
        await download.cancel();
        runner.gate.complete();
        Object? outcome;
        try {
          await download.result.timeout(const Duration(seconds: 5));
          outcome = 'completed with a file';
        } on ClipperException catch (error) {
          outcome = error;
        }
        expect(outcome, isA<ClipperException>());
        expect((outcome as ClipperException).kind,
            ClipperErrorKind.cancelled);
        // Parts AND the refused merged file are all gone.
        expect(await leftovers(), isEmpty);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );
  });
}
