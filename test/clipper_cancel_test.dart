// clipper_cancel_test.dart — the REAL Clipper download's
// Cancel, exercised end to end against a local server
// (no internet): the download runs through the production
// YoutubeClipperSource and its own ranged downloader
// (the hotfix's byte path), pointed at a 127.0.0.1 server
// by a fabricated stream handle.
//
// The failure this guards (found on a phone, Dec 2026):
// Cancel did nothing, and the download itself froze. The
// package byte path poured from URLs that refuse every
// ranged ask after the first chunk, and its recovery hung
// silently; Cancel awaited the stalled stream's cancel
// before unwinding, so the result never landed and the
// card sat on "Downloading…" forever. The server below
// reproduces the freeze exactly: the first chunk's answer
// delivers one slice of its span, then the bytes simply
// stop — the response never ends, no error ever arrives —
// and the downloader is parked waiting for bytes when
// Cancel is pressed. Cancel must unwind it at once.

import 'dart:async';
import 'dart:io';

import 'package:editor/clipper/clipper_source.dart';
import 'package:editor/clipper/youtube_clipper_source.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:flutter_test/flutter_test.dart';
// MediaType names the fabricated stream's codec below; the
// package rides in with http / youtube_explode_dart.
// ignore: depend_on_referenced_packages
import 'package:http_parser/http_parser.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

// A runner that is never reached: the options exercised
// here are single-file, which never merges. (The source
// requires one at construction.)
class _NeverRunner implements FfmpegRunner {
  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) =>
      throw StateError('a single-file download never merges');
}

// The whole file the fake video "is": 8 MB.
const int _totalBytes = 8 * 1024 * 1024;

// How much of the first chunk the stalled answer delivers
// before the bytes stop: 1 MB.
const int _firstSliceBytes = 1024 * 1024;

// A slow server standing in for YouTube's stream host,
// speaking the ranged protocol the downloader speaks
// (a Range header in, a 206 answer out). In stalled mode
// its first answer promises its whole span, delivers one
// slice, and then never sends another byte and never ends
// (the phone's freeze). In good mode it answers every
// range fully and promptly.
class _StreamServer {
  HttpServer? _server;

  // Bytes the server has pushed out, across all requests.
  int bytesSent = 0;

  // Requests seen, in order.
  int requests = 0;

  // True while answers stall (see the class note).
  bool stalled = true;

  int get port => _server!.port;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_serve);
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _serve(HttpRequest request) async {
    requests++;
    // The range the downloader asked for, in its header
    // ('bytes=from-to', or 'bytes=from-' when open-ended).
    final range = request.headers.value('range');
    var from = 0;
    var to = _totalBytes - 1;
    if (range != null && range.startsWith('bytes=')) {
      final parts = range.substring('bytes='.length).split('-');
      from = int.tryParse(parts[0]) ?? 0;
      if (parts.length > 1 && parts[1].isNotEmpty) {
        to = int.tryParse(parts[1]) ?? to;
      }
    }
    // A real host never sends past the file's end, however
    // wide a range the downloader asks for: clamp the
    // answer to the bytes that exist.
    if (to > _totalBytes - 1) to = _totalBytes - 1;
    final response = request.response;
    try {
      // The ranged answer: the span's length is promised
      // up front, in the headers.
      response.statusCode = HttpStatus.partialContent;
      response.headers.contentLength = to - from + 1;
      response.headers.set(
        'content-range',
        'bytes $from-$to/$_totalBytes',
      );
      if (stalled) {
        // One slice of the span, then the freeze: no more
        // bytes, no end, no error — the answer simply
        // stops, and this handler never returns.
        await _drip(response, _firstSliceBytes,
            chunkDelay: const Duration(milliseconds: 5));
        await Completer<void>().future;
        return;
      }
      await _drip(response, to - from + 1,
          chunkDelay: const Duration(milliseconds: 2));
      await response.close();
    } catch (_) {
      // The client went away mid-answer (a cancel that
      // worked): the server has nothing more to say.
    }
  }

  // Pushes [count] bytes out in 16 KB chunks, counting
  // them, with a small pause between chunks.
  Future<void> _drip(
    HttpResponse response,
    int count, {
    required Duration chunkDelay,
  }) async {
    final chunk = List<int>.filled(16 * 1024, 7);
    var left = count;
    while (left > 0) {
      final n = left < chunk.length ? left : chunk.length;
      response.add(chunk.sublist(0, n));
      bytesSent += n;
      left -= n;
      await response.flush();
      if (left > 0) await Future<void>.delayed(chunkDelay);
    }
  }
}

// The video facts the confirm card would hold, with the
// one quality option pointing at the local server through
// a fabricated package stream handle (the shape fetchInfo
// builds from a real manifest).
ClipperVideoInfo _fakeInfo(int port) {
  final handle = MuxedStreamInfo(
    VideoId('dQw4w9WgXcQ'),
    18,
    Uri.parse('http://127.0.0.1:$port/video'),
    StreamContainer.mp4,
    FileSize(_totalBytes),
    Bitrate(1000000),
    'mp4a.40.2',
    'avc1.64001F',
    '360p',
    VideoQuality.medium360,
    const VideoResolution(640, 360),
    const Framerate(30),
    MediaType('video', 'mp4'),
  );
  const candidate = ClipperStreamCandidate(
    kind: ClipperStreamKind.muxed,
    width: 640,
    height: 360,
    sizeBytes: _totalBytes,
    container: 'mp4',
    videoCodec: 'avc1.64001F',
    audioCodec: 'mp4a.40.2',
  );
  return ClipperVideoInfo(
    videoId: 'dQw4w9WgXcQ',
    title: 'Cancel test video',
    author: 'Cancel Test Channel',
    duration: const Duration(minutes: 3),
    thumbnailUrl: '',
    options: [
      ClipperQualityOption(
        width: 640,
        height: 360,
        container: 'mp4',
        sizeBytes: _totalBytes,
        // The candidate, carrying the live handle.
        videoPart: ClipperStreamCandidate(
          kind: candidate.kind,
          width: candidate.width,
          height: candidate.height,
          sizeBytes: candidate.sizeBytes,
          container: candidate.container,
          videoCodec: candidate.videoCodec,
          audioCodec: candidate.audioCodec,
          handle: handle,
        ),
      ),
    ],
  );
}

void main() {
  group('a real download’s cancel', () {
    late _StreamServer server;
    late Directory filesDir;
    late YoutubeClipperSource source;

    setUp(() async {
      server = _StreamServer();
      await server.start();
      filesDir = await Directory.systemTemp.createTemp('clipper_cancel_');
      source = YoutubeClipperSource(
        filesDirPath: () async => filesDir.path,
        runner: _NeverRunner(),
        // The stall watchdog stands far off: this test is
        // about Cancel, not the watchdog — the pour must
        // still be parked in its stall when Cancel lands.
        stallTimeout: const Duration(seconds: 30),
        retryBackoff: Duration.zero,
      );
    });

    tearDown(() async {
      await server.stop();
      if (await filesDir.exists()) {
        await filesDir.delete(recursive: true);
      }
    });

    test(
      'stops a stalled download at once, deletes the partial, '
      'and a later download completes normally',
      () async {
        final info = _fakeInfo(server.port);
        final option = info.options.single;

        // ---- Act 1: cancel while the transfer is stalled
        // mid-chunk, its bytes stopped and its answer
        // never ending (the phone's freeze).
        final download = source.startDownload(info, option);
        // The fractions the card would show.
        final fractions = <double?>[];
        final progressSub = download.progress.listen(fractions.add);
        // The card also watches the stage (the download's
        // ending must not depend on who listens — the
        // stage watch here mirrors the real screen).
        final stages = <ClipperDownloadStage>[];
        final stageSub = download.stage.listen(stages.add);
        // Wait until the download is really flowing and
        // the server has pushed its whole stalled slice:
        // the downloader is then parked in the freeze,
        // waiting for bytes that will never come.
        final flowed = await _waitFor(
          () => fractions.isNotEmpty && server.bytesSent >= _firstSliceBytes,
          timeout: const Duration(seconds: 10),
        );
        expect(flowed, isTrue,
            reason: 'the download never reached its stalled '
                'mid-chunk freeze');
        expect(fractions.last, isNotNull);
        expect(fractions.last, greaterThan(0));

        // The stage watch saw the download stand in its
        // first stage.
        expect(stages, contains(ClipperDownloadStage.downloading));

        // Press Cancel: the ask itself must return at once.
        await download.cancel().timeout(const Duration(seconds: 2));

        // The outcome must land promptly as the cancelled
        // failure — never a hang (the old code's result
        // only landed once the network chose to move).
        Object? outcome;
        try {
          await download.result.timeout(const Duration(seconds: 4));
          outcome = 'completed with a file';
        } on ClipperException catch (error) {
          outcome = error;
        }
        expect(outcome, isA<ClipperException>());
        expect((outcome as ClipperException).kind,
            ClipperErrorKind.cancelled);
        await progressSub.cancel();
        await stageSub.cancel();

        // The partial file is gone: the download folder
        // holds nothing this download made.
        final folder = Directory('${filesDir.path}/clipper');
        final leftovers = await folder.exists()
            ? await folder.list().toList()
            : const <FileSystemEntity>[];
        expect(leftovers, isEmpty,
            reason: 'a cancelled download must delete its '
                'partial file');

        // The transfer itself is dead, not merely ignored:
        // the downloader asks the server for nothing more.
        final requestsAtCancel = server.requests;
        await Future<void>.delayed(
            const Duration(milliseconds: 1500));
        expect(server.requests, requestsAtCancel,
            reason: 'the download kept asking after the cancel');

        // ---- Act 2: the same source downloads the same
        // video cleanly — no poisoned state from Act 1.
        server.stalled = false;
        final second = source.startDownload(info, option);
        final file = await second.result
            .timeout(const Duration(seconds: 20));
        expect(await file.exists(), isTrue);
        expect(await file.length(), _totalBytes);
        // The landed bytes are the server's own pattern,
        // whole: the ranged pour assembled the file exactly.
        final bytes = await file.readAsBytes();
        expect(bytes.every((byte) => byte == 7), isTrue,
            reason: 'the downloaded file is not the served file');
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );
  });
}

// Polls [condition] until it holds or [timeout] passes;
// answers whether it held.
Future<bool> _waitFor(
  bool Function() condition, {
  required Duration timeout,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (condition()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  return condition();
}
