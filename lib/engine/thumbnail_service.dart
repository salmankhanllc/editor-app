// thumbnail_service.dart — pulls still frames out of a clip's trim
// window so the timeline can show a real filmstrip (Wave R1) instead
// of a plain icon card.
//
// Like the probe and the export runner, frame extraction sits behind
// an interface and runs through the EXISTING FfmpegRunner: the same
// argument list is executed by the system ffmpeg process on desktop
// and by ffmpeg-kit on Android, so this file never cares which one
// is active. Extraction is a decoration, never a requirement — every
// failure path in here ends in an empty (or partial) list, and the
// timeline card simply keeps its icon look for that clip.

import 'dart:io';

import '../models/clip.dart';
import 'ffmpeg_command_builder.dart';
import 'ffmpeg_runner.dart';

// What every thumbnail extractor must be able to do.
abstract class ThumbnailService {
  // Returns up to four still frames spread across [clip]'s trim
  // window, oldest first. An empty list means
  // "no frames could be extracted" — the caller keeps the plain
  // icon card. Implementations never throw.
  Future<List<File>> thumbnailsFor(Clip clip);
}

// How many frames one filmstrip shows. Four reads clearly as a strip
// of film without paying for a dozen extractions per clip.
const int _frameCount = 4;

// Picks the platform's thumbnail service, mirroring
// createDefaultRunner / createDefaultProbe: an FfmpegThumbnailService
// over the platform's own runner.
ThumbnailService createDefaultThumbnailService() {
  return FfmpegThumbnailService(runner: createDefaultRunner());
}

// Extracts frames by running one tiny ffmpeg command per frame
// through an [FfmpegRunner], caching the JPEGs on disk so a clip is
// only ever extracted once per trim window.
class FfmpegThumbnailService implements ThumbnailService {
  // The executor the extraction commands run through.
  final FfmpegRunner runner;

  // Where the frame cache lives. Null = a folder inside the system
  // temp directory, chosen lazily on first use. Tests pass their own
  // temp folder so they can inspect (and clean up) the cache.
  final Directory? cacheDirOverride;

  // Not const: the service keeps mutable cache state (the in-flight
  // map and the resolved cache folder below).
  FfmpegThumbnailService({required this.runner, this.cacheDirOverride});

  // Extractions currently running, keyed by the same cache key the
  // file names use. Two cards asking for the same clip at once (a
  // rebuild mid-extraction) share ONE run instead of starting two.
  final Map<String, Future<List<File>>> _inFlight = {};

  // The resolved cache directory (created on first use).
  Directory? _cacheDir;

  @override
  Future<List<File>> thumbnailsFor(Clip clip) {
    // The cache key for this exact clip + trim window: asking again
    // for the same window is a cache hit, a re-trim is a new key.
    final key = _clipKey(clip);
    // Share an extraction already running for this window.
    final running = _inFlight[key];
    if (running != null) return running;
    // Start the extraction and remember it until it settles.
    final future = _extract(clip, key);
    _inFlight[key] = future;
    // Forget the run once it finishes (success or failure) — the
    // files on disk are the lasting cache, not this map.
    future.whenComplete(() => _inFlight.remove(key));
    return future;
  }

  // The extraction itself: for each of the frame slots, reuse the
  // cached JPEG when it already exists, otherwise run ffmpeg for
  // that one frame. Slots that fail are simply skipped — a strip of
  // three frames beats no strip at all.
  Future<List<File>> _extract(Clip clip, String key) async {
    try {
      // The folder the frames live in (created on first use).
      final dir = await _resolveCacheDir();
      // The frames that worked, in window order.
      final frames = <File>[];
      for (var i = 0; i < _frameCount; i++) {
        // This slot's file: the clip key plus the slot number.
        final file = File('${dir.path}/thumb_${key}_$i.jpg');
        // Cache hit: a previous run already made this frame.
        if (await file.exists() && await file.length() > 0) {
          frames.add(file);
          continue;
        }
        // Where inside the trim window this frame sits: the centre
        // of its equal slice (12.5%, 37.5%, 62.5%, 87.5% along), so
        // the strip spreads across the whole used part.
        final at = clip.trimStart +
            Duration(
              microseconds:
                  (clip.trimLength.inMicroseconds * (2 * i + 1) / (2 * _frameCount))
                      .round(),
            );
        // One frame, input-seeked (fast), scaled to strip height:
        // width 240 keeps the card crisp without heavy files. The
        // argument list runs unchanged on both runners.
        final result = await runner.run(
          [
            '-y',
            '-ss', FfmpegCommandBuilder.seconds(at),
            '-i', clip.sourcePath,
            '-frames:v', '1',
            '-vf', 'scale=240:-2',
            '-q:v', '4',
            file.path,
          ],
          outputPath: file.path,
        );
        // Only a successful run that actually wrote a file counts.
        if (result.success && await file.exists() && await file.length() > 0) {
          frames.add(file);
        }
      }
      return frames;
    } catch (_) {
      // Thumbnails are decoration: ANY failure (no cache folder, a
      // runner that cannot start, a vanished source file) means the
      // icon card stays. Never throw into the UI.
      return const [];
    }
  }

  // The default cache folder: "editor_thumbnails" inside the
  // system temp directory. This is THE one place the path is
  // written — the Settings Storage section (storage/cache_store)
  // measures and clears this exact folder, so it asks here instead
  // of repeating the path and risking the two drifting apart.
  static Directory defaultCacheDir() =>
      Directory('${Directory.systemTemp.path}/editor_thumbnails');

  // The cache directory: the override when given, otherwise the
  // default folder above. Created recursively on first use; a
  // creation failure throws into _extract's catch, which answers
  // with an empty list.
  Future<Directory> _resolveCacheDir() async {
    // Already resolved by an earlier extraction.
    final existing = _cacheDir;
    if (existing != null) return existing;
    // The folder to use this run.
    final dir = cacheDirOverride ?? defaultCacheDir();
    // Make sure it exists before ffmpeg writes into it.
    await dir.create(recursive: true);
    // Remember it for the next clip.
    _cacheDir = dir;
    return dir;
  }

  // The stable cache key for one clip + trim window: an FNV-1a hash
  // of the source path and both trim ends. (String.hashCode is only
  // stable within one run, and the cache must survive restarts —
  // hence a tiny hand-rolled hash with no dependencies.)
  static String _clipKey(Clip clip) {
    // The text being hashed: everything that changes the frames.
    final text = '${clip.sourcePath}|'
        '${clip.trimStart.inMicroseconds}|'
        '${clip.trimEnd.inMicroseconds}';
    // FNV-1a 32-bit: xor each code unit in, then multiply by the
    // FNV prime, keeping to 32 bits.
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    // Eight hex digits — short, filename-safe, collision-shy enough
    // for a per-device frame cache.
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
