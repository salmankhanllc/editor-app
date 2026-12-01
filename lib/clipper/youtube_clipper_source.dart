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

  YoutubeClipperSource({
    Future<String?> Function()? filesDirPath,
    FfmpegRunner? runner,
  })  : _filesDirOverride = filesDirPath,
        _runner = runner ?? createDefaultRunner();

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

  @override
  Future<ClipperVideoInfo> fetchInfo(String videoId) async {
    // A fresh client for this lookup, closed on every way
    // out (the client is a thin HTTP wrapper; the download
    // makes its own).
    final yt = YoutubeExplode();
    try {
      // The video's facts: title, channel, length, picture.
      final video = await yt.videos.get(videoId);
      // The streams YouTube offers for it. This is the call
      // that refuses the unplayable ones (private,
      // age-restricted, still live) — its exceptions are
      // mapped below.
      final manifest = await yt.videos.streamsClient.getManifest(videoId);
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
// file and removes the parts.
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

  // The package client streaming the parts (closed at the
  // end, whichever way it ends).
  YoutubeExplode? _yt;

  // The running part's byte-stream subscription (cancelled
  // by cancel() and at each part's end).
  StreamSubscription<List<int>>? _subscription;

  // The running part's completion: cancel() completes it so
  // a cancelled pour unwinds at once instead of hanging on
  // bytes that will never come.
  Completer<void>? _pourDone;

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
      // A fresh client for the transfers, closed at the end.
      _yt = YoutubeExplode();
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
      // ending, with the failure named.
      await _finish(
        error: error is ClipperException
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

  // Pours one part's byte stream into [file], reporting
  // (bytes in, stated total) after every chunk. Completes
  // when the stream ends; a stream failure throws its
  // named ClipperException; a cancel unwinds the pour
  // quietly (the caller then reads the cancelled flag).
  Future<void> _pour(
    ClipperStreamCandidate part,
    File file,
    void Function(int received, int total) report,
  ) async {
    // The part's stream, back from its opaque handle.
    final handle = part.handle;
    if (handle is! StreamInfo) {
      throw const ClipperException(
        ClipperErrorKind.storage,
        'The download could not be started.',
      );
    }
    // The byte stream of this part.
    final bytes = _yt!.videos.streamsClient.get(handle);
    // The file's writer.
    _partFile = file;
    _sink = file.openWrite();
    // This pour's completion (see the field note).
    final done = Completer<void>();
    _pourDone = done;
    // Bytes received so far, and the total the fraction is
    // measured against (0 = YouTube never said).
    var received = 0;
    final total = part.sizeBytes;
    _subscription = bytes.listen(
      (chunk) {
        // A cancelled download writes nothing more.
        if (_cancelled || _ended) return;
        _sink?.add(chunk);
        received += chunk.length;
        report(received, total);
      },
      onError: (Object error) {
        // The transfer failed mid-way: the pour throws its
        // named failure.
        if (!done.isCompleted) {
          done.completeError(clipperExceptionFor(error));
        }
      },
      onDone: () {
        // Every byte arrived.
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    try {
      await done.future;
    } finally {
      // Stop the bytes and close the writer (flushing what
      // it holds), whichever way the pour ended.
      await _subscription?.cancel();
      _subscription = null;
      _pourDone = null;
      try {
        await _sink?.flush();
        await _sink?.close();
      } catch (_) {
        // A writer that cannot close has nothing more to
        // say: the outcome is decided by the pour itself.
      }
      _sink = null;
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
    // Stop the running part's bytes and unwind its pour:
    // _run then reads the flag and ends as cancelled. (In
    // the merge phase there is no pour: the flag alone
    // stands, and _run refuses the merge's result when it
    // lands — the runner seam has no cancel of its own.)
    await _subscription?.cancel();
    final done = _pourDone;
    if (done != null && !done.isCompleted) done.complete();
  }

  // The download's ONE ending: closes the client and the
  // streams, then either hands the finished file over (no
  // [error]) or removes every file this download made —
  // the finished file included, since a merge the user
  // cancelled may have written one — and completes with
  // the failure. Safe to call from every outcome at once —
  // only the first call acts.
  Future<void> _finish({ClipperException? error}) async {
    if (_ended) return;
    _ended = true;
    // Stop any bytes still running and close the client.
    await _subscription?.cancel();
    _subscription = null;
    _yt?.close();
    _yt = null;
    // Close the progress and stage streams.
    if (!_progress.isClosed) await _progress.close();
    if (!_stage.isClosed) await _stage.close();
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
