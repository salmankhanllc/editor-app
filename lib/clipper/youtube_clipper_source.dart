// youtube_clipper_source.dart — the real ClipperSource:
// YouTube through the youtube_explode_dart package (wave
// 63). No account, no sign-in, no API key: the package reads
// YouTube's public pages the way a browser would, which is
// also why age-restricted videos honestly cannot be fetched
// here (they need a signed-in viewer) — the error mapping
// below says exactly that instead of failing vaguely.
//
// Wave 66: a fetch now maps the WHOLE manifest (single-file
// streams, picture-only streams, sound-only streams) into
// candidate facts and lets clipper_source.dart's pure
// pairing build the quality options. A pair option's
// download fetches its picture part and its sound part one
// after the other, then joins them with the app's ffmpeg
// through the FfmpegRunner seam — stream copy (-c copy),
// NO re-encode, so the picked quality lands untouched. The
// runner is the platform's own (ffmpeg-kit on Android, a
// system ffmpeg process on desktop), injected in tests.
//
// Hotfix (Dec 2026, after v2.3.0): the package's own byte
// path is GONE from downloads. Its manifest came from the
// android client, whose googlevideo URLs are single-use
// per range — the first ~10 MB chunk landed at full speed,
// every later ranged ask to the same URL was refused
// (HTTP 403), and the package's internal recovery hung
// silently on the refusal: a real phone sat at 1% of a
// 1.3 GB file for five minutes, and Cancel — which awaited
// the stalled stream's cancel before unwinding — never
// landed either. Downloads now pour through this file's
// own ranged downloader (_RangedDownloader): sequential
// ~10 MB Range chunks carrying the package client's own
// headers, per-chunk retries resuming at the byte already
// in, a fresh-manifest URL swap when YouTube refuses a
// chunk (403), a stall watchdog so no wait can hang
// silently, and an abort that unwinds at once. Manifests
// are asked from several of YouTube's clients at once
// (clipperManifestClients): the safari/iOS answers carry
// the range-friendly URLs desktop tools use, and the
// android answer remains as the fallback that always
// replies.
//
// Downloads land in the app's private files folder, in a
// clipper subfolder — the photo-to-video rule: a downloaded
// stream becomes a project's SOURCE file, so it must live
// somewhere permanent, never in a temp or cache folder the
// system may clear (FileProvider rule). The folder comes
// from the platform through the "editor/storage" channel,
// the LutStore/photo-video pattern; tests inject their own
// folder answer instead.

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../engine/ffmpeg_runner.dart';
import 'clipper_source.dart';

// Picks the platform's Clipper source, mirroring the other
// createDefault* factories.
ClipperSource createDefaultClipperSource() => YoutubeClipperSource();

// The ffmpeg argument list that joins a pair's parts into
// the finished file (wave 66): both inputs read, the
// picture from the first and the sound from the second
// mapped across, every stream COPIED — no re-encode, so
// the merge is fast and the quality is the download's own.
// An MP4 finish also asks for faststart (the index moved
// to the front, so players start at once); that is an
// MP4-muxer request, so a WebM finish does not carry it
// (the WebM muxer would refuse the unknown option).
List<String> clipperMergeArgs({
  required String videoPath,
  required String audioPath,
  required String outputPath,
  required bool mp4,
}) =>
    [
      // Overwrite the output without asking.
      '-y',
      // The picture part is input 0, the sound part input 1.
      '-i', videoPath,
      '-i', audioPath,
      // Take the picture from input 0 and the sound from
      // input 1 — exactly one of each, nothing else rides.
      '-map', '0:v:0',
      '-map', '1:a:0',
      // Copy every stream: no re-encode (see the note).
      '-c', 'copy',
      // MP4 only: the index at the front (see the note).
      if (mp4) ...['-movflags', '+faststart'],
      // The finished file.
      outputPath,
    ];

// The YouTube clients a manifest is asked from, in order
// (hotfix — see the file note): the package unions the
// streams across clients, deduping by tag with the FIRST
// client winning, so the safari and iOS answers — whose
// URLs accept repeated ranged downloads — name the URLs a
// download starts from, and the android answer stands
// behind them as the fallback that always replies.
final List<YoutubeApiClient> clipperManifestClients = [
  YoutubeApiClient.safari,
  YoutubeApiClient.ios,
  YoutubeApiClient.androidSdkless,
];

// Answers a fresh download URL for one stream of one
// video: given the video's id and the stream's tag, the
// fresh manifest's URL for that same stream, or null when
// the fresh manifest no longer offers it. The ranged
// downloader's 403 recovery rides on this (see
// _RangedDownloader); the production answer asks YouTube
// again through the package, tests inject their own.
typedef ClipperUrlRefetch = Future<Uri?> Function(String videoId, int tag);

// The headers every ranged ask carries, copied exactly
// from the package's own YoutubeHttpClient.defaultHeaders:
// googlevideo refuses a bare Range ask, and these are the
// headers its own client sends with every request.
const Map<String, String> _googleVideoHeaders = {
  'user-agent':
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/96.0.4664.18 Safari/537.36',
  'cookie': 'CONSENT=YES+cb',
  'accept':
      'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.9',
  'accept-language': 'en-US,en;q=0.5',
};

// Turns an error the package (or the network beneath it)
// threw into the door's named failures (clipper_source.dart
// lists the kinds). The mapping reads the package's own
// exception types first, then the words of its unplayable
// reasons (that is where "age-restricted" and "still live"
// are told apart), then the network's own error types.
ClipperException clipperExceptionFor(Object error) {
  // One of ours already: pass it through untouched.
  if (error is ClipperException) return error;
  // Private, deleted, or never existed.
  if (error is VideoUnavailableException) {
    return const ClipperException(
      ClipperErrorKind.unavailable,
      'This video is unavailable — it may be private or deleted.',
    );
  }
  // Unplayable for a reason the message names.
  if (error is VideoUnplayableException) {
    // The reason's words, folded for matching.
    final words = error.message.toLowerCase();
    // An ongoing live stream: no finished file exists yet.
    if (words.contains('live stream') || words.contains('livestream')) {
      return const ClipperException(
        ClipperErrorKind.liveStream,
        'This is a live stream that has not finished yet. '
        'Try again once it has ended and the replay is up.',
      );
    }
    // Age-restricted (YouTube's reason speaks of signing in
    // to confirm an age): this app cannot sign in, and says
    // so plainly.
    if (words.contains('age') || words.contains('sign in')) {
      return const ClipperException(
        ClipperErrorKind.ageRestricted,
        'This video is age-restricted. This app cannot sign '
        'in to YouTube, so age-restricted videos cannot be '
        'fetched.',
      );
    }
    // Any other restriction: unavailable, in plain words.
    return const ClipperException(
      ClipperErrorKind.unavailable,
      'This video cannot be played outside YouTube, so it '
      'cannot be fetched.',
    );
  }
  // The network's own failures: no connection, a socket
  // that never opened, an answer that never arrived.
  if (error is SocketException ||
      error is HttpException ||
      error is http.ClientException ||
      error is TimeoutException) {
    return const ClipperException(
      ClipperErrorKind.network,
      'Could not reach YouTube. Check your internet '
      'connection and try again.',
    );
  }
  // Anything else the package said: keep its real first
  // line in the message (LESSONS rule 3 — the real error,
  // never a generic "failed").
  return ClipperException(
    ClipperErrorKind.unavailable,
    'This video could not be fetched: $error',
  );
}

// The production Clipper source (see the file note).
class YoutubeClipperSource implements ClipperSource {
  // The platform channel that answers the app's folders.
  // The name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The files-folder answer, injected by tests (null = ask
  // the platform).
  final Future<String?> Function()? _filesDirOverride;

  // The ffmpeg executor a pair's merge runs through: the
  // platform's own runner, injected by tests.
  final FfmpegRunner _runner;

  // Creates the HTTP client a download's byte path sends
  // through: a real client in the app; tests inject a
  // fake-backed factory so no test touches the network.
  final http.Client Function() _httpClientFactory;

  // The injected fresh-URL answer for the 403 recovery
  // (null = ask YouTube again through the package — see
  // _freshStreamUrl).
  final ClipperUrlRefetch? _urlRefetchOverride;

  // The stall watchdog's patience for downloads: how long
  // a wait with no bytes may run before the attempt is
  // aborted as stalled (20 s in the app; tests shrink it
  // so a stall is quick to meet).
  final Duration _stallWatchdog;

  // The retry pause's unit for downloads: the pause before
  // attempt n is this times n (tests set it to zero, so a
  // retry never makes a test wait).
  final Duration _retryPauseUnit;

  YoutubeClipperSource({
    Future<String?> Function()? filesDirPath,
    FfmpegRunner? runner,
    http.Client Function()? httpClientFactory,
    ClipperUrlRefetch? urlRefetch,
    Duration stallTimeout = const Duration(seconds: 20),
    Duration retryBackoff = const Duration(milliseconds: 250),
  })  : _filesDirOverride = filesDirPath,
        _runner = runner ?? createDefaultRunner(),
        _httpClientFactory = httpClientFactory ?? http.Client.new,
        _urlRefetchOverride = urlRefetch,
        _stallWatchdog = stallTimeout,
        _retryPauseUnit = retryBackoff;

  // The app's private files folder, asked from the
  // platform. A platform that cannot answer answers null —
  // the download then refuses plainly: a project source
  // written into a guessed folder (Dart's systemTemp is the
  // app's code cache on Android, which the system may
  // clear) would silently break the project later.
  Future<String?> _filesDir() async {
    // The injected answer wins (tests).
    if (_filesDirOverride != null) return _filesDirOverride();
    try {
      return await _channel.invokeMethod<String>('filesDirPath');
    } catch (_) {
      // No answer is an answer: the folder is unknown.
      return null;
    }
  }

  // The folder downloads are kept in: the files folder's
  // clipper subfolder, created when missing. Null when the
  // files folder itself is unknown.
  Future<Directory?> _downloadFolder() async {
    // The app's files folder (null = unknown, see _filesDir).
    final files = await _filesDir();
    if (files == null) return null;
    // The clipper subfolder inside it.
    final folder = Directory('$files/clipper');
    await folder.create(recursive: true);
    return folder;
  }

  // The fresh download URL for [videoId]'s stream [tag]
  // (the 403 recovery's refetch — see _RangedDownloader):
  // asks YouTube again with the manifest client list and
  // finds the same stream in the fresh manifest. The
  // injected answer wins (tests); production reads it
  // through the package. Null when the fresh manifest no
  // longer offers the stream; a fetch failure throws, and
  // the downloader names it — never a hang, never a guess.
  Future<Uri?> _freshStreamUrl(String videoId, int tag) async {
    // The injected answer wins (tests).
    final override = _urlRefetchOverride;
    if (override != null) return override(videoId, tag);
    // A fresh client for this lookup, closed on every way
    // out (the download's byte path makes its own).
    final yt = YoutubeExplode();
    try {
      // The fresh manifest, from the same client list the
      // fetch used (see clipperManifestClients).
      final manifest = await yt.videos.streamsClient.getManifest(
        videoId,
        ytClients: clipperManifestClients,
      );
      // The same stream in the fresh manifest, or none.
      for (final stream in manifest.streams) {
        if (stream.tag == tag) return stream.url;
      }
      return null;
    } finally {
      // The lookup is over either way.
      yt.close();
    }
  }

  @override
  Future<ClipperVideoInfo> fetchInfo(String videoId) async {
    // A fresh client for this lookup, closed on every way
    // out (the client is a thin HTTP wrapper; the download
    // makes its own).
    final yt = YoutubeExplode();
    try {
      // The video's facts: title, channel, length, picture.
      final video = await yt.videos.get(videoId);
      // The streams YouTube offers for it, asked from the
      // manifest client list (hotfix — see
      // clipperManifestClients: the first clients' URLs are
      // the range-friendly ones a download can pour). This
      // is the call that refuses the unplayable ones
      // (private, age-restricted, still live) — its
      // exceptions are mapped below.
      final manifest = await yt.videos.streamsClient.getManifest(
        videoId,
        ytClients: clipperManifestClients,
      );
      // The whole manifest as plain candidate facts (wave
      // 66): single-file streams, picture-only streams and
      // sound-only streams alike, each keeping the
      // package's stream object as its opaque handle. The
      // pure pairing (clipper_source.dart) turns these
      // into the card's quality options.
      final candidates = <ClipperStreamCandidate>[
        // Single-file streams: picture and sound together.
        for (final stream in manifest.muxed)
          ClipperStreamCandidate(
            kind: ClipperStreamKind.muxed,
            width: stream.videoResolution.width,
            height: stream.videoResolution.height,
            sizeBytes: stream.size.totalBytes,
            container: stream.container.name,
            videoCodec: stream.videoCodec,
            audioCodec: stream.audioCodec,
            bitrateBps: stream.bitrate.bitsPerSecond,
            // An unmarked track is the video's own sound.
            isDefaultAudio: stream.audioTrack?.audioIsDefault ?? true,
            handle: stream,
          ),
        // Picture-only streams: the tall frames live here.
        for (final stream in manifest.videoOnly)
          ClipperStreamCandidate(
            kind: ClipperStreamKind.videoOnly,
            width: stream.videoResolution.width,
            height: stream.videoResolution.height,
            sizeBytes: stream.size.totalBytes,
            container: stream.container.name,
            videoCodec: stream.videoCodec,
            bitrateBps: stream.bitrate.bitsPerSecond,
            handle: stream,
          ),
        // Sound-only streams: the pairs' other half.
        for (final stream in manifest.audioOnly)
          ClipperStreamCandidate(
            kind: ClipperStreamKind.audioOnly,
            width: 0,
            height: 0,
            sizeBytes: stream.size.totalBytes,
            container: stream.container.name,
            audioCodec: stream.audioCodec,
            bitrateBps: stream.bitrate.bitsPerSecond,
            // An unmarked track is the video's own sound.
            isDefaultAudio: stream.audioTrack?.audioIsDefault ?? true,
            handle: stream,
          ),
      ];
      // The quality options the card will offer.
      final options = buildClipperQualityOptions(candidates);
      if (options.isEmpty) {
        throw const ClipperException(
          ClipperErrorKind.noPlayableStream,
          'YouTube did not offer a playable file for this '
          'video, so there is nothing to download.',
        );
      }
      return ClipperVideoInfo(
        videoId: videoId,
        title: video.title,
        author: video.author,
        // A live or premiere listing may carry no length;
        // zero then means "not stated", and the card shows
        // no length rather than a wrong one.
        duration: video.duration ?? Duration.zero,
        thumbnailUrl: video.thumbnails.highResUrl,
        options: options,
      );
    } on ClipperException {
      // One of ours (the no-stream refusal): untouched.
      rethrow;
    } catch (error) {
      // The package's or the network's words, named.
      throw clipperExceptionFor(error);
    } finally {
      // The lookup is over either way.
      yt.close();
    }
  }

  @override
  ClipperDownload startDownload(
    ClipperVideoInfo info,
    ClipperQualityOption option,
  ) =>
      _ExplodeDownload(this, info, option);
}

// One running download from the real source (see
// ClipperDownload for the contract it keeps). A
// single-file option pours its one stream into the
// finished file directly, as the door always did. A pair
// pours its picture part and its sound part into part
// files, then merges them through the source's runner
// (stream copy — see clipperMergeArgs) into the finished
// file and removes the parts. Every part pours through the
// ranged downloader (hotfix — see _RangedDownloader), never
// through the package's own byte path.
class _ExplodeDownload implements ClipperDownload {
  // The source that owns the folder answer and the runner.
  final YoutubeClipperSource _source;

  // The fetched video being downloaded.
  final ClipperVideoInfo _info;

  // The quality option the user picked: the part (or pair)
  // this download fetches, and the finished file's shape.
  final ClipperQualityOption _option;

  // Progress events (a fraction, or null while the total is
  // unknown), closed when the download ends.
  final StreamController<double?> _progress = StreamController<double?>();

  // Stage events (downloading, then merging for a pair),
  // closed when the download ends.
  final StreamController<ClipperDownloadStage> _stage =
      StreamController<ClipperDownloadStage>();

  // The result the screen awaits: the finished file, or the
  // failure that ended the download.
  final Completer<File> _result = Completer<File>();

  // The running part's ranged downloader: cancel() and
  // _finish abort it, which unwinds the pour at once
  // whatever the network is doing (see _RangedDownloader).
  _RangedDownloader? _downloader;

  // The part file being written, and its sink.
  File? _partFile;
  IOSink? _sink;

  // A pair's part files, kept so every ending can remove
  // them (a half-joined download must leave nothing).
  File? _videoPartFile;
  File? _audioPartFile;

  // The finished file: the direct target of a single-file
  // download, the merge's output for a pair.
  File? _file;

  // True once cancel() has been asked for: late events of a
  // cancelled download are ignored, never written, and the
  // merge (which the runner seam cannot interrupt) is
  // refused its result — its output is deleted and the
  // cancel stands.
  bool _cancelled = false;

  // True once the result has been completed: every ending
  // goes through _finish, which keeps exactly one ending.
  bool _ended = false;

  _ExplodeDownload(this._source, this._info, this._option) {
    // Start at once: constructing the task IS starting the
    // download (the screen builds it when Download is tapped).
    unawaited(_run());
  }

  @override
  Stream<double?> get progress => _progress.stream;

  @override
  Stream<ClipperDownloadStage> get stage => _stage.stream;

  @override
  Future<File> get result => _result.future;

  // The cancelled outcome, in the door's words.
  static const ClipperException _cancelledError = ClipperException(
    ClipperErrorKind.cancelled,
    'Download cancelled.',
  );

  // The download itself: resolve the folder, then either
  // pour the single file, or pour both parts and merge
  // them. Every failure lands in the one ending (_finish).
  Future<void> _run() async {
    try {
      // The download stands in its first stage.
      if (!_stage.isClosed) _stage.add(ClipperDownloadStage.downloading);
      // The permanent home (see the file note).
      final folder = await _source._downloadFolder();
      // A cancel that landed while the folder was resolved
      // ends the download before any file exists.
      if (_cancelled) throw _cancelledError;
      if (folder == null) {
        throw const ClipperException(
          ClipperErrorKind.storage,
          'There is no room on this phone to keep the video.',
        );
      }
      // The name stamp shared by this download's files: the
      // video's id (so two downloads of one video are
      // recognisable) plus a timestamp (so they never
      // overwrite each other).
      final stamp = '${_info.videoId}'
          '_${DateTime.now().millisecondsSinceEpoch}';
      if (!_option.isPair) {
        // Single-file: pour the one stream straight into
        // the finished file, its fraction reported as-is.
        _file = File('${folder.path}/$stamp.${_option.fileExtension}');
        await _pour(_option.videoPart, _file!, (received, total) {
          _emitProgress(total > 0 ? received / total : null);
        });
        // A cancel that landed with the last bytes still
        // cancels: the file is a partial in spirit.
        if (_cancelled) throw _cancelledError;
      } else {
        // A pair: pour the picture part, then the sound
        // part, reporting ONE combined fraction (see
        // _combinedFraction), then merge.
        _videoPartFile =
            File('${folder.path}/$stamp.video.${_option.videoPart.fileExtension}');
        _audioPartFile = File(
            '${folder.path}/$stamp.audio.${_option.audioPart!.fileExtension}');
        // Bytes in so far, per part (the combined fraction
        // is measured from these).
        var videoReceived = 0;
        var audioReceived = 0;
        await _pour(_option.videoPart, _videoPartFile!, (received, total) {
          videoReceived = received;
          _emitProgress(_combinedFraction(
            videoReceived: videoReceived,
            audioReceived: audioReceived,
            inAudioPart: false,
          ));
        });
        if (_cancelled) throw _cancelledError;
        await _pour(_option.audioPart!, _audioPartFile!, (received, total) {
          audioReceived = received;
          _emitProgress(_combinedFraction(
            videoReceived: videoReceived,
            audioReceived: audioReceived,
            inAudioPart: true,
          ));
        });
        if (_cancelled) throw _cancelledError;
        // Both parts are in: the stage turns to merging.
        if (!_stage.isClosed) _stage.add(ClipperDownloadStage.merging);
        // The finished file the merge writes.
        _file = File('${folder.path}/$stamp.${_option.fileExtension}');
        // Join the parts: stream copy, no re-encode. The
        // runner's own progress (measured against the
        // video's length) drives the bar through the join.
        final merged = await _source._runner.run(
          clipperMergeArgs(
            videoPath: _videoPartFile!.path,
            audioPath: _audioPartFile!.path,
            outputPath: _file!.path,
            mp4: _option.fileExtension == 'mp4',
          ),
          outputPath: _file!.path,
          totalDuration: _info.duration,
          onProgress: _emitProgress,
        );
        // A cancel that landed during the merge refuses
        // the merged file: _finish removes it with the
        // parts, and the cancel is the outcome.
        if (_cancelled) throw _cancelledError;
        if (!merged.success) {
          // The merge failed: a NAMED failure carrying
          // ffmpeg's real reason (its tail, trimmed — the
          // runner's text can carry a whole stack trace).
          throw ClipperException(
            ClipperErrorKind.mergeFailed,
            'The picture and sound could not be joined into '
            'one file: ${_reasonTail(merged.errorMessage)}',
          );
        }
        // The parts have done their work: they go away,
        // only the joined file stays.
        await _deleteQuietly(_videoPartFile);
        await _deleteQuietly(_audioPartFile);
        _videoPartFile = null;
        _audioPartFile = null;
      }
      // The single ending, successful.
      await _finish();
    } catch (error) {
      // Every failure (and the cancel): the same single
      // ending, with the failure named. A cancel that raced
      // a failing transfer still reads as the cancel it
      // was — the user asked to stop, and stopped it is.
      await _finish(
        error: _cancelled
            ? _cancelledError
            : error is ClipperException
                ? error
                : clipperExceptionFor(error),
      );
    }
  }

  // The pair's combined progress fraction, from the bytes
  // in so far: weighted by the parts' sizes when BOTH are
  // known (the picture part of a tall quality is most of
  // the download, and the bar should say so); split evenly
  // (half for the picture, half for the sound) when they
  // are not. Null while the part being poured has no known
  // size under the even split — the bar then moves without
  // a number rather than guessing.
  double? _combinedFraction({
    required int videoReceived,
    required int audioReceived,
    required bool inAudioPart,
  }) {
    // The parts' stated sizes (0 = never stated).
    final videoTotal = _option.videoPart.sizeBytes;
    final audioTotal = _option.audioPart?.sizeBytes ?? 0;
    if (videoTotal > 0 && audioTotal > 0) {
      // Weighted by size: bytes in over bytes promised.
      return (videoReceived + audioReceived) / (videoTotal + audioTotal);
    }
    // The even split: the current part's own fraction
    // fills its half; an unstated size answers null.
    if (!inAudioPart) {
      return videoTotal > 0 ? (videoReceived / videoTotal) * 0.5 : null;
    }
    return audioTotal > 0 ? 0.5 + (audioReceived / audioTotal) * 0.5 : null;
  }

  // Pours one part into [file] through the ranged
  // downloader (the hotfix's byte path — see
  // _RangedDownloader), reporting (bytes in, stated total)
  // as the bytes land. A failure the downloader cannot heal
  // throws its named ClipperException; a cancel unwinds the
  // pour quietly (the caller then reads the cancelled flag).
  Future<void> _pour(
    ClipperStreamCandidate part,
    File file,
    void Function(int received, int total) report,
  ) async {
    // A cancel that landed before this pour began (while
    // the folder was resolved, or between a pair's parts)
    // ends it at once: cancel() ran before this pour's
    // downloader existed, so nothing else can unwind it —
    // the caller reads the flag and ends as cancelled.
    if (_cancelled) return;
    // The part's stream, back from its opaque handle.
    final handle = part.handle;
    if (handle is! StreamInfo) {
      throw const ClipperException(
        ClipperErrorKind.storage,
        'The download could not be started.',
      );
    }
    // The file's writer.
    _partFile = file;
    _sink = file.openWrite();
    // This pour's downloader (kept on the download, so
    // cancel() and _finish can abort it — see cancel).
    final downloader = _RangedDownloader(
      clientFactory: _source._httpClientFactory,
      refetchUrl: _source._freshStreamUrl,
      stallTimeout: _source._stallWatchdog,
      retryBackoff: _source._retryPauseUnit,
    );
    _downloader = downloader;
    try {
      await downloader.download(
        url: handle.url,
        total: part.sizeBytes,
        videoId: _info.videoId,
        tag: handle.tag,
        sink: _sink!,
        report: (received, total) {
          // A cancelled (or ended) download reports nothing
          // more: a piece in flight as the abort landed is
          // dropped, never shown.
          if (_cancelled || _ended) return;
          report(received, total);
        },
      );
    } finally {
      _downloader = null;
      // Detach the writer before closing it, so a late
      // piece (the abort may not have landed yet) finds
      // no sink and is dropped, never written.
      final sink = _sink;
      _sink = null;
      try {
        await sink?.flush();
        await sink?.close();
      } catch (_) {
        // A writer that cannot close has nothing more to
        // say: the outcome is decided by the pour itself.
      }
      _partFile = null;
    }
  }

  // Reports a progress fraction (or null) unless the
  // progress stream has already closed.
  void _emitProgress(double? fraction) {
    if (!_progress.isClosed) _progress.add(fraction);
  }

  // The tail of a failure's text: ffmpeg's real reason
  // lives at the end of its output, and a merge message
  // carries only that tail, trimmed to a readable length.
  static String _reasonTail(String text) {
    // The text with its edges tidied.
    final trimmed = text.trim();
    // The most a card line should carry.
    const maxChars = 300;
    if (trimmed.length <= maxChars) return trimmed;
    return trimmed.substring(trimmed.length - maxChars);
  }

  // Removes a file when it exists, saying nothing when it
  // cannot be removed: a leftover in the app's own folder
  // is a lesser evil than masking the download's outcome.
  static Future<void> _deleteQuietly(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Left for the system's own cleanup of the app
      // folder; the outcome stands either way.
    }
  }

  @override
  Future<void> cancel() async {
    // Already ended (or already cancelling): nothing to do.
    if (_ended || _cancelled) return;
    _cancelled = true;
    // Abort the pour: the downloader completes its unwind
    // signal FIRST, then closes its HTTP client (the
    // in-flight request dies with it) and fires its byte
    // subscription's cancel without awaiting it — a stalled
    // stream's cancel may itself wait on the network, and
    // the outcome (which the screen is waiting on) must
    // never hang on it. _run then reads the flag and ends
    // as cancelled. (In the merge phase there is no pour:
    // the flag alone stands, and _run refuses the merge's
    // result when it lands — the runner seam has no cancel
    // of its own.)
    _downloader?.abort();
  }

  // The download's ONE ending: aborts any pour still
  // running, closes the streams, then either hands the
  // finished file over (no [error]) or removes every file
  // this download made — the finished file included, since
  // a merge the user cancelled may have written one — and
  // completes with the failure. Safe to call from every
  // outcome at once — only the first call acts.
  Future<void> _finish({ClipperException? error}) async {
    if (_ended) return;
    _ended = true;
    // Abort any pour still running (a failure can race the
    // bytes): the downloader's unwind signal completes at
    // once and its client closes, so nothing keeps
    // downloading behind the ending.
    _downloader?.abort();
    // Close the progress and stage streams — without
    // awaiting them: a StreamController's close future
    // only completes once a listener has received the
    // done event, and a stream nobody is listening to
    // would hang the ending (and with it the outcome the
    // screen is waiting on) forever.
    if (!_progress.isClosed) unawaited(_progress.close());
    if (!_stage.isClosed) unawaited(_stage.close());
    if (error == null) {
      // Success: the finished file.
      _result.complete(_file!);
    } else {
      // Failure or cancel: every file this download made
      // goes away — a half-download (or a refused merge)
      // must never pose as a project source.
      await _deleteQuietly(_partFile);
      await _deleteQuietly(_videoPartFile);
      await _deleteQuietly(_audioPartFile);
      await _deleteQuietly(_file);
      _result.completeError(error);
    }
  }
}

// Why one chunk attempt failed, in the kinds the retry /
// refetch path (and the final named failure) tells apart.
enum _FailureCause {
  // YouTube refused the ask (HTTP 403): the URL has spent
  // its allowance — a fresh manifest URL is the cure.
  refused,

  // The bytes stopped: the stall watchdog fired, waiting
  // for the answer's headers or mid-answer.
  stalled,

  // The answer ended before its span was covered.
  endedEarly,

  // The network itself failed: no connection, a broken
  // answer, an unusable status.
  network,
}

// One chunk attempt's healable failure: the cause (which
// shapes the final named failure) and a detail kept for
// the record. Thrown inside _RangedDownloader only; the
// download it escapes from is always a named
// ClipperException (see _RangedDownloader._namedFailure).
class _AttemptFailure implements Exception {
  // What went wrong, in the kinds above.
  final _FailureCause cause;

  // The failure's own words, for the record.
  final String detail;

  const _AttemptFailure(this.cause, this.detail);

  @override
  String toString() => '_AttemptFailure($cause: $detail)';
}

// The pour's abort, thrown through its guarded waits when
// abort() lands: caught by the pour itself, which then
// returns quietly (its caller ends the download as
// cancelled). Never shown to anyone.
class _PourAborted implements Exception {
  const _PourAborted();
}

// One part's ranged download (the hotfix's byte path — see
// the file note): sequential ~10 MB Range chunks through
// the injected HTTP client factory, each chunk position
// retried up to 3 times resuming at the byte already in
// (never restarting a part from zero), a position YouTube
// refuses (403) healed by swapping in a fresh manifest URL
// (up to 6 refetches per part), and a stall watchdog that
// aborts any wait — for headers or for bytes — that runs
// past its patience. Every wait races the abort signal, so
// abort() unwinds the pour at once whatever the network is
// doing, and every failure the retries and refetches
// cannot heal is thrown as a NAMED ClipperException. The
// pour writes into the sink its caller opened; the caller
// owns the file.
class _RangedDownloader {
  // Creates the HTTP client the chunks are sent through
  // (the source's factory — a real client in the app, a
  // fake-backed one in tests).
  final http.Client Function() _makeClient;

  // Answers a fresh download URL for a refused stream
  // (the source's manifest refetch).
  final ClipperUrlRefetch _freshUrl;

  // How long a wait with no bytes may run before the
  // attempt is aborted as stalled (20 s in the app; tests
  // shrink it).
  final Duration stallTimeout;

  // The retry pause's unit: the pause before attempt n is
  // this times n (zero in tests, which never wait).
  final Duration retryBackoff;

  // The running transfer's client: abort() closes it,
  // which kills the in-flight request outright.
  http.Client? _client;

  // The running answer's byte subscription: abort()
  // cancels it without awaiting (see abort).
  StreamSubscription<List<int>>? _subscription;

  // Completed by abort(): every guarded wait races this,
  // so the unwind never waits on the network.
  final Completer<void> _abortSignal = Completer<void>();

  // True once abort() has run: the chunk loop reads it
  // before every chunk and stops.
  bool _aborted = false;

  _RangedDownloader({
    required http.Client Function() clientFactory,
    required ClipperUrlRefetch refetchUrl,
    required this.stallTimeout,
    required this.retryBackoff,
  })  : _makeClient = clientFactory,
        _freshUrl = refetchUrl;

  // One chunk's span: the size the package itself aims for
  // (~10 MB) — small enough that a refused chunk wastes
  // little, large enough that a big file is a handful of
  // requests.
  static const int _chunkBytes = 10379935;

  // Attempts per chunk position before the position is
  // given up to a refetch (or, out of refetches, to the
  // named failure).
  static const int _maxAttempts = 3;

  // Fresh manifest URLs one part may burn through before
  // the download admits defeat in plain words.
  static const int _maxRefetches = 6;

  // True once abort() has run.
  bool get aborted => _aborted;

  // Stops the pour at once, in this order: the abort
  // signal completes FIRST (every guarded wait unwinds on
  // it), the client closes (the in-flight request dies
  // with it), and the byte subscription's cancel is fired
  // without awaiting — a stalled stream's cancel may
  // itself wait on the network, and the unwind must never
  // hang on it. Safe to call more than once.
  void abort() {
    if (_aborted) return;
    _aborted = true;
    if (!_abortSignal.isCompleted) _abortSignal.complete();
    _client?.close();
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  // Pours the part at [url] into [sink] until [total]
  // bytes are in (or, when [total] is 0 — YouTube never
  // stated a size — until the answer's stream ends),
  // reporting (bytes in, stated total) after every written
  // piece. [videoId] and [tag] name the stream for the
  // refetch. Returns normally when the part is whole — or
  // early, quietly, when abort() stopped it (the caller
  // reads its own cancelled flag and ends as cancelled);
  // throws the named ClipperException when the retries and
  // refetches are spent.
  Future<void> download({
    required Uri url,
    required int total,
    required String videoId,
    required int tag,
    required IOSink sink,
    required void Function(int received, int total) report,
  }) async {
    // The part's client, made for this pour and closed at
    // its end (abort() closes it sooner — see abort).
    final client = _makeClient();
    _client = client;
    // Bytes in so far: retries and refetches alike resume
    // HERE, never at zero.
    var received = 0;
    // The URL the chunks are asked from: a refetch swaps
    // it for a fresh one.
    var currentUrl = url;
    // Fresh URLs spent on this part so far.
    var refetches = 0;
    // The failure the current position last met, kept so
    // the final named failure can say what went wrong.
    _AttemptFailure? lastFailure;
    try {
      // Chunk by chunk until the part is whole. (An
      // unstated total also enters: its one open-ended
      // chunk ends with its answer's stream.)
      while (!_aborted && (total <= 0 || received < total)) {
        // This chunk's end: the chunk span's last byte, or
        // the part's last byte when that is nearer. (An
        // unstated total asks open-endedly — _attempt reads
        // the total and phrases the ask.)
        final to = total > 0
            ? min(total - 1, received + _chunkBytes - 1)
            : received + _chunkBytes - 1;
        // Attempts at THIS position (a refetch resets them:
        // a fresh URL deserves its own three).
        var attempts = 0;
        // True once this position is covered.
        var positionDone = false;
        while (!_aborted && !positionDone) {
          try {
            // One attempt at the position. The bytes it
            // lands stay landed (the tally writes into this
            // pour's own counter), so a retry resumes
            // mid-chunk at the byte already in.
            await _attempt(
              client: client,
              url: currentUrl,
              from: received,
              to: to,
              total: total,
              sink: sink,
              onBytes: (landed) {
                received += landed;
                report(received, total);
              },
            );
            positionDone = true;
          } on _PourAborted {
            // abort() landed during a guarded wait: stop.
            return;
          } on _AttemptFailure catch (failure) {
            lastFailure = failure;
            attempts++;
            if (attempts < _maxAttempts) {
              // A short pause, then the retry — resumed at
              // the byte in hand, never at zero. (The pause
              // races the abort: a cancel during it ends the
              // pour at once, as a _PourAborted out of this
              // handler.)
              await _guarded(Future<void>.delayed(retryBackoff * attempts));
              continue;
            }
            // The position's attempts are spent: heal it
            // with a fresh manifest URL while refetches
            // remain.
            if (refetches >= _maxRefetches) {
              throw _namedFailure(lastFailure);
            }
            refetches++;
            // The fresh URL for the same stream. A refetch
            // that itself fails ends the download with the
            // named failure — never a hang, never a guess.
            final Uri? fresh;
            try {
              fresh = await _guarded(_freshUrl(videoId, tag));
            } on _PourAborted {
              // abort() landed during the refetch: stop.
              return;
            } catch (_) {
              throw _namedFailure(lastFailure);
            }
            if (fresh == null) throw _namedFailure(lastFailure);
            currentUrl = fresh;
            attempts = 0;
          }
        }
        // An unstated total's one open-ended chunk IS the
        // whole part: its answer's end ended it.
        if (total <= 0) break;
      }
    } finally {
      // The pour is over either way: its client closes (an
      // abort already closed it — closing twice is safe).
      if (identical(_client, client)) _client = null;
      client.close();
    }
  }

  // One attempt at the chunk span starting at [from] (the
  // byte already in — a retry's ask starts exactly there)
  // and reaching for [to]: sends the ranged ask and pours
  // its answer into [sink], calling [onBytes] with each
  // landed piece's length. Returns when the span is
  // covered (or, for an unstated [total], when the answer
  // ends). Throws _AttemptFailure for every healable
  // failure (a refusal, a stall, an early end, a network
  // error) and _PourAborted when abort() lands mid-wait.
  Future<void> _attempt({
    required http.Client client,
    required Uri url,
    required int from,
    required int to,
    required int total,
    required IOSink sink,
    required void Function(int landed) onBytes,
  }) async {
    // Bytes THIS attempt has landed (the span judgement
    // below is measured from the attempt's own start).
    var landedHere = 0;
    // The tally this attempt reports through: its own
    // count, then the caller's.
    void tally(int landed) {
      landedHere += landed;
      onBytes(landed);
    }

    // The ranged ask, carrying the package client's own
    // headers (see _googleVideoHeaders): without them
    // googlevideo refuses the range outright. An unstated
    // total asks open-endedly, from the byte in hand.
    final request = http.Request('GET', url)
      ..headers.addAll(_googleVideoHeaders)
      ..headers['Range'] =
          total > 0 ? 'bytes=$from-$to' : 'bytes=$from-';
    // Send it, guarded: waiting for the answer's headers
    // is a wait with no bytes, so the stall watchdog and
    // the abort both watch it.
    final http.StreamedResponse response;
    try {
      response = await _guarded(client.send(request), watchBytes: true);
    } on _PourAborted {
      rethrow;
    } on _AttemptFailure {
      rethrow;
    } catch (error) {
      // The send itself failed (no connection, a socket
      // that never opened): a healable attempt failure.
      throw _AttemptFailure(
        _FailureCause.network,
        'the request failed: $error',
      );
    }
    // A refusal is an attempt failure the retry may heal
    // (and, spent, the refetch): 403 is YouTube's spent-URL
    // answer, the one this whole path exists to survive.
    if (response.statusCode == 403) {
      _discard(response);
      throw const _AttemptFailure(
        _FailureCause.refused,
        'the range was refused (HTTP 403)',
      );
    }
    // The whole-file answer: the server ignored the range
    // and sent everything — welcome as the part's whole
    // pour, but ONLY at the part's first byte: at any later
    // byte its bytes would double-write the part's head.
    if (response.statusCode == 200) {
      if (from > 0) {
        _discard(response);
        throw const _AttemptFailure(
          _FailureCause.network,
          'the server answered the whole file to a ranged '
          'ask mid-part',
        );
      }
      // Pour the whole answer: the part's total is the
      // limit (an unstated total pours to the answer's end).
      await _consume(
        response,
        limit: total > 0 ? total : null,
        sink: sink,
        onBytes: tally,
      );
      // An answer that ended short of the part is a failed
      // attempt: the retry asks ranged, from the byte in
      // hand.
      if (total > 0 && landedHere < total) {
        throw const _AttemptFailure(
          _FailureCause.endedEarly,
          'the whole-file answer ended early',
        );
      }
      return;
    }
    // Any other status is no answer at all.
    if (response.statusCode != 206) {
      _discard(response);
      throw _AttemptFailure(
        _FailureCause.network,
        'the range was answered with HTTP ${response.statusCode}',
      );
    }
    // The ranged answer: pour its span (an unstated total
    // pours to the answer's end — its ask was open-ended).
    await _consume(
      response,
      limit: total > 0 ? to - from + 1 : null,
      sink: sink,
      onBytes: tally,
    );
    // An answer that ended short of its span is a failed
    // attempt: the retry resumes at the byte in hand.
    if (total > 0 && from + landedHere <= to) {
      throw const _AttemptFailure(
        _FailureCause.endedEarly,
        'the ranged answer ended early',
      );
    }
  }

  // Pours one answer's byte stream into [sink] until the
  // stream ends or [limit] bytes have landed (null = pour
  // to the stream's end), calling [onBytes] with each
  // written piece's length. A stream that errors, or runs
  // dry past the stall patience, throws _AttemptFailure; an
  // abort() mid-answer throws _PourAborted through the
  // guarded wait.
  Future<void> _consume(
    http.StreamedResponse response, {
    required int? limit,
    required IOSink sink,
    required void Function(int landed) onBytes,
  }) async {
    // This answer's completion: the stream's own end, its
    // error and the limit all land here; the watchdog and
    // the abort land through the guarded wait below.
    final done = Completer<void>();
    // Bytes this answer has landed so far.
    var landed = 0;
    // The stall watchdog: re-armed by every piece; a dry
    // spell past the patience aborts the attempt.
    Timer? watchdog;
    void armWatchdog() {
      watchdog?.cancel();
      watchdog = Timer(stallTimeout, () {
        if (!done.isCompleted) {
          done.completeError(const _AttemptFailure(
            _FailureCause.stalled,
            'the bytes stopped arriving',
          ));
        }
      });
    }

    final subscription = response.stream.listen(
      (piece) {
        // A piece that lands after the answer settled (the
        // limit, the watchdog, the abort) is dropped.
        if (done.isCompleted) return;
        armWatchdog();
        // Never write past the limit: a misbehaving answer
        // could overrun its span and corrupt the part.
        var writable = piece;
        if (limit != null && landed + piece.length > limit) {
          writable = piece.sublist(0, limit - landed);
        }
        if (writable.isNotEmpty) {
          sink.add(writable);
          landed += writable.length;
          onBytes(writable.length);
        }
        // The span is covered: the answer has done its
        // work, whether or not its stream chooses to end.
        if (limit != null && landed >= limit) {
          if (!done.isCompleted) done.complete();
        }
      },
      onError: (Object error) {
        if (!done.isCompleted) {
          done.completeError(_AttemptFailure(
            _FailureCause.network,
            'the answer broke: $error',
          ));
        }
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    _subscription = subscription;
    armWatchdog();
    try {
      // The wait itself is abort-guarded: abort() completes
      // the signal, the wait throws _PourAborted, and the
      // pour unwinds at once — a stalled stream's own
      // events are never waited on.
      await _guarded(done.future);
    } finally {
      watchdog?.cancel();
      // Stop the answer's bytes — without blocking on it:
      // a stalled stream's cancel may itself wait on the
      // network (the very hang this class exists to kill).
      if (identical(_subscription, subscription)) {
        _subscription = null;
      }
      unawaited(subscription.cancel());
    }
  }

  // Awaits [future] with the pour's guards on it: abort()
  // ends the wait at once with _PourAborted, and (when
  // [watchBytes]) a wait longer than the stall patience
  // ends it with a stalled _AttemptFailure. A future left
  // behind by either guard has its late completion
  // silenced (see _silence) — it must never surface as an
  // unhandled failure behind the pour's ending.
  Future<T> _guarded<T>(Future<T> future, {bool watchBytes = false}) async {
    // Silence the future's own late completion.
    _silence(future);
    // The abort racer: completes with _PourAborted the
    // moment abort() lands (silenced likewise — it may
    // fire behind a settled race's back).
    final abortRace = _abortSignal.future.then<T>(
      (_) => throw const _PourAborted(),
    );
    _silence(abortRace);
    // The racers: the future itself and the abort, plus —
    // for waits where bytes are owed — the stall watchdog.
    final racers = <Future<T>>[future, abortRace];
    Timer? watchdogTimer;
    if (watchBytes) {
      final stall = Completer<T>();
      watchdogTimer = Timer(stallTimeout, () {
        if (!stall.isCompleted) {
          stall.completeError(const _AttemptFailure(
            _FailureCause.stalled,
            'no answer arrived in time',
          ));
        }
      });
      _silence(stall.future);
      racers.add(stall.future);
    }
    try {
      return await Future.any(racers);
    } finally {
      watchdogTimer?.cancel();
    }
  }

  // Attaches a listener that swallows [future]'s
  // completion, value or error alike: a guarded wait may
  // stop waiting (the abort, the watchdog) while the
  // future it watched completes later, and that late
  // completion — above all a late ERROR — must never
  // surface as an unhandled failure.
  void _silence(Future<Object?> future) {
    unawaited(future.then<void>((_) {}, onError: (Object _) {}));
  }

  // Throws away an answer the pour cannot use (a refusal's
  // body): cancelling its stream frees the connection for
  // the retry.
  void _discard(http.StreamedResponse response) {
    unawaited(
      response.stream.listen((_) {}, onError: (Object _) {}).cancel(),
    );
  }

  // The plain-words failure a spent download ends with,
  // shaped by what actually went wrong. The kind is
  // network throughout: from the user's seat every one of
  // these is the connection or YouTube's answer failing —
  // and the words say which.
  ClipperException _namedFailure(_AttemptFailure? failure) {
    switch (failure?.cause) {
      case _FailureCause.refused:
        return const ClipperException(
          ClipperErrorKind.network,
          'YouTube kept refusing the download. Check your '
          'internet connection and try again.',
        );
      case _FailureCause.stalled:
        return const ClipperException(
          ClipperErrorKind.network,
          'The download stalled and could not be restarted. '
          'Check your internet connection and try again.',
        );
      default:
        return const ClipperException(
          ClipperErrorKind.network,
          'The download could not be finished. Check your '
          'internet connection and try again.',
        );
    }
  }
}
